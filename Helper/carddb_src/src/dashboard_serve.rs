use anyhow::{Context, Result};
use axum::{
    body::Body,
    extract::{Query, Request, State},
    http::{header, HeaderValue, Method, StatusCode},
    middleware::{self, Next},
    response::{IntoResponse, Response},
    routing::{any, get, post},
    Router,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::convert::Infallible;
use std::net::SocketAddr;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::{Mutex as AsyncMutex, Notify};
use tokio_stream::wrappers::ReceiverStream;
use tower_http::services::{ServeDir, ServeFile};

use crate::dashboard_api::{self, CardImagePrefetchController};
use crate::dashboard_db::{
    checkpoint_dashboard_db, ensure_dashboard_db, export_account_card_marks_payload,
    export_accounts_summary_payload, export_dashboard_rows_page, open_read_connection_public,
    read_dashboard_db_build_progress, stream_dashboard_rows_ndjson, sync_dashboard_db,
    sync_dashboard_db_if_dirty, DashboardDbBuildProgress, ProgressHandle,
};

const SHUTDOWN_DELAY: Duration = Duration::from_secs(10);

#[derive(Clone, Default)]
struct ShutdownControl {
    deadline: Arc<Mutex<Option<Instant>>>,
}

impl ShutdownControl {
    fn cancel(&self) {
        *self.deadline.lock().unwrap_or_else(|e| e.into_inner()) = None;
    }

    fn schedule(&self) {
        *self.deadline.lock().unwrap_or_else(|e| e.into_inner()) =
            Some(Instant::now() + SHUTDOWN_DELAY);
    }

    fn schedule_now(&self) {
        *self.deadline.lock().unwrap_or_else(|e| e.into_inner()) = Some(Instant::now());
    }

    fn is_due(&self) -> bool {
        self.deadline
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .is_some_and(|deadline| Instant::now() >= deadline)
    }
}

#[derive(Clone)]
pub struct ServeState {
    pub(crate) root: PathBuf,
    port: u16,
    legacy_port: u16,
    pub(crate) client: reqwest::Client,
    shutdown: ShutdownControl,
    shutdown_notify: Arc<Notify>,
    db_progress: ProgressHandle,
    db_write_mutex: Arc<AsyncMutex<()>>,
    pub(crate) file_write_mutex: Arc<AsyncMutex<()>>,
    active_row_streams: Arc<AtomicUsize>,
    pub(crate) card_image_prefetch: CardImagePrefetchController,
    last_activity: Arc<Mutex<Instant>>,
    idle_timeout: Option<Duration>,
}

struct RowStreamGuard {
    counter: Arc<AtomicUsize>,
}

impl RowStreamGuard {
    fn new(counter: Arc<AtomicUsize>) -> Self {
        counter.fetch_add(1, Ordering::SeqCst);
        Self { counter }
    }
}

impl Drop for RowStreamGuard {
    fn drop(&mut self) {
        self.counter.fetch_sub(1, Ordering::SeqCst);
    }
}

#[derive(Debug, Deserialize)]
struct RowsPageQuery {
    #[serde(default)]
    offset: usize,
    #[serde(default = "default_rows_page_limit")]
    limit: usize,
}

fn default_rows_page_limit() -> usize {
    25000
}

fn is_allowed_host(host: &str, port: u16) -> bool {
    let lower = host.trim().to_ascii_lowercase();
    lower == format!("127.0.0.1:{port}") || lower == format!("localhost:{port}")
}

fn is_same_port_local_origin(origin: &str, port: u16) -> bool {
    let lower = origin.trim().to_ascii_lowercase();
    lower == format!("http://127.0.0.1:{port}") || lower == format!("http://localhost:{port}")
}

fn is_any_local_http_origin(origin: &str) -> bool {
    let lower = origin.trim().to_ascii_lowercase();
    let rest = if let Some(r) = lower.strip_prefix("http://127.0.0.1:") {
        r
    } else if let Some(r) = lower.strip_prefix("http://localhost:") {
        r
    } else {
        return false;
    };
    !rest.is_empty() && rest.bytes().all(|b| b.is_ascii_digit())
}

fn is_mutating_method(method: &Method) -> bool {
    matches!(
        *method,
        Method::POST | Method::PUT | Method::PATCH | Method::DELETE
    )
}

async fn local_origin_guard(
    State(state): State<ServeState>,
    request: Request<Body>,
    next: Next,
) -> Response {
    // 1. DNS rebinding defense: require Host header to match our bound loopback host:port.
    let host_ok = request
        .headers()
        .get(header::HOST)
        .and_then(|v| v.to_str().ok())
        .is_some_and(|h| is_allowed_host(h, state.port));
    if !host_ok {
        return json_error_response(StatusCode::FORBIDDEN, "Invalid Host header.");
    }
    *state.last_activity.lock().unwrap_or_else(|e| e.into_inner()) = Instant::now();

    let method = request.method().clone();
    let path = request.uri().path().to_string();
    let origin = request
        .headers()
        .get(header::ORIGIN)
        .and_then(|v| v.to_str().ok())
        .map(|s| s.to_string());
    let sec_fetch_site = request
        .headers()
        .get("sec-fetch-site")
        .and_then(|v| v.to_str().ok())
        .map(|s| s.to_ascii_lowercase());
    let referer = request
        .headers()
        .get(header::REFERER)
        .and_then(|v| v.to_str().ok())
        .map(|s| s.to_string());

    // 2. CSRF defense on all mutating endpoints: block cross-site / cross-origin requests.
    if is_mutating_method(&method) {
        if let Some(site) = sec_fetch_site.as_deref() {
            if site != "same-origin" && site != "none" {
                return json_error_response(
                    StatusCode::FORBIDDEN,
                    "Cross-site mutating requests are not allowed.",
                );
            }
        }
        if let Some(orig) = origin.as_deref() {
            if !is_same_port_local_origin(orig, state.port) {
                return json_error_response(
                    StatusCode::FORBIDDEN,
                    "Cross-origin mutating requests are not allowed.",
                );
            }
        } else if let Some(ref_val) = referer.as_deref() {
            let lower_ref = ref_val.trim().to_ascii_lowercase();
            let ok_ref = lower_ref.starts_with(&format!("http://127.0.0.1:{}/", state.port))
                || lower_ref.starts_with(&format!("http://localhost:{}/", state.port));
            if !ok_ref {
                return json_error_response(
                    StatusCode::FORBIDDEN,
                    "Cross-origin referer is not allowed.",
                );
            }
        }
    }

    let mut response = next.run(request).await;

    if method == Method::GET
        && path.starts_with("/Helper/CardImageCache/")
        && response.status() == StatusCode::OK
    {
        response.headers_mut().insert(
            header::CACHE_CONTROL,
            HeaderValue::from_static("public, max-age=31536000, immutable"),
        );
    }

    // 3. Only allow cross-port loopback CORS on read-only /__dashboard/ping
    //    so the local splash screen can probe server readiness without exposing any data.
    if method == Method::GET && path == "/__dashboard/ping" {
        if let Some(orig) = origin.as_deref() {
            if is_any_local_http_origin(orig) {
                if let Ok(val) = HeaderValue::from_str(orig) {
                    response
                        .headers_mut()
                        .insert(header::ACCESS_CONTROL_ALLOW_ORIGIN, val);
                    response
                        .headers_mut()
                        .insert(header::VARY, HeaderValue::from_static("Origin"));
                }
            }
        }
    }

    response
}

fn build_router(state: ServeState) -> Router {
    let dashboard_html = state
        .root
        .join("Accounts")
        .join("Cards")
        .join("card_database.html");
    let card_image_cache_dir = state.root.join("Helper").join("CardImageCache");

    let dashboard_routes = Router::new()
        .route("/ping", get(ping))
        .route("/shutdown", post(post_dashboard_shutdown))
        .route("/ui-prefs", get(get_ui_prefs).post(post_ui_prefs))
        .route("/wishlist", get(dashboard_api::get_wishlist).post(dashboard_api::post_wishlist))
        .route("/instances", get(dashboard_api::get_instances))
        .route("/settings-friend-id", get(dashboard_api::get_settings_friend_id))
        .route("/launch-instance", post(dashboard_api::post_launch_instance))
        .route("/inject", post(dashboard_api::post_inject))
        .route("/account-json/open", post(dashboard_api::post_account_json_open))
        .route("/account-xml/reveal", post(dashboard_api::post_account_xml_reveal))
        .route("/card-images/status", get(dashboard_api::get_card_images_status))
        .route("/card-images/prefetch", post(dashboard_api::post_card_images_prefetch))
        .route(
            "/card-images/prefetch/stop",
            post(dashboard_api::post_card_images_prefetch_stop),
        )
        .route("/accounts-data", get(dashboard_api::get_accounts_data))
        .route("/database-index/status", get(get_database_index_status))
        .route("/database-index/ensure", post(post_database_index_ensure))
        .route("/accounts-summary", get(get_accounts_summary_compat))
        .route("/dashboard-rows", get(get_dashboard_rows_compat))
        .route("/dashboard-rows-page", get(get_dashboard_rows_page_compat))
        .route(
            "/account-card-marks",
            get(get_account_card_marks_compat).post(post_account_card_marks_compat),
        )
        .route(
            "/account-trade-marks",
            get(get_account_card_marks_compat).post(post_account_card_marks_compat),
        )
        .route("/account-shinedust/deduct", post(post_account_shinedust_deduct))
        .fallback(any(proxy_legacy));

    Router::new()
        .nest("/__dashboard", dashboard_routes)
        .route("/Helper/cardmap.json", get(get_cardmap))
        .route_service("/", ServeFile::new(dashboard_html.clone()))
        .route_service(
            "/Accounts/Cards/card_database.html",
            ServeFile::new(dashboard_html),
        )
        .nest_service("/Helper/CardImageCache", ServeDir::new(card_image_cache_dir))
        .layer(middleware::from_fn_with_state(
            state.clone(),
            local_origin_guard,
        ))
        .with_state(state)
}

pub async fn run_serve(
    root: &Path,
    port: u16,
    legacy_port: u16,
    background_sync_interval_secs: u64,
    idle_timeout_secs: u64,
) -> Result<()> {
    let cards_dir = crate::cards_dir(root);
    std::fs::create_dir_all(&cards_dir)
        .with_context(|| format!("Could not create {:?}", cards_dir))?;

    let serve_lock_path = crate::dashboard_serve_lock_path(root);
    let _serve_lock = std::fs::OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .open(&serve_lock_path)
        .with_context(|| format!("Could not open {:?}", serve_lock_path))?;
    _serve_lock
        .try_lock()
        .with_context(|| format!("Another carddb serve instance is already running ({:?})", serve_lock_path))?;

    let db_progress = Arc::new(Mutex::new(read_dashboard_db_build_progress(root)));

    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(120))
        .build()
        .context("Could not create HTTP client")?;

    let addr = SocketAddr::from(([127, 0, 0, 1], port));
    let listener = tokio::net::TcpListener::bind(addr)
        .await
        .with_context(|| format!("Could not bind to port {port}"))?;
    let bound_port = listener.local_addr()?.port();

    let state = ServeState {
        root: root.to_path_buf(),
        port: bound_port,
        legacy_port,
        client,
        shutdown: ShutdownControl::default(),
        shutdown_notify: Arc::new(Notify::new()),
        db_progress,
        db_write_mutex: Arc::new(AsyncMutex::new(())),
        file_write_mutex: Arc::new(AsyncMutex::new(())),
        active_row_streams: Arc::new(AtomicUsize::new(0)),
        card_image_prefetch: CardImagePrefetchController::default(),
        last_activity: Arc::new(Mutex::new(Instant::now())),
        idle_timeout: (idle_timeout_secs > 0).then(|| Duration::from_secs(idle_timeout_secs)),
    };

    spawn_background_sync(state.clone(), background_sync_interval_secs);
    spawn_shutdown_monitor(state.clone());

    let app = build_router(state.clone());
    let shutdown_notify = state.shutdown_notify.clone();
    let serve_pid_file = crate::dashboard_serve_pid_path(root);
    let ports_file = crate::dashboard_ports_path(root);
    let my_pid_str = std::process::id().to_string();
    let _ = crate::write_file_atomic(&serve_pid_file, my_pid_str.as_bytes());
    let ports_text = format!("primary={bound_port}\nlegacy={legacy_port}\nsplash=0\n");
    let _ = crate::write_file_atomic(&ports_file, ports_text.as_bytes());

    eprintln!("carddb serve listening on http://127.0.0.1:{bound_port}");
    eprintln!("  root: {}", root.display());
    if legacy_port > 0 {
        eprintln!("  legacy proxy: http://127.0.0.1:{legacy_port}/__dashboard/*");
    }

    let serve_res = axum::serve(listener, app)
        .with_graceful_shutdown(async move {
            shutdown_notify.notified().await;
        })
        .await
        .context("HTTP server stopped with error");

    state.card_image_prefetch.request_cancel();

    if let Ok(stored) = std::fs::read_to_string(&serve_pid_file) {
        if stored.trim() == my_pid_str {
            let _ = std::fs::remove_file(&serve_pid_file);
        }
    }
    if let Ok(stored_ports) = std::fs::read_to_string(&ports_file) {
        if stored_ports.lines().any(|l| l.trim() == format!("primary={bound_port}")) {
            let _ = std::fs::remove_file(&ports_file);
        }
    }

    // Wait for any in-flight DB write/sync to finish, then checkpoint cleanly before exiting.
    let _guard = state.db_write_mutex.lock().await;
    let checkpoint_root = state.root.clone();
    let _ = tokio::task::spawn_blocking(move || checkpoint_dashboard_db(&checkpoint_root)).await;
    serve_res
}

