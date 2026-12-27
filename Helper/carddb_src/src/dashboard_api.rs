use anyhow::{Context, Result};
use axum::{
    body::Body,
    extract::{Request, State},
    http::{header, StatusCode},
    response::{IntoResponse, Response},
};
use chrono::Utc;
use serde::Serialize;
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command as ProcessCommand;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use tokio::sync::Semaphore;

use crate::dashboard_serve::{json_error_response, json_response, json_response_with_status, AppError, ServeState};

const CARD_IMAGE_BASE_URL: &str = "https://leanny.github.io/pocket_tcg_resources/img/M/US";
const DEFAULT_MUMU_BASE: &str = r"C:\Program Files\Netease";
const MUMU_SUBDIR_CANDIDATES: [&str; 8] = [
    "MuMu",
    "MuMuPlayerGlobal-12.0",
    "MuMuPlayerGlobal",
    "MuMuPlayer-12.0",
    "MuMu Player 12",
    "MuMuPlayer",
    "MuMuPlayer-12",
    "MuMuPlayer12",
];

#[cfg(windows)]
mod win_shell {
    use anyhow::Result;
    use std::ffi::OsStr;
    use std::os::windows::ffi::OsStrExt;

    #[link(name = "shell32")]
    extern "system" {
        fn ShellExecuteW(
            hwnd: isize,
            lp_operation: *const u16,
            lp_file: *const u16,
            lp_parameters: *const u16,
            lp_directory: *const u16,
            n_show_cmd: i32,
        ) -> isize;
    }

    pub fn open_target(target: &str) -> Result<()> {
        let op: Vec<u16> = OsStr::new("open").encode_wide().chain(Some(0)).collect();
        let file: Vec<u16> = OsStr::new(target).encode_wide().chain(Some(0)).collect();
        let rc = unsafe {
            ShellExecuteW(
                0,
                op.as_ptr(),
                file.as_ptr(),
                std::ptr::null(),
                std::ptr::null(),
                1,
            )
        };
        if rc <= 32 {
            anyhow::bail!("ShellExecuteW failed with code {rc} for '{target}'");
        }
        Ok(())
    }
}

pub(crate) fn shell_open_target(target: &str) -> Result<()> {
    #[cfg(windows)]
    {
        win_shell::open_target(target)
    }
    #[cfg(not(windows))]
    {
        anyhow::bail!("Shell open is only supported on Windows (target: {target})")
    }
}

/// Shared JSON request body parser enforcing Content-Type, max size (413), empty policy, and valid JSON.
pub(crate) async fn read_json_body(
    request: Request<Body>,
    max_bytes: usize,
    allow_empty: bool,
) -> std::result::Result<Option<Value>, Response> {
    let is_json_ct = request
        .headers()
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .is_some_and(|ct| ct.trim().to_ascii_lowercase().starts_with("application/json"));

    if !allow_empty && !is_json_ct {
        return Err(json_error_response(
            StatusCode::UNSUPPORTED_MEDIA_TYPE,
            "Content-Type must be application/json.",
        ));
    }

    let body = match axum::body::to_bytes(request.into_body(), max_bytes).await {
        Ok(bytes) => bytes,
        Err(err) => {
            let msg = err.to_string().to_ascii_lowercase();
            if msg.contains("length limit") {
                return Err(json_error_response(
                    StatusCode::PAYLOAD_TOO_LARGE,
                    "Request body too large.",
                ));
            }
            return Err(json_error_response(
                StatusCode::BAD_REQUEST,
                "Could not read request body.",
            ));
        }
    };

    if body.iter().all(|b| b.is_ascii_whitespace()) {
        if allow_empty {
            return Ok(None);
        }
        return Err(json_error_response(
            StatusCode::BAD_REQUEST,
            "Empty request body.",
        ));
    }

    if !is_json_ct {
        return Err(json_error_response(
            StatusCode::UNSUPPORTED_MEDIA_TYPE,
            "Content-Type must be application/json.",
        ));
    }

    match serde_json::from_slice::<Value>(&body) {
        Ok(value) => Ok(Some(value)),
        Err(_) => Err(json_error_response(
            StatusCode::BAD_REQUEST,
            "Invalid JSON body.",
        )),
    }
}

fn is_valid_wishlist_card_id(card_id: &str) -> bool {
    // Matches ^(PK|TR)_\d{2}_\d{6}(_\d{2})?$
    let bytes = card_id.as_bytes();
    let prefix_ok = bytes.starts_with(b"PK_") || bytes.starts_with(b"TR_");
    if !prefix_ok {
        return false;
    }
    if bytes.len() == 12 {
        return bytes[3..5].iter().all(|b| b.is_ascii_digit())
            && bytes[5] == b'_'
            && bytes[6..12].iter().all(|b| b.is_ascii_digit());
    }
    if bytes.len() == 15 {
        return bytes[3..5].iter().all(|b| b.is_ascii_digit())
            && bytes[5] == b'_'
            && bytes[6..12].iter().all(|b| b.is_ascii_digit())
            && bytes[12] == b'_'
            && bytes[13..15].iter().all(|b| b.is_ascii_digit());
    }
    false
}

fn wishlist_path(root: &Path) -> PathBuf {
    crate::cards_dir(root).join("wishlist.json")
}

pub(crate) async fn get_wishlist(State(state): State<ServeState>) -> Result<Response, AppError> {
    let root = state.root.clone();
    let result = tokio::task::spawn_blocking(move || -> Result<Response> {
        let path = wishlist_path(&root);
        if !path.is_file() {
            return Ok(json_response(json!({
                "ok": true,
                "version": 1,
                "updatedAt": "",
                "cards": [],
            })));
        }
        let text = fs::read_to_string(&path)
            .with_context(|| format!("Failed to read wishlist.json at {:?}", path))?;
        let trimmed = text.trim_start_matches('\u{feff}');
        Ok((
            StatusCode::OK,
            [(header::CONTENT_TYPE, "application/json; charset=utf-8")],
            trimmed.to_owned(),
        )
            .into_response())
    })
    .await
    .context("wishlist read join failed")??;
    Ok(result)
}

