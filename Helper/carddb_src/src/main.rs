use anyhow::{Context, Result};
use chrono::{DateTime, Datelike, Duration, Local, NaiveDateTime, TimeZone, Utc};
use clap::{Parser, Subcommand};
use serde_json::{json, Map, Value};
use sha2::{Digest, Sha256};
use std::cmp::Reverse;
use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{BufReader, BufWriter, ErrorKind, Read, Write};
use std::path::{Path, PathBuf};
#[cfg(not(windows))]
use std::process::Command as ProcessCommand;
use std::sync::atomic::{AtomicU64, Ordering};
use std::thread;
use std::time::{Duration as StdDuration, Instant, SystemTime, UNIX_EPOCH};

mod dashboard_api;
mod dashboard_db;
mod dashboard_index;
mod dashboard_serve;

#[derive(Parser)]
#[command(
    name = "carddb",
    about = "Merge staged card database and metadata files"
)]
struct Cli {
    #[arg(long, default_value = ".")]
    root: PathBuf,

    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    MergeCardDb,
    MergeMetadata,
    EnsureMetadata,
    ScheduleAccounts {
        #[arg(long)]
        instance: String,
        #[arg(long)]
        delete_method: String,
        #[arg(long)]
        sort_method: String,
        #[arg(long, default_value_t = 96, value_parser = clap::value_parser!(i64).range(70..=999))]
        inject_wonderpick_min_packs: i64,
        #[arg(long, default_value_t = false)]
        wonderpick_for_event_missions: bool,
        #[arg(long, default_value_t = false)]
        claim_daily_mission: bool,
        #[arg(long, default_value_t = false)]
        claim_special_missions: bool,
        #[arg(long, default_value_t = false)]
        receive_gift: bool,
        #[arg(long, default_value_t = false)]
        ocr_shinedust: bool,
        #[arg(long, default_value_t = false)]
        s4t_enabled: bool,
        #[arg(long, default_value_t = false)]
        claim_special_pack: bool,
        #[arg(long, default_value_t = false)]
        spend_hourglass: bool,
        #[arg(long, default_value_t = false)]
        force_inject: bool,
        #[arg(long, default_value_t = false)]
        force_clear_used: bool,
    },
    BalanceXmls {
        #[arg(long)]
        instances: usize,
        #[arg(long)]
        delete_method: String,
        #[arg(long)]
        sort_method: String,
        #[arg(long, default_value_t = 96, value_parser = clap::value_parser!(i64).range(70..=999))]
        inject_wonderpick_min_packs: i64,
        #[arg(long, default_value_t = false)]
        wonderpick_for_event_missions: bool,
        #[arg(long, default_value_t = false)]
        claim_daily_mission: bool,
        #[arg(long, default_value_t = false)]
        claim_special_missions: bool,
        #[arg(long, default_value_t = false)]
        receive_gift: bool,
        #[arg(long, default_value_t = false)]
        ocr_shinedust: bool,
        #[arg(long, default_value_t = false)]
        s4t_enabled: bool,
        #[arg(long, default_value_t = false)]
        claim_special_pack: bool,
        #[arg(long, default_value_t = false)]
        spend_hourglass: bool,
        #[arg(long, default_value_t = false)]
        force_inject: bool,
    },
    ExtractMetadata {
        #[arg(long)]
        device_account: Option<String>,
        #[arg(long)]
        instance: Option<String>,
        #[arg(long)]
        file_name: Option<String>,
        #[arg(long)]
        key: Option<String>,
        #[arg(long)]
        output: PathBuf,
    },
    ClearFlag {
        #[arg(long)]
        flag: String,
        #[arg(long)]
        event: Option<String>,
    },
    ClearSoloBattles,
    ClearSpecialEvents,
    InvalidateEventWait {
        #[arg(long)]
        event: String,
        #[arg(long, default_value_t = false)]
        clear_legacy_done: bool,
    },
    ExportPackCounts {
        #[arg(long)]
        out: PathBuf,
    },
    ClearPullHistory,
    ImportHistory {
        #[arg(long)]
        device_account: String,
        #[arg(long)]
        input: PathBuf,
        #[arg(long, default_value_t = false)]
        in_depth: bool,
    },
    ImportRegistry {
        #[arg(long)]
        device_account: String,
        #[arg(long)]
        input: PathBuf,
        #[arg(long)]
        instance: String,
        #[arg(long, conflicts_with = "into")]
        name: Option<String>,
        #[arg(long, conflicts_with = "name")]
        into: Option<String>,
    },
    ImportCollection {
        #[arg(long)]
        device_account: String,
        #[arg(long)]
        input: PathBuf,
        #[arg(long)]
        instance: String,
        #[arg(long, conflicts_with = "into")]
        name: Option<String>,
        #[arg(long, conflicts_with = "name")]
        into: Option<String>,
    },
    FormatAccount {
        #[arg(long)]
        device_account: String,
    },
    AppendPull {
        #[arg(long)]
        device_account: String,
        #[arg(long)]
        timestamp: String,
        #[arg(long)]
        pack: String,
        #[arg(
            long,
            conflicts_with = "cards_file",
            required_unless_present = "cards_file"
        )]
        cards: Option<String>,
        #[arg(long, conflicts_with = "cards", required_unless_present = "cards")]
        cards_file: Option<PathBuf>,
    },
    BuildDashboardIndex {
        #[arg(long)]
        signature: Option<String>,
        #[arg(long)]
        source_count: Option<usize>,
        #[arg(long)]
        source_bytes: Option<u64>,
    },
    EnsureDashboardIndex,
    RebuildDashboardDb,
    SyncDashboardDb {
        #[arg(long)]
        max_accounts: Option<usize>,
    },
    CheckpointDashboardDb,
    Serve {
        #[arg(long, default_value_t = 8081)]
        port: u16,
        #[arg(long, default_value_t = 0)]
        legacy_port: u16,
        /// Background catch-up interval while carddb serve is running (full sync, no batch cap).
        #[arg(long, default_value_t = 30)]
        background_sync_interval_secs: u64,
        /// Automatic shutdown after this many seconds with no HTTP activity (0 disables idle timeout).
        #[arg(long, default_value_t = 600)]
        idle_timeout_secs: u64,
    },
    LaunchDashboard {
        #[arg(long, default_value = "0")]
        html_version: String,
        #[arg(long, default_value_t = 0)]
        port: u16,
        #[arg(long, default_value_t = 600)]
        idle_timeout_secs: u64,
        #[arg(long, default_value_t = false)]
        no_browser: bool,
    },
    StopDashboard,
    SnapshotAccounts,
    RepairAccountsFromSnapshot,
}

fn main() {
    let root_for_early_errors = root_arg_from_env().unwrap_or_else(|| PathBuf::from("."));
    std::panic::set_hook(Box::new({
        let root = root_for_early_errors.clone();
        move |panic_info| {
            let error_text = format!("carddb panic: {panic_info}\n");
            write_carddb_error(&root, &error_text);
            append_carddb_log(&root, &error_text);
        }
    }));

    let cli = match Cli::try_parse() {
        Ok(cli) => cli,
        Err(err) => {
            if matches!(
                err.kind(),
                clap::error::ErrorKind::DisplayHelp | clap::error::ErrorKind::DisplayVersion
            ) {
                err.exit();
            }
            let error_text = format!("carddb argument parsing failed:\n{err}\n");
            write_carddb_error(&root_for_early_errors, &error_text);
            append_carddb_log(&root_for_early_errors, &error_text);
            err.exit();
        }
    };
    let root = cli.root.clone();
    append_carddb_log(&root, "carddb run started");
    if let Err(err) = run(cli) {
        let error_text = format!("{err:#}\n");
        write_carddb_error(&root, &error_text);
        append_carddb_log(&root, &format!("carddb run failed: {}", error_text.trim()));
        eprintln!("{error_text}");
        std::process::exit(1);
    }
    append_carddb_log(&root, "carddb run completed");
}

fn root_arg_from_env() -> Option<PathBuf> {
    let mut args = env::args_os().skip(1);
    while let Some(arg) = args.next() {
        if arg == "--root" {
            return args.next().map(PathBuf::from);
        }
        if let Some(s) = arg.to_str() {
            if let Some(rest) = s.strip_prefix("--root=") {
                return Some(PathBuf::from(rest));
            }
        }
    }
    None
}

fn write_carddb_error(root: &Path, error_text: &str) {
    let _ = fs::create_dir_all(saved_dir(root));
    let _ = fs::write(saved_dir(root).join("carddb_error.txt"), error_text);
}

const CARDDB_LOG_MAX_BYTES: u64 = 5 * 1024 * 1024;

fn rotate_carddb_log_if_needed(path: &Path) {
    let Ok(meta) = fs::metadata(path) else {
        return;
    };
    if meta.len() < CARDDB_LOG_MAX_BYTES {
        return;
    }
    let lock_path = path.with_extension("log.lock");
    let Ok(lock_file) = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .open(&lock_path)
    else {
        return;
    };
    if lock_file.try_lock().is_err() {
        return;
    }
    if let Ok(fresh_meta) = fs::metadata(path) {
        if fresh_meta.len() >= CARDDB_LOG_MAX_BYTES {
            let backup = path.with_extension("log.old");
            let _ = fs::remove_file(&backup);
            let _ = fs::rename(path, &backup);
        }
    }
}

fn append_carddb_log(root: &Path, message: &str) {
    let _ = fs::create_dir_all(saved_dir(root));
    let path = saved_dir(root).join("carddb_balance.log");
    rotate_carddb_log_if_needed(&path);
    let timestamp = Local::now().format("%Y-%m-%d %H:%M:%S%.3f");
    if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(path) {
        let _ = writeln!(file, "[{timestamp}] {message}");
    }
}

fn run(cli: Cli) -> Result<()> {
    match cli.command {
        Command::MergeCardDb => merge_card_db(&cli.root),
        Command::MergeMetadata => merge_metadata(&cli.root),
        Command::EnsureMetadata => ensure_metadata(&cli.root).map(|_| ()),
        Command::ScheduleAccounts {
            instance,
            delete_method,
            sort_method,
            inject_wonderpick_min_packs,
            wonderpick_for_event_missions,
            claim_daily_mission,
            claim_special_missions,
            receive_gift,
            ocr_shinedust,
            s4t_enabled,
            claim_special_pack,
            spend_hourglass,
            force_inject,
            force_clear_used,
        } => schedule_accounts(
            &cli.root,
            ScheduleOptions {
                instance,
                delete_method,
                sort_method,
                inject_wonderpick_min_packs,
                wonderpick_for_event_missions,
                claim_daily_mission,
                claim_special_missions,
                receive_gift,
                ocr_shinedust,
                s4t_enabled,
                claim_special_pack,
                spend_hourglass,
                force_inject,
                force_clear_used,
            },
        ),
        Command::BalanceXmls {
            instances,
            delete_method,
            sort_method,
            inject_wonderpick_min_packs,
            wonderpick_for_event_missions,
            claim_daily_mission,
            claim_special_missions,
            receive_gift,
            ocr_shinedust,
            s4t_enabled,
            claim_special_pack,
            spend_hourglass,
            force_inject,
        } => balance_xmls(
            &cli.root,
            instances,
            ScheduleOptions {
                instance: String::new(),
                delete_method,
                sort_method,
                inject_wonderpick_min_packs,
                wonderpick_for_event_missions,
                claim_daily_mission,
                claim_special_missions,
                receive_gift,
                ocr_shinedust,
                s4t_enabled,
                claim_special_pack,
                spend_hourglass,
                force_inject,
                force_clear_used: false,
            },
        ),
        Command::ExtractMetadata {
            device_account,
            instance,
            file_name,
            key,
            output,
        } => extract_metadata(&cli.root, device_account, instance, file_name, key, &output),
        Command::ClearFlag { flag, event } => clear_flag(&cli.root, &flag, event.as_deref()),
        Command::ClearSoloBattles => clear_solo_battles(&cli.root),
        Command::ClearSpecialEvents => clear_special_events(&cli.root),
        Command::InvalidateEventWait {
            event,
            clear_legacy_done,
        } => invalidate_event_wait(&cli.root, &event, clear_legacy_done),
        Command::ExportPackCounts { out } => export_pack_counts(&cli.root, &out),
        Command::ClearPullHistory => clear_pull_history(&cli.root),
        Command::ImportHistory {
            device_account,
            input,
            in_depth,
        } => import_history(&cli.root, &device_account, &input, in_depth),
        Command::ImportRegistry {
            device_account,
            input,
            instance,
            name,
            into,
        } => import_collection(
            &cli.root,
            &device_account,
            &input,
            &instance,
            name.as_deref(),
            into.as_deref(),
        ),
        Command::ImportCollection {
            device_account,
            input,
            instance,
            name,
            into,
        } => import_collection(
            &cli.root,
            &device_account,
            &input,
            &instance,
            name.as_deref(),
            into.as_deref(),
        ),
        Command::FormatAccount { device_account } => format_account(&cli.root, &device_account),
        Command::AppendPull {
            device_account,
            timestamp,
            pack,
            cards,
            cards_file,
        } => {
            let cards_text = match (cards, cards_file) {
                (Some(cards), None) => cards,
                (None, Some(path)) => fs::read_to_string(&path)
                    .with_context(|| format!("Could not read cards file {:?}", path))?,
                _ => unreachable!("clap requires exactly one cards input"),
            };
            append_pull(&cli.root, &device_account, &timestamp, &pack, &cards_text)
        }
        Command::BuildDashboardIndex {
            signature,
            source_count,
            source_bytes,
        } => {
            dashboard_index::build_dashboard_index(
                &cli.root,
                signature.as_deref(),
                source_count,
                source_bytes,
            )?;
            Ok(())
        }
        Command::EnsureDashboardIndex => {
            dashboard_index::ensure_dashboard_index(&cli.root)?;
            Ok(())
        }
        Command::RebuildDashboardDb => {
            let stats = dashboard_db::rebuild_dashboard_db(&cli.root)?;
            println!("{}", serde_json::to_string_pretty(&json!({
                "ok": true,
                "kind": "dashboard-db-rebuild",
                "stats": stats,
            }))?);
            Ok(())
        }
        Command::SyncDashboardDb { max_accounts } => {
            let result = dashboard_db::sync_dashboard_db(&cli.root, max_accounts)?;
            println!("{}", serde_json::to_string_pretty(&json!({
                "ok": true,
                "kind": "dashboard-db-sync",
                "result": result,
            }))?);
            Ok(())
        }
        Command::CheckpointDashboardDb => {
            dashboard_db::checkpoint_dashboard_db(&cli.root)?;
            let db_bytes = dashboard_db::dashboard_db_path(&cli.root)
                .metadata()
                .map(|meta| meta.len())
                .unwrap_or(0);
            println!("{}", serde_json::to_string_pretty(&json!({
                "ok": true,
                "kind": "dashboard-db-checkpoint",
                "dbBytes": db_bytes,
            }))?);
            Ok(())
        }
        Command::Serve {
            port,
            legacy_port,
            background_sync_interval_secs,
            idle_timeout_secs,
        } => {
            let rt = tokio::runtime::Builder::new_multi_thread()
                .worker_threads(2)
                .enable_all()
                .build()
                .context("Could not start async runtime")?;
            rt.block_on(dashboard_serve::run_serve(
                &cli.root,
                port,
                legacy_port,
                background_sync_interval_secs,
                idle_timeout_secs,
            ))
        }
        Command::LaunchDashboard {
            html_version,
            port,
            idle_timeout_secs,
            no_browser,
        } => launch_dashboard(&cli.root, &html_version, port, idle_timeout_secs, no_browser),
        Command::StopDashboard => stop_dashboard(&cli.root),
        Command::SnapshotAccounts => snapshot_accounts(&cli.root),
        Command::RepairAccountsFromSnapshot => repair_accounts_from_snapshot(&cli.root),
    }
}

pub(crate) fn cards_dir(root: &Path) -> PathBuf {
    root.join("Accounts").join("Cards")
}

pub(crate) fn dashboard_ports_path(root: &Path) -> PathBuf {
    cards_dir(root).join(".dashboard_ports.txt")
}

pub(crate) fn dashboard_serve_pid_path(root: &Path) -> PathBuf {
    cards_dir(root).join(".dashboard_serve.pid")
}

pub(crate) fn dashboard_serve_lock_path(root: &Path) -> PathBuf {
    cards_dir(root).join(".dashboard_serve.lock")
}

fn read_dashboard_primary_port(root: &Path) -> u16 {
    let Ok(text) = fs::read_to_string(dashboard_ports_path(root)) else {
        return 0;
    };
    for line in text.lines() {
        if let Some(rest) = line.trim().strip_prefix("primary=") {
            if let Ok(port) = rest.trim().parse::<u16>() {
                return port;
            }
        }
    }
    0
}

fn probe_dashboard_ping(port: u16) -> bool {
    if port == 0 {
        return false;
    }
    let Ok(rt) = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
    else {
        return false;
    };
    rt.block_on(async {
        let Ok(client) = reqwest::Client::builder()
            .timeout(StdDuration::from_millis(800))
            .no_proxy()
            .build()
        else {
            return false;
        };
        match client
            .get(format!("http://127.0.0.1:{port}/__dashboard/ping"))
            .send()
            .await
        {
            Ok(resp) => resp.status() == reqwest::StatusCode::NO_CONTENT || resp.status().is_success(),
            Err(_) => false,
        }
    })
}

fn post_dashboard_shutdown_http(port: u16) -> bool {
    if port == 0 {
        return false;
    }
    let Ok(rt) = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
    else {
        return false;
    };
    rt.block_on(async {
        let Ok(client) = reqwest::Client::builder()
            .timeout(StdDuration::from_millis(1500))
            .no_proxy()
            .build()
        else {
            return false;
        };
        matches!(
            client
                .post(format!("http://127.0.0.1:{port}/__dashboard/shutdown?immediate=1"))
                .body("close")
                .send()
                .await,
            Ok(resp) if resp.status().is_success() || resp.status() == reqwest::StatusCode::ACCEPTED
        )
    })
}

fn dashboard_serve_lock_is_free(root: &Path) -> bool {
    let lock_path = dashboard_serve_lock_path(root);
    if !lock_path.exists() {
        return true;
    }
    let Ok(file) = OpenOptions::new().read(true).write(true).open(&lock_path) else {
        return true;
    };
    file.try_lock().is_ok()
}

#[cfg(windows)]
fn terminate_pid_force(pid: u32) -> bool {
    const PROCESS_TERMINATE: u32 = 0x0001;
    #[link(name = "kernel32")]
    extern "system" {
        fn OpenProcess(desired_access: u32, inherit_handle: i32, process_id: u32) -> isize;
        fn TerminateProcess(process: isize, exit_code: u32) -> i32;
        fn CloseHandle(object: isize) -> i32;
    }
    if pid <= 4 {
        return false;
    }
    unsafe {
        let handle = OpenProcess(PROCESS_TERMINATE, 0, pid);
        if handle == 0 {
            return false;
        }
        let ok = TerminateProcess(handle, 1) != 0;
        CloseHandle(handle);
        ok
    }
}

#[cfg(not(windows))]
fn terminate_pid_force(_pid: u32) -> bool {
    false
}

fn stop_dashboard(root: &Path) -> Result<()> {
    let primary = read_dashboard_primary_port(root);
    if primary > 0 {
        let _ = post_dashboard_shutdown_http(primary);
    }

    let deadline = Instant::now() + StdDuration::from_secs(3);
    while !dashboard_serve_lock_is_free(root) && Instant::now() < deadline {
        thread::sleep(StdDuration::from_millis(50));
    }

    if !dashboard_serve_lock_is_free(root) {
        if let Ok(pid_text) = fs::read_to_string(dashboard_serve_pid_path(root)) {
            if let Ok(pid) = pid_text.trim().parse::<u32>() {
                if terminate_pid_force(pid) {
                    let wait_until = Instant::now() + StdDuration::from_secs(2);
                    while !dashboard_serve_lock_is_free(root) && Instant::now() < wait_until {
                        thread::sleep(StdDuration::from_millis(50));
                    }
                }
            }
        }
    }

    if dashboard_serve_lock_is_free(root) {
        let _ = fs::remove_file(dashboard_serve_pid_path(root));
        let _ = fs::remove_file(dashboard_ports_path(root));
    }
    Ok(())
}

fn resolve_dashboard_html_version(root: &Path, requested: &str) -> String {
    let trimmed = requested.trim();
    if !trimmed.is_empty() && trimmed != "0" {
        return trimmed.to_owned();
    }
    let html_path = cards_dir(root).join("card_database.html");
    fs::metadata(&html_path)
        .map(|m| m.len().to_string())
        .unwrap_or_else(|_| "0".to_owned())
}

fn pick_free_local_port() -> Result<u16> {
    let listener = std::net::TcpListener::bind("127.0.0.1:0")
        .context("Could not bind ephemeral local port")?;
    let port = listener
        .local_addr()
        .context("Could not read ephemeral local port")?
        .port();
    Ok(port)
}

#[cfg(windows)]
mod win_detached {
    use anyhow::Result;
    use std::ffi::OsStr;
    use std::os::windows::ffi::OsStrExt;
    use std::path::Path;

    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    const STILL_ACTIVE: u32 = 259;

    #[repr(C)]
    struct StartupInfoW {
        cb: u32,
        lp_reserved: *mut u16,
        lp_desktop: *mut u16,
        lp_title: *mut u16,
        dw_x: u32,
        dw_y: u32,
        dw_x_size: u32,
        dw_y_size: u32,
        dw_x_count_chars: u32,
        dw_y_count_chars: u32,
        dw_fill_attribute: u32,
        dw_flags: u32,
        w_show_window: u16,
        cb_reserved2: u16,
        lp_reserved2: *mut u8,
        h_std_input: isize,
        h_std_output: isize,
        h_std_error: isize,
    }

    #[repr(C)]
    struct ProcessInformation {
        h_process: isize,
        h_thread: isize,
        dw_process_id: u32,
        dw_thread_id: u32,
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn CreateProcessW(
            lp_application_name: *const u16,
            lp_command_line: *mut u16,
            lp_process_attributes: *mut core::ffi::c_void,
            lp_thread_attributes: *mut core::ffi::c_void,
            b_inherit_handles: i32,
            dw_creation_flags: u32,
            lp_environment: *mut core::ffi::c_void,
            lp_current_directory: *const u16,
            lp_startup_info: *const StartupInfoW,
            lp_process_information: *mut ProcessInformation,
        ) -> i32;
        fn GetExitCodeProcess(h_process: isize, lp_exit_code: *mut u32) -> i32;
        fn TerminateProcess(h_process: isize, u_exit_code: u32) -> i32;
        fn CloseHandle(h_object: isize) -> i32;
    }

    pub struct DetachedChild {
        h_process: isize,
    }

    impl DetachedChild {
        pub fn try_wait_code(&self) -> Option<u32> {
            let mut code: u32 = 0;
            let ok = unsafe { GetExitCodeProcess(self.h_process, &mut code) };
            if ok != 0 && code != STILL_ACTIVE {
                Some(code)
            } else {
                None
            }
        }

        pub fn kill(&self) {
            unsafe {
                let _ = TerminateProcess(self.h_process, 1);
            }
        }
    }

    impl Drop for DetachedChild {
        fn drop(&mut self) {
            unsafe {
                if self.h_process != 0 {
                    let _ = CloseHandle(self.h_process);
                }
            }
        }
    }

    fn quote_win_arg(arg: &str) -> String {
        let mut out = String::with_capacity(arg.len() + 2);
        out.push('"');
        let mut backslashes = 0usize;
        for ch in arg.chars() {
            if ch == '\\' {
                backslashes += 1;
            } else if ch == '"' {
                out.extend(std::iter::repeat('\\').take(backslashes * 2 + 1));
                out.push('"');
                backslashes = 0;
            } else {
                out.extend(std::iter::repeat('\\').take(backslashes));
                backslashes = 0;
                out.push(ch);
            }
        }
        out.extend(std::iter::repeat('\\').take(backslashes * 2));
        out.push('"');
        out
    }

    pub fn spawn(exe: &Path, args: &[String], current_dir: &Path) -> Result<DetachedChild> {
        let exe_str = exe.to_string_lossy();
        let mut cmdline = quote_win_arg(&exe_str);
        for arg in args {
            cmdline.push(' ');
            cmdline.push_str(&quote_win_arg(arg));
        }

        let app_wide: Vec<u16> = exe.as_os_str().encode_wide().chain(Some(0)).collect();
        let mut cmd_wide: Vec<u16> = OsStr::new(&cmdline).encode_wide().chain(Some(0)).collect();
        let dir_wide: Vec<u16> = current_dir
            .as_os_str()
            .encode_wide()
            .chain(Some(0))
            .collect();

        let si = StartupInfoW {
            cb: std::mem::size_of::<StartupInfoW>() as u32,
            lp_reserved: std::ptr::null_mut(),
            lp_desktop: std::ptr::null_mut(),
            lp_title: std::ptr::null_mut(),
            dw_x: 0,
            dw_y: 0,
            dw_x_size: 0,
            dw_y_size: 0,
            dw_x_count_chars: 0,
            dw_y_count_chars: 0,
            dw_fill_attribute: 0,
            dw_flags: 0,
            w_show_window: 0,
            cb_reserved2: 0,
            lp_reserved2: std::ptr::null_mut(),
            h_std_input: 0,
            h_std_output: 0,
            h_std_error: 0,
        };
        let mut pi = ProcessInformation {
            h_process: 0,
            h_thread: 0,
            dw_process_id: 0,
            dw_thread_id: 0,
        };

        // Pass bInheritHandles=FALSE so redirected parent pipes (e.g. PowerShell stdout capture)
        // are not leaked into the long-lived background server process.
        let ok = unsafe {
            CreateProcessW(
                app_wide.as_ptr(),
                cmd_wide.as_mut_ptr(),
                std::ptr::null_mut(),
                std::ptr::null_mut(),
                0,
                CREATE_NO_WINDOW,
                std::ptr::null_mut(),
                dir_wide.as_ptr(),
                &si,
                &mut pi,
            )
        };
        if ok == 0 {
            return Err(std::io::Error::last_os_error().into());
        }
        unsafe {
            if pi.h_thread != 0 {
                let _ = CloseHandle(pi.h_thread);
            }
        }
        Ok(DetachedChild {
            h_process: pi.h_process,
        })
    }
}

fn spawn_detached_serve_process(
    exe: &Path,
    root: &Path,
    port: u16,
    idle_timeout_secs: u64,
) -> Result<DetachedServeHandle> {
    let args = vec![
        "--root".to_owned(),
        root.to_string_lossy().into_owned(),
        "serve".to_owned(),
        "--port".to_owned(),
        port.to_string(),
        "--legacy-port".to_owned(),
        "0".to_owned(),
        "--idle-timeout-secs".to_owned(),
        idle_timeout_secs.to_string(),
    ];

    #[cfg(windows)]
    {
        let child = win_detached::spawn(exe, &args, root)
            .with_context(|| format!("Could not spawn carddb serve on port {port}"))?;
        Ok(DetachedServeHandle(child))
    }

    #[cfg(not(windows))]
    {
        let child = ProcessCommand::new(exe)
            .args(&args)
            .current_dir(root)
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .spawn()
            .with_context(|| format!("Could not spawn carddb serve on port {port}"))?;
        Ok(DetachedServeHandle(child))
    }
}

#[cfg(windows)]
struct DetachedServeHandle(win_detached::DetachedChild);

#[cfg(not(windows))]
struct DetachedServeHandle(std::process::Child);

impl DetachedServeHandle {
    fn try_wait_code(&mut self) -> Option<u32> {
        #[cfg(windows)]
        {
            self.0.try_wait_code()
        }
        #[cfg(not(windows))]
        {
            self.0
                .try_wait()
                .ok()
                .flatten()
                .map(|s| s.code().unwrap_or(1) as u32)
        }
    }

    fn kill(&mut self) {
        #[cfg(windows)]
        {
            self.0.kill();
        }
        #[cfg(not(windows))]
        {
            let _ = self.0.kill();
        }
    }
}

fn launch_dashboard(
    root: &Path,
    html_version: &str,
    requested_port: u16,
    idle_timeout_secs: u64,
    no_browser: bool,
) -> Result<()> {
    let version = resolve_dashboard_html_version(root, html_version);
    if requested_port == 0 {
        let cached_port = read_dashboard_primary_port(root);
        if cached_port > 0 && probe_dashboard_ping(cached_port) {
            let url = format!(
                "http://127.0.0.1:{cached_port}/Accounts/Cards/card_database.html?v={version}"
            );
            if !no_browser {
                dashboard_api::shell_open_target(&url)?;
            }
            println!("{url}");
            return Ok(());
        }
    }

    stop_dashboard(root)?;
    fs::create_dir_all(cards_dir(root))?;

    let exe = std::env::current_exe().context("Could not locate current carddb executable")?;
    let attempts = if requested_port > 0 { 1 } else { 3 };
    let mut last_err = String::new();

    for _ in 0..attempts {
        let target_port = if requested_port > 0 {
            requested_port
        } else {
            pick_free_local_port()?
        };
        let mut child =
            spawn_detached_serve_process(&exe, root, target_port, idle_timeout_secs)?;
        let deadline = Instant::now() + StdDuration::from_secs(4);
        let mut ready = false;
        while Instant::now() < deadline {
            if probe_dashboard_ping(target_port) {
                ready = true;
                break;
            }
            if let Some(code) = child.try_wait_code() {
                last_err = format!("carddb serve exited early with status {code}");
                break;
            }
            thread::sleep(StdDuration::from_millis(25));
        }

        if ready {
            let url = format!(
                "http://127.0.0.1:{target_port}/Accounts/Cards/card_database.html?v={version}"
            );
            if !no_browser {
                dashboard_api::shell_open_target(&url)?;
            }
            println!("{url}");
            return Ok(());
        }
        child.kill();
        if last_err.is_empty() {
            last_err = format!("Timed out waiting for carddb serve on port {target_port}");
        }
    }

    anyhow::bail!("{last_err}")
}

pub(crate) fn account_files_dir(root: &Path) -> PathBuf {
    cards_dir(root).join("accounts")
}

pub(crate) fn collections_dir(root: &Path) -> PathBuf {
    cards_dir(root).join("collections")
}

fn is_collection_path(path: &Path) -> bool {
    path.parent()
        .and_then(Path::file_name)
        .and_then(|name| name.to_str())
        .is_some_and(|name| name.eq_ignore_ascii_case("collections"))
}

fn collection_key_from_display_name(display_name: &str) -> String {
    let trimmed = display_name.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    safe_file_name(trimmed)
}

fn collection_file_path(root: &Path, collection_key: &str) -> PathBuf {
    collections_dir(root).join(format!("{}.json", safe_file_name(collection_key)))
}

fn saved_dir(root: &Path) -> PathBuf {
    root.join("Accounts").join("Saved")
}

fn migration_progress_path(root: &Path) -> PathBuf {
    saved_dir(root).join("metadata_migration_progress.txt")
}