async fn get_cardmap(State(state): State<ServeState>) -> Result<Response, AppError> {
    let path = crate::ensure_cardmap_async(&state.root, &state.client).await?;
    let bytes = tokio::task::spawn_blocking(move || {
        std::fs::read(&path).with_context(|| format!("Could not read {:?}", path))
    })
    .await
    .context("cardmap read join failed")??;

    Ok((
        StatusCode::OK,
        [
            (header::CONTENT_TYPE, "application/json; charset=utf-8"),
            (header::CACHE_CONTROL, "no-cache"),
        ],
        bytes,
    )
        .into_response())
}

fn spawn_background_sync(state: ServeState, interval_secs: u64) {
    tokio::spawn(async move {
        let every = Duration::from_secs(interval_secs.max(5));
        let mut interval = tokio::time::interval(every);
        interval.tick().await;
        loop {
            interval.tick().await;
            if state.shutdown.is_due() {
                break;
            }
            if state.active_row_streams.load(Ordering::SeqCst) > 0 {
                continue;
            }
            let _guard = match state.db_write_mutex.try_lock() {
                Ok(guard) => guard,
                Err(_) => continue,
            };
            if state.active_row_streams.load(Ordering::SeqCst) > 0 {
                continue;
            }
            let root = state.root.clone();
            let result = tokio::task::spawn_blocking(move || sync_dashboard_db(&root, None))
                .await;
            match result {
                Ok(Ok(sync)) if sync.reindexed_accounts > 0 => {
                    eprintln!(
                        "dashboard background sync: {} account(s) updated in {} ms ({} dirty)",
                        sync.reindexed_accounts, sync.elapsed_ms, sync.dirty_accounts
                    );
                }
                Ok(Err(err)) => eprintln!("dashboard background sync failed: {err:#}"),
                Err(err) => eprintln!("dashboard background sync join failed: {err:#}"),
                _ => {}
            }
        }
    });
}