pub(crate) async fn post_wishlist(
    State(state): State<ServeState>,
    request: Request<Body>,
) -> Result<Response, AppError> {
    let payload = match read_json_body(request, 2 * 1024 * 1024, false).await {
        Ok(Some(val)) => val,
        Ok(None) => {
            return Ok(json_error_response(
                StatusCode::BAD_REQUEST,
                "Empty request body.",
            ))
        }
        Err(resp) => return Ok(resp),
    };

    let Some(cards_val) = payload.get("cards") else {
        return Ok(json_error_response(
            StatusCode::BAD_REQUEST,
            "Missing 'cards' field.",
        ));
    };
    if cards_val.is_null() {
        return Ok(json_error_response(
            StatusCode::BAD_REQUEST,
            "Missing 'cards' field.",
        ));
    }

    let mut normalized = Vec::new();
    let mut seen = HashSet::new();
    let entries: Vec<&Value> = match cards_val.as_array() {
        Some(arr) => arr.iter().collect(),
        None => vec![cards_val],
    };

    for entry in entries {
        let (raw_id, name) = if let Some(s) = entry.as_str() {
            (s, String::new())
        } else if let Some(obj) = entry.as_object() {
            let id = obj.get("id").and_then(Value::as_str).unwrap_or("");
            let nm = obj
                .get("name")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            (id, nm)
        } else {
            continue;
        };
        let card_id = raw_id.trim();
        if card_id.is_empty() || !is_valid_wishlist_card_id(card_id) {
            continue;
        }
        if !seen.insert(card_id.to_owned()) {
            continue;
        }
        normalized.push(json!({
            "id": card_id,
            "name": name,
        }));
    }

    let _guard = state.file_write_mutex.lock().await;
    let root = state.root.clone();
    let count = normalized.len();
    let out_payload = json!({
        "version": 1,
        "updatedAt": Utc::now().to_rfc3339(),
        "cards": normalized,
    });
    let path_str = tokio::task::spawn_blocking(move || -> Result<String> {
        let path = wishlist_path(&root);
        let bytes = serde_json::to_vec_pretty(&out_payload)
            .context("Failed to serialize wishlist.json")?;
        crate::write_file_atomic(&path, &bytes)
            .with_context(|| format!("Failed to write wishlist.json to {:?}", path))?;
        Ok(path.display().to_string())
    })
    .await
    .context("wishlist write join failed")??;

    Ok(json_response(json!({
        "ok": true,
        "count": count,
        "path": path_str,
    })))
}

fn decode_ini_bytes(bytes: &[u8]) -> String {
    if bytes.starts_with(&[0xFF, 0xFE]) {
        let words: Vec<u16> = bytes[2..]
            .chunks_exact(2)
            .map(|c| u16::from_le_bytes([c[0], c[1]]))
            .collect();
        return String::from_utf16_lossy(&words);
    }
    if bytes.starts_with(&[0xFE, 0xFF]) {
        let words: Vec<u16> = bytes[2..]
            .chunks_exact(2)
            .map(|c| u16::from_be_bytes([c[0], c[1]]))
            .collect();
        return String::from_utf16_lossy(&words);
    }
    let utf8_bytes = bytes.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(bytes);
    String::from_utf8_lossy(utf8_bytes).into_owned()
}

pub(crate) fn read_ini_section(path: &Path, section: &str) -> BTreeMap<String, String> {
    let mut map = BTreeMap::new();
    let Ok(bytes) = fs::read(path) else {
        return map;
    };
    let text = decode_ini_bytes(&bytes);
    let mut current_section = String::new();
    for raw_line in text.lines() {
        let trimmed = raw_line.trim();
        if trimmed.is_empty() || trimmed.starts_with(';') || trimmed.starts_with('#') {
            continue;
        }
        if trimmed.starts_with('[') && trimmed.ends_with(']') && trimmed.len() >= 2 {
            current_section = trimmed[1..trimmed.len() - 1].to_owned();
            continue;
        }
        if !current_section.eq_ignore_ascii_case(section) {
            continue;
        }
        if let Some((k, v)) = raw_line.split_once('=') {
            let key = k.trim();
            if !key.is_empty() && !key.starts_with(';') {
                map.insert(key.to_owned(), v.trim().to_owned());
            }
        }
    }
    map
}

fn encode_utf16_le_bom(lines: &[String]) -> Vec<u8> {
    let text = if lines.is_empty() {
        String::new()
    } else {
        let mut s = lines.join("\r\n");
        s.push_str("\r\n");
        s
    };
    let mut out = Vec::with_capacity(2 + text.len() * 2);
    out.extend_from_slice(&[0xFF, 0xFE]);
    for unit in text.encode_utf16() {
        out.extend_from_slice(&unit.to_le_bytes());
    }
    out
}

pub(crate) fn update_inject_ini(ini_path: &Path, updates: &[(&str, String)]) -> Result<()> {
    let existing_lines: Vec<String> = if ini_path.is_file() {
        let bytes = fs::read(ini_path)
            .with_context(|| format!("Failed to read {:?}", ini_path))?;
        decode_ini_bytes(&bytes)
            .lines()
            .map(|l| l.trim_end_matches('\r').to_owned())
            .collect()
    } else {
        Vec::new()
    };

    let mut remaining: Vec<(&str, &str)> =
        updates.iter().map(|(k, v)| (*k, v.as_str())).collect();
    let mut output: Vec<String> = Vec::with_capacity(existing_lines.len() + updates.len() + 2);
    let mut current_section = String::new();
    let mut user_settings_seen = false;

    for line in &existing_lines {
        let trimmed = line.trim();
        if trimmed.starts_with('[') && trimmed.ends_with(']') && trimmed.len() >= 2 {
            if current_section.eq_ignore_ascii_case("UserSettings") {
                for (k, v) in remaining.drain(..) {
                    output.push(format!("{k}={v}"));
                }
            }
            current_section = trimmed[1..trimmed.len() - 1].to_owned();
            if current_section.eq_ignore_ascii_case("UserSettings") {
                user_settings_seen = true;
            }
            output.push(line.clone());
            continue;
        }

        if current_section.eq_ignore_ascii_case("UserSettings") {
            if let Some((raw_k, _)) = line.split_once('=') {
                let key = raw_k.trim();
                if !key.is_empty() && !key.starts_with(';') {
                    if let Some(pos) = remaining.iter().position(|(uk, _)| *uk == key) {
                        let (k, v) = remaining.remove(pos);
                        output.push(format!("{k}={v}"));
                        continue;
                    }
                }
            }
        }

        output.push(line.clone());
    }

    if !user_settings_seen {
        output.push("[UserSettings]".to_owned());
    }
    for (k, v) in remaining {
        output.push(format!("{k}={v}"));
    }

    let encoded = encode_utf16_le_bom(&output);
    crate::write_file_atomic(ini_path, &encoded)
        .with_context(|| format!("Failed to write {:?}", ini_path))
}

