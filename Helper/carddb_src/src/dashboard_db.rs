use anyhow::{Context, Result};
use chrono::Utc;
use rusqlite::{params, Connection, OpenFlags, OptionalExtension, TransactionBehavior};
use serde::Serialize;
use serde_json::{json, Map, Value};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::{ErrorKind, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use crate::dashboard_index::{
    build_account_summary, compute_pulls_hashes, dashboard_cache_dir, AccountSummaryRecord,
    CompactRow,
};

const SCHEMA_VERSION: &str = "5";
const SCHEMA_VERSION_NUM: i32 = 5;
static REBUILD_TMP_SEQ: AtomicU64 = AtomicU64::new(0);

pub fn dashboard_db_path(root: &Path) -> PathBuf {
    dashboard_cache_dir(root).join("dashboard.db")
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct DashboardDbStats {
    pub account_count: usize,
    pub trade_account_count: usize,
    pub collection_count: usize,
    pub row_count: usize,
    pub total_cards: usize,
    pub unique_card_count: usize,
    pub skipped_count: usize,
    pub db_bytes: u64,
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct SyncResult {
    pub scanned_files: usize,
    pub dirty_accounts: usize,
    pub reindexed_accounts: usize,
    pub removed_accounts: usize,
    pub skipped_files: usize,
    pub elapsed_ms: u128,
}

#[derive(Debug, Clone, serde::Serialize, Default)]
pub struct DashboardDbBuildProgress {
    pub phase: String,
    pub mode: String,
    pub current: usize,
    pub total: usize,
    pub message: String,
    pub account_count: usize,
    pub row_count: usize,
    pub elapsed_ms: u128,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct EnsureDbResult {
    pub ok: bool,
    pub mode: String,
    pub account_count: usize,
    pub row_count: usize,
    pub reindexed_accounts: usize,
    pub skipped_files: usize,
    pub elapsed_ms: u128,
    pub db_bytes: u64,
}

pub type ProgressHandle = Arc<Mutex<DashboardDbBuildProgress>>;

fn touch_progress(
    progress: &Option<ProgressHandle>,
    update: impl FnOnce(&mut DashboardDbBuildProgress),
) {
    if let Some(handle) = progress {
        if let Ok(mut guard) = handle.lock() {
            update(&mut guard);
        }
    }
}

fn encode_card_ids_varint(ids: &[i64], out: &mut Vec<u8>) {
    out.clear();
    for &id in ids {
        let mut v = id.max(0) as u64;
        loop {
            let byte = (v & 0x7f) as u8;
            v >>= 7;
            if v == 0 {
                out.push(byte);
                break;
            }
            out.push(byte | 0x80);
        }
    }
}

fn decode_card_ids_varint(blob: &[u8], out: &mut Vec<i64>) {
    out.clear();
    let mut val: u64 = 0;
    let mut shift = 0u32;
    for &b in blob {
        val |= ((b & 0x7f) as u64) << shift;
        if (b & 0x80) == 0 {
            out.push(val as i64);
            val = 0;
            shift = 0;
        } else {
            shift = shift.saturating_add(7);
            if shift >= 63 {
                val = 0;
                shift = 0;
            }
        }
    }
}

pub fn rebuild_dashboard_db(root: &Path) -> Result<DashboardDbStats> {
    rebuild_dashboard_db_with_progress(root, None)
}

pub fn rebuild_dashboard_db_with_progress(
    root: &Path,
    progress: Option<ProgressHandle>,
) -> Result<DashboardDbStats> {
    let started = Instant::now();
    touch_progress(&progress, |p| {
        p.phase = "indexing".into();
        p.mode = "full_rebuild".into();
        p.message = "Preparing SQLite index…".into();
        p.current = 0;
        p.total = 0;
        p.error = None;
    });

    let cache_dir = dashboard_cache_dir(root);
    fs::create_dir_all(&cache_dir)?;
    let seq = REBUILD_TMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let tmp_path = cache_dir.join(format!(
        "dashboard.db.rebuild.{}.{}.tmp",
        std::process::id(),
        seq
    ));
    let _ = remove_sqlite_companion_files(&tmp_path);

    let build_result: Result<(DashboardDbStats, bool)> = (|| {
        let mut conn = Connection::open(&tmp_path)
            .with_context(|| format!("Could not open temporary DB {:?}", tmp_path))?;
        conn.busy_timeout(Duration::from_secs(10))?;
        configure_new_rebuild_db(&conn)?;
        create_schema_tables(&conn)?;

        let stats = index_all_sources(root, &mut conn, progress.as_ref(), started)?;

        touch_progress(&progress, |p| {
            p.phase = "checkpoint".into();
            p.message = "Finalizing SQLite index…".into();
            p.account_count = stats.account_count;
            p.row_count = stats.row_count;
            p.elapsed_ms = started.elapsed().as_millis();
        });

        create_secondary_indexes(&conn)?;
        conn.execute_batch("ANALYZE;")?;
        set_meta(&conn, "schema_version", SCHEMA_VERSION)?;
        set_meta(&conn, "last_full_rebuild_at", &Utc::now().to_rfc3339())?;
        conn.pragma_update(None, "user_version", SCHEMA_VERSION_NUM)?;
        conn.execute_batch("PRAGMA journal_mode = DELETE; PRAGMA synchronous = NORMAL;")?;
        conn.close()
            .map_err(|(_, err)| err)
            .context("Could not close temporary rebuild DB")?;
        Ok((stats, true))
    })();

    let (mut stats, _) = match build_result {
        Ok(res) => res,
        Err(err) => {
            let _ = remove_sqlite_companion_files(&tmp_path);
            return Err(err);
        }
    };

    if let Err(err) = atomic_swap_database_file(root, &tmp_path) {
        let _ = remove_sqlite_companion_files(&tmp_path);
        return Err(err);
    }

    // Open once cleanly to initialize WAL mode consistently for subsequent readers/writers.
    if let Ok(conn) = open_connection(root) {
        let _ = checkpoint_database(&conn);
    }
    stats.db_bytes = database_bytes(root);
    Ok(stats)
}

pub fn sync_dashboard_db(root: &Path, max_accounts: Option<usize>) -> Result<SyncResult> {
    sync_dashboard_db_with_progress(root, max_accounts, None)
}

/// Sync only when account JSON files are dirty, deleted, or schema needs upgrade. Returns true when a sync or rebuild ran.
pub fn sync_dashboard_db_if_dirty(root: &Path) -> Result<bool> {
    if !dashboard_db_path(root).exists() {
        rebuild_dashboard_db(root)?;
        return Ok(true);
    }
    let conn = match open_read_connection(root) {
        Ok(c) => c,
        Err(_) => {
            sync_dashboard_db(root, None)?;
            return Ok(true);
        }
    };
    if read_user_version(&conn).ok() != Some(SCHEMA_VERSION_NUM) {
        drop(conn);
        rebuild_dashboard_db(root)?;
        return Ok(true);
    }
    let paths = crate::gather_dashboard_paths(root)?;
    let (dirty, existing_source_count) = find_dirty_sources_with_count(&conn, &paths)?;
    let has_orphan_source = existing_source_count > paths.len().saturating_sub(dirty.len());
    let has_orphan_account = if dirty.is_empty() && !has_orphan_source {
        has_orphan_account_rows(&conn)
    } else {
        true
    };
    if dirty.is_empty() && !has_orphan_source && !has_orphan_account {
        return Ok(false);
    }
    drop(conn);
    sync_dashboard_db_with_prescanned(root, None, None, Some(paths), Some(dirty))?;
    Ok(true)
}

pub fn sync_dashboard_db_with_progress(
    root: &Path,
    max_accounts: Option<usize>,
    progress: Option<ProgressHandle>,
) -> Result<SyncResult> {
    sync_dashboard_db_with_prescanned(root, max_accounts, progress, None, None)
}

fn sync_dashboard_db_with_prescanned(
    root: &Path,
    max_accounts: Option<usize>,
    progress: Option<ProgressHandle>,
    prescanned_paths: Option<Vec<(String, PathBuf)>>,
    prescanned_dirty: Option<Vec<(String, PathBuf)>>,
) -> Result<SyncResult> {
    let started = Instant::now();
    touch_progress(&progress, |p| {
        p.phase = "syncing".into();
        p.mode = "incremental_sync".into();
        p.message = "Scanning account JSON files…".into();
        p.current = 0;
        p.total = 0;
        p.error = None;
    });

    if !dashboard_db_path(root).exists() {
        let stats = rebuild_dashboard_db_with_progress(root, progress)?;
        return Ok(SyncResult {
            scanned_files: stats.account_count + stats.skipped_count,
            dirty_accounts: stats.account_count,
            reindexed_accounts: stats.account_count,
            removed_accounts: 0,
            skipped_files: stats.skipped_count,
            elapsed_ms: started.elapsed().as_millis(),
        });
    }

    fs::create_dir_all(dashboard_cache_dir(root))?;
    let mut conn = open_connection(root)?;
    if read_user_version(&conn)? != SCHEMA_VERSION_NUM {
        drop(conn);
        let stats = rebuild_dashboard_db_with_progress(root, progress)?;
        return Ok(SyncResult {
            scanned_files: stats.account_count + stats.skipped_count,
            dirty_accounts: stats.account_count,
            reindexed_accounts: stats.account_count,
            removed_accounts: 0,
            skipped_files: stats.skipped_count,
            elapsed_ms: started.elapsed().as_millis(),
        });
    }

    let paths = match prescanned_paths {
        Some(p) => p,
        None => crate::gather_dashboard_paths(root)?,
    };
    let (mut dirty, existing_source_count) = match prescanned_dirty {
        Some(d) => {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM source_files", [], |row| row.get(0))
                .unwrap_or(0);
            (d, count as usize)
        }
        None => find_dirty_sources_with_count(&conn, &paths)?,
    };
    let has_orphan_source = existing_source_count > paths.len().saturating_sub(dirty.len());
    let has_orphan_account = if dirty.is_empty() && !has_orphan_source {
        has_orphan_account_rows(&conn)
    } else {
        true
    };

    if let Some(limit) = max_accounts {
        dirty.truncate(limit);
    }

    touch_progress(&progress, |p| {
        p.total = dirty.len();
        p.message = if dirty.is_empty() {
            "SQLite index is up to date.".into()
        } else {
            format!("Updating {} changed account file(s)…", dirty.len())
        };
    });

    if dirty.is_empty() && !has_orphan_source && !has_orphan_account {
        return Ok(SyncResult {
            scanned_files: paths.len(),
            dirty_accounts: 0,
            reindexed_accounts: 0,
            removed_accounts: 0,
            skipped_files: 0,
            elapsed_ms: started.elapsed().as_millis(),
        });
    }

    let mut skipped_files = 0usize;
    let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
    let _ = remove_orphan_sources(&tx, &paths)?;
    let removed_accounts = remove_orphan_accounts(&tx)?;
    {
        let mut inserter = AccountInserter::new(&tx)?;
        for (idx, (source_key, path)) in dirty.iter().enumerate() {
            touch_progress(&progress, |p| {
                p.current = idx + 1;
                p.total = dirty.len();
                p.elapsed_ms = started.elapsed().as_millis();
                p.message = format!(
                    "Syncing account files ({}/{})…",
                    idx + 1,
                    dirty.len()
                );
            });
            if let Err(err) = reindex_source_in_tx(&tx, &mut inserter, source_key, path) {
                skipped_files += 1;
                eprintln!("dashboard_db: skipped {source_key}: {err:#}");
            }
        }
    }
    set_meta(&tx, "last_sync_at", &Utc::now().to_rfc3339())?;
    tx.commit()?;

    if removed_accounts > 0 {
        let _ = conn.execute_batch("PRAGMA incremental_vacuum(500);");
    }

    touch_progress(&progress, |p| {
        p.phase = "checkpoint".into();
        p.message = "Finalizing SQLite updates…".into();
        p.elapsed_ms = started.elapsed().as_millis();
    });
    checkpoint_passive(&conn)?;

    if let Ok(stats) = read_db_stats(&conn, root) {
        touch_progress(&progress, |p| {
            p.account_count = stats.account_count;
            p.row_count = stats.row_count;
        });
    }

    Ok(SyncResult {
        scanned_files: paths.len(),
        dirty_accounts: dirty.len(),
        reindexed_accounts: dirty.len().saturating_sub(skipped_files),
        removed_accounts,
        skipped_files,
        elapsed_ms: started.elapsed().as_millis(),
    })
}

pub fn read_dashboard_db_build_progress(root: &Path) -> DashboardDbBuildProgress {
    if !dashboard_db_path(root).exists() {
        return DashboardDbBuildProgress {
            phase: "missing".into(),
            message: "SQLite index not built yet.".into(),
            ..DashboardDbBuildProgress::default()
        };
    }

    match open_read_connection(root).and_then(|conn| {
        if read_user_version(&conn)? != SCHEMA_VERSION_NUM {
            anyhow::bail!("schema version mismatch");
        }
        read_db_stats(&conn, root)
    }) {
        Ok(stats) if stats.account_count > 0 => DashboardDbBuildProgress {
            phase: "ready".into(),
            mode: "ready".into(),
            account_count: stats.account_count,
            row_count: stats.row_count,
            message: "SQLite index ready.".into(),
            ..DashboardDbBuildProgress::default()
        },
        _ => DashboardDbBuildProgress {
            phase: "missing".into(),
            message: "SQLite index is empty or needs upgrade.".into(),
            ..DashboardDbBuildProgress::default()
        },
    }
}

enum ExistingDbState {
    Valid,
    NeedsFullRebuild,
}

fn is_corruption_or_missing_schema_error(err: &anyhow::Error) -> bool {
    if let Some(rusqlite::Error::SqliteFailure(sqlite_err, msg)) =
        err.downcast_ref::<rusqlite::Error>()
    {
        if matches!(
            sqlite_err.code,
            rusqlite::ErrorCode::DatabaseCorrupt
                | rusqlite::ErrorCode::NotADatabase
                | rusqlite::ErrorCode::SchemaChanged
        ) {
            return true;
        }
        if let Some(text) = msg {
            if text.contains("no such table") || text.contains("no such column") {
                return true;
            }
        }
    }
    let text = format!("{err:#}");
    text.contains("no such table") || text.contains("not a database")
}

fn inspect_existing_db(root: &Path) -> Result<ExistingDbState> {
    if !dashboard_db_path(root).exists() {
        return Ok(ExistingDbState::NeedsFullRebuild);
    }
    let conn = match open_connection(root) {
        Ok(c) => c,
        Err(err) => {
            if is_corruption_or_missing_schema_error(&err) {
                return Ok(ExistingDbState::NeedsFullRebuild);
            }
            return Err(err);
        }
    };
    let uv = match read_user_version(&conn) {
        Ok(v) => v,
        Err(err) if is_corruption_or_missing_schema_error(&err) => {
            return Ok(ExistingDbState::NeedsFullRebuild);
        }
        Err(err) => return Err(err),
    };
    if uv != SCHEMA_VERSION_NUM {
        return Ok(ExistingDbState::NeedsFullRebuild);
    }
    let count: i64 = match conn
        .query_row("SELECT COUNT(*) FROM accounts", [], |row| row.get(0))
        .map_err(anyhow::Error::from)
    {
        Ok(c) => c,
        Err(err) if is_corruption_or_missing_schema_error(&err) => {
            return Ok(ExistingDbState::NeedsFullRebuild);
        }
        Err(err) => return Err(err),
    };
    if count == 0 {
        return Ok(ExistingDbState::NeedsFullRebuild);
    }
    Ok(ExistingDbState::Valid)
}

pub fn ensure_dashboard_db(
    root: &Path,
    progress: Option<ProgressHandle>,
) -> Result<EnsureDbResult> {
    let started = Instant::now();
    let needs_full = matches!(inspect_existing_db(root)?, ExistingDbState::NeedsFullRebuild);

    if needs_full {
        let stats = rebuild_dashboard_db_with_progress(root, progress.clone())?;
        touch_progress(&progress, |p| {
            p.phase = "ready".into();
            p.mode = "full_rebuild".into();
            p.account_count = stats.account_count;
            p.row_count = stats.row_count;
            p.elapsed_ms = started.elapsed().as_millis();
            p.message = "SQLite index ready.".into();
        });
        return Ok(EnsureDbResult {
            ok: true,
            mode: "full_rebuild".into(),
            account_count: stats.account_count,
            row_count: stats.row_count,
            reindexed_accounts: stats.account_count,
            skipped_files: stats.skipped_count,
            elapsed_ms: started.elapsed().as_millis(),
            db_bytes: stats.db_bytes,
        });
    }

    let sync = sync_dashboard_db_with_progress(root, None, progress.clone())?;
    let live_progress = progress
        .as_ref()
        .and_then(|h| h.lock().ok().map(|g| (g.account_count, g.row_count)));
    let (account_count, row_count) = match live_progress {
        Some((ac, rc)) if ac > 0 => (ac, rc),
        _ => {
            let stats = open_read_connection(root).and_then(|conn| read_db_stats(&conn, root));
            stats
                .map(|s| (s.account_count, s.row_count))
                .unwrap_or((0, 0))
        }
    };
    let db_bytes = database_bytes(root);
    let mode = if sync.dirty_accounts > 0 || sync.removed_accounts > 0 {
        "incremental_sync"
    } else {
        "ready"
    };
    touch_progress(&progress, |p| {
        p.phase = "ready".into();
        p.mode = mode.into();
        p.account_count = account_count;
        p.row_count = row_count;
        p.elapsed_ms = started.elapsed().as_millis();
        p.message = if sync.reindexed_accounts > 0 || sync.removed_accounts > 0 {
            format!(
                "Synced {} account file(s) into SQLite.",
                sync.reindexed_accounts
            )
        } else {
            "SQLite index ready.".into()
        };
    });
    Ok(EnsureDbResult {
        ok: true,
        mode: mode.into(),
        account_count,
        row_count,
        reindexed_accounts: sync.reindexed_accounts,
        skipped_files: sync.skipped_files,
        elapsed_ms: started.elapsed().as_millis(),
        db_bytes,
    })
}

pub fn query_accounts(conn: &Connection, offset: usize, limit: usize) -> Result<Vec<Value>> {
    let mut stmt = conn.prepare(
        "SELECT account_key, source_type, source_file_name, file_label, display_name,
                account_name, friend_code, instance, device_account, collection_id,
                created_at, last_logged_in, last_pack_pulled, last_modified, pack_count,
                shinedust, pull_count, card_count, unique_card_count,
                registry_card_count, registered_cards_json, registry_imported_at,
                language, pack_hourglasses, wonder_hourglasses, shop_tickets, balances_updated_at
         FROM accounts
         ORDER BY account_key
         LIMIT ?1 OFFSET ?2",
    )?;
    let rows = stmt.query_map(params![limit as i64, offset as i64], |row| {
        Ok(json!({
            "account": row.get::<_, String>(0)?,
            "sourceType": row.get::<_, String>(1)?,
            "sourceFileName": row.get::<_, String>(2)?,
            "fileLabel": row.get::<_, String>(3)?,
            "displayName": row.get::<_, String>(4)?,
            "accountName": row.get::<_, String>(5)?,
            "friendCode": row.get::<_, String>(6)?,
            "instance": row.get::<_, String>(7)?,
            "deviceAccount": row.get::<_, String>(8)?,
            "collectionId": row.get::<_, String>(9)?,
            "metadata": {
                "createdAt": row.get::<_, String>(10)?,
                "lastLoggedIn": row.get::<_, String>(11)?,
                "lastPackPulled": row.get::<_, String>(12)?,
                "lastModified": row.get::<_, String>(13)?,
                "packCount": row.get::<_, i64>(14)?,
                "accountName": row.get::<_, String>(5)?,
                "friendCode": row.get::<_, String>(6)?,
                "instance": row.get::<_, String>(7)?,
                "registryImportedAt": row.get::<_, String>(21)?,
                "language": row.get::<_, String>(22)?,
                "packHourglasses": row.get::<_, i64>(23)?,
                "wonderHourglasses": row.get::<_, i64>(24)?,
                "shopTickets": row.get::<_, i64>(25)?,
                "balancesUpdatedAt": row.get::<_, String>(26)?,
            },
            "shinedust": row.get::<_, i64>(15)?,
            "pullCount": row.get::<_, i64>(16)?,
            "cardCount": row.get::<_, i64>(17)?,
            "uniqueCardCount": row.get::<_, i64>(18)?,
            "registryCardCount": row.get::<_, i64>(19)?,
            "registeredCards": serde_json::from_str::<Value>(&row.get::<_, String>(20)?).unwrap_or(json!([])),
        }))
    })?;
    rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
}

fn load_id_text_vec(conn: &Connection, sql: &str) -> Result<Vec<Option<String>>> {
    let mut vec: Vec<Option<String>> = Vec::new();
    let mut stmt = conn.prepare(sql)?;
    let mut rows = stmt.query([])?;
    while let Some(row) = rows.next()? {
        let id: i64 = row.get(0)?;
        let val: String = row.get(1)?;
        if id < 0 {
            continue;
        }
        let idx = id as usize;
        if idx >= vec.len() {
            vec.resize_with(idx + 1, || None);
        }
        vec[idx] = Some(val);
    }
    Ok(vec)
}

pub fn query_rows(
    conn: &Connection,
    offset: usize,
    limit: usize,
    account: Option<&str>,
    pack: Option<&str>,
) -> Result<Vec<Value>> {
    let filter_account_id: Option<i64> = match account {
        Some(acct) => match conn
            .query_row(
                "SELECT account_id FROM accounts WHERE account_key = ?1",
                params![acct],
                |row| row.get(0),
            )
            .optional()?
        {
            Some(id) => Some(id),
            None => return Ok(Vec::new()),
        },
        None => None,
    };
    let filter_pack_id: Option<i64> = match pack {
        Some(p) => match conn
            .query_row(
                "SELECT pack_id FROM packs WHERE name = ?1",
                params![p],
                |row| row.get(0),
            )
            .optional()?
        {
            Some(id) => Some(id),
            None => return Ok(Vec::new()),
        },
        None => None,
    };

    let account_dict = load_id_text_vec(conn, "SELECT account_id, account_key FROM accounts")?;
    let pack_dict = load_id_text_vec(conn, "SELECT pack_id, name FROM packs")?;
    let card_dict = load_id_text_vec(conn, "SELECT card_id, code FROM cards")?;

    let sql = match (filter_account_id, filter_pack_id) {
        (Some(_), Some(_)) => {
            "SELECT account_id, pack_id, timestamp, card_ids_blob
             FROM rows WHERE account_id = ?3 AND pack_id = ?4
             ORDER BY id LIMIT ?1 OFFSET ?2"
        }
        (Some(_), None) => {
            "SELECT account_id, pack_id, timestamp, card_ids_blob
             FROM rows WHERE account_id = ?3
             ORDER BY id LIMIT ?1 OFFSET ?2"
        }
        (None, Some(_)) => {
            "SELECT account_id, pack_id, timestamp, card_ids_blob
             FROM rows WHERE pack_id = ?3
             ORDER BY id LIMIT ?1 OFFSET ?2"
        }
        (None, None) => {
            "SELECT account_id, pack_id, timestamp, card_ids_blob
             FROM rows ORDER BY id LIMIT ?1 OFFSET ?2"
        }
    };

    let mut stmt = conn.prepare(sql)?;
    let mut rows = match (filter_account_id, filter_pack_id) {
        (Some(aid), Some(pid)) => stmt.query(params![limit as i64, offset as i64, aid, pid])?,
        (Some(aid), None) => stmt.query(params![limit as i64, offset as i64, aid])?,
        (None, Some(pid)) => stmt.query(params![limit as i64, offset as i64, pid])?,
        (None, None) => stmt.query(params![limit as i64, offset as i64])?,
    };

    let mut decoded_ids = Vec::with_capacity(16);
    let mut out = Vec::new();
    while let Some(row) = rows.next()? {
        let aid: i64 = row.get(0)?;
        let pid: i64 = row.get(1)?;
        let timestamp: String = row.get(2)?;
        let blob: Vec<u8> = row.get(3)?;
        decode_card_ids_varint(&blob, &mut decoded_ids);

        let account_str = account_dict
            .get(aid as usize)
            .and_then(|o| o.as_deref())
            .unwrap_or("");
        let pack_str = pack_dict
            .get(pid as usize)
            .and_then(|o| o.as_deref())
            .unwrap_or("");
        let card_ids: Vec<&str> = decoded_ids
            .iter()
            .filter_map(|&cid| card_dict.get(cid as usize).and_then(|o| o.as_deref()))
            .collect();

        out.push(json!({
            "account": account_str,
            "pack": pack_str,
            "sourcePack": pack_str,
            "timestamp": timestamp,
            "cardIds": card_ids,
        }));
    }
    Ok(out)
}

pub fn query_row_total(conn: &Connection) -> Result<usize> {
    let total: i64 = conn.query_row(
        "SELECT COALESCE(SUM(compact_row_count), 0) FROM accounts",
        [],
        |row| row.get(0),
    )?;
    Ok(total.max(0) as usize)
}

pub fn export_dashboard_rows_page(
    conn: &Connection,
    offset: usize,
    limit: usize,
) -> Result<Value> {
    let total = query_row_total(conn)?;
    let rows = query_rows(conn, offset, limit, None, None)?;
    let next_offset = offset.saturating_add(rows.len());
    Ok(json!({
        "ok": true,
        "source": "dashboard.db",
        "offset": offset,
        "limit": limit,
        "total": total,
        "count": rows.len(),
        "hasMore": next_offset < total,
        "nextOffset": if next_offset < total {
            json!(next_offset)
        } else {
            Value::Null
        },
        "rows": rows,
    }))
}

pub fn export_accounts_summary_payload(root: &Path) -> Result<Value> {
    let conn = open_read_or_init_connection(root)?;
    conn.execute_batch("BEGIN DEFERRED;")?;
    let result = (|| -> Result<Value> {
        let stats = read_db_stats(&conn, root)?;
        let accounts = query_accounts(&conn, 0, stats.account_count.max(1) + 1000)?;
        Ok(json!({
            "ok": true,
            "source": "dashboard.db",
            "accountCount": stats.account_count,
            "tradeAccountCount": stats.trade_account_count,
            "collectionRegistryCount": stats.collection_count,
            "rowCount": stats.row_count,
            "totalCards": stats.total_cards,
            "uniqueCardCount": stats.unique_card_count,
            "skippedCount": stats.skipped_count,
            "skipped": [],
            "accounts": accounts,
        }))
    })();
    let _ = conn.execute_batch("COMMIT;");
    result
}

#[derive(Serialize)]
struct StreamRow<'a> {
    account: &'a str,
    pack: &'a str,
    #[serde(rename = "sourcePack")]
    source_pack: &'a str,
    timestamp: &'a str,
    #[serde(rename = "cardIds")]
    card_ids: &'a [&'a str],
}

pub fn stream_dashboard_rows_ndjson(
    root: PathBuf,
    tx: tokio::sync::mpsc::Sender<Result<bytes::Bytes, std::convert::Infallible>>,
) -> Result<()> {
    let conn = open_read_or_init_connection(&root)?;
    let account_dict = load_id_text_vec(&conn, "SELECT account_id, account_key FROM accounts")?;
    let pack_dict = load_id_text_vec(&conn, "SELECT pack_id, name FROM packs")?;
    let card_dict = load_id_text_vec(&conn, "SELECT card_id, code FROM cards")?;

    let mut stmt = conn.prepare(
        "SELECT account_id, pack_id, timestamp, card_ids_blob
         FROM rows ORDER BY id",
    )?;
    let mut rows = stmt.query([])?;
    let mut batch = Vec::with_capacity(256 * 1024);
    let mut decoded_ids: Vec<i64> = Vec::with_capacity(16);
    let mut card_refs: Vec<&str> = Vec::with_capacity(16);

    while let Some(row) = rows.next()? {
        let aid: i64 = row.get(0)?;
        let pid: i64 = row.get(1)?;
        let timestamp: String = row.get(2)?;
        let blob: Vec<u8> = row.get(3)?;
        decode_card_ids_varint(&blob, &mut decoded_ids);

        card_refs.clear();
        for &cid in &decoded_ids {
            if let Some(code) = card_dict.get(cid as usize).and_then(|o| o.as_deref()) {
                card_refs.push(code);
            }
        }

        let account = account_dict
            .get(aid as usize)
            .and_then(|o| o.as_deref())
            .unwrap_or("");
        let pack = pack_dict
            .get(pid as usize)
            .and_then(|o| o.as_deref())
            .unwrap_or("");

        let line = StreamRow {
            account,
            pack,
            source_pack: pack,
            timestamp: &timestamp,
            card_ids: &card_refs,
        };
        serde_json::to_writer(&mut batch, &line)?;
        batch.write_all(b"\n")?;
        if batch.len() >= 256 * 1024 {
            if tx
                .blocking_send(Ok(bytes::Bytes::from(std::mem::take(&mut batch))))
                .is_err()
            {
                return Ok(());
            }
        }
    }
    if !batch.is_empty() {
        let _ = tx.blocking_send(Ok(bytes::Bytes::from(batch)));
    }
    Ok(())
}

pub fn export_account_card_marks_payload(root: &Path) -> Result<Value> {
    let started = Instant::now();
    let conn = open_read_or_init_connection(root)?;
    let mut stmt = conn.prepare(
        "SELECT account_key, card_id, mark_type, count, mark_value_json
         FROM card_marks
         ORDER BY account_key, card_id, mark_type",
    )?;
    let mut rows = stmt.query([])?;

    let mut accounts: HashMap<String, (Map<String, Value>, Map<String, Value>)> = HashMap::new();
    while let Some(row) = rows.next()? {
        let account_key: String = row.get(0)?;
        let card_id: String = row.get(1)?;
        let mark_type: String = row.get(2)?;
        let count: i64 = row.get(3)?;
        let mark_value_json: Option<String> = row.get(4)?;
        let mark_value = mark_value_json
            .as_deref()
            .and_then(|raw| serde_json::from_str::<Value>(raw).ok())
            .unwrap_or_else(|| json!(count.max(1)));

        let entry = accounts
            .entry(account_key)
            .or_insert_with(|| (Map::new(), Map::new()));
        match mark_type.as_str() {
            "traded" => {
                entry.0.insert(card_id, mark_value);
            }
            "shared" => {
                entry.1.insert(card_id, mark_value);
            }
            _ => {}
        }
    }

    let mut account_keys: Vec<String> = accounts.keys().cloned().collect();
    account_keys.sort();
    let mut account_entries = Vec::with_capacity(account_keys.len());
    for device_account in account_keys {
        let (traded_cards, shared_cards) = accounts.remove(&device_account).unwrap_or_default();
        let mut entry = Map::new();
        entry.insert("deviceAccount".into(), json!(device_account));
        if !traded_cards.is_empty() {
            entry.insert("tradedCards".into(), Value::Object(traded_cards));
        }
        if !shared_cards.is_empty() {
            entry.insert("sharedCards".into(), Value::Object(shared_cards));
        }
        account_entries.push(Value::Object(entry));
    }

    let marks_found = account_entries.len();
    Ok(json!({
        "ok": true,
        "accountCount": marks_found,
        "accounts": account_entries,
        "build": {
            "cacheHit": false,
            "source": "dashboard.db",
            "sourceFilesScanned": 0,
            "marksFound": marks_found,
            "rebuildMs": started.elapsed().as_millis(),
        }
    }))
}

pub fn open_read_connection_public(root: &Path) -> Result<Connection> {
    open_read_or_init_connection(root)
}

fn open_read_connection(root: &Path) -> Result<Connection> {
    let db_path = dashboard_db_path(root);
    let conn = Connection::open_with_flags(
        &db_path,
        OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
    )
    .with_context(|| format!("Could not open {:?} read-only", db_path))?;
    conn.busy_timeout(Duration::from_secs(10))?;
    conn.pragma_update(None, "query_only", "ON")?;
    conn.pragma_update(None, "temp_store", "MEMORY")?;
    conn.pragma_update(None, "cache_size", -32000)?;
    Ok(conn)
}

fn open_read_or_init_connection(root: &Path) -> Result<Connection> {
    if dashboard_db_path(root).exists() {
        if let Ok(conn) = open_read_connection(root) {
            if read_user_version(&conn).ok() == Some(SCHEMA_VERSION_NUM) {
                return Ok(conn);
            }
        }
    }
    let conn = open_connection(root)?;
    init_schema(&conn)?;
    Ok(conn)
}

fn open_connection(root: &Path) -> Result<Connection> {
    let db_path = dashboard_db_path(root);
    let existed = db_path.exists();
    let conn = Connection::open(&db_path).with_context(|| format!("Could not open {:?}", db_path))?;
    conn.busy_timeout(Duration::from_secs(10))?;
    if !existed {
        let _ = conn.execute_batch("PRAGMA page_size = 8192; PRAGMA auto_vacuum = INCREMENTAL;");
    }
    conn.pragma_update(None, "journal_mode", "WAL")?;
    conn.pragma_update(None, "synchronous", "NORMAL")?;
    conn.pragma_update(None, "foreign_keys", "ON")?;
    conn.pragma_update(None, "temp_store", "MEMORY")?;
    conn.pragma_update(None, "cache_size", -32000)?;
    conn.pragma_update(None, "wal_autocheckpoint", 1000)?;
    Ok(conn)
}

fn read_user_version(conn: &Connection) -> Result<i32> {
    conn.query_row("PRAGMA user_version", [], |row| row.get(0))
        .map_err(Into::into)
}

fn checkpoint_passive(conn: &Connection) -> Result<()> {
    let _ = conn.query_row("PRAGMA wal_checkpoint(PASSIVE)", [], |row| {
        Ok(row.get::<_, i32>(0)?)
    });
    Ok(())
}

fn checkpoint_database(conn: &Connection) -> Result<()> {
    let busy: i32 = conn.query_row("PRAGMA wal_checkpoint(TRUNCATE)", [], |row| {
        Ok(row.get::<_, i32>(0)?)
    })?;
    if busy != 0 {
        let _ = conn.query_row("PRAGMA wal_checkpoint(RESTART)", [], |row| {
            Ok(row.get::<_, i32>(0)?)
        });
    }
    Ok(())
}

pub fn checkpoint_dashboard_db(root: &Path) -> Result<()> {
    if !dashboard_db_path(root).exists() {
        return Ok(());
    }
    let conn = open_connection(root)?;
    checkpoint_database(&conn)
}

fn remove_sqlite_companion_files(base_path: &Path) -> Result<()> {
    let file_name = base_path
        .file_name()
        .and_then(|name| name.to_str())
        .unwrap_or("dashboard.db");
    let Some(parent) = base_path.parent() else {
        return Ok(());
    };
    for suffix in ["", "-wal", "-shm", "-journal"] {
        let path = parent.join(format!("{file_name}{suffix}"));
        if path.exists() {
            fs::remove_file(&path).with_context(|| format!("Could not remove {:?}", path))?;
        }
    }
    Ok(())
}

fn remove_wal_shm_files(live_path: &Path) -> Result<()> {
    let file_name = live_path
        .file_name()
        .and_then(|name| name.to_str())
        .unwrap_or("dashboard.db");
    let Some(parent) = live_path.parent() else {
        return Ok(());
    };
    let mut first_err: Option<anyhow::Error> = None;
    for suffix in ["-wal", "-shm"] {
        let path = parent.join(format!("{file_name}{suffix}"));
        if path.exists() {
            if let Err(err) = fs::remove_file(&path) {
                if first_err.is_none() {
                    first_err = Some(
                        anyhow::Error::from(err)
                            .context(format!("Could not remove {:?}", path)),
                    );
                }
            }
        }
    }
    if let Some(err) = first_err {
        return Err(err);
    }
    Ok(())
}

fn atomic_swap_database_file(root: &Path, tmp_path: &Path) -> Result<()> {
    let live_path = dashboard_db_path(root);
    if live_path.exists() {
        if let Ok(conn) = Connection::open(&live_path) {
            let _ = conn.busy_timeout(Duration::from_millis(2000));
            let _ = conn.execute_batch("PRAGMA wal_checkpoint(TRUNCATE);");
        }
    }
    let mut last_err: Option<anyhow::Error> = None;
    for attempt in 0..15u64 {
        if let Err(err) = remove_wal_shm_files(&live_path) {
            last_err = Some(err);
            thread::sleep(Duration::from_millis(30 * (attempt + 1)));
            continue;
        }
        match fs::rename(tmp_path, &live_path) {
            Ok(()) => return Ok(()),
            Err(err)
                if matches!(err.kind(), ErrorKind::PermissionDenied)
                    || err.raw_os_error() == Some(5)
                    || err.raw_os_error() == Some(32) =>
            {
                last_err = Some(
                    anyhow::Error::from(err)
                        .context(format!("Could not replace {:?}", live_path)),
                );
                thread::sleep(Duration::from_millis(30 * (attempt + 1)));
            }
            Err(err) => {
                return Err(err)
                    .with_context(|| format!("Could not move {:?} to {:?}", tmp_path, live_path));
            }
        }
    }
    Err(last_err.unwrap_or_else(|| anyhow::anyhow!("Could not swap {:?}", live_path)))
}

fn configure_new_rebuild_db(conn: &Connection) -> Result<()> {
    conn.execute_batch(
        "
        PRAGMA page_size = 8192;
        PRAGMA auto_vacuum = INCREMENTAL;
        PRAGMA journal_mode = OFF;
        PRAGMA synchronous = OFF;
        PRAGMA temp_store = MEMORY;
        PRAGMA cache_size = -128000;
        ",
    )?;
    Ok(())
}

fn create_schema_tables(conn: &Connection) -> Result<()> {
    conn.execute_batch(
        "
        CREATE TABLE IF NOT EXISTS db_meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        ) WITHOUT ROWID;

        CREATE TABLE IF NOT EXISTS cards (
            card_id INTEGER PRIMARY KEY,
            code TEXT UNIQUE NOT NULL,
            card_occurrences INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS packs (
            pack_id INTEGER PRIMARY KEY,
            name TEXT UNIQUE NOT NULL
        );

        CREATE TABLE IF NOT EXISTS accounts (
            account_id INTEGER PRIMARY KEY,
            account_key TEXT UNIQUE NOT NULL,
            source_type TEXT NOT NULL,
            source_file_name TEXT NOT NULL,
            file_label TEXT NOT NULL DEFAULT '',
            display_name TEXT NOT NULL DEFAULT '',
            account_name TEXT NOT NULL DEFAULT '',
            friend_code TEXT NOT NULL DEFAULT '',
            instance TEXT NOT NULL DEFAULT '',
            device_account TEXT NOT NULL DEFAULT '',
            collection_id TEXT NOT NULL DEFAULT '',
            created_at TEXT NOT NULL DEFAULT '',
            last_logged_in TEXT NOT NULL DEFAULT '',
            last_pack_pulled TEXT NOT NULL DEFAULT '',
            last_modified TEXT NOT NULL DEFAULT '',
            pack_count INTEGER NOT NULL DEFAULT 0,
            shinedust INTEGER NOT NULL DEFAULT 0,
            shinedust_updated_at TEXT NOT NULL DEFAULT '',
            pull_count INTEGER NOT NULL DEFAULT 0,
            compact_row_count INTEGER NOT NULL DEFAULT 0,
            card_count INTEGER NOT NULL DEFAULT 0,
            unique_card_count INTEGER NOT NULL DEFAULT 0,
            registry_card_count INTEGER NOT NULL DEFAULT 0,
            registered_cards_json TEXT NOT NULL DEFAULT '[]',
            registry_imported_at TEXT NOT NULL DEFAULT '',
            language TEXT NOT NULL DEFAULT '',
            pack_hourglasses INTEGER NOT NULL DEFAULT -1,
            wonder_hourglasses INTEGER NOT NULL DEFAULT -1,
            shop_tickets INTEGER NOT NULL DEFAULT -1,
            balances_updated_at TEXT NOT NULL DEFAULT ''
        );

        CREATE TABLE IF NOT EXISTS source_files (
            source_key TEXT PRIMARY KEY,
            account_key TEXT NOT NULL,
            file_size INTEGER NOT NULL,
            modified_ns INTEGER NOT NULL,
            pulls_hash TEXT NOT NULL DEFAULT '',
            indexed_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS rows (
            id INTEGER PRIMARY KEY,
            account_id INTEGER NOT NULL,
            pack_id INTEGER NOT NULL,
            timestamp TEXT NOT NULL DEFAULT '',
            card_ids_blob BLOB NOT NULL
        );

        CREATE TABLE IF NOT EXISTS card_marks (
            account_key TEXT NOT NULL,
            card_id TEXT NOT NULL,
            mark_type TEXT NOT NULL,
            count INTEGER NOT NULL DEFAULT 1,
            mark_value_json TEXT,
            PRIMARY KEY (account_key, card_id, mark_type)
        ) WITHOUT ROWID;
        ",
    )?;
    Ok(())
}

fn create_secondary_indexes(conn: &Connection) -> Result<()> {
    conn.execute_batch(
        "
        CREATE INDEX IF NOT EXISTS idx_rows_account ON rows(account_id);
        CREATE INDEX IF NOT EXISTS idx_source_files_account ON source_files(account_key);
        ",
    )?;
    Ok(())
}

fn init_schema(conn: &Connection) -> Result<()> {
    let uv = read_user_version(conn)?;
    if uv == SCHEMA_VERSION_NUM {
        return Ok(());
    }

    let existing_tables: i64 = conn.query_row(
        "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
        [],
        |row| row.get(0),
    )?;
    if uv != 0 || existing_tables > 0 {
        anyhow::bail!(
            "SQLite schema version mismatch (user_version={uv}, tables={existing_tables}, expected v{SCHEMA_VERSION_NUM}); full rebuild required."
        );
    }

    create_schema_tables(conn)?;
    create_secondary_indexes(conn)?;
    set_meta(conn, "schema_version", SCHEMA_VERSION)?;
    conn.pragma_update(None, "user_version", SCHEMA_VERSION_NUM)?;
    Ok(())
}

fn set_meta(conn: &Connection, key: &str, value: &str) -> Result<()> {
    conn.execute(
        "INSERT INTO db_meta(key, value) VALUES(?1, ?2)
         ON CONFLICT(key) DO UPDATE SET value = excluded.value",
        params![key, value],
    )?;
    Ok(())
}

struct AccountInserter<'conn> {
    conn: &'conn Connection,
    insert_account: rusqlite::Statement<'conn>,
    insert_row: rusqlite::Statement<'conn>,
    insert_card_mark: rusqlite::Statement<'conn>,
    upsert_source_file: rusqlite::Statement<'conn>,
    select_card_id: rusqlite::Statement<'conn>,
    insert_card: rusqlite::Statement<'conn>,
    update_card_occ: rusqlite::Statement<'conn>,
    select_pack_id: rusqlite::Statement<'conn>,
    insert_pack: rusqlite::Statement<'conn>,
    pack_cache: HashMap<String, i64>,
    card_cache: HashMap<String, i64>,
    next_account_id: i64,
}

impl<'conn> AccountInserter<'conn> {
    fn new(conn: &'conn Connection) -> Result<Self> {
        let max_account_id: i64 = conn
            .query_row("SELECT COALESCE(MAX(account_id), 0) FROM accounts", [], |row| {
                row.get(0)
            })
            .unwrap_or(0);
        Ok(Self {
            conn,
            insert_account: conn.prepare(
                "INSERT INTO accounts (
                    account_id, account_key, source_type, source_file_name, file_label, display_name, account_name,
                    friend_code, instance, device_account, collection_id, created_at, last_logged_in,
                    last_pack_pulled, last_modified, pack_count, shinedust, shinedust_updated_at,
                    pull_count, compact_row_count, card_count, unique_card_count, registry_card_count,
                    registered_cards_json, registry_imported_at,
                    language, pack_hourglasses, wonder_hourglasses, shop_tickets, balances_updated_at
                ) VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18,?19,?20,?21,?22,?23,?24,?25,?26,?27,?28,?29,?30)",
            )?,
            insert_row: conn.prepare(
                "INSERT INTO rows(account_id, pack_id, timestamp, card_ids_blob)
                 VALUES (?1, ?2, ?3, ?4)",
            )?,
            insert_card_mark: conn.prepare(
                "INSERT INTO card_marks(account_key, card_id, mark_type, count, mark_value_json)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
            )?,
            upsert_source_file: conn.prepare(
                "INSERT INTO source_files(source_key, account_key, file_size, modified_ns, pulls_hash, indexed_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)
                 ON CONFLICT(source_key) DO UPDATE SET
                    account_key = excluded.account_key,
                    file_size = excluded.file_size,
                    modified_ns = excluded.modified_ns,
                    pulls_hash = excluded.pulls_hash,
                    indexed_at = excluded.indexed_at",
            )?,
            select_card_id: conn.prepare("SELECT card_id FROM cards WHERE code = ?1")?,
            insert_card: conn.prepare(
                "INSERT INTO cards(code, card_occurrences) VALUES (?1, ?2) RETURNING card_id",
            )?,
            update_card_occ: conn.prepare(
                "UPDATE cards SET card_occurrences = card_occurrences + ?2 WHERE card_id = ?1",
            )?,
            select_pack_id: conn.prepare("SELECT pack_id FROM packs WHERE name = ?1")?,
            insert_pack: conn.prepare("INSERT INTO packs(name) VALUES (?1) RETURNING pack_id")?,
            pack_cache: HashMap::new(),
            card_cache: HashMap::new(),
            next_account_id: max_account_id + 1,
        })
    }

    fn get_or_insert_pack_id(&mut self, pack: &str) -> Result<i64> {
        if let Some(&id) = self.pack_cache.get(pack) {
            return Ok(id);
        }
        if let Some(id) = self
            .select_pack_id
            .query_row(params![pack], |row| row.get::<_, i64>(0))
            .optional()?
        {
            self.pack_cache.insert(pack.to_owned(), id);
            return Ok(id);
        }
        let id: i64 = self
            .insert_pack
            .query_row(params![pack], |row| row.get(0))?;
        self.pack_cache.insert(pack.to_owned(), id);
        Ok(id)
    }

    fn get_or_insert_card_id(&mut self, code: &str) -> Result<i64> {
        if let Some(&id) = self.card_cache.get(code) {
            return Ok(id);
        }
        if let Some(id) = self
            .select_card_id
            .query_row(params![code], |row| row.get::<_, i64>(0))
            .optional()?
        {
            self.card_cache.insert(code.to_owned(), id);
            return Ok(id);
        }
        let id: i64 = self
            .insert_card
            .query_row(params![code, 0i64], |row| row.get(0))?;
        self.card_cache.insert(code.to_owned(), id);
        Ok(id)
    }

    fn insert_rows_and_cards(
        &mut self,
        account_id: i64,
        rows: &[CompactRow],
    ) -> Result<()> {
        if rows.is_empty() {
            return Ok(());
        }
        let mut card_deltas: HashMap<i64, i64> = HashMap::new();
        let mut row_card_ids: Vec<i64> = Vec::with_capacity(16);
        let mut blob: Vec<u8> = Vec::with_capacity(32);

        for row in rows {
            let pack_id = self.get_or_insert_pack_id(&row.pack)?;
            row_card_ids.clear();
            for code in &row.card_ids {
                let card_id = self.get_or_insert_card_id(code)?;
                row_card_ids.push(card_id);
                *card_deltas.entry(card_id).or_insert(0) += 1;
            }
            encode_card_ids_varint(&row_card_ids, &mut blob);
            self.insert_row
                .execute(params![account_id, pack_id, row.timestamp, blob])?;
        }

        for (card_id, count) in card_deltas {
            self.update_card_occ.execute(params![card_id, count])?;
        }
        Ok(())
    }

    fn index_document_with_fingerprint(
        &mut self,
        source_key: &str,
        size: u64,
        modified_ns: u128,
        summary: &AccountSummaryRecord,
        doc: &Value,
        replace_existing: bool,
    ) -> Result<()> {
        if let Ok(old_key) = self.conn.query_row(
            "SELECT account_key FROM source_files WHERE source_key = ?1",
            params![source_key],
            |row| row.get::<_, String>(0),
        ) {
            if old_key != summary.account {
                delete_account(self.conn, &old_key)?;
            }
        }

        if replace_existing {
            delete_account(self.conn, &summary.account)?;
        }

        let account_id = self.next_account_id;
        self.next_account_id += 1;

        self.insert_account.execute(params![
            account_id,
            summary.account,
            summary.source_type,
            summary.source_file_name,
            summary.file_label,
            summary.display_name,
            summary.account_name,
            summary.friend_code,
            summary.instance,
            summary.device_account,
            summary.collection_id,
            summary.created_at,
            summary.last_logged_in,
            summary.last_pack_pulled,
            summary.last_modified,
            summary.pack_count,
            summary.shinedust,
            summary.shinedust_updated_at,
            summary.pull_count,
            summary.compact_row_count,
            summary.card_count,
            summary.unique_card_count,
            summary.registry_card_count,
            serde_json::to_string(&summary.registered_cards)?,
            summary.registry_imported_at,
            summary.language,
            summary.pack_hourglasses,
            summary.wonder_hourglasses,
            summary.shop_tickets,
            summary.balances_updated_at,
        ])?;

        let pulls_hash = if summary.source_type == "collection" {
            String::new()
        } else {
            let (_, _, full_hash, rows) = compute_pulls_hashes(doc, &summary.account, 0);
            self.insert_rows_and_cards(account_id, &rows)?;
            full_hash
        };

        insert_card_marks_prepared(self, &summary.account, doc)?;

        self.upsert_source_file.execute(params![
            source_key,
            summary.account,
            size as i64,
            modified_ns_to_i64(modified_ns),
            pulls_hash,
            Utc::now().to_rfc3339(),
        ])?;
        Ok(())
    }
}