fn balance_progress_path(root: &Path) -> PathBuf {
    saved_dir(root).join("balance_progress.txt")
}

fn clear_flag_progress_path(root: &Path) -> PathBuf {
    saved_dir(root).join("clear_flag_progress.txt")
}

fn write_migration_progress(root: &Path, percent: u8, message: &str) -> Result<()> {
    fs::create_dir_all(saved_dir(root))?;
    fs::write(
        migration_progress_path(root),
        format!("{}|{}\n", percent.min(100), message),
    )?;
    Ok(())
}

fn write_balance_progress(root: &Path, percent: u8, message: &str) -> Result<()> {
    fs::create_dir_all(saved_dir(root))?;
    fs::write(
        balance_progress_path(root),
        format!("{}|{}\n", percent.min(100), message),
    )?;
    Ok(())
}

fn write_clear_flag_progress(root: &Path, percent: u8, message: &str) -> Result<()> {
    fs::create_dir_all(saved_dir(root))?;
    fs::write(
        clear_flag_progress_path(root),
        format!("{}|{}\n", percent.min(100), message),
    )?;
    Ok(())
}

pub(crate) fn safe_file_name(value: &str) -> String {
    value
        .chars()
        .map(|c| if "\\/:*?\"<>|".contains(c) { '_' } else { c })
        .collect()
}

pub(crate) fn account_file_path(root: &Path, account_key: &str) -> PathBuf {
    account_files_dir(root).join(format!("{}.json", safe_file_name(account_key)))
}

fn account_key_from_file(path: &Path) -> Option<String> {
    path.file_stem().map(|s| s.to_string_lossy().to_string())
}

fn collect_dashboard_json_paths(dir: &Path, bucket: &str, paths: &mut Vec<(String, PathBuf)>) -> Result<()> {
    if !dir.exists() {
        return Ok(());
    }
    for entry in fs::read_dir(dir).with_context(|| format!("Could not read {:?}", dir))? {
        let path = entry?.path();
        if path
            .extension()
            .and_then(|e| e.to_str())
            .is_some_and(|e| e.eq_ignore_ascii_case("json"))
        {
            let file_name = path
                .file_name()
                .map(|s| s.to_string_lossy().to_string())
                .unwrap_or_default();
            paths.push((format!("{bucket}/{file_name}"), path));
        }
    }
    Ok(())
}

pub(crate) fn gather_dashboard_paths(root: &Path) -> Result<Vec<(String, PathBuf)>> {
    let mut paths = Vec::new();
    collect_dashboard_json_paths(&account_files_dir(root), "accounts", &mut paths)?;
    collect_dashboard_json_paths(&collections_dir(root), "collections", &mut paths)?;
    paths.sort_by(|a, b| a.0.cmp(&b.0));
    Ok(paths)
}

fn build_dashboard_payload(
    paths: &[(String, PathBuf)],
    signature: &str,
    source_count: usize,
    source_bytes: u64,
) -> Result<(Value, Value)> {
    let mut accounts = Vec::with_capacity(paths.len());
    let mut skipped = Vec::new();

    for (source_file_name, path) in paths {
        match load_dashboard_account_document(path, source_file_name) {
            Ok(doc) => accounts.push(doc),
            Err(err) => skipped.push(json!({
                "file": source_file_name,
                "error": err.to_string(),
            })),
        }
    }

    let account_count = accounts.len();
    let skipped_count = skipped.len();
    let payload = json!({
        "ok": true,
        "source": "Accounts/Cards/accounts+collections",
        "accountCount": account_count,
        "skippedCount": skipped_count,
        "skipped": skipped,
        "accounts": accounts,
    });
    let meta_payload = json!({
        "signature": signature,
        "sourceCount": source_count,
        "sourceBytes": source_bytes,
        "accountCount": account_count,
        "skippedCount": skipped_count,
        "generatedAt": Utc::now().to_rfc3339(),
        "generator": "carddb",
    });
    Ok((payload, meta_payload))
}

static ATOMIC_TMP_COUNTER: AtomicU64 = AtomicU64::new(0);

pub(crate) fn write_file_atomic(path: &Path, bytes: &[u8]) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let file_name = path
        .file_name()
        .map(|name| name.to_string_lossy().to_string())
        .unwrap_or_else(|| "output.json".to_string());
    let seq = ATOMIC_TMP_COUNTER.fetch_add(1, Ordering::Relaxed);
    let tmp = path.with_file_name(format!("{file_name}.{}.{}.tmp", std::process::id(), seq));
    let write_res = (|| -> std::io::Result<()> {
        let mut file = OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .open(&tmp)?;
        file.write_all(bytes)?;
        file.sync_all()?;
        Ok(())
    })();
    if let Err(err) = write_res {
        let _ = fs::remove_file(&tmp);
        return Err(err).with_context(|| format!("Could not write {:?}", tmp));
    }

    replace_file_atomic(&tmp, path)
}

fn replace_file_atomic(tmp: &Path, path: &Path) -> Result<()> {
    let mut last_err = None;
    for attempt in 0..10 {
        match fs::rename(tmp, path) {
            Ok(()) => return Ok(()),
            Err(err)
                if matches!(err.kind(), ErrorKind::PermissionDenied)
                    || err.raw_os_error() == Some(5)
                    || err.raw_os_error() == Some(32) =>
            {
                last_err = Some(err);
                thread::sleep(StdDuration::from_millis(20 * (attempt + 1)));
            }
            Err(err) => {
                let _ = fs::remove_file(tmp);
                return Err(err)
                    .with_context(|| format!("Could not move {:?} to {:?}", tmp, path));
            }
        }
    }
    let _ = fs::remove_file(tmp);
    Err(last_err.unwrap())
        .with_context(|| format!("Could not move {:?} to {:?}", tmp, path))
}

/// Exclusive lock backed by an OS file lock (LockFileEx / flock).
/// The OS releases it when the handle closes, including when the process
/// crashes or is killed, so there is no stale-lock cleanup. The lock file
/// itself is never deleted: deleting it would let a later opener lock a
/// different inode/file than a current holder.
struct AccountFileLock {
    _file: fs::File,
}

fn acquire_named_file_lock(
    lock_path: &Path,
    timeout_secs: u64,
    label: &str,
) -> Result<AccountFileLock> {
    if let Some(parent) = lock_path.parent() {
        fs::create_dir_all(parent)?;
    }
    let deadline = Instant::now() + StdDuration::from_secs(timeout_secs);

    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .open(lock_path)
        .with_context(|| format!("Could not open lock {:?}", lock_path))?;

    loop {
        match file.try_lock() {
            Ok(()) => return Ok(AccountFileLock { _file: file }),
            Err(fs::TryLockError::WouldBlock) => {
                if Instant::now() >= deadline {
                    anyhow::bail!(
                        "Timed out waiting for lock {:?} for '{}'",
                        lock_path,
                        label
                    );
                }
                thread::sleep(StdDuration::from_millis(15));
            }
            Err(fs::TryLockError::Error(err)) => {
                return Err(err).with_context(|| format!("Could not acquire lock {:?}", lock_path));
            }
        }
    }
}

fn acquire_account_lock(root: &Path, device_account: &str) -> Result<AccountFileLock> {
    let lock_path = account_files_dir(root)
        .join(".locks")
        .join(format!("{}.lock", safe_file_name(device_account)));
    acquire_named_file_lock(&lock_path, 10, device_account)
}

fn acquire_collection_lock(root: &Path, collection_key: &str) -> Result<AccountFileLock> {
    let lock_path = collections_dir(root)
        .join(".locks")
        .join(format!("{}.lock", safe_file_name(collection_key)));
    acquire_named_file_lock(&lock_path, 10, collection_key)
}

fn acquire_repair_archive_lock(root: &Path) -> Result<AccountFileLock> {
    let lock_path = dashboard_index::dashboard_cache_dir(root)
        .join("archive")
        .join(".repair_archive.lock");
    acquire_named_file_lock(&lock_path, 30, "repair-archive")
}

fn repair_archive_files(root: &Path) -> (PathBuf, PathBuf) {
    let archive_dir = dashboard_index::dashboard_cache_dir(root).join("archive");
    (
        archive_dir.join("accounts-repair.archive.json"),
        archive_dir.join("accounts-repair.archive.meta.json"),
    )
}

fn repair_archive_path(root: &Path) -> PathBuf {
    repair_archive_files(root).0
}

fn legacy_repair_snapshot_path(root: &Path) -> PathBuf {
    dashboard_index::dashboard_cache_dir(root)
        .join("archive")
        .join("accounts-data.snapshot.json")
}

fn repair_archive_lookup_from_accounts(accounts: &[Value]) -> HashMap<String, Value> {
    let mut lookup = HashMap::new();
    for account in accounts {
        let key = account
            .get("deviceAccount")
            .and_then(Value::as_str)
            .filter(|value| !value.trim().is_empty())
            .map(str::to_owned);
        let Some(key) = key else {
            continue;
        };
        lookup.insert(key, account.clone());
    }
    lookup
}

struct LazyRepairArchiveLookup {
    root: PathBuf,
    lookup: Option<HashMap<String, Value>>,
}

impl LazyRepairArchiveLookup {
    fn new(root: &Path) -> Self {
        Self {
            root: root.to_path_buf(),
            lookup: None,
        }
    }

    fn get(&mut self, device_account: &str) -> Option<Value> {
        if device_account.trim().is_empty() {
            return None;
        }
        if self.lookup.is_none() {
            self.lookup = Some(load_repair_archive_lookup(&self.root).unwrap_or_default());
        }
        self.lookup
            .as_ref()
            .and_then(|lookup| lookup.get(device_account).cloned())
    }
}

fn compute_repair_scan_signature(root: &Path) -> Result<(String, usize, u64)> {
    let accounts_dir = account_files_dir(root);
    let mut entries = Vec::new();

    if accounts_dir.exists() {
        for entry in
            fs::read_dir(&accounts_dir).with_context(|| format!("Could not read {:?}", accounts_dir))?
        {
            let path = entry?.path();
            if !path.is_file() {
                continue;
            }
            if !path
                .extension()
                .and_then(|ext| ext.to_str())
                .is_some_and(|ext| ext.eq_ignore_ascii_case("json"))
            {
                continue;
            }
            if path
                .file_name()
                .and_then(|name| name.to_str())
                .is_some_and(|name| name.ends_with(".json.tmp"))
            {
                continue;
            }

            let metadata = fs::metadata(&path)?;
            let name = path
                .file_name()
                .map(|value| value.to_string_lossy().to_string())
                .unwrap_or_default();
            let modified_ns = metadata
                .modified()
                .ok()
                .and_then(|ts| ts.duration_since(UNIX_EPOCH).ok())
                .map(|d| d.as_nanos())
                .unwrap_or(0);
            entries.push((name, metadata.len(), modified_ns));
        }
    }

    entries.sort_unstable();
    let mut manifest = String::new();
    let mut source_count = 0usize;
    let mut source_bytes = 0u64;

    for (name, len, modified_ns) in entries {
        source_count += 1;
        source_bytes = source_bytes.saturating_add(len);
        manifest.push_str(&name);
        manifest.push('|');
        manifest.push_str(&len.to_string());
        manifest.push('|');
        manifest.push_str(&modified_ns.to_string());
        manifest.push('\n');
    }

    let mut hasher = Sha256::new();
    hasher.update(manifest.as_bytes());
    let signature = format!("{:x}", hasher.finalize());
    Ok((signature, source_count, source_bytes))
}

fn load_repair_archive_lookup(root: &Path) -> Result<HashMap<String, Value>> {
    let source = repair_archive_path(root);
    if !source.exists() {
        return Ok(HashMap::new());
    }

    let payload: Value = serde_json::from_slice(
        &fs::read(&source).with_context(|| format!("Could not read {:?}", source))?,
    )
    .with_context(|| format!("Could not parse repair archive JSON {:?}", source))?;
    let accounts = payload
        .get("accounts")
        .and_then(Value::as_array)
        .context("Repair archive payload is missing accounts[]")?;
    Ok(repair_archive_lookup_from_accounts(accounts))
}

fn metadata_from_account_document(doc: &Value) -> Value {
    doc.get("metadata")
        .filter(|value| value.is_object())
        .cloned()
        .unwrap_or_else(|| json!({}))
}

fn remove_legacy_accounts_data_cache(root: &Path) {
    let cache_dir = dashboard_index::dashboard_cache_dir(root);
    for name in ["accounts-data.cache.json", "accounts-data.cache.meta.json"] {
        let _ = fs::remove_file(cache_dir.join(name));
    }
}

pub(crate) fn export_accounts_data_bytes(root: &Path) -> Result<Vec<u8>> {
    let _ = fs::create_dir_all(account_files_dir(root));
    let _ = fs::create_dir_all(collections_dir(root));
    let (signature, source_count, source_bytes) =
        dashboard_index::compute_dashboard_manifest_signature(root)?;
    let (archive_path, _) = repair_archive_files(root);
    if archive_path.is_file() {
        if let Ok(meta) = read_repair_archive_meta(root) {
            if meta.get("signature").and_then(Value::as_str) == Some(signature.as_str()) {
                if let Ok(bytes) = fs::read(&archive_path) {
                    if !bytes.is_empty() {
                        return Ok(bytes);
                    }
                }
            }
        }
    }
    let paths = gather_dashboard_paths(root)?;
    let (payload, _) = build_dashboard_payload(&paths, &signature, source_count, source_bytes)?;
    serde_json::to_vec(&payload).map_err(anyhow::Error::from)
}

fn stream_archive_accounts<F>(path: &Path, mut on_account: F) -> Result<()>
where
    F: FnMut(Value) -> Result<()>,
{
    use serde::de::{DeserializeSeed, IgnoredAny, MapAccess, SeqAccess, Visitor};
    use std::fmt;

    struct AccountsSeqSeed<'a, F>(&'a mut F);
    impl<'de, 'a, F: FnMut(Value) -> Result<()>> DeserializeSeed<'de> for AccountsSeqSeed<'a, F> {
        type Value = ();
        fn deserialize<D: serde::Deserializer<'de>>(
            self,
            deserializer: D,
        ) -> std::result::Result<(), D::Error> {
            struct SeqVisitor<'b, G>(&'b mut G);
            impl<'de, 'b, G: FnMut(Value) -> Result<()>> Visitor<'de> for SeqVisitor<'b, G> {
                type Value = ();
                fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
                    f.write_str("an accounts JSON array")
                }
                fn visit_seq<A: SeqAccess<'de>>(
                    self,
                    mut seq: A,
                ) -> std::result::Result<(), A::Error> {
                    while let Some(item) = seq.next_element::<Value>()? {
                        (self.0)(item).map_err(serde::de::Error::custom)?;
                    }
                    Ok(())
                }
            }
            deserializer.deserialize_seq(SeqVisitor(self.0))
        }
    }

    struct ArchiveRootSeed<'a, F>(&'a mut F);
    impl<'de, 'a, F: FnMut(Value) -> Result<()>> DeserializeSeed<'de> for ArchiveRootSeed<'a, F> {
        type Value = ();
        fn deserialize<D: serde::Deserializer<'de>>(
            self,
            deserializer: D,
        ) -> std::result::Result<(), D::Error> {
            struct RootVisitor<'b, G>(&'b mut G);
            impl<'de, 'b, G: FnMut(Value) -> Result<()>> Visitor<'de> for RootVisitor<'b, G> {
                type Value = ();
                fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
                    f.write_str("a repair archive JSON object")
                }
                fn visit_map<A: MapAccess<'de>>(
                    self,
                    mut map: A,
                ) -> std::result::Result<(), A::Error> {
                    while let Some(key) = map.next_key::<String>()? {
                        if key == "accounts" {
                            map.next_value_seed(AccountsSeqSeed(self.0))?;
                        } else {
                            let _ = map.next_value::<IgnoredAny>()?;
                        }
                    }
                    Ok(())
                }
            }
            deserializer.deserialize_map(RootVisitor(self.0))
        }
    }

    let file = fs::File::open(path).with_context(|| format!("Could not open {:?}", path))?;
    let reader = BufReader::with_capacity(256 * 1024, file);
    let mut deserializer = serde_json::Deserializer::from_reader(reader);
    ArchiveRootSeed(&mut on_account)
        .deserialize(&mut deserializer)
        .with_context(|| format!("Could not stream repair archive JSON {:?}", path))?;
    Ok(())
}