pub(crate) fn normalize_inject_extra_friend_ids_text(text: &str) -> String {
    if text.trim().is_empty() {
        return String::new();
    }
    let parts: Vec<String> = text
        .split(|c: char| c == ',' || c == '|' || c == '\r' || c == '\n' || c == '\t')
        .map(|part| {
            part.trim()
                .chars()
                .filter(|c| !matches!(c, '=' | '[' | ']' | '\r' | '\n'))
                .collect::<String>()
        })
        .filter(|cleaned| cleaned.len() == 16 && cleaned.bytes().all(|b| b.is_ascii_digit()))
        .collect();
    parts.join(",")
}

#[derive(Debug, Clone, Default)]
pub(crate) struct InjectFriendSettings {
    pub favorite_friend_ids: String,
    pub favorite_friend_labels: String,
    pub inject_selected_friend_ids: String,
    pub inject_extra_friend_ids: String,
}

pub(crate) fn get_inject_friend_settings_from_ini(ini_path: &Path) -> InjectFriendSettings {
    let settings = read_ini_section(ini_path, "UserSettings");
    let inject_extra_friend_ids = settings
        .get("injectExtraFriendIDs")
        .map(|s| normalize_inject_extra_friend_ids_text(s))
        .unwrap_or_default();

    let mut favorite_friend_ids = settings
        .get("favoriteFriendIDs")
        .map(|s| normalize_inject_extra_friend_ids_text(s))
        .unwrap_or_default();
    if favorite_friend_ids.trim().is_empty() && !inject_extra_friend_ids.trim().is_empty() {
        favorite_friend_ids = inject_extra_friend_ids.clone();
    }

    let mut inject_selected_friend_ids = settings
        .get("injectSelectedFriendIDs")
        .map(|s| normalize_inject_extra_friend_ids_text(s))
        .unwrap_or_default();
    if inject_selected_friend_ids.trim().is_empty() && !inject_extra_friend_ids.trim().is_empty() {
        inject_selected_friend_ids = inject_extra_friend_ids.clone();
    }

    let favorite_friend_labels = settings
        .get("favoriteFriendLabels")
        .cloned()
        .unwrap_or_default();

    InjectFriendSettings {
        favorite_friend_ids,
        favorite_friend_labels,
        inject_selected_friend_ids,
        inject_extra_friend_ids,
    }
}

struct MumuFolderResolution {
    path: String,
    source: &'static str,
    inject_settings: BTreeMap<String, String>,
}

