use crate::error::{Result, SnifLeafError};
use crate::model::{
    HostLogCount, LogEntry, LogEntryOriginal, LogMethodFilter, LogPage, LogPageCursor, LogQueryFilter,
    LogQueryRequest, LogSortKey, LogSummary, ProcessLogCount, RetentionPolicy, SecretFinding,
    StoreStats, TrafficCategory,
};
use base64::Engine as _;
use chrono::{DateTime, NaiveDateTime, TimeZone, Utc};
use rusqlite::types::{Value, ValueRef};
use rusqlite::{params_from_iter, Connection, OptionalExtension, Row};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::Path;
use std::sync::Mutex;

const GRDB_MIGRATIONS: &[&str] = &[
    "createLogEntriesTable",
    "addIndexesToLogEntries",
    "addNocaseSortIndexes",
    "addProcessAttributionToLogEntries",
    "addSecretFindingsToLogEntries",
    "normalizeCanonicalLogEntryColumns",
];

const LIST_COLUMNS_SQL: &str = "id, timestamp, method, url, host, path, queryParams,     requestSize, responseSize, statusCode, latency, request_headers, response_headers,     traffic_category, processName, processId, secretFindingsCount, secretFindingsJSON";

const FULL_COLUMNS_SQL: &str = "id, timestamp, method, url, host, path, queryParams,     requestSize, responseSize, statusCode, latency, request_headers, response_headers,     request_body_content, response_body_content, traffic_category, processName, processId,     secretFindingsCount, secretFindingsJSON";

/// Thread-safe SQLite log storage engine using bundled SQLite.
/// 100% schema-compatible with existing GRDB databases created by SnifLeaf.
pub struct SnifLeafStore {
    conn: Mutex<Connection>,
}

