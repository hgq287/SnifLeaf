use crate::model::LogEntryOriginal;
use crate::category::CategoryEngine;
use crate::model::{
    LogEntry, LogQueryFilter, LogQueryRequest, RetentionPolicy, SecretLocation,
};
use crate::secrets::{SecretEngine, DEFAULT_MAX_BODY_SCAN_BYTES};
use crate::storage::SnifLeafStore;
use crate::CORE_VERSION;
use serde::{Deserialize, Serialize};
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::ptr;

/// Opaque handle combining CategoryEngine and SecretEngine.
pub struct SnifLeafEngineHandle {
    category: CategoryEngine,
    secrets: SecretEngine,
}

/// Opaque handle wrapping a thread-safe SQLite SnifLeafStore.
pub struct SnifLeafStoreHandle {
    store: SnifLeafStore,
}

#[derive(Serialize)]
struct OkResponse<T: Serialize> {
    ok: bool,
    data: T,
}

#[derive(Serialize)]
struct ErrResponse {
    ok: bool,
    error: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ScanTextRequest {
    text: String,
    location: SecretLocation,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct CountQueryRequest {
    #[serde(default)]
    search_text: String,
    #[serde(default)]
    host: Option<String>,
    #[serde(default)]
    filter: LogQueryFilter,
}

fn to_c_string(s: String) -> *mut c_char {
    match CString::new(s) {
        Ok(c) => c.into_raw(),
        Err(_) => {
            let fallback = r#"{"ok":false,"error":"Response contained interior NUL byte"}"#;
            CString::new(fallback).unwrap().into_raw()
        }
    }
}

fn ok_json<T: Serialize>(data: T) -> *mut c_char {
    match serde_json::to_string(&OkResponse { ok: true, data }) {
        Ok(s) => to_c_string(s),
        Err(e) => err_json(format!("Serialization failed: {e}")),
    }
}

fn err_json(message: impl Into<String>) -> *mut c_char {
    let payload = ErrResponse {
        ok: false,
        error: message.into(),
    };
    let s = serde_json::to_string(&payload)
        .unwrap_or_else(|_| r#"{"ok":false,"error":"Unknown error"}"#.to_string());
    to_c_string(s)
}

unsafe fn read_c_str<'a>(ptr: *const c_char) -> Result<&'a str, String> {
    if ptr.is_null() {
        return Err("Null string pointer".to_string());
    }
    CStr::from_ptr(ptr)
        .to_str()
        .map_err(|e| format!("Invalid UTF-8 string: {e}"))
}

fn run_json_ffi<F>(f: F) -> *mut c_char
where
    F: FnOnce() -> *mut c_char,
{
    match catch_unwind(AssertUnwindSafe(f)) {
        Ok(ptr) => ptr,
        Err(_) => err_json("Rust panic caught at FFI boundary"),
    }
}

/// Returns the snifleaf-core version string. Free with `snifleaf_string_free`.
#[no_mangle]
pub extern "C" fn snifleaf_core_version() -> *mut c_char {
    run_json_ffi(|| ok_json(CORE_VERSION))
}

/// Frees any C string returned by snifleaf-core FFI functions.
#[no_mangle]
pub unsafe extern "C" fn snifleaf_string_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| {
            drop(CString::from_raw(ptr));
        }));
    }
}

/// Creates a new category + secret engine handle.
/// Passing NULL for either rules JSON pointer loads the built-in default rules.
/// Passing 0 for `max_body_scan_bytes` uses the default (512 KiB).
#[no_mangle]
pub unsafe extern "C" fn snifleaf_engine_new(
    category_rules_json: *const c_char,
    secret_rules_json: *const c_char,
    max_body_scan_bytes: usize,
) -> *mut SnifLeafEngineHandle {
    let result = catch_unwind(AssertUnwindSafe(|| {
        let category = if category_rules_json.is_null() {
            CategoryEngine::default()
        } else {
            let raw = read_c_str(category_rules_json).ok()?;
            CategoryEngine::from_json(raw).ok()?
        };

        let max_bytes = if max_body_scan_bytes == 0 {
            DEFAULT_MAX_BODY_SCAN_BYTES
        } else {
            max_body_scan_bytes
        };

        let secrets = if secret_rules_json.is_null() {
            SecretEngine::new(SecretEngine::default_rules(), max_bytes)
        } else {
            let raw = read_c_str(secret_rules_json).ok()?;
            SecretEngine::from_json(raw, max_bytes).ok()?
        };

        Some(Box::into_raw(Box::new(SnifLeafEngineHandle {
            category,
            secrets,
        })))
    }));

    match result {
        Ok(Some(handle)) => handle,
        _ => ptr::null_mut(),
    }
}

/// Frees a `SnifLeafEngineHandle`.
#[no_mangle]
pub unsafe extern "C" fn snifleaf_engine_free(handle: *mut SnifLeafEngineHandle) {
    if !handle.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| {
            drop(Box::from_raw(handle));
        }));
    }
}