fn resolve_mumu_base_folder(inject_ini: &Path, settings_ini: &Path) -> MumuFolderResolution {
    let inject_settings = read_ini_section(inject_ini, "UserSettings");
    let settings_tools = read_ini_section(settings_ini, "ToolsAndSystem");

    let mut candidates: Vec<(String, &'static str)> = Vec::new();
    if let Some(p) = inject_settings
        .get("folderPath")
        .filter(|s| !s.trim().is_empty())
    {
        candidates.push((p.clone(), "Accounts\\InjectAccount.ini"));
    }
    if let Some(p) = settings_tools
        .get("folderPath")
        .filter(|s| !s.trim().is_empty())
    {
        candidates.push((p.clone(), "Settings.ini"));
    }
    candidates.push((DEFAULT_MUMU_BASE.to_owned(), "default"));

    for (path, source) in &candidates {
        if Path::new(path).is_dir() {
            return MumuFolderResolution {
                path: path.clone(),
                source,
                inject_settings,
            };
        }
    }

    let (fallback_path, fallback_source) = candidates
        .into_iter()
        .next()
        .unwrap_or_else(|| (DEFAULT_MUMU_BASE.to_owned(), "default"));
    MumuFolderResolution {
        path: fallback_path,
        source: fallback_source,
        inject_settings,
    }
}

fn resolve_mumu_folder(base_folder: &Path) -> Option<PathBuf> {
    if base_folder.join("vms").is_dir() {
        return Some(base_folder.to_path_buf());
    }
    for candidate in MUMU_SUBDIR_CANDIDATES {
        let p = base_folder.join(candidate);
        if p.is_dir() {
            return Some(p);
        }
    }
    None
}

fn extract_mumu_player_name(content: &str) -> Option<String> {
    if let Ok(parsed) = serde_json::from_str::<Value>(content.trim_start_matches('\u{feff}')) {
        if let Some(name) = parsed
            .get("playerName")
            .and_then(Value::as_str)
            .map(|s| s.to_owned())
        {
            return Some(name);
        }
        if let Some(name) = parsed
            .pointer("/customer/playerName")
            .and_then(Value::as_str)
            .map(|s| s.to_owned())
        {
            return Some(name);
        }
    }
    extract_quoted_json_field(content, "playerName")
}

fn extract_mumu_host_port(content: &str) -> Option<u16> {
    if let Ok(parsed) = serde_json::from_str::<Value>(content.trim_start_matches('\u{feff}')) {
        if let Some(v) = parsed.pointer("/vm/nat/port_forward/adb/host_port") {
            if let Some(s) = v.as_str() {
                if let Ok(n) = s.trim().parse::<u16>() {
                    return Some(n);
                }
            } else if let Some(n) = v.as_u64().and_then(|n| u16::try_from(n).ok()) {
                return Some(n);
            }
        }
    }
    extract_quoted_json_field(content, "host_port")
        .and_then(|s| s.trim().parse::<u16>().ok())
}

fn extract_quoted_json_field(content: &str, key: &str) -> Option<String> {
    let needle = format!("\"{key}\"");
    let idx = content.find(&needle)?;
    let rest = content[idx + needle.len()..].trim_start();
    let rest = rest.strip_prefix(':')?.trim_start();
    let rest = rest.strip_prefix('"')?;
    let end = rest.find('"')?;
    Some(rest[..end].to_owned())
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct MumuInstanceEntry {
    name: String,
    vm: String,
    adb_port: Option<u16>,
}

fn scan_mumu_instances(base_folder: &Path) -> Vec<MumuInstanceEntry> {
    let mut instances = Vec::new();
    let Some(mumu_folder) = resolve_mumu_folder(base_folder) else {
        return instances;
    };
    let vms_root = mumu_folder.join("vms");
    let Ok(entries) = fs::read_dir(&vms_root) else {
        return instances;
    };
    let mut vm_dirs: Vec<(String, PathBuf)> = entries
        .filter_map(|e| e.ok())
        .filter_map(|e| {
            let path = e.path();
            if path.is_dir() {
                Some((e.file_name().to_string_lossy().into_owned(), path))
            } else {
                None
            }
        })
        .collect();
    vm_dirs.sort_by(|a, b| a.0.cmp(&b.0));

    for (vm_name, vm_path) in vm_dirs {
        let extra = vm_path.join("configs").join("extra_config.json");
        let Ok(content) = fs::read_to_string(&extra) else {
            continue;
        };
        let Some(name) = extract_mumu_player_name(&content) else {
            continue;
        };
        if name.trim().is_empty() {
            continue;
        }
        let vm_cfg = vm_path.join("configs").join("vm_config.json");
        let adb_port = fs::read_to_string(&vm_cfg)
            .ok()
            .and_then(|vm_content| extract_mumu_host_port(&vm_content));
        instances.push(MumuInstanceEntry {
            name,
            vm: vm_name,
            adb_port,
        });
    }
    instances
}

pub(crate) async fn get_instances(State(state): State<ServeState>) -> Result<Response, AppError> {
    let root = state.root.clone();
    let resp = tokio::task::spawn_blocking(move || -> Response {
        let accounts_dir = root.join("Accounts");
        let ini_path = accounts_dir.join("InjectAccount.ini");
        let settings_path = root.join("Settings.ini");
        let resolved = resolve_mumu_base_folder(&ini_path, &settings_path);
        let base_path = Path::new(&resolved.path);
        if !base_path.is_dir() {
            return json_error_response(
                StatusCode::NOT_FOUND,
                "MuMu base folder not found. Checked Accounts\\InjectAccount.ini, Settings.ini [ToolsAndSystem] folderPath, and the default C:\\Program Files\\Netease.",
            );
        }
        let instances = scan_mumu_instances(base_path);
        let friend_settings = get_inject_friend_settings_from_ini(&ini_path);
        let default_instance = resolved
            .inject_settings
            .get("winTitle")
            .cloned()
            .unwrap_or_default();
        json_response(json!({
            "ok": true,
            "folderPath": resolved.path,
            "folderPathSource": resolved.source,
            "defaultInstance": default_instance,
            "injectExtraFriendIds": friend_settings.inject_extra_friend_ids,
            "favoriteFriendIds": friend_settings.favorite_friend_ids,
            "favoriteFriendLabels": friend_settings.favorite_friend_labels,
            "injectSelectedFriendIds": friend_settings.inject_selected_friend_ids,
            "instances": instances,
        }))
    })
    .await
    .context("instances lookup join failed")?;
    Ok(resp)
}

pub(crate) async fn get_settings_friend_id(
    State(state): State<ServeState>,
) -> Result<Response, AppError> {
    let root = state.root.clone();
    let payload = tokio::task::spawn_blocking(move || {
        let ini_path = root.join("Accounts").join("InjectAccount.ini");
        let friend_settings = get_inject_friend_settings_from_ini(&ini_path);
        json!({
            "ok": true,
            "favoriteFriendIds": friend_settings.favorite_friend_ids,
            "favoriteFriendLabels": friend_settings.favorite_friend_labels,
            "injectSelectedFriendIds": friend_settings.inject_selected_friend_ids,
        })
    })
    .await
    .context("settings-friend-id join failed")?;
    Ok(json_response(payload))
}

pub(crate) async fn post_launch_instance(
    State(state): State<ServeState>,
    request: Request<Body>,
) -> Result<Response, AppError> {
    let payload = match read_json_body(request, 64 * 1024, false).await {
        Ok(Some(val)) => val,
        Ok(None) => {
            return Ok(json_error_response(
                StatusCode::BAD_REQUEST,
                "Empty request body.",
            ))
        }
        Err(resp) => return Ok(resp),
    };

    let name = payload
        .get("name")
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_owned();
    if name.trim().is_empty() {
        return Ok(json_error_response(
            StatusCode::BAD_REQUEST,
            "Missing 'name'.",
        ));
    }
    if name.chars().any(|c| matches!(c, '\r' | '\n' | '=' | '[' | ']' | '"')) {
        return Ok(json_error_response(
            StatusCode::BAD_REQUEST,
            "Invalid characters in instance name.",
        ));
    }

    let root = state.root.clone();
    let resp = tokio::task::spawn_blocking(move || -> Response {
        let accounts_dir = root.join("Accounts");
        let ini_path = accounts_dir.join("InjectAccount.ini");
        let settings_path = root.join("Settings.ini");
        let resolved = resolve_mumu_base_folder(&ini_path, &settings_path);
        let Some(mumu_folder) = resolve_mumu_folder(Path::new(&resolved.path)) else {
            return json_error_response(
                StatusCode::NOT_FOUND,
                &format!("MuMu folder not found under {}.", resolved.path),
            );
        };

        let matched = scan_mumu_instances(&mumu_folder)
            .into_iter()
            .find(|entry| entry.name == name);
        let Some(vm_entry) = matched else {
            return json_error_response(
                StatusCode::NOT_FOUND,
                &format!("Could not resolve instance number for '{name}'."),
            );
        };
        let instance_num = vm_entry
            .vm
            .rsplit('-')
            .next()
            .filter(|s| !s.is_empty())
            .unwrap_or(&vm_entry.vm)
            .to_owned();

        let mut mumu_exe = mumu_folder.join("shell").join("MuMuPlayer.exe");
        if !mumu_exe.is_file() {
            mumu_exe = mumu_folder.join("nx_main").join("MuMuNxMain.exe");
        }
        if !mumu_exe.is_file() {
            return json_error_response(
                StatusCode::NOT_FOUND,
                &format!("MuMuPlayer.exe not found in {}.", mumu_folder.display()),
            );
        }

        let work_dir = mumu_exe.parent().unwrap_or(&mumu_folder);
        if let Err(err) = ProcessCommand::new(&mumu_exe)
            .args(["-v", &instance_num])
            .current_dir(work_dir)
            .spawn()
        {
            return json_error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                &format!("Failed to launch: {err}"),
            );
        }

        json_response(json!({
            "ok": true,
            "name": name,
            "vm": vm_entry.vm,
            "instance": instance_num,
        }))
    })
    .await
    .context("launch-instance join failed")?;
    Ok(resp)
}

fn collect_xml_files_recursive(dir: &Path, out: &mut Vec<PathBuf>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            collect_xml_files_recursive(&path, out);
        } else if path
            .extension()
            .and_then(|e| e.to_str())
            .is_some_and(|e| e.eq_ignore_ascii_case("xml"))
        {
            out.push(path);
        }
    }
}

