# SnifLeaf Verification Matrix

Last verified on macOS 26.6.2 (Apple Silicon arm64, Rosetta 2 active, Xcode 27.3).

## Verified

| Area | Status | Notes |
|---|---|---|
| Debug build (`SnifLeaf-macOS`) | Verified | Builds cleanly with `MACOSX_DEPLOYMENT_TARGET = 26.0` and zero deployment overrides. |
| Release build (`SnifLeaf-macOS`) | Verified | Builds cleanly with App Sandbox disabled for local and DMG execution. |
| Unit tests (all 5 schemes) | Verified | `SnifLeafDomainTests`, `SnifLeafApplicationTests`, `SnifLeafCoreTests`, `SharedTests`, `SnifLeaf-macOSTests` all pass with 0 failures. |
| Bundled JSON rule catalogs | Verified | `category-rules.json`, `app-presets.json`, and `secret-rules.json` are parsed and all positive/negative regex examples are checked in unit tests. |
| Regular proxy capture | Verified | Bundled `mitmdump` 12.1.1 starts, listens on `127.0.0.1:<port>`, writes HTTP exchanges to SQLite, and exits with 0 leftover processes. |
| Scoped CLI session capture | Verified | `HTTPS_PROXY` with `snifleaf:<label>` credentials tags `processName` and strips `Proxy-Authorization` before forwarding upstream. |
| Header and secret redaction | Verified | Sensitive headers and secret tokens matching `secret-rules.json` are redacted before SQLite writes, leaving 0 raw secrets in the database. |
| HAR 1.2 export, Session archive, Diff, Replay | Verified | Covered by unit tests in `SharedTests` and `SnifLeaf-macOSTests`. |
| Shared Rust core (`snifleaf-core`) and Swift FFI | Verified | `cargo test` passes (12 tests covering models, bundled rules, secret redaction, legacy GRDB DB upgrade, WAL concurrency, and C FFI); macOS app runs categorization, secret redaction, and SQLite storage through `SnifLeafRustCore`. |

## Not Yet Verified / Known Limits

| Area | Status | Notes |
|---|---|---|
| Live `--mode local:<app>` GUI capture | Unverified | Requires approving `org.mitmproxy.macos-redirector.network-extension` in System Settings under General > Login Items & Extensions > Network Extensions. |
| Apple Silicon without Rosetta 2 | Unverified | Bundled `Vendors/mitmproxy.app` 12.1.1 is Intel `x86_64` and requires Rosetta 2 on arm64 Macs. |
| Certificate-pinned macOS apps | Known limit | Apps that pin their own TLS certificates reject the local mitmproxy CA, so HTTPS bodies cannot be decrypted. |
| iOS target (`SnifLeaf/iOS`) | Untouched | Active development and verification focus on `SnifLeaf-macOS`. |