impl SnifLeafStore {
    /// Opens or creates a SQLite database at `path`, configures WAL mode, and runs additive migrations.
    pub fn open<P: AsRef<Path>>(path: P) -> Result<Self> {
        let path_ref = path.as_ref();
        if let Some(parent) = path_ref.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)?;
            }
        }
        let conn = Connection::open(path_ref)?;
        Self::initialize_connection(conn)
    }

    /// Opens an in-memory SQLite database for tests.
    pub fn open_in_memory() -> Result<Self> {
        let conn = Connection::open_in_memory()?;
        Self::initialize_connection(conn)
    }

    fn initialize_connection(conn: Connection) -> Result<Self> {
        conn.execute_batch(
            "PRAGMA journal_mode = WAL;
             PRAGMA synchronous = NORMAL;
             PRAGMA busy_timeout = 5000;
             PRAGMA foreign_keys = ON;",
        )?;
        migrate_schema(&conn)?;
        Ok(Self {
            conn: Mutex::new(conn),
        })
    }

    fn lock_conn(&self) -> Result<std::sync::MutexGuard<'_, Connection>> {
        self.conn.lock().map_err(|_| SnifLeafError::LockPoisoned)
    }

    /// Inserts a single log entry and returns the saved entry with its assigned ID.
    pub fn insert(&self, entry: &LogEntry) -> Result<LogEntry> {
        let conn = self.lock_conn()?;
        insert_one(&conn, entry)
    }

    /// Inserts a batch of log entries inside one SQLite transaction.
    pub fn insert_batch(&self, entries: &[LogEntry]) -> Result<Vec<LogEntry>> {
        if entries.is_empty() {
            return Ok(Vec::new());
        }
        let mut conn = self.lock_conn()?;
        let tx = conn.transaction()?;
        let mut saved = Vec::with_capacity(entries.len());
        for entry in entries {
            saved.push(insert_one(&tx, entry)?);
        }
        tx.commit()?;
        Ok(saved)
    }

    /// Fetches one page of body-omitted summary rows matching the query filter and sort order.
    pub fn fetch_logs(&self, req: &LogQueryRequest) -> Result<LogPage> {
        let conn = self.lock_conn()?;
        let limit = req.limit.max(1);
        let (mut where_parts, mut params) = build_filter_where(&req.search_text, req.host.as_deref(), &req.filter);

        let use_keyset = req.sort.key == LogSortKey::Time && req.cursor.is_some();
        if let Some(cursor) = req.cursor {
            if use_keyset {
                let ts_str = format_timestamp_ms(cursor.timestamp_ms);
                if req.sort.ascending {
                    where_parts.push("(timestamp > ? OR (timestamp = ? AND id > ?))".to_string());
                } else {
                    where_parts.push("(timestamp < ? OR (timestamp = ? AND id < ?))".to_string());
                }
                params.push(Value::Text(ts_str.clone()));
                params.push(Value::Text(ts_str));
                params.push(Value::Integer(cursor.id));
            }
        }

        let where_sql = if where_parts.is_empty() {
            String::new()
        } else {
            format!("WHERE {}", where_parts.join(" AND "))
        };
        let order_sql = build_order_by(req.sort.key, req.sort.ascending);

        let sql = if use_keyset {
            params.push(Value::Integer(limit));
            format!("SELECT {LIST_COLUMNS_SQL} FROM log_entries {where_sql} ORDER BY {order_sql} LIMIT ?")
        } else {
            params.push(Value::Integer(limit));
            params.push(Value::Integer(req.offset.max(0)));
            format!("SELECT {LIST_COLUMNS_SQL} FROM log_entries {where_sql} ORDER BY {order_sql} LIMIT ? OFFSET ?")
        };

        let mut stmt = conn.prepare(&sql)?;
        let rows = stmt
            .query_map(params_from_iter(params), row_to_summary_log_entry)?
            .collect::<std::result::Result<Vec<_>, _>>()?;

        let next_cursor = if req.sort.key == LogSortKey::Time && (rows.len() as i64) == limit {
            rows.last().and_then(|last| {
                last.id.map(|id| LogPageCursor {
                    timestamp_ms: last.timestamp_ms,
                    id,
                })
            })
        } else {
            None
        };

        Ok(LogPage {
            items: rows,
            next_cursor,
        })
    }

    /// Fetches one full log entry including request and response body blobs.
    pub fn fetch_log_by_id(&self, id: i64) -> Result<Option<LogEntry>> {
        let conn = self.lock_conn()?;
        let sql = format!("SELECT {FULL_COLUMNS_SQL} FROM log_entries WHERE id = ?");
        let entry = conn
            .query_row(&sql, [id], row_to_full_log_entry)
            .optional()?;
        Ok(entry)
    }

    /// Fetches full log entries for a list of IDs, preserving the requested order.
    pub fn fetch_logs_by_ids(&self, ids: &[i64]) -> Result<Vec<LogEntry>> {
        if ids.is_empty() {
            return Ok(Vec::new());
        }
        let conn = self.lock_conn()?;
        let placeholders = vec!["?"; ids.len()].join(", ");
        let sql = format!("SELECT {FULL_COLUMNS_SQL} FROM log_entries WHERE id IN ({placeholders})");
        let params: Vec<Value> = ids.iter().map(|id| Value::Integer(*id)).collect();

        let mut stmt = conn.prepare(&sql)?;
        let fetched = stmt
            .query_map(params_from_iter(params), row_to_full_log_entry)?
            .collect::<std::result::Result<Vec<_>, _>>()?;

        let mut by_id: HashMap<i64, LogEntry> = HashMap::with_capacity(fetched.len());
        for item in fetched {
            if let Some(id) = item.id {
                by_id.insert(id, item);
            }
        }

        let mut ordered = Vec::with_capacity(ids.len());
        for id in ids {
            if let Some(entry) = by_id.remove(id) {
                ordered.push(entry);
            }
        }
        Ok(ordered)
    }

    /// Counts stored logs matching the given search text, host, and filter.
    pub fn fetch_logs_count(
        &self,
        search_text: &str,
        host: Option<&str>,
        filter: &LogQueryFilter,
    ) -> Result<i64> {
        let conn = self.lock_conn()?;
        let (where_parts, params) = build_filter_where(search_text, host, filter);
        let where_sql = if where_parts.is_empty() {
            String::new()
        } else {
            format!("WHERE {}", where_parts.join(" AND "))
        };
        let sql = format!("SELECT COUNT(*) FROM log_entries {where_sql}");
        let count: i64 = conn.query_row(&sql, params_from_iter(params), |r| r.get(0))?;
        Ok(count)
    }

    /// Computes summary counts by status class and mean latency across all stored logs.
    pub fn fetch_summary(&self) -> Result<LogSummary> {
        let conn = self.lock_conn()?;
        let summary = conn.query_row(
            "SELECT
                COUNT(*) AS totalCount,
                COALESCE(SUM(CASE WHEN statusCode >= 200 AND statusCode < 300 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN statusCode >= 300 AND statusCode < 400 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN statusCode >= 400 AND statusCode < 500 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN statusCode >= 500 AND statusCode < 600 THEN 1 ELSE 0 END), 0),
                COALESCE(AVG(latency), 0.0)
             FROM log_entries",
            [],
            |row| {
                Ok(LogSummary {
                    total_count: row.get(0)?,
                    success_count: row.get(1)?,
                    redirect_count: row.get(2)?,
                    client_error_count: row.get(3)?,
                    server_error_count: row.get(4)?,
                    average_latency: row.get(5)?,
                })
            },
        )?;
        Ok(summary)
    }

    /// Returns the hosts with the most stored logs, most first.
    pub fn fetch_top_hosts(&self, limit: i64) -> Result<Vec<HostLogCount>> {
        let conn = self.lock_conn()?;
        let mut stmt = conn.prepare(
            "SELECT host, COUNT(*) AS cnt
             FROM log_entries
             WHERE host IS NOT NULL AND TRIM(host) != ''
             GROUP BY host
             ORDER BY cnt DESC, host COLLATE NOCASE ASC
             LIMIT ?",
        )?;
        let rows = stmt
            .query_map([limit.max(1)], |row| {
                Ok(HostLogCount {
                    host: row.get(0)?,
                    count: row.get(1)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    /// Returns the source apps/processes with the most stored logs, most first.
    pub fn fetch_top_processes(&self, limit: i64) -> Result<Vec<ProcessLogCount>> {
        let conn = self.lock_conn()?;
        let mut stmt = conn.prepare(
            "SELECT processName, COUNT(*) AS cnt
             FROM log_entries
             WHERE processName IS NOT NULL AND TRIM(processName) != ''
             GROUP BY processName
             ORDER BY cnt DESC, processName COLLATE NOCASE ASC
             LIMIT ?",
        )?;
        let rows = stmt
            .query_map([limit.max(1)], |row| {
                Ok(ProcessLogCount {
                    process_name: row.get(0)?,
                    count: row.get(1)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    /// Deletes logs by ID inside a transaction and returns the removed full rows for undo.
    pub fn delete_logs(&self, ids: &[i64]) -> Result<Vec<LogEntry>> {
        if ids.is_empty() {
            return Ok(Vec::new());
        }
        let mut conn = self.lock_conn()?;
        let tx = conn.transaction()?;
        let placeholders = vec!["?"; ids.len()].join(", ");
        let params: Vec<Value> = ids.iter().map(|id| Value::Integer(*id)).collect();

        let select_sql = format!("SELECT {FULL_COLUMNS_SQL} FROM log_entries WHERE id IN ({placeholders})");
        let deleted = {
            let mut stmt = tx.prepare(&select_sql)?;
            let rows = stmt
                .query_map(params_from_iter(params.clone()), row_to_full_log_entry)?
                .collect::<std::result::Result<Vec<_>, _>>()?;
            rows
        };

        let delete_orig_sql = format!("DELETE FROM log_entry_originals WHERE log_entry_id IN ({placeholders})");
        tx.execute(&delete_orig_sql, params_from_iter(params.clone()))?;
        let delete_sql = format!("DELETE FROM log_entries WHERE id IN ({placeholders})");
        tx.execute(&delete_sql, params_from_iter(params))?;
        tx.commit()?;
        Ok(deleted)
    }

    /// Restores previously deleted log entries back into storage, keeping original IDs.
    pub fn restore_logs(&self, entries: &[LogEntry]) -> Result<()> {
        if entries.is_empty() {
            return Ok(());
        }
        let mut conn = self.lock_conn()?;
        let tx = conn.transaction()?;
        for entry in entries {
            insert_one(&tx, entry)?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Deletes every row in `log_entries`.
    pub fn delete_all(&self) -> Result<()> {
        let conn = self.lock_conn()?;
        conn.execute("DELETE FROM log_entry_originals", [])?;
        conn.execute("DELETE FROM log_entries", [])?;
        Ok(())
    }

    /// Deletes logs older than `max_age_days` and trims oldest rows beyond `max_row_count`.
    pub fn apply_retention(&self, policy: RetentionPolicy) -> Result<i64> {
        let mut conn = self.lock_conn()?;
        let tx = conn.transaction()?;
        let mut removed: i64 = 0;

        if policy.max_age_days > 0 {
            let now_ms = policy.now_ms.unwrap_or_else(|| Utc::now().timestamp_millis());
            let cutoff_ms = now_ms - (policy.max_age_days * 86_400 * 1_000);
            let cutoff_str = format_timestamp_ms(cutoff_ms);
            let count = tx.execute("DELETE FROM log_entries WHERE timestamp < ?", [cutoff_str])?;
            removed += count as i64;
        }

        if policy.max_row_count > 0 {
            let total: i64 = tx.query_row("SELECT COUNT(*) FROM log_entries", [], |r| r.get(0))?;
            let excess = total - policy.max_row_count;
            if excess > 0 {
                let count = tx.execute(
                    "DELETE FROM log_entries
                     WHERE id IN (
                         SELECT id FROM log_entries
                         ORDER BY timestamp ASC, id ASC
                         LIMIT ?
                     )",
                    [excess],
                )?;
                removed += count as i64;
            }
        }

        if removed > 0 {
            tx.execute(
                "DELETE FROM log_entry_originals WHERE log_entry_id NOT IN (SELECT id FROM log_entries)",
                [],
            )?;
        }

        tx.commit()?;
        Ok(removed)
    }

    /// Returns high-level storage counts and per-category breakdown.
    pub fn stats(&self) -> Result<StoreStats> {
        let conn = self.lock_conn()?;
        let (total_rows, distinct_hosts, distinct_processes, rows_with_secrets): (i64, i64, i64, i64) =
            conn.query_row(
                "SELECT
                    COUNT(*),
                    COUNT(DISTINCT CASE WHEN host IS NOT NULL AND TRIM(host) != '' THEN host END),
                    COUNT(DISTINCT CASE WHEN processName IS NOT NULL AND TRIM(processName) != '' THEN processName END),
                    COALESCE(SUM(CASE WHEN secretFindingsCount > 0 THEN 1 ELSE 0 END), 0)
                 FROM log_entries",
                [],
                |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?)),
            )?;

        let mut stmt = conn.prepare(
            "SELECT traffic_category, COUNT(*) FROM log_entries GROUP BY traffic_category",
        )?;
        let mut category_counts = BTreeMap::new();
        let rows = stmt.query_map([], |row| {
            let cat: String = row.get(0)?;
            let cnt: i64 = row.get(1)?;
            Ok((cat, cnt))
        })?;
        for item in rows {
            let (cat, cnt) = item?;
            category_counts.insert(cat, cnt);
        }

        Ok(StoreStats {
            total_rows,
            distinct_hosts,
            distinct_processes,
            rows_with_secrets,
            category_counts,
        })
    }

    /// Saves a local-only unredacted copy for one log entry when the user opts into keeping originals.
    pub fn save_original(&self, original: &LogEntryOriginal) -> Result<()> {
        let conn = self.lock_conn()?;
        let req_body = decode_optional_base64(original.request_body_base64.as_deref())?;
        let res_body = decode_optional_base64(original.response_body_base64.as_deref())?;
        let saved_at = format_timestamp_ms(original.saved_at_ms);
        conn.execute(
            "INSERT OR REPLACE INTO log_entry_originals (
                log_entry_id, url, request_headers, response_headers,
                request_body_content, response_body_content, saved_at
            ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            rusqlite::params![
                original.log_entry_id,
                original.url,
                original.request_headers,
                original.response_headers,
                req_body,
                res_body,
                saved_at,
            ],
        )?;
        Ok(())
    }

    /// Fetches the local-only unredacted copy for one log entry, if present.
    pub fn fetch_original(&self, log_entry_id: i64) -> Result<Option<LogEntryOriginal>> {
        let conn = self.lock_conn()?;
        let row = conn
            .query_row(
                "SELECT log_entry_id, url, request_headers, response_headers,
                        request_body_content, response_body_content, saved_at
                 FROM log_entry_originals
                 WHERE log_entry_id = ?",
                [log_entry_id],
                |row| {
                    let req_blob: Option<Vec<u8>> = row.get(4)?;
                    let res_blob: Option<Vec<u8>> = row.get(5)?;
                    let saved_at_val = row.get_ref(6)?;
                    Ok(LogEntryOriginal {
                        log_entry_id: row.get(0)?,
                        url: row.get(1)?,
                        request_headers: row.get(2)?,
                        response_headers: row.get(3)?,
                        request_body_base64: req_blob
                            .map(|b| base64::engine::general_purpose::STANDARD.encode(b)),
                        response_body_base64: res_blob
                            .map(|b| base64::engine::general_purpose::STANDARD.encode(b)),
                        saved_at_ms: parse_timestamp_cell(saved_at_val),
                    })
                },
            )
            .optional()?;
        Ok(row)
    }

    /// Deletes every stored local original while keeping masked log entries intact.
    pub fn delete_all_originals(&self) -> Result<i64> {
        let conn = self.lock_conn()?;
        let count = conn.execute("DELETE FROM log_entry_originals", [])?;
        Ok(count as i64)
    }
}

fn migrate_schema(conn: &Connection) -> Result<()> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS log_entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            timestamp DATETIME NOT NULL,
            method TEXT NOT NULL,
            url TEXT NOT NULL,
            host TEXT NOT NULL,
            path TEXT,
            queryParams TEXT,
            requestSize INTEGER NOT NULL,
            responseSize INTEGER NOT NULL,
            statusCode INTEGER NOT NULL,
            latency DOUBLE NOT NULL,
            request_headers TEXT,
            response_headers TEXT,
            request_body_content BLOB,
            response_body_content BLOB,
            traffic_category TEXT NOT NULL COLLATE NOCASE,
            processName TEXT,
            processId INTEGER,
            secretFindingsCount INTEGER NOT NULL DEFAULT 0,
            secretFindingsJSON TEXT
        );",
    )?;

    // Inspect existing columns so pre-existing GRDB databases upgrade additively with zero data loss.
    let mut existing_cols = table_columns(conn, "log_entries")?;
    let legacy_renames = [
        ("requestHeaders", "request_headers"),
        ("responseHeaders", "response_headers"),
        ("requestBodyContent", "request_body_content"),
        ("responseBodyContent", "response_body_content"),
        ("trafficCategory", "traffic_category"),
    ];
    for (legacy, canonical) in legacy_renames {
        if existing_cols.contains(legacy) && !existing_cols.contains(canonical) {
            conn.execute(
                &format!("ALTER TABLE log_entries RENAME COLUMN \"{legacy}\" TO \"{canonical}\""),
                [],
            )?;
            existing_cols.remove(legacy);
            existing_cols.insert(canonical.to_string());
        }
    }
    if !existing_cols.contains("processName") {
        conn.execute("ALTER TABLE log_entries ADD COLUMN processName TEXT", [])?;
    }
    if !existing_cols.contains("processId") {
        conn.execute("ALTER TABLE log_entries ADD COLUMN processId INTEGER", [])?;
    }
    if !existing_cols.contains("secretFindingsCount") {
        conn.execute(
            "ALTER TABLE log_entries ADD COLUMN secretFindingsCount INTEGER NOT NULL DEFAULT 0",
            [],
        )?;
    }
    if !existing_cols.contains("secretFindingsJSON") {
        conn.execute("ALTER TABLE log_entries ADD COLUMN secretFindingsJSON TEXT", [])?;
    }

    conn.execute_batch(
        "CREATE UNIQUE INDEX IF NOT EXISTS idx_logEntries_timestamp_id ON log_entries (timestamp DESC, id DESC);
         CREATE INDEX IF NOT EXISTS idx_log_entries_url ON log_entries (url);
         CREATE INDEX IF NOT EXISTS idx_log_entries_host ON log_entries (host);
         CREATE INDEX IF NOT EXISTS idx_log_entries_path ON log_entries (path);
         CREATE INDEX IF NOT EXISTS idx_log_entries_method ON log_entries (method);
         CREATE INDEX IF NOT EXISTS idx_log_entries_statusCode ON log_entries (statusCode);
         CREATE INDEX IF NOT EXISTS idx_log_entries_latency ON log_entries (latency);
         CREATE INDEX IF NOT EXISTS idx_log_entries_queryParams ON log_entries (queryParams);
         CREATE INDEX IF NOT EXISTS idx_log_entries_requestSize ON log_entries (requestSize);
         CREATE INDEX IF NOT EXISTS idx_log_entries_responseSize ON log_entries (responseSize);
         CREATE INDEX IF NOT EXISTS idx_log_entries_host_nocase_id ON log_entries (host COLLATE NOCASE, id);
         CREATE INDEX IF NOT EXISTS idx_log_entries_path_nocase_id ON log_entries (path COLLATE NOCASE, id);
         CREATE INDEX IF NOT EXISTS idx_log_entries_method_nocase_id ON log_entries (method COLLATE NOCASE, id);
         CREATE INDEX IF NOT EXISTS idx_log_entries_status_timestamp_id ON log_entries (statusCode, timestamp DESC, id DESC);
         CREATE INDEX IF NOT EXISTS idx_log_entries_processName_nocase_id ON log_entries (processName COLLATE NOCASE, id);
         CREATE INDEX IF NOT EXISTS idx_log_entries_secretFindingsCount_timestamp_id ON log_entries (secretFindingsCount, timestamp DESC, id DESC);
         CREATE TABLE IF NOT EXISTS log_entry_originals (
             log_entry_id INTEGER PRIMARY KEY,
             url TEXT NOT NULL,
             request_headers TEXT,
             response_headers TEXT,
             request_body_content BLOB,
             response_body_content BLOB,
             saved_at TEXT NOT NULL
         );
         CREATE TABLE IF NOT EXISTS grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY);",
    )?;

    for migration in GRDB_MIGRATIONS {
        conn.execute(
            "INSERT OR IGNORE INTO grdb_migrations (identifier) VALUES (?)",
            [migration],
        )?;
    }

    Ok(())
}

fn table_columns(conn: &Connection, table: &str) -> Result<HashSet<String>> {
    let mut stmt = conn.prepare(&format!("PRAGMA table_info({table})"))?;
    let cols = stmt
        .query_map([], |row| row.get::<_, String>(1))?
        .collect::<std::result::Result<HashSet<_>, _>>()?;
    Ok(cols)
}

fn insert_one(conn: &Connection, entry: &LogEntry) -> Result<LogEntry> {
    let ts_str = format_timestamp_ms(entry.timestamp_ms);
    let host = entry.host.as_deref().unwrap_or("");
    let req_body = decode_optional_base64(entry.request_body_base64.as_deref())?;
    let res_body = decode_optional_base64(entry.response_body_base64.as_deref())?;
    let findings_json = if entry.secret_findings.is_empty() {
        None
    } else {
        Some(serde_json::to_string(&entry.secret_findings)?)
    };
    let findings_count = if entry.secret_findings.is_empty() {
        entry.secret_findings_count
    } else {
        entry.secret_findings.len() as i64
    };

    let assigned_id = if let Some(explicit_id) = entry.id {
        conn.execute(
            "INSERT OR REPLACE INTO log_entries (
                id, timestamp, method, url, host, path, queryParams,
                requestSize, responseSize, statusCode, latency,
                request_headers, response_headers, request_body_content, response_body_content,
                traffic_category, processName, processId, secretFindingsCount, secretFindingsJSON
            ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18, ?19, ?20)",
            rusqlite::params![
                explicit_id,
                ts_str,
                entry.method,
                entry.url,
                host,
                entry.path,
                entry.query_params,
                entry.request_size,
                entry.response_size,
                entry.status_code,
                entry.latency,
                entry.request_headers,
                entry.response_headers,
                req_body,
                res_body,
                entry.traffic_category.as_str(),
                entry.process_name,
                entry.process_id,
                findings_count,
                findings_json,
            ],
        )?;
        explicit_id
    } else {
        conn.execute(
            "INSERT INTO log_entries (
                timestamp, method, url, host, path, queryParams,
                requestSize, responseSize, statusCode, latency,
                request_headers, response_headers, request_body_content, response_body_content,
                traffic_category, processName, processId, secretFindingsCount, secretFindingsJSON
            ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18, ?19)",
            rusqlite::params![
                ts_str,
                entry.method,
                entry.url,
                host,
                entry.path,
                entry.query_params,
                entry.request_size,
                entry.response_size,
                entry.status_code,
                entry.latency,
                entry.request_headers,
                entry.response_headers,
                req_body,
                res_body,
                entry.traffic_category.as_str(),
                entry.process_name,
                entry.process_id,
                findings_count,
                findings_json,
            ],
        )?;
        conn.last_insert_rowid()
    };

    let mut saved = entry.clone();
    saved.id = Some(assigned_id);
    saved.secret_findings_count = findings_count;
    Ok(saved)
}

fn build_filter_where(
    search_text: &str,
    host: Option<&str>,
    filter: &LogQueryFilter,
) -> (Vec<String>, Vec<Value>) {
    let mut parts = Vec::new();
    let mut params = Vec::new();

    let trimmed_search = search_text.trim();
    if !trimmed_search.is_empty() {
        let pattern = format!("%{trimmed_search}%");
        if filter.search_bodies {
            parts.push(
                "(url LIKE ? COLLATE NOCASE OR host LIKE ? COLLATE NOCASE OR path LIKE ? COLLATE NOCASE                  OR method LIKE ? COLLATE NOCASE OR queryParams LIKE ? COLLATE NOCASE OR processName LIKE ? COLLATE NOCASE                  OR CAST(request_body_content AS TEXT) LIKE ? COLLATE NOCASE OR CAST(response_body_content AS TEXT) LIKE ? COLLATE NOCASE)"
                    .to_string(),
            );
            for _ in 0..8 {
                params.push(Value::Text(pattern.clone()));
            }
        } else {
            parts.push(
                "(url LIKE ? COLLATE NOCASE OR host LIKE ? COLLATE NOCASE OR path LIKE ? COLLATE NOCASE                  OR method LIKE ? COLLATE NOCASE OR queryParams LIKE ? COLLATE NOCASE OR processName LIKE ? COLLATE NOCASE)"
                    .to_string(),
            );
            for _ in 0..6 {
                params.push(Value::Text(pattern.clone()));
            }
        }
    }

    if let Some(h) = host.map(str::trim).filter(|s| !s.is_empty()) {
        parts.push("host = ? COLLATE NOCASE".to_string());
        params.push(Value::Text(h.to_string()));
    }

    if !filter.methods.is_empty() {
        let mut named = Vec::new();
        let mut has_other = false;
        for m in &filter.methods {
            if *m == LogMethodFilter::Other {
                has_other = true;
            } else if !named.contains(&m.as_str()) {
                named.push(m.as_str());
            }
        }

        let mut method_terms = Vec::new();
        if !named.is_empty() {
            let ph = vec!["?"; named.len()].join(", ");
            method_terms.push(format!("UPPER(method) IN ({ph})"));
            for m in named {
                params.push(Value::Text(m.to_string()));
            }
        }
        if has_other {
            let ph = vec!["?"; LogMethodFilter::NAMED_METHODS.len()].join(", ");
            method_terms.push(format!("UPPER(method) NOT IN ({ph})"));
            for m in LogMethodFilter::NAMED_METHODS {
                params.push(Value::Text(m.to_string()));
            }
        }
        if !method_terms.is_empty() {
            parts.push(format!("({})", method_terms.join(" OR ")));
        }
    }

    if !filter.status_classes.is_empty() {
        let mut status_terms = Vec::new();
        for cls in &filter.status_classes {
            status_terms.push("(statusCode >= ? AND statusCode < ?)".to_string());
            params.push(Value::Integer(cls.lower_bound()));
            params.push(Value::Integer(cls.upper_bound()));
        }
        parts.push(format!("({})", status_terms.join(" OR ")));
    }

    if let Some(proc_name) = filter.normalized_process_name() {
        parts.push("processName = ? COLLATE NOCASE".to_string());
        params.push(Value::Text(proc_name.to_string()));
    }

    if let Some(cat) = filter.category {
        parts.push("traffic_category = ? COLLATE NOCASE".to_string());
        params.push(Value::Text(cat.as_str().to_string()));
    }

    if filter.has_secrets {
        parts.push("secretFindingsCount > 0".to_string());
    }

    (parts, params)
}

fn build_order_by(key: LogSortKey, ascending: bool) -> String {
    let dir = if ascending { "ASC" } else { "DESC" };
    match key {
        LogSortKey::Time => format!("timestamp {dir}, id {dir}"),
        LogSortKey::Method => format!("method COLLATE NOCASE {dir}, id {dir}"),
        LogSortKey::Status => format!("statusCode {dir}, id {dir}"),
        LogSortKey::ProcessName => format!("processName COLLATE NOCASE {dir}, id {dir}"),
        LogSortKey::Host => format!("host COLLATE NOCASE {dir}, id {dir}"),
        LogSortKey::Path => format!("path COLLATE NOCASE {dir}, id {dir}"),
        LogSortKey::Latency => format!("latency {dir}, id {dir}"),
        LogSortKey::RequestSize => format!("requestSize {dir}, id {dir}"),
        LogSortKey::ResponseSize => format!("responseSize {dir}, id {dir}"),
    }
}

fn row_to_summary_log_entry(row: &Row<'_>) -> rusqlite::Result<LogEntry> {
    let timestamp_ms = parse_timestamp_cell(row.get_ref(1)?);
    let category_str: String = row.get(13)?;
    let findings_count: i64 = row.get::<_, Option<i64>>(16)?.unwrap_or(0);
    let findings_json: Option<String> = row.get(17)?;
    let findings = parse_findings_json(findings_json.as_deref());

    Ok(LogEntry {
        id: row.get(0)?,
        timestamp_ms,
        method: row.get(2)?,
        url: row.get(3)?,
        host: row.get(4)?,
        path: row.get(5)?,
        query_params: row.get(6)?,
        request_size: row.get(7)?,
        response_size: row.get(8)?,
        status_code: row.get(9)?,
        latency: row.get(10)?,
        request_headers: row.get(11)?,
        response_headers: row.get(12)?,
        request_body_base64: None,
        response_body_base64: None,
        traffic_category: TrafficCategory::from_str_compat(&category_str),
        process_name: row.get(14)?,
        process_id: row.get(15)?,
        secret_findings_count: findings_count,
        secret_findings: findings,
    })
}

fn row_to_full_log_entry(row: &Row<'_>) -> rusqlite::Result<LogEntry> {
    let timestamp_ms = parse_timestamp_cell(row.get_ref(1)?);
    let req_bytes: Option<Vec<u8>> = row.get(13)?;
    let res_bytes: Option<Vec<u8>> = row.get(14)?;
    let category_str: String = row.get(15)?;
    let findings_count: i64 = row.get::<_, Option<i64>>(18)?.unwrap_or(0);
    let findings_json: Option<String> = row.get(19)?;
    let findings = parse_findings_json(findings_json.as_deref());

    Ok(LogEntry {
        id: row.get(0)?,
        timestamp_ms,
        method: row.get(2)?,
        url: row.get(3)?,
        host: row.get(4)?,
        path: row.get(5)?,
        query_params: row.get(6)?,
        request_size: row.get(7)?,
        response_size: row.get(8)?,
        status_code: row.get(9)?,
        latency: row.get(10)?,
        request_headers: row.get(11)?,
        response_headers: row.get(12)?,
        request_body_base64: req_bytes.map(|b| base64::engine::general_purpose::STANDARD.encode(b)),
        response_body_base64: res_bytes.map(|b| base64::engine::general_purpose::STANDARD.encode(b)),
        traffic_category: TrafficCategory::from_str_compat(&category_str),
        process_name: row.get(16)?,
        process_id: row.get(17)?,
        secret_findings_count: findings_count,
        secret_findings: findings,
    })
}

fn parse_findings_json(raw: Option<&str>) -> Vec<SecretFinding> {
    let Some(s) = raw else {
        return Vec::new();
    };
    if s.is_empty() {
        return Vec::new();
    }
    serde_json::from_str(s).unwrap_or_default()
}

fn decode_optional_base64(input: Option<&str>) -> Result<Option<Vec<u8>>> {
    let Some(s) = input else {
        return Ok(None);
    };
    let bytes = base64::engine::general_purpose::STANDARD
        .decode(s)
        .map_err(|e| SnifLeafError::InvalidInput(format!("Invalid base64 body: {e}")))?;
    Ok(Some(bytes))
}

/// Formats UTC milliseconds in GRDB's exact SQLite datetime format: `YYYY-MM-DD HH:MM:SS.SSS`.
pub fn format_timestamp_ms(timestamp_ms: i64) -> String {
    let dt = Utc
        .timestamp_millis_opt(timestamp_ms)
        .single()
        .unwrap_or_else(|| DateTime::from_timestamp(0, 0).unwrap());
    dt.format("%Y-%m-%d %H:%M:%S%.3f").to_string()
}

fn parse_timestamp_cell(val: ValueRef<'_>) -> i64 {
    match val {
        ValueRef::Text(bytes) => {
            let s = String::from_utf8_lossy(bytes);
            parse_timestamp_str(&s)
        }
        ValueRef::Integer(i) => {
            // Heuristic: values > 10^12 are already milliseconds, otherwise seconds.
            if i.abs() >= 1_000_000_000_000 {
                i
            } else {
                i * 1_000
            }
        }
        ValueRef::Real(f) => (f * 1_000.0).round() as i64,
        _ => 0,
    }
}

pub fn parse_timestamp_str(s: &str) -> i64 {
    let trimmed = s.trim();
    if let Ok(naive) = NaiveDateTime::parse_from_str(trimmed, "%Y-%m-%d %H:%M:%S%.f") {
        return Utc.from_utc_datetime(&naive).timestamp_millis();
    }
    if let Ok(naive) = NaiveDateTime::parse_from_str(trimmed, "%Y-%m-%d %H:%M:%S") {
        return Utc.from_utc_datetime(&naive).timestamp_millis();
    }
    if let Ok(dt) = DateTime::parse_from_rfc3339(trimmed) {
        return dt.timestamp_millis();
    }
    if let Ok(naive) = NaiveDateTime::parse_from_str(trimmed, "%Y-%m-%dT%H:%M:%S%.f") {
        return Utc.from_utc_datetime(&naive).timestamp_millis();
    }
    0

}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn migrates_legacy_camelcase_columns_to_canonical_grdb_schema() {
        let dir = std::env::temp_dir().join(format!("snifleaf_legacy_col_test_{}", std::process::id()));
        let _ = std::fs::create_dir_all(&dir);
        let db_path = dir.join("legacy.sqlite3");
        let _ = std::fs::remove_file(&db_path);

        {
            let conn = Connection::open(&db_path).unwrap();
            conn.execute_batch(
                "CREATE TABLE log_entries (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    timestamp DATETIME NOT NULL,
                    method TEXT NOT NULL,
                    url TEXT NOT NULL,
                    host TEXT NOT NULL,
                    path TEXT,
                    queryParams TEXT,
                    requestSize INTEGER NOT NULL,
                    responseSize INTEGER NOT NULL,
                    statusCode INTEGER NOT NULL,
                    latency DOUBLE NOT NULL,
                    requestHeaders TEXT,
                    responseHeaders TEXT,
                    requestBodyContent BLOB,
                    responseBodyContent BLOB,
                    trafficCategory TEXT NOT NULL COLLATE NOCASE,
                    processName TEXT,
                    processId INTEGER,
                    secretFindingsCount INTEGER NOT NULL DEFAULT 0,
                    secretFindingsJSON TEXT
                );
                INSERT INTO log_entries (
                    timestamp, method, url, host, path, requestSize, responseSize,
                    statusCode, latency, requestHeaders, responseHeaders,
                    requestBodyContent, responseBodyContent, trafficCategory
                ) VALUES (
                    '2026-12-26 10:00:00.000', 'POST', 'https://api.example.com/v1/chat',
                    'api.example.com', '/v1/chat', 12, 24, 200, 0.25,
                    '{\"Content-Type\":\"application/json\"}', '{}',
                    CAST('{\"hello\":\"world\"}' AS BLOB), CAST('{\"ok\":true}' AS BLOB),
                    'API'
                );",
            )
            .unwrap();
        }

        let store = SnifLeafStore::open(&db_path).unwrap();
        let stats = store.stats().unwrap();
        assert_eq!(stats.total_rows, 1);
        assert_eq!(stats.category_counts.get("API").copied(), Some(1));

        let mut filter = LogQueryFilter::default();
        filter.category = Some(TrafficCategory::Api);
        filter.search_bodies = true;
        let page = store
            .fetch_logs(&LogQueryRequest {
                search_text: "hello".to_string(),
                host: None,
                filter,
                ..LogQueryRequest::default()
            })
            .unwrap();
        assert_eq!(page.items.len(), 1);
        assert_eq!(page.items[0].traffic_category, TrafficCategory::Api);

        let full = store.fetch_log_by_id(page.items[0].id.unwrap()).unwrap().unwrap();
        assert!(full.request_body_base64.is_some());
        assert!(full.response_body_base64.is_some());

        let _ = std::fs::remove_file(&db_path);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