fn xml_modified_nanos(path: &Path) -> u128 {
    fs::metadata(path)
        .and_then(|m| m.modified())
        .ok()
        .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
        .map(|d| d.as_nanos())
        .unwrap_or(0)
}

fn extract_xml_device_account(path: &Path) -> String {
    let Ok(content) = fs::read_to_string(path) else {
        return String::new();
    };
    let lower = content.to_ascii_lowercase();
    let mut cursor = 0usize;
    while let Some(rel) = lower[cursor..].find("<string") {
        let start = cursor + rel;
        let Some(gt_rel) = lower[start..].find('>') else {
            break;
        };
        let tag_header = &lower[start..start + gt_rel];
        if tag_header.contains("name=\"deviceaccount\"") || tag_header.contains("name='deviceaccount'") {
            let value_start = start + gt_rel + 1;
            if let Some(end_rel) = lower[value_start..].find("</string>") {
                return content[value_start..value_start + end_rel].trim().to_owned();
            }
        }
        cursor = start + gt_rel + 1;
    }
    String::new()
}

pub(crate) fn find_account_xml(root: &Path, account: &str, file_name: &str) -> Option<PathBuf> {
    let saved_root = root.join("Accounts").join("Saved");
    if !saved_root.is_dir() {
        return None;
    }

    if !file_name.trim().is_empty() {
        if file_name
            .chars()
            .any(|c| matches!(c, '\\' | '/' | ':' | '*' | '?' | '"' | '<' | '>' | '|'))
            || file_name.contains("..")
        {
            return None;
        }
        let stem = if file_name.len() >= 4 && file_name[file_name.len() - 4..].eq_ignore_ascii_case(".xml") {
            &file_name[..file_name.len() - 4]
        } else {
            file_name
        };

        if !stem.trim().is_empty() {
            let exact_name_lower = format!("{stem}.xml").to_ascii_lowercase();
            let stem_lower = stem.to_ascii_lowercase();

            let resolve_in = |dir: &Path| -> Option<PathBuf> {
                if !dir.is_dir() {
                    return None;
                }
                let mut files = Vec::new();
                collect_xml_files_recursive(dir, &mut files);
                files.sort_by(|a, b| a.to_string_lossy().cmp(&b.to_string_lossy()));
                if let Some(exact) = files.iter().find(|p| {
                    p.file_name()
                        .and_then(|n| n.to_str())
                        .is_some_and(|n| n.to_ascii_lowercase() == exact_name_lower)
                }) {
                    return Some(exact.clone());
                }
                let mut fuzzy: Vec<(u128, PathBuf)> = files
                    .into_iter()
                    .filter(|p| {
                        p.file_stem()
                            .and_then(|n| n.to_str())
                            .is_some_and(|n| n.to_ascii_lowercase().contains(&stem_lower))
                    })
                    .map(|p| (xml_modified_nanos(&p), p))
                    .collect();
                fuzzy.sort_by(|a, b| b.0.cmp(&a.0));
                fuzzy.into_iter().next().map(|(_, p)| p)
            };

            let valid_folder = (1..=32).contains(&account.len())
                && account
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-');
            if valid_folder {
                if let Some(hit) = resolve_in(&saved_root.join(account)) {
                    return Some(hit);
                }
            }
            if let Some(hit) = resolve_in(&saved_root) {
                return Some(hit);
            }
        }
    }

    if account.trim().is_empty() {
        return None;
    }

    let mut all_xmls = Vec::new();
    collect_xml_files_recursive(&saved_root, &mut all_xmls);
    let mut ranked: Vec<(u128, PathBuf)> = all_xmls
        .into_iter()
        .map(|p| (xml_modified_nanos(&p), p))
        .collect();
    ranked.sort_by(|a, b| b.0.cmp(&a.0));
    for (_, path) in ranked {
        if extract_xml_device_account(&path) == account {
            return Some(path);
        }
    }
    None
}

fn resolve_autohotkey_exe() -> Option<PathBuf> {
    let pf = std::env::var_os("ProgramFiles").unwrap_or_else(|| r"C:\Program Files".into());
    let pf86 = std::env::var_os("ProgramFiles(x86)")
        .unwrap_or_else(|| r"C:\Program Files (x86)".into());
    let candidates = [
        PathBuf::from(&pf).join("AutoHotkey").join("AutoHotkey.exe"),
        PathBuf::from(&pf)
            .join("AutoHotkey")
            .join("v1.1")
            .join("AutoHotkeyU64.exe"),
        PathBuf::from(&pf).join("AutoHotkey").join("AutoHotkeyU64.exe"),
        PathBuf::from(&pf86).join("AutoHotkey").join("AutoHotkey.exe"),
    ];
    candidates.into_iter().find(|p| p.is_file())
}