fn index_all_sources(
    root: &Path,
    conn: &mut Connection,
    progress: Option<&ProgressHandle>,
    started: Instant,
) -> Result<DashboardDbStats> {
    let paths = crate::gather_dashboard_paths(root)?;
    touch_progress(&progress.cloned(), |p| {
        p.phase = "indexing".into();
        p.mode = "full_rebuild".into();
        p.total = paths.len();
        p.current = 0;
        p.message = format!("Indexing {} account JSON file(s)…", paths.len());
    });

    let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
    let mut skipped = 0usize;
    let mut next_account_id = 1i64;
    let mut next_pack_id = 1i64;
    let mut next_card_id = 1i64;
    let mut seen_accounts: HashSet<String> = HashSet::with_capacity(paths.len());
    let mut pack_map: HashMap<String, i64> = HashMap::with_capacity(6000);
    let mut card_map: HashMap<String, (i64, i64)> = HashMap::with_capacity(5000);

    {
        let mut insert_account = tx.prepare(
            "INSERT INTO accounts (
                account_id, account_key, source_type, source_file_name, file_label, display_name, account_name,
                friend_code, instance, device_account, collection_id, created_at, last_logged_in,
                last_pack_pulled, last_modified, pack_count, shinedust, shinedust_updated_at,
                pull_count, compact_row_count, card_count, unique_card_count, registry_card_count,
                registered_cards_json, registry_imported_at,
                language, pack_hourglasses, wonder_hourglasses, shop_tickets, balances_updated_at
            ) VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18,?19,?20,?21,?22,?23,?24,?25,?26,?27,?28,?29,?30)",
        )?;
        let mut insert_row = tx.prepare(
            "INSERT INTO rows(account_id, pack_id, timestamp, card_ids_blob) VALUES (?1, ?2, ?3, ?4)",
        )?;
        let mut insert_card_mark = tx.prepare(
            "INSERT INTO card_marks(account_key, card_id, mark_type, count, mark_value_json)
             VALUES (?1, ?2, ?3, ?4, ?5)",
        )?;
        let mut insert_source_file = tx.prepare(
            "INSERT INTO source_files(source_key, account_key, file_size, modified_ns, pulls_hash, indexed_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        )?;

        let mut row_card_ids: Vec<i64> = Vec::with_capacity(16);
        let mut blob: Vec<u8> = Vec::with_capacity(32);
        let now_rfc3339 = Utc::now().to_rfc3339();

        for (idx, (source_key, path)) in paths.iter().enumerate() {
            if idx % 25 == 0 || idx + 1 == paths.len() {
                touch_progress(&progress.cloned(), |p| {
                    p.current = idx + 1;
                    p.total = paths.len();
                    p.elapsed_ms = started.elapsed().as_millis();
                    p.message = format!(
                        "Indexing account files ({}/{})…",
                        idx + 1,
                        paths.len()
                    );
                });
            }

            let (doc, size, modified_ns) =
                match crate::load_dashboard_account_document_with_fingerprint(path, source_key) {
                    Ok(loaded) => loaded,
                    Err(err) => {
                        eprintln!("dashboard_db: skipped unreadable {source_key}: {err:#}");
                        skipped += 1;
                        continue;
                    }
                };
            let Some(summary) = build_account_summary(&doc) else {
                skipped += 1;
                continue;
            };
            if !seen_accounts.insert(summary.account.clone()) {
                eprintln!(
                    "dashboard_db: skipped duplicate account_key '{}' in {source_key}",
                    summary.account
                );
                skipped += 1;
                continue;
            }

            let account_id = next_account_id;
            next_account_id += 1;

            insert_account.execute(params![
                account_id,
                summary.account,
                summary.source_type,
                summary.source_file_name,
                summary.file_label,
                summary.display_name,
                summary.account_name,
                summary.friend_code,
                summary.instance,
                summary.device_account,
                summary.collection_id,
                summary.created_at,
                summary.last_logged_in,
                summary.last_pack_pulled,
                summary.last_modified,
                summary.pack_count,
                summary.shinedust,
                summary.shinedust_updated_at,
                summary.pull_count,
                summary.compact_row_count,
                summary.card_count,
                summary.unique_card_count,
                summary.registry_card_count,
                serde_json::to_string(&summary.registered_cards)?,
                summary.registry_imported_at,
                summary.language,
                summary.pack_hourglasses,
                summary.wonder_hourglasses,
                summary.shop_tickets,
                summary.balances_updated_at,
            ])?;

            let pulls_hash = if summary.source_type == "collection" {
                String::new()
            } else {
                let (_, _, full_hash, rows) = compute_pulls_hashes(&doc, &summary.account, 0);
                for row in rows {
                    let pack_id = match pack_map.get(&row.pack) {
                        Some(&id) => id,
                        None => {
                            let id = next_pack_id;
                            next_pack_id += 1;
                            pack_map.insert(row.pack, id);
                            id
                        }
                    };
                    row_card_ids.clear();
                    for code in row.card_ids {
                        let cid = match card_map.get_mut(&code) {
                            Some(entry) => {
                                entry.1 += 1;
                                entry.0
                            }
                            None => {
                                let id = next_card_id;
                                next_card_id += 1;
                                card_map.insert(code, (id, 1));
                                id
                            }
                        };
                        row_card_ids.push(cid);
                    }
                    encode_card_ids_varint(&row_card_ids, &mut blob);
                    insert_row.execute(params![account_id, pack_id, row.timestamp, blob])?;
                }
                full_hash
            };

            for (mark_type, key) in [("traded", "tradedCards"), ("shared", "sharedCards")] {
                let Some(obj) = doc.get(key).and_then(Value::as_object) else {
                    continue;
                };
                for (card_id, value) in obj {
                    let count = mark_count(value);
                    if count <= 0 {
                        continue;
                    }
                    let mark_value_json = serde_json::to_string(value)?;
                    insert_card_mark.execute(params![
                        summary.account,
                        card_id,
                        mark_type,
                        count,
                        mark_value_json
                    ])?;
                }
            }

            insert_source_file.execute(params![
                source_key,
                summary.account,
                size as i64,
                modified_ns_to_i64(modified_ns),
                pulls_hash,
                now_rfc3339,
            ])?;
        }

        let mut insert_pack =
            tx.prepare("INSERT INTO packs(pack_id, name) VALUES (?1, ?2)")?;
        for (name, pack_id) in pack_map {
            insert_pack.execute(params![pack_id, name])?;
        }

        let mut insert_card = tx.prepare(
            "INSERT INTO cards(card_id, code, card_occurrences) VALUES (?1, ?2, ?3)",
        )?;
        for (code, (card_id, occ)) in card_map {
            insert_card.execute(params![card_id, code, occ])?;
        }
    }

    tx.commit()?;
    read_db_stats(conn, root).map(|mut stats| {
        stats.skipped_count = skipped;
        stats
    })
}