fn snapshot_accounts(root: &Path) -> Result<()> {
    remove_legacy_accounts_data_cache(root);
    let _archive_lock = acquire_repair_archive_lock(root)?;
    let (signature, _source_count, _source_bytes) =
        dashboard_index::compute_dashboard_manifest_signature(root)?;
    let (archive_path, meta_path) = repair_archive_files(root);
    if archive_path.exists() {
        if let Ok(old_meta) = read_repair_archive_meta(root) {
            if old_meta.get("signature").and_then(Value::as_str) == Some(signature.as_str()) {
                append_carddb_log(root, "snapshot_accounts skipped; signature unchanged");
                return Ok(());
            }
        }
    }

    let mut account_paths = Vec::new();
    collect_dashboard_json_paths(&account_files_dir(root), "accounts", &mut account_paths)?;
    account_paths.sort_by(|a, b| a.0.cmp(&b.0));

    if let Some(parent) = archive_path.parent() {
        fs::create_dir_all(parent)?;
    }
    let file_name = archive_path
        .file_name()
        .map(|name| name.to_string_lossy().to_string())
        .unwrap_or_else(|| "accounts-repair.archive.json".to_string());
    let seq = ATOMIC_TMP_COUNTER.fetch_add(1, Ordering::Relaxed);
    let tmp = archive_path.with_file_name(format!("{file_name}.{}.{}.tmp", std::process::id(), seq));

    let mut written_keys: HashSet<String> = HashSet::with_capacity(account_paths.len());
    let mut corrupt_stems: HashSet<String> = HashSet::new();
    let mut account_count = 0usize;
    let mut updated = 0usize;
    let mut skipped_count = 0usize;
    let mut preserved_corrupt = 0usize;

    let write_res: Result<()> = (|| {
        let file = OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .open(&tmp)
            .with_context(|| format!("Could not create {:?}", tmp))?;
        let mut writer = BufWriter::with_capacity(256 * 1024, file);
        writer.write_all(br#"{"ok":true,"source":"repair-archive","accounts":["#)?;

        for (source_file_name, path) in &account_paths {
            match load_dashboard_account_document(path, source_file_name) {
                Ok(doc) => {
                    if doc.get("sourceType").and_then(Value::as_str) == Some("collection") {
                        continue;
                    }
                    let Some(key) = doc
                        .get("deviceAccount")
                        .and_then(Value::as_str)
                        .filter(|value| !value.trim().is_empty())
                        .map(str::to_owned)
                    else {
                        continue;
                    };
                    if written_keys.insert(key) {
                        if account_count > 0 {
                            writer.write_all(b",")?;
                        }
                        serde_json::to_writer(&mut writer, &doc)?;
                        account_count += 1;
                        updated += 1;
                    }
                }
                Err(_) => {
                    skipped_count += 1;
                    if let Some(stem) = account_key_from_file(path) {
                        corrupt_stems.insert(stem);
                    }
                }
            }
        }

        // Only stream the previous archive when at least one live account file
        // is unreadable/corrupt, preserving its last good backup while pruning
        // tombstones for all deleted accounts.
        if !corrupt_stems.is_empty() {
            let fallback_source = if archive_path.is_file() {
                Some(archive_path.clone())
            } else {
                let legacy = legacy_repair_snapshot_path(root);
                if legacy.is_file() { Some(legacy) } else { None }
            };
            if let Some(source) = fallback_source {
                if let Err(err) = stream_archive_accounts(&source, |account| {
                    let Some(key) = account
                        .get("deviceAccount")
                        .and_then(Value::as_str)
                        .filter(|value| !value.trim().is_empty())
                        .map(str::to_owned)
                    else {
                        return Ok(());
                    };
                    if written_keys.contains(&key) {
                        return Ok(());
                    }
                    let is_corrupt = corrupt_stems.contains(&key)
                        || corrupt_stems.contains(&safe_file_name(&key));
                    if is_corrupt && written_keys.insert(key) {
                        if account_count > 0 {
                            writer.write_all(b",")?;
                        }
                        serde_json::to_writer(&mut writer, &account)?;
                        account_count += 1;
                        preserved_corrupt += 1;
                    }
                    Ok(())
                }) {
                    append_carddb_log(
                        root,
                        &format!(
                            "snapshot_accounts warning: could not stream prior archive {:?}: {err:#}",
                            source
                        ),
                    );
                }
            }
        }

        write!(writer, r#"],"accountCount":{account_count}}}"#)?;
        writer.flush()?;
        let inner = writer
            .into_inner()
            .map_err(|e| anyhow::anyhow!("Could not flush archive writer: {}", e.error()))?;
        inner.sync_all()?;
        Ok(())
    })();

    if let Err(err) = write_res {
        let _ = fs::remove_file(&tmp);
        return Err(err);
    }

    replace_file_atomic(&tmp, &archive_path)?;

    let mut meta_payload = json!({
        "signature": signature,
        "accountCount": account_count,
        "updatedFromSnapshot": updated,
        "preservedCorrupt": preserved_corrupt,
        "skippedCount": skipped_count,
        "generatedAt": Utc::now().to_rfc3339(),
        "generator": "carddb",
    });
    let old_meta = read_repair_archive_meta(root).unwrap_or_else(|_| json!({}));
    for key in ["lastRepairSignature", "lastRepairCorrupted", "lastRepairAt"] {
        if let Some(value) = old_meta.get(key) {
            meta_payload[key] = value.clone();
        }
    }
    write_file_atomic(&meta_path, &serde_json::to_vec(&meta_payload)?)?;

    append_carddb_log(
        root,
        &format!(
            "snapshot_accounts streamed {account_count} accounts (updated={updated}, preserved_corrupt={preserved_corrupt}, skipped={skipped_count}) to {:?}",
            archive_path
        ),
    );
    Ok(())
}

fn is_account_json_corrupted(path: &Path) -> Result<bool> {
    let bytes = fs::read(path).with_context(|| format!("Could not read {:?}", path))?;
    if bytes.is_empty() {
        return Ok(true);
    }

    let sample_len = bytes.len().min(4096);
    if bytes[..sample_len].iter().all(|byte| *byte == 0) {
        return Ok(true);
    }

    let Ok(text) = std::str::from_utf8(&bytes) else {
        return Ok(true);
    };
    let Ok(parsed) = serde_json::from_str::<Value>(text.trim_start_matches('\u{feff}')) else {
        return Ok(true);
    };
    Ok(!parsed.is_object())
}

fn read_repair_archive_meta(root: &Path) -> Result<Value> {
    let (_, meta_path) = repair_archive_files(root);
    if !meta_path.exists() {
        return Ok(json!({}));
    }
    let text = fs::read_to_string(&meta_path).with_context(|| format!("Could not read {:?}", meta_path))?;
    Ok(serde_json::from_str(&text).unwrap_or_else(|_| json!({})))
}

fn write_repair_scan_state(root: &Path, signature: &str, corrupted: usize) -> Result<()> {
    let (_, meta_path) = repair_archive_files(root);
    let mut meta = read_repair_archive_meta(root)?;
    let Some(obj) = meta.as_object_mut() else {
        return Ok(());
    };
    obj.insert("lastRepairSignature".to_owned(), json!(signature));
    obj.insert("lastRepairCorrupted".to_owned(), json!(corrupted));
    obj.insert(
        "lastRepairAt".to_owned(),
        json!(Utc::now().to_rfc3339()),
    );
    if let Some(parent) = meta_path.parent() {
        fs::create_dir_all(parent)?;
    }
    write_file_atomic(&meta_path, &serde_json::to_vec(&meta)?)?;
    Ok(())
}

fn should_skip_repair_scan(root: &Path, signature: &str) -> Result<bool> {
    let meta = read_repair_archive_meta(root)?;
    Ok(meta
        .get("lastRepairSignature")
        .and_then(Value::as_str)
        .is_some_and(|stored| stored == signature)
        && meta
            .get("lastRepairCorrupted")
            .and_then(Value::as_u64)
            .unwrap_or(1) == 0)
}

fn backup_corrupted_account_file(root: &Path, path: &Path, device_account: &str) -> Result<()> {
    let backup_dir = account_files_dir(root).join("_repair_backup");
    fs::create_dir_all(&backup_dir)?;
    let stamp = Utc::now().format("%Y%m%d_%H%M%S");
    let backup_path = backup_dir.join(format!("{device_account}_{stamp}.corrupted"));
    fs::copy(path, &backup_path)
        .with_context(|| format!("Could not back up {:?} to {:?}", path, backup_path))?;
    Ok(())
}

fn repair_accounts_from_snapshot(root: &Path) -> Result<()> {
    let (signature, _, _) = compute_repair_scan_signature(root)?;
    if should_skip_repair_scan(root, &signature)? {
        let summary = format!(
            "repair_accounts_from_snapshot skipped; signature unchanged and last scan had 0 corrupted source={:?}",
            repair_archive_path(root)
        );
        append_carddb_log(root, &summary);
        println!("{summary}");
        return Ok(());
    }

    let source = repair_archive_path(root);
    let accounts_dir = account_files_dir(root);
    if !accounts_dir.exists() {
        append_carddb_log(root, "repair_accounts_from_snapshot: accounts directory missing");
        return Ok(());
    }

    let mut scanned = 0usize;
    let mut corrupted = 0usize;
    let mut repaired = 0usize;
    let mut missing = 0usize;
    let mut failed = 0usize;
    let mut repair_lookup: Option<HashMap<String, Value>> = None;

    for entry in fs::read_dir(&accounts_dir).with_context(|| format!("Could not read {:?}", accounts_dir))?
    {
        let path = entry?.path();
        if !path.is_file() {
            continue;
        }
        if !path
            .extension()
            .and_then(|ext| ext.to_str())
            .is_some_and(|ext| ext.eq_ignore_ascii_case("json"))
        {
            continue;
        }
        if path
            .file_name()
            .and_then(|name| name.to_str())
            .is_some_and(|name| name.ends_with(".json.tmp"))
        {
            continue;
        }

        scanned += 1;
        let precheck_corrupted = match is_account_json_corrupted(&path) {
            Ok(flag) => flag,
            Err(err) => {
                failed += 1;
                append_carddb_log(
                    root,
                    &format!("repair_accounts_from_snapshot read error for {:?}: {err:#}", path),
                );
                continue;
            }
        };
        if !precheck_corrupted {
            continue;
        }

        let device_account = account_key_from_file(&path).unwrap_or_default();
        if device_account.is_empty() {
            corrupted += 1;
            failed += 1;
            append_carddb_log(
                root,
                &format!("repair_accounts_from_snapshot skipped corrupt file without key: {:?}", path),
            );
            continue;
        }

        let _lock = match acquire_account_lock(root, &device_account) {
            Ok(lock) => lock,
            Err(err) => {
                failed += 1;
                append_carddb_log(
                    root,
                    &format!(
                        "repair_accounts_from_snapshot lock failed for {device_account}: {err:#}"
                    ),
                );
                continue;
            }
        };
        match is_account_json_corrupted(&path) {
            Ok(true) => {}
            Ok(false) => continue,
            Err(err) => {
                failed += 1;
                append_carddb_log(
                    root,
                    &format!("repair_accounts_from_snapshot locked read error for {:?}: {err:#}", path),
                );
                continue;
            }
        }

        corrupted += 1;
        if repair_lookup.is_none() {
            repair_lookup = if source.exists() {
                Some(load_repair_archive_lookup(root)?)
            } else {
                append_carddb_log(
                    root,
                    "repair_accounts_from_snapshot: corrupt files found but no repair archive available",
                );
                Some(HashMap::new())
            };
        }
        let lookup = repair_lookup.as_ref().expect("repair lookup loaded");

        let Some(snapshot_doc) = lookup.get(&device_account) else {
            missing += 1;
            append_carddb_log(
                root,
                &format!(
                    "repair_accounts_from_snapshot could not restore {device_account}: not in repair archive"
                ),
            );
            continue;
        };

        if let Err(err) = backup_corrupted_account_file(root, &path, &device_account) {
            append_carddb_log(
                root,
                &format!(
                    "repair_accounts_from_snapshot backup failed for {device_account}: {err:#}"
                ),
            );
        }

        if let Err(err) = write_account_document(root, &device_account, snapshot_doc) {
            failed += 1;
            append_carddb_log(
                root,
                &format!(
                    "repair_accounts_from_snapshot write failed for {device_account}: {err:#}"
                ),
            );
            continue;
        }
        if let Err(err) = format_account_unlocked(root, &device_account) {
            failed += 1;
            append_carddb_log(
                root,
                &format!(
                    "repair_accounts_from_snapshot format failed for {device_account}: {err:#}"
                ),
            );
            continue;
        }
        repaired += 1;
    }

    let summary = format!(
        "repair_accounts_from_snapshot scanned={scanned} corrupted={corrupted} repaired={repaired} missing_from_archive={missing} failed={failed} source={:?}",
        repair_archive_path(root)
    );
    append_carddb_log(root, &summary);
    {
        let _archive_lock = acquire_repair_archive_lock(root)?;
        write_repair_scan_state(root, &signature, corrupted)?;
    }
    println!("{summary}");
    Ok(())
}

fn modified_ns_from_metadata(meta: &fs::Metadata) -> u128 {
    meta.modified()
        .unwrap_or(SystemTime::UNIX_EPOCH)
        .duration_since(UNIX_EPOCH)
        .unwrap_or(StdDuration::ZERO)
        .as_nanos()
}

fn parse_dashboard_account_bytes(bytes: &[u8], path: &Path, file_name: &str) -> Result<Value> {
    let text = std::str::from_utf8(bytes)
        .with_context(|| format!("Account JSON {:?} is not valid UTF-8", path))?;
    let mut value: Value = serde_json::from_str(text.trim_start_matches('\u{feff}'))
        .with_context(|| format!("Could not parse {:?}", path))?;
    if !value.is_object() {
        anyhow::bail!("Account JSON is not an object.");
    }

    let fallback_account = path
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_default();
    let obj = value.as_object_mut().expect("dashboard account object");
    let device_account_blank = obj
        .get("deviceAccount")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or("")
        .is_empty();
    if device_account_blank {
        obj.insert("deviceAccount".to_owned(), json!(fallback_account));
    }
    if obj.get("metadata").map_or(true, Value::is_null) {
        obj.insert("metadata".to_owned(), json!({}));
    }
    if obj.get("pulls").map_or(true, Value::is_null) {
        obj.insert("pulls".to_owned(), json!([]));
    }
    if obj.get("registeredCards").map_or(true, Value::is_null) {
        obj.insert("registeredCards".to_owned(), json!([]));
    }
    if obj.get("tradedCards").map_or(true, Value::is_null) {
        obj.insert("tradedCards".to_owned(), json!({}));
    }
    if obj.get("sharedCards").map_or(true, Value::is_null) {
        obj.insert("sharedCards".to_owned(), json!({}));
    }
    hoist_card_marks_from_metadata(obj);
    obj.insert("sourceFileName".to_owned(), json!(file_name));
    if is_collection_path(path) {
        obj.insert("sourceType".to_owned(), json!("collection"));
        let collection_id_blank = obj
            .get("collectionId")
            .and_then(Value::as_str)
            .map(str::trim)
            .unwrap_or("")
            .is_empty();
        if collection_id_blank {
            obj.insert("collectionId".to_owned(), json!(fallback_account));
        }
        let display_name_blank = obj
            .get("displayName")
            .and_then(Value::as_str)
            .map(str::trim)
            .unwrap_or("")
            .is_empty();
        if display_name_blank {
            let collection_id = obj
                .get("collectionId")
                .and_then(Value::as_str)
                .unwrap_or(&fallback_account);
            obj.insert("displayName".to_owned(), json!(collection_id));
        }
        if obj.get("pulls").and_then(Value::as_array).is_some_and(|pulls| !pulls.is_empty()) {
            obj.insert("pulls".to_owned(), json!([]));
        }
    }
    Ok(value)
}

pub(crate) fn load_dashboard_account_document(path: &Path, file_name: &str) -> Result<Value> {
    let bytes = fs::read(path).with_context(|| format!("Could not read {:?}", path))?;
    parse_dashboard_account_bytes(&bytes, path, file_name)
}

pub(crate) fn load_dashboard_account_document_with_fingerprint(
    path: &Path,
    file_name: &str,
) -> Result<(Value, u64, u128)> {
    let mut file =
        fs::File::open(path).with_context(|| format!("Could not read {:?}", path))?;
    let meta = file
        .metadata()
        .with_context(|| format!("Could not stat {:?}", path))?;
    let size = meta.len();
    let modified_ns = modified_ns_from_metadata(&meta);
    let mut bytes = Vec::with_capacity(size.min(4 * 1024 * 1024) as usize);
    file.read_to_end(&mut bytes)
        .with_context(|| format!("Could not read {:?}", path))?;
    let doc = parse_dashboard_account_bytes(&bytes, path, file_name)?;
    Ok((doc, size, modified_ns))
}

fn merge_card_db(root: &Path) -> Result<()> {
    append_carddb_log(root, "merge_card_db entered");
    migrate_legacy_card_database(root)?;
    append_carddb_log(root, "merge_card_db completed");
    Ok(())
}

fn parse_csv_line(line: &str) -> Vec<String> {
    let mut fields = Vec::new();
    let mut field = String::new();
    let mut chars = line.chars().peekable();
    let mut in_quotes = false;

    while let Some(ch) = chars.next() {
        match ch {
            '"' if in_quotes && chars.peek() == Some(&'"') => {
                field.push('"');
                chars.next();
            }
            '"' => in_quotes = !in_quotes,
            ',' if !in_quotes => {
                fields.push(field);
                field = String::new();
            }
            _ => field.push(ch),
        }
    }
    fields.push(field);
    fields
}

fn pulls_from_fields(
    fields: &[String],
    cardmap: Option<&HashMap<String, String>>,
) -> Option<(String, Vec<Value>)> {
    if fields.len() < 4 {
        return None;
    }

    let timestamp = fields[0].trim().trim_start_matches('\u{feff}');
    if timestamp.eq_ignore_ascii_case("Timestamp") || timestamp.is_empty() {
        return None;
    }
    let timestamp = normalize_pull_timestamp(timestamp).unwrap_or_else(|| timestamp.to_owned());

    let device_account = fields[1].trim();
    if device_account.is_empty() {
        return None;
    }

    let cards: Vec<String> = fields[3]
        .split('|')
        .map(str::trim)
        .filter(|s| is_valid_card_id(s))
        .map(str::to_owned)
        .collect();

    if cards.is_empty() {
        return None;
    }

    let has_multiple_packs = fields[2]
        .split(',')
        .filter(|s| !s.trim().is_empty())
        .count()
        > 1;
    if has_multiple_packs {
        let cardmap = cardmap?;
        let mut cards_by_pack: BTreeMap<String, Vec<Value>> = BTreeMap::new();
        for card in cards {
            let pack = cardmap
                .get(&card)
                .cloned()
                .unwrap_or_else(|| "unknown".to_owned());
            cards_by_pack.entry(pack).or_default().push(json!(card));
        }

        let pulls = cards_by_pack
            .into_iter()
            .map(|(pack, cards)| {
                json!({
                    "timestamp": timestamp,
                    "pack": pack,
                    "cards": cards,
                })
            })
            .collect();
        return Some((device_account.to_owned(), pulls));
    }

    let pull = json!({
        "timestamp": timestamp,
        "pack": fields[2].trim(),
        "cards": cards.into_iter().map(|card| json!(card)).collect::<Vec<_>>(),
    });
    Some((device_account.to_owned(), vec![pull]))
}

fn import_card_rows(root: &Path, csv_text: &str) -> Result<()> {
    let mut imported = 0usize;
    let mut cardmap: Option<HashMap<String, String>> = None;
    for line in csv_text.lines() {
        let line = line.trim_end_matches('\r');
        if line.trim().is_empty() {
            continue;
        }
        let fields = parse_csv_line(line);
        let multi_pack_row = fields
            .get(2)
            .is_some_and(|pack| pack.split(',').filter(|s| !s.trim().is_empty()).count() > 1);
        if multi_pack_row {
            let cards = card_ids_from_csv_fields(&fields);
            let needs_cardmap = cardmap
                .as_ref()
                .map(|map| cards.iter().any(|card| !map.contains_key(card)))
                .unwrap_or(true);
            if needs_cardmap {
                append_carddb_log(
                    root,
                    "import_card_rows loading cardmap for multi-pack CSV rows",
                );
                cardmap = Some(load_cardmap_for_cards(root, &cards)?);
            }
        }

        if let Some((device_account, pulls)) = pulls_from_fields(&fields, cardmap.as_ref()) {
            for pull in pulls {
                append_pull_to_account_file(root, &device_account, pull)?;
                imported += 1;
            }
        }
    }
    append_carddb_log(
        root,
        &format!("import_card_rows completed; imported={imported}"),
    );
    Ok(())
}

fn migrate_legacy_card_database(root: &Path) -> Result<()> {
    let db_path = cards_dir(root).join("Card_Database.csv");
    if !db_path.exists() || fs::metadata(&db_path)?.len() == 0 {
        append_carddb_log(
            root,
            &format!(
                "migrate_legacy_card_database skipped; missing_or_empty={:?}",
                db_path
            ),
        );
        return Ok(());
    }

    let db_len = fs::metadata(&db_path)?.len();
    append_carddb_log(
        root,
        &format!(
            "migrate_legacy_card_database importing {:?}; bytes={db_len}",
            db_path
        ),
    );
    let content = fs::read_to_string(&db_path)
        .with_context(|| format!("Could not read legacy card database {:?}", db_path))?;
    import_card_rows(root, &content)?;

    let migrated = db_path.with_file_name(format!(
        "Card_Database.csv.migrated_{}",
        Local::now().format("%Y%m%d%H%M%S")
    ));
    fs::rename(&db_path, &migrated)
        .with_context(|| format!("Could not archive legacy card database to {:?}", migrated))?;
    append_carddb_log(
        root,
        &format!("migrate_legacy_card_database archived to {:?}", migrated),
    );
    Ok(())
}

fn load_store(path: &Path) -> Result<Value> {
    if !path.exists() || fs::metadata(path)?.len() == 0 {
        return Ok(json!({ "accounts": {} }));
    }

    let text = fs::read_to_string(path).with_context(|| format!("Could not read {:?}", path))?;
    let text = text.trim_start_matches('\u{feff}');
    let value: Value =
        serde_json::from_str(text).with_context(|| format!("Could not parse {:?}", path))?;
    Ok(ensure_store(value))
}

fn ensure_store(mut value: Value) -> Value {
    if !value.is_object() {
        value = json!({});
    }
    let obj = value.as_object_mut().expect("object");
    if !obj.get("accounts").is_some_and(Value::is_object) {
        obj.insert("accounts".to_owned(), json!({}));
    }
    normalize_store_keys(&mut value);
    value
}

fn normalize_store_keys(store: &mut Value) {
    let Some(accounts) = store.get_mut("accounts").and_then(Value::as_object_mut) else {
        return;
    };

    let old = std::mem::take(accounts);
    for (key, mut account) in old {
        let new_key = account_key(&key, &account);
        if let Some(obj) = account.as_object_mut() {
            obj.remove("deviceAccount");
        }
        if let Some(existing) = accounts.get_mut(&new_key) {
            merge_account(existing, &account);
        } else {
            accounts.insert(new_key, account);
        }
    }
}

fn compact_store_for_write(store: &Value) -> Value {
    let mut output = ensure_store(store.clone());
    let Some(accounts) = output.get_mut("accounts").and_then(Value::as_object_mut) else {
        return output;
    };

    for account in accounts.values_mut() {
        compact_account_for_write(account);
    }
    output
}

fn hoist_card_marks_from_metadata(obj: &mut Map<String, Value>) {
    let moved_marks = {
        let Some(metadata) = obj.get_mut("metadata").and_then(Value::as_object_mut) else {
            return;
        };
        ["tradedCards", "sharedCards"]
            .into_iter()
            .filter_map(|key| metadata.remove(key).map(|legacy| (key, legacy)))
            .collect::<Vec<_>>()
    };

    for (key, legacy) in moved_marks {
        let Some(legacy_obj) = legacy.as_object() else {
            continue;
        };
        if legacy_obj.is_empty() {
            continue;
        }
        let root_obj = obj.entry(key.to_owned()).or_insert_with(|| json!({}));
        if !root_obj.is_object() {
            *root_obj = json!({});
        }
        let target = root_obj.as_object_mut().expect("marks object");
        for (card_id, val) in legacy_obj {
            target
                .entry(card_id.clone())
                .or_insert_with(|| val.clone());
        }
    }
}

fn compact_account_for_write(account: &mut Value) {
    let Some(obj) = account.as_object_mut() else {
        return;
    };

    obj.remove("deviceAccount");
    normalize_legacy_last_modified(obj, "");

    let file_name = obj
        .get("fileName")
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_owned();

    if obj
        .get("instance")
        .and_then(Value::as_str)
        .unwrap_or("")
        .is_empty()
    {
        obj.remove("instance");
    }
    if file_name.is_empty() {
        obj.remove("fileName");
    }

    if obj
        .get("packCount")
        .and_then(|value| {
            value
                .as_i64()
                .or_else(|| value.as_str().and_then(|s| s.parse().ok()))
        })
        .is_some_and(|pack_count| pack_count == 0)
    {
        obj.remove("packCount");
    }

    if let Some(created_at) = obj.get("createdAt").cloned() {
        if let Some(normalized) = normalize_created_at_value(&created_at) {
            obj.insert("createdAt".to_owned(), normalized);
        } else {
            obj.remove("createdAt");
        }
    }

    for key in ["lastPackPulled", "lastLoggedIn"] {
        if obj
            .get(key)
            .is_some_and(|value| value_is_zeroish(value) || value.as_str() == Some(""))
        {
            obj.remove(key);
        }
    }

    if obj
        .get("shinedust")
        .is_some_and(|value| !shinedust_is_meaningful(value))
    {
        obj.remove("shinedust");
    }

    if let Some(flags) = obj.get_mut("flags") {
        if let Some(flags_obj) = flags.as_object_mut() {
            flags_obj.retain(|_, flag| flag_is_meaningful(flag));
            for flag in flags_obj.values_mut() {
                compact_flag_for_write(flag);
            }
        }
        if flags.as_object().map_or(true, Map::is_empty) {
            obj.remove("flags");
        }
    }
}

fn value_truthy(value: &Value) -> bool {
    value.as_bool().unwrap_or(false) || value.as_i64().unwrap_or(0) != 0
}

fn add_days_stamp(timestamp: &str, days: i64) -> String {
    parse_local(timestamp)
        .map(|dt| {
            (dt + Duration::days(days))
                .format("%Y%m%d%H%M%S")
                .to_string()
        })
        .unwrap_or_default()
}

fn normalize_legacy_last_modified(obj: &mut Map<String, Value>, fallback_modified: &str) {
    let legacy_modified = obj
        .remove("lastModified")
        .and_then(|value| value.as_str().map(str::to_owned))
        .filter(|value| !value.is_empty())
        .unwrap_or_else(|| fallback_modified.to_owned());

    if legacy_modified.is_empty() {
        return;
    }

    if obj
        .get("lastPackPulled")
        .is_none_or(|value| value_is_zeroish(value) || value.as_str() == Some(""))
    {
        obj.insert("lastPackPulled".to_owned(), json!(legacy_modified.clone()));
    }

    let Some(t_flag) = obj
        .get_mut("flags")
        .and_then(Value::as_object_mut)
        .and_then(|flags| flags.get_mut("T"))
        .and_then(Value::as_object_mut)
    else {
        return;
    };

    if t_flag.get("value").is_some_and(value_truthy) {
        let valid_until = add_days_stamp(&legacy_modified, 5);
        if !valid_until.is_empty() {
            t_flag.insert("validUntil".to_owned(), json!(valid_until));
        }
    }
}

fn compact_flag_for_write(flag: &mut Value) {
    let Some(obj) = flag.as_object_mut() else {
        return;
    };
    if obj
        .get("value")
        .is_some_and(|value| !value.as_bool().unwrap_or(false) && value.as_i64().unwrap_or(0) == 0)
    {
        obj.remove("value");
    }
    if obj.get("setAt").and_then(Value::as_str) == Some("") {
        obj.remove("setAt");
    }
    if obj.get("validUntil").and_then(Value::as_str) == Some("") {
        obj.remove("validUntil");
    }
}

fn write_store(path: &Path, store: &Value) -> Result<()> {
    let output = compact_store_for_write(store);
    let data = serde_json::to_string_pretty(&output)? + "\n";
    write_file_atomic(path, data.as_bytes())
}

#[derive(serde::Deserialize)]
struct AccountMetadataOnly {
    #[serde(rename = "deviceAccount")]
    device_account: Option<String>,
    metadata: Option<Value>,
}

fn load_account_file(path: &Path, fallback_key: &str) -> Result<(String, Value)> {
    let text = fs::read_to_string(path).with_context(|| format!("Could not read {:?}", path))?;
    let parsed: AccountMetadataOnly = serde_json::from_str(text.trim_start_matches('\u{feff}'))
        .with_context(|| format!("Could not parse {:?}", path))?;
    let key = parsed
        .device_account
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| fallback_key.to_owned());
    let metadata = parsed.metadata.unwrap_or_else(|| json!({}));
    Ok((key, metadata))
}

fn account_files_exist(root: &Path) -> bool {
    let dir = account_files_dir(root);
    if !dir.exists() {
        return false;
    }
    fs::read_dir(dir)
        .ok()
        .into_iter()
        .flatten()
        .filter_map(Result::ok)
        .any(|entry| {
            entry
                .path()
                .extension()
                .and_then(|e| e.to_str())
                .is_some_and(|e| e.eq_ignore_ascii_case("json"))
        })
}

fn normalize_account_document(mut value: Value, device_account: &str) -> Value {
    if !value.is_object() {
        value = json!({});
    }
    let obj = value.as_object_mut().expect("object");
    obj.entry("deviceAccount".to_owned())
        .or_insert_with(|| json!(device_account));
    obj.entry("metadata".to_owned())
        .or_insert_with(|| json!({}));
    obj.entry("pulls".to_owned()).or_insert_with(|| json!([]));
    obj.entry("registeredCards")
        .or_insert_with(|| json!([]));
    obj.entry("tradedCards")
        .or_insert_with(|| json!({}));
    obj.entry("sharedCards")
        .or_insert_with(|| json!({}));
    hoist_card_marks_from_metadata(obj);
    value
}

fn load_account_document(root: &Path, path: &Path, device_account: &str) -> Result<Value> {
    if path.exists() {
        let bytes = fs::read(path).with_context(|| format!("Could not read {:?}", path))?;
        let sample_len = bytes.len().min(4096);
        let empty_or_nul = bytes.is_empty() || bytes[..sample_len].iter().all(|byte| *byte == 0);
        let parsed = if empty_or_nul {
            None
        } else {
            std::str::from_utf8(&bytes)
                .ok()
                .and_then(|text| serde_json::from_str::<Value>(text.trim_start_matches('\u{feff}')).ok())
        };
        if let Some(value) = parsed {
            return Ok(normalize_account_document(value, device_account));
        }

        if let Err(err) = backup_corrupted_account_file(root, path, device_account) {
            append_carddb_log(
                root,
                &format!(
                    "load_account_document could not back up corrupted {:?}: {err:#}",
                    path
                ),
            );
        }
        if let Ok(lookup) = load_repair_archive_lookup(root) {
            if let Some(snapshot_doc) = lookup.get(device_account).cloned() {
                append_carddb_log(
                    root,
                    &format!(
                        "load_account_document recovered corrupted {:?} from repair archive",
                        path
                    ),
                );
                return Ok(normalize_account_document(snapshot_doc, device_account));
            }
        }
        anyhow::bail!(
            "Account JSON {:?} is corrupted and could not be recovered from repair archive (backed up to _repair_backup)",
            path
        );
    }

    Ok(json!({
        "deviceAccount": device_account,
        "metadata": {},
        "pulls": [],
        "registeredCards": [],
        "tradedCards": {},
        "sharedCards": {}
    }))
}

fn write_account_document(root: &Path, device_account: &str, doc: &Value) -> Result<()> {
    let path = account_file_path(root, device_account);
    let data = serde_json::to_string_pretty(doc)? + "\n";
    write_file_atomic(&path, data.as_bytes())
}

fn format_account_unlocked(root: &Path, device_account: &str) -> Result<()> {
    if device_account.trim().is_empty() {
        return Ok(());
    }

    let path = account_file_path(root, device_account);
    if !path.exists() {
        return Ok(());
    }

    let mut doc = load_account_document(root, &path, device_account)?;
    if let Some(obj) = doc.as_object_mut() {
        hoist_card_marks_from_metadata(obj);
        if let Some(metadata) = doc.get_mut("metadata") {
            compact_account_for_write(metadata);
        }
    }
    write_account_document(root, device_account, &doc)
}

fn format_account(root: &Path, device_account: &str) -> Result<()> {
    if device_account.trim().is_empty() {
        return Ok(());
    }
    let _lock = acquire_account_lock(root, device_account)?;
    format_account_unlocked(root, device_account)
}

fn write_account_metadata(root: &Path, device_account: &str, metadata: &Value) -> Result<()> {
    let _lock = acquire_account_lock(root, device_account)?;
    let path = account_file_path(root, device_account);
    let mut doc = load_account_document(root, &path, device_account)?;
    doc["metadata"] = {
        let mut metadata = metadata.clone();
        compact_account_for_write(&mut metadata);
        metadata
    };
    write_account_document(root, device_account, &doc)
}

fn append_pull_to_account_file(root: &Path, device_account: &str, pull: Value) -> Result<()> {
    let _lock = acquire_account_lock(root, device_account)?;
    let path = account_file_path(root, device_account);
    let mut doc = load_account_document(root, &path, device_account)?;
    if !doc["pulls"].is_array() {
        doc["pulls"] = json!([]);
    }
    doc["pulls"].as_array_mut().expect("pulls array").push(pull);
    write_account_document(root, device_account, &doc)
}

pub(crate) fn is_valid_device_account(value: &str) -> bool {
    (8..=64).contains(&value.len()) && value.chars().all(|c| c.is_ascii_hexdigit())
}

fn count_json_object_entries(value: &Value) -> usize {
    value.as_object().map(|map| map.len()).unwrap_or(0)
}

pub(crate) struct SetAccountCardMarksOutcome {
    pub status: u16,
    pub payload: Value,
}

pub(crate) fn set_account_card_marks_from_payload(
    root: &Path,
    payload: Value,
) -> SetAccountCardMarksOutcome {
    let fail = |status: u16, error: &str| SetAccountCardMarksOutcome {
        status,
        payload: json!({ "ok": false, "error": error }),
    };

    let Some(device_account) = payload
        .get("deviceAccount")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .map(str::to_owned)
    else {
        return fail(400, "Missing 'deviceAccount' field.");
    };

    if !is_valid_device_account(&device_account) {
        return fail(400, "Invalid deviceAccount.");
    }

    let has_traded = payload.get("tradedCards").is_some();
    let has_shared = payload.get("sharedCards").is_some();
    if !has_traded && !has_shared {
        return fail(400, "Missing 'tradedCards' and/or 'sharedCards' field.");
    }

    let path = account_file_path(root, &device_account);
    if !path.exists() {
        return fail(
            404,
            &format!("Account JSON not found for deviceAccount '{device_account}'."),
        );
    }

    let _lock = match acquire_account_lock(root, &device_account) {
        Ok(lock) => lock,
        Err(err) => {
            return fail(500, &format!("Failed to lock account JSON: {err:#}"));
        }
    };

    let mut doc = match load_account_document(root, &path, &device_account) {
        Ok(doc) => doc,
        Err(err) => {
            return fail(500, &format!("Failed to read account JSON: {err:#}"));
        }
    };

    let stored_account = doc
        .get("deviceAccount")
        .and_then(Value::as_str)
        .unwrap_or("");
    if stored_account != device_account {
        return fail(400, "deviceAccount mismatch in account JSON.");
    }

    let mut traded_count = 0usize;
    let mut shared_count = 0usize;
    if has_traded {
        let Some(traded) = payload.get("tradedCards").filter(|v| v.is_object()) else {
            return fail(400, "'tradedCards' must be a JSON object.");
        };
        traded_count = count_json_object_entries(traded);
        doc["tradedCards"] = traded.clone();
    }
    if has_shared {
        let Some(shared) = payload.get("sharedCards").filter(|v| v.is_object()) else {
            return fail(400, "'sharedCards' must be a JSON object.");
        };
        shared_count = count_json_object_entries(shared);
        doc["sharedCards"] = shared.clone();
    }

    if let Some(obj) = doc.as_object_mut() {
        hoist_card_marks_from_metadata(obj);
        if let Some(metadata) = doc.get_mut("metadata") {
            compact_account_for_write(metadata);
        }
    }

    if let Err(err) = write_account_document(root, &device_account, &doc) {
        return fail(500, &format!("Failed to write account JSON: {err:#}"));
    }
    drop(_lock);
    if let Err(err) = dashboard_db::reindex_account_source_file(root, &device_account) {
        eprintln!("sqlite reindex after card marks failed: {err:#}");
    }

    SetAccountCardMarksOutcome {
        status: 200,
        payload: json!({
            "ok": true,
            "deviceAccount": device_account,
            "tradedCount": traded_count,
            "sharedCount": shared_count,
            "path": path.display().to_string(),
        }),
    }
}

fn json_amount_i64(value: Option<&Value>) -> i64 {
    let Some(val) = value else {
        return 0;
    };
    if let Some(n) = val.as_i64() {
        return n;
    }
    if let Some(f) = val.as_f64().filter(|f| f.is_finite()) {
        return f.round() as i64;
    }
    if let Some(s) = val.as_str() {
        if let Ok(n) = s.trim().parse::<i64>() {
            return n;
        }
        if let Ok(f) = s.trim().parse::<f64>() {
            if f.is_finite() {
                return f.round() as i64;
            }
        }
    }
    0
}

pub(crate) fn deduct_account_shinedust_from_payload(
    root: &Path,
    payload: Value,
) -> SetAccountCardMarksOutcome {
    let fail = |status: u16, error: &str| SetAccountCardMarksOutcome {
        status,
        payload: json!({ "ok": false, "error": error }),
    };

    let Some(device_account) = payload
        .get("deviceAccount")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .map(str::to_owned)
    else {
        return fail(400, "Missing 'deviceAccount' field.");
    };

    if !is_valid_device_account(&device_account) {
        return fail(400, "Invalid deviceAccount.");
    }

    let deduct = json_amount_i64(payload.get("deduct")).max(0);
    let credit = json_amount_i64(payload.get("credit")).max(0);
    if deduct > 0 && credit > 0 {
        return fail(400, "Specify either 'deduct' or 'credit', not both.");
    }
    if deduct == 0 && credit == 0 {
        return SetAccountCardMarksOutcome {
            status: 200,
            payload: json!({
                "ok": true,
                "skipped": true,
                "deviceAccount": device_account,
                "deducted": 0,
                "credited": 0,
            }),
        };
    }

    let path = account_file_path(root, &device_account);
    if !path.exists() {
        return fail(
            404,
            &format!("Account JSON not found for deviceAccount '{device_account}'."),
        );
    }

    let _lock = match acquire_account_lock(root, &device_account) {
        Ok(lock) => lock,
        Err(err) => {
            return fail(500, &format!("Failed to lock account JSON: {err:#}"));
        }
    };

    let mut doc = match load_account_document(root, &path, &device_account) {
        Ok(doc) => doc,
        Err(err) => {
            return fail(500, &format!("Failed to read account JSON: {err:#}"));
        }
    };

    let stored_account = doc
        .get("deviceAccount")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or("");
    if stored_account != device_account {
        return fail(400, "deviceAccount mismatch in account JSON.");
    }

    let previous = match doc
        .get("metadata")
        .and_then(|m| m.get("shinedust").or_else(|| m.get("Shinedust")))
    {
        Some(Value::Object(obj)) => obj
            .get("value")
            .and_then(|v| {
                v.as_i64()
                    .or_else(|| v.as_f64().filter(|f| f.is_finite()).map(|f| f.round() as i64))
                    .or_else(|| v.as_str().and_then(|s| s.trim().parse::<i64>().ok()))
            })
            .unwrap_or(-1),
        Some(Value::Number(n)) => n
            .as_i64()
            .or_else(|| n.as_f64().filter(|f| f.is_finite()).map(|f| f.round() as i64))
            .unwrap_or(-1),
        _ => -1,
    };

    if previous < 0 {
        let mut resp = json!({
            "ok": true,
            "skipped": true,
            "reason": "unknown_balance",
            "deviceAccount": device_account,
            "previous": previous,
        });
        if credit > 0 {
            resp["credited"] = json!(0);
        } else {
            resp["deducted"] = json!(0);
        }
        return SetAccountCardMarksOutcome {
            status: 200,
            payload: resp,
        };
    }

    let stamp = Local::now().format("%Y%m%d%H%M%S").to_string();
    let (new_value, amount_field, actual_amount) = if credit > 0 {
        (previous.saturating_add(credit), "credited", credit)
    } else {
        let actual = deduct.min(previous);
        (previous - actual, "deducted", actual)
    };

    if !doc["metadata"].is_object() {
        doc["metadata"] = json!({});
    }
    doc["metadata"]["shinedust"] = json!({
        "value": new_value,
        "lastUpdatedAt": stamp,
    });
    if let Some(obj) = doc.as_object_mut() {
        hoist_card_marks_from_metadata(obj);
        if let Some(metadata) = obj.get_mut("metadata") {
            compact_account_for_write(metadata);
        }
    }

    if let Err(err) = write_account_document(root, &device_account, &doc) {
        return fail(500, &format!("Failed to write account JSON: {err:#}"));
    }
    drop(_lock);
    if let Err(err) = dashboard_db::reindex_account_source_file(root, &device_account) {
        eprintln!("sqlite reindex after shinedust update failed: {err:#}");
    }

    let mut resp = json!({
        "ok": true,
        "deviceAccount": device_account,
        "previous": previous,
        "value": new_value,
        "lastUpdatedAt": stamp,
        "path": path.display().to_string(),
    });
    resp[amount_field] = json!(actual_amount);
    SetAccountCardMarksOutcome {
        status: 200,
        payload: resp,
    }
}

fn write_account_files_from_store(root: &Path, store: &Value) -> Result<()> {
    let Some(accounts) = store.get("accounts").and_then(Value::as_object) else {
        return Ok(());
    };

    for (key, metadata) in accounts {
        if key.starts_with("legacy:") {
            continue;
        }
        write_account_metadata(root, key, metadata)?;
    }
    Ok(())
}

fn ymdhms_from_system_time(time: std::time::SystemTime) -> String {
    let dt: DateTime<Local> = time.into();
    dt.format("%Y%m%d%H%M%S").to_string()
}

fn modified_stamp(path: &Path) -> String {
    fs::metadata(path)
        .and_then(|m| m.modified())
        .map(ymdhms_from_system_time)
        .unwrap_or_default()
}

fn extract_pack_count(file_name: &str) -> i64 {
    initial_pack_count_from_filename(file_name)
}

fn extract_created_at(file_name: &str) -> String {
    initial_created_at_from_filename(file_name)
}

fn initial_pack_count_from_filename(file_name: &str) -> i64 {
    let mut digits = String::new();
    for ch in file_name.chars() {
        if ch.is_ascii_digit() {
            digits.push(ch);
        } else if ch == 'P' && !digits.is_empty() {
            return digits.parse().unwrap_or(0);
        } else {
            break;
        }
    }
    0
}

fn initial_created_at_from_filename(file_name: &str) -> String {
    if let Some(rest) = file_name.split_once("P_").map(|(_, rest)| rest) {
        let candidate: String = rest.chars().take(14).collect();
        if candidate.len() == 14 && candidate.chars().all(|c| c.is_ascii_digit()) {
            return candidate;
        }
    }

    "0".to_owned()
}

fn filename_flags(file_name: &str) -> HashSet<char> {
    let mut result = HashSet::new();
    let Some(open) = file_name.rfind('(') else {
        return result;
    };
    let Some(close_rel) = file_name[open + 1..].find(')') else {
        return result;
    };
    let flags = &file_name[open + 1..open + 1 + close_rel];
    for ch in flags.chars() {
        if matches!(ch, 'B' | 'X' | 'T' | 'R' | 'W' | 'H') {
            result.insert(ch);
        }
    }
    result
}

fn extract_device_account_from_xml(path: &Path) -> String {
    let Ok(text) = fs::read_to_string(path) else {
        return String::new();
    };
    let Some(start) = text.find(r#"<string name="deviceAccount">"#) else {
        return String::new();
    };
    let value_start = start + r#"<string name="deviceAccount">"#.len();
    let Some(value_end) = text[value_start..].find("</string>") else {
        return String::new();
    };
    text[value_start..value_start + value_end].to_owned()
}

fn new_flag(value: i64, set_at: &str, valid_until: &str) -> Value {
    json!({ "value": value, "setAt": set_at, "validUntil": valid_until })
}

fn new_account(instance: &str, file_name: &str, file_path: &Path) -> Value {
    let found_flags = filename_flags(file_name);
    let now = Local::now().format("%Y%m%d%H%M%S").to_string();
    let modified = modified_stamp(file_path);
    let flag_value = |name: char| {
        if found_flags.contains(&name) {
            let valid_until = if name == 'T' {
                add_days_stamp(&modified, 5)
            } else {
                String::new()
            };
            new_flag(1, &now, &valid_until)
        } else {
            new_flag(0, "", "")
        }
    };

    json!({
        "instance": instance,
        "fileName": file_name,
        "packCount": initial_pack_count_from_filename(file_name),
        "createdAt": initial_created_at_from_filename(file_name),
        "lastPackPulled": modified,
        "lastLoggedIn": "0",
        "shinedust": { "value": -1, "lastUpdatedAt": "0" },
        "flags": {
            "B": flag_value('B'),
            "X": flag_value('X'),
            "T": flag_value('T'),
            "R": flag_value('R'),
            "W": flag_value('W'),
            "H": flag_value('H'),
            "SH": new_flag(0, "", ""),
            "FI": new_flag(0, "", "")
        }
    })
}

fn walk_xml_files(dir: &Path, out: &mut Vec<PathBuf>) -> Result<()> {
    if !dir.exists() {
        return Ok(());
    }

    for entry in fs::read_dir(dir).with_context(|| format!("Could not read {:?}", dir))? {
        let path = entry?.path();
        if path.is_dir() {
            walk_xml_files(&path, out)?;
        } else if path
            .extension()
            .and_then(|ext| ext.to_str())
            .is_some_and(|ext| ext.eq_ignore_ascii_case("xml"))
        {
            out.push(path);
        }
    }
    Ok(())
}

fn legacy_metadata_path(root: &Path) -> PathBuf {
    cards_dir(root).join("metadata.json")
}

fn archive_legacy_metadata(path: &Path) -> Result<()> {
    if !path.exists() {
        return Ok(());
    }

    let migrated = path.with_file_name(format!(
        "metadata.json.migrated_{}",
        Local::now().format("%Y%m%d%H%M%S")
    ));
    fs::rename(path, migrated)?;
    Ok(())
}

fn scan_saved_xmls_into_store(root: &Path, store: &mut Value) -> Result<()> {
    let accounts = store["accounts"].as_object_mut().expect("accounts object");

    let mut xmls = Vec::new();
    walk_xml_files(&saved_dir(root), &mut xmls)?;

    for path in xmls {
        let Some(file_name_os) = path.file_name() else {
            continue;
        };
        let file_name = file_name_os.to_string_lossy().to_string();
        let instance = path
            .parent()
            .and_then(Path::file_name)
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_default();
        if instance.eq_ignore_ascii_case("tmp") {
            continue;
        }

        let device_account = extract_device_account_from_xml(&path);
        let key = if device_account.is_empty() {
            format!("legacy:{instance}/{file_name}")
        } else {
            device_account.clone()
        };

        let patch = new_account(&instance, &file_name, &path);
        let account_existed = accounts.contains_key(&key);
        let base = accounts.entry(key).or_insert_with(|| json!({}));
        let existing_pack_count = base
            .get("packCount")
            .and_then(|value| {
                value
                    .as_i64()
                    .or_else(|| value.as_str().and_then(|s| s.parse().ok()))
            })
            .filter(|pack_count| *pack_count > 0);
        let existing_created_at = base.get("createdAt").and_then(normalize_created_at_value);
        let existing_last_pack_pulled = base
            .get("lastPackPulled")
            .filter(|value| !value_is_zeroish(value))
            .cloned();
        merge_account(base, &patch);
        if let Some(obj) = base.as_object_mut() {
            if account_existed {
                if let Some(pack_count) = existing_pack_count {
                    obj.insert("packCount".to_owned(), json!(pack_count));
                } else {
                    obj.insert(
                        "packCount".to_owned(),
                        json!(initial_pack_count_from_filename(&file_name)),
                    );
                }
                if let Some(created_at) = existing_created_at {
                    obj.insert("createdAt".to_owned(), created_at);
                } else {
                    obj.insert(
                        "createdAt".to_owned(),
                        json!(initial_created_at_from_filename(&file_name)),
                    );
                }
                if let Some(last_pack_pulled) = existing_last_pack_pulled {
                    obj.insert("lastPackPulled".to_owned(), last_pack_pulled);
                }
            }
            obj.insert("instance".to_owned(), json!(instance));
            obj.insert("fileName".to_owned(), json!(file_name));
            obj.remove("deviceAccount");
        }
    }

    Ok(())
}

fn ensure_metadata(root: &Path) -> Result<Value> {
    let had_account_files = account_files_exist(root);
    let metadata_path = legacy_metadata_path(root);
    let legacy_metadata_exists = metadata_path.exists() && fs::metadata(&metadata_path)?.len() > 0;
    let legacy_card_db_path = cards_dir(root).join("Card_Database.csv");
    let legacy_card_db_exists =
        legacy_card_db_path.exists() && fs::metadata(&legacy_card_db_path)?.len() > 0;
    let show_progress = !had_account_files || legacy_metadata_exists || legacy_card_db_exists;

    if show_progress {
        write_migration_progress(root, 1, "Preparing account data migration")?;
    }

    if show_progress && legacy_card_db_exists {
        write_migration_progress(root, 15, "Importing legacy card database")?;
    }
    merge_card_db(root)?;

    if account_files_exist(root) {
        if legacy_metadata_exists {
            if show_progress {
                write_migration_progress(root, 90, "Archiving legacy metadata")?;
            }
            archive_legacy_metadata(&metadata_path)?;
        } else if metadata_path.exists() {
            let _ = archive_legacy_metadata(&metadata_path);
        }
        if show_progress {
            write_migration_progress(root, 100, "Account data migration complete")?;
        }
        return Ok(json!({ "accounts": {} }));
    }

    let mut store = if metadata_path.exists() && fs::metadata(&metadata_path)?.len() > 0 {
        if show_progress {
            write_migration_progress(root, 35, "Reading legacy metadata")?;
        }
        load_store(&metadata_path)?
    } else {
        json!({ "accounts": {} })
    };

    if show_progress {
        write_migration_progress(root, 55, "Scanning saved XML files")?;
    }
    scan_saved_xmls_into_store(root, &mut store)?;
    if show_progress {
        write_migration_progress(root, 80, "Writing account files")?;
    }
    write_account_files_from_store(root, &store)?;
    if show_progress {
        write_migration_progress(root, 95, "Archiving legacy metadata")?;
    }
    archive_legacy_metadata(&metadata_path)?;
    if show_progress {
        write_migration_progress(root, 100, "Account data migration complete")?;
    }
    Ok(store)
}

fn account_key(input_key: &str, account: &Value) -> String {
    if let Some(device_account) = account
        .get("deviceAccount")
        .and_then(Value::as_str)
        .filter(|s| !s.is_empty())
    {
        return device_account.to_owned();
    }

    input_key
        .strip_prefix("deviceAccount:")
        .unwrap_or(input_key)
        .to_owned()
}

fn meaningful(value: &Value) -> bool {
    match value {
        Value::Null => false,
        Value::String(s) => !s.is_empty(),
        Value::Number(_) | Value::Bool(_) => true,
        Value::Array(a) => !a.is_empty(),
        Value::Object(o) => !o.is_empty(),
    }
}

fn merge_account(base: &mut Value, patch: &Value) {
    if !base.is_object() {
        *base = json!({});
    }

    let Some(base_obj) = base.as_object_mut() else {
        return;
    };
    let Some(patch_obj) = patch.as_object() else {
        return;
    };
    let legacy_modified = patch_obj
        .get("lastModified")
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_owned();

    for (key, value) in patch_obj {
        match key.as_str() {
            "flags" => merge_flags(base_obj, value),
            "shinedust" => {
                if shinedust_is_meaningful(value) {
                    base_obj.insert(key.clone(), value.clone());
                }
            }
            "lastPackPulled" | "lastLoggedIn" => {
                if !value_is_zeroish(value) {
                    base_obj.insert(key.clone(), value.clone());
                }
            }
            "lastModified" => {
                if !value_is_zeroish(value)
                    && base_obj
                        .get("lastPackPulled")
                        .is_none_or(|value| value_is_zeroish(value))
                {
                    base_obj.insert("lastPackPulled".to_owned(), value.clone());
                }
            }
            "packCount" => {
                if !value_is_zeroish(value) {
                    base_obj.insert(key.clone(), value.clone());
                }
            }
            "createdAt" => {
                if let Some(created_at) = normalize_created_at_value(value) {
                    base_obj.insert(key.clone(), created_at);
                }
            }
            _ => {
                if meaningful(value) {
                    base_obj.insert(key.clone(), value.clone());
                }
            }
        }
    }
    normalize_legacy_last_modified(base_obj, &legacy_modified);
}

fn merge_flags(base_obj: &mut Map<String, Value>, patch_flags: &Value) {
    let Some(patch_flags) = patch_flags.as_object() else {
        return;
    };

    let flags = base_obj.entry("flags").or_insert_with(|| json!({}));
    if !flags.is_object() {
        *flags = json!({});
    }
    let flags_obj = flags.as_object_mut().expect("flags object");

    for (flag, patch_flag) in patch_flags {
        let is_cleared = patch_flag
            .get("cleared")
            .and_then(Value::as_i64)
            .unwrap_or(0)
            != 0
            || patch_flag
                .get("cleared")
                .and_then(Value::as_bool)
                .unwrap_or(false);
        if is_cleared {
            flags_obj.insert(
                flag.clone(),
                json!({ "value": 0, "setAt": "", "validUntil": "" }),
            );
        } else if flag_is_meaningful(patch_flag) {
            flags_obj.insert(flag.clone(), patch_flag.clone());
        } else {
            flags_obj
                .entry(flag.clone())
                .or_insert_with(|| json!({ "value": 0, "setAt": "", "validUntil": "" }));
        }
    }
}

fn value_is_zeroish(value: &Value) -> bool {
    match value {
        Value::String(s) => s.is_empty() || s == "0",
        Value::Number(n) => n.as_i64() == Some(0),
        _ => false,
    }
}

fn normalize_created_at_value(value: &Value) -> Option<Value> {
    let raw = match value {
        Value::String(s) => s.trim().to_owned(),
        Value::Number(n) => n.to_string(),
        _ => return meaningful(value).then(|| value.clone()),
    };

    if raw.is_empty() || raw == "0" {
        return None;
    }
    if raw.len() == 14 && raw.chars().all(|c| c.is_ascii_digit()) {
        return Some(json!(raw));
    }
    if (9..=12).contains(&raw.len()) && raw.chars().all(|c| c.is_ascii_digit()) {
        if let Ok(unix_timestamp) = raw.parse::<i64>() {
            if let Some(dt) = Utc.timestamp_opt(unix_timestamp, 0).single() {
                return Some(json!(dt.format("%Y%m%d%H%M%S").to_string()));
            }
        }
    }

    Some(json!(raw))
}

fn shinedust_is_meaningful(value: &Value) -> bool {
    let Some(obj) = value.as_object() else {
        return meaningful(value);
    };

    let current = obj.get("value").and_then(Value::as_i64).unwrap_or(-1);
    let updated = obj
        .get("lastUpdatedAt")
        .and_then(Value::as_str)
        .unwrap_or("0");
    current != -1 || updated != "0"
}

fn flag_is_meaningful(value: &Value) -> bool {
    let Some(obj) = value.as_object() else {
        return meaningful(value);
    };

    obj.get("value").and_then(Value::as_i64).unwrap_or(0) != 0
        || obj.get("value").and_then(Value::as_bool).unwrap_or(false)
        || obj.get("setAt").and_then(Value::as_str).unwrap_or("") != ""
        || obj.get("validUntil").and_then(Value::as_str).unwrap_or("") != ""
}

fn merge_metadata(root: &Path) -> Result<()> {
    let store = ensure_metadata(root)?;
    write_account_files_from_store(root, &store)
}

struct ScheduleOptions {
    instance: String,
    delete_method: String,
    sort_method: String,
    inject_wonderpick_min_packs: i64,
    wonderpick_for_event_missions: bool,
    claim_daily_mission: bool,
    claim_special_missions: bool,
    receive_gift: bool,
    ocr_shinedust: bool,
    #[allow(dead_code)]
    s4t_enabled: bool,
    claim_special_pack: bool,
    spend_hourglass: bool,
    force_inject: bool,
    force_clear_used: bool,
}

struct Candidate {
    file_name: String,
    sort_time: String,
    last_login: String,
    pack_count: i64,
    shop_pack_claims: usize,
}

struct UsedAccountsState {
    used: HashSet<String>,
    backup: Option<PathBuf>,
}

struct AccountLookup {
    by_file: HashMap<String, Value>,
    by_device: HashMap<String, Value>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct ActiveSpecialEvent {
    name: String,
    claim_steps: i64,
    expiry_time: String,
    is_modern: bool,
    #[allow(dead_code)]
    is_permanent: bool,
    auto_wonder_pick: bool,
    auto_send_thanks: bool,
    auto_battle: bool,
    auto_wishlist: bool,
    auto_accessories: bool,
}

fn parse_local(timestamp: &str) -> Option<DateTime<Local>> {
    if timestamp.is_empty() || timestamp == "0" {
        return None;
    }
    NaiveDateTime::parse_from_str(timestamp, "%Y%m%d%H%M%S")
        .ok()
        .and_then(|dt| Local.from_local_datetime(&dt).earliest())
}

fn hours_since(timestamp: &str) -> i64 {
    parse_local(timestamp)
        .map(|dt| (Local::now() - dt).num_hours())
        .unwrap_or(999_999)
}

fn days_since(timestamp: &str) -> i64 {
    hours_since(timestamp) / 24
}

const RENAME_MIN_AGE_DAYS: i64 = 31;

fn rename_account_eligible(account: &Value) -> bool {
    let created_at = field_str(account, "createdAt");
    if created_at != "0" && !created_at.is_empty() && days_since(created_at) < RENAME_MIN_AGE_DAYS {
        return false;
    }
    let last_renamed_at = field_str(account, "lastRenamedAt");
    if last_renamed_at != "0"
        && !last_renamed_at.is_empty()
        && days_since(last_renamed_at) < RENAME_MIN_AGE_DAYS
    {
        return false;
    }
    true
}

const MAX_SHOP_PACK_CLAIMS: usize = 2;

fn shop_pack_claim_count(account: &Value) -> usize {
    account
        .get("claimedShopPacks")
        .and_then(Value::as_array)
        .map(|claimed| claimed.len())
        .unwrap_or(0)
}

// An account is eligible while it has fewer than MAX_SHOP_PACK_CLAIMS claims and
// no claim attempt since the last daily reset. The attempt gate stops accounts
// without tickets (or with a failed shop visit) from being re-queued forever.
fn claim_shop_packs_eligible(account: &Value) -> bool {
    shop_pack_claim_count(account) < MAX_SHOP_PACK_CLAIMS
        && !was_after_daily_reset(field_str(account, "lastShopClaimAttempt"))
}

// Stable sort: accounts with fewer shop pack claims always come first, the
// user's Sort By order is kept within each claim-count group.
fn prioritize_fewest_shop_pack_claims(candidates: &mut Vec<Candidate>) {
    candidates.sort_by_key(|c| c.shop_pack_claims);
}

fn timestamp_to_utc(timestamp: &str) -> Option<DateTime<Utc>> {
    parse_local(timestamp).map(|dt| dt.with_timezone(&Utc))
}

fn current_daily_reset_utc() -> DateTime<Utc> {
    let now = Utc::now();
    let today = now.date_naive();
    let reset_naive = today.and_hms_opt(6, 0, 0).expect("valid reset time");
    let mut reset = Utc.from_utc_datetime(&reset_naive);
    if now < reset {
        reset -= Duration::days(1);
    }
    reset
}

fn was_after_daily_reset(timestamp: &str) -> bool {
    timestamp_to_utc(timestamp)
        .map(|dt| dt >= current_daily_reset_utc())
        .unwrap_or(false)
}

fn field_str<'a>(account: &'a Value, field: &str) -> &'a str {
    account.get(field).and_then(Value::as_str).unwrap_or("")
}

