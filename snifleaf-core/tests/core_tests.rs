use base64::Engine as _;
use rusqlite::Connection;
use snifleaf_core::category::CategoryEngine;
use snifleaf_core::ffi::*;
use snifleaf_core::model::*;
use snifleaf_core::secrets::{SecretEngine, DEFAULT_MAX_BODY_SCAN_BYTES};
use snifleaf_core::storage::{format_timestamp_ms, parse_timestamp_str, SnifLeafStore};
use std::ffi::{CStr, CString};
use std::path::PathBuf;
use std::ptr;
use std::sync::Arc;
use tempfile::tempdir;

fn repo_rules_path(filename: &str) -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("Resources")
        .join("Rules")
        .join(filename)
}

fn sample_entry(ts_ms: i64, method: &str, host: &str, path: &str, status: i64) -> LogEntry {
    LogEntry {
        id: None,
        timestamp_ms: ts_ms,
        method: method.to_string(),
        url: format!("https://{host}{path}"),
        host: Some(host.to_string()),
        path: Some(path.to_string()),
        query_params: None,
        request_size: 120,
        response_size: 240,
        status_code: status,
        latency: 0.045,
        request_headers: Some(r#"{"Accept":"application/json"}"#.to_string()),
        response_headers: Some(r#"{"Content-Type":"application/json"}"#.to_string()),
        request_body_base64: Some(
            base64::engine::general_purpose::STANDARD.encode(br#"{"hello":"world"}"#),
        ),
        response_body_base64: Some(
            base64::engine::general_purpose::STANDARD.encode(br#"{"ok":true,"needle":"alpha"}"#),
        ),
        traffic_category: TrafficCategory::Api,
        process_name: Some("Claude Code".to_string()),
        process_id: Some(4242),
        secret_findings_count: 0,
        secret_findings: Vec::new(),
    }
}

#[test]
fn model_roundtrip_and_legacy_category_compat() {
    let entry = sample_entry(1_766_790_000_123, "POST", "api.example.com", "/v1/items", 201);
    let json = serde_json::to_string(&entry).unwrap();
    let decoded: LogEntry = serde_json::from_str(&json).unwrap();
    assert_eq!(entry, decoded);

    assert_eq!(TrafficCategory::from_str_compat("API Call (JSON)"), TrafficCategory::Api);
    assert_eq!(TrafficCategory::from_str_compat("Socket"), TrafficCategory::WebSocket);
    assert_eq!(TrafficCategory::from_str_compat("Flo Web"), TrafficCategory::Others);
    assert_eq!(TrafficCategory::from_str_compat("NonExistent"), TrafficCategory::Unknown);

    let formatted = format_timestamp_ms(1_766_790_000_123);
    assert_eq!(parse_timestamp_str(&formatted), 1_766_790_000_123);
}

#[test]
fn category_engine_matches_bundled_rules_and_user_override() {
    let rules_json = std::fs::read_to_string(repo_rules_path("category-rules.json")).unwrap();
    let engine = CategoryEngine::from_json(&rules_json).unwrap();
    assert!(!engine.rules().is_empty());

    let graphql = sample_entry(1_700_000_000_000, "POST", "api.example.com", "/graphql", 200);
    assert_eq!(engine.categorize(&graphql), TrafficCategory::GraphQL);

    let auth = sample_entry(1_700_000_000_000, "POST", "auth.example.com", "/oauth/token", 200);
    assert_eq!(engine.categorize(&auth), TrafficCategory::Auth);

    let ws = sample_entry(1_700_000_000_000, "GET", "stream.example.com", "/socket/live", 101);
    assert_eq!(engine.categorize(&ws), TrafficCategory::WebSocket);

    let mut img = sample_entry(1_700_000_000_000, "GET", "cdn.example.com", "/pic", 200);
    img.response_headers = Some(r#"{"Content-Type":"image/png"}"#.to_string());
    assert_eq!(engine.categorize(&img), TrafficCategory::Media);

    // Override file takes precedence when present and valid.
    let dir = tempdir().unwrap();
    let override_path = dir.path().join("category-rules.json");
    std::fs::write(
        &override_path,
        r#"{"version":1,"rules":[{"name":"Custom Host","hostContains":"custom.internal","category":"Productivity"}]}"#,
    )
    .unwrap();
    let overridden = CategoryEngine::load_with_override(Some(&override_path), engine.rules().to_vec());
    let custom = sample_entry(1_700_000_000_000, "GET", "app.custom.internal", "/home", 200);
    assert_eq!(overridden.categorize(&custom), TrafficCategory::Productivity);
}

#[test]
fn secret_engine_validates_all_bundled_rule_examples() {
    let rules_json = std::fs::read_to_string(repo_rules_path("secret-rules.json")).unwrap();
    let catalog: SecretRuleCatalog = serde_json::from_str(&rules_json).unwrap();
    assert_eq!(catalog.rules.len(), 11);

    let engine = SecretEngine::from_json(&rules_json, DEFAULT_MAX_BODY_SCAN_BYTES).unwrap();

    for rule in &catalog.rules {
        assert!(!rule.positive_examples.is_empty(), "Rule {} has no positive examples", rule.id);
        for example in &rule.positive_examples {
            let result = engine.scan_text(example, SecretLocation::RequestBody);
            assert!(
                result.findings.iter().any(|f| f.rule_id == rule.id),
                "Rule {} failed to match positive example: {}",
                rule.id,
                example
            );
            assert_ne!(
                result.redacted_text, *example,
                "Rule {} did not redact positive example: {}",
                rule.id, example
            );
        }

        for example in &rule.negative_examples {
            let result = engine.scan_text(example, SecretLocation::RequestBody);
            assert!(
                !result.findings.iter().any(|f| f.rule_id == rule.id),
                "Rule {} falsely matched negative example: {}",
                rule.id,
                example
            );
        }
    }
}

#[test]
fn secret_engine_redacts_full_log_entry_with_zero_leaks() {
    let engine = SecretEngine::default();
    let fake_gh = "ghp_000000000000000000000000000000000000";
    let fake_ant = "sk-ant-api03-TESTEXAMPLE00000000000000000000000000";

    let mut entry = sample_entry(1_700_000_000_000, "POST", "api.example.com", "/v1/submit", 200);
    entry.url = format!("https://api.example.com/v1/submit?api_key=fake_query_secret_9876");
    entry.query_params = Some("api_key=fake_query_secret_9876".to_string());
    entry.request_headers = Some(format!(
        r#"{{"Authorization":"Bearer secret","X-Custom":"{fake_gh}"}}"#
    ));
    entry.request_body_base64 = Some(
        base64::engine::general_purpose::STANDARD
            .encode(format!(r#"{{"token":"{fake_ant}","password":"TestPass1234!"}}"#)),
    );

    let redacted = engine.apply_to_log(&entry, true, true);
    assert!(redacted.secret_findings_count >= 3);
    assert!(!redacted.url.contains("fake_query_secret_9876"));
    assert!(!redacted.request_headers.as_deref().unwrap().contains(fake_gh));
    assert!(redacted.request_headers.as_deref().unwrap().contains("[redacted]"));

    let decoded_body = String::from_utf8(
        base64::engine::general_purpose::STANDARD
            .decode(redacted.request_body_base64.as_deref().unwrap())
            .unwrap(),
    )
    .unwrap();
    assert!(!decoded_body.contains(fake_ant));
    assert!(!decoded_body.contains("TestPass1234!"));
    assert!(decoded_body.contains("[redacted:anthropic-api-key]"));
    assert!(decoded_body.contains("[redacted:secret-field]"));

    // Never leak raw secret in finding metadata.
    for finding in &redacted.secret_findings {
        assert!(!finding.masked_preview.contains(fake_gh));
        assert!(!finding.masked_preview.contains(fake_ant));
    }
}

#[test]
fn storage_upgrades_legacy_grdb_database_without_data_loss() {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("legacy_snifleaf.sqlite3");

    // Create an older Stage-1 GRDB database missing processName, processId, and secretFindings columns.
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
                trafficCategory TEXT NOT NULL COLLATE NOCASE
            );
            CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY);
            INSERT INTO grdb_migrations (identifier) VALUES ('createLogEntriesTable');
            INSERT INTO log_entries (
                timestamp, method, url, host, path, queryParams,
                requestSize, responseSize, statusCode, latency,
                requestHeaders, responseHeaders, requestBodyContent, responseBodyContent, trafficCategory
            ) VALUES (
                '2026-12-20 12:00:00.000', 'GET', 'https://legacy.example.com/v1/ping',
                'legacy.example.com', '/v1/ping', NULL,
                64, 128, 200, 0.025,
                NULL, NULL, NULL, X'7B226F6B223A747275657D', 'API Call (JSON)'
            );",
        )
        .unwrap();
    }

    let store = SnifLeafStore::open(&db_path).unwrap();
    let page = store.fetch_logs(&LogQueryRequest::default()).unwrap();
    assert_eq!(page.items.len(), 1);
    assert_eq!(page.items[0].host.as_deref(), Some("legacy.example.com"));
    assert_eq!(page.items[0].traffic_category, TrafficCategory::Api);
    assert_eq!(page.items[0].secret_findings_count, 0);
    assert!(page.items[0].response_body_base64.is_none());

    let full = store.fetch_log_by_id(page.items[0].id.unwrap()).unwrap().unwrap();
    let body = base64::engine::general_purpose::STANDARD
        .decode(full.response_body_base64.unwrap())
        .unwrap();
    assert_eq!(body, br#"{"ok":true}"#);
}

#[test]
fn storage_batch_pagination_filters_undo_and_retention() {
    let store = SnifLeafStore::open_in_memory().unwrap();
    let base_ts = 1_766_700_000_000_i64;

    let mut entries = Vec::new();
    for i in 0..10 {
        let mut e = sample_entry(
            base_ts + (i * 1_000),
            if i % 3 == 0 { "POST" } else if i == 7 { "OPTIONS" } else { "GET" },
            if i % 2 == 0 { "api.anthropic.com" } else { "api.openai.com" },
            &format!("/v1/req/{i}"),
            if i == 5 { 500 } else if i == 4 { 404 } else { 200 },
        );
        e.process_name = Some(if i % 2 == 0 { "Claude Code" } else { "Codex CLI" }.to_string());
        if i == 2 {
            e.response_body_base64 = Some(
                base64::engine::general_purpose::STANDARD.encode(br#"{"secret_body_marker":"findme999"}"#),
            );
            e.secret_findings = vec![SecretFinding::new(
                "anthropic-api-key",
                "Anthropic API Key",
                SecretSeverity::High,
                SecretLocation::ResponseBody,
                "sk-a...0000",
            )];
            e.secret_findings_count = 1;
        }
        entries.push(e);
    }

    let saved = store.insert_batch(&entries).unwrap();
    assert_eq!(saved.len(), 10);

    // Keyset pagination newest-first: 4 + 4 + 2 = 10 unique rows, bodies omitted.
    let p1 = store
        .fetch_logs(&LogQueryRequest {
            limit: 4,
            ..Default::default()
        })
        .unwrap();
    assert_eq!(p1.items.len(), 4);
    assert!(p1.next_cursor.is_some());
    assert!(p1.items.iter().all(|r| r.request_body_base64.is_none() && r.response_body_base64.is_none()));

    let p2 = store
        .fetch_logs(&LogQueryRequest {
            limit: 4,
            cursor: p1.next_cursor,
            ..Default::default()
        })
        .unwrap();
    assert_eq!(p2.items.len(), 4);

    let p3 = store
        .fetch_logs(&LogQueryRequest {
            limit: 4,
            cursor: p2.next_cursor,
            ..Default::default()
        })
        .unwrap();
    assert_eq!(p3.items.len(), 2);
    assert!(p3.next_cursor.is_none());

    // Opt-in body search.
    let no_body_search = store
        .fetch_logs_count("findme999", None, &LogQueryFilter::default())
        .unwrap();
    assert_eq!(no_body_search, 0);

    let with_body_search = store
        .fetch_logs_count(
            "findme999",
            None,
            &LogQueryFilter {
                search_bodies: true,
                ..Default::default()
            },
        )
        .unwrap();
    assert_eq!(with_body_search, 1);

    // Process + secrets + method=OTHER filters.
    let secrets_only = store
        .fetch_logs_count(
            "",
            None,
            &LogQueryFilter {
                has_secrets: true,
                ..Default::default()
            },
        )
        .unwrap();
    assert_eq!(secrets_only, 1);

    let other_method = store
        .fetch_logs_count(
            "",
            None,
            &LogQueryFilter {
                methods: vec![LogMethodFilter::Other],
                ..Default::default()
            },
        )
        .unwrap();
    assert_eq!(other_method, 1);

    // Delete + restore undo.
    let target_id = saved[2].id.unwrap();
    let deleted = store.delete_logs(&[target_id]).unwrap();
    assert_eq!(deleted.len(), 1);
    assert!(deleted[0].response_body_base64.is_some());
    assert!(store.fetch_log_by_id(target_id).unwrap().is_none());

    store.restore_logs(&deleted).unwrap();
    let restored = store.fetch_log_by_id(target_id).unwrap().unwrap();
    assert_eq!(restored.id, Some(target_id));
    assert!(restored.response_body_base64.is_some());

    // Summary, top hosts, top processes, stats.
    let summary = store.fetch_summary().unwrap();
    assert_eq!(summary.total_count, 10);
    assert_eq!(summary.success_count, 8);
    assert_eq!(summary.client_error_count, 1);
    assert_eq!(summary.server_error_count, 1);

    assert_eq!(store.fetch_top_hosts(5).unwrap().len(), 2);
    assert_eq!(store.fetch_top_processes(5).unwrap().len(), 2);
    let stats = store.stats().unwrap();
    assert_eq!(stats.total_rows, 10);
    assert_eq!(stats.rows_with_secrets, 1);

    // Retention max_row_count = 6 removes 4 oldest rows.
    let removed = store
        .apply_retention(RetentionPolicy {
            max_age_days: 0,
            max_row_count: 6,
            now_ms: None,
        })
        .unwrap();
    assert_eq!(removed, 4);
    assert_eq!(store.fetch_summary().unwrap().total_count, 6);
}

#[test]
fn storage_handles_concurrent_wal_reads_and_writes() {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("concurrent.sqlite3");
    let store = Arc::new(SnifLeafStore::open(&db_path).unwrap());

    let mut handles = Vec::new();
    for worker in 0..4 {
        let store_clone = Arc::clone(&store);
        handles.push(std::thread::spawn(move || {
            for i in 0..10 {
                let entry = sample_entry(
                    1_766_800_000_000 + (worker * 100 + i) * 10,
                    "GET",
                    "api.example.com",
                    &format!("/worker/{worker}/{i}"),
                    200,
                );
                store_clone.insert(&entry).unwrap();
                let _ = store_clone.fetch_summary().unwrap();
            }
        }));
    }
    for h in handles {
        h.join().unwrap();
    }
    assert_eq!(store.fetch_summary().unwrap().total_count, 40);
}

unsafe fn take_json(ptr: *mut std::os::raw::c_char) -> serde_json::Value {
    assert!(!ptr.is_null());
    let s = CStr::from_ptr(ptr).to_str().unwrap().to_string();
    snifleaf_string_free(ptr);
    serde_json::from_str(&s).unwrap()
}

#[test]
fn c_ffi_end_to_end_pipeline_and_error_handling() {
    unsafe {
        let version = take_json(snifleaf_core_version());
        assert_eq!(version["ok"], true);
        assert_eq!(version["data"], "0.1.0");

        let engine = snifleaf_engine_new(ptr::null(), ptr::null(), 0);
        assert!(!engine.is_null());

        let mut entry = sample_entry(1_766_800_000_000, "POST", "api.example.com", "/graphql", 200);
        entry.traffic_category = TrafficCategory::Unknown;
        entry.request_headers = Some(r#"{"Authorization":"Bearer secret"}"#.to_string());
        entry.request_body_base64 = Some(
            base64::engine::general_purpose::STANDARD
                .encode(br#"{"token":"ghp_000000000000000000000000000000000000"}"#),
        );

        let entry_c = CString::new(serde_json::to_string(&entry).unwrap()).unwrap();
        let prepared_resp = take_json(snifleaf_engine_prepare_log_json(engine, entry_c.as_ptr(), true, true));
        assert_eq!(prepared_resp["ok"], true);
        let prepared: LogEntry = serde_json::from_value(prepared_resp["data"].clone()).unwrap();
        assert_eq!(prepared.traffic_category, TrafficCategory::GraphQL);
        assert_eq!(prepared.secret_findings_count, 1);

        let mem_path = CString::new(":memory:").unwrap();
        let mut err_ptr: *mut std::os::raw::c_char = ptr::null_mut();
        let store = snifleaf_store_open(mem_path.as_ptr(), &mut err_ptr);
        assert!(!store.is_null());
        assert!(err_ptr.is_null());

        let prepared_c = CString::new(serde_json::to_string(&prepared).unwrap()).unwrap();
        let inserted = take_json(snifleaf_store_insert_json(store, prepared_c.as_ptr()));
        assert_eq!(inserted["ok"], true);
        let saved_id = inserted["data"]["id"].as_i64().unwrap();

        let fetched = take_json(snifleaf_store_fetch_log_by_id_json(store, saved_id));
        assert_eq!(fetched["ok"], true);
        assert_eq!(fetched["data"]["trafficCategory"], "GraphQL");

        // Null handle returns structured error envelope instead of crashing.
        let null_err = take_json(snifleaf_store_summary_json(ptr::null()));
        assert_eq!(null_err["ok"], false);

        snifleaf_store_free(store);
        snifleaf_engine_free(engine);
    }
}

#[test]
fn category_engine_returns_others_when_no_rule_matches() {
    let engine = CategoryEngine::default();
    let mut entry = sample_entry(1_700_000_000_000, "GET", "plain.example.com", "/readme.txt", 200);
    entry.response_headers = Some(r#"{"Content-Type":"text/plain"}"#.to_string());
    assert_eq!(engine.categorize(&entry), TrafficCategory::Others);
}

#[test]
fn secret_engine_default_rules_match_bundled_catalog_examples() {
    let rules_json = std::fs::read_to_string(repo_rules_path("secret-rules.json")).unwrap();
    let catalog: SecretRuleCatalog = serde_json::from_str(&rules_json).unwrap();
    let default_engine = SecretEngine::default();
    assert_eq!(default_engine.rules().len(), catalog.rules.len());

    for rule in &catalog.rules {
        for example in &rule.positive_examples {
            let result = default_engine.scan_text(example, SecretLocation::RequestBody);
            assert!(
                result.findings.iter().any(|f| f.rule_id == rule.id),
                "Default rule {} failed positive example {}",
                rule.id,
                example
            );
        }
        for example in &rule.negative_examples {
            let result = default_engine.scan_text(example, SecretLocation::RequestBody);
            assert!(
                !result.findings.iter().any(|f| f.rule_id == rule.id),
                "Default rule {} falsely matched negative example {}",
                rule.id,
                example
            );
        }
    }
}

#[test]
fn secret_engine_preserves_text_when_redaction_disabled() {
    let engine = SecretEngine::default();
    let fake_gh = "ghp_000000000000000000000000000000000000";
    let mut entry = sample_entry(1_700_000_000_000, "POST", "api.example.com", "/v1/push", 200);
    entry.request_headers = Some(format!(r#"{{"X-Token":"{fake_gh}"}}"#));

    let scanned = engine.apply_to_log(&entry, false, false);
    assert_eq!(scanned.secret_findings_count, 1);
    assert!(scanned.request_headers.as_deref().unwrap().contains(fake_gh));
}

#[test]
fn storage_fetch_by_ids_order_delete_all_and_age_retention() {
    let store = SnifLeafStore::open_in_memory().unwrap();
    let now_ms = 1_766_800_000_000_i64;
    let old_ms = now_ms - (10 * 86_400 * 1_000);
    let recent_ms = now_ms - (1 * 86_400 * 1_000);

    let s1 = store.insert(&sample_entry(old_ms, "GET", "old.example.com", "/a", 200)).unwrap();
    let s2 = store.insert(&sample_entry(recent_ms, "POST", "new.example.com", "/b", 201)).unwrap();
    let s3 = store.insert(&sample_entry(now_ms, "GET", "now.example.com", "/c", 200)).unwrap();

    let id1 = s1.id.unwrap();
    let id2 = s2.id.unwrap();
    let id3 = s3.id.unwrap();

    // Order matches requested IDs.
    let ordered = store.fetch_logs_by_ids(&[id3, id1]).unwrap();
    assert_eq!(ordered.len(), 2);
    assert_eq!(ordered[0].id, Some(id3));
    assert_eq!(ordered[1].id, Some(id1));

    // Age retention removes rows older than 7 days.
    let removed = store
        .apply_retention(RetentionPolicy {
            max_age_days: 7,
            max_row_count: 0,
            now_ms: Some(now_ms),
        })
        .unwrap();
    assert_eq!(removed, 1);
    assert!(store.fetch_log_by_id(id1).unwrap().is_none());
    assert!(store.fetch_log_by_id(id2).unwrap().is_some());

    store.delete_all().unwrap();
    assert_eq!(store.fetch_summary().unwrap().total_count, 0);
}

#[test]
fn store_saves_fetches_and_cleans_up_local_originals() {
    let store = SnifLeafStore::open_in_memory().expect("open in-memory store");
    let saved = store
        .insert(&LogEntry {
            id: None,
            timestamp_ms: 1_700_000_000_000,
            method: "POST".to_string(),
            url: "https://api.openai.com/v1/responses".to_string(),
            host: Some("api.openai.com".to_string()),
            path: Some("/v1/responses".to_string()),
            query_params: None,
            request_size: 20,
            response_size: 10,
            status_code: 200,
            latency: 0.1,
            request_headers: Some(r#"{"Authorization":"[redacted]"}"#.to_string()),
            response_headers: None,
            request_body_base64: None,
            response_body_base64: None,
            traffic_category: TrafficCategory::Api,
            process_name: Some("curl".to_string()),
            process_id: Some(123),
            secret_findings_count: 1,
            secret_findings: Vec::new(),
        })
        .expect("insert log");
    let id = saved.id.expect("assigned id");

    assert!(store.fetch_original(id).expect("fetch missing").is_none());

    let orig = snifleaf_core::model::LogEntryOriginal {
        log_entry_id: id,
        url: "https://api.openai.com/v1/responses?api_key=sk-test-original-value-1234567890".to_string(),
        request_headers: Some(r#"{"Authorization":"Bearer sk-test-original"}"#.to_string()),
        response_headers: None,
        request_body_base64: None,
        response_body_base64: None,
        saved_at_ms: 1_700_000_000_500,
    };
    store.save_original(&orig).expect("save original");

    let fetched = store
        .fetch_original(id)
        .expect("fetch saved")
        .expect("original exists");
    assert_eq!(fetched.log_entry_id, id);
    assert_eq!(fetched.url, orig.url);
    assert_eq!(fetched.request_headers, orig.request_headers);

    // Deleting the log removes its local original too.
    let deleted = store.delete_logs(&[id]).expect("delete log");
    assert_eq!(deleted.len(), 1);
    assert!(store.fetch_original(id).expect("fetch after delete").is_none());
}
