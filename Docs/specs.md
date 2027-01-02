# SnifLeaf Technical Specification

This document describes the current architecture of SnifLeaf on macOS.

## 1. Module Architecture

SnifLeaf is organized into five macOS targets generated from `project.yml` with XcodeGen:

1. **SnifLeafDomain** (framework): Pure Swift entities (`LogEntry`, `LogQueryFilter`, `TrafficCategory`, `SecretFinding`, `BenchmarkMetrics`, `LatencySample`) and repository/use case protocols. No UI or database dependencies.
2. **SnifLeafApplication** (framework): Business rules and use cases (`TrafficCategorizationPolicy`, `HeaderRedactionPolicy`, `SecretRuleCatalog`, `SecretScanner`, `SecretRedactionPolicy`, `AllowedHostsPolicy`, `AgentMonitorAnalyzer`, `CategorizeAndStoreLogUseCaseImpl`, `FetchPaginatedLogsUseCaseImpl`, `FetchBenchmarksUseCaseImpl`).
3. **SnifLeafCore** (framework): Persistence and networking infrastructure built on GRDB (`GRDBManager`, `LogFilterSQL`, `GRDBLogEntryRepository`, `BenchmarkService`, `GRDBBenchmarkRepository`).
4. **Shared** (framework): Proxy supervision and request tools (`MitmProcessManager`, `LogProcessor`, `CaptureMode`, `AppPresetCatalog`, `CLISessionLauncher`, `RequestReplayService`).
5. **SnifLeaf-macOS** (application): SwiftUI macOS interface (`AppState`, `ContentView`, `SidebarView`, `LogListView`, `LogDetailView`, `ReplayRequestSheet`, `RequestDiffView`, `ExportLogsSheet`, `AppCaptureView`, `AgentMonitorView`, `CaptureStatusView`, `BenchmarkView`, `AnomalyView`, `ProxyControlView`, `SettingsView`).

Each module has a dedicated unit test scheme (`SnifLeafDomainTests`, `SnifLeafApplicationTests`, `SnifLeafCoreTests`, `SharedTests`, `SnifLeaf-macOSTests`).

## 2. Capture and Ingestion Pipeline

1. `MitmProcessManager` launches the bundled `Vendors/mitmproxy.app/Contents/MacOS/mitmdump` binary with `Vendors/snifleaf_inspector.py`, a SnifLeaf owned `--set confdir` folder (`~/Library/Application Support/SnifLeaf/mitmproxy`), and either regular proxy mode (`127.0.0.1:<port>`) or local per-app mode (`--mode local:<spec>`).
2. `snifleaf_inspector.py` inspects each completed HTTP exchange, attaches process attribution (`processName` and `processId` from `mitmproxy_rs` metadata or stripped `snifleaf:<label>` CLI proxy credentials), and prints JSON lines to stdout.
3. `LogProcessor` parses JSON lines into `SnifLeafDomain.LogEntry` values and batches them into `CategorizeAndStoreLogUseCaseImpl`.
4. Before any row is written to SQLite, `CategorizeAndStoreLogUseCaseImpl` runs:
   - `HeaderRedactionPolicy` (replaces `Authorization`, `Proxy-Authorization`, `Cookie`, and `Set-Cookie` with `[redacted]` when enabled),
   - `SecretRedactionPolicy` (scans URLs, headers, and UTF-8 bodies against `secret-rules.json`, records masked `SecretFinding` metadata, and replaces matched secrets with placeholders when enabled),
   - `TrafficCategorizationPolicy` (assigns a `TrafficCategory` using `category-rules.json`).
5. `GRDBLogEntryRepository` writes batches inside a single SQLite transaction via `GRDBManager`.

## 3. Database Schema and Migrations

Database path: `~/Library/Application Support/SnifLeaf/snifleaf.sqlite3` (overridable via `SNIFLEAF_DB_PATH` for tests).

Additive migrations in `GRDBManager`:
- `createLogEntriesTable`: creates `log_entries` with request/response metadata, headers, body blobs (`request_body_content`, `response_body_content`), and `traffic_category`.
- `addIndexesToLogEntries`: adds timestamp/id unique index and column indexes.
- `addNocaseSortIndexes`: adds case-insensitive sort indexes for host, path, method, and status/timestamp.
- `addProcessAttributionToLogEntries`: adds `processName`, `processId`, and a NOCASE index on `processName`.
- `addSecretFindingsToLogEntries`: adds `secretFindingsCount` (default `0`), `secretFindingsJSON`, and an index on `(secretFindingsCount, timestamp DESC, id DESC)`.

List queries select metadata columns only (omitting body blobs) and use keyset pagination when sorting by time. Full bodies are loaded lazily on selection. Opt-in body search uses parameterized `CAST(request_body_content AS TEXT) LIKE ?` and `CAST(response_body_content AS TEXT) LIKE ?` filters.