fn field_i64(account: &Value, field: &str) -> Option<i64> {
    account.get(field).and_then(|value| {
        value
            .as_i64()
            .or_else(|| value.as_str().and_then(|s| s.parse().ok()))
    })
}

fn explicit_pack_count(account: &Value) -> Option<i64> {
    field_i64(account, "packCount").filter(|count| *count > 0)
}

fn flag<'a>(account: &'a Value, name: &str) -> Option<&'a Value> {
    account.get("flags")?.get(name)
}

fn flag_value(account: &Value, name: &str) -> bool {
    flag(account, name)
        .and_then(|flag| flag.get("value"))
        .map(|value| value.as_bool().unwrap_or(false) || value.as_i64().unwrap_or(0) != 0)
        .unwrap_or(false)
}

fn flag_set_at<'a>(account: &'a Value, name: &str) -> &'a str {
    flag(account, name)
        .and_then(|flag| flag.get("setAt"))
        .and_then(Value::as_str)
        .unwrap_or("")
}

fn flag_valid_until<'a>(account: &'a Value, name: &str) -> &'a str {
    flag(account, name)
        .and_then(|flag| flag.get("validUntil"))
        .and_then(Value::as_str)
        .unwrap_or("")
}

fn flag_is_expired(account: &Value, name: &str, hours_valid: i64) -> bool {
    if !flag_value(account, name) {
        return true;
    }

    let valid_until = flag_valid_until(account, name);
    if !valid_until.is_empty() {
        return Local::now().format("%Y%m%d%H%M%S").to_string().as_str() >= valid_until;
    }

    let set_at = flag_set_at(account, name);
    if set_at.is_empty() {
        return false;
    }

    hours_since(set_at) >= hours_valid
}

fn t_flag_blocks(account: &Value) -> bool {
    flag_value(account, "T") && !flag_is_expired(account, "T", 5 * 24)
}

fn shinedust_updated_at(account: &Value) -> &str {
    account
        .get("shinedust")
        .and_then(|s| s.get("lastUpdatedAt"))
        .and_then(Value::as_str)
        .unwrap_or("0")
}

fn special_event_game_day_key(timestamp: &str, expiry_time: &str) -> Option<String> {
    let local = if timestamp.is_empty() || timestamp == "0" {
        Local::now()
    } else {
        parse_local(timestamp)?
    };
    let utc = local.with_timezone(&Utc);
    let utc_date = utc.format("%Y%m%d").to_string();
    let utc_time = utc.format("%H%M%S").to_string();
    let cutoff = if expiry_time.len() == 6 {
        expiry_time
    } else {
        "055959"
    };

    if utc_time.as_str() >= cutoff {
        Some(
            (utc.date_naive() + Duration::days(1))
                .format("%Y%m%d")
                .to_string(),
        )
    } else {
        Some(utc_date)
    }
}

fn special_event_is_same_game_day(last_claim_at: &str, expiry_time: &str) -> bool {
    if last_claim_at.is_empty() || last_claim_at == "0" {
        return false;
    }
    special_event_game_day_key(last_claim_at, expiry_time)
        == special_event_game_day_key("", expiry_time)
}

fn special_event_progress<'a>(account: &'a Value, event_name: &str) -> Option<&'a Value> {
    account.get("specialEvents")?.get(event_name)
}

fn special_event_claim_count(account: &Value, event_name: &str) -> i64 {
    special_event_progress(account, event_name)
        .and_then(|progress| progress.get("claimCount"))
        .and_then(|value| value.as_i64().or_else(|| value.as_str()?.parse().ok()))
        .unwrap_or(0)
}

fn special_event_last_claim_at<'a>(account: &'a Value, event_name: &str) -> &'a str {
    special_event_progress(account, event_name)
        .and_then(|progress| progress.get("lastClaimAt"))
        .and_then(Value::as_str)
        .unwrap_or("")
}

fn special_event_done(account: &Value, event_name: &str) -> bool {
    let Some(val) = special_event_progress(account, event_name).and_then(|progress| progress.get("done")) else {
        return false;
    };
    val.as_bool()
        .or_else(|| val.as_i64().map(|n| n != 0))
        .unwrap_or(false)
}

fn special_event_next_check_at<'a>(account: &'a Value, event_name: &str) -> &'a str {
    special_event_progress(account, event_name)
        .and_then(|progress| progress.get("nextCheckAt"))
        .and_then(Value::as_str)
        .unwrap_or("")
}

fn special_event_blocked_by<'a>(account: &'a Value, event_name: &str) -> &'a str {
    special_event_progress(account, event_name)
        .and_then(|progress| progress.get("blockedBy"))
        .and_then(Value::as_str)
        .unwrap_or("")
}

fn blocked_by_unlocked(
    account: &Value,
    blocked_by: &str,
    options: &ScheduleOptions,
    event: &ActiveSpecialEvent,
) -> bool {
    if blocked_by.is_empty() {
        return false;
    }
    let wp_on = options.delete_method != "Create Bots (13P)"
        && (options.wonderpick_for_event_missions || event.auto_wonder_pick);
    let thanks_on = options.delete_method != "Create Bots (13P)" && event.auto_send_thanks;
    let battle_on =
        options.delete_method != "Create Bots (13P)" && event.auto_battle && flag_value(account, "BT");
    let wishlist_on = options.delete_method != "Create Bots (13P)" && event.auto_wishlist;
    let acc_on =
        options.delete_method != "Create Bots (13P)" && event.auto_accessories && flag_value(account, "BT");
    let pack_on = matches!(
        options.delete_method.as_str(),
        "Inject 13P+" | "Inject Wonderpick 96P+"
    );
    let friend_on = options.delete_method == "Inject Wonderpick 96P+";
    (wp_on && blocked_by.contains('W'))
        || (thanks_on && blocked_by.contains('T'))
        || (battle_on && blocked_by.contains('B'))
        || (wishlist_on && blocked_by.contains('L'))
        || (acc_on && blocked_by.contains('A'))
        || (pack_on && blocked_by.contains('P'))
        || (friend_on && blocked_by.contains('F'))
}

fn needs_special_mission_claim(
    account: &Value,
    options: &ScheduleOptions,
    active_events: &[ActiveSpecialEvent],
) -> bool {
    if active_events.is_empty() {
        return false;
    }

    let now_utc = Utc::now().format("%Y%m%d%H%M%S").to_string();
    active_events.iter().any(|event| {
        if special_event_done(account, &event.name) {
            return event.is_modern
                && blocked_by_unlocked(account, special_event_blocked_by(account, &event.name), options, event);
        }
        let next_check = special_event_next_check_at(account, &event.name);
        if !next_check.is_empty() {
            return now_utc.as_str() >= next_check;
        }
        if event.is_modern {
            return !special_event_is_same_game_day(
                special_event_last_claim_at(account, &event.name),
                &event.expiry_time,
            );
        }
        special_event_claim_count(account, &event.name) < event.claim_steps
            && !special_event_is_same_game_day(
                special_event_last_claim_at(account, &event.name),
                &event.expiry_time,
            )
    })
}

fn parse_special_event_file(path: &Path) -> Option<ActiveSpecialEvent> {
    let raw = fs::read(path).ok()?;
    let content = if raw.len() >= 2 && raw[0] == 0xFF && raw[1] == 0xFE {
        let words: Vec<u16> = raw[2..]
            .chunks_exact(2)
            .map(|c| u16::from_le_bytes([c[0], c[1]]))
            .collect();
        String::from_utf16_lossy(&words)
    } else {
        String::from_utf8_lossy(&raw).into_owned()
    };
    let mut in_target_info = false;
    let mut event_name = String::new();
    let mut expiry_date = String::new();
    let mut expiry_time = String::new();
    let mut claim_steps = None;
    let mut max_claims = None;
    let mut is_modern = false;
    let mut is_permanent = false;
    let mut auto_wonder_pick = false;
    let mut auto_send_thanks = false;
    let mut auto_battle = false;
    let mut auto_wishlist = false;
    let mut auto_accessories = false;

    for raw_line in content.lines() {
        let line = raw_line.trim().trim_start_matches('\u{feff}');
        if line.starts_with('[') && line.ends_with(']') {
            in_target_info = line[1..line.len() - 1].eq_ignore_ascii_case("TargetInfo");
            continue;
        }
        if !in_target_info || line.is_empty() || line.starts_with(';') {
            continue;
        }
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        let key = key.trim();
        let value = value.trim();
        if key.eq_ignore_ascii_case("EventName") {
            event_name = value.to_owned();
        } else if key.eq_ignore_ascii_case("ExpiryDate") {
            expiry_date = value.to_owned();
        } else if key.eq_ignore_ascii_case("ExpiryTime") {
            expiry_time = value.to_owned();
        } else if key.eq_ignore_ascii_case("ClaimSteps") {
            claim_steps = value.parse::<i64>().ok();
        } else if key.eq_ignore_ascii_case("MaxClaims") {
            max_claims = value.parse::<i64>().ok();
        } else if key.eq_ignore_ascii_case("IsPermanent") {
            is_permanent = value.parse::<i64>().is_ok_and(|v| v != 0);
        } else if key.eq_ignore_ascii_case("AutoWonderPick") {
            auto_wonder_pick = value.parse::<i64>().is_ok_and(|v| v != 0);
        } else if key.eq_ignore_ascii_case("AutoSendThanks") {
            auto_send_thanks = value.parse::<i64>().is_ok_and(|v| v != 0);
        } else if key.eq_ignore_ascii_case("AutoBattle") {
            auto_battle = value.parse::<i64>().is_ok_and(|v| v != 0);
        } else if key.eq_ignore_ascii_case("AutoWishlist") {
            auto_wishlist = value.parse::<i64>().is_ok_and(|v| v != 0);
        } else if key.eq_ignore_ascii_case("AutoAccessories") {
            auto_accessories = value.parse::<i64>().is_ok_and(|v| v != 0);
        } else if (key.eq_ignore_ascii_case("MasterGroupId")
            || key.eq_ignore_ascii_case("MissionGroupId"))
            && !value.is_empty()
        {
            is_modern = true;
        }
    }

    if expiry_time.is_empty() {
        expiry_time = "055959".to_owned();
    }
    let treat_permanent = is_permanent || (is_modern && expiry_date.is_empty());
    if event_name.is_empty() || expiry_time.len() != 6 || (!treat_permanent && expiry_date.len() != 8) {
        return None;
    }
    if !treat_permanent {
        let expiry =
            NaiveDateTime::parse_from_str(&format!("{expiry_date}{expiry_time}"), "%Y%m%d%H%M%S")
                .ok()?;
        if Utc::now().naive_utc() > expiry - Duration::minutes(5) {
            return None;
        }
    }

    Some(ActiveSpecialEvent {
        name: event_name,
        claim_steps: claim_steps
            .or(max_claims)
            .filter(|steps| *steps >= 1)
            .unwrap_or(1),
        expiry_time,
        is_modern,
        is_permanent: treat_permanent,
        auto_wonder_pick,
        auto_send_thanks,
        auto_battle,
        auto_wishlist,
        auto_accessories,
    })
}

fn active_special_events(root: &Path) -> Vec<ActiveSpecialEvent> {
    let events_dir = root.join("SpecialEvents").join("Events");
    let Ok(entries) = fs::read_dir(events_dir) else {
        return Vec::new();
    };

    entries
        .filter_map(|entry| entry.ok().map(|entry| entry.path()))
        .filter(|path| {
            path.extension()
                .and_then(|extension| extension.to_str())
                .is_some_and(|extension| extension.eq_ignore_ascii_case("sevt"))
        })
        .filter_map(|path| parse_special_event_file(&path))
        .collect()
}

fn last_special_pack_reset_utc(now: DateTime<Utc>) -> DateTime<Utc> {
    let today = now.date_naive();
    let days_since_sat = i64::from((today.weekday().num_days_from_sunday() + 1) % 7);
    let reset_naive = (today - Duration::days(days_since_sat))
        .and_hms_opt(1, 0, 0)
        .expect("valid reset time");
    let mut reset = Utc.from_utc_datetime(&reset_naive);
    if now < reset {
        reset -= Duration::days(7);
    }
    reset
}

fn special_pack_available(account: &Value) -> bool {
    let last = field_str(account, "lastSpecialPackPulled");
    if last.is_empty() || last == "0" {
        return true;
    }
    timestamp_to_utc(last)
        .map(|dt| dt < last_special_pack_reset_utc(Utc::now()))
        .unwrap_or(true)
}

fn inject_rewards_eligible(
    account: &Value,
    options: &ScheduleOptions,
    active_events: &[ActiveSpecialEvent],
) -> bool {
    let do_shinedust = options.ocr_shinedust;

    if !options.wonderpick_for_event_missions
        && !options.claim_daily_mission
        && !options.claim_special_missions
        && !options.receive_gift
        && !do_shinedust
        && !options.claim_special_pack
    {
        return !was_after_daily_reset(field_str(account, "lastLoggedIn"));
    }

    (options.wonderpick_for_event_missions && flag_is_expired(account, "W", 24))
        || (options.claim_daily_mission
            && !was_after_daily_reset(field_str(account, "lastLoggedIn")))
        || (options.claim_special_missions
            && needs_special_mission_claim(account, options, active_events))
        || (options.receive_gift && !flag_value(account, "R"))
        || (do_shinedust && hours_since(shinedust_updated_at(account)) >= 24)
        || (options.claim_special_pack && special_pack_available(account))
}

fn inject_pack_eligible(account: &Value, options: &ScheduleOptions) -> bool {
    if matches!(
        options.delete_method.as_str(),
        "Inject 13P+" | "Inject Wonderpick 96P+"
    ) && t_flag_blocks(account)
    {
        return false;
    }

    if options.delete_method == "Inject 13P+" && options.spend_hourglass {
        return flag_is_expired(account, "SH", 24);
    }

    let last_pack = field_str(account, "lastPackPulled");
    if last_pack == "0" || last_pack.is_empty() {
        return true;
    }

    hours_since(last_pack) >= 24
}

fn eligible(
    account: &Value,
    options: &ScheduleOptions,
    active_events: &[ActiveSpecialEvent],
) -> bool {
    if options.force_inject && !flag_value(account, "FI") {
        return true;
    }

    // FI only records that the one-time force override was consumed. Once it
    // is set, fall back to the normal mode gates (including per-event claims).
    match options.delete_method.as_str() {
        "Create Bots (13P)" => true,
        "Rename Account" => rename_account_eligible(account),
        "Claim Shop Packs" => claim_shop_packs_eligible(account),
        "Battle Tutorial" => !flag_value(account, "BT"),
        "Inject Rewards" => inject_rewards_eligible(account, options, active_events),
        "Inject 13P+" | "Inject Wonderpick 96P+" => inject_pack_eligible(account, options),
        _ => true,
    }
}

fn pack_range(method: &str) -> (i64, i64) {
    match method {
        "Inject Missions" => (0, 38),
        _ => (0, 9999),
    }
}

fn pack_count_allowed(
    method: &str,
    metadata_account: Option<&Value>,
    resolved_pack_count: i64,
    inject_wonderpick_min_packs: i64,
) -> bool {
    if method == "Inject Wonderpick 96P+" {
        return metadata_account
            .and_then(explicit_pack_count)
            .map_or(true, |pack_count| pack_count >= inject_wonderpick_min_packs);
    }

    let (min_packs, max_packs) = pack_range(method);
    resolved_pack_count >= min_packs && resolved_pack_count <= max_packs
}