fn find_dirty_sources_with_count(
    conn: &Connection,
    paths: &[(String, PathBuf)],
) -> Result<(Vec<(String, PathBuf)>, usize)> {
    let mut existing: HashMap<String, (i64, i64, bool)> = HashMap::new();
    {
        let mut stmt = conn.prepare(
            "SELECT sf.source_key, sf.file_size, sf.modified_ns, (a.account_key IS NOT NULL)
             FROM source_files sf
             LEFT JOIN accounts a ON a.account_key = sf.account_key",
        )?;
        let rows = stmt.query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, i64>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, bool>(3)?,
            ))
        })?;
        for row in rows {
            let (source_key, file_size, modified_ns, account_exists) = row?;
            existing.insert(source_key, (file_size, modified_ns, account_exists));
        }
    }

    let mut dirty = Vec::new();
    for (source_key, path) in paths {
        let (size, modified_ns) = match file_fingerprint(path) {
            Ok(fp) => fp,
            Err(err)
                if err
                    .downcast_ref::<std::io::Error>()
                    .is_some_and(|ioe| ioe.kind() == ErrorKind::NotFound) =>
            {
                continue;
            }
            Err(err) => return Err(err),
        };
        let needs_reindex = match existing.get(source_key) {
            None => true,
            Some(&(stored_size, stored_modified, account_exists)) => {
                !account_exists
                    || stored_size as u64 != size
                    || stored_modified != modified_ns_to_i64(modified_ns)
            }
        };

        if needs_reindex {
            dirty.push((source_key.clone(), path.clone()));
        }
    }
    Ok((dirty, existing.len()))
}