fn spawn_shutdown_monitor(state: ServeState) {
    tokio::spawn(async move {
        let mut interval = tokio::time::interval(Duration::from_millis(200));
        loop {
            interval.tick().await;
            let explicit_due = state.shutdown.is_due();
            let idle_due = state.idle_timeout.is_some_and(|limit| {
                state.active_row_streams.load(Ordering::SeqCst) == 0
                    && !state.card_image_prefetch.is_running()
                    && state
                        .last_activity
                        .lock()
                        .unwrap_or_else(|e| e.into_inner())
                        .elapsed()
                        >= limit
            });
            if explicit_due || idle_due {
                if idle_due && !explicit_due {
                    eprintln!("carddb serve shutting down (idle timeout)");
                } else {
                    eprintln!("carddb serve shutting down (dashboard closed)");
                }
                state.card_image_prefetch.request_cancel();
                state.shutdown_notify.notify_waiters();
                break;
            }
        }
    });
}

fn notify_legacy_ping(client: &reqwest::Client, legacy_port: u16) {
    if legacy_port == 0 {
        return;
    }
    let client = client.clone();
    tokio::spawn(async move {
        let _ = client
            .get(format!(
                "http://127.0.0.1:{legacy_port}/__dashboard/ping"
            ))
            .send()
            .await;
    });
}

fn notify_legacy_shutdown(client: &reqwest::Client, legacy_port: u16) {
    if legacy_port == 0 {
        return;
    }
    let client = client.clone();
    tokio::spawn(async move {
        let _ = client
            .post(format!(
                "http://127.0.0.1:{legacy_port}/__dashboard/shutdown"
            ))
            .body("close")
            .send()
            .await;
    });
}

async fn ping(State(state): State<ServeState>) -> StatusCode {
    state.shutdown.cancel();
    notify_legacy_ping(&state.client, state.legacy_port);
    StatusCode::NO_CONTENT
}

const UI_PREFS_CARD_SIZES: [u32; 4] = [96, 120, 150, 190];
const UI_PREFS_PAGE_SIZES: [u32; 4] = [10, 25, 50, 100];

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct DashboardUiPrefs {
    #[serde(default = "default_ui_prefs_language")]
    language: String,
    #[serde(default = "default_ui_prefs_theme")]
    theme: String,
    #[serde(default = "default_ui_prefs_card_size")]
    card_size: u32,
    #[serde(default = "default_ui_prefs_page_size")]
    page_size: u32,
    #[serde(default)]
    use_local_card_images: bool,
}

fn default_ui_prefs_language() -> String {
    "en_US".into()
}
fn default_ui_prefs_theme() -> String {
    "dark".into()
}
fn default_ui_prefs_card_size() -> u32 {
    120
}
fn default_ui_prefs_page_size() -> u32 {
    25
}

fn ui_prefs_path(root: &Path) -> PathBuf {
    root.join("Accounts").join("Cards").join(".dashboard_ui_prefs.json")
}