fn cleanup_used_account_backups(save_dir: &Path, keep: Option<&Path>) -> Result<()> {
    if !save_dir.exists() {
        return Ok(());
    }

    for entry in fs::read_dir(save_dir).with_context(|| format!("Could not read {:?}", save_dir))? {
        let path = entry?.path();
        let is_used_backup = path
            .file_name()
            .and_then(|name| name.to_str())
            .is_some_and(|name| {
                name.starts_with("used_accounts_backup_") && name.ends_with(".txt")
            });
        if !is_used_backup {
            continue;
        }
        if keep.is_some_and(|keep| keep == path) {
            continue;
        }
        let _ = fs::remove_file(path);
    }

    Ok(())
}

fn clean_used_accounts(save_dir: &Path, force_clear: bool) -> Result<UsedAccountsState> {
    let used_path = save_dir.join("used_accounts.txt");
    if force_clear {
        let mut backup = None;
        if used_path.exists() {
            let backup_path = save_dir.join(format!(
                "used_accounts_backup_{}.txt",
                Local::now().format("%Y%m%d%H%M%S")
            ));
            fs::copy(&used_path, &backup_path)?;
            fs::remove_file(&used_path)?;
            backup = Some(backup_path);
        }
        cleanup_used_account_backups(save_dir, backup.as_deref())?;
        return Ok(UsedAccountsState {
            used: HashSet::new(),
            backup,
        });
    }

    cleanup_used_account_backups(save_dir, None)?;
    let mut used = HashSet::new();
    if !used_path.exists() {
        return Ok(UsedAccountsState { used, backup: None });
    }

    let text = fs::read_to_string(&used_path)?;
    let cutoff = Local::now() - Duration::hours(24);
    let mut kept_lines = Vec::new();

    for line in text.lines() {
        let mut parts = line.split('|');
        let Some(file_name) = parts.next() else {
            continue;
        };
        let timestamp = parts.next().unwrap_or("");
        if !save_dir.join(file_name).exists() {
            continue;
        }
        if parse_local(timestamp)
            .map(|dt| dt > cutoff)
            .unwrap_or(false)
        {
            used.insert(file_name.to_owned());
            kept_lines.push(line.to_owned());
        }
    }

    fs::write(
        &used_path,
        kept_lines
            .into_iter()
            .map(|line| line + "\n")
            .collect::<String>(),
    )?;

    Ok(UsedAccountsState { used, backup: None })
}

fn remove_used_accounts_backup(state: UsedAccountsState) {
    if let Some(backup) = state.backup {
        let _ = fs::remove_file(backup);
    }
}

fn accounts_for_instance(store: &Value, instance: &str) -> AccountLookup {
    let mut by_file = HashMap::new();
    let mut by_device = HashMap::new();
    let Some(accounts) = store.get("accounts").and_then(Value::as_object) else {
        return AccountLookup { by_file, by_device };
    };

    for (key, account) in accounts {
        if field_str(account, "instance") != instance {
            continue;
        }
        let file_name = field_str(account, "fileName");
        if !file_name.is_empty() {
            by_file.insert(file_name.to_owned(), account.clone());
        }
        if !key.starts_with("legacy:") {
            by_device.insert(key.clone(), account.clone());
        }
    }

    AccountLookup { by_file, by_device }
}

fn metadata_for_xml<'a>(
    lookup: &'a AccountLookup,
    file_name: &str,
    device_account: &str,
) -> Option<&'a Value> {
    if !device_account.is_empty() {
        if let Some(account) = lookup.by_device.get(device_account) {
            return Some(account);
        }
    }

    lookup.by_file.get(file_name)
}

fn used_account_matches(used: &HashSet<String>, file_name: &str, device_account: &str) -> bool {
    if used.contains(file_name) {
        return true;
    }
    if device_account.is_empty() {
        return false;
    }

    let plain_xml = format!("{device_account}.xml");
    let prefixed_xml = format!("_{device_account}.xml");
    used.iter().any(|entry| {
        entry == device_account || entry == &plain_xml || entry.ends_with(&prefixed_xml)
    })
}

fn sort_candidates(candidates: &mut Vec<Candidate>, sort_method: &str) {
    match sort_method {
        "ModifiedDesc" => candidates.sort_by_key(|c| Reverse(c.sort_time.clone())),
        "PacksAsc" => candidates.sort_by_key(|c| (c.pack_count, c.sort_time.clone())),
        "PacksDesc" => candidates.sort_by_key(|c| (Reverse(c.pack_count), c.sort_time.clone())),
        "LastLoginAsc" => candidates.sort_by_key(|c| (c.last_login.clone(), c.sort_time.clone())),
        _ => candidates.sort_by_key(|c| c.sort_time.clone()),
    }
}

fn account_metadata_for_schedule(
    root: &Path,
    instance: &str,
    file_name: &str,
    xml_path: &Path,
    device_account: &str,
    repair_lookup: &mut LazyRepairArchiveLookup,
) -> Value {
    let mut metadata = if !device_account.is_empty() {
        let account_path = account_file_path(root, device_account);
        if account_path.exists() {
            if let Ok((_key, meta)) = load_account_file(&account_path, device_account) {
                meta
            } else if let Some(account) = repair_lookup.get(device_account) {
                metadata_from_account_document(&account)
            } else {
                new_account(instance, file_name, xml_path)
            }
        } else {
            new_account(instance, file_name, xml_path)
        }
    } else {
        new_account(instance, file_name, xml_path)
    };

    if let Some(obj) = metadata.as_object_mut() {
        if obj
            .get("instance")
            .and_then(Value::as_str)
            .unwrap_or("")
            .is_empty()
        {
            obj.insert("instance".to_owned(), json!(instance));
        }
        if obj
            .get("fileName")
            .and_then(Value::as_str)
            .unwrap_or("")
            .is_empty()
        {
            obj.insert("fileName".to_owned(), json!(file_name));
        }
    }

    metadata
}

fn load_store_for_instance_schedule(root: &Path, instance: &str) -> Result<Value> {
    let save_dir = saved_dir(root).join(instance);
    let mut store = json!({ "accounts": {} });
    let accounts = store["accounts"].as_object_mut().expect("accounts object");
    let mut repair_lookup = LazyRepairArchiveLookup::new(root);

    if !save_dir.exists() {
        return Ok(ensure_store(store));
    }

    for entry in fs::read_dir(&save_dir).with_context(|| format!("Could not read {:?}", save_dir))? {
        let path = entry?.path();
        if !path
            .extension()
            .and_then(|ext| ext.to_str())
            .is_some_and(|ext| ext.eq_ignore_ascii_case("xml"))
        {
            continue;
        }

        let file_name = path
            .file_name()
            .map(|name| name.to_string_lossy().to_string())
            .unwrap_or_default();
        let device_account = extract_device_account_from_xml(&path);
        let metadata = account_metadata_for_schedule(
            root,
            instance,
            &file_name,
            &path,
            &device_account,
            &mut repair_lookup,
        );
        let key = if !device_account.is_empty() {
            device_account
        } else {
            format!("legacy:{instance}/{file_name}")
        };
        accounts.insert(key, metadata);
    }

    Ok(ensure_store(store))
}

fn schedule_accounts(root: &Path, options: ScheduleOptions) -> Result<()> {
    let store = load_store_for_instance_schedule(root, &options.instance)?;
    let active_events = active_special_events(root);
    let save_dir = saved_dir(root).join(&options.instance);
    fs::create_dir_all(&save_dir)?;

    let list_path = save_dir.join("list.txt");
    let current_path = save_dir.join("list_current.txt");
    let last_generated_path = save_dir.join("list_last_generated.txt");
    let used_state = clean_used_accounts(&save_dir, options.force_clear_used)?;
    let lookup = accounts_for_instance(&store, &options.instance);
    let mut candidates = Vec::new();
    for entry in
        fs::read_dir(&save_dir).with_context(|| format!("Could not read {:?}", save_dir))?
    {
        let path = entry?.path();
        if !path
            .extension()
            .and_then(|ext| ext.to_str())
            .is_some_and(|ext| ext.eq_ignore_ascii_case("xml"))
        {
            continue;
        }

        let file_name = path
            .file_name()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_default();
        let device_account = extract_device_account_from_xml(&path);
        // Rename Account sweeps every saved XML, including those in used_accounts.txt.
        if !options.force_inject
            && options.delete_method != "Rename Account"
            && options.delete_method != "Claim Shop Packs"
            && options.delete_method != "Battle Tutorial"
            && used_account_matches(&used_state.used, &file_name, &device_account)
        {
            continue;
        }

        let fallback = new_account(&options.instance, &file_name, &path);
        let metadata_account = metadata_for_xml(&lookup, &file_name, &device_account);
        let account = metadata_account.unwrap_or(&fallback);
        if !eligible(account, &options, &active_events) {
            continue;
        }

        let pack_count =
            field_i64(account, "packCount").unwrap_or_else(|| extract_pack_count(&file_name));
        if (!options.force_inject || flag_value(account, "FI"))
            && !pack_count_allowed(
                &options.delete_method,
                metadata_account,
                pack_count,
                options.inject_wonderpick_min_packs,
            )
        {
            continue;
        }

        let sort_time = {
            let value = field_str(account, "lastPackPulled");
            if value.is_empty() {
                modified_stamp(&path)
            } else {
                value.to_owned()
            }
        };
        let last_login = {
            let value = field_str(account, "lastLoggedIn");
            if value.is_empty() {
                "0".to_owned()
            } else {
                value.to_owned()
            }
        };

        candidates.push(Candidate {
            file_name,
            sort_time,
            last_login,
            pack_count,
            shop_pack_claims: shop_pack_claim_count(account),
        });
    }

    sort_candidates(&mut candidates, &options.sort_method);
    if options.delete_method == "Claim Shop Packs" {
        prioritize_fewest_shop_pack_claims(&mut candidates);
    }

    let list = candidates
        .into_iter()
        .map(|c| c.file_name + "\r\n")
        .collect::<String>();
    fs::write(&list_path, &list)?;
    fs::write(&current_path, &list)?;
    fs::write(
        &last_generated_path,
        Local::now().format("%Y%m%d%H%M%S").to_string(),
    )?;
    println!("{}", list.lines().count());
    remove_used_accounts_backup(used_state);
    Ok(())
}

fn count_eligible_for_all_instances(
    root: &Path,
    store: &Value,
    instances: usize,
    options: &ScheduleOptions,
) -> Result<usize> {
    let mut total = 0usize;
    let active_events = active_special_events(root);

    for instance in 1..=instances {
        let instance_name = instance.to_string();
        let save_dir = saved_dir(root).join(&instance_name);
        if !save_dir.exists() {
            continue;
        }

        let used_state = clean_used_accounts(&save_dir, false)?;
        let lookup = accounts_for_instance(store, &instance_name);

        for entry in
            fs::read_dir(&save_dir).with_context(|| format!("Could not read {:?}", save_dir))?
        {
            let path = entry?.path();
            if !path
                .extension()
                .and_then(|ext| ext.to_str())
                .is_some_and(|ext| ext.eq_ignore_ascii_case("xml"))
            {
                continue;
            }

            let file_name = path
                .file_name()
                .map(|s| s.to_string_lossy().to_string())
                .unwrap_or_default();
            let device_account = extract_device_account_from_xml(&path);
            if !options.force_inject
                && options.delete_method != "Rename Account"
            && options.delete_method != "Claim Shop Packs"
                && options.delete_method != "Battle Tutorial"
                && used_account_matches(&used_state.used, &file_name, &device_account)
            {
                continue;
            }

            let fallback = new_account(&instance_name, &file_name, &path);
            let metadata_account = metadata_for_xml(&lookup, &file_name, &device_account);
            let account = metadata_account.unwrap_or(&fallback);
            if !eligible(account, options, &active_events) {
                continue;
            }

            let pack_count =
                field_i64(account, "packCount").unwrap_or_else(|| extract_pack_count(&file_name));
            if (options.force_inject && !flag_value(account, "FI"))
                || pack_count_allowed(
                    &options.delete_method,
                    metadata_account,
                    pack_count,
                    options.inject_wonderpick_min_packs,
                )
            {
                total += 1;
            }
        }
    }

    Ok(total)
}

fn remove_path(path: &Path) -> Result<()> {
    if !path.exists() {
        return Ok(());
    }
    if path.is_dir() {
        match fs::remove_dir_all(path) {
            Ok(()) => {}
            Err(err) if err.kind() == ErrorKind::NotFound => {}
            Err(err) => {
                return Err(err).with_context(|| format!("Could not remove directory {:?}", path));
            }
        }
    } else {
        match fs::remove_file(path) {
            Ok(()) => {}
            Err(err) if err.kind() == ErrorKind::NotFound => {}
            Err(err) => {
                return Err(err).with_context(|| format!("Could not remove file {:?}", path));
            }
        }
    }
    Ok(())
}

fn move_replace(from: &Path, to: &Path) -> Result<()> {
    remove_path(to).with_context(|| format!("Could not prepare destination {:?}", to))?;
    if let Some(parent) = to.parent() {
        fs::create_dir_all(parent)
            .with_context(|| format!("Could not create destination directory {:?}", parent))?;
    }
    fs::rename(from, to).with_context(|| format!("Could not move {:?} to {:?}", from, to))
}

fn is_within(path: &Path, parent: &Path) -> bool {
    let Ok(path) = path.canonicalize() else {
        return false;
    };
    let Ok(parent) = parent.canonicalize() else {
        return false;
    };
    path.starts_with(parent)
}

fn strip_balance_staging_prefix(file_name: &str) -> String {
    let mut current = file_name;

    while current.len() > 9 {
        let Some((prefix, rest)) = current.split_once('_') else {
            break;
        };
        if prefix.len() != 8 || !prefix.chars().all(|ch| ch.is_ascii_digit()) || rest.is_empty() {
            break;
        }
        current = rest;
    }

    current.to_owned()
}

fn collect_xmls_for_balance(
    save_dir: &Path,
    staging_dir: &Path,
    out: &mut Vec<(String, PathBuf)>,
) -> Result<()> {
    if !save_dir.exists() {
        return Ok(());
    }

    fs::create_dir_all(staging_dir)?;
    append_carddb_log(
        save_dir.parent().and_then(Path::parent).unwrap_or(save_dir),
        &format!(
            "collect_xmls_for_balance started; save_dir={:?}; staging_dir={:?}",
            save_dir, staging_dir
        ),
    );
    let mut stack = vec![save_dir.to_path_buf()];
    let mut counter = 0usize;

    while let Some(dir) = stack.pop() {
        append_carddb_log(
            save_dir.parent().and_then(Path::parent).unwrap_or(save_dir),
            &format!("collect_xmls_for_balance scanning {:?}", dir),
        );
        for entry in fs::read_dir(&dir).with_context(|| format!("Could not read {:?}", dir))? {
            let path = entry?.path();
            if path.is_dir() {
                if !is_within(&path, staging_dir) {
                    stack.push(path);
                }
                continue;
            }

            if !path
                .extension()
                .and_then(|ext| ext.to_str())
                .is_some_and(|ext| ext.eq_ignore_ascii_case("xml"))
            {
                continue;
            }

            if is_within(&path, staging_dir) {
                continue;
            }

            let file_name = path
                .file_name()
                .map(|s| s.to_string_lossy().to_string())
                .unwrap_or_default();
            let file_name = strip_balance_staging_prefix(&file_name);
            counter += 1;
            let staging_name = format!("{counter:08}_{file_name}");
            let staging_path = staging_dir.join(staging_name);
            move_replace(&path, &staging_path).with_context(|| {
                format!(
                    "Failed while staging XML #{counter}: source={:?}, staging={:?}",
                    path, staging_path
                )
            })?;
            out.push((file_name, staging_path));
        }
    }

    append_carddb_log(
        save_dir.parent().and_then(Path::parent).unwrap_or(save_dir),
        &format!("collect_xmls_for_balance completed; staged={counter}"),
    );
    Ok(())
}

fn unique_balance_file_names(xmls: Vec<(String, PathBuf)>) -> Vec<(String, String, PathBuf)> {
    // Reserve every original name up front so a duplicate `1.xml` cannot take
    // the name of an existing `1_2.xml`. Windows filenames are case-insensitive,
    // so use lowercase keys even when tests run on another platform.
    let mut reserved: HashSet<String> = xmls
        .iter()
        .map(|(file_name, _)| file_name.to_lowercase())
        .collect();
    let mut emitted = HashSet::new();

    xmls.into_iter()
        .map(|(file_name, path)| {
            if emitted.insert(file_name.to_lowercase()) {
                return (file_name.clone(), file_name, path);
            }

            let file_path = Path::new(&file_name);
            let stem = file_path
                .file_stem()
                .map(|value| value.to_string_lossy())
                .unwrap_or_default();
            let extension = file_path.extension().map(|value| value.to_string_lossy());
            let mut suffix = 2usize;
            loop {
                let candidate = match &extension {
                    Some(extension) => format!("{stem}_{suffix}.{extension}"),
                    None => format!("{stem}_{suffix}"),
                };
                if reserved.insert(candidate.to_lowercase()) {
                    emitted.insert(candidate.to_lowercase());
                    break (file_name, candidate, path);
                }
                suffix += 1;
            }
        })
        .collect()
}

fn pack_counts_by_file(store: &Value) -> HashMap<String, i64> {
    let mut result = HashMap::new();
    let Some(accounts) = store.get("accounts").and_then(Value::as_object) else {
        return result;
    };

    for account in accounts.values() {
        let file_name = field_str(account, "fileName");
        if file_name.is_empty() {
            continue;
        }
        let pack_count =
            field_i64(account, "packCount").unwrap_or_else(|| extract_pack_count(file_name));
        result.insert(file_name.to_owned(), pack_count);
    }

    result
}

fn load_account_metadata_for_xml(
    root: &Path,
    device_account: &str,
    file_name: &str,
    xml_path: &Path,
    repair_lookup: &mut Option<HashMap<String, Value>>,
) -> Value {
    let account_path = account_file_path(root, device_account);
    if account_path.exists() {
        if let Ok((_key, metadata)) = load_account_file(&account_path, device_account) {
            return metadata;
        }
    }

    if repair_lookup.is_none() {
        *repair_lookup = load_repair_archive_lookup(root).ok();
    }
    if let Some(lookup) = repair_lookup.as_ref() {
        if let Some(doc) = lookup.get(device_account) {
            return metadata_from_account_document(doc);
        }
    }

    new_account("", file_name, xml_path)
}

fn load_account_files_for_xmls(root: &Path, xmls: &[(String, PathBuf)]) -> Result<Value> {
    let mut repair_lookup: Option<HashMap<String, Value>> = None;
    let mut store = json!({ "accounts": {} });
    let accounts = store["accounts"].as_object_mut().expect("accounts object");
    let mut seen = HashSet::new();

    for (file_name, path) in xmls {
        let device_account = extract_device_account_from_xml(path);
        if device_account.is_empty() || !seen.insert(device_account.clone()) {
            continue;
        }

        let metadata = load_account_metadata_for_xml(
            root,
            &device_account,
            file_name,
            path,
            &mut repair_lookup,
        );
        accounts.insert(device_account, metadata);
    }

    Ok(ensure_store(store))
}

fn update_metadata_instance(store: &mut Value, file_name: &str, instance: usize, file_path: &Path) {
    let device_account = extract_device_account_from_xml(file_path);
    let accounts = store["accounts"].as_object_mut().expect("accounts object");
    let key = if !device_account.is_empty() {
        device_account.clone()
    } else {
        accounts
            .iter()
            .find(|(_, account)| field_str(account, "fileName") == file_name)
            .map(|(key, _)| key.clone())
            .unwrap_or_else(|| format!("legacy:{instance}/{file_name}"))
    };

    let mut account = accounts
        .remove(&key)
        .unwrap_or_else(|| new_account(&instance.to_string(), file_name, file_path));
    let normalized_created_at = account
        .get("createdAt")
        .and_then(normalize_created_at_value);
    if let Some(obj) = account.as_object_mut() {
        obj.remove("deviceAccount");
        obj.insert("instance".to_owned(), json!(instance.to_string()));
        obj.insert("fileName".to_owned(), json!(file_name));
        obj.entry("packCount".to_owned())
            .or_insert_with(|| json!(extract_pack_count(file_name)));
        obj.insert(
            "createdAt".to_owned(),
            normalized_created_at.unwrap_or_else(|| json!(extract_created_at(file_name))),
        );
    }

    let new_key = account_key(&key, &account);
    accounts.insert(new_key, account);
}

fn balance_xmls(root: &Path, instances: usize, options: ScheduleOptions) -> Result<()> {
    append_carddb_log(
        root,
        &format!(
            "balance_xmls entered; instances={instances}; delete_method={}; sort_method={}",
            options.delete_method, options.sort_method
        ),
    );
    if instances == 0 {
        append_carddb_log(root, "balance_xmls skipped because instances=0");
        return Ok(());
    }

    write_balance_progress(root, 1, "Preparing XML balance")?;
    let save_dir = saved_dir(root);
    let tmp_dir = save_dir.join("tmp");
    let staging_dir = tmp_dir.join(format!(
        "balance_{}_{}",
        Local::now().format("%Y%m%d%H%M%S"),
        std::process::id()
    ));
    append_carddb_log(
        root,
        &format!(
            "balance_xmls preparing directories; save_dir={:?}; tmp_dir={:?}; staging_dir={:?}",
            save_dir, tmp_dir, staging_dir
        ),
    );
    fs::create_dir_all(&save_dir)
        .with_context(|| format!("Could not create save directory {:?}", save_dir))?;
    fs::create_dir_all(&tmp_dir)
        .with_context(|| format!("Could not create tmp directory {:?}", tmp_dir))?;

    write_balance_progress(root, 5, "Importing staged card rows")?;
    append_carddb_log(root, "balance_xmls merging card database");
    merge_card_db(root).context("Failed while importing staged card rows")?;

    for instance in 1..=instances {
        let instance_dir = save_dir.join(instance.to_string());
        fs::create_dir_all(&instance_dir)
            .with_context(|| format!("Could not create instance directory {:?}", instance_dir))?;
        let _ = fs::remove_file(instance_dir.join("list.txt"));
        let _ = fs::remove_file(instance_dir.join("list_current.txt"));
    }

    write_balance_progress(root, 20, "Collecting XML files")?;
    let mut xmls = Vec::new();
    collect_xmls_for_balance(&save_dir, &staging_dir, &mut xmls)
        .context("Failed while collecting XML files for balance")?;
    append_carddb_log(
        root,
        &format!("balance_xmls collected {} XML files", xmls.len()),
    );

    write_balance_progress(root, 28, "Reading metadata for balanced XMLs")?;
    let mut store = if account_files_exist(root) {
        if legacy_metadata_path(root).exists() {
            append_carddb_log(
                root,
                "balance_xmls archiving legacy metadata before loading per-account files",
            );
            ensure_metadata(root).context("Failed while archiving legacy metadata")?;
        }
        append_carddb_log(root, "balance_xmls loading per-account metadata files");
        load_account_files_for_xmls(root, &xmls)
            .context("Failed while loading account metadata for XMLs")?
    } else {
        append_carddb_log(root, "balance_xmls ensuring account metadata");
        ensure_metadata(root).context("Failed while ensuring account metadata")?
    };
    let pack_counts = pack_counts_by_file(&store);
    write_balance_progress(root, 35, "Resolving duplicate XML filenames")?;
    let mut files: Vec<_> = unique_balance_file_names(xmls)
        .into_iter()
        .map(|(original_file_name, file_name, path)| {
            let pack_count = pack_counts
                .get(&original_file_name)
                .copied()
                .unwrap_or_else(|| extract_pack_count(&original_file_name));
            (Reverse(pack_count), file_name, path)
        })
        .collect();
    files.sort_by_key(|(pack_count, file_name, _)| (*pack_count, file_name.clone()));

    write_balance_progress(root, 50, "Distributing XML files")?;
    let total_files = files.len().max(1);
    let mut instance = 1usize;
    for (index, (_pack_count, file_name, path)) in files.into_iter().enumerate() {
        let dest = save_dir.join(instance.to_string()).join(&file_name);
        move_replace(&path, &dest).with_context(|| {
            format!(
                "Failed while distributing XML index={index}, file_name={file_name}, source={:?}, destination={:?}",
                path, dest
            )
        })?;
        update_metadata_instance(&mut store, &file_name, instance, &dest);
        if index % 50 == 0 {
            let percent = 50 + ((index + 1) * 30 / total_files) as u8;
            write_balance_progress(root, percent, "Distributing XML files")?;
        }
        instance += 1;
        if instance > instances {
            instance = 1;
        }
    }

    write_balance_progress(root, 82, "Writing account metadata")?;
    append_carddb_log(root, "balance_xmls writing account metadata files");
    update_balanced_account_metadata_from_store(root, &store)
        .context("Failed while writing account metadata")?;

    write_balance_progress(root, 92, "Counting eligible XML files")?;
    append_carddb_log(root, "balance_xmls counting eligible XML files");
    let eligible_now = count_eligible_for_all_instances(root, &store, instances, &options)
        .context("Failed while counting eligible XML files")?;

    fs::write(
        save_dir.join("balance_result.txt"),
        format!("{eligible_now}\n"),
    )
    .with_context(|| format!("Could not write {:?}", save_dir.join("balance_result.txt")))?;
    let _ = fs::remove_dir_all(&staging_dir);
    write_balance_progress(root, 100, "XML balance complete")?;
    append_carddb_log(
        root,
        &format!("balance_xmls completed; eligible_now={eligible_now}"),
    );
    println!("{eligible_now}");
    Ok(())
}

fn update_balanced_account_metadata_from_store(root: &Path, store: &Value) -> Result<()> {
    let Some(accounts) = store.get("accounts").and_then(Value::as_object) else {
        return Ok(());
    };

    for (key, desired_meta) in accounts {
        if key.starts_with("legacy:") || key.trim().is_empty() {
            continue;
        }
        let _lock = match acquire_account_lock(root, key) {
            Ok(lock) => lock,
            Err(err) => {
                append_carddb_log(root, &format!("balance_xmls lock failed for {key}: {err:#}"));
                continue;
            }
        };
        let path = account_file_path(root, key);
        if !path.exists() {
            let mut doc = load_account_document(root, &path, key)?;
            let mut meta = desired_meta.clone();
            compact_account_for_write(&mut meta);
            doc["metadata"] = meta;
            write_account_document(root, key, &doc)?;
            continue;
        }

        let mut doc = match load_account_document(root, &path, key) {
            Ok(doc) => doc,
            Err(err) => {
                append_carddb_log(
                    root,
                    &format!("balance_xmls preserving unreadable account {key}: {err:#}"),
                );
                continue;
            }
        };

        let desired_instance = field_str(desired_meta, "instance");
        let desired_file = field_str(desired_meta, "fileName");
        let desired_pack = desired_meta
            .get("packCount")
            .and_then(|v| {
                v.as_i64()
                    .or_else(|| v.as_str().and_then(|s| s.parse().ok()))
            })
            .unwrap_or(0);
        let desired_created = desired_meta
            .get("createdAt")
            .and_then(normalize_created_at_value)
            .unwrap_or_else(|| json!("0"));

        if !doc["metadata"].is_object() {
            doc["metadata"] = json!({});
        }
        let mut changed = false;
        if let Some(obj) = doc["metadata"].as_object_mut() {
            let cur_instance = obj
                .get("instance")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            if cur_instance != desired_instance {
                obj.insert("instance".to_owned(), json!(desired_instance));
                changed = true;
            }

            let cur_file = obj
                .get("fileName")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            if cur_file != desired_file {
                obj.insert("fileName".to_owned(), json!(desired_file));
                changed = true;
            }

            let cur_pack = obj
                .get("packCount")
                .and_then(|v| {
                    v.as_i64()
                        .or_else(|| v.as_str().and_then(|s| s.parse().ok()))
                })
                .unwrap_or(0);
            if cur_pack == 0 && desired_pack > 0 {
                obj.insert("packCount".to_owned(), json!(desired_pack));
                changed = true;
            }

            let cur_created = obj
                .get("createdAt")
                .and_then(normalize_created_at_value)
                .and_then(|v| v.as_str().map(str::to_owned))
                .unwrap_or_default();
            let desired_created_str = desired_created.as_str().unwrap_or("");
            if (cur_created.is_empty() || cur_created == "0")
                && !desired_created_str.is_empty()
                && desired_created_str != "0"
            {
                obj.insert("createdAt".to_owned(), desired_created.clone());
                changed = true;
            }
        }

        if changed {
            if let Some(metadata) = doc.get_mut("metadata") {
                compact_account_for_write(metadata);
            }
            if let Err(err) = write_account_document(root, key, &doc) {
                append_carddb_log(root, &format!("balance_xmls write failed for {key}: {err:#}"));
            }
        }
    }
    Ok(())
}

fn find_account<'a>(
    store: &'a Value,
    device_account: Option<&str>,
    instance: Option<&str>,
    file_name: Option<&str>,
    key: Option<&str>,
) -> Option<(String, &'a Value)> {
    let accounts = store.get("accounts")?.as_object()?;

    if let Some(key) = key {
        if let Some(account) = accounts.get(key) {
            return Some((key.to_owned(), account));
        }
    }

    if let Some(device_account) = device_account {
        if let Some(account) = accounts.get(device_account) {
            return Some((device_account.to_owned(), account));
        }
        let legacy_device_key = format!("deviceAccount:{device_account}");
        if let Some(account) = accounts.get(&legacy_device_key) {
            return Some((device_account.to_owned(), account));
        }
    }

    for (candidate_key, account) in accounts {
        let key_device = candidate_key
            .strip_prefix("deviceAccount:")
            .unwrap_or(candidate_key);
        let candidate_device = account
            .get("deviceAccount")
            .and_then(Value::as_str)
            .unwrap_or(key_device);
        if device_account.is_some() && Some(candidate_device) == device_account {
            return Some((account_key(candidate_key, account), account));
        }

        let candidate_instance = account.get("instance").and_then(Value::as_str);
        let candidate_file = account.get("fileName").and_then(Value::as_str);
        if instance.is_some()
            && file_name.is_some()
            && candidate_instance == instance
            && candidate_file == file_name
        {
            return Some((account_key(candidate_key, account), account));
        }
    }

    None
}