fn has_orphan_account_rows(conn: &Connection) -> bool {
    conn.query_row(
        "SELECT EXISTS(SELECT 1 FROM accounts a WHERE NOT EXISTS(SELECT 1 FROM source_files sf WHERE sf.account_key = a.account_key))",
        [],
        |row| row.get(0),
    )
    .unwrap_or(true)
}

fn remove_orphan_sources(conn: &Connection, paths: &[(String, PathBuf)]) -> Result<usize> {
    let live: HashSet<&str> = paths.iter().map(|(key, _)| key.as_str()).collect();
    let mut orphans = Vec::new();
    {
        let mut stmt = conn.prepare("SELECT source_key FROM source_files")?;
        let rows = stmt.query_map([], |row| row.get::<_, String>(0))?;
        for row in rows {
            let source_key = row?;
            if !live.contains(source_key.as_str()) {
                orphans.push(source_key);
            }
        }
    }

    if !orphans.is_empty() {
        let mut del = conn.prepare("DELETE FROM source_files WHERE source_key = ?1")?;
        for source_key in &orphans {
            del.execute(params![source_key])?;
        }
    }
    Ok(orphans.len())
}

fn remove_orphan_accounts(conn: &Connection) -> Result<usize> {
    let mut orphans = Vec::new();
    {
        let mut stmt = conn.prepare(
            "SELECT account_key FROM accounts
             WHERE account_key NOT IN (SELECT account_key FROM source_files)",
        )?;
        let rows = stmt.query_map([], |row| row.get::<_, String>(0))?;
        for row in rows {
            orphans.push(row?);
        }
    }
    for account_key in &orphans {
        delete_account(conn, account_key)?;
    }
    Ok(orphans.len())
}