pub(crate) async fn post_inject(
    State(state): State<ServeState>,
    request: Request<Body>,
) -> Result<Response, AppError> {
    let payload = match read_json_body(request, 256 * 1024, false).await {
        Ok(Some(val)) => val,
        Ok(None) => {
            return Ok(json_error_response(
                StatusCode::BAD_REQUEST,
                "Empty request body.",
            ))
        }
        Err(resp) => return Ok(resp),
    };

    let account = payload
        .get("account")
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_owned();
    let file_name = payload
        .get("fileName")
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_owned();
    let win_title = payload
        .get("winTitle")
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_owned();
    let send_friend_request = payload
        .get("sendFriendRequest")
        .and_then(Value::as_bool)
        .unwrap_or(false);

    let mut selected_friend_ids = payload
        .get("selectedFriendIds")
        .and_then(Value::as_str)
        .map(normalize_inject_extra_friend_ids_text)
        .unwrap_or_default();
    if selected_friend_ids.trim().is_empty() {
        selected_friend_ids = payload
            .get("injectExtraFriendIds")
            .and_then(Value::as_str)
            .map(normalize_inject_extra_friend_ids_text)
            .unwrap_or_default();
    }
    let favorite_friend_ids = payload
        .get("favoriteFriendIds")
        .and_then(Value::as_str)
        .map(normalize_inject_extra_friend_ids_text)
        .unwrap_or_default();
    let favorite_labels_prop = payload.get("favoriteFriendLabels");
    let favorite_friend_labels = favorite_labels_prop
        .and_then(Value::as_str)
        .map(|s| {
            s.replace(['\r', '\n', '='], " ")
                .trim()
                .to_owned()
        });

    if account.trim().is_empty() {
        return Ok(json_error_response(
            StatusCode::BAD_REQUEST,
            "The 'account' field is required.",
        ));
    }
    if !win_title.trim().is_empty()
        && win_title
            .chars()
            .any(|c| matches!(c, '\r' | '\n' | '=' | '[' | ']'))
    {
        return Ok(json_error_response(
            StatusCode::BAD_REQUEST,
            "Invalid winTitle.",
        ));
    }

    let _guard = state.file_write_mutex.lock().await;
    let root = state.root.clone();
    let resp = tokio::task::spawn_blocking(move || -> Response {
        let Some(xml_path) = find_account_xml(&root, &account, &file_name) else {
            let hint = if file_name.trim().is_empty() {
                format!("deviceAccount '{account}'")
            } else {
                format!("file '{file_name}' or deviceAccount '{account}'")
            };
            return json_error_response(
                StatusCode::NOT_FOUND,
                &format!("No XML matching {hint} was found under Accounts\\Saved."),
            );
        };

        let accounts_dir = root.join("Accounts");
        let ini_path = accounts_dir.join("InjectAccount.ini");
        let ahk_path = accounts_dir.join("_InjectAccount.ahk");
        if !ahk_path.is_file() {
            return json_error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "_InjectAccount.ahk not found.",
            );
        }

        let file_name_no_ext = xml_path
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("")
            .to_owned();
        let xml_path_str = xml_path.display().to_string();

        let mut ini_updates: Vec<(&str, String)> = vec![
            ("fileName", file_name_no_ext.clone()),
            ("selectedFilePath", xml_path_str.clone()),
            (
                "sendFriendRequestAfterInject",
                if send_friend_request { "1" } else { "0" }.to_owned(),
            ),
            ("injectSelectedFriendIDs", selected_friend_ids.clone()),
            ("injectExtraFriendIDs", selected_friend_ids.clone()),
            ("injectFriendRequestIds", selected_friend_ids.clone()),
        ];
        if !favorite_friend_ids.trim().is_empty() {
            ini_updates.push(("favoriteFriendIDs", favorite_friend_ids));
        }
        if let Some(labels) = favorite_friend_labels {
            ini_updates.push(("favoriteFriendLabels", labels));
        }
        if !win_title.trim().is_empty() {
            ini_updates.push(("winTitle", win_title.clone()));
        }

        if let Err(err) = update_inject_ini(&ini_path, &ini_updates) {
            return json_error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                &format!("Failed to update InjectAccount.ini: {err:#}"),
            );
        }

        let headless = !win_title.trim().is_empty();
        let ahk_exe = resolve_autohotkey_exe();
        let launcher_label = match &ahk_exe {
            Some(exe) => {
                let mut cmd = ProcessCommand::new(exe);
                cmd.arg(&ahk_path);
                if headless {
                    cmd.arg("/headless");
                }
                cmd.current_dir(&accounts_dir);
                if let Err(err) = cmd.spawn() {
                    return json_error_response(
                        StatusCode::INTERNAL_SERVER_ERROR,
                        &format!("Failed to launch AutoHotkey: {err}"),
                    );
                }
                exe.display().to_string()
            }
            None => {
                let ahk_str = ahk_path.display().to_string();
                let res = if headless {
                    ProcessCommand::new("cmd")
                        .args(["/C", "start", "", &ahk_str, "/headless"])
                        .current_dir(&accounts_dir)
                        .spawn()
                        .map(|_| ())
                        .map_err(anyhow::Error::from)
                } else {
                    shell_open_target(&ahk_str)
                };
                if let Err(err) = res {
                    return json_error_response(
                        StatusCode::INTERNAL_SERVER_ERROR,
                        &format!("Failed to launch AutoHotkey: {err:#}"),
                    );
                }
                "shell-association".to_owned()
            }
        };

        json_response(json!({
            "ok": true,
            "file": xml_path_str,
            "fileName": file_name_no_ext,
            "account": account,
            "winTitle": win_title,
            "headless": headless,
            "sendFriendRequest": send_friend_request,
            "launcher": launcher_label,
        }))
    })
    .await
    .context("inject join failed")?;
    Ok(resp)
}

pub(crate) async fn post_account_json_open(
    State(state): State<ServeState>,
    request: Request<Body>,
) -> Result<Response, AppError> {
    let payload = match read_json_body(request, 64 * 1024, false).await {
        Ok(Some(val)) => val,
        Ok(None) => {
            return Ok(json_error_response(
                StatusCode::BAD_REQUEST,
                "Empty request body.",
            ))
        }
        Err(resp) => return Ok(resp),
    };

    let device_account = payload
        .get("deviceAccount")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or("")
        .to_owned();
    if device_account.is_empty() {
        return Ok(json_error_response(
            StatusCode::BAD_REQUEST,
            "Missing 'deviceAccount' field.",
        ));
    }
    if !crate::is_valid_device_account(&device_account) {
        return Ok(json_error_response(
            StatusCode::BAD_REQUEST,
            "Invalid deviceAccount.",
        ));
    }

    let root = state.root.clone();
    let resp = tokio::task::spawn_blocking(move || -> Response {
        let path = crate::account_file_path(&root, &device_account);
        if !path.is_file() {
            return json_error_response(
                StatusCode::NOT_FOUND,
                &format!("Account JSON not found for deviceAccount '{device_account}'."),
            );
        }
        let path_str = path.display().to_string();
        if let Err(err) = shell_open_target(&path_str) {
            return json_error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                &format!("Failed to open account JSON: {err:#}"),
            );
        }
        json_response(json!({
            "ok": true,
            "deviceAccount": device_account,
            "path": path_str,
        }))
    })
    .await
    .context("account-json open join failed")?;
    Ok(resp)
}