fn extract_metadata(
    root: &Path,
    device_account: Option<String>,
    instance: Option<String>,
    file_name: Option<String>,
    key: Option<String>,
    output: &Path,
) -> Result<()> {
    let mut out = json!({ "accounts": {} });
    if account_files_exist(root) {
        let lookup_dev = device_account
            .as_deref()
            .or_else(|| key.as_deref().map(|k| k.strip_prefix("deviceAccount:").unwrap_or(k)));
        if let Some(dev) = lookup_dev.map(str::trim).filter(|s| !s.is_empty()) {
            let path = account_file_path(root, dev);
            if path.exists() {
                if let Ok((found_key, meta)) = load_account_file(&path, dev) {
                    out["accounts"]
                        .as_object_mut()
                        .expect("accounts object")
                        .insert(found_key, meta);
                    return write_store(output, &out);
                }
            }
        }

        let dir = account_files_dir(root);
        let mut store_accounts = Map::new();
        if let Ok(entries) = fs::read_dir(&dir) {
            for entry in entries.flatten() {
                let path = entry.path();
                if !path
                    .extension()
                    .and_then(|e| e.to_str())
                    .is_some_and(|e| e.eq_ignore_ascii_case("json"))
                {
                    continue;
                }
                let fallback = account_key_from_file(&path).unwrap_or_default();
                if let Ok((found_key, meta)) = load_account_file(&path, &fallback) {
                    store_accounts.insert(found_key, meta);
                }
            }
        }
        let store = json!({ "accounts": store_accounts });
        if let Some((found_key, account)) = find_account(
            &store,
            device_account.as_deref(),
            instance.as_deref(),
            file_name.as_deref(),
            key.as_deref(),
        ) {
            out["accounts"]
                .as_object_mut()
                .expect("accounts object")
                .insert(found_key, account.clone());
        }
        return write_store(output, &out);
    }

    let store = ensure_metadata(root)?;
    if let Some((found_key, account)) = find_account(
        &store,
        device_account.as_deref(),
        instance.as_deref(),
        file_name.as_deref(),
        key.as_deref(),
    ) {
        out["accounts"]
            .as_object_mut()
            .expect("accounts object")
            .insert(found_key, account.clone());
    }

    write_store(output, &out)
}

/// Lock and load one account for a bulk operation. On failure (lock timeout,
/// corrupted file with no archive copy, ...) logs it, bumps `failed`, and
/// returns None so the caller skips this account instead of aborting the run.
fn lock_and_load_for_bulk(
    root: &Path,
    path: &Path,
    fallback: &str,
    op: &str,
    failed: &mut usize,
) -> Option<(AccountFileLock, Value)> {
    let result = acquire_account_lock(root, fallback)
        .and_then(|lock| load_account_document(root, path, fallback).map(|doc| (lock, doc)));
    match result {
        Ok(pair) => Some(pair),
        Err(err) => {
            *failed += 1;
            append_carddb_log(root, &format!("{op} skipped {:?}: {err:#}", path));
            None
        }
    }
}

fn clear_flag(root: &Path, flag: &str, event: Option<&str>) -> Result<()> {
    let dir = account_files_dir(root);
    let event_filter = event.map(str::trim).filter(|s| !s.is_empty());
    let mut changed = 0usize;
    let mut failed = 0usize;

    if dir.exists() {
        write_clear_flag_progress(root, 1, "Preparing reset")?;
        let mut paths = Vec::new();
        for entry in fs::read_dir(&dir).with_context(|| format!("Could not read {:?}", dir))? {
            let path = entry?.path();
            if !path
                .extension()
                .and_then(|e| e.to_str())
                .is_some_and(|e| e.eq_ignore_ascii_case("json"))
            {
                continue;
            }
            paths.push(path);
        }
        paths.sort();

        let total = paths.len().max(1);
        write_clear_flag_progress(root, 5, "Scanning account files")?;
        for (index, path) in paths.into_iter().enumerate() {
            let fallback = account_key_from_file(&path).unwrap_or_default();
            let Some((_lock, mut doc)) = lock_and_load_for_bulk(root, &path, &fallback, "clear_flag", &mut failed) else {
                continue;
            };
            let Some(metadata) = doc.get_mut("metadata").and_then(Value::as_object_mut) else {
                if index % 50 == 0 {
                    let percent = 5 + ((index + 1) * 90 / total) as u8;
                    write_clear_flag_progress(root, percent, "Resetting account status")?;
                }
                continue;
            };

            let mut account_changed = false;
            if let Some(ev_name) = event_filter.filter(|_| flag == "X") {
                if let Some(special_events) =
                    metadata.get_mut("specialEvents").and_then(Value::as_object_mut)
                {
                    if special_events.remove(ev_name).is_some() {
                        if special_events.is_empty() {
                            metadata.remove("specialEvents");
                        }
                        if let Some(flags) = metadata.get_mut("flags").and_then(Value::as_object_mut)
                        {
                            if flags.remove("X").is_some() && flags.is_empty() {
                                metadata.remove("flags");
                            }
                        }
                        account_changed = true;
                    }
                }
            } else {
                if let Some(flags) = metadata.get_mut("flags").and_then(Value::as_object_mut) {
                    let should_remove = flags.get(flag).is_some_and(flag_is_meaningful);

                    if should_remove {
                        flags.remove(flag);
                        if flags.is_empty() {
                            metadata.remove("flags");
                        }
                        account_changed = true;
                    }
                }

                if flag == "X" && metadata.remove("specialEvents").is_some() {
                    account_changed = true;
                }
            }

            if account_changed {
                if let Err(err) = write_account_document(root, &fallback, &doc) {
                    failed += 1;
                    append_carddb_log(
                        root,
                        &format!("clear_flag write failed for {fallback}: {err:#}"),
                    );
                    continue;
                }
                changed += 1;
            }
            if index % 50 == 0 {
                let percent = 5 + ((index + 1) * 90 / total) as u8;
                write_clear_flag_progress(root, percent, "Resetting account status")?;
            }
        }
    }

    if failed > 0 {
        append_carddb_log(root, &format!("clear_flag({flag}) changed={changed} failed={failed}"));
    }
    fs::create_dir_all(saved_dir(root))?;
    write_file_atomic(
        &saved_dir(root).join("clear_flag_result.txt"),
        format!("{changed}\n").as_bytes(),
    )?;
    write_clear_flag_progress(root, 100, "Reset complete")?;
    println!("{changed}");
    Ok(())
}

fn list_account_json_paths(root: &Path) -> Result<Vec<PathBuf>> {
    let dir = account_files_dir(root);
    let mut paths = Vec::new();
    if dir.exists() {
        for entry in fs::read_dir(&dir).with_context(|| format!("Could not read {:?}", dir))? {
            let path = entry?.path();
            if path
                .extension()
                .and_then(|e| e.to_str())
                .is_some_and(|e| e.eq_ignore_ascii_case("json"))
            {
                paths.push(path);
            }
        }
        paths.sort();
    }
    Ok(paths)
}

fn clear_solo_battles(root: &Path) -> Result<()> {
    let mut changed = 0usize;
    let mut failed = 0usize;
    write_clear_flag_progress(root, 1, "Preparing reset")?;
    let paths = list_account_json_paths(root)?;
    let total = paths.len().max(1);
    write_clear_flag_progress(root, 5, "Scanning account files")?;
    for (index, path) in paths.into_iter().enumerate() {
        let fallback = account_key_from_file(&path).unwrap_or_default();
        let Some((_lock, mut doc)) =
            lock_and_load_for_bulk(root, &path, &fallback, "clear_solo_battles", &mut failed)
        else {
            continue;
        };
        let mut account_changed = false;
        if let Some(metadata) = doc.get_mut("metadata").and_then(Value::as_object_mut) {
            let has_items = metadata
                .get("clearedSoloBattles")
                .and_then(Value::as_array)
                .is_some_and(|arr| !arr.is_empty());
            if has_items {
                metadata.remove("clearedSoloBattles");
                account_changed = true;
            }
        }
        if account_changed {
            if let Err(err) = write_account_document(root, &fallback, &doc) {
                failed += 1;
                append_carddb_log(
                    root,
                    &format!("clear_solo_battles write failed for {fallback}: {err:#}"),
                );
                continue;
            }
            changed += 1;
        }
        if index % 50 == 0 {
            let percent = 5 + ((index + 1) * 90 / total) as u8;
            write_clear_flag_progress(root, percent, "Clearing solo battles")?;
        }
    }
    if failed > 0 {
        append_carddb_log(
            root,
            &format!("clear_solo_battles changed={changed} failed={failed}"),
        );
    }
    fs::create_dir_all(saved_dir(root))?;
    write_file_atomic(
        &saved_dir(root).join("clear_flag_result.txt"),
        format!("{changed}\n").as_bytes(),
    )?;
    write_clear_flag_progress(root, 100, "Reset complete")?;
    println!("{changed}");
    Ok(())
}

fn clear_special_events(root: &Path) -> Result<()> {
    let mut changed = 0usize;
    let mut failed = 0usize;
    write_clear_flag_progress(root, 1, "Preparing reset")?;
    let paths = list_account_json_paths(root)?;
    let total = paths.len().max(1);
    write_clear_flag_progress(root, 5, "Scanning account files")?;
    for (index, path) in paths.into_iter().enumerate() {
        let fallback = account_key_from_file(&path).unwrap_or_default();
        let Some((_lock, mut doc)) =
            lock_and_load_for_bulk(root, &path, &fallback, "clear_special_events", &mut failed)
        else {
            continue;
        };
        let mut account_changed = false;
        if let Some(metadata) = doc.get_mut("metadata").and_then(Value::as_object_mut) {
            let has_items = metadata
                .get("specialEvents")
                .and_then(Value::as_object)
                .is_some_and(|obj| !obj.is_empty());
            if has_items {
                metadata.remove("specialEvents");
                account_changed = true;
            }
        }
        if account_changed {
            if let Err(err) = write_account_document(root, &fallback, &doc) {
                failed += 1;
                append_carddb_log(
                    root,
                    &format!("clear_special_events write failed for {fallback}: {err:#}"),
                );
                continue;
            }
            changed += 1;
        }
        if index % 50 == 0 {
            let percent = 5 + ((index + 1) * 90 / total) as u8;
            write_clear_flag_progress(root, percent, "Clearing special events")?;
        }
    }
    if failed > 0 {
        append_carddb_log(
            root,
            &format!("clear_special_events changed={changed} failed={failed}"),
        );
    }
    fs::create_dir_all(saved_dir(root))?;
    write_file_atomic(
        &saved_dir(root).join("clear_flag_result.txt"),
        format!("{changed}\n").as_bytes(),
    )?;
    write_clear_flag_progress(root, 100, "Reset complete")?;
    println!("{changed}");
    Ok(())
}

fn invalidate_event_wait(root: &Path, event_name: &str, clear_legacy_done: bool) -> Result<()> {
    let event_name = event_name.trim();
    if event_name.is_empty() {
        return Ok(());
    }
    let needle = serde_json::to_string(event_name).ok();
    let utc_now = Utc::now().format("%Y%m%d%H%M%S").to_string();
    let mut changed = 0usize;
    let mut failed = 0usize;
    write_clear_flag_progress(root, 1, "Preparing schedule update")?;
    let paths = list_account_json_paths(root)?;
    let total = paths.len().max(1);
    write_clear_flag_progress(root, 5, "Scanning account files")?;
    for (index, path) in paths.into_iter().enumerate() {
        let raw = match fs::read_to_string(&path) {
            Ok(s) => s,
            Err(_) => {
                if index % 50 == 0 {
                    let percent = 5 + ((index + 1) * 90 / total) as u8;
                    write_clear_flag_progress(root, percent, "Updating account schedules")?;
                }
                continue;
            }
        };
        if needle.as_deref().is_some_and(|n| !raw.contains(n)) {
            if index % 50 == 0 {
                let percent = 5 + ((index + 1) * 90 / total) as u8;
                write_clear_flag_progress(root, percent, "Updating account schedules")?;
            }
            continue;
        }
        let fallback = account_key_from_file(&path).unwrap_or_default();
        let Some((_lock, mut doc)) =
            lock_and_load_for_bulk(root, &path, &fallback, "invalidate_event_wait", &mut failed)
        else {
            continue;
        };
        let mut account_changed = false;
        if let Some(metadata) = doc.get_mut("metadata").and_then(Value::as_object_mut) {
            if let Some(special_events) = metadata
                .get_mut("specialEvents")
                .and_then(Value::as_object_mut)
            {
                if let Some(prog) = special_events
                    .get_mut(event_name)
                    .and_then(Value::as_object_mut)
                {
                    let is_done = prog
                        .get("done")
                        .and_then(|v| v.as_bool().or_else(|| v.as_i64().map(|n| n != 0)))
                        .unwrap_or(false);
                    let blocked_by = prog
                        .get("blockedBy")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .trim()
                        .to_owned();
                    let next_check = prog
                        .get("nextCheckAt")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .trim()
                        .to_owned();
                    if is_done {
                        if clear_legacy_done && blocked_by.is_empty() {
                            prog.remove("done");
                            prog.insert("nextCheckAt".to_owned(), Value::String(utc_now.clone()));
                            account_changed = true;
                        }
                    } else if !next_check.is_empty() && next_check > utc_now {
                        prog.insert("nextCheckAt".to_owned(), Value::String(utc_now.clone()));
                        account_changed = true;
                    }
                }
            }
            if account_changed {
                if let Some(flags) = metadata.get_mut("flags").and_then(Value::as_object_mut) {
                    if let Some(flag_x) = flags.get_mut("X").and_then(Value::as_object_mut) {
                        flag_x.insert("value".to_owned(), Value::Number(0.into()));
                        flag_x.insert("validUntil".to_owned(), Value::String(String::new()));
                    }
                }
            }
        }
        if account_changed {
            if let Err(err) = write_account_document(root, &fallback, &doc) {
                failed += 1;
                append_carddb_log(
                    root,
                    &format!("invalidate_event_wait write failed for {fallback}: {err:#}"),
                );
                continue;
            }
            changed += 1;
        }
        if index % 50 == 0 {
            let percent = 5 + ((index + 1) * 90 / total) as u8;
            write_clear_flag_progress(root, percent, "Updating account schedules")?;
        }
    }
    if failed > 0 {
        append_carddb_log(
            root,
            &format!("invalidate_event_wait({event_name}) changed={changed} failed={failed}"),
        );
    }
    fs::create_dir_all(saved_dir(root))?;
    write_file_atomic(
        &saved_dir(root).join("clear_flag_result.txt"),
        format!("{changed}\n").as_bytes(),
    )?;
    write_clear_flag_progress(root, 100, "Update complete")?;
    println!("{changed}");
    Ok(())
}

fn export_pack_counts(root: &Path, out_path: &Path) -> Result<()> {
    let paths = list_account_json_paths(root)?;
    let mut lines = Vec::with_capacity(paths.len());
    for path in paths {
        let Ok(raw) = fs::read_to_string(&path) else {
            continue;
        };
        let cleaned = raw.strip_prefix('\u{feff}').unwrap_or(&raw);
        let Ok(doc) = serde_json::from_str::<Value>(cleaned) else {
            continue;
        };
        let Some(metadata) = doc.get("metadata").and_then(Value::as_object) else {
            continue;
        };
        let file_name = metadata
            .get("fileName")
            .and_then(Value::as_str)
            .map(str::trim)
            .unwrap_or("");
        if file_name.is_empty() {
            continue;
        }
        let pack_count = metadata
            .get("packCount")
            .and_then(|v| {
                v.as_i64()
                    .or_else(|| v.as_str().and_then(|s| s.trim().parse::<i64>().ok()))
            })
            .unwrap_or(0);
        lines.push(format!("{file_name}\t{pack_count}"));
    }
    if let Some(parent) = out_path.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent)?;
        }
    }
    let body = if lines.is_empty() {
        String::new()
    } else {
        format!("{}\n", lines.join("\n"))
    };
    write_file_atomic(out_path, body.as_bytes())?;
    println!("{}", lines.len());
    Ok(())
}

fn clear_pull_history_document(doc: &mut Value) -> bool {
    let mut changed = false;

    if let Some(metadata) = doc.get_mut("metadata").and_then(Value::as_object_mut) {
        if let Some(flags) = metadata.get_mut("flags").and_then(Value::as_object_mut) {
            if flags.remove("H").is_some() {
                changed = true;
            }
            if flags.is_empty() {
                metadata.remove("flags");
            }
        }
    }

    let pulls_have_entries = doc
        .get("pulls")
        .and_then(Value::as_array)
        .is_some_and(|pulls| !pulls.is_empty());
    if pulls_have_entries || !doc.get("pulls").is_some_and(Value::is_array) {
        doc["pulls"] = json!([]);
        changed = true;
    }

    changed
}

fn clear_pull_history(root: &Path) -> Result<()> {
    let dir = account_files_dir(root);
    let mut changed = 0usize;
    let mut failed = 0usize;

    write_clear_flag_progress(root, 1, "Preparing reset")?;
    if dir.exists() {
        let mut paths = fs::read_dir(&dir)
            .with_context(|| format!("Could not read {:?}", dir))?
            .filter_map(|entry| entry.ok().map(|entry| entry.path()))
            .filter(|path| {
                path.extension()
                    .and_then(|extension| extension.to_str())
                    .is_some_and(|extension| extension.eq_ignore_ascii_case("json"))
            })
            .collect::<Vec<_>>();
        paths.sort();

        let total = paths.len().max(1);
        write_clear_flag_progress(root, 5, "Scanning account files")?;
        for (index, path) in paths.into_iter().enumerate() {
            let fallback = account_key_from_file(&path).unwrap_or_default();
            let Some((_lock, mut doc)) =
                lock_and_load_for_bulk(root, &path, &fallback, "clear_pull_history", &mut failed)
            else {
                continue;
            };
            if clear_pull_history_document(&mut doc) {
                if let Err(err) = write_account_document(root, &fallback, &doc) {
                    failed += 1;
                    append_carddb_log(
                        root,
                        &format!("clear_pull_history write failed for {fallback}: {err:#}"),
                    );
                    continue;
                }
                changed += 1;
            }

            if index % 50 == 0 {
                let percent = 5 + ((index + 1) * 90 / total) as u8;
                write_clear_flag_progress(root, percent, "Clearing pull history")?;
            }
        }
    }

    if failed > 0 {
        append_carddb_log(root, &format!("clear_pull_history changed={changed} failed={failed}"));
    }
    fs::create_dir_all(saved_dir(root))?;
    write_file_atomic(
        &saved_dir(root).join("clear_flag_result.txt"),
        format!("{changed}\n").as_bytes(),
    )?;
    write_clear_flag_progress(root, 100, "Reset complete")?;
    println!("{changed}");
    Ok(())
}

fn parse_pull_timestamp(timestamp: &str) -> Option<DateTime<Utc>> {
    let timestamp = timestamp.trim();
    if timestamp.is_empty() || timestamp == "0" {
        return None;
    }

    if timestamp.chars().all(|c| c.is_ascii_digit()) {
        if timestamp.len() == 14 {
            return NaiveDateTime::parse_from_str(timestamp, "%Y%m%d%H%M%S")
                .ok()
                .and_then(|dt| Local.from_local_datetime(&dt).earliest())
                .map(|dt| dt.with_timezone(&Utc));
        }
        if let Ok(seconds) = timestamp.parse::<i64>() {
            return Utc.timestamp_opt(seconds, 0).single();
        }
    }

    if let Ok(timestamp) = DateTime::parse_from_rfc3339(timestamp) {
        return Some(timestamp.with_timezone(&Utc));
    }

    NaiveDateTime::parse_from_str(timestamp, "%Y-%m-%d %H:%M:%S")
        .ok()
        .and_then(|dt| Local.from_local_datetime(&dt).earliest())
        .map(|dt| dt.with_timezone(&Utc))
}

fn format_pull_timestamp(timestamp: DateTime<Utc>) -> String {
    timestamp
        .with_timezone(&Local)
        .format("%Y-%m-%d %H:%M:%S")
        .to_string()
}

fn normalize_pull_timestamp(timestamp: &str) -> Option<String> {
    parse_pull_timestamp(timestamp).map(format_pull_timestamp)
}

fn history_day_key(timestamp: DateTime<Utc>) -> String {
    (timestamp - Duration::hours(6))
        .format("%Y-%m-%d")
        .to_string()
}

fn pull_history_day_keys(doc: &Value) -> HashSet<String> {
    doc.get("pulls")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|pull| pull.get("timestamp").and_then(Value::as_str))
        .filter_map(parse_pull_timestamp)
        .map(history_day_key)
        .collect()
}

type HistoryCardCounts = HashMap<(String, String), usize>;

fn pull_history_card_counts(doc: &Value) -> HistoryCardCounts {
    let mut counts = HashMap::new();
    for pull in doc
        .get("pulls")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
    {
        let Some(timestamp) = pull
            .get("timestamp")
            .and_then(Value::as_str)
            .and_then(parse_pull_timestamp)
        else {
            continue;
        };
        let day = history_day_key(timestamp);
        for card in pull
            .get("cards")
            .and_then(Value::as_array)
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
        {
            *counts.entry((day.clone(), card.to_owned())).or_insert(0) += 1;
        }
    }
    counts
}

fn missing_history_pulls(
    history_day: &str,
    pulls: Vec<Value>,
    remaining_existing_cards: &mut HistoryCardCounts,
) -> Vec<Value> {
    pulls
        .into_iter()
        .filter_map(|mut pull| {
            let mut missing_cards = Vec::new();
            for card in pull
                .get("cards")
                .and_then(Value::as_array)
                .into_iter()
                .flatten()
            {
                let Some(card_id) = card.as_str() else {
                    continue;
                };
                let key = (history_day.to_owned(), card_id.to_owned());
                let already_present = remaining_existing_cards.get_mut(&key).is_some_and(|count| {
                    if *count == 0 {
                        return false;
                    }
                    *count -= 1;
                    true
                });
                if !already_present {
                    missing_cards.push(card.clone());
                }
            }

            if missing_cards.is_empty() {
                return None;
            }
            pull["cards"] = Value::Array(missing_cards);
            Some(pull)
        })
        .collect()
}

pub(crate) fn cardmap_path(root: &Path) -> PathBuf {
    root.join("Helper").join("cardmap.json")
}

const CARDMAP_URL: &str = "https://leanny.github.io/pocket_tcg_resources/data/cardmap.json";
const CARDMAP_REFRESH_AFTER: StdDuration = StdDuration::from_secs(60 * 60);

fn cardmap_is_fresh(path: &Path) -> bool {
    fs::metadata(path)
        .and_then(|meta| meta.modified())
        .ok()
        .and_then(|modified| SystemTime::now().duration_since(modified).ok())
        .is_some_and(|age| age < CARDMAP_REFRESH_AFTER)
}

pub(crate) async fn fetch_cardmap_bytes_async(client: &reqwest::Client) -> Result<Vec<u8>> {
    let response = client
        .get(CARDMAP_URL)
        .header(reqwest::header::USER_AGENT, "PTCGPB-CardDB/1.0")
        .send()
        .await
        .with_context(|| format!("Could not request {CARDMAP_URL}"))?
        .error_for_status()
        .with_context(|| format!("Failed HTTP status downloading {CARDMAP_URL}"))?;
    let bytes = response
        .bytes()
        .await
        .with_context(|| format!("Could not read response body from {CARDMAP_URL}"))?;
    if bytes.is_empty() {
        anyhow::bail!("Downloaded cardmap.json is empty from {}", CARDMAP_URL);
    }
    let parsed_ok = std::str::from_utf8(&bytes)
        .ok()
        .and_then(|s| serde_json::from_str::<Value>(s.trim_start_matches('\u{feff}')).ok())
        .is_some();
    if !parsed_ok {
        anyhow::bail!("Downloaded cardmap.json from {} is invalid JSON", CARDMAP_URL);
    }
    Ok(bytes.to_vec())
}

fn download_cardmap_bytes_sync() -> Result<Vec<u8>> {
    let handle = thread::spawn(|| -> Result<Vec<u8>> {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .context("Could not start async runtime for cardmap download")?;
        rt.block_on(async {
            let client = reqwest::Client::builder()
                .timeout(StdDuration::from_secs(30))
                .build()
                .context("Could not create HTTP client for cardmap download")?;
            fetch_cardmap_bytes_async(&client).await
        })
    });
    match handle.join() {
        Ok(res) => res,
        Err(_) => anyhow::bail!("cardmap download worker thread panicked"),
    }
}

pub(crate) async fn ensure_cardmap_async(root: &Path, client: &reqwest::Client) -> Result<PathBuf> {
    let path = cardmap_path(root);
    if path.exists() && fs::metadata(&path).map(|m| m.len() > 0).unwrap_or(false) {
        return Ok(path);
    }
    let bytes = fetch_cardmap_bytes_async(client).await?;
    let root_owned = root.to_path_buf();
    let path_owned = path.clone();
    tokio::task::spawn_blocking(move || -> Result<()> {
        if let Some(parent) = path_owned.parent() {
            fs::create_dir_all(parent)?;
        }
        let _lock = acquire_named_file_lock(
            &path_owned.with_extension("json.download.lock"),
            60,
            "cardmap.json",
        )?;
        if path_owned.exists() && fs::metadata(&path_owned).map(|m| m.len() > 0).unwrap_or(false) {
            return Ok(());
        }
        write_file_atomic(&path_owned, &bytes)?;
        append_carddb_log(&root_owned, &format!("downloaded cardmap.json to {:?}", path_owned));
        Ok(())
    })
    .await
    .context("cardmap write join failed")??;
    Ok(path)
}

fn download_cardmap(root: &Path, path: &Path, force: bool) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }

    let _lock = acquire_named_file_lock(
        &path.with_extension("json.download.lock"),
        60,
        "cardmap.json",
    )?;
    if !force && path.exists() && fs::metadata(path)?.len() > 0 {
        return Ok(());
    }

    let bytes = download_cardmap_bytes_sync()
        .with_context(|| format!("Could not download cardmap.json to {:?}", path))?;

    write_file_atomic(path, &bytes)?;
    append_carddb_log(root, &format!("downloaded cardmap.json to {:?}", path));
    Ok(())
}

fn ensure_cardmap(root: &Path) -> Result<PathBuf> {
    let path = cardmap_path(root);
    if path.exists() && fs::metadata(&path)?.len() > 0 {
        return Ok(path);
    }

    download_cardmap(root, &path, false)?;
    Ok(path)
}

fn value_str<'a>(value: &'a Value, keys: &[&str]) -> Option<&'a str> {
    for key in keys {
        if let Some(text) = value
            .get(*key)
            .and_then(Value::as_str)
            .filter(|s| !s.is_empty())
        {
            return Some(text);
        }
    }
    None
}

fn insert_cardmap_entry(map: &mut HashMap<String, String>, key: Option<&str>, value: &Value) {
    if let Some(expansion) = value.as_str().filter(|s| !s.is_empty()) {
        if let Some(card_id) = key.filter(|s| !s.is_empty()) {
            map.insert(card_id.to_owned(), expansion.to_owned());
        }
        return;
    }

    let Some(obj) = value.as_object() else {
        return;
    };
    let expansion = value_str(
        value,
        &[
            "ExpansionID",
            "expansionID",
            "expansionId",
            "ExpansionId",
            "pack",
            "Pack",
        ],
    );
    let Some(expansion) = expansion else {
        return;
    };

    if let Some(card_id) = key.filter(|s| !s.is_empty()) {
        map.insert(card_id.to_owned(), expansion.to_owned());
    }
    for field in ["CardID", "cardID", "cardId", "id", "ID"] {
        if let Some(card_id) = obj
            .get(field)
            .and_then(Value::as_str)
            .filter(|s| !s.is_empty())
        {
            map.insert(card_id.to_owned(), expansion.to_owned());
        }
    }
}

fn collect_cardmap_entries(map: &mut HashMap<String, String>, value: &Value) {
    match value {
        Value::Object(obj) => {
            for (key, entry) in obj {
                insert_cardmap_entry(map, Some(key), entry);
                if entry.is_array() {
                    collect_cardmap_entries(map, entry);
                }
            }
        }
        Value::Array(items) => {
            for entry in items {
                insert_cardmap_entry(map, None, entry);
                collect_cardmap_entries(map, entry);
            }
        }
        _ => {}
    }
}

#[allow(dead_code)]
fn load_cardmap(root: &Path) -> Result<HashMap<String, String>> {
    let path = ensure_cardmap(root)?;
    parse_cardmap(&path)
}

fn parse_cardmap(path: &Path) -> Result<HashMap<String, String>> {
    let text = fs::read_to_string(&path).with_context(|| format!("Could not read {:?}", path))?;
    let value: Value = serde_json::from_str(text.trim_start_matches('\u{feff}'))
        .with_context(|| format!("Could not parse cardmap.json at {:?}", path))?;
    let mut map = HashMap::new();
    collect_cardmap_entries(&mut map, &value);
    Ok(map)
}

fn load_cardmap_for_cards(root: &Path, cards: &[String]) -> Result<HashMap<String, String>> {
    let path = ensure_cardmap(root)?;
    let mut map = parse_cardmap(&path)?;
    if cards.iter().any(|card| !map.contains_key(card)) && !cardmap_is_fresh(&path) {
        append_carddb_log(
            root,
            "cardmap missing requested card id; refreshing stale cardmap.json",
        );
        download_cardmap(root, &path, true)?;
        map = parse_cardmap(&path)?;
    }
    Ok(map)
}

fn card_ids_from_csv_fields(fields: &[String]) -> Vec<String> {
    fields
        .get(3)
        .map(|cards| {
            cards
                .split('|')
                .map(str::trim)
                .filter(|s| is_valid_card_id(s))
                .map(str::to_owned)
                .collect()
        })
        .unwrap_or_default()
}

fn is_valid_card_id(card_id: &str) -> bool {
    let len = card_id.len();
    len > 0
        && len <= 64
        && card_id
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'-'))
}

fn card_ids_from_history(text: &str) -> Vec<String> {
    text.lines()
        .filter_map(|line| line.trim().trim_start_matches('\u{feff}').split_once('|'))
        .flat_map(|(_, cards)| cards.split(','))
        .map(str::trim)
        .filter(|s| is_valid_card_id(s))
        .map(str::to_owned)
        .collect()
}

fn history_pulls_from_line(
    line: &str,
    cardmap: &HashMap<String, String>,
) -> Option<(DateTime<Utc>, Vec<Value>)> {
    let line = line.trim().trim_start_matches('\u{feff}');
    if line.is_empty() {
        return None;
    }

    let (timestamp, cards_text) = line.split_once('|')?;
    let timestamp = timestamp.trim();
    if timestamp.is_empty() {
        return None;
    }
    let parsed_timestamp = parse_pull_timestamp(timestamp)?;
    let timestamp = format_pull_timestamp(parsed_timestamp);

    let mut cards_by_pack: BTreeMap<String, Vec<Value>> = BTreeMap::new();
    for card in cards_text
        .split(',')
        .map(str::trim)
        .filter(|s| is_valid_card_id(s))
    {
        let pack = cardmap
            .get(card)
            .cloned()
            .unwrap_or_else(|| "unknown".to_owned());
        cards_by_pack.entry(pack).or_default().push(json!(card));
    }

    if cards_by_pack.is_empty() {
        return None;
    }

    let pulls = cards_by_pack
        .into_iter()
        .map(|(pack, cards)| {
            json!({
                "timestamp": timestamp,
                "pack": pack,
                "cards": cards,
            })
        })
        .collect();

    Some((parsed_timestamp, pulls))
}

fn set_doc_flag(doc: &mut Value, flag: &str) {
    let now = Local::now().format("%Y%m%d%H%M%S").to_string();
    if !doc["metadata"].is_object() {
        doc["metadata"] = json!({});
    }
    if !doc["metadata"]["flags"].is_object() {
        doc["metadata"]["flags"] = json!({});
    }
    doc["metadata"]["flags"][flag] = new_flag(1, &now, "");
}