pub fn reindex_account_source_file(root: &Path, device_account: &str) -> Result<()> {
    let path = crate::account_file_path(root, device_account);
    if !path.exists() {
        anyhow::bail!("Account file not found for {device_account}");
    }
    let file_name = path
        .file_name()
        .and_then(|name| name.to_str())
        .unwrap_or_default();
    let source_key = format!("accounts/{file_name}");
    let mut conn = open_connection(root)?;
    init_schema(&conn)?;
    reindex_source_file(&mut conn, &source_key, &path)?;
    checkpoint_passive(&conn)?;
    Ok(())
}

fn reindex_source_file(conn: &mut Connection, source_key: &str, path: &Path) -> Result<()> {
    let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
    {
        let mut inserter = AccountInserter::new(&tx)?;
        reindex_source_in_tx(&tx, &mut inserter, source_key, path)?;
    }
    tx.commit()?;
    Ok(())
}

enum AppendPlan {
    FullReindex,
    AppendNewRows {
        account_id: i64,
        new_rows: Vec<CompactRow>,
        full_hash: String,
    },
    MetadataOnly {
        full_hash: String,
    },
}

fn plan_append(
    conn: &Connection,
    source_key: &str,
    summary: &AccountSummaryRecord,
    doc: &Value,
) -> Result<AppendPlan> {
    if summary.source_type == "collection" {
        return Ok(AppendPlan::FullReindex);
    }

    let stored: Option<(String, i64, String, i64)> = conn
        .query_row(
            "SELECT sf.account_key, a.account_id, sf.pulls_hash, a.compact_row_count
             FROM source_files sf
             JOIN accounts a ON a.account_key = sf.account_key
             WHERE sf.source_key = ?1",
            params![source_key],
            |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?)),
        )
        .optional()?;
    let Some((stored_account_key, account_id, stored_pulls_hash, stored_compact_count)) = stored
    else {
        return Ok(AppendPlan::FullReindex);
    };

    if stored_account_key != summary.account || stored_compact_count < 0 {
        return Ok(AppendPlan::FullReindex);
    }

    let stored_rows = stored_compact_count as usize;
    let actual_rows: i64 = conn.query_row(
        "SELECT COUNT(*) FROM rows WHERE account_id = ?1",
        params![account_id],
        |row| row.get(0),
    )?;
    if actual_rows as usize != stored_rows {
        return Ok(AppendPlan::FullReindex);
    }

    let (compact_row_count, prefix_hash, full_hash, new_rows) =
        compute_pulls_hashes(doc, &summary.account, stored_rows);

    if compact_row_count == stored_rows
        && !stored_pulls_hash.is_empty()
        && full_hash == stored_pulls_hash
    {
        return Ok(AppendPlan::MetadataOnly { full_hash });
    }

    if compact_row_count > stored_rows
        && (stored_rows == 0
            || (!stored_pulls_hash.is_empty() && prefix_hash == stored_pulls_hash))
    {
        return Ok(AppendPlan::AppendNewRows {
            account_id,
            new_rows,
            full_hash,
        });
    }

    Ok(AppendPlan::FullReindex)
}