pub(crate) async fn post_account_xml_reveal(
    State(state): State<ServeState>,
    request: Request<Body>,
) -> Result<Response, AppError> {
    let payload = match read_json_body(request, 64 * 1024, false).await {
        Ok(Some(val)) => val,
        Ok(None) => {
            return Ok(json_error_response(
                StatusCode::BAD_REQUEST,
                "Empty request body.",
            ))
        }
        Err(resp) => return Ok(resp),
    };

    let device_account = payload
        .get("deviceAccount")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or("")
        .to_owned();
    let file_name = payload
        .get("fileName")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or("")
        .to_owned();
    if device_account.is_empty() && file_name.is_empty() {
        return Ok(json_error_response(
            StatusCode::BAD_REQUEST,
            "Missing 'deviceAccount' or 'fileName' field.",
        ));
    }
    if !device_account.is_empty() && !crate::is_valid_device_account(&device_account) {
        return Ok(json_error_response(
            StatusCode::BAD_REQUEST,
            "Invalid deviceAccount.",
        ));
    }

    let root = state.root.clone();
    let resp = tokio::task::spawn_blocking(move || -> Response {
        let Some(xml_path) = find_account_xml(&root, &device_account, &file_name) else {
            return json_error_response(
                StatusCode::NOT_FOUND,
                "Account XML file not found in Accounts/Saved.",
            );
        };
        let xml_path_str = xml_path.display().to_string();
        #[cfg(windows)]
        let res = ProcessCommand::new("explorer.exe")
            .arg(format!("/select,{xml_path_str}"))
            .spawn()
            .map(|_| ());
        #[cfg(not(windows))]
        let res = xml_path
            .parent()
            .map(|p| shell_open_target(&p.display().to_string()))
            .unwrap_or_else(|| Ok(()))
            .map_err(|err| std::io::Error::new(std::io::ErrorKind::Other, err.to_string()));
        if let Err(err) = res {
            return json_error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                &format!("Failed to reveal XML file: {err}"),
            );
        }
        json_response(json!({
            "ok": true,
            "deviceAccount": device_account,
            "path": xml_path_str,
        }))
    })
    .await
    .context("account-xml reveal join failed")?;
    Ok(resp)
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct CardImagePrefetchStatus {
    pub ok: bool,
    pub running: bool,
    pub cache_dir: String,
    pub total: usize,
    pub done: usize,
    pub downloaded: usize,
    pub skipped: usize,
    pub failed: usize,
    pub current: String,
    pub started_at: Option<String>,
    pub finished_at: Option<String>,
    pub last_error: String,
}

impl Default for CardImagePrefetchStatus {
    fn default() -> Self {
        Self {
            ok: true,
            running: false,
            cache_dir: "Helper/CardImageCache".to_owned(),
            total: 0,
            done: 0,
            downloaded: 0,
            skipped: 0,
            failed: 0,
            current: String::new(),
            started_at: None,
            finished_at: None,
            last_error: String::new(),
        }
    }
}

#[derive(Clone, Default)]
pub(crate) struct CardImagePrefetchController {
    status: Arc<Mutex<CardImagePrefetchStatus>>,
    running: Arc<AtomicBool>,
    cancel_requested: Arc<AtomicBool>,
}

impl CardImagePrefetchController {
    pub fn snapshot(&self) -> CardImagePrefetchStatus {
        self.status
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
    }

    pub fn is_running(&self) -> bool {
        self.running.load(Ordering::SeqCst)
    }

    pub fn request_cancel(&self) {
        self.cancel_requested.store(true, Ordering::SeqCst);
    }
}

fn safe_illustration_file_name(illustration_id: &str) -> String {
    illustration_id
        .chars()
        .map(|c| {
            if matches!(c, '\\' | '/' | ':' | '<' | '>' | '"' | '*' | '?' | '|') {
                '_'
            } else {
                c
            }
        })
        .collect()
}

fn is_valid_cached_card_image(path: &Path) -> bool {
    fs::metadata(path).is_ok_and(|meta| meta.is_file() && meta.len() > 1000)
}

fn extract_unique_illustration_ids_from_cardmap(path: &Path) -> Result<Vec<String>> {
    let raw = fs::read_to_string(path)
        .with_context(|| format!("Could not read {:?}", path))?;
    let parsed: Value = serde_json::from_str(raw.trim_start_matches('\u{feff}'))
        .with_context(|| format!("Could not parse {:?}", path))?;
    let Some(obj) = parsed.as_object() else {
        anyhow::bail!("cardmap.json root must be an object");
    };
    let mut seen = HashSet::new();
    let mut ids = Vec::new();
    for entry in obj.values() {
        if let Some(ill) = entry.get("IllustrationID").and_then(Value::as_str) {
            let trimmed = ill.trim();
            if !trimmed.is_empty() && seen.insert(trimmed.to_owned()) {
                ids.push(trimmed.to_owned());
            }
        }
    }
    Ok(ids)
}

pub(crate) async fn get_card_images_status(State(state): State<ServeState>) -> Response {
    let snapshot = state.card_image_prefetch.snapshot();
    json_response_with_status(StatusCode::OK, serde_json::to_value(snapshot).unwrap_or_default())
}