fn import_history(root: &Path, device_account: &str, input: &Path, in_depth: bool) -> Result<()> {
    if device_account.trim().is_empty() {
        return Ok(());
    }
    if !input.exists() {
        anyhow::bail!("History input file does not exist: {:?}", input);
    }

    let text = fs::read_to_string(input)
        .with_context(|| format!("Could not read history file {:?}", input))?;
    let cardmap = load_cardmap_for_cards(root, &card_ids_from_history(&text))?;
    let mut parsed_lines = Vec::new();
    for line in text.lines() {
        if let Some((timestamp, pulls)) = history_pulls_from_line(line, &cardmap) {
            parsed_lines.push((history_day_key(timestamp), pulls));
        }
    }

    let _lock = acquire_account_lock(root, device_account)?;
    let account_path = account_file_path(root, device_account);
    let mut doc = load_account_document(root, &account_path, device_account)?;
    if !doc["pulls"].is_array() {
        doc["pulls"] = json!([]);
    }
    let existing_history_days = pull_history_day_keys(&doc);
    let mut remaining_existing_cards = in_depth.then(|| pull_history_card_counts(&doc));

    for (history_day, pulls) in parsed_lines {
        if let Some(existing_cards) = remaining_existing_cards.as_mut() {
            let missing_pulls = missing_history_pulls(&history_day, pulls, existing_cards);
            doc["pulls"]
                .as_array_mut()
                .expect("pulls array")
                .extend(missing_pulls);
            continue;
        }
        if existing_history_days.contains(&history_day) {
            continue;
        }
        doc["pulls"]
            .as_array_mut()
            .expect("pulls array")
            .extend(pulls);
    }

    set_doc_flag(&mut doc, "H");
    write_account_document(root, device_account, &doc)?;
    Ok(())
}

fn registered_cards_from_history_line(line: &str) -> Vec<String> {
    let line = line.trim().trim_start_matches('\u{feff}');
    if line.is_empty() {
        return Vec::new();
    }
    let Some((_timestamp, cards_text)) = line.split_once('|') else {
        return Vec::new();
    };
    cards_text
        .split(',')
        .map(str::trim)
        .filter(|s| is_valid_card_id(s))
        .map(str::to_owned)
        .collect()
}

fn load_collection_document(path: &Path, collection_key: &str, display_name: &str) -> Result<Value> {
    if path.exists() {
        let text = fs::read_to_string(path)?;
        let mut value: Value = serde_json::from_str(text.trim_start_matches('\u{feff}'))
            .with_context(|| format!("Could not parse {:?}", path))?;
        if !value.is_object() {
            value = json!({});
        }
        let obj = value.as_object_mut().expect("object");
        obj.entry("collectionId".to_owned())
            .or_insert_with(|| json!(collection_key));
        obj.entry("displayName".to_owned())
            .or_insert_with(|| json!(display_name));
        obj.entry("metadata".to_owned())
            .or_insert_with(|| json!({}));
        obj.entry("registeredCards".to_owned())
            .or_insert_with(|| json!([]));
        return Ok(value);
    }

    Ok(json!({
        "collectionId": collection_key,
        "displayName": display_name,
        "deviceAccount": "",
        "metadata": {},
        "registeredCards": []
    }))
}

fn write_collection_document(root: &Path, collection_key: &str, doc: &Value) -> Result<()> {
    let path = collection_file_path(root, collection_key);
    let data = serde_json::to_string_pretty(doc)? + "\n";
    write_file_atomic(&path, data.as_bytes())
}

fn import_collection(
    root: &Path,
    device_account: &str,
    input: &Path,
    instance: &str,
    name: Option<&str>,
    into: Option<&str>,
) -> Result<()> {
    if device_account.trim().is_empty() {
        anyhow::bail!("device-account is required.");
    }

    let (collection_key, display_name) = match (name, into) {
        (Some(name), None) => {
            let display_name = name.trim();
            if display_name.is_empty() {
                anyhow::bail!("Collection name cannot be empty.");
            }
            let collection_key = collection_key_from_display_name(display_name);
            if collection_key.is_empty() {
                anyhow::bail!("Collection name is not valid for a file name.");
            }
            (collection_key, display_name.to_owned())
        }
        (None, Some(into_key)) => {
            let collection_key = collection_key_from_display_name(into_key);
            if collection_key.is_empty() {
                anyhow::bail!("Collection target is not valid.");
            }
            let path = collection_file_path(root, &collection_key);
            if !path.exists() {
                anyhow::bail!(
                    "Collection file does not exist: {}",
                    path.display()
                );
            }
            let doc = load_collection_document(&path, &collection_key, into_key)?;
            let display_name = doc
                .get("displayName")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_owned)
                .unwrap_or_else(|| collection_key.clone());
            (collection_key, display_name)
        }
        (Some(_), Some(_)) => anyhow::bail!("Use either --name or --into, not both."),
        (None, None) => anyhow::bail!("Provide --name for a new collection or --into for an existing one."),
    };

    let collection_path = collection_file_path(root, &collection_key);
    let _lock = acquire_collection_lock(root, &collection_key)?;
    if name.is_some() && collection_path.exists() {
        anyhow::bail!(
            "A collection file already exists: {}",
            collection_path.display()
        );
    }
    if !input.exists() {
        anyhow::bail!("Registry input file does not exist: {:?}", input);
    }

    let mut doc = load_collection_document(&collection_path, &collection_key, &display_name)?;
    let mut card_ids: HashSet<String> = HashSet::new();

    let text = fs::read_to_string(input)
        .with_context(|| format!("Could not read registry history file {:?}", input))?;
    for line in text.lines() {
        for card in registered_cards_from_history_line(line) {
            card_ids.insert(card);
        }
    }

    let mut registered_cards: Vec<String> = card_ids.iter().cloned().collect();
    registered_cards.sort();

    let now = Local::now().format("%Y%m%d%H%M%S").to_string();
    if !doc["metadata"].is_object() {
        doc["metadata"] = json!({});
    }
    doc["collectionId"] = json!(collection_key);
    doc["displayName"] = json!(display_name);
    doc["deviceAccount"] = json!(device_account.trim());
    if !instance.trim().is_empty() {
        doc["metadata"]["instance"] = json!(instance.trim());
    }
    doc["metadata"]["registryImportedAt"] = json!(now);
    doc["metadata"]["registryCardCount"] = json!(registered_cards.len());
    set_doc_flag(&mut doc, "R");
    doc["registeredCards"] = json!(registered_cards);

    write_collection_document(root, &collection_key, &doc)?;
    Ok(())
}