fn reindex_source_in_tx(
    conn: &Connection,
    inserter: &mut AccountInserter<'_>,
    source_key: &str,
    path: &Path,
) -> Result<()> {
    let (doc, size, modified_ns) =
        crate::load_dashboard_account_document_with_fingerprint(path, source_key)?;
    let summary = build_account_summary(&doc)
        .with_context(|| format!("Could not build summary for {source_key}"))?;

    match plan_append(conn, source_key, &summary, &doc)? {
        AppendPlan::FullReindex => {
            let replace = account_exists(conn, &summary.account)?;
            inserter.index_document_with_fingerprint(
                source_key,
                size,
                modified_ns,
                &summary,
                &doc,
                replace,
            )?;
        }
        AppendPlan::AppendNewRows {
            account_id,
            new_rows,
            full_hash,
        } => {
            sync_append_or_metadata(
                inserter,
                conn,
                source_key,
                account_id,
                size,
                modified_ns,
                &doc,
                &summary,
                &new_rows,
                &full_hash,
            )?;
        }
        AppendPlan::MetadataOnly { full_hash } => {
            sync_append_or_metadata(
                inserter,
                conn,
                source_key,
                0,
                size,
                modified_ns,
                &doc,
                &summary,
                &[],
                &full_hash,
            )?;
        }
    }
    Ok(())
}

fn account_exists(conn: &Connection, account_key: &str) -> Result<bool> {
    conn.query_row(
        "SELECT 1 FROM accounts WHERE account_key = ?1",
        params![account_key],
        |_| Ok(true),
    )
    .optional()
    .map(|value| value.is_some())
    .with_context(|| format!("Could not check account existence for {account_key}"))
}

#[allow(clippy::too_many_arguments)]
fn sync_append_or_metadata(
    inserter: &mut AccountInserter<'_>,
    conn: &Connection,
    source_key: &str,
    account_id: i64,
    size: u64,
    modified_ns: u128,
    doc: &Value,
    summary: &AccountSummaryRecord,
    new_rows: &[CompactRow],
    full_hash: &str,
) -> Result<()> {
    if !new_rows.is_empty() && account_id > 0 {
        inserter.insert_rows_and_cards(account_id, new_rows)?;
    }

    update_account_record(conn, summary)?;
    refresh_card_marks(conn, inserter, &summary.account, doc)?;

    inserter.upsert_source_file.execute(params![
        source_key,
        summary.account,
        size as i64,
        modified_ns_to_i64(modified_ns),
        full_hash,
        Utc::now().to_rfc3339(),
    ])?;
    Ok(())
}