## 4. Bundled Rule Catalogs and User Overrides

Rule catalogs live in `Resources/Rules/` and are copied into the app and framework bundles:
- `category-rules.json`: URL/host/path/method/content-type traffic categories.
- `app-presets.json`: built-in app capture presets (`Cursor`, `Claude Code`, `Codex`) with executable names, child processes, CLI env vars, and default allowed hosts.
- `secret-rules.json`: regex secret detection patterns with severity, placeholder text, and synthetic positive/negative test examples validated by `SnifLeafApplicationTests`.

Optional user override files in `~/Library/Application Support/SnifLeaf/`:
- `category-rules.json`
- `app-presets.json`
- `secret-rules.json`
- `allowed-hosts.json` (managed by the AI Agent Monitor UI)

## 5. Privacy and Security Model

- All traffic data stays local on the Mac in `~/Library/Application Support/SnifLeaf/`.
- Sensitive header redaction and pre-storage secret redaction are both enabled by default and can be toggled under Settings > Privacy.
- Replay and Duplicate always open an editable preview sheet (`ReplayRequestSheet`) before sending any request.
- AI Agent Monitor alerts are heuristic warnings based on regex matches, allowed host lists, and outbound body size thresholds. They can have false positives and false negatives and are not a spyware guarantee.

## 6. Shared Rust Core (`snifleaf-core`) and Cross-Platform C ABI

Stage 6 moves the core data model, URL category rules engine, secret scanner and redaction engine, and SQLite storage layer into a shared Rust crate at `snifleaf-core/`. The macOS app stays 100% native SwiftUI while calling `snifleaf-core` through the `SnifLeafRustCore` Swift framework.

### Crate Modules
- `snifleaf-core/src/model.rs`: canonical `LogEntry`, `SecretFinding`, `TrafficCategory`, `LogQueryFilter`, `LogPageCursor`, `LogPage`, `LogSummary`, `RetentionPolicy`, and `StoreStats` structs with stable JSON schemas.
- `snifleaf-core/src/category.rs`: `CategoryEngine` loading `category-rules.json` with optional user override fallback and exact first-match rule evaluation.
- `snifleaf-core/src/secrets.rs`: `SecretEngine` loading `secret-rules.json` (including lookahead patterns via `fancy-regex`), scanning URLs, query params, headers, and UTF-8 bodies, and redacting matched values before storage while emitting masked `SecretFinding` previews.
- `snifleaf-core/src/storage.rs`: `SnifLeafStore` backed by bundled SQLite (`rusqlite`) with WAL mode, busy timeout, additive schema migrations compatible with existing GRDB databases, body-omitted list queries, keyset pagination, opt-in body search, undoable delete/restore, and retention cleanup.
- `snifleaf-core/src/ffi.rs`, `snifleaf-core/include/snifleaf_core.h`, and `snifleaf-core/include/module.modulemap`: C ABI boundary with opaque handles (`SnifLeafEngineHandle`, `SnifLeafStoreHandle`), `catch_unwind` panic guards on every entrypoint, explicit `snifleaf_string_free` and handle free functions, and a uniform `{"ok": true, "data": ...}` / `{"ok": false, "error": "..."}` JSON envelope.

### Native Client Integration
- **macOS (Swift / SwiftUI):** `scripts/build-rust-core.sh` compiles `libsnifleaf_core.a` (single-arch or universal `arm64` + `x86_64`). `SnifLeafRustCore` imports `CSnifLeafCore` internally and exposes `RustTrafficEngine` and `RustLogStore`. `TrafficCategorizationPolicy`, `SecretScanner`, and `SecretRedactionPolicy` delegate to `RustTrafficEngine`, and `AppState` uses `RustLogStore` as its primary `LogEntryRepository` and `LogEntryWriter`.
- **Windows (WinUI 3 / C#):** load `snifleaf_core.dll` (built via `cdylib`) using P/Invoke against `snifleaf_core.h` and marshal UTF-8 JSON strings, freeing each returned pointer with `snifleaf_string_free`.
- **Linux (GTK 4 / C or Rust):** link `libsnifleaf_core.so` or depend on the `snifleaf-core` `rlib` crate directly.
- **Mobile viewers (iOS / Android):** link `libsnifleaf_core.a` via an XCFramework on iOS or expose `snifleaf_core.h` through a thin JNI/JNA wrapper on Android to inspect exported or synced SQLite databases with identical filtering and secret rules.

### Capture Limits
- `Vendors/snifleaf_inspector.py` skips static asset responses (images, fonts, JavaScript, CSS, and PDFs) to keep live capture fast and lightweight.
- Request and response bodies larger than 100 KB are truncated to their first 100 KB with a trailing truncation marker so secret scanning still inspects the stored prefix.
- Bundled `mitmproxy.app` (12.1.1) is x86_64 and runs under Rosetta 2 on Apple Silicon Macs.