fn append_pull(
    root: &Path,
    device_account: &str,
    timestamp: &str,
    pack: &str,
    cards_text: &str,
) -> Result<()> {
    if device_account.trim().is_empty() {
        return Ok(());
    }

    let cards: Vec<Value> = cards_text
        .split('|')
        .map(str::trim)
        .filter(|s| is_valid_card_id(s))
        .map(|s| json!(s))
        .collect();

    let pull = json!({
        "timestamp": normalize_pull_timestamp(timestamp).unwrap_or_else(|| timestamp.trim().to_owned()),
        "pack": pack,
        "cards": cards,
    });
    append_pull_to_account_file(root, device_account, pull)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn card_id_validation_rejects_mojibake_and_oversized_values() {
        assert!(is_valid_card_id("TR_10_001330_00"));
        assert!(is_valid_card_id("PK_20_014180_00"));
        assert!(!is_valid_card_id("TR_10_0013ÃƒÂ±30_00"));
        assert!(!is_valid_card_id(&"A".repeat(65)));
    }

    #[test]
    fn balance_assigns_unique_names_without_overwriting_reserved_suffixes() {
        let xmls = vec![
            ("1.xml".to_owned(), PathBuf::from("first")),
            ("1.xml".to_owned(), PathBuf::from("second")),
            ("1_2.xml".to_owned(), PathBuf::from("already-suffixed")),
            ("1.xml".to_owned(), PathBuf::from("third")),
        ];

        let named = unique_balance_file_names(xmls);
        let output_names = named
            .iter()
            .map(|(_, output_name, _)| output_name.as_str())
            .collect::<Vec<_>>();

        assert_eq!(output_names, vec!["1.xml", "1_3.xml", "1_2.xml", "1_4.xml"]);
        assert_eq!(named.len(), 4);
    }

    #[test]
    fn balance_filename_collisions_are_case_insensitive() {
        let xmls = vec![
            ("Account.XML".to_owned(), PathBuf::from("first")),
            ("account.xml".to_owned(), PathBuf::from("second")),
        ];

        let named = unique_balance_file_names(xmls);

        assert_eq!(named[0].1, "Account.XML");
        assert_eq!(named[1].1, "account_2.xml");
    }

    #[test]
    fn normalizes_pull_timestamp_inputs_to_display_format() {
        assert_eq!(
            normalize_pull_timestamp("2026-05-11 20:00:00").as_deref(),
            Some("2026-05-11 20:00:00")
        );
        assert_eq!(
            normalize_pull_timestamp("20260511200000").as_deref(),
            Some("2026-05-11 20:00:00")
        );
    }

    #[test]
    fn history_day_uses_six_am_utc_boundary() {
        let before_boundary = Utc
            .with_ymd_and_hms(2026, 5, 11, 5, 59, 59)
            .single()
            .unwrap();
        let at_boundary = Utc
            .with_ymd_and_hms(2026, 5, 11, 6, 0, 0)
            .single()
            .unwrap();

        assert_eq!(history_day_key(before_boundary), "2026-05-10");
        assert_eq!(history_day_key(at_boundary), "2026-05-11");
    }

    #[test]
    fn pull_history_days_normalize_timezone_offsets_before_deduplicating() {
        let doc = json!({
            "pulls": [
                { "timestamp": "2026-05-11T08:00:00+02:00" },
                { "timestamp": "2026-05-11T01:00:00-05:00" },
                { "timestamp": "2026-05-12T05:59:59Z" },
                { "timestamp": "2026-05-12T06:00:00Z" },
                { "timestamp": "invalid" }
            ]
        });

        let keys = pull_history_day_keys(&doc);

        assert_eq!(keys.len(), 2);
        assert!(keys.contains("2026-05-11"));
        assert!(keys.contains("2026-05-12"));
    }

    #[test]
    fn in_depth_history_adds_only_missing_card_occurrences() {
        let mut doc = json!({
            "pulls": [{
                "timestamp": "2026-05-11T08:00:00Z",
                "pack": "A1",
                "cards": ["PK001", "PK002"]
            }]
        });
        let exported_pulls = vec![json!({
            "timestamp": "2026-05-11 10:00:00",
            "pack": "A1",
            "cards": ["PK001", "PK001", "PK002", "PK003"]
        })];
        let history_day = "2026-05-11";

        let mut existing_cards = pull_history_card_counts(&doc);
        let missing =
            missing_history_pulls(history_day, exported_pulls.clone(), &mut existing_cards);

        assert_eq!(missing.len(), 1);
        assert_eq!(missing[0]["cards"], json!(["PK001", "PK003"]));

        doc["pulls"].as_array_mut().unwrap().extend(missing);
        let mut reconciled_cards = pull_history_card_counts(&doc);
        let repeated = missing_history_pulls(history_day, exported_pulls, &mut reconciled_cards);
        assert!(repeated.is_empty());
    }

    #[test]
    fn in_depth_history_reconciles_across_local_day_boundary_and_legacy_pack_lists() {
        let doc = json!({
            "pulls": [{
                "timestamp": "2026-08-11T22:51:45-07:00",
                "pack": "A4b, B1, B2",
                "cards": ["PK001", "PK002", "PK003"]
            }]
        });
        let exported_pulls = vec![
            json!({
                "timestamp": "2026-08-10T23:00:00-07:00",
                "pack": "A4b",
                "cards": ["PK001"]
            }),
            json!({
                "timestamp": "2026-08-10T23:00:00-07:00",
                "pack": "B1",
                "cards": ["PK002"]
            }),
            json!({
                "timestamp": "2026-08-10T23:00:00-07:00",
                "pack": "B2",
                "cards": ["PK003"]
            }),
        ];

        let existing_day =
            history_day_key(parse_pull_timestamp("2026-08-11T22:51:45-07:00").unwrap());
        let exported_day =
            history_day_key(parse_pull_timestamp("2026-08-10T23:00:00-07:00").unwrap());
        assert_eq!(existing_day, exported_day);

        let mut existing_cards = pull_history_card_counts(&doc);
        let missing = missing_history_pulls(&exported_day, exported_pulls, &mut existing_cards);
        assert!(missing.is_empty());
    }

    #[test]
    fn clearing_pull_history_removes_h_and_preserves_trade_data() {
        let mut doc = json!({
            "deviceAccount": "account-1",
            "metadata": {
                "flags": {
                    "H": { "value": 1, "setAt": "20260811080000" },
                    "B": { "value": 1 }
                }
            },
            "pulls": [{ "timestamp": "2026-08-11 08:00:00", "cards": ["card-1"] }],
            "tradedCards": { "card-2": 3 },
            "sharedCards": { "card-3": 4 }
        });
        let traded_cards = doc["tradedCards"].clone();
        let shared_cards = doc["sharedCards"].clone();

        assert!(clear_pull_history_document(&mut doc));
        assert_eq!(doc["pulls"], json!([]));
        assert!(doc["metadata"]["flags"].get("H").is_none());
        assert_eq!(doc["metadata"]["flags"]["B"]["value"], 1);
        assert_eq!(doc["tradedCards"], traded_cards);
        assert_eq!(doc["sharedCards"], shared_cards);
        assert!(!clear_pull_history_document(&mut doc));
    }

    #[test]
    fn csv_rows_with_multiple_packs_split_by_cardmap_expansion() {
        let fields = parse_csv_line(
            "\"2026-05-05 04:53:46\",\"dev\",\"A4b, A4b, B1, B2, B2\",\"CARD_A|CARD_B|CARD_C|CARD_D|CARD_E\"",
        );
        let cardmap = HashMap::from([
            ("CARD_A".to_owned(), "B2".to_owned()),
            ("CARD_B".to_owned(), "A4b".to_owned()),
            ("CARD_C".to_owned(), "B2".to_owned()),
            ("CARD_D".to_owned(), "B1".to_owned()),
            ("CARD_E".to_owned(), "A4b".to_owned()),
        ]);

        let (device_account, pulls) = pulls_from_fields(&fields, Some(&cardmap)).expect("pulls");

        assert_eq!(device_account, "dev");
        assert_eq!(pulls.len(), 3);
        assert_eq!(pulls[0]["pack"], "A4b");
        assert_eq!(pulls[0]["cards"].as_array().unwrap().len(), 2);
        assert_eq!(pulls[1]["pack"], "B1");
        assert_eq!(pulls[1]["cards"].as_array().unwrap().len(), 1);
        assert_eq!(pulls[2]["pack"], "B2");
        assert_eq!(pulls[2]["cards"].as_array().unwrap().len(), 2);
    }

    #[test]
    fn csv_rows_with_single_pack_keep_legacy_single_pull() {
        let fields =
            parse_csv_line("\"2026-05-05 04:53:46\",\"dev\",\"A4b\",\"CARD_A|CARD_B|CARD_C\"");

        let (_device_account, pulls) = pulls_from_fields(&fields, None).expect("pulls");

        assert_eq!(pulls.len(), 1);
        assert_eq!(pulls[0]["pack"], "A4b");
        assert_eq!(pulls[0]["cards"].as_array().unwrap().len(), 3);
    }

    #[test]
    fn prefixed_duplicate_xml_uses_device_account_metadata() {
        let device_account = "a47fba5b1186e05e";
        let recent_pull = Local::now().format("%Y%m%d%H%M%S").to_string();
        let store = json!({
            "accounts": {
                device_account: {
                    "instance": "1",
                    "fileName": "a47fba5b1186e05e.xml",
                    "packCount": 34,
                    "lastPackPulled": recent_pull,
                    "flags": {}
                }
            }
        });
        let lookup = accounts_for_instance(&store, "1");

        let metadata = metadata_for_xml(&lookup, "00000035_a47fba5b1186e05e.xml", device_account)
            .expect("metadata by device account");

        assert_eq!(field_str(metadata, "fileName"), "a47fba5b1186e05e.xml");
        assert!(!eligible(
            metadata,
            &ScheduleOptions {
                instance: "1".to_owned(),
                delete_method: "Inject 13P+".to_owned(),
                sort_method: "ModifiedAsc".to_owned(),
                inject_wonderpick_min_packs: 96,
                wonderpick_for_event_missions: false,
                claim_daily_mission: false,
                claim_special_missions: false,
                receive_gift: false,
                ocr_shinedust: false,
                s4t_enabled: false,
                claim_special_pack: false,
                spend_hourglass: false,
                force_inject: false,
                force_clear_used: false,
            },
            &[],
        ));

        let used = HashSet::from(["a47fba5b1186e05e.xml".to_owned()]);
        assert!(used_account_matches(
            &used,
            "00000035_a47fba5b1186e05e.xml",
            device_account
        ));
    }

    #[test]
    fn force_inject_overrides_normal_gates_once_per_account() {
        let recent_pull = Local::now().format("%Y%m%d%H%M%S").to_string();
        let mut account = json!({
            "packCount": 1,
            "lastPackPulled": recent_pull,
            "flags": {}
        });
        let mut options = ScheduleOptions {
            instance: "1".to_owned(),
            delete_method: "Inject Wonderpick 96P+".to_owned(),
            sort_method: "ModifiedAsc".to_owned(),
            inject_wonderpick_min_packs: 96,
            wonderpick_for_event_missions: false,
            claim_daily_mission: false,
            claim_special_missions: false,
            receive_gift: false,
            ocr_shinedust: false,
            s4t_enabled: false,
            claim_special_pack: false,
            spend_hourglass: false,
            force_inject: false,
            force_clear_used: false,
        };

        assert!(!eligible(&account, &options, &[]));
        assert!(!pack_count_allowed(
            &options.delete_method,
            Some(&account),
            1,
            options.inject_wonderpick_min_packs
        ));

        options.force_inject = true;
        assert!(eligible(&account, &options, &[]));

        account["flags"]["FI"] = new_flag(1, "20260805000000", "");
        assert!(!eligible(&account, &options, &[]));
    }

    #[test]
    fn inject_rewards_daily_claim_uses_daily_reset_gate_alongside_other_actions() {
        let old_login = (Local::now() - Duration::days(2))
            .format("%Y%m%d%H%M%S")
            .to_string();
        let recent_login = Local::now().format("%Y%m%d%H%M%S").to_string();
        let mut account = json!({
            "lastLoggedIn": old_login,
            "flags": { "X": new_flag(1, &recent_login, "") }
        });
        let options = ScheduleOptions {
            instance: "1".to_owned(),
            delete_method: "Inject Rewards".to_owned(),
            sort_method: "ModifiedAsc".to_owned(),
            inject_wonderpick_min_packs: 96,
            wonderpick_for_event_missions: false,
            claim_daily_mission: true,
            claim_special_missions: true,
            receive_gift: false,
            ocr_shinedust: false,
            s4t_enabled: false,
            claim_special_pack: false,
            spend_hourglass: false,
            force_inject: false,
            force_clear_used: false,
        };

        assert!(eligible(&account, &options, &[]));
        account["lastLoggedIn"] = json!(recent_login);
        assert!(!eligible(&account, &options, &[]));
    }

    #[test]
    fn inject_rewards_detects_new_special_event_despite_permanent_x() {
        let old_claim = (Local::now() - Duration::days(2))
            .format("%Y%m%d%H%M%S")
            .to_string();
        let mut account = json!({
            "flags": { "X": new_flag(1, &old_claim, "") },
            "specialEvents": {
                "completed-event": { "claimCount": 1, "lastClaimAt": old_claim }
            }
        });
        let mut options = ScheduleOptions {
            instance: "1".to_owned(),
            delete_method: "Inject Rewards".to_owned(),
            sort_method: "ModifiedAsc".to_owned(),
            inject_wonderpick_min_packs: 96,
            wonderpick_for_event_missions: false,
            claim_daily_mission: false,
            claim_special_missions: true,
            receive_gift: false,
            ocr_shinedust: false,
            s4t_enabled: false,
            claim_special_pack: false,
            spend_hourglass: false,
            force_inject: false,
            force_clear_used: false,
        };
        let events = vec![
            ActiveSpecialEvent {
                name: "completed-event".to_owned(),
                claim_steps: 1,
                expiry_time: "055959".to_owned(),
                is_modern: false,
                is_permanent: false,
                auto_wonder_pick: false,
                auto_send_thanks: false,
                auto_battle: false,
                auto_wishlist: false,
                auto_accessories: false,
            },
            ActiveSpecialEvent {
                name: "new-event".to_owned(),
                claim_steps: 1,
                expiry_time: "055959".to_owned(),
                is_modern: false,
                is_permanent: false,
                auto_wonder_pick: false,
                auto_send_thanks: false,
                auto_battle: false,
                auto_wishlist: false,
                auto_accessories: false,
            },
        ];

        assert!(eligible(&account, &options, &events));

        // X is legacy status only. Even accounts without any per-event history
        // must be eligible for every active .sevt event they have not claimed.
        account["specialEvents"] = json!({});
        assert!(eligible(&account, &options, &events));

        account["flags"]["X"] = new_flag(1, &old_claim, "29991231235959");
        assert!(eligible(&account, &options, &events));

        // A consumed force override must not suppress normal special-event
        // eligibility while Force inject accounts remains enabled.
        account["flags"]["FI"] = new_flag(1, &old_claim, "");
        options.force_inject = true;
        assert!(eligible(&account, &options, &events));
    }

    #[test]
    fn inject_rewards_respects_special_event_steps_and_game_day() {
        let now = Local::now().format("%Y%m%d%H%M%S").to_string();
        let old_claim = (Local::now() - Duration::days(2))
            .format("%Y%m%d%H%M%S")
            .to_string();
        let options = ScheduleOptions {
            instance: "1".to_owned(),
            delete_method: "Inject Rewards".to_owned(),
            sort_method: "ModifiedAsc".to_owned(),
            inject_wonderpick_min_packs: 96,
            wonderpick_for_event_missions: false,
            claim_daily_mission: false,
            claim_special_missions: true,
            receive_gift: false,
            ocr_shinedust: false,
            s4t_enabled: false,
            claim_special_pack: false,
            spend_hourglass: false,
            force_inject: false,
            force_clear_used: false,
        };
        let events = vec![ActiveSpecialEvent {
            name: "multi-day".to_owned(),
            claim_steps: 2,
            expiry_time: "055959".to_owned(),
            is_modern: false,
            is_permanent: false,
            auto_wonder_pick: false,
            auto_send_thanks: false,
            auto_battle: false,
            auto_wishlist: false,
            auto_accessories: false,
        }];
        let claimed_today = json!({
            "flags": { "X": new_flag(1, &now, "") },
            "specialEvents": { "multi-day": { "claimCount": 1, "lastClaimAt": now } }
        });
        let ready_next_day = json!({
            "flags": { "X": new_flag(1, &old_claim, "") },
            "specialEvents": { "multi-day": { "claimCount": 1, "lastClaimAt": old_claim } }
        });
        let completed = json!({
            "flags": { "X": new_flag(1, &old_claim, "") },
            "specialEvents": { "multi-day": { "claimCount": 2, "lastClaimAt": old_claim } }
        });

        assert!(!eligible(&claimed_today, &options, &events));
        assert!(eligible(&ready_next_day, &options, &events));
        assert!(!eligible(&completed, &options, &events));
    }

    #[test]
    fn inject_rewards_supports_modern_done_and_next_check_at() {
        let old_claim = (Local::now() - Duration::days(2))
            .format("%Y%m%d%H%M%S")
            .to_string();
        let future_utc = (Utc::now() + Duration::hours(6))
            .format("%Y%m%d%H%M%S")
            .to_string();
        let past_utc = (Utc::now() - Duration::hours(1))
            .format("%Y%m%d%H%M%S")
            .to_string();
        let options = ScheduleOptions {
            instance: "1".to_owned(),
            delete_method: "Inject Rewards".to_owned(),
            sort_method: "ModifiedAsc".to_owned(),
            inject_wonderpick_min_packs: 96,
            wonderpick_for_event_missions: false,
            claim_daily_mission: false,
            claim_special_missions: true,
            receive_gift: false,
            ocr_shinedust: false,
            s4t_enabled: false,
            claim_special_pack: false,
            spend_hourglass: false,
            force_inject: false,
            force_clear_used: false,
        };
        let events = vec![ActiveSpecialEvent {
            name: "modern-ev".to_owned(),
            claim_steps: 1,
            expiry_time: "055959".to_owned(),
            is_modern: true,
            is_permanent: false,
            auto_wonder_pick: false,
            auto_send_thanks: false,
            auto_battle: false,
            auto_wishlist: false,
            auto_accessories: false,
        }];

        let done_acc = json!({
            "specialEvents": { "modern-ev": { "claimCount": 1, "lastClaimAt": old_claim, "done": true } }
        });
        assert!(!eligible(&done_acc, &options, &events));

        let wait_acc = json!({
            "specialEvents": { "modern-ev": { "claimCount": 0, "done": false, "nextCheckAt": future_utc } }
        });
        assert!(!eligible(&wait_acc, &options, &events));

        let ready_acc = json!({
            "specialEvents": { "modern-ev": { "claimCount": 1, "lastClaimAt": old_claim, "nextCheckAt": past_utc } }
        });
        assert!(eligible(&ready_acc, &options, &events));

        let stale_count_acc = json!({
            "specialEvents": { "modern-ev": { "claimCount": 9, "lastClaimAt": old_claim } }
        });
        assert!(eligible(&stale_count_acc, &options, &events));
    }

    #[test]
    fn inject_rewards_unlocks_blocked_by_capabilities() {
        let mut options = ScheduleOptions {
            instance: "1".to_owned(),
            delete_method: "Inject Rewards".to_owned(),
            sort_method: "ModifiedAsc".to_owned(),
            inject_wonderpick_min_packs: 96,
            wonderpick_for_event_missions: false,
            claim_daily_mission: false,
            claim_special_missions: true,
            receive_gift: false,
            ocr_shinedust: false,
            s4t_enabled: false,
            claim_special_pack: false,
            spend_hourglass: false,
            force_inject: false,
            force_clear_used: false,
        };
        let mut events = vec![ActiveSpecialEvent {
            name: "modern-ev".to_owned(),
            claim_steps: 1,
            expiry_time: "055959".to_owned(),
            is_modern: true,
            is_permanent: false,
            auto_wonder_pick: false,
            auto_send_thanks: false,
            auto_battle: false,
            auto_wishlist: false,
            auto_accessories: false,
        }];

        let no_block = json!({ "specialEvents": { "modern-ev": { "done": true } } });
        let blocked_w = json!({ "specialEvents": { "modern-ev": { "done": true, "blockedBy": "W" } } });
        let blocked_t = json!({ "specialEvents": { "modern-ev": { "done": true, "blockedBy": "T" } } });
        let blocked_p = json!({ "specialEvents": { "modern-ev": { "done": true, "blockedBy": "P" } } });
        let blocked_f = json!({ "specialEvents": { "modern-ev": { "done": true, "blockedBy": "F" } } });
        let blocked_wp = json!({ "specialEvents": { "modern-ev": { "done": true, "blockedBy": "WP" } } });

        assert!(!needs_special_mission_claim(&no_block, &options, &events));
        assert!(!needs_special_mission_claim(&blocked_w, &options, &events));
        assert!(!needs_special_mission_claim(&blocked_t, &options, &events));
        assert!(!needs_special_mission_claim(&blocked_p, &options, &events));
        assert!(!needs_special_mission_claim(&blocked_f, &options, &events));

        events[0].auto_send_thanks = true;
        assert!(needs_special_mission_claim(&blocked_t, &options, &events));
        options.delete_method = "Create Bots (13P)".to_owned();
        assert!(!needs_special_mission_claim(&blocked_t, &options, &events));
        options.delete_method = "Inject Rewards".to_owned();
        events[0].auto_send_thanks = false;
        assert!(!needs_special_mission_claim(&blocked_t, &options, &events));

        events[0].auto_wonder_pick = true;
        assert!(!needs_special_mission_claim(&no_block, &options, &events));
        assert!(needs_special_mission_claim(&blocked_w, &options, &events));
        assert!(!needs_special_mission_claim(&blocked_p, &options, &events));
        assert!(needs_special_mission_claim(&blocked_wp, &options, &events));

        events[0].auto_wonder_pick = false;
        options.wonderpick_for_event_missions = true;
        assert!(needs_special_mission_claim(&blocked_w, &options, &events));

        options.wonderpick_for_event_missions = false;
        options.delete_method = "Inject 13P+".to_owned();
        assert!(!needs_special_mission_claim(&blocked_w, &options, &events));
        assert!(needs_special_mission_claim(&blocked_p, &options, &events));
        assert!(!needs_special_mission_claim(&blocked_f, &options, &events));
        assert!(needs_special_mission_claim(&blocked_wp, &options, &events));

        options.delete_method = "Inject Wonderpick 96P+".to_owned();
        assert!(needs_special_mission_claim(&blocked_p, &options, &events));
        assert!(needs_special_mission_claim(&blocked_f, &options, &events));

        let blocked_b_no_bt = json!({ "specialEvents": { "modern-ev": { "done": true, "blockedBy": "B" } } });
        let blocked_b_with_bt = json!({
            "flags": { "BT": new_flag(1, "20261115000000", "") },
            "specialEvents": { "modern-ev": { "done": true, "blockedBy": "B" } }
        });
        assert!(!needs_special_mission_claim(&blocked_b_no_bt, &options, &events));
        assert!(!needs_special_mission_claim(&blocked_b_with_bt, &options, &events));
        events[0].auto_battle = true;
        assert!(!needs_special_mission_claim(&blocked_b_no_bt, &options, &events));
        assert!(needs_special_mission_claim(&blocked_b_with_bt, &options, &events));
        options.delete_method = "Create Bots (13P)".to_owned();
        assert!(!needs_special_mission_claim(&blocked_b_with_bt, &options, &events));

        let blocked_l = json!({ "specialEvents": { "modern-ev": { "done": true, "blockedBy": "L" } } });
        options.delete_method = "Inject Rewards".to_owned();
        assert!(!needs_special_mission_claim(&blocked_l, &options, &events));
        events[0].auto_wishlist = true;
        assert!(needs_special_mission_claim(&blocked_l, &options, &events));
        options.delete_method = "Create Bots (13P)".to_owned();
        assert!(!needs_special_mission_claim(&blocked_l, &options, &events));

        let blocked_a_no_bt = json!({ "specialEvents": { "modern-ev": { "done": true, "blockedBy": "A" } } });
        let blocked_a_with_bt = json!({
            "flags": { "BT": new_flag(1, "20261115000000", "") },
            "specialEvents": { "modern-ev": { "done": true, "blockedBy": "A" } }
        });
        options.delete_method = "Inject Rewards".to_owned();
        assert!(!needs_special_mission_claim(&blocked_a_no_bt, &options, &events));
        assert!(!needs_special_mission_claim(&blocked_a_with_bt, &options, &events));
        events[0].auto_accessories = true;
        assert!(!needs_special_mission_claim(&blocked_a_no_bt, &options, &events));
        assert!(needs_special_mission_claim(&blocked_a_with_bt, &options, &events));
        options.delete_method = "Create Bots (13P)".to_owned();
        assert!(!needs_special_mission_claim(&blocked_a_with_bt, &options, &events));
    }

    fn shop_options() -> ScheduleOptions {
        ScheduleOptions {
            instance: "1".to_owned(),
            delete_method: "Claim Shop Packs".to_owned(),
            sort_method: "ModifiedAsc".to_owned(),
            inject_wonderpick_min_packs: 96,
            wonderpick_for_event_missions: false,
            claim_daily_mission: false,
            claim_special_missions: false,
            receive_gift: false,
            ocr_shinedust: false,
            s4t_enabled: false,
            claim_special_pack: false,
            spend_hourglass: false,
            force_inject: false,
            force_clear_used: false,
        }
    }

    #[test]
    fn claim_shop_packs_eligibility_uses_claim_count_and_daily_attempt_gate() {
        let options = shop_options();
        let old = (Local::now() - Duration::days(2))
            .format("%Y%m%d%H%M%S")
            .to_string();
        let now = Local::now().format("%Y%m%d%H%M%S").to_string();

        assert!(eligible(&json!({}), &options, &[]));
        assert!(eligible(&json!({ "claimedShopPacks": [old] }), &options, &[]));
        assert!(!eligible(&json!({ "claimedShopPacks": [old, old] }), &options, &[]));
        assert!(eligible(&json!({ "lastShopClaimAttempt": old }), &options, &[]));
        assert!(!eligible(&json!({ "lastShopClaimAttempt": now }), &options, &[]));
        assert!(!eligible(
            &json!({ "claimedShopPacks": [old], "lastShopClaimAttempt": now }),
            &options,
            &[]
        ));
    }

    #[test]
    fn battle_tutorial_eligibility_follows_the_bt_flag() {
        let options = ScheduleOptions {
            delete_method: "Battle Tutorial".to_owned(),
            ..shop_options()
        };

        assert!(eligible(&json!({}), &options, &[]));
        assert!(eligible(
            &json!({ "flags": { "BT": new_flag(0, "", "") } }),
            &options,
            &[]
        ));
        assert!(!eligible(
            &json!({ "flags": { "BT": new_flag(1, "20261115000000", "") } }),
            &options,
            &[]
        ));
    }

    #[test]
    fn claim_shop_packs_puts_unclaimed_accounts_first_keeping_sort_order() {
        let candidate = |name: &str, sort_time: &str, claims: usize| Candidate {
            file_name: name.to_owned(),
            sort_time: sort_time.to_owned(),
            last_login: "0".to_owned(),
            pack_count: 0,
            shop_pack_claims: claims,
        };
        let mut candidates = vec![
            candidate("one_old.xml", "20260501000000", 1),
            candidate("zero_new.xml", "20260504000000", 0),
            candidate("one_new.xml", "20260503000000", 1),
            candidate("zero_old.xml", "20260502000000", 0),
        ];

        sort_candidates(&mut candidates, "ModifiedAsc");
        prioritize_fewest_shop_pack_claims(&mut candidates);

        let names = candidates
            .iter()
            .map(|candidate| candidate.file_name.as_str())
            .collect::<Vec<_>>();
        assert_eq!(
            names,
            vec!["zero_old.xml", "zero_new.xml", "one_old.xml", "one_new.xml"]
        );
    }

    #[test]
    fn last_login_sort_orders_unset_login_first_then_oldest_login() {
        let mut candidates = vec![
            Candidate {
                file_name: "recent.xml".to_owned(),
                sort_time: "20260503000000".to_owned(),
                last_login: "20260505000000".to_owned(),
                pack_count: 20,
                shop_pack_claims: 0,
            },
            Candidate {
                file_name: "unset.xml".to_owned(),
                sort_time: "20260502000000".to_owned(),
                last_login: "0".to_owned(),
                pack_count: 30,
                shop_pack_claims: 0,
            },
            Candidate {
                file_name: "old.xml".to_owned(),
                sort_time: "20260501000000".to_owned(),
                last_login: "20260504000000".to_owned(),
                pack_count: 10,
                shop_pack_claims: 0,
            },
        ];

        sort_candidates(&mut candidates, "LastLoginAsc");

        let names = candidates
            .iter()
            .map(|candidate| candidate.file_name.as_str())
            .collect::<Vec<_>>();
        assert_eq!(names, vec!["unset.xml", "old.xml", "recent.xml"]);
    }

    #[test]
    fn created_at_unix_values_normalize_to_timestamp_strings() {
        assert_eq!(
            normalize_created_at_value(&json!("1716123456")),
            Some(json!("20240519125736"))
        );
        assert_eq!(
            normalize_created_at_value(&json!(1716123456)),
            Some(json!("20240519125736"))
        );
        assert_eq!(
            normalize_created_at_value(&json!("20260519123045")),
            Some(json!("20260519123045"))
        );
        assert_eq!(normalize_created_at_value(&json!("0")), None);
    }

    fn make_integrity_temp_root(label: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = env::temp_dir().join(format!(
            "ptcgpb_integrity_{}_{}_{}",
            label,
            std::process::id(),
            nanos
        ));
        fs::create_dir_all(account_files_dir(&dir)).unwrap();
        dir
    }

    #[test]
    fn corrupted_account_json_without_archive_is_backed_up_and_not_wiped() {
        let root = make_integrity_temp_root("corrupt_no_archive");
        let dev = "0123456789abcdef";
        let path = account_file_path(&root, dev);
        let corrupt_bytes = vec![0u8; 256];
        fs::write(&path, &corrupt_bytes).unwrap();

        let err = append_pull_to_account_file(
            &root,
            dev,
            json!({"timestamp": "2026-12-05 12:00:00", "pack": "A1", "cards": ["PK_10_000010_00"]}),
        );
        assert!(err.is_err(), "corrupted file without archive must error instead of wiping");

        // Original corrupted file must NOT be overwritten with an empty JSON document
        assert_eq!(fs::read(&path).unwrap(), corrupt_bytes);

        // Backup must exist in _repair_backup
        let backup_dir = account_files_dir(&root).join("_repair_backup");
        let backups = fs::read_dir(&backup_dir)
            .unwrap()
            .filter_map(Result::ok)
            .count();
        assert_eq!(backups, 1);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn corrupted_account_json_recovers_from_repair_archive_before_append() {
        let root = make_integrity_temp_root("corrupt_with_archive");
        let dev = "fedcba9876543210";
        let path = account_file_path(&root, dev);
        fs::write(&path, vec![0u8; 128]).unwrap();

        let (archive_path, _) = repair_archive_files(&root);
        let archive_payload = json!({
            "accounts": [{
                "deviceAccount": dev,
                "metadata": { "packCount": 42, "instance": "1" },
                "pulls": [{ "timestamp": "2026-12-01 10:00:00", "pack": "A1", "cards": ["PK_10_000010_00"] }],
                "registeredCards": [],
                "tradedCards": { "PK_10_000010_00": 1 },
                "sharedCards": {}
            }]
        });
        write_file_atomic(&archive_path, serde_json::to_string(&archive_payload).unwrap().as_bytes())
            .unwrap();

        append_pull_to_account_file(
            &root,
            dev,
            json!({"timestamp": "2026-12-05 12:00:00", "pack": "A1", "cards": ["PK_10_000020_00"]}),
        )
        .unwrap();

        let recovered: Value = serde_json::from_str(&fs::read_to_string(&path).unwrap()).unwrap();
        assert_eq!(recovered["metadata"]["packCount"], json!(42));
        assert_eq!(recovered["pulls"].as_array().unwrap().len(), 2);
        assert_eq!(recovered["tradedCards"]["PK_10_000010_00"], json!(1));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn repair_scan_signature_changes_when_same_length_file_mtime_changes() {
        let root = make_integrity_temp_root("sig_mtime");
        let dev = "1122334455667788";
        let path = account_file_path(&root, dev);
        let original = r#"{"deviceAccount":"1122334455667788","pulls":[]}"#;
        fs::write(&path, original).unwrap();

        let (sig1, count1, bytes1) = compute_repair_scan_signature(&root).unwrap();
        assert_eq!(count1, 1);
        assert_eq!(bytes1, original.len() as u64);

        // Sleep briefly so NTFS mtime advances, then write NUL bytes of the EXACT same length
        thread::sleep(StdDuration::from_millis(30));
        fs::write(&path, vec![0u8; original.len()]).unwrap();

        let (sig2, count2, bytes2) = compute_repair_scan_signature(&root).unwrap();
        assert_eq!(count2, 1);
        assert_eq!(bytes2, bytes1);
        assert_ne!(sig1, sig2, "signature must change when mtime changes for same-length file");

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn concurrent_account_file_writes_preserve_all_pulls_under_lock() {
        let root = make_integrity_temp_root("concurrent_writes");
        let dev = "aabbccddeeff0011";
        let path = account_file_path(&root, dev);
        write_account_document(
            &root,
            dev,
            &json!({
                "deviceAccount": dev,
                "metadata": {},
                "pulls": [],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();

        let mut handles = Vec::new();
        for t in 0..6 {
            let root_clone = root.clone();
            handles.push(thread::spawn(move || {
                for i in 0..4 {
                    append_pull_to_account_file(
                        &root_clone,
                        dev,
                        json!({
                            "timestamp": format!("2026-12-05 12:{:02}:{:02}", t, i),
                            "pack": "A1",
                            "cards": ["PK_10_000010_00"]
                        }),
                    )
                    .unwrap();
                }
            }));
        }
        for h in handles {
            h.join().unwrap();
        }

        let final_doc: Value = serde_json::from_str(&fs::read_to_string(&path).unwrap()).unwrap();
        assert_eq!(final_doc["pulls"].as_array().unwrap().len(), 24);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn leftover_lock_file_from_dead_process_does_not_block() {
        let root = make_integrity_temp_root("leftover_lock");
        let dev = "0011223344556677";
        // Simulate a crashed holder: the lock file exists but nobody holds the OS lock.
        let locks_dir = account_files_dir(&root).join(".locks");
        fs::create_dir_all(&locks_dir).unwrap();
        fs::write(locks_dir.join(format!("{dev}.lock")), "pid=999999\n").unwrap();

        let started = Instant::now();
        append_pull_to_account_file(
            &root,
            dev,
            json!({"timestamp": "2026-12-05 12:00:00", "pack": "A1", "cards": ["PK_10_000010_00"]}),
        )
        .unwrap();
        assert!(started.elapsed() < StdDuration::from_secs(2));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn held_account_lock_excludes_second_acquirer_until_dropped() {
        let root = make_integrity_temp_root("lock_exclusion");
        let dev = "8899aabbccddeeff";
        let held = acquire_account_lock(&root, dev).unwrap();

        let root_clone = root.clone();
        let waiter = thread::spawn(move || {
            let started = Instant::now();
            let _lock = acquire_account_lock(&root_clone, dev).unwrap();
            started.elapsed()
        });
        thread::sleep(StdDuration::from_millis(200));
        drop(held);
        let waited = waiter.join().unwrap();
        assert!(waited >= StdDuration::from_millis(150), "second acquirer did not wait: {waited:?}");

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn clear_pull_history_skips_corrupted_file_and_processes_the_rest() {
        let root = make_integrity_temp_root("bulk_skip_corrupt");
        let bad = "0000000000000001";
        let good = "0000000000000002";
        let bad_path = account_file_path(&root, bad);
        fs::write(&bad_path, vec![0u8; 64]).unwrap();
        write_account_document(
            &root,
            good,
            &json!({
                "deviceAccount": good,
                "metadata": {},
                "pulls": [{"timestamp": "2026-12-01 10:00:00", "pack": "A1", "cards": []}],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();

        clear_pull_history(&root).unwrap();

        let good_doc: Value =
            serde_json::from_str(&fs::read_to_string(account_file_path(&root, good)).unwrap()).unwrap();
        assert_eq!(good_doc["pulls"].as_array().unwrap().len(), 0);
        assert_eq!(fs::read(&bad_path).unwrap(), vec![0u8; 64]);
        let result = fs::read_to_string(saved_dir(&root).join("clear_flag_result.txt")).unwrap();
        assert_eq!(result.trim(), "1");

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn load_account_file_reads_metadata_and_skips_pulls() {
        let dir = env::temp_dir().join(format!("carddb_meta_only_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("acc1.json");
        fs::write(
            &path,
            "\u{feff}{\"deviceAccount\":\"dev_xyz\",\"metadata\":{\"packCount\":42,\"instance\":\"3\"},\"pulls\":[{\"pack\":\"A1\",\"cards\":[\"C1\",\"C2\"]}],\"extra\":123}",
        )
        .unwrap();

        let (key, meta) = load_account_file(&path, "fallback").unwrap();
        assert_eq!(key, "dev_xyz");
        assert_eq!(meta.get("packCount").and_then(Value::as_i64), Some(42));
        assert_eq!(meta.get("instance").and_then(Value::as_str), Some("3"));

        let corrupt = dir.join("corrupt.json");
        fs::write(&corrupt, "{not valid json").unwrap();
        assert!(load_account_file(&corrupt, "fallback").is_err());

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn rotate_carddb_log_moves_oversized_log_to_old() {
        let dir = env::temp_dir().join(format!("carddb_log_rot_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let log_path = dir.join("carddb_balance.log");
        let old_path = dir.join("carddb_balance.log.old");

        // Below threshold: not rotated
        fs::write(&log_path, vec![b'a'; 1024]).unwrap();
        rotate_carddb_log_if_needed(&log_path);
        assert!(log_path.exists());
        assert!(!old_path.exists());

        // At/above threshold: rotated to .log.old
        fs::write(&log_path, vec![b'b'; CARDDB_LOG_MAX_BYTES as usize]).unwrap();
        rotate_carddb_log_if_needed(&log_path);
        assert!(!log_path.exists());
        assert!(old_path.exists());
        assert_eq!(fs::metadata(&old_path).unwrap().len(), CARDDB_LOG_MAX_BYTES);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn clear_flag_x_single_event_preserves_other_events() {
        let root = make_integrity_temp_root("clear_flag_single_event");
        let acc_a = "0000000000000001";
        let acc_b = "0000000000000002";

        write_account_document(
            &root,
            acc_a,
            &json!({
                "deviceAccount": acc_a,
                "metadata": {
                    "flags": { "X": { "value": 1, "setAt": "2026-12-01 00:00:00", "validUntil": "" } },
                    "specialEvents": {
                        "evA": { "done": true, "claimCount": 3 },
                        "evB": { "done": true, "claimCount": 5 }
                    }
                },
                "pulls": [],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();

        write_account_document(
            &root,
            acc_b,
            &json!({
                "deviceAccount": acc_b,
                "metadata": {
                    "flags": { "X": { "value": 1, "setAt": "2026-12-01 00:00:00", "validUntil": "" } },
                    "specialEvents": {
                        "evB": { "done": true, "claimCount": 5 }
                    }
                },
                "pulls": [],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();

        clear_flag(&root, "X", Some("evA")).unwrap();

        let result = fs::read_to_string(saved_dir(&root).join("clear_flag_result.txt")).unwrap();
        assert_eq!(result.trim(), "1");

        let doc_a: Value =
            serde_json::from_str(&fs::read_to_string(account_file_path(&root, acc_a)).unwrap())
                .unwrap();
        assert!(doc_a["metadata"]["specialEvents"].get("evA").is_none());
        assert_eq!(doc_a["metadata"]["specialEvents"]["evB"]["done"], json!(true));
        assert!(doc_a["metadata"].get("flags").is_none());

        let doc_b: Value =
            serde_json::from_str(&fs::read_to_string(account_file_path(&root, acc_b)).unwrap())
                .unwrap();
        assert_eq!(doc_b["metadata"]["specialEvents"]["evB"]["done"], json!(true));
        assert_eq!(doc_b["metadata"]["flags"]["X"]["value"], json!(1));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn parse_special_event_file_supports_permanent_empty_expiry() {
        let root = make_integrity_temp_root("perm_sevt");
        let events_dir = root.join("SpecialEvents").join("Events");
        fs::create_dir_all(&events_dir).unwrap();
        let path = events_dir.join("AdvancedMissions.sevt");
        fs::write(
            &path,
            "[TargetInfo]\r\nEventName=AdvancedMissions\r\nExpiryDate=\r\nExpiryTime=055959\r\nIsPermanent=1\r\nMasterGroupId=MI_GR_0002010_SENIOR_01\r\n",
        )
        .unwrap();

        let parsed = parse_special_event_file(&path).expect("permanent event must parse");
        assert_eq!(parsed.name, "AdvancedMissions");
        assert!(parsed.is_modern);
        assert!(parsed.is_permanent);
        assert_eq!(parsed.expiry_time, "055959");

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn balance_xmls_preserves_rich_metadata_even_when_legacy_metadata_json_exists() {
        let root = make_integrity_temp_root("balance_with_legacy_meta");
        let dev1 = "1111222233334444";
        let dev2 = "5555666677778888";

        write_account_document(
            &root,
            dev1,
            &json!({
                "deviceAccount": dev1,
                "metadata": {
                    "instance": "2",
                    "fileName": "250P_acc1.xml",
                    "accountName": "Alpha",
                    "friendCode": "1234567890123456",
                    "packCount": 250,
                    "shinedust": { "value": 90000, "lastUpdatedAt": "20261217120000" },
                    "flags": { "BT": { "value": 1, "setAt": "20261201000000" } }
                },
                "pulls": [{ "timestamp": "2026-12-10 10:00:00", "pack": "A1", "cards": ["PK_10_000010_00"] }],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();

        // Corrupt / unreadable second account must not be overwritten with blank metadata.
        let bad_path = account_file_path(&root, dev2);
        fs::write(&bad_path, vec![0u8; 64]).unwrap();

        let saved_1 = saved_dir(&root).join("1");
        fs::create_dir_all(&saved_1).unwrap();
        fs::write(
            saved_1.join("250P_acc1.xml"),
            format!(r#"<map><string name="deviceAccount">{dev1}</string></map>"#),
        )
        .unwrap();
        fs::write(
            saved_1.join("10P_acc2.xml"),
            format!(r#"<map><string name="deviceAccount">{dev2}</string></map>"#),
        )
        .unwrap();

        // Presence of legacy metadata.json previously wiped all per-account metadata.
        fs::write(legacy_metadata_path(&root), r#"{"accounts":{}}"#).unwrap();

        balance_xmls(&root, 2, shop_options()).unwrap();

        assert!(!legacy_metadata_path(&root).exists());
        let doc1: Value =
            serde_json::from_str(&fs::read_to_string(account_file_path(&root, dev1)).unwrap())
                .unwrap();
        assert_eq!(doc1["metadata"]["accountName"], json!("Alpha"));
        assert_eq!(doc1["metadata"]["shinedust"]["value"], json!(90000));
        assert_eq!(doc1["metadata"]["packCount"], json!(250));
        assert_eq!(fs::read(&bad_path).unwrap(), vec![0u8; 64]);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn inject_rewards_ocr_shinedust_without_s4t_and_claim_special_pack() {
        let mut options = ScheduleOptions {
            ocr_shinedust: true,
            s4t_enabled: false,
            ..shop_options()
        };
        options.delete_method = "Inject Rewards".to_owned();

        let missing_sd = json!({});
        assert!(eligible(&missing_sd, &options, &[]));

        let fresh = Local::now().format("%Y%m%d%H%M%S").to_string();
        let fresh_sd = json!({ "shinedust": { "lastUpdatedAt": fresh } });
        assert!(!eligible(&fresh_sd, &options, &[]));

        options.ocr_shinedust = false;
        options.claim_special_pack = true;
        assert!(eligible(&fresh_sd, &options, &[]));

        let after_reset = json!({ "lastSpecialPackPulled": fresh });
        assert!(!eligible(&after_reset, &options, &[]));

        let before_reset_ts = (last_special_pack_reset_utc(Utc::now()) - Duration::minutes(5))
            .with_timezone(&Local)
            .format("%Y%m%d%H%M%S")
            .to_string();
        let before_reset = json!({ "lastSpecialPackPulled": before_reset_ts });
        assert!(eligible(&before_reset, &options, &[]));
    }

    #[test]
    fn snapshot_accounts_does_not_overwrite_real_account_with_collection_doc() {
        let root = make_integrity_temp_root("snapshot_collection_isolation");
        let dev = "abcdef0123456789";

        write_account_document(
            &root,
            dev,
            &json!({
                "deviceAccount": dev,
                "metadata": { "accountName": "RealMain" },
                "pulls": [{ "timestamp": "2026-12-10 10:00:00", "pack": "A1", "cards": ["PK_10_000010_00"] }],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();

        fs::create_dir_all(collections_dir(&root)).unwrap();
        write_collection_document(
            &root,
            "main_coll",
            &json!({
                "collectionId": "main_coll",
                "displayName": "Main",
                "deviceAccount": dev,
                "metadata": {},
                "registeredCards": ["PK_10_000020_00"]
            }),
        )
        .unwrap();

        snapshot_accounts(&root).unwrap();

        let lookup = load_repair_archive_lookup(&root).unwrap();
        let archived = lookup.get(dev).expect("account should remain in archive");
        assert_eq!(archived["pulls"].as_array().unwrap().len(), 1);
        assert_eq!(archived["metadata"]["accountName"], json!("RealMain"));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn repair_accounts_from_snapshot_restores_nul_and_non_object_files() {
        let root = make_integrity_temp_root("repair_snapshot");
        let dev = "9988776655443322";
        write_account_document(
            &root,
            dev,
            &json!({
                "deviceAccount": dev,
                "metadata": { "packCount": 77 },
                "pulls": [{ "timestamp": "2026-12-10 10:00:00", "pack": "A1", "cards": ["PK_10_000010_00"] }],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();
        snapshot_accounts(&root).unwrap();

        let path = account_file_path(&root, dev);
        fs::write(&path, b"null").unwrap();
        assert!(is_account_json_corrupted(&path).unwrap());

        repair_accounts_from_snapshot(&root).unwrap();

        let restored: Value = serde_json::from_str(&fs::read_to_string(&path).unwrap()).unwrap();
        assert_eq!(restored["metadata"]["packCount"], json!(77));
        assert_eq!(restored["pulls"].as_array().unwrap().len(), 1);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn import_history_non_in_depth_imports_all_pulls_on_same_game_day() {
        let root = make_integrity_temp_root("import_history_same_day");
        let dev = "1212343456567878";
        let helper_dir = root.join("Helper");
        fs::create_dir_all(&helper_dir).unwrap();
        fs::write(
            cardmap_path(&root),
            r#"{"PK_10_000010_00":"A1","PK_10_000020_00":"A1","PK_10_000030_00":"B1"}"#,
        )
        .unwrap();

        let hist_path = root.join("hist.txt");
        fs::write(
            &hist_path,
            "1733824800|PK_10_000010_00\n1733824900|PK_10_000020_00\n1733825000|PK_10_000030_00\n",
        )
        .unwrap();

        import_history(&root, dev, &hist_path, false).unwrap();

        let doc: Value =
            serde_json::from_str(&fs::read_to_string(account_file_path(&root, dev)).unwrap())
                .unwrap();
        assert_eq!(doc["pulls"].as_array().unwrap().len(), 3);

        // Second run on the same existing game day should skip already-imported day.
        import_history(&root, dev, &hist_path, false).unwrap();
        let doc2: Value =
            serde_json::from_str(&fs::read_to_string(account_file_path(&root, dev)).unwrap())
                .unwrap();
        assert_eq!(doc2["pulls"].as_array().unwrap().len(), 3);

        // Missing input must error cleanly.
        assert!(import_history(&root, dev, &root.join("missing.txt"), false).is_err());

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn hoist_card_marks_from_metadata_moves_legacy_marks() {
        let mut doc = json!({
            "deviceAccount": "0011223344556677",
            "metadata": {
                "tradedCards": { "PK_10_000010_00": 1, "PK_10_000020_00": true }
            },
            "pulls": [{
                "timestamp": "2026-12-10 10:00:00",
                "pack": "A1",
                "cards": ["PK_10_000010_00", "PK_10_000020_00", "PK_10_000030_00", "PK_10_000040_00"]
            }],
            "registeredCards": ["PK_10_000010_00"],
            "tradedCards": { "PK_10_000030_00": 1 },
            "sharedCards": { "PK_10_000040_00": { "count": 1 } }
        });

        if let Some(obj) = doc.as_object_mut() {
            hoist_card_marks_from_metadata(obj);
        }
        assert!(doc["metadata"].get("tradedCards").is_none());
        assert_eq!(doc["tradedCards"]["PK_10_000010_00"], json!(1));
        assert_eq!(doc["tradedCards"]["PK_10_000020_00"], json!(true));
        assert_eq!(doc["tradedCards"]["PK_10_000030_00"], json!(1));
    }

    #[test]
    fn clear_flag_removes_compacted_flag_and_uses_locked_stem() {
        let root = make_integrity_temp_root("clear_compacted_flag");
        let dev = "4444555566667777";
        write_account_document(
            &root,
            dev,
            &json!({
                "deviceAccount": dev,
                "metadata": {
                    "flags": { "W": { "setAt": "20261201000000", "validUntil": "20261202000000" } }
                },
                "pulls": [],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();

        clear_flag(&root, "W", None).unwrap();
        let after: Value =
            serde_json::from_str(&fs::read_to_string(account_file_path(&root, dev)).unwrap())
                .unwrap();
        assert!(after["metadata"].get("flags").is_none());

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn deduct_shinedust_and_card_marks_payload_handlers() {
        let root = make_integrity_temp_root("shinedust_and_marks");
        let dev = "a1b2c3d4e5f60718";
        write_account_document(
            &root,
            dev,
            &json!({
                "deviceAccount": dev,
                "metadata": { "shinedust": { "value": 1000 } },
                "pulls": [],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();

        let bad_marks = set_account_card_marks_from_payload(
            &root,
            json!({ "deviceAccount": dev, "tradedCards": [1, 2, 3] }),
        );
        assert_eq!(bad_marks.status, 400);

        let d1 = deduct_account_shinedust_from_payload(
            &root,
            json!({ "deviceAccount": dev, "deduct": 250 }),
        );
        assert_eq!(d1.status, 200);
        assert_eq!(d1.payload["previous"], json!(1000));
        assert_eq!(d1.payload["value"], json!(750));
        assert_eq!(d1.payload["deducted"], json!(250));

        let c1 = deduct_account_shinedust_from_payload(
            &root,
            json!({ "deviceAccount": dev, "credit": 100 }),
        );
        assert_eq!(c1.status, 200);
        assert_eq!(c1.payload["value"], json!(850));
        assert_eq!(c1.payload["credited"], json!(100));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn bulk_ops_clear_solo_events_invalidate_and_export_pack_counts() {
        let root = env::temp_dir().join(format!("carddb_bulk_ops_{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        let dev = "dev_bulk_1";
        let path = account_file_path(&root, dev);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        write_account_document(
            &root,
            dev,
            &json!({
                "deviceAccount": dev,
                "metadata": {
                    "fileName": "1234567890123456.xml",
                    "packCount": 42,
                    "clearedSoloBattles": ["BTL_001", "BTL_002"],
                    "flags": { "X": { "value": 1, "validUntil": "20990101000000" } },
                    "specialEvents": {
                        "EvWait": { "claimCount": 1, "nextCheckAt": "20990101000000" },
                        "EvDone": { "claimCount": 1, "done": true }
                    }
                },
                "pulls": [],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();

        let out_tsv = root.join("pack_counts.tsv");
        export_pack_counts(&root, &out_tsv).unwrap();
        assert_eq!(
            fs::read_to_string(&out_tsv).unwrap().trim(),
            "1234567890123456.xml\t42"
        );

        clear_solo_battles(&root).unwrap();
        let d1: Value = serde_json::from_str(&fs::read_to_string(&path).unwrap()).unwrap();
        assert!(d1["metadata"].get("clearedSoloBattles").is_none());

        invalidate_event_wait(&root, "EvWait", false).unwrap();
        let d2: Value = serde_json::from_str(&fs::read_to_string(&path).unwrap()).unwrap();
        assert_ne!(
            d2["metadata"]["specialEvents"]["EvWait"]["nextCheckAt"].as_str(),
            Some("20990101000000")
        );
        assert_eq!(d2["metadata"]["flags"]["X"]["value"].as_i64(), Some(0));

        invalidate_event_wait(&root, "EvDone", true).unwrap();
        let d3: Value = serde_json::from_str(&fs::read_to_string(&path).unwrap()).unwrap();
        assert!(d3["metadata"]["specialEvents"]["EvDone"].get("done").is_none());

        clear_special_events(&root).unwrap();
        let d4: Value = serde_json::from_str(&fs::read_to_string(&path).unwrap()).unwrap();
        assert!(d4["metadata"].get("specialEvents").is_none());

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn snapshot_accounts_prunes_deleted_tombstones_and_preserves_corrupted_backup() {
        let root = make_integrity_temp_root("snapshot_prune_and_preserve");
        let dev_keep = "1111222233334444";
        let dev_delete = "5555666677778888";
        let dev_new = "9999000011112222";

        write_account_document(
            &root,
            dev_keep,
            &json!({
                "deviceAccount": dev_keep,
                "metadata": { "packCount": 77 },
                "pulls": [{ "timestamp": "2026-12-10 10:00:00", "pack": "A1", "cards": ["PK_10_000010_00"] }],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();
        write_account_document(
            &root,
            dev_delete,
            &json!({
                "deviceAccount": dev_delete,
                "metadata": { "packCount": 12 },
                "pulls": [],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();

        snapshot_accounts(&root).unwrap();
        let initial = load_repair_archive_lookup(&root).unwrap();
        assert_eq!(initial.len(), 2);

        // Delete dev_delete, corrupt dev_keep, add dev_new.
        fs::remove_file(account_file_path(&root, dev_delete)).unwrap();
        let keep_path = account_file_path(&root, dev_keep);
        fs::write(&keep_path, b"null").unwrap();
        write_account_document(
            &root,
            dev_new,
            &json!({
                "deviceAccount": dev_new,
                "metadata": { "packCount": 5 },
                "pulls": [],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            }),
        )
        .unwrap();

        snapshot_accounts(&root).unwrap();
        let updated = load_repair_archive_lookup(&root).unwrap();
        assert!(!updated.contains_key(dev_delete), "deleted account tombstone must be pruned");
        assert!(updated.contains_key(dev_new), "new account must be present");
        assert_eq!(
            updated.get(dev_keep).expect("corrupted account backup must be preserved")["metadata"]["packCount"],
            json!(77)
        );

        repair_accounts_from_snapshot(&root).unwrap();
        let restored: Value = serde_json::from_str(&fs::read_to_string(&keep_path).unwrap()).unwrap();
        assert_eq!(restored["metadata"]["packCount"], json!(77));
        assert_eq!(restored["pulls"].as_array().unwrap().len(), 1);

        let _ = fs::remove_dir_all(&root);
    }
}