fn is_valid_language_code(lang: &str) -> bool {
    let trimmed = lang.trim();
    !trimmed.is_empty()
        && trimmed.len() <= 32
        && trimmed
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

fn normalize_ui_prefs(raw: Option<DashboardUiPrefs>) -> DashboardUiPrefs {
    let mut prefs = raw.unwrap_or(DashboardUiPrefs {
        language: default_ui_prefs_language(),
        theme: default_ui_prefs_theme(),
        card_size: default_ui_prefs_card_size(),
        page_size: default_ui_prefs_page_size(),
        use_local_card_images: false,
    });
    let trimmed_lang = prefs.language.trim().to_owned();
    if is_valid_language_code(&trimmed_lang) {
        prefs.language = trimmed_lang;
    } else {
        prefs.language = default_ui_prefs_language();
    }
    if prefs.theme != "light" && prefs.theme != "dark" {
        prefs.theme = default_ui_prefs_theme();
    }
    if !UI_PREFS_CARD_SIZES.contains(&prefs.card_size) {
        prefs.card_size = default_ui_prefs_card_size();
    }
    if !UI_PREFS_PAGE_SIZES.contains(&prefs.page_size) {
        prefs.page_size = default_ui_prefs_page_size();
    }
    prefs
}

fn read_ui_prefs(root: &Path) -> DashboardUiPrefs {
    let path = ui_prefs_path(root);
    match std::fs::read_to_string(&path) {
        Ok(text) => normalize_ui_prefs(serde_json::from_str(&text).ok()),
        Err(_) => normalize_ui_prefs(None),
    }
}

fn write_ui_prefs(root: &Path, prefs: &DashboardUiPrefs) -> Result<()> {
    let path = ui_prefs_path(root);
    let json = serde_json::to_string_pretty(prefs).context("Could not serialize ui prefs")?;
    crate::write_file_atomic(&path, json.as_bytes())
        .with_context(|| format!("Could not write {:?}", path))?;
    Ok(())
}

async fn get_ui_prefs(State(state): State<ServeState>) -> Result<Response, AppError> {
    let root = state.root.clone();
    let prefs = tokio::task::spawn_blocking(move || read_ui_prefs(&root))
        .await
        .context("ui-prefs read join failed")?;
    Ok(json_response(json!({
        "ok": true,
        "language": prefs.language,
        "theme": prefs.theme,
        "cardSize": prefs.card_size,
        "pageSize": prefs.page_size,
        "useLocalCardImages": prefs.use_local_card_images,
    })))
}

#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct UiPrefsPatch {
    language: Option<String>,
    theme: Option<String>,
    card_size: Option<u32>,
    page_size: Option<u32>,
    use_local_card_images: Option<bool>,
}

#[derive(Debug, Default, Deserialize)]
struct ShutdownQuery {
    #[serde(default)]
    immediate: Option<String>,
}

async fn post_ui_prefs(
    State(state): State<ServeState>,
    request: Request<Body>,
) -> Result<Response, AppError> {
    let payload = match dashboard_api::read_json_body(request, 64 * 1024, false).await {
        Ok(Some(val)) => val,
        Ok(None) => {
            return Ok(json_error_response(
                StatusCode::BAD_REQUEST,
                "Empty request body.",
            ))
        }
        Err(resp) => return Ok(resp),
    };
    let patch: UiPrefsPatch = match serde_json::from_value(payload) {
        Ok(p) => p,
        Err(_) => {
            return Ok(json_error_response(
                StatusCode::BAD_REQUEST,
                "Invalid ui-prefs JSON payload.",
            ))
        }
    };

    let _guard = state.file_write_mutex.lock().await;
    let root = state.root.clone();
    let prefs = tokio::task::spawn_blocking(move || {
        let mut current = read_ui_prefs(&root);
        if let Some(language) = patch.language {
            if is_valid_language_code(&language) {
                current.language = language.trim().to_owned();
            }
        }
        if let Some(theme) = patch.theme {
            current.theme = theme;
        }
        if let Some(card_size) = patch.card_size {
            current.card_size = card_size;
        }
        if let Some(page_size) = patch.page_size {
            current.page_size = page_size;
        }
        if let Some(use_local) = patch.use_local_card_images {
            current.use_local_card_images = use_local;
        }
        let normalized = normalize_ui_prefs(Some(current));
        write_ui_prefs(&root, &normalized)?;
        Ok::<_, anyhow::Error>(normalized)
    })
    .await
    .context("ui-prefs write join failed")??;

    Ok(json_response(json!({
        "ok": true,
        "language": prefs.language,
        "theme": prefs.theme,
        "cardSize": prefs.card_size,
        "pageSize": prefs.page_size,
        "useLocalCardImages": prefs.use_local_card_images,
    })))
}

async fn post_dashboard_shutdown(
    State(state): State<ServeState>,
    Query(query): Query<ShutdownQuery>,
) -> StatusCode {
    let is_immediate = query
        .immediate
        .as_deref()
        .is_some_and(|v| v == "1" || v.eq_ignore_ascii_case("true"));
    if is_immediate {
        state.card_image_prefetch.request_cancel();
        state.shutdown.schedule_now();
        state.shutdown_notify.notify_waiters();
    } else {
        state.shutdown.schedule();
    }
    notify_legacy_shutdown(&state.client, state.legacy_port);
    StatusCode::ACCEPTED
}

fn active_build_phase(phase: &str) -> bool {
    matches!(
        phase,
        "starting" | "scanning" | "indexing" | "syncing" | "checkpoint"
    )
}

async fn get_database_index_status(
    State(state): State<ServeState>,
) -> Result<Response, AppError> {
    let live = state
        .db_progress
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .clone();
    if active_build_phase(&live.phase) {
        return Ok(json_response(serde_json::to_value(live)?));
    }

    let root = state.root.clone();
    let disk = tokio::task::spawn_blocking(move || read_dashboard_db_build_progress(&root))
        .await
        .context("database index status join failed")?;
    Ok(json_response(serde_json::to_value(disk)?))
}

async fn post_database_index_ensure(
    State(state): State<ServeState>,
) -> Result<Response, AppError> {
    let _guard = state.db_write_mutex.lock().await;
    let root = state.root.clone();
    let progress = state.db_progress.clone();
    {
        let mut live = progress.lock().unwrap_or_else(|e| e.into_inner());
        *live = DashboardDbBuildProgress {
            phase: "starting".into(),
            mode: String::new(),
            message: "Preparing SQLite index…".into(),
            ..DashboardDbBuildProgress::default()
        };
    }

    let result = tokio::task::spawn_blocking(move || ensure_dashboard_db(&root, Some(progress)))
        .await
        .context("database index ensure join failed")??;

    Ok(json_response(serde_json::to_value(result)?))
}

async fn sync_if_dirty_blocking(state: &ServeState) -> Result<(), AppError> {
    let _guard = state.db_write_mutex.lock().await;
    let root = state.root.clone();
    tokio::task::spawn_blocking(move || sync_dashboard_db_if_dirty(&root))
        .await
        .context("sync-if-dirty join failed")??;
    Ok(())
}