fn update_account_record(conn: &Connection, summary: &AccountSummaryRecord) -> Result<()> {
    conn.execute(
        "UPDATE accounts SET
            source_type = ?2,
            source_file_name = ?3,
            file_label = ?4,
            display_name = ?5,
            account_name = ?6,
            friend_code = ?7,
            instance = ?8,
            device_account = ?9,
            collection_id = ?10,
            created_at = ?11,
            last_logged_in = ?12,
            last_pack_pulled = ?13,
            last_modified = ?14,
            pack_count = ?15,
            shinedust = ?16,
            shinedust_updated_at = ?17,
            pull_count = ?18,
            compact_row_count = ?19,
            card_count = ?20,
            unique_card_count = ?21,
            registry_card_count = ?22,
            registered_cards_json = ?23,
            registry_imported_at = ?24,
            language = ?25,
            pack_hourglasses = ?26,
            wonder_hourglasses = ?27,
            shop_tickets = ?28,
            balances_updated_at = ?29
         WHERE account_key = ?1",
        params![
            summary.account,
            summary.source_type,
            summary.source_file_name,
            summary.file_label,
            summary.display_name,
            summary.account_name,
            summary.friend_code,
            summary.instance,
            summary.device_account,
            summary.collection_id,
            summary.created_at,
            summary.last_logged_in,
            summary.last_pack_pulled,
            summary.last_modified,
            summary.pack_count,
            summary.shinedust,
            summary.shinedust_updated_at,
            summary.pull_count,
            summary.compact_row_count,
            summary.card_count,
            summary.unique_card_count,
            summary.registry_card_count,
            serde_json::to_string(&summary.registered_cards)?,
            summary.registry_imported_at,
            summary.language,
            summary.pack_hourglasses,
            summary.wonder_hourglasses,
            summary.shop_tickets,
            summary.balances_updated_at,
        ],
    )?;
    Ok(())
}

fn refresh_card_marks(
    conn: &Connection,
    inserter: &mut AccountInserter<'_>,
    account_key: &str,
    doc: &Value,
) -> Result<()> {
    conn.execute(
        "DELETE FROM card_marks WHERE account_key = ?1",
        params![account_key],
    )?;
    insert_card_marks_prepared(inserter, account_key, doc)?;
    Ok(())
}

fn delete_account(conn: &Connection, account_key: &str) -> Result<()> {
    let account_id: Option<i64> = conn
        .query_row(
            "SELECT account_id FROM accounts WHERE account_key = ?1",
            params![account_key],
            |row| row.get(0),
        )
        .optional()?;

    if let Some(aid) = account_id {
        let mut dec_counts: HashMap<i64, i64> = HashMap::new();
        {
            let mut stmt =
                conn.prepare("SELECT card_ids_blob FROM rows WHERE account_id = ?1")?;
            let mut rows = stmt.query(params![aid])?;
            let mut ids = Vec::with_capacity(16);
            while let Some(row) = rows.next()? {
                let blob: Vec<u8> = row.get(0)?;
                decode_card_ids_varint(&blob, &mut ids);
                for &cid in &ids {
                    *dec_counts.entry(cid).or_insert(0) += 1;
                }
            }
        }
        if !dec_counts.is_empty() {
            let mut dec_stmt = conn.prepare(
                "UPDATE cards SET card_occurrences = MAX(0, card_occurrences - ?2) WHERE card_id = ?1",
            )?;
            for (cid, cnt) in dec_counts {
                dec_stmt.execute(params![cid, cnt])?;
            }
        }
        conn.execute("DELETE FROM rows WHERE account_id = ?1", params![aid])?;
        conn.execute("DELETE FROM accounts WHERE account_id = ?1", params![aid])?;
    }

    conn.execute(
        "DELETE FROM card_marks WHERE account_key = ?1",
        params![account_key],
    )?;
    conn.execute(
        "DELETE FROM source_files WHERE account_key = ?1",
        params![account_key],
    )?;
    Ok(())
}

fn insert_card_marks_prepared(
    inserter: &mut AccountInserter<'_>,
    account_key: &str,
    doc: &Value,
) -> Result<()> {
    for (mark_type, key) in [("traded", "tradedCards"), ("shared", "sharedCards")] {
        let Some(obj) = doc.get(key).and_then(Value::as_object) else {
            continue;
        };
        for (card_id, value) in obj {
            let count = mark_count(value);
            if count <= 0 {
                continue;
            }
            let mark_value_json = serde_json::to_string(value)?;
            inserter.insert_card_mark.execute(params![
                account_key,
                card_id,
                mark_type,
                count,
                mark_value_json
            ])?;
        }
    }
    Ok(())
}

fn mark_count(value: &Value) -> i64 {
    match value {
        Value::Number(number) => number.as_i64().filter(|&n| n > 0).unwrap_or(0),
        Value::Object(obj) => {
            if let Some(count_val) = obj.get("count").or_else(|| obj.get("Count")) {
                return count_val.as_i64().filter(|&n| n > 0).unwrap_or(0);
            }
            if let Some(pairings) = obj.get("pairings").and_then(Value::as_array) {
                if !pairings.is_empty() {
                    return pairings.len() as i64;
                }
            }
            if obj.is_empty() {
                0
            } else {
                1
            }
        }
        Value::Bool(true) => 1,
        _ => 0,
    }
}

fn read_db_stats(conn: &Connection, root: &Path) -> Result<DashboardDbStats> {
    let (account_count, trade_account_count, collection_count, row_count, total_cards): (
        i64,
        i64,
        i64,
        i64,
        i64,
    ) = conn.query_row(
        "SELECT
            COUNT(*),
            COALESCE(SUM(CASE WHEN source_type = 'trade' THEN 1 ELSE 0 END), 0),
            COALESCE(SUM(CASE WHEN source_type = 'collection' THEN 1 ELSE 0 END), 0),
            COALESCE(SUM(compact_row_count), 0),
            COALESCE(SUM(CASE WHEN source_type = 'trade' THEN card_count ELSE 0 END), 0)
         FROM accounts",
        [],
        |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?, row.get(4)?)),
    )?;
    let unique_card_count: i64 = conn.query_row(
        "SELECT COUNT(*) FROM cards WHERE card_occurrences > 0",
        [],
        |row| row.get(0),
    )?;
    let db_bytes = database_bytes(root);

    Ok(DashboardDbStats {
        account_count: account_count.max(0) as usize,
        trade_account_count: trade_account_count.max(0) as usize,
        collection_count: collection_count.max(0) as usize,
        row_count: row_count.max(0) as usize,
        total_cards: total_cards.max(0) as usize,
        unique_card_count: unique_card_count.max(0) as usize,
        skipped_count: 0,
        db_bytes,
    })
}

fn file_fingerprint(path: &Path) -> Result<(u64, u128)> {
    let meta = fs::metadata(path).with_context(|| format!("Could not stat {:?}", path))?;
    let modified_ns = meta
        .modified()
        .unwrap_or(SystemTime::UNIX_EPOCH)
        .duration_since(UNIX_EPOCH)
        .unwrap_or(Duration::ZERO)
        .as_nanos();
    Ok((meta.len(), modified_ns))
}

fn modified_ns_to_i64(modified_ns: u128) -> i64 {
    modified_ns.min(i64::MAX as u128) as i64
}

