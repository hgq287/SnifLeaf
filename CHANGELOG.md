# Changelog
All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Shared Rust core crate (`snifleaf-core`) implementing the canonical log model, URL category rules engine, secret scanner and redaction engine, GRDB-compatible SQLite storage layer, and panic-safe C ABI (`snifleaf_core.h`), wired into macOS via the new `SnifLeafRustCore` Swift framework (`RustTrafficEngine`, `RustLogStore`) and `Scripts/build-rust-core.sh`.
- Bundled JSON rule catalogs in `Resources/Rules/` (`category-rules.json`, `app-presets.json`, `secret-rules.json`) with optional user overrides in `~/Library/Application Support/SnifLeaf/` and automated regex/example validation tests.
- Pre-storage secret scanning and redaction (`SecretScanner`, `SecretRedactionPolicy`) enabled by default under Settings > Privacy, plus an additive SQLite migration (`addSecretFindingsToLogEntries`), a Secrets filter chip, and a Secret Findings card in the inspector.
- AI Agent Monitor view (`AgentMonitorView`, `AgentMonitorAnalyzer`, `AllowedHostsPolicy`) tracking Claude Code, Codex, and Cursor hosts, per-app allowed host management, and heuristic secret leak or large unknown-host upload warnings.
- Pro API inspector tools: opt-in body search ("Bodies" toggle), JSON structure summaries, decoded form field tables, inline image previews, body downloads, editable Replay and Duplicate preview sheet (`ReplayRequestSheet`), HAR 1.2 export, `.snifleaf-session.json` save and reopen, and side-by-side request diff (`RequestDiffView`).
- Updated `Docs/specs.md`, added `Docs/verification-matrix.md`, and added GitHub issue and pull request templates.
- Source app and process attribution (`processName` and `processId`) in the log model, additive SQLite migration with a NOCASE index, mitmproxy addon, App column, sidebar Top Apps list, filter chips, and inspector summary.
- App Capture workspace with a CLI Session Launcher for Claude Code (`HTTPS_PROXY` and `NODE_EXTRA_CA_CERTS`), Codex CLI (`HTTPS_PROXY` and `CODEX_CA_CERTIFICATE`), and custom shell commands, plus copy and Launch in Terminal actions.
- Per-App Local Capture mode (`--mode local:<spec>`) with built-in presets (Cursor with child process toggles, Claude Code, Codex), running macOS app discovery, live `set_intercept` updates, and first-time setup guidance.
- Capture Status view showing proxy state, PID, uptime, bundled mitmproxy architecture, database and CA paths, session counters, and recent stderr lines.
- Copy as cURL from the inspector and log table context menu with POSIX shell escaping.
- Export selected or filtered requests as JSON or a cURL shell script.
- Delete single or selected log entries with confirmation for multiple rows and an undo banner.
- Sensitive header redaction (`Authorization`, `Proxy-Authorization`, `Cookie`, `Set-Cookie`) enabled by default before SQLite storage, configurable in Settings.
- SnifLeaf owned mitmproxy CA folder (`~/Library/Application Support/SnifLeaf/mitmproxy`) passed via `--set confdir`.
- Automatic and manual storage retention cleanup (default 7 days and 50,000 rows).
- Generic data driven traffic categorization rules with optional user JSON overrides.
- CONTRIBUTING.md, SECURITY.md, and DMG packaging in the release workflow.

### Changed
- Disabled App Sandbox on macOS so local and DMG builds can launch bundled `mitmdump`.
- Set explicit `MACOSX_DEPLOYMENT_TARGET = 26.0` and updated CI to run all five unit test schemes.
- Supervised `MitmProcessManager` with generation guards, port in use detection, TCP readiness checks, separate stdout and stderr pipes, staged SIGTERM to SIGKILL shutdown, flush on stop, and app quit cleanup.
- Serialized database writes into batched SQLite transactions with captured and failed insert counters.
- Optimized large payload scrolling by omitting body blobs from list queries, lazy loading full bodies on selection, adding NOCASE sort indexes, and using keyset pagination for time sorting.
- Surfaced SQLite startup and migration errors in the UI instead of only printing them.

### Removed
- Dead code: `CustomToolbarView`, `RootView`, `SectionView`, `AFNetworkingManager`, `NioClient`, `AlamofireHTTPService`, unused launch notification prompt, and malformed `SNIFLEAF_DATABASE_KEY` plist entry.