/// Categorizes a JSON-encoded `LogEntry` and returns `{"ok":true,"data":"<TrafficCategory>"}`.
#[no_mangle]
pub unsafe extern "C" fn snifleaf_engine_categorize_json(
    handle: *const SnifLeafEngineHandle,
    entry_json: *const c_char,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Engine handle is null");
        }
        let raw = match read_c_str(entry_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let entry: LogEntry = match serde_json::from_str(raw) {
            Ok(e) => e,
            Err(e) => return err_json(format!("Invalid LogEntry JSON: {e}")),
        };
        let engine = &*handle;
        let category = engine.category.categorize(&entry);
        ok_json(category)
    })
}

/// Scans a text string for secrets. Input JSON: `{"text":"...","location":"requestBody"}`.
#[no_mangle]
pub unsafe extern "C" fn snifleaf_engine_scan_text_json(
    handle: *const SnifLeafEngineHandle,
    request_json: *const c_char,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Engine handle is null");
        }
        let raw = match read_c_str(request_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let req: ScanTextRequest = match serde_json::from_str(raw) {
            Ok(r) => r,
            Err(e) => return err_json(format!("Invalid ScanTextRequest JSON: {e}")),
        };
        let engine = &*handle;
        let res = engine.secrets.scan_text(&req.text, req.location);
        ok_json(res)
    })
}

/// Scans and optionally redacts headers and secrets on a `LogEntry`.
#[no_mangle]
pub unsafe extern "C" fn snifleaf_engine_redact_log_json(
    handle: *const SnifLeafEngineHandle,
    entry_json: *const c_char,
    redact_secrets: bool,
    redact_headers: bool,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Engine handle is null");
        }
        let raw = match read_c_str(entry_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let entry: LogEntry = match serde_json::from_str(raw) {
            Ok(e) => e,
            Err(e) => return err_json(format!("Invalid LogEntry JSON: {e}")),
        };
        let engine = &*handle;
        let updated = engine
            .secrets
            .apply_to_log(&entry, redact_secrets, redact_headers);
        ok_json(updated)
    })
}

/// Runs the full ingestion pipeline in one call: header redaction -> secret scan/redaction -> categorization.
#[no_mangle]
pub unsafe extern "C" fn snifleaf_engine_prepare_log_json(
    handle: *const SnifLeafEngineHandle,
    entry_json: *const c_char,
    redact_secrets: bool,
    redact_headers: bool,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Engine handle is null");
        }
        let raw = match read_c_str(entry_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let entry: LogEntry = match serde_json::from_str(raw) {
            Ok(e) => e,
            Err(e) => return err_json(format!("Invalid LogEntry JSON: {e}")),
        };
        let engine = &*handle;
        let mut prepared = engine
            .secrets
            .apply_to_log(&entry, redact_secrets, redact_headers);
        prepared.traffic_category = engine.category.categorize(&prepared);
        ok_json(prepared)
    })
}

/// Opens a SQLite database at `db_path` (or `:memory:` for in-memory).
/// On failure returns NULL and writes an error message to `out_error` (if non-NULL; free with `snifleaf_string_free`).
#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_open(
    db_path: *const c_char,
    out_error: *mut *mut c_char,
) -> *mut SnifLeafStoreHandle {
    if !out_error.is_null() {
        *out_error = ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let path_str = match read_c_str(db_path) {
            Ok(s) => s,
            Err(e) => return Err(e),
        };
        let store = if path_str == ":memory:" {
            SnifLeafStore::open_in_memory()
        } else {
            SnifLeafStore::open(path_str)
        }
        .map_err(|e| e.to_string())?;
        Ok(Box::into_raw(Box::new(SnifLeafStoreHandle { store })))
    }));

    match result {
        Ok(Ok(handle)) => handle,
        Ok(Err(msg)) => {
            if !out_error.is_null() {
                *out_error = to_c_string(msg);
            }
            ptr::null_mut()
        }
        Err(_) => {
            if !out_error.is_null() {
                *out_error = to_c_string("Rust panic while opening store".to_string());
            }
            ptr::null_mut()
        }
    }
}