fn database_bytes(root: &Path) -> u64 {
    let cache_dir = dashboard_cache_dir(root);
    ["dashboard.db", "dashboard.db-wal", "dashboard.db-shm"]
        .iter()
        .map(|name| cache_dir.join(name))
        .filter_map(|path| fs::metadata(path).ok())
        .map(|meta| meta.len())
        .sum()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use std::fs;

    fn test_root(label: &str) -> PathBuf {
        std::env::temp_dir().join(format!(
            "carddb_sqlite_test_{}_{label}_{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ))
    }

    #[test]
    fn varint_round_trip_supports_large_ids() {
        let input = vec![0i64, 1, 127, 128, 3611, 65535, 65536, 1_000_000];
        let mut blob = Vec::new();
        encode_card_ids_varint(&input, &mut blob);
        let mut decoded = Vec::new();
        decode_card_ids_varint(&blob, &mut decoded);
        assert_eq!(decoded, input);
    }

    #[test]
    fn sqlite_rebuild_and_incremental_sync_round_trip() {
        let root = test_root("round_trip");
        let _ = fs::remove_dir_all(&root);
        let accounts_dir = root.join("Accounts/Cards/accounts");
        fs::create_dir_all(&accounts_dir).unwrap();
        let doc = json!({
            "deviceAccount": "dev1",
            "metadata": {
                "accountName": "Test",
                "language": "en",
                "shinedust": 1234,
                "balances": { "packHourglasses": 120, "wonderHourglasses": 45, "shopTickets": 88, "lastUpdatedAt": "20261227120000" }
            },
            "pulls": [
                { "timestamp": "2026-05-05 04:53:46", "pack": ["B2", "B2", "A1"], "cards": ["PK_01_000001", "PK_01_000002"] }
            ],
            "tradedCards": { "PK_01_000001": 1 },
            "sharedCards": {}
        });
        fs::write(
            accounts_dir.join("dev1.json"),
            serde_json::to_string_pretty(&doc).unwrap(),
        )
        .unwrap();

        let stats = rebuild_dashboard_db(&root).unwrap();
        assert_eq!(stats.account_count, 1);
        assert_eq!(stats.row_count, 1);
        assert_eq!(stats.total_cards, 2);
        assert_eq!(stats.unique_card_count, 2);

        let summary = export_accounts_summary_payload(&root).unwrap();
        assert_eq!(summary["accounts"][0]["shinedust"], json!(1234));
        assert_eq!(summary["accounts"][0]["metadata"]["language"], json!("en"));
        assert_eq!(summary["accounts"][0]["metadata"]["packHourglasses"], json!(120));
        assert_eq!(summary["accounts"][0]["metadata"]["wonderHourglasses"], json!(45));
        assert_eq!(summary["accounts"][0]["metadata"]["shopTickets"], json!(88));

        let conn_r = open_read_connection(&root).unwrap();
        let page = export_dashboard_rows_page(&conn_r, 0, 10).unwrap();
        assert_eq!(page["rows"][0]["pack"], json!("B2, A1"));
        drop(conn_r);

        let cold = sync_dashboard_db(&root, None).unwrap();
        assert_eq!(cold.dirty_accounts, 0);

        fs::write(
            accounts_dir.join("dev1.json"),
            serde_json::to_string_pretty(&json!({
                "deviceAccount": "dev1",
                "metadata": { "accountName": "Test" },
                "pulls": [
                    { "timestamp": "2026-05-05 04:53:46", "pack": ["B2", "B2", "A1"], "cards": ["PK_01_000001", "PK_01_000002"] },
                    { "timestamp": "2026-05-05 05:00:00", "pack": "A1", "cards": ["PK_01_000003"] }
                ],
                "tradedCards": {},
                "sharedCards": {}
            }))
            .unwrap(),
        )
        .unwrap();

        let warm = sync_dashboard_db(&root, None).unwrap();
        assert_eq!(warm.dirty_accounts, 1);
        assert_eq!(warm.reindexed_accounts, 1);

        let conn = open_read_connection(&root).unwrap();
        let row_count = query_row_total(&conn).unwrap();
        assert_eq!(row_count, 2);
        let stats2 = read_db_stats(&conn, &root).unwrap();
        assert_eq!(stats2.unique_card_count, 3);
        drop(conn);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn sqlite_metadata_only_sync_skips_pull_rescan_after_instance_change() {
        let root = test_root("metadata_only");
        let _ = fs::remove_dir_all(&root);
        let accounts_dir = root.join("Accounts/Cards/accounts");
        fs::create_dir_all(&accounts_dir).unwrap();
        let doc = json!({
            "deviceAccount": "dev1",
            "metadata": { "accountName": "Test", "instance": "1" },
            "pulls": [
                { "timestamp": "2026-05-05 04:53:46", "pack": "A1", "cards": ["PK_01_000001", "PK_01_000002"] }
            ],
            "tradedCards": {},
            "sharedCards": {}
        });
        fs::write(
            accounts_dir.join("dev1.json"),
            serde_json::to_string_pretty(&doc).unwrap(),
        )
        .unwrap();

        rebuild_dashboard_db(&root).unwrap();

        std::thread::sleep(Duration::from_millis(25));
        fs::write(
            accounts_dir.join("dev1.json"),
            serde_json::to_string_pretty(&json!({
                "deviceAccount": "dev1",
                "metadata": { "accountName": "Test", "instance": "5" },
                "pulls": [
                    { "timestamp": "2026-05-05 04:53:46", "pack": "A1", "cards": ["PK_01_000001", "PK_01_000002"] }
                ],
                "tradedCards": {},
                "sharedCards": {}
            }))
            .unwrap(),
        )
        .unwrap();

        let sync = sync_dashboard_db(&root, None).unwrap();
        assert_eq!(sync.dirty_accounts, 1);
        assert_eq!(sync.reindexed_accounts, 1);

        let idle = sync_dashboard_db(&root, None).unwrap();
        assert_eq!(idle.dirty_accounts, 0);
        assert_eq!(idle.reindexed_accounts, 0);
        assert_eq!(idle.removed_accounts, 0);

        let conn = open_read_connection(&root).unwrap();
        let instance: String = conn
            .query_row(
                "SELECT instance FROM accounts WHERE account_key = 'dev1'",
                [],
                |row| row.get(0),
            )
            .unwrap();
        assert_eq!(instance, "5");
        let row_count: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM rows r JOIN accounts a ON a.account_id = r.account_id WHERE a.account_key = 'dev1'",
                [],
                |row| row.get(0),
            )
            .unwrap();
        assert_eq!(row_count, 1);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn incremental_sync_preserves_card_marks_when_new_pulls_are_appended() {
        let root = test_root("marks_with_pull");
        let accounts_dir = root.join("Accounts").join("Cards").join("accounts");
        fs::create_dir_all(&accounts_dir).unwrap();
        let acc_path = accounts_dir.join("dev_marks.json");

        fs::write(
            &acc_path,
            serde_json::to_string_pretty(&json!({
                "deviceAccount": "dev_marks",
                "metadata": { "instance": "1", "packCount": 1 },
                "pulls": [
                    { "timestamp": "2026-05-05 04:53:46", "pack": "A1", "cards": ["PK_01_000001"] }
                ],
                "tradedCards": { "PK_01_000099": 0, "PK_01_000098": false },
                "sharedCards": {}
            }))
            .unwrap(),
        )
        .unwrap();

        rebuild_dashboard_db(&root).unwrap();
        let init_marks = export_account_card_marks_payload(&root).unwrap();
        assert!(init_marks["accounts"].as_array().unwrap().is_empty());

        std::thread::sleep(Duration::from_millis(25));
        fs::write(
            &acc_path,
            serde_json::to_string_pretty(&json!({
                "deviceAccount": "dev_marks",
                "metadata": { "instance": "1", "packCount": 2 },
                "pulls": [
                    { "timestamp": "2026-05-05 04:53:46", "pack": "A1", "cards": ["PK_01_000001"] },
                    { "timestamp": "2026-05-05 05:10:00", "pack": "A1", "cards": ["PK_01_000002"] }
                ],
                "tradedCards": { "PK_01_000001": 1 },
                "sharedCards": { "PK_01_000002": 1 }
            }))
            .unwrap(),
        )
        .unwrap();

        sync_dashboard_db(&root, None).unwrap();

        let marks = export_account_card_marks_payload(&root).unwrap();
        assert_eq!(marks["accounts"].as_array().unwrap().len(), 1);
        assert_eq!(marks["accounts"][0]["deviceAccount"], json!("dev_marks"));
        assert_eq!(
            marks["accounts"][0]["tradedCards"]["PK_01_000001"],
            json!(1)
        );
        assert_eq!(
            marks["accounts"][0]["sharedCards"]["PK_01_000002"],
            json!(1)
        );

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn incremental_sync_catches_edit_to_earlier_pull_when_last_pull_unchanged() {
        let root = test_root("earlier_pull_edit");
        let accounts_dir = root.join("Accounts").join("Cards").join("accounts");
        fs::create_dir_all(&accounts_dir).unwrap();
        let acc_path = accounts_dir.join("dev_edit.json");

        fs::write(
            &acc_path,
            serde_json::to_string_pretty(&json!({
                "deviceAccount": "dev_edit",
                "metadata": { "instance": "1", "packCount": 2 },
                "pulls": [
                    { "timestamp": "2026-05-05 04:53:46", "pack": "A1", "cards": ["PK_01_000001"] },
                    { "timestamp": "2026-05-05 05:00:00", "pack": "A1", "cards": ["PK_01_000002"] }
                ],
                "tradedCards": {},
                "sharedCards": {}
            }))
            .unwrap(),
        )
        .unwrap();

        rebuild_dashboard_db(&root).unwrap();

        // Edit earlier pull [0] while leaving pull [1] untouched and file size >= old size
        std::thread::sleep(Duration::from_millis(25));
        fs::write(
            &acc_path,
            serde_json::to_string_pretty(&json!({
                "deviceAccount": "dev_edit",
                "metadata": { "instance": "1", "packCount": 2 },
                "pulls": [
                    { "timestamp": "2026-05-05 04:53:46", "pack": "A1", "cards": ["PK_01_000099", "PK_01_000100"] },
                    { "timestamp": "2026-05-05 05:00:00", "pack": "A1", "cards": ["PK_01_000002"] }
                ],
                "tradedCards": {},
                "sharedCards": {}
            }))
            .unwrap(),
        )
        .unwrap();

        sync_dashboard_db(&root, None).unwrap();

        let conn = open_read_connection(&root).unwrap();
        let rows = query_rows(&conn, 0, 10, Some("dev_edit"), None).unwrap();
        assert_eq!(rows.len(), 2);
        assert_eq!(
            rows[0]["cardIds"],
            json!(["PK_01_000099", "PK_01_000100"])
        );
        assert_eq!(rows[1]["cardIds"], json!(["PK_01_000002"]));
        let stats = read_db_stats(&conn, &root).unwrap();
        assert_eq!(stats.unique_card_count, 3);
        drop(conn);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn sync_if_dirty_removes_deleted_accounts_and_handles_v3_upgrade() {
        let root = test_root("orphan_and_upgrade");
        let accounts_dir = root.join("Accounts").join("Cards").join("accounts");
        fs::create_dir_all(&accounts_dir).unwrap();
        let acc1 = accounts_dir.join("acc1.json");
        let acc2 = accounts_dir.join("acc2.json");

        fs::write(
            &acc1,
            r#"{"deviceAccount":"acc1","pulls":[{"pack":"A1","cards":["PK_01_000001"]}]}"#,
        )
        .unwrap();
        fs::write(
            &acc2,
            r#"{"deviceAccount":"acc2","pulls":[{"pack":"A1","cards":["PK_01_000002"]}]}"#,
        )
        .unwrap();

        rebuild_dashboard_db(&root).unwrap();

        // Deleting acc2 must be noticed immediately by sync_dashboard_db_if_dirty
        fs::remove_file(&acc2).unwrap();
        assert!(sync_dashboard_db_if_dirty(&root).unwrap());
        let summary = export_accounts_summary_payload(&root).unwrap();
        assert_eq!(summary["accountCount"], json!(1));
        assert_eq!(summary["accounts"][0]["account"], json!("acc1"));

        // Simulating a legacy schema version (v3) triggers rebuild cleanly on ensure_dashboard_db
        let conn = open_connection(&root).unwrap();
        conn.pragma_update(None, "user_version", 3).unwrap();
        drop(conn);
        let ensured = ensure_dashboard_db(&root, None).unwrap();
        assert_eq!(ensured.mode, "full_rebuild");
        assert_eq!(ensured.account_count, 1);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn stream_dashboard_rows_ndjson_matches_wire_format() {
        let root = test_root("stream_wire");
        let accounts_dir = root.join("Accounts").join("Cards").join("accounts");
        fs::create_dir_all(&accounts_dir).unwrap();
        fs::write(
            accounts_dir.join("acc1.json"),
            r#"{"deviceAccount":"acc1","pulls":[{"timestamp":"2026-05-05 04:53:46","pack":"A1","cards":["PK_01_000001","PK_01_000002"]}]}"#,
        )
        .unwrap();

        rebuild_dashboard_db(&root).unwrap();

        let (tx, mut rx) = tokio::sync::mpsc::channel(8);
        stream_dashboard_rows_ndjson(root.clone(), tx).unwrap();
        let mut raw = Vec::new();
        while let Some(chunk) = rx.blocking_recv() {
            raw.extend_from_slice(&chunk.unwrap());
        }
        let line: Value = serde_json::from_slice(raw.trim_ascii_end()).unwrap();
        assert_eq!(line["account"], json!("acc1"));
        assert_eq!(line["pack"], json!("A1"));
        assert_eq!(line["sourcePack"], json!("A1"));
        assert_eq!(line["timestamp"], json!("2026-05-05 04:53:46"));
        assert_eq!(line["cardIds"], json!(["PK_01_000001", "PK_01_000002"]));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn deleting_duplicate_source_file_preserves_remaining_account() {
        let root = test_root("dup_source_key");
        let accounts_dir = root.join("Accounts").join("Cards").join("accounts");
        fs::create_dir_all(&accounts_dir).unwrap();
        let f1 = accounts_dir.join("aaa_primary.json");
        let f2 = accounts_dir.join("bbb_duplicate.json");

        let body = r#"{"deviceAccount":"shared_dev","pulls":[{"pack":"A1","cards":["PK_01_000001"]}]}"#;
        fs::write(&f1, body).unwrap();
        fs::write(&f2, body).unwrap();

        let stats = rebuild_dashboard_db(&root).unwrap();
        assert_eq!(stats.account_count, 1);
        assert_eq!(stats.skipped_count, 1);

        // Removing the skipped duplicate source file should NOT wipe shared_dev if aaa_primary remains
        fs::remove_file(&f2).unwrap();
        sync_dashboard_db(&root, None).unwrap();
        let summary = export_accounts_summary_payload(&root).unwrap();
        assert_eq!(summary["accountCount"], json!(1));
        assert_eq!(summary["accounts"][0]["account"], json!("shared_dev"));

        // Simulating init_schema on an older schema version must refuse to stamp v4 blindly
        let conn = open_connection(&root).unwrap();
        conn.pragma_update(None, "user_version", 3).unwrap();
        assert!(init_schema(&conn).is_err());
        assert_eq!(read_user_version(&conn).unwrap(), 3);
        drop(conn);

        let _ = fs::remove_dir_all(&root);
    }
}