async fn get_accounts_summary_compat(
    State(state): State<ServeState>,
) -> Result<Response, AppError> {
    sync_if_dirty_blocking(&state).await?;
    let root = state.root.clone();
    let payload = tokio::task::spawn_blocking(move || export_accounts_summary_payload(&root))
        .await
        .context("summary export join failed")??;
    Ok(json_response(payload))
}

async fn get_dashboard_rows_page_compat(
    State(state): State<ServeState>,
    Query(query): Query<RowsPageQuery>,
) -> Result<Response, AppError> {
    sync_if_dirty_blocking(&state).await?;
    let root = state.root.clone();
    let offset = query.offset;
    let limit = query.limit.clamp(1, 50_000);
    let payload = tokio::task::spawn_blocking(move || {
        let conn = open_read_connection_public(&root)?;
        export_dashboard_rows_page(&conn, offset, limit)
    })
    .await
    .context("rows page export join failed")??;
    Ok(json_response(payload))
}

async fn get_dashboard_rows_compat(State(state): State<ServeState>) -> Result<Response, AppError> {
    sync_if_dirty_blocking(&state).await?;
    let root = state.root.clone();
    let mutex = state.db_write_mutex.clone();
    let stream_guard = RowStreamGuard::new(state.active_row_streams.clone());
    let (tx, rx) = tokio::sync::mpsc::channel::<Result<bytes::Bytes, Infallible>>(32);
    tokio::spawn(async move {
        let stream_root = root.clone();
        let stream_res = tokio::task::spawn_blocking(move || {
            let _guard = stream_guard;
            stream_dashboard_rows_ndjson(stream_root, tx)
        })
        .await;
        if let Ok(Err(err)) = stream_res {
            eprintln!("dashboard rows stream failed: {err}");
        }
        let _lock = mutex.lock().await;
        let checkpoint_res = tokio::task::spawn_blocking(move || checkpoint_dashboard_db(&root)).await;
        if let Ok(Err(err)) = checkpoint_res {
            eprintln!("dashboard db checkpoint after rows stream failed: {err}");
        }
    });
    Ok((
        StatusCode::OK,
        [
            (header::CONTENT_TYPE, "application/x-ndjson; charset=utf-8"),
            (header::CACHE_CONTROL, "no-store"),
        ],
        Body::from_stream(ReceiverStream::new(rx)),
    )
        .into_response())
}

async fn get_account_card_marks_compat(
    State(state): State<ServeState>,
) -> Result<Response, AppError> {
    sync_if_dirty_blocking(&state).await?;
    let root = state.root.clone();
    let payload = tokio::task::spawn_blocking(move || export_account_card_marks_payload(&root))
        .await
        .context("card marks export join failed")??;
    Ok(json_response(payload))
}

async fn post_account_card_marks_compat(
    State(state): State<ServeState>,
    request: Request<Body>,
) -> Result<Response, AppError> {
    let payload = match dashboard_api::read_json_body(request, 8 * 1024 * 1024, false).await {
        Ok(Some(val)) => val,
        Ok(None) => {
            return Ok(json_error_response(
                StatusCode::BAD_REQUEST,
                "Empty request body.",
            ))
        }
        Err(resp) => return Ok(resp),
    };
    let _guard = state.db_write_mutex.lock().await;
    let root = state.root.clone();
    let outcome = tokio::task::spawn_blocking(move || {
        crate::set_account_card_marks_from_payload(&root, payload)
    })
    .await
    .context("card marks write join failed")?;
    let status =
        StatusCode::from_u16(outcome.status).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR);
    Ok(json_response_with_status(status, outcome.payload))
}

async fn post_account_shinedust_deduct(
    State(state): State<ServeState>,
    request: Request<Body>,
) -> Result<Response, AppError> {
    let payload = match dashboard_api::read_json_body(request, 64 * 1024, false).await {
        Ok(Some(val)) => val,
        Ok(None) => {
            return Ok(json_error_response(
                StatusCode::BAD_REQUEST,
                "Empty request body.",
            ))
        }
        Err(resp) => return Ok(resp),
    };
    let _guard = state.db_write_mutex.lock().await;
    let root = state.root.clone();
    let outcome = tokio::task::spawn_blocking(move || {
        crate::deduct_account_shinedust_from_payload(&root, payload)
    })
    .await
    .context("shinedust update join failed")?;
    let status =
        StatusCode::from_u16(outcome.status).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR);
    Ok(json_response_with_status(status, outcome.payload))
}

pub(crate) fn json_error_response(status: StatusCode, message: &str) -> Response {
    json_response_with_status(status, json!({ "ok": false, "error": message }))
}

pub(crate) fn json_response_with_status(status: StatusCode, payload: Value) -> Response {
    (
        status,
        [(header::CONTENT_TYPE, "application/json; charset=utf-8")],
        payload.to_string(),
    )
        .into_response()
}

async fn proxy_legacy(
    State(state): State<ServeState>,
    request: Request<Body>,
) -> Result<Response, AppError> {
    if state.legacy_port == 0 {
        return Ok(json_error_response(
            StatusCode::NOT_FOUND,
            "Unknown dashboard endpoint.",
        ));
    }

    let method = request.method().clone();
    let uri = request.uri().clone();
    let headers = request.headers().clone();
    let body = match axum::body::to_bytes(request.into_body(), 32 * 1024 * 1024).await {
        Ok(b) => b,
        Err(err) => {
            let msg = err.to_string().to_ascii_lowercase();
            if msg.contains("length limit") {
                return Ok(json_error_response(
                    StatusCode::PAYLOAD_TOO_LARGE,
                    "Request body too large.",
                ));
            }
            return Ok(json_error_response(
                StatusCode::BAD_REQUEST,
                "Could not read proxy request body.",
            ));
        }
    };

    let path_and_query = uri
        .path_and_query()
        .map(|pq| pq.as_str())
        .unwrap_or("/__dashboard/");
    let legacy_path = if path_and_query.starts_with("/__dashboard/") {
        path_and_query.to_string()
    } else if path_and_query.starts_with('/') {
        format!("/__dashboard{path_and_query}")
    } else {
        format!("/__dashboard/{path_and_query}")
    };
    let target = format!("http://127.0.0.1:{}{}", state.legacy_port, legacy_path);

    let mut builder = state.client.request(method.clone(), &target);
    for (name, value) in headers.iter() {
        if name == header::HOST || name == header::CONNECTION {
            continue;
        }
        builder = builder.header(name, value);
    }
    if !body.is_empty() {
        builder = builder.body(body.to_vec());
    }

    let response = match builder.send().await {
        Ok(r) => r,
        Err(err) => {
            return Ok(json_error_response(
                StatusCode::BAD_GATEWAY,
                &format!("Legacy proxy request failed for {method} {target}: {err}"),
            ));
        }
    };

    let status =
        StatusCode::from_u16(response.status().as_u16()).unwrap_or(StatusCode::BAD_GATEWAY);
    let resp_headers = response.headers().clone();
    let body = response
        .bytes()
        .await
        .context("Could not read legacy proxy response")?;
    let mut out = Response::builder()
        .status(status)
        .body(Body::from(body))
        .unwrap_or_else(|_| Response::new(Body::empty()));
    let out_headers = out.headers_mut();
    for (name, value) in resp_headers.iter() {
        if name == header::TRANSFER_ENCODING || name == header::CONNECTION {
            continue;
        }
        out_headers.insert(name, value.clone());
    }
    Ok(out)
}