/// Frees a `SnifLeafStoreHandle`.
#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_free(handle: *mut SnifLeafStoreHandle) {
    if !handle.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| {
            drop(Box::from_raw(handle));
        }));
    }
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_insert_json(
    handle: *const SnifLeafStoreHandle,
    entry_json: *const c_char,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        let raw = match read_c_str(entry_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let entry: LogEntry = match serde_json::from_str(raw) {
            Ok(e) => e,
            Err(e) => return err_json(format!("Invalid LogEntry JSON: {e}")),
        };
        match (&*handle).store.insert(&entry) {
            Ok(saved) => ok_json(saved),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_insert_batch_json(
    handle: *const SnifLeafStoreHandle,
    entries_json: *const c_char,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        let raw = match read_c_str(entries_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let entries: Vec<LogEntry> = match serde_json::from_str(raw) {
            Ok(e) => e,
            Err(e) => return err_json(format!("Invalid LogEntry array JSON: {e}")),
        };
        match (&*handle).store.insert_batch(&entries) {
            Ok(saved) => ok_json(saved),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_fetch_logs_json(
    handle: *const SnifLeafStoreHandle,
    query_json: *const c_char,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        let raw = match read_c_str(query_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let req: LogQueryRequest = match serde_json::from_str(raw) {
            Ok(q) => q,
            Err(e) => return err_json(format!("Invalid LogQueryRequest JSON: {e}")),
        };
        match (&*handle).store.fetch_logs(&req) {
            Ok(page) => ok_json(page),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_fetch_log_by_id_json(
    handle: *const SnifLeafStoreHandle,
    id: i64,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        match (&*handle).store.fetch_log_by_id(id) {
            Ok(entry) => ok_json(entry),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_fetch_logs_by_ids_json(
    handle: *const SnifLeafStoreHandle,
    ids_json: *const c_char,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        let raw = match read_c_str(ids_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let ids: Vec<i64> = match serde_json::from_str(raw) {
            Ok(v) => v,
            Err(e) => return err_json(format!("Invalid ID array JSON: {e}")),
        };
        match (&*handle).store.fetch_logs_by_ids(&ids) {
            Ok(entries) => ok_json(entries),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_count_json(
    handle: *const SnifLeafStoreHandle,
    query_json: *const c_char,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        let raw = match read_c_str(query_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let req: CountQueryRequest = match serde_json::from_str(raw) {
            Ok(q) => q,
            Err(e) => return err_json(format!("Invalid CountQueryRequest JSON: {e}")),
        };
        match (&*handle)
            .store
            .fetch_logs_count(&req.search_text, req.host.as_deref(), &req.filter)
        {
            Ok(count) => ok_json(count),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_summary_json(
    handle: *const SnifLeafStoreHandle,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        match (&*handle).store.fetch_summary() {
            Ok(summary) => ok_json(summary),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_top_hosts_json(
    handle: *const SnifLeafStoreHandle,
    limit: i64,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        match (&*handle).store.fetch_top_hosts(limit) {
            Ok(hosts) => ok_json(hosts),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_top_processes_json(
    handle: *const SnifLeafStoreHandle,
    limit: i64,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        match (&*handle).store.fetch_top_processes(limit) {
            Ok(processes) => ok_json(processes),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_delete_logs_json(
    handle: *const SnifLeafStoreHandle,
    ids_json: *const c_char,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        let raw = match read_c_str(ids_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let ids: Vec<i64> = match serde_json::from_str(raw) {
            Ok(v) => v,
            Err(e) => return err_json(format!("Invalid ID array JSON: {e}")),
        };
        match (&*handle).store.delete_logs(&ids) {
            Ok(deleted) => ok_json(deleted),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_restore_logs_json(
    handle: *const SnifLeafStoreHandle,
    entries_json: *const c_char,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        let raw = match read_c_str(entries_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let entries: Vec<LogEntry> = match serde_json::from_str(raw) {
            Ok(v) => v,
            Err(e) => return err_json(format!("Invalid LogEntry array JSON: {e}")),
        };
        match (&*handle).store.restore_logs(&entries) {
            Ok(()) => ok_json(true),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_delete_all_json(
    handle: *const SnifLeafStoreHandle,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        match (&*handle).store.delete_all() {
            Ok(()) => ok_json(true),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_apply_retention_json(
    handle: *const SnifLeafStoreHandle,
    policy_json: *const c_char,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        let raw = match read_c_str(policy_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let policy: RetentionPolicy = match serde_json::from_str(raw) {
            Ok(p) => p,
            Err(e) => return err_json(format!("Invalid RetentionPolicy JSON: {e}")),
        };
        match (&*handle).store.apply_retention(policy) {
            Ok(removed) => ok_json(removed),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_stats_json(
    handle: *const SnifLeafStoreHandle,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        match (&*handle).store.stats() {
            Ok(stats) => ok_json(stats),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_save_original_json(
    handle: *const SnifLeafStoreHandle,
    original_json: *const c_char,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        let raw = match read_c_str(original_json) {
            Ok(s) => s,
            Err(e) => return err_json(e),
        };
        let original: LogEntryOriginal = match serde_json::from_str(raw) {
            Ok(o) => o,
            Err(e) => return err_json(format!("Invalid LogEntryOriginal JSON: {e}")),
        };
        match (&*handle).store.save_original(&original) {
            Ok(()) => ok_json(true),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_fetch_original_json(
    handle: *const SnifLeafStoreHandle,
    log_entry_id: i64,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        match (&*handle).store.fetch_original(log_entry_id) {
            Ok(found) => ok_json(found),
            Err(e) => err_json(e.to_string()),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn snifleaf_store_delete_all_originals_json(
    handle: *const SnifLeafStoreHandle,
) -> *mut c_char {
    run_json_ffi(|| {
        if handle.is_null() {
            return err_json("Store handle is null");
        }
        match (&*handle).store.delete_all_originals() {
            Ok(removed) => ok_json(removed),
            Err(e) => err_json(e.to_string()),
        }
    })
}
