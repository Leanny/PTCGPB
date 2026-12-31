use anyhow::{Context, Result};
use chrono::{DateTime, Datelike, Duration, Local, NaiveDateTime, TimeZone, Utc};
use clap::{Parser, Subcommand};
use serde_json::{json, Map, Value};
use sha2::{Digest, Sha256};
use std::cmp::Reverse;
use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{ErrorKind, Write};
use std::path::{Path, PathBuf};
use std::process::Command as ProcessCommand;
use std::sync::atomic::{AtomicU64, Ordering};
use std::thread;
use std::time::{Duration as StdDuration, Instant, SystemTime, UNIX_EPOCH};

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
        #[arg(long)]
        solo_battles_config: Option<PathBuf>,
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
        #[arg(long)]
        solo_battles_config: Option<PathBuf>,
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
        #[arg(long, default_value_t = 8083)]
        legacy_port: u16,
        /// Background catch-up interval while carddb serve is running (full sync, no batch cap).
        #[arg(long, default_value_t = 30)]
        background_sync_interval_secs: u64,
    },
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
    }
    None
}

fn write_carddb_error(root: &Path, error_text: &str) {
    let _ = fs::create_dir_all(saved_dir(root));
    let _ = fs::write(saved_dir(root).join("carddb_error.txt"), error_text);
}

const CARDDB_LOG_MAX_BYTES: u64 = 5 * 1024 * 1024;

fn rotate_carddb_log_if_needed(path: &Path) {
    if let Ok(meta) = fs::metadata(path) {
        if meta.len() >= CARDDB_LOG_MAX_BYTES {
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
            solo_battles_config,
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
                solo_battles_config,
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
            solo_battles_config,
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
                solo_battles_config,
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
            ))
        }
        Command::SnapshotAccounts => snapshot_accounts(&cli.root),
        Command::RepairAccountsFromSnapshot => repair_accounts_from_snapshot(&cli.root),
    }
}

pub(crate) fn cards_dir(root: &Path) -> PathBuf {
    root.join("Accounts").join("Cards")
}

pub(crate) fn account_files_dir(root: &Path) -> PathBuf {
    cards_dir(root).join("accounts")
}

fn collections_dir(root: &Path) -> PathBuf {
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
    fs::write(&tmp, bytes)?;

    let mut last_err = None;
    for attempt in 0..10 {
        match fs::rename(&tmp, path) {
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
                let _ = fs::remove_file(&tmp);
                return Err(err)
                    .with_context(|| format!("Could not move {:?} to {:?}", tmp, path));
            }
        }
    }
    let _ = fs::remove_file(&tmp);
    Err(last_err.unwrap())
        .with_context(|| format!("Could not move {:?} to {:?}", tmp, path))
}

/// Exclusive per-account lock backed by an OS file lock (LockFileEx / flock).
/// The OS releases it when the handle closes, including when the process
/// crashes or is killed, so there is no stale-lock cleanup. The lock file
/// itself is never deleted: deleting it would let a later opener lock a
/// different inode/file than a current holder.
struct AccountFileLock {
    _file: fs::File,
}