pub(crate) async fn post_card_images_prefetch(
    State(state): State<ServeState>,
    request: Request<Body>,
) -> Result<Response, AppError> {
    let body_opt = match read_json_body(request, 64 * 1024, true).await {
        Ok(val) => val,
        Err(resp) => return Ok(resp),
    };

    let mut force = false;
    let mut concurrency: usize = 20;
    if let Some(payload) = &body_opt {
        if payload.get("force").and_then(Value::as_bool) == Some(true) {
            force = true;
        }
        if let Some(n) = payload.get("concurrency").and_then(Value::as_u64) {
            concurrency = (n as usize).clamp(1, 32);
        }
        if payload.get("mode").and_then(Value::as_str) == Some("all") {
            force = true;
        }
    }

    if state
        .card_image_prefetch
        .running
        .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
        .is_err()
    {
        return Ok(json_response_with_status(
            StatusCode::CONFLICT,
            json!({
                "ok": false,
                "error": "Card image download is already running.",
                "status": state.card_image_prefetch.snapshot(),
            }),
        ));
    }

    state
        .card_image_prefetch
        .cancel_requested
        .store(false, Ordering::SeqCst);
    {
        let mut st = state
            .card_image_prefetch
            .status
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        *st = CardImagePrefetchStatus {
            ok: true,
            running: true,
            cache_dir: "Helper/CardImageCache".to_owned(),
            total: 0,
            done: 0,
            downloaded: 0,
            skipped: 0,
            failed: 0,
            current: String::new(),
            started_at: Some(Utc::now().to_rfc3339()),
            finished_at: None,
            last_error: String::new(),
        };
    }

    let cardmap_res = crate::ensure_cardmap_async(&state.root, &state.client).await;
    let ids = match cardmap_res {
        Ok(cardmap_path) => tokio::task::spawn_blocking(move || {
            extract_unique_illustration_ids_from_cardmap(&cardmap_path)
        })
        .await
        .context("cardmap parse join failed"),
        Err(err) => Ok(Err(err)),
    };

    let ids = match ids {
        Ok(Ok(list)) => list,
        Ok(Err(err)) | Err(err) => {
            let msg = format!("{err:#}");
            {
                let mut st = state
                    .card_image_prefetch
                    .status
                    .lock()
                    .unwrap_or_else(|e| e.into_inner());
                st.running = false;
                st.last_error = msg.clone();
                st.finished_at = Some(Utc::now().to_rfc3339());
            }
            state
                .card_image_prefetch
                .running
                .store(false, Ordering::SeqCst);
            return Ok(json_error_response(StatusCode::INTERNAL_SERVER_ERROR, &msg));
        }
    };

    {
        let mut st = state
            .card_image_prefetch
            .status
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        st.total = ids.len();
    }

    let ctrl = state.card_image_prefetch.clone();
    let client = state.client.clone();
    let cache_dir = state.root.join("Helper").join("CardImageCache");
    tokio::spawn(async move {
        let scan_dir = cache_dir.clone();
        let scan_cancel = ctrl.cancel_requested.clone();
        let (skipped_count, pending) = tokio::task::spawn_blocking(move || {
            let _ = fs::create_dir_all(&scan_dir);
            let mut skipped_count = 0usize;
            let mut pending = Vec::new();
            for ill_id in ids {
                if scan_cancel.load(Ordering::SeqCst) {
                    break;
                }
                let safe = safe_illustration_file_name(&ill_id);
                let dest = scan_dir.join(format!("{safe}.png"));
                if !force && is_valid_cached_card_image(&dest) {
                    skipped_count += 1;
                    continue;
                }
                let url = format!("{CARD_IMAGE_BASE_URL}/{ill_id}.png");
                pending.push((ill_id, url, dest));
            }
            (skipped_count, pending)
        })
        .await
        .unwrap_or_else(|_| (0, Vec::new()));

        {
            let mut st = ctrl.status.lock().unwrap_or_else(|e| e.into_inner());
            st.skipped = skipped_count;
            st.done = skipped_count;
        }

        if !pending.is_empty() && !ctrl.cancel_requested.load(Ordering::SeqCst) {
            let sem = Arc::new(Semaphore::new(concurrency.clamp(1, 32)));
            let mut join_set = tokio::task::JoinSet::new();

            for (ill_id, url, dest) in pending {
                if ctrl.cancel_requested.load(Ordering::SeqCst) {
                    join_set.abort_all();
                    break;
                }
                let Ok(permit) = sem.clone().acquire_owned().await else {
                    break;
                };
                if ctrl.cancel_requested.load(Ordering::SeqCst) {
                    drop(permit);
                    join_set.abort_all();
                    break;
                }
                let client = client.clone();
                let cancel = ctrl.cancel_requested.clone();
                join_set.spawn(async move {
                    let _permit = permit;
                    if cancel.load(Ordering::SeqCst) {
                        return (ill_id, None);
                    }
                    let ok = match client
                        .get(&url)
                        .header(header::USER_AGENT, "PTCGPB-CardDashboard/1.0")
                        .send()
                        .await
                    {
                        Ok(resp) if resp.status().is_success() => match resp.bytes().await {
                            Ok(bytes) if bytes.len() > 1000 => {
                                let dest_clone = dest.clone();
                                tokio::task::spawn_blocking(move || {
                                    crate::write_file_atomic(&dest_clone, &bytes).is_ok()
                                })
                                .await
                                .unwrap_or(false)
                            }
                            _ => false,
                        },
                        _ => false,
                    };
                    (ill_id, Some(ok))
                });

                while let Some(res) = join_set.try_join_next() {
                    if let Ok((done_id, Some(ok))) = res {
                        let mut st = ctrl.status.lock().unwrap_or_else(|e| e.into_inner());
                        st.done += 1;
                        if ok {
                            st.downloaded += 1;
                        } else {
                            st.failed += 1;
                        }
                        st.current = done_id;
                    }
                }
            }

            while let Some(res) = join_set.join_next().await {
                if let Ok((done_id, Some(ok))) = res {
                    let mut st = ctrl.status.lock().unwrap_or_else(|e| e.into_inner());
                    st.done += 1;
                    if ok {
                        st.downloaded += 1;
                    } else {
                        st.failed += 1;
                    }
                    st.current = done_id;
                }
            }
        }

        {
            let mut st = ctrl.status.lock().unwrap_or_else(|e| e.into_inner());
            st.running = false;
            st.current.clear();
            st.finished_at = Some(Utc::now().to_rfc3339());
        }
        ctrl.running.store(false, Ordering::SeqCst);
    });

    let snapshot = state.card_image_prefetch.snapshot();
    Ok(json_response_with_status(
        StatusCode::ACCEPTED,
        serde_json::to_value(snapshot)?,
    ))
}

pub(crate) async fn post_card_images_prefetch_stop(State(state): State<ServeState>) -> Response {
    state.card_image_prefetch.request_cancel();
    let snapshot = state.card_image_prefetch.snapshot();
    json_response_with_status(StatusCode::OK, serde_json::to_value(snapshot).unwrap_or_default())
}

pub(crate) async fn get_accounts_data(State(state): State<ServeState>) -> Result<Response, AppError> {
    let root = state.root.clone();
    let bytes = tokio::task::spawn_blocking(move || crate::export_accounts_data_bytes(&root))
        .await
        .context("accounts-data join failed")??;
    Ok((
        StatusCode::OK,
        [(header::CONTENT_TYPE, "application/json; charset=utf-8")],
        bytes,
    )
        .into_response())
}