pub(crate) fn json_response(payload: Value) -> Response {
    (
        StatusCode::OK,
        [(header::CONTENT_TYPE, "application/json; charset=utf-8")],
        payload.to_string(),
    )
        .into_response()
}

pub(crate) struct AppError(anyhow::Error);

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        let message = self.0.to_string();
        (
            StatusCode::INTERNAL_SERVER_ERROR,
            [(header::CONTENT_TYPE, "application/json; charset=utf-8")],
            json!({ "ok": false, "error": message }).to_string(),
        )
            .into_response()
    }
}

impl<E> From<E> for AppError
where
    E: Into<anyhow::Error>,
{
    fn from(err: E) -> Self {
        Self(err.into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn make_temp_root(label: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!(
            "ptcgpb_serve_test_{}_{}_{}",
            label,
            std::process::id(),
            nanos
        ));
        fs::create_dir_all(dir.join("Accounts").join("Cards")).unwrap();
        fs::create_dir_all(dir.join("Accounts").join("Saved").join("1")).unwrap();
        fs::create_dir_all(dir.join("Helper").join("CardImageCache")).unwrap();
        fs::write(dir.join("Settings.ini"), "webhook=https://discord.com/secret").unwrap();
        fs::write(dir.join("HeartBeat.ini"), "owner=secret").unwrap();
        fs::write(
            dir.join("Accounts").join("Saved").join("1").join("acc.xml"),
            "<deviceAccount>secret</deviceAccount>",
        )
        .unwrap();
        fs::write(
            dir.join("Accounts").join("Cards").join("card_database.html"),
            "<!doctype html><title>ok</title>",
        )
        .unwrap();
        fs::write(
            dir.join("Helper").join("CardImageCache").join("sample.png"),
            b"\x89PNG\r\n\x1a\n",
        )
        .unwrap();
        dir
    }

    #[test]
    fn security_boundaries_static_cors_csrf_and_host_validation() {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let root = make_temp_root("security");

        rt.block_on(async {
            let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
            let port = listener.local_addr().unwrap().port();
            let shutdown_notify = Arc::new(Notify::new());
            let state = ServeState {
                root: root.clone(),
                port,
                legacy_port: 0,
                client: reqwest::Client::new(),
                shutdown: ShutdownControl::default(),
                shutdown_notify: shutdown_notify.clone(),
                db_progress: Arc::new(Mutex::new(DashboardDbBuildProgress::default())),
                db_write_mutex: Arc::new(AsyncMutex::new(())),
                file_write_mutex: Arc::new(AsyncMutex::new(())),
                active_row_streams: Arc::new(AtomicUsize::new(0)),
                card_image_prefetch: CardImagePrefetchController::default(),
                last_activity: Arc::new(Mutex::new(Instant::now())),
                idle_timeout: None,
            };
            let app = build_router(state);
            let server_notify = shutdown_notify.clone();
            let server = tokio::spawn(async move {
                axum::serve(listener, app)
                    .with_graceful_shutdown(async move {
                        server_notify.notified().await;
                    })
                    .await
                    .unwrap();
            });

            let client = reqwest::Client::new();
            let base = format!("http://127.0.0.1:{port}");

            // 1. Sensitive root files must NOT be served
            for blocked in [
                "/Settings.ini",
                "/HeartBeat.ini",
                "/Accounts/Saved/1/acc.xml",
                "/Accounts/Cards/.dashboard_ui_prefs.json",
            ] {
                let res = client.get(format!("{base}{blocked}")).send().await.unwrap();
                assert_eq!(res.status(), StatusCode::NOT_FOUND, "path {blocked} should be 404");
            }

            // 2. Allowed dashboard assets MUST be served, with NO wildcard CORS
            let html_res = client
                .get(format!("{base}/Accounts/Cards/card_database.html"))
                .header(header::ORIGIN, "https://evil.example")
                .send()
                .await
                .unwrap();
            assert_eq!(html_res.status(), StatusCode::OK);
            assert!(html_res.headers().get(header::ACCESS_CONTROL_ALLOW_ORIGIN).is_none());

            let img_res = client
                .get(format!("{base}/Helper/CardImageCache/sample.png"))
                .send()
                .await
                .unwrap();
            assert_eq!(img_res.status(), StatusCode::OK);
            assert_eq!(
                img_res
                    .headers()
                    .get(header::CACHE_CONTROL)
                    .and_then(|v| v.to_str().ok()),
                Some("public, max-age=31536000, immutable")
            );

            let missing_img_res = client
                .get(format!("{base}/Helper/CardImageCache/does_not_exist.png"))
                .send()
                .await
                .unwrap();
            assert_eq!(missing_img_res.status(), StatusCode::NOT_FOUND);
            assert!(missing_img_res.headers().get(header::CACHE_CONTROL).is_none());

            // 3. DNS rebinding: foreign Host header must be rejected with 403
            let rebind_res = client
                .get(format!("{base}/Accounts/Cards/card_database.html"))
                .header(header::HOST, format!("evil.example:{port}"))
                .send()
                .await
                .unwrap();
            assert_eq!(rebind_res.status(), StatusCode::FORBIDDEN);

            // 4. Cross-origin / cross-site mutating POST must be rejected with 403
            let csrf_origin = client
                .post(format!("{base}/__dashboard/shutdown"))
                .header(header::ORIGIN, "https://evil.example")
                .send()
                .await
                .unwrap();
            assert_eq!(csrf_origin.status(), StatusCode::FORBIDDEN);

            let csrf_fetch_site = client
                .post(format!("{base}/__dashboard/ui-prefs"))
                .header("sec-fetch-site", "cross-site")
                .header(header::CONTENT_TYPE, "application/json")
                .body(r#"{"theme":"light"}"#)
                .send()
                .await
                .unwrap();
            assert_eq!(csrf_fetch_site.status(), StatusCode::FORBIDDEN);

            // 5. Same-origin POST must succeed
            let ok_prefs = client
                .post(format!("{base}/__dashboard/ui-prefs"))
                .header(header::ORIGIN, format!("http://127.0.0.1:{port}"))
                .header("sec-fetch-site", "same-origin")
                .header(header::CONTENT_TYPE, "application/json")
                .body(r#"{"theme":"light"}"#)
                .send()
                .await
                .unwrap();
            assert_eq!(ok_prefs.status(), StatusCode::OK);

            // 6. Card-marks requires application/json Content-Type
            let bad_ct = client
                .post(format!("{base}/__dashboard/account-card-marks"))
                .header(header::ORIGIN, format!("http://127.0.0.1:{port}"))
                .header(header::CONTENT_TYPE, "text/plain")
                .body("{}")
                .send()
                .await
                .unwrap();
            assert_eq!(bad_ct.status(), StatusCode::UNSUPPORTED_MEDIA_TYPE);

            // 7. Splash screen ping allows loopback Origin only, not external Origin
            let splash_ping = client
                .get(format!("{base}/__dashboard/ping"))
                .header(header::ORIGIN, "http://127.0.0.1:55555")
                .send()
                .await
                .unwrap();
            assert_eq!(splash_ping.status(), StatusCode::NO_CONTENT);
            assert_eq!(
                splash_ping
                    .headers()
                    .get(header::ACCESS_CONTROL_ALLOW_ORIGIN)
                    .and_then(|v| v.to_str().ok()),
                Some("http://127.0.0.1:55555")
            );

            let evil_ping = client
                .get(format!("{base}/__dashboard/ping"))
                .header(header::ORIGIN, "https://evil.example")
                .send()
                .await
                .unwrap();
            assert_eq!(evil_ping.status(), StatusCode::NO_CONTENT);
            assert!(evil_ping.headers().get(header::ACCESS_CONTROL_ALLOW_ORIGIN).is_none());

            // 8. Graceful shutdown completes cleanly
            shutdown_notify.notify_waiters();
            server.await.unwrap();
        });

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn bloccoc_endpoints_and_lifecycle_work_without_ps1() {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let root = make_temp_root("bloccoc_api");

        // Setup MuMu fake tree + UTF-16 LE InjectAccount.ini + accounts/cards data
        let mumu_base = root.join("Netease");
        let vm_cfg_dir = mumu_base
            .join("MuMuPlayerGlobal-12.0")
            .join("vms")
            .join("MuMuPlayerGlobal-12.0-1")
            .join("configs");
        fs::create_dir_all(&vm_cfg_dir).unwrap();
        fs::write(
            vm_cfg_dir.join("extra_config.json"),
            r#"{"playerName":"1"}"#,
        )
        .unwrap();
        fs::write(
            vm_cfg_dir.join("vm_config.json"),
            r#"{"vm":{"nat":{"port_forward":{"adb":{"host_port":"16641"}}}}}"#,
        )
        .unwrap();

        let ini_path = root.join("Accounts").join("InjectAccount.ini");
        dashboard_api::update_inject_ini(
            &ini_path,
            &[
                ("folderPath", mumu_base.display().to_string()),
                ("winTitle", "1".to_owned()),
                (
                    "injectExtraFriendIDs",
                    "1234567890123456|invalid|9999888877776666".to_owned(),
                ),
            ],
        )
        .unwrap();
        // Verify UTF-16 LE BOM written
        let ini_bytes = fs::read(&ini_path).unwrap();
        assert!(ini_bytes.starts_with(&[0xFF, 0xFE]));

        // Preserves other sections when updating [UserSettings]
        let existing_other = "[OtherSection]\r\nkeepMe=42\r\n";
        let mut combined = vec![0xFFu8, 0xFE];
        for u in existing_other.encode_utf16() {
            combined.extend_from_slice(&u.to_le_bytes());
        }
        let ini_body = String::from_utf16_lossy(
            &ini_bytes[2..]
                .chunks_exact(2)
                .map(|c| u16::from_le_bytes([c[0], c[1]]))
                .collect::<Vec<u16>>(),
        );
        let full_ini = format!("{existing_other}{ini_body}");
        let mut encoded_full = vec![0xFFu8, 0xFE];
        for u in full_ini.encode_utf16() {
            encoded_full.extend_from_slice(&u.to_le_bytes());
        }
        fs::write(&ini_path, encoded_full).unwrap();
        dashboard_api::update_inject_ini(&ini_path, &[("fileName", "test_acc".to_owned())]).unwrap();
        let other = dashboard_api::read_ini_section(&ini_path, "OtherSection");
        assert_eq!(other.get("keepMe").map(String::as_str), Some("42"));
        let user_sec = dashboard_api::read_ini_section(&ini_path, "UserSettings");
        assert_eq!(user_sec.get("fileName").map(String::as_str), Some("test_acc"));
        assert_eq!(user_sec.get("winTitle").map(String::as_str), Some("1"));

        // XML lookup safety
        assert!(dashboard_api::find_account_xml(&root, "1", "../evil.xml").is_none());
        assert!(dashboard_api::find_account_xml(&root, "1", "*.xml").is_none());
        let acc_xml = root.join("Accounts").join("Saved").join("1").join("my_godpack.xml");
        fs::write(
            &acc_xml,
            r#"<map><string name="deviceAccount">abcdef0123456789</string></map>"#,
        )
        .unwrap();
        assert_eq!(
            dashboard_api::find_account_xml(&root, "1", "my_godpack.xml"),
            Some(acc_xml.clone())
        );
        assert_eq!(
            dashboard_api::find_account_xml(&root, "abcdef0123456789", ""),
            Some(acc_xml.clone())
        );

        // Account data fallback test
        fs::create_dir_all(root.join("Accounts").join("Cards").join("accounts")).unwrap();
        fs::write(
            root.join("Accounts")
                .join("Cards")
                .join("accounts")
                .join("abcdef0123456789.json"),
            r#"{"deviceAccount":"abcdef0123456789","metadata":{"packCount":3},"pulls":[],"registeredCards":[],"tradedCards":{},"sharedCards":{}}"#,
        )
        .unwrap();

        rt.block_on(async {
            let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
            let port = listener.local_addr().unwrap().port();
            let shutdown_notify = Arc::new(Notify::new());
            let state = ServeState {
                root: root.clone(),
                port,
                legacy_port: 0,
                client: reqwest::Client::new(),
                shutdown: ShutdownControl::default(),
                shutdown_notify: shutdown_notify.clone(),
                db_progress: Arc::new(Mutex::new(DashboardDbBuildProgress::default())),
                db_write_mutex: Arc::new(AsyncMutex::new(())),
                file_write_mutex: Arc::new(AsyncMutex::new(())),
                active_row_streams: Arc::new(AtomicUsize::new(0)),
                card_image_prefetch: CardImagePrefetchController::default(),
                last_activity: Arc::new(Mutex::new(Instant::now())),
                idle_timeout: Some(Duration::from_secs(1)),
            };
            spawn_shutdown_monitor(state.clone());
            let app = build_router(state);
            let server_notify = shutdown_notify.clone();
            let server = tokio::spawn(async move {
                axum::serve(listener, app)
                    .with_graceful_shutdown(async move {
                        server_notify.notified().await;
                    })
                    .await
                    .unwrap();
            });

            let client = reqwest::Client::new();
            let base = format!("http://127.0.0.1:{port}");

            async fn resp_json(res: reqwest::Response) -> Value {
                let bytes = res.bytes().await.unwrap();
                serde_json::from_slice(&bytes).unwrap()
            }

            // Wishlist GET default -> POST dedup/validation -> GET saved
            let w0 = resp_json(
                client
                    .get(format!("{base}/__dashboard/wishlist"))
                    .send()
                    .await
                    .unwrap(),
            )
            .await;
            assert_eq!(w0["ok"], json!(true));
            assert_eq!(w0["cards"], json!([]));

            let w_post = resp_json(
                client
                    .post(format!("{base}/__dashboard/wishlist"))
                    .header(header::CONTENT_TYPE, "application/json")
                    .body(r#"{"cards":["PK_10_000010_00",{"id":"TR_20_000123","name":"Professor"},{"id":"PK_10_000010_00","name":"Dup"},"bad_id"]}"#)
                    .send()
                    .await
                    .unwrap(),
            )
            .await;
            assert_eq!(w_post["ok"], json!(true));
            assert_eq!(w_post["count"], json!(2));

            let w1 = resp_json(
                client
                    .get(format!("{base}/__dashboard/wishlist"))
                    .send()
                    .await
                    .unwrap(),
            )
            .await;
            assert_eq!(w1["cards"].as_array().unwrap().len(), 2);

            // Instances & settings-friend-id
            let inst = resp_json(
                client
                    .get(format!("{base}/__dashboard/instances"))
                    .send()
                    .await
                    .unwrap(),
            )
            .await;
            assert_eq!(inst["ok"], json!(true));
            assert_eq!(inst["defaultInstance"], json!("1"));
            assert_eq!(
                inst["instances"].as_array().unwrap()[0]["adbPort"],
                json!(16641)
            );
            assert_eq!(
                inst["favoriteFriendIds"],
                json!("1234567890123456,9999888877776666")
            );

            let friend_res = resp_json(
                client
                    .get(format!("{base}/__dashboard/settings-friend-id"))
                    .send()
                    .await
                    .unwrap(),
            )
            .await;
            assert_eq!(friend_res["ok"], json!(true));
            assert_eq!(
                friend_res["injectSelectedFriendIds"],
                json!("1234567890123456,9999888877776666")
            );

            // Card images status & stop
            let img_status = resp_json(
                client
                    .get(format!("{base}/__dashboard/card-images/status"))
                    .send()
                    .await
                    .unwrap(),
            )
            .await;
            assert_eq!(img_status["ok"], json!(true));
            assert_eq!(img_status["running"], json!(false));

            let img_stop = client
                .post(format!("{base}/__dashboard/card-images/prefetch/stop"))
                .send()
                .await
                .unwrap();
            assert_eq!(img_stop.status(), StatusCode::OK);

            // Accounts data endpoint
            let acc_data = resp_json(
                client
                    .get(format!("{base}/__dashboard/accounts-data"))
                    .send()
                    .await
                    .unwrap(),
            )
            .await;
            assert_eq!(acc_data["ok"], json!(true));
            assert_eq!(acc_data["accountCount"], json!(1));

            // ui-prefs hardening: invalid language rejected back to en_US, 415 on non-JSON, 413 on >64KB
            let prefs_res = resp_json(
                client
                    .post(format!("{base}/__dashboard/ui-prefs"))
                    .header(header::CONTENT_TYPE, "application/json")
                    .body(r#"{"language":"<script>alert(1)</script>","theme":"light"}"#)
                    .send()
                    .await
                    .unwrap(),
            )
            .await;
            assert_eq!(prefs_res["language"], json!("en_US"));
            assert_eq!(prefs_res["theme"], json!("light"));

            let bad_ct = client
                .post(format!("{base}/__dashboard/ui-prefs"))
                .header(header::CONTENT_TYPE, "text/plain")
                .body("{}")
                .send()
                .await
                .unwrap();
            assert_eq!(bad_ct.status(), StatusCode::UNSUPPORTED_MEDIA_TYPE);

            let huge_body = format!("{{\"theme\":\"dark\",\"pad\":\"{}\"}}", "x".repeat(70_000));
            let too_big = client
                .post(format!("{base}/__dashboard/ui-prefs"))
                .header(header::CONTENT_TYPE, "application/json")
                .body(huge_body)
                .send()
                .await
                .unwrap();
            assert_eq!(too_big.status(), StatusCode::PAYLOAD_TOO_LARGE);

            // Unknown /__dashboard route returns 404 JSON when legacy_port == 0
            let unknown_res = client
                .get(format!("{base}/__dashboard/does-not-exist"))
                .send()
                .await
                .unwrap();
            assert_eq!(unknown_res.status(), StatusCode::NOT_FOUND);

            // Idle timeout (1s) triggers graceful server shutdown automatically
            tokio::time::timeout(Duration::from_secs(4), server)
                .await
                .expect("server should shut down automatically on idle timeout")
                .unwrap();
        });

        let _ = fs::remove_dir_all(&root);
    }
}