fn acquire_account_lock(root: &Path, device_account: &str) -> Result<AccountFileLock> {
    let locks_dir = account_files_dir(root).join(".locks");
    fs::create_dir_all(&locks_dir)?;
    let lock_path = locks_dir.join(format!("{}.lock", safe_file_name(device_account)));
    let deadline = Instant::now() + StdDuration::from_secs(10);

    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .open(&lock_path)
        .with_context(|| format!("Could not open lock {:?}", lock_path))?;

    loop {
        match file.try_lock() {
            Ok(()) => return Ok(AccountFileLock { _file: file }),
            Err(fs::TryLockError::WouldBlock) => {
                if Instant::now() >= deadline {
                    anyhow::bail!(
                        "Timed out waiting for account lock {:?} for '{}'",
                        lock_path,
                        device_account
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

fn seed_repair_archive_lookup(
    root: &Path,
    lookup: &mut HashMap<String, Value>,
) -> Result<usize> {
    let mut seeded = 0usize;

    for source in [legacy_repair_snapshot_path(root)] {
        if !source.exists() {
            continue;
        }

        let payload: Value = match serde_json::from_slice(
            &fs::read(&source).with_context(|| format!("Could not read {:?}", source))?,
        ) {
            Ok(payload) => payload,
            Err(err) => {
                append_carddb_log(
                    root,
                    &format!("seed_repair_archive skipped {:?}: {err:#}", source),
                );
                continue;
            }
        };
        let Some(accounts) = payload.get("accounts").and_then(Value::as_array) else {
            continue;
        };

        for account in accounts {
            let key = account
                .get("deviceAccount")
                .and_then(Value::as_str)
                .filter(|value| !value.trim().is_empty())
                .map(str::to_owned);
            let Some(key) = key else {
                continue;
            };
            if lookup.insert(key, account.clone()).is_none() {
                seeded += 1;
            }
        }
    }

    Ok(seeded)
}

fn merge_repair_archive_from_payload(root: &Path, payload: &Value, signature: &str) -> Result<()> {
    let (_, meta_path) = repair_archive_files(root);
    if meta_path.exists() {
        if let Ok(text) = fs::read_to_string(&meta_path) {
            if let Ok(old_meta) = serde_json::from_str::<Value>(&text) {
                if old_meta.get("signature").and_then(Value::as_str) == Some(signature) {
                    append_carddb_log(
                        root,
                        "merge_repair_archive skipped; signature unchanged",
                    );
                    return Ok(());
                }
            }
        }
    }

    let accounts = payload
        .get("accounts")
        .and_then(Value::as_array)
        .context("Dashboard payload is missing accounts[]")?;

    let mut lookup = load_repair_archive_lookup(root)?;
    let seeded = if lookup.is_empty() {
        seed_repair_archive_lookup(root, &mut lookup)?
    } else {
        0
    };

    let mut updated = 0usize;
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
        updated += 1;
    }

    let mut archive_accounts: Vec<Value> = lookup.into_values().collect();
    archive_accounts.sort_by(|left, right| {
        let left_key = left
            .get("deviceAccount")
            .and_then(Value::as_str)
            .unwrap_or("");
        let right_key = right
            .get("deviceAccount")
            .and_then(Value::as_str)
            .unwrap_or("");
        left_key.cmp(right_key)
    });

    let account_count = archive_accounts.len();
    let archive_payload = json!({
        "ok": true,
        "source": "repair-archive",
        "accountCount": account_count,
        "accounts": archive_accounts,
    });
    let meta_payload = {
        let mut meta_payload = json!({
            "signature": signature,
            "accountCount": account_count,
            "updatedFromSnapshot": updated,
            "seededFromBootstrap": seeded,
            "generatedAt": Utc::now().to_rfc3339(),
            "generator": "carddb",
        });
        let old_meta = read_repair_archive_meta(root).unwrap_or_else(|_| json!({}));
        for key in ["lastRepairSignature", "lastRepairCorrupted", "lastRepairAt"] {
            if let Some(value) = old_meta.get(key) {
                meta_payload[key] = value.clone();
            }
        }
        meta_payload
    };

    let (output, meta_path) = repair_archive_files(root);
    if let Some(parent) = output.parent() {
        fs::create_dir_all(parent)?;
    }
    write_file_atomic(&output, &serde_json::to_vec(&archive_payload)?)?;
    write_file_atomic(&meta_path, &serde_json::to_vec(&meta_payload)?)?;

    append_carddb_log(
        root,
        &format!(
            "merge_repair_archive wrote {account_count} accounts (updated={updated}, seeded={seeded}) to {:?}",
            output
        ),
    );
    Ok(())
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

fn snapshot_accounts(root: &Path) -> Result<()> {
    remove_legacy_accounts_data_cache(root);
    let (signature, source_count, source_bytes) =
        dashboard_index::compute_dashboard_manifest_signature(root)?;
    let (archive_path, _) = repair_archive_files(root);
    if archive_path.exists() {
        if let Ok(old_meta) = read_repair_archive_meta(root) {
            if old_meta.get("signature").and_then(Value::as_str) == Some(signature.as_str()) {
                append_carddb_log(
                    root,
                    "snapshot_accounts skipped; signature unchanged",
                );
                return Ok(());
            }
        }
    }
    let paths = gather_dashboard_paths(root)?;
    let (payload, _meta_payload) =
        build_dashboard_payload(&paths, &signature, source_count, source_bytes)?;
    let account_count = payload
        .get("accountCount")
        .and_then(Value::as_u64)
        .unwrap_or(0);
    let skipped_count = payload
        .get("skippedCount")
        .and_then(Value::as_u64)
        .unwrap_or(0);

    merge_repair_archive_from_payload(root, &payload, &signature)?;

    append_carddb_log(
        root,
        &format!(
            "snapshot_accounts updated repair archive with {account_count} accounts ({skipped_count} skipped)",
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

    let text = std::str::from_utf8(&bytes).unwrap_or("");
    Ok(serde_json::from_str::<Value>(text.trim_start_matches('\u{feff}')).is_err())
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
        if !is_account_json_corrupted(&path)? {
            continue;
        }

        corrupted += 1;
        let device_account = account_key_from_file(&path).unwrap_or_default();
        if device_account.is_empty() {
            failed += 1;
            append_carddb_log(
                root,
                &format!("repair_accounts_from_snapshot skipped corrupt file without key: {:?}", path),
            );
            continue;
        }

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

        write_account_document(root, &device_account, snapshot_doc)?;
        if let Err(err) = format_account(root, &device_account) {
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
    write_repair_scan_state(root, &signature, corrupted)?;
    println!("{summary}");
    Ok(())
}

pub(crate) fn load_dashboard_account_document(path: &Path, file_name: &str) -> Result<Value> {
    let text = fs::read_to_string(path).with_context(|| format!("Could not read {:?}", path))?;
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

fn card_marks_object_is_empty(value: &Value) -> bool {
    value
        .as_object()
        .map(Map::is_empty)
        .unwrap_or(true)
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
        let root_empty = obj
            .get(key)
            .map(card_marks_object_is_empty)
            .unwrap_or(true);
        if root_empty && !card_marks_object_is_empty(&legacy) {
            obj.insert(key.to_owned(), legacy);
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

fn is_valid_device_account(value: &str) -> bool {
    value.len() == 16 && value.chars().all(|c| c.is_ascii_hexdigit())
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
        let traded = payload.get("tradedCards").cloned().unwrap_or_else(|| json!({}));
        traded_count = count_json_object_entries(&traded);
        doc["tradedCards"] = traded;
    }
    if has_shared {
        let shared = payload.get("sharedCards").cloned().unwrap_or_else(|| json!({}));
        shared_count = count_json_object_entries(&shared);
        doc["sharedCards"] = shared;
    }

    if let Err(err) = write_account_document(root, &device_account, &doc) {
        return fail(500, &format!("Failed to write account JSON: {err:#}"));
    }
    if let Err(err) = format_account_unlocked(root, &device_account) {
        eprintln!("format_account after card marks failed: {err:#}");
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
    solo_battles_config: Option<PathBuf>,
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

const EXPECTED_BATTLE_CATALOG_VERSION: i64 = 4;

fn read_text_auto_utf16(path: &Path) -> Option<String> {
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
    Some(content.trim_start_matches('\u{feff}').to_owned())
}

struct SoloBattlesConfig {
    enable_step_up: bool,
    enable_random: bool,
    enable_event: bool,
    farm_random_tasks: bool,
    require_bt: bool,
    strategy: HashMap<String, String>,
    overrides: HashMap<String, String>,
}

impl SoloBattlesConfig {
    fn defaults() -> Self {
        let mut strategy = HashMap::new();
        for (k, v) in [
            ("stepup_1", "auto"),
            ("stepup_2", "auto"),
            ("stepup_3", "fast"),
            ("stepup_4", "fast"),
            ("random_1", "auto"),
            ("random_2", "auto"),
            ("random_3", "fast"),
            ("random_4", "fast"),
            ("event_1", "auto"),
            ("event_2", "auto"),
            ("event_3", "fast"),
            ("event_4", "fast"),
        ] {
            strategy.insert(k.to_owned(), v.to_owned());
        }
        Self {
            enable_step_up: true,
            enable_random: true,
            enable_event: false,
            farm_random_tasks: false,
            require_bt: true,
            strategy,
            overrides: HashMap::new(),
        }
    }

    fn normalize_method(val: &str) -> Option<String> {
        let lower = val.trim().to_ascii_lowercase();
        match lower.as_str() {
            "auto" | "fast" | "skip" | "inherit" => Some(lower),
            _ => None,
        }
    }

    fn load(root: &Path, override_path: Option<&Path>) -> Self {
        let mut cfg = Self::defaults();
        let path = match override_path {
            Some(p) => p.to_path_buf(),
            None => {
                let primary = root.join("Config").join("BattleManager.ini");
                if primary.exists() {
                    primary
                } else {
                    root.join("BattleManager.ini")
                }
            }
        };
        let Some(content) = read_text_auto_utf16(&path) else {
            return cfg;
        };

        let mut section = String::new();
        for raw_line in content.lines() {
            let line = raw_line.trim().trim_start_matches('\u{feff}');
            if line.is_empty() || line.starts_with(';') {
                continue;
            }
            if line.starts_with('[') && line.ends_with(']') {
                section = line[1..line.len() - 1].trim().to_ascii_lowercase();
                continue;
            }
            let Some((raw_key, raw_val)) = line.split_once('=') else {
                continue;
            };
            let key = raw_key.trim();
            let val = raw_val.trim();
            match section.as_str() {
                "general" => {
                    let flag = val.parse::<i64>().is_ok_and(|v| v != 0);
                    if key.eq_ignore_ascii_case("EnableStepUp") {
                        cfg.enable_step_up = flag;
                    } else if key.eq_ignore_ascii_case("EnableRandom") {
                        cfg.enable_random = flag;
                    } else if key.eq_ignore_ascii_case("EnableEvent") {
                        cfg.enable_event = flag;
                    } else if key.eq_ignore_ascii_case("FarmRandomTasks") {
                        cfg.farm_random_tasks = flag;
                    }
                }
                "difficultystrategy" => {
                    if let Some(method) = Self::normalize_method(val) {
                        cfg.strategy.insert(key.to_ascii_lowercase(), method);
                    }
                }
                "battleoverrides" => {
                    if !key.is_empty() {
                        if let Some(method) = Self::normalize_method(val) {
                            if matches!(method.as_str(), "auto" | "fast" | "skip") {
                                cfg.overrides.insert(key.to_ascii_lowercase(), method);
                            }
                        }
                    }
                }
                _ => {}
            }
        }
        cfg
    }

    fn category_enabled(&self, kind: &str) -> bool {
        match kind {
            "stepup" => self.enable_step_up,
            "random" => self.enable_random,
            "event" => self.enable_event,
            _ => false,
        }
    }

    fn effective_method(&self, bid_lower: &str, kind: &str, difficulty: i64) -> &str {
        if !self.category_enabled(kind) {
            return "skip";
        }
        if let Some(ov) = self.overrides.get(bid_lower) {
            if ov != "inherit" {
                return ov.as_str();
            }
        }
        let prefix = match kind {
            "random" => "random",
            "event" => "event",
            _ => "stepup",
        };
        let diff = difficulty.clamp(1, 4);
        let key = format!("{prefix}_{diff}");
        self.strategy
            .get(&key)
            .map(String::as_str)
            .unwrap_or("skip")
    }
}

struct SoloBattleTarget {
    bid_lower: String,
    kind: String,
    open_conditions_lower: Vec<String>,
    has_hourglass_tasks: bool,
}

struct SoloBattlesContext {
    cfg: SoloBattlesConfig,
    catalog_ok: bool,
    all_expired: bool,
    needs_upgrade: bool,
    by_id: HashSet<String>,
    expired_ids: HashSet<String>,
    targets: Vec<SoloBattleTarget>,
}

impl SoloBattlesContext {
    fn load(root: &Path, config_override: Option<&Path>) -> Self {
        let now_utc = Utc::now().format("%Y%m%d%H%M%S").to_string();
        Self::load_at(root, config_override, &now_utc)
    }

    fn load_at(root: &Path, config_override: Option<&Path>, now_utc: &str) -> Self {
        let cfg = SoloBattlesConfig::load(root, config_override);
        let mut ctx = Self {
            cfg,
            catalog_ok: false,
            all_expired: false,
            needs_upgrade: false,
            by_id: HashSet::new(),
            expired_ids: HashSet::new(),
            targets: Vec::new(),
        };

        let cat_path = root.join("Helper").join("battles_locale.json");
        let Some(text) = read_text_auto_utf16(&cat_path) else {
            return ctx;
        };
        let Ok(val) = serde_json::from_str::<Value>(&text) else {
            return ctx;
        };
        if !val.is_object() {
            return ctx;
        }

        ctx.catalog_ok = true;
        let version = val.get("version").and_then(Value::as_i64).unwrap_or(0);
        ctx.needs_upgrade = version < EXPECTED_BATTLE_CATALOG_VERSION;

        let mut has_any_groups = false;
        let mut active_groups = 0usize;
        let mut upcoming_groups = 0usize;

        for (section_key, default_kind) in [
            ("stepUpGroups", "stepup"),
            ("randomGroups", "random"),
            ("eventGroups", "event"),
        ] {
            let Some(groups) = val.get(section_key).and_then(Value::as_array) else {
                continue;
            };
            for group in groups {
                let Some(battles) = group.get("battles").and_then(Value::as_array) else {
                    continue;
                };
                if battles.is_empty() {
                    continue;
                }
                has_any_groups = true;

                let mut close_ts = group
                    .get("closeAt")
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .trim()
                    .to_owned();
                if close_ts.len() < 14 {
                    let exp_date = group
                        .get("expiryDate")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .trim();
                    if exp_date.len() >= 8 {
                        let exp_time = group
                            .get("expiryTime")
                            .and_then(Value::as_str)
                            .unwrap_or("")
                            .trim();
                        let time_part = if exp_time.len() >= 6 {
                            &exp_time[..6]
                        } else {
                            "235959"
                        };
                        close_ts = format!("{}{}", &exp_date[..8], time_part);
                    }
                }
                let is_expired = !close_ts.is_empty() && now_utc >= close_ts.as_str();

                let open_digits: String = group
                    .get("openAt")
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .chars()
                    .filter(|c| c.is_ascii_digit())
                    .collect();
                let is_not_yet_open = open_digits.len() >= 14 && now_utc < &open_digits[..14];

                if is_expired {
                    // expired
                } else if is_not_yet_open {
                    upcoming_groups += 1;
                } else {
                    active_groups += 1;
                }

                let group_kind = group
                    .get("kind")
                    .and_then(Value::as_str)
                    .map(|s| s.trim().to_ascii_lowercase())
                    .filter(|s| !s.is_empty())
                    .unwrap_or_else(|| default_kind.to_owned());

                for b in battles {
                    let bid = b
                        .get("battleId")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .trim();
                    if bid.is_empty() {
                        continue;
                    }
                    let bid_lower = bid.to_ascii_lowercase();
                    ctx.by_id.insert(bid_lower.clone());
                    if is_expired {
                        ctx.expired_ids.insert(bid_lower.clone());
                    }
                    if is_expired || is_not_yet_open {
                        continue;
                    }

                    let kind = b
                        .get("kind")
                        .and_then(Value::as_str)
                        .map(|s| s.trim().to_ascii_lowercase())
                        .filter(|s| !s.is_empty())
                        .unwrap_or_else(|| group_kind.clone());
                    let difficulty = b
                        .get("difficulty")
                        .and_then(|v| v.as_i64().or_else(|| v.as_f64().map(|f| f as i64)))
                        .filter(|&d| d >= 1)
                        .unwrap_or(1)
                        .clamp(1, 4);

                    if ctx.cfg.effective_method(&bid_lower, &kind, difficulty) == "skip" {
                        continue;
                    }

                    let open_conditions_lower = b
                        .get("openConditions")
                        .and_then(Value::as_array)
                        .map(|arr| {
                            arr.iter()
                                .filter_map(Value::as_str)
                                .map(|s| s.trim().to_ascii_lowercase())
                                .filter(|s| !s.is_empty())
                                .collect()
                        })
                        .unwrap_or_default();
                    let has_hourglass_tasks = b
                        .get("hourglassTasks")
                        .and_then(Value::as_array)
                        .is_some_and(|arr| !arr.is_empty());

                    ctx.targets.push(SoloBattleTarget {
                        bid_lower,
                        kind,
                        open_conditions_lower,
                        has_hourglass_tasks,
                    });
                }
            }
        }

        ctx.all_expired = has_any_groups && active_groups == 0 && upcoming_groups == 0;
        ctx
    }
}

fn solo_battles_eligible(account: &Value, ctx: &SoloBattlesContext) -> bool {
    if ctx.cfg.require_bt && !flag_value(account, "BT") {
        return false;
    }
    if !ctx.catalog_ok || ctx.all_expired {
        return true;
    }
    if ctx.cfg.farm_random_tasks && ctx.cfg.enable_random && ctx.needs_upgrade {
        return true;
    }
    if ctx.targets.is_empty() {
        return false;
    }

    let mut cleared_set = HashSet::new();
    if let Some(arr) = account.get("clearedSoloBattles").and_then(Value::as_array) {
        for item in arr {
            if let Some(bid) = item.as_str() {
                let trimmed = bid.trim().to_ascii_lowercase();
                if !trimmed.is_empty() {
                    cleared_set.insert(trimmed);
                }
            }
        }
    }

    let reachable = cleared_set.clone();
    let mut changed = true;
    while changed {
        changed = false;
        for t in &ctx.targets {
            if t.kind == "event" {
                continue;
            }
            if cleared_set.contains(&t.bid_lower) {
                if ctx.cfg.farm_random_tasks
                    && t.kind == "random"
                    && t.has_hourglass_tasks
                    && !cleared_set.contains(&format!("{}#tasks", t.bid_lower))
                {
                    return true;
                }
                continue;
            }
            if reachable.contains(&t.bid_lower) {
                continue;
            }
            let prereqs_ok = t.open_conditions_lower.iter().all(|req| {
                !(ctx.by_id.contains(req)
                    && !ctx.expired_ids.contains(req)
                    && !reachable.contains(req))
            });
            if prereqs_ok {
                return true;
            }
        }
    }
    false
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

fn eligible_with_context(
    account: &Value,
    options: &ScheduleOptions,
    active_events: &[ActiveSpecialEvent],
    solo_ctx: Option<&SoloBattlesContext>,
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
        "Solo Battles" => solo_ctx.map_or_else(
            || flag_value(account, "BT"),
            |ctx| solo_battles_eligible(account, ctx),
        ),
        "Inject Rewards" => inject_rewards_eligible(account, options, active_events),
        "Inject 13P+" | "Inject Wonderpick 96P+" => inject_pack_eligible(account, options),
        _ => true,
    }
}

fn eligible(
    account: &Value,
    options: &ScheduleOptions,
    active_events: &[ActiveSpecialEvent],
) -> bool {
    eligible_with_context(account, options, active_events, None)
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
    let solo_ctx = (options.delete_method == "Solo Battles")
        .then(|| SoloBattlesContext::load(root, options.solo_battles_config.as_deref()));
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
            && options.delete_method != "Solo Battles"
            && used_account_matches(&used_state.used, &file_name, &device_account)
        {
            continue;
        }

        let fallback = new_account(&options.instance, &file_name, &path);
        let metadata_account = metadata_for_xml(&lookup, &file_name, &device_account);
        let account = metadata_account.unwrap_or(&fallback);
        if !eligible_with_context(account, &options, &active_events, solo_ctx.as_ref()) {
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
    let solo_ctx = (options.delete_method == "Solo Battles")
        .then(|| SoloBattlesContext::load(root, options.solo_battles_config.as_deref()));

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
                && options.delete_method != "Solo Battles"
                && used_account_matches(&used_state.used, &file_name, &device_account)
            {
                continue;
            }

            let fallback = new_account(&instance_name, &file_name, &path);
            let metadata_account = metadata_for_xml(&lookup, &file_name, &device_account);
            let account = metadata_account.unwrap_or(&fallback);
            if !eligible_with_context(account, options, &active_events, solo_ctx.as_ref()) {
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
    let staging_dir = tmp_dir.join(format!("balance_{}", Local::now().format("%Y%m%d%H%M%S")));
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
    let mut store = if account_files_exist(root) && !legacy_metadata_path(root).exists() {
        append_carddb_log(root, "balance_xmls loading per-account metadata files");
        load_account_files_for_xmls(root, &xmls)
            .context("Failed while loading account metadata for XMLs")?
    } else {
        append_carddb_log(root, "balance_xmls ensuring account metadata");
        ensure_metadata(root).context("Failed while ensuring account metadata")?
    };
    let pack_counts = pack_counts_by_file(&store);
    let solo_ctx = (options.delete_method == "Solo Battles")
        .then(|| SoloBattlesContext::load(root, options.solo_battles_config.as_deref()));
    write_balance_progress(root, 35, "Resolving duplicate XML filenames")?;
    let mut files: Vec<_> = {
        let accounts_opt = store.get("accounts").and_then(Value::as_object);
        let by_file: HashMap<String, &Value> = accounts_opt
            .map(|accounts| {
                accounts
                    .values()
                    .filter_map(|acc| {
                        let name = field_str(acc, "fileName");
                        if name.is_empty() {
                            None
                        } else {
                            Some((name.to_owned(), acc))
                        }
                    })
                    .collect()
            })
            .unwrap_or_default();
        unique_balance_file_names(xmls)
            .into_iter()
            .map(|(original_file_name, file_name, path)| {
                let pack_count = pack_counts
                    .get(&original_file_name)
                    .copied()
                    .unwrap_or_else(|| extract_pack_count(&original_file_name));
                let bucket = match solo_ctx.as_ref() {
                    Some(ctx) => {
                        let device_account = extract_device_account_from_xml(&path);
                        let account = accounts_opt
                            .and_then(|accounts| {
                                if device_account.is_empty() {
                                    None
                                } else {
                                    accounts.get(&device_account)
                                }
                            })
                            .or_else(|| by_file.get(&original_file_name).copied())
                            .or_else(|| by_file.get(&file_name).copied());
                        let is_elig = account.map_or_else(
                            || solo_battles_eligible(&json!({}), ctx),
                            |acc| solo_battles_eligible(acc, ctx),
                        );
                        if is_elig {
                            0u8
                        } else {
                            1u8
                        }
                    }
                    None => 0u8,
                };
                (bucket, Reverse(pack_count), file_name, path)
            })
            .collect()
    };
    files.sort_by_key(|(bucket, pack_count, file_name, _)| (*bucket, *pack_count, file_name.clone()));

    write_balance_progress(root, 50, "Distributing XML files")?;
    let total_files = files.len().max(1);
    let mut instance = 1usize;
    for (index, (_bucket, _pack_count, file_name, path)) in files.into_iter().enumerate() {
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
    write_account_files_from_store(root, &store)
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
    let store = ensure_metadata(root)?;
    let mut out = json!({ "accounts": {} });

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
                    let active = flags
                        .get(flag)
                        .and_then(|value| value.get("value"))
                        .map(|value| {
                            value.as_bool().unwrap_or(false) || value.as_i64().unwrap_or(0) != 0
                        })
                        .unwrap_or(false);

                    if active {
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
                let device_account = doc
                    .get("deviceAccount")
                    .and_then(Value::as_str)
                    .unwrap_or(&fallback)
                    .to_owned();
                write_account_document(root, &device_account, &doc)?;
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
    fs::write(
        saved_dir(root).join("clear_flag_result.txt"),
        format!("{changed}\n"),
    )?;
    write_clear_flag_progress(root, 100, "Reset complete")?;
    println!("{changed}");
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
                let device_account = doc
                    .get("deviceAccount")
                    .and_then(Value::as_str)
                    .unwrap_or(&fallback)
                    .to_owned();
                write_account_document(root, &device_account, &doc)?;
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
    fs::write(
        saved_dir(root).join("clear_flag_result.txt"),
        format!("{changed}\n"),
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

fn cardmap_path(root: &Path) -> PathBuf {
    root.join("Helper").join("cardmap.json")
}

const CARDMAP_URL: &str = "https://leanny.github.io/pocket_tcg_resources/data/cardmap.json";
const CARDMAP_REFRESH_AFTER: StdDuration = StdDuration::from_secs(60 * 60);

struct CardmapDownloadLock {
    path: PathBuf,
}

impl Drop for CardmapDownloadLock {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
    }
}

fn acquire_cardmap_download_lock(path: &Path) -> Result<CardmapDownloadLock> {
    let lock_path = path.with_extension("json.download.lock");
    let started = Instant::now();
    loop {
        match OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&lock_path)
        {
            Ok(mut file) => {
                let _ = writeln!(file, "pid={}", std::process::id());
                return Ok(CardmapDownloadLock { path: lock_path });
            }
            Err(err) if err.kind() == ErrorKind::AlreadyExists => {
                if started.elapsed() >= StdDuration::from_secs(60) {
                    fs::remove_file(&lock_path).ok();
                    continue;
                }
                thread::sleep(StdDuration::from_millis(250));
            }
            Err(err) => {
                return Err(err).with_context(|| format!("Could not create {:?}", lock_path))
            }
        }
    }
}

fn cardmap_is_fresh(path: &Path) -> bool {
    fs::metadata(path)
        .and_then(|meta| meta.modified())
        .ok()
        .and_then(|modified| SystemTime::now().duration_since(modified).ok())
        .is_some_and(|age| age < CARDMAP_REFRESH_AFTER)
}

fn download_cardmap(root: &Path, path: &Path, force: bool) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }

    let _lock = acquire_cardmap_download_lock(path)?;
    if !force && path.exists() && fs::metadata(path)?.len() > 0 {
        return Ok(());
    }

    if force {
        fs::remove_file(path).ok();
    }

    let script = format!(
        "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest -Uri '{}' -OutFile '{}'",
        CARDMAP_URL,
        path.to_string_lossy().replace('\'', "''")
    );
    let status = ProcessCommand::new("powershell")
        .args([
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-Command",
            &script,
        ])
        .status()
        .with_context(|| format!("Could not download cardmap.json to {:?}", path))?;

    if !status.success() || !path.exists() || fs::metadata(&path)?.len() == 0 {
        anyhow::bail!("Could not download cardmap.json from {}", CARDMAP_URL);
    }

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

    let _lock = acquire_account_lock(root, device_account)?;
    let account_path = account_file_path(root, device_account);
    let mut doc = load_account_document(root, &account_path, device_account)?;
    if !doc["pulls"].is_array() {
        doc["pulls"] = json!([]);
    }
    let mut existing_history_days = pull_history_day_keys(&doc);
    let mut remaining_existing_cards = in_depth.then(|| pull_history_card_counts(&doc));
    if input.exists() {
        let text = fs::read_to_string(input)
            .with_context(|| format!("Could not read history file {:?}", input))?;
        let cardmap = load_cardmap_for_cards(root, &card_ids_from_history(&text))?;
        for line in text.lines() {
            if let Some((timestamp, pulls)) = history_pulls_from_line(line, &cardmap) {
                let history_day = history_day_key(timestamp);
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
                existing_history_days.insert(history_day);
            }
        }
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
    if name.is_some() && collection_path.exists() {
        anyhow::bail!(
            "A collection file already exists: {}",
            collection_path.display()
        );
    }

    let mut doc = load_collection_document(&collection_path, &collection_key, &display_name)?;
    let mut card_ids: HashSet<String> = HashSet::new();

    if input.exists() {
        let text = fs::read_to_string(input)
            .with_context(|| format!("Could not read registry history file {:?}", input))?;
        for line in text.lines() {
            for card in registered_cards_from_history_line(line) {
                card_ids.insert(card);
            }
        }
    }

    let mut registered_cards: Vec<String> = card_ids.into_iter().collect();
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
                solo_battles_config: None,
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
            solo_battles_config: None,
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
            solo_battles_config: None,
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
            solo_battles_config: None,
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
            solo_battles_config: None,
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
            solo_battles_config: None,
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
            solo_battles_config: None,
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
            solo_battles_config: None,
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

    fn write_utf16_le_file(path: &Path, text: &str) {
        let mut bytes = vec![0xFFu8, 0xFEu8];
        for unit in text.encode_utf16() {
            bytes.extend_from_slice(&unit.to_le_bytes());
        }
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).unwrap();
        }
        fs::write(path, bytes).unwrap();
    }

    fn sample_solo_catalog(version: i64, close_at: &str) -> Value {
        json!({
            "version": version,
            "stepUpGroups": [{
                "groupId": "GRP_SU",
                "kind": "stepup",
                "openAt": "20261201060000",
                "closeAt": close_at,
                "battles": [
                    { "battleId": "SU_01", "kind": "stepup", "difficulty": 1, "openConditions": [] },
                    { "battleId": "SU_02", "kind": "stepup", "difficulty": 2, "openConditions": ["SU_01"] },
                    { "battleId": "SU_03", "kind": "stepup", "difficulty": 4, "openConditions": ["SU_02"] }
                ]
            }],
            "randomGroups": [{
                "groupId": "GRP_RND",
                "kind": "random",
                "openAt": "20261201060000",
                "closeAt": close_at,
                "battles": [
                    {
                        "battleId": "RND_01",
                        "kind": "random",
                        "difficulty": 1,
                        "openConditions": [],
                        "hourglassTasks": [{ "packHourglass": 2 }]
                    }
                ]
            }],
            "eventGroups": [{
                "groupId": "GRP_EV_OLD",
                "kind": "event",
                "openAt": "20200101000000",
                "closeAt": "20200201000000",
                "battles": [
                    { "battleId": "EV_OLD", "kind": "event", "difficulty": 1, "openConditions": [] }
                ]
            }, {
                "groupId": "GRP_EV_FUTURE",
                "kind": "event",
                "openAt": "20900101000000",
                "closeAt": "20991231055959",
                "battles": [
                    { "battleId": "EV_FUTURE", "kind": "event", "difficulty": 1, "openConditions": [] }
                ]
            }, {
                "groupId": "GRP_EV_ACTIVE",
                "kind": "event",
                "openAt": "20261201060000",
                "closeAt": close_at,
                "battles": [
                    { "battleId": "EV_01", "kind": "event", "difficulty": 1, "openConditions": [] }
                ]
            }]
        })
    }

    #[test]
    fn solo_battles_eligibility_matches_battle_manager_rules() {
        let root = env::temp_dir().join(format!(
            "carddb_solo_elig_{}_{}",
            std::process::id(),
            Utc::now().timestamp_nanos_opt().unwrap_or_default()
        ));
        fs::create_dir_all(root.join("Helper")).unwrap();
        fs::create_dir_all(root.join("Config")).unwrap();

        let ini = "[General]\r\nEnableStepUp=1\r\nEnableRandom=1\r\nEnableEvent=1\r\nFarmRandomTasks=0\r\n\
                   [DifficultyStrategy]\r\nStepUp_1=skip\r\nStepUp_2=auto\r\nStepUp_4=fast\r\nRandom_1=auto\r\nEvent_1=auto\r\n\
                   [BattleOverrides]\r\nSU_03=auto\r\n";
        write_utf16_le_file(&root.join("Config").join("BattleManager.ini"), ini);
        fs::write(
            root.join("Helper").join("battles_locale.json"),
            serde_json::to_string(&sample_solo_catalog(4, "20991231055959")).unwrap(),
        )
        .unwrap();

        let ctx = SoloBattlesContext::load_at(&root, None, "20261215120000");
        assert!(ctx.catalog_ok && !ctx.all_expired && !ctx.needs_upgrade);

        let no_bt = json!({ "flags": { "BT": { "value": 0 } }, "clearedSoloBattles": [] });
        assert!(!solo_battles_eligible(&no_bt, &ctx));

        let blocked = json!({ "flags": { "BT": { "value": 1 } }, "clearedSoloBattles": ["RND_01"] });
        assert!(!solo_battles_eligible(&blocked, &ctx));

        let can_reach = json!({ "flags": { "BT": { "value": 1 } }, "clearedSoloBattles": ["RND_01", "SU_01"] });
        assert!(solo_battles_eligible(&can_reach, &ctx));

        let all_done = json!({
            "flags": { "BT": { "value": 1 } },
            "clearedSoloBattles": ["RND_01", "SU_01", "SU_02", "SU_03"]
        });
        assert!(!solo_battles_eligible(&all_done, &ctx));

        // Upcoming event battle is ignored even with EnableEvent=1; expired catalog falls back to eligible
        let expired_ctx = SoloBattlesContext::load_at(&root, None, "21000101000000");
        assert!(expired_ctx.all_expired);
        assert!(solo_battles_eligible(&all_done, &expired_ctx));

        // farmRandomTasks=1 checks #tasks suffix and version < 4 upgrade trigger
        let ini_tasks = "[General]\r\nEnableStepUp=1\r\nEnableRandom=1\r\nEnableEvent=0\r\nFarmRandomTasks=1\r\n";
        write_utf16_le_file(&root.join("Config").join("BattleManager.ini"), ini_tasks);
        let ctx_tasks = SoloBattlesContext::load_at(&root, None, "20261215120000");
        assert!(solo_battles_eligible(&all_done, &ctx_tasks));

        let all_done_tasks = json!({
            "flags": { "BT": { "value": 1 } },
            "clearedSoloBattles": ["RND_01", "RND_01#tasks", "SU_01", "SU_02", "SU_03"]
        });
        assert!(!solo_battles_eligible(&all_done_tasks, &ctx_tasks));

        fs::write(
            root.join("Helper").join("battles_locale.json"),
            serde_json::to_string(&sample_solo_catalog(3, "20991231055959")).unwrap(),
        )
        .unwrap();
        let ctx_v3 = SoloBattlesContext::load_at(&root, None, "20261215120000");
        assert!(ctx_v3.needs_upgrade);
        assert!(solo_battles_eligible(&all_done_tasks, &ctx_v3));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn solo_battles_balance_and_schedule_distribute_eligible_evenly() {
        let root = env::temp_dir().join(format!(
            "carddb_solo_bal_{}_{}",
            std::process::id(),
            Utc::now().timestamp_nanos_opt().unwrap_or_default()
        ));
        let accounts_dir = root.join("Accounts").join("Cards").join("accounts");
        fs::create_dir_all(&accounts_dir).unwrap();
        fs::create_dir_all(root.join("Helper")).unwrap();
        fs::create_dir_all(root.join("Config")).unwrap();
        for inst in 1..=3 {
            fs::create_dir_all(root.join("Accounts").join("Saved").join(inst.to_string())).unwrap();
        }

        let ini = "[General]\r\nEnableStepUp=1\r\nEnableRandom=1\r\nEnableEvent=0\r\nFarmRandomTasks=0\r\n";
        write_utf16_le_file(&root.join("Config").join("BattleManager.ini"), ini);
        fs::write(
            root.join("Helper").join("battles_locale.json"),
            serde_json::to_string(&sample_solo_catalog(4, "20991231055959")).unwrap(),
        )
        .unwrap();

        let write_acc = |inst: usize, fname: &str, dev: &str, packs: i64, bt: i64, cleared: Value| {
            let xml_path = root.join("Accounts").join("Saved").join(inst.to_string()).join(fname);
            fs::write(
                xml_path,
                format!("<map><string name=\"deviceAccount\">{dev}</string></map>"),
            )
            .unwrap();
            let doc = json!({
                "deviceAccount": dev,
                "metadata": {
                    "instance": inst.to_string(),
                    "fileName": fname,
                    "packCount": packs,
                    "flags": { "BT": { "value": bt, "setAt": "20261201000000" } },
                    "clearedSoloBattles": cleared
                },
                "pulls": [],
                "registeredCards": [],
                "tradedCards": {},
                "sharedCards": {}
            });
            fs::write(
                accounts_dir.join(format!("{dev}.json")),
                serde_json::to_string_pretty(&doc).unwrap(),
            )
            .unwrap();
        };

        // Skewed: 5 eligible in inst 1, 1 eligible + 4 completed in inst 2, 2 completed in inst 3
        for idx in 1..=5 {
            write_acc(1, &format!("e{idx}.xml"), &format!("dev_e{idx}"), 200 + idx, 1, json!([]));
        }
        write_acc(2, "e6.xml", "dev_e6", 206, 1, json!(["SU_01"]));
        write_acc(2, "c1.xml", "dev_c1", 301, 0, json!([]));
        for idx in 2..=4 {
            write_acc(
                2,
                &format!("c{idx}.xml"),
                &format!("dev_c{idx}"),
                300 + idx,
                1,
                json!(["RND_01", "SU_01", "SU_02", "SU_03"]),
            );
        }
        for idx in 5..=6 {
            write_acc(
                3,
                &format!("c{idx}.xml"),
                &format!("dev_c{idx}"),
                300 + idx,
                1,
                json!(["RND_01", "SU_01", "SU_02", "SU_03"]),
            );
        }

        let mut opts = shop_options();
        opts.delete_method = "Solo Battles".to_owned();
        balance_xmls(&root, 3, opts).unwrap();

        let result_text = fs::read_to_string(root.join("Accounts").join("Saved").join("balance_result.txt")).unwrap();
        assert_eq!(result_text.trim(), "6");

        for inst in 1..=3 {
            let dir = root.join("Accounts").join("Saved").join(inst.to_string());
            let mut elig = 0usize;
            let mut comp = 0usize;
            for entry in fs::read_dir(&dir).unwrap() {
                let name = entry.unwrap().file_name().to_string_lossy().to_string();
                if name.starts_with('e') && name.ends_with(".xml") {
                    elig += 1;
                } else if name.starts_with('c') && name.ends_with(".xml") {
                    comp += 1;
                }
            }
            assert_eq!(elig, 2, "instance {inst} should have 2 eligible XMLs");
            assert_eq!(comp, 2, "instance {inst} should have 2 completed XMLs");

            let mut sched_opts = shop_options();
            sched_opts.delete_method = "Solo Battles".to_owned();
            sched_opts.instance = inst.to_string();
            schedule_accounts(&root, sched_opts).unwrap();
            let list_txt = fs::read_to_string(dir.join("list.txt")).unwrap();
            let lines: Vec<&str> = list_txt.lines().filter(|l| !l.trim().is_empty()).collect();
            assert_eq!(lines.len(), 2, "instance {inst} list.txt should have 2 eligible XMLs");
            assert!(lines.iter().all(|l| l.starts_with('e')));
        }

        let _ = fs::remove_dir_all(&root);
    }
}
