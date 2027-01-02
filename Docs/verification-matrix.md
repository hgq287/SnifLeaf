# SnifLeaf Verification Matrix

Last verified on macOS 26.x (Apple Silicon arm64, Rosetta 2 active, Xcode 27.3).

## Verified

| Area | Status | Notes |
|---|---|---|
| Debug build (`SnifLeaf-macOS`) | Verified | Builds cleanly with `MACOSX_DEPLOYMENT_TARGET = 26.0` and single arch Debug Rust library (`arm64`). |
| Universal Release build (`SnifLeaf-macOS`) | Verified | Clean Release build and Debug then Release build both pass; `lipo -archs snifleaf-core/build/macos/Release/libsnifleaf_core.a` reports `x86_64 arm64`. |
| Unit tests (all 5 Swift schemes) | Verified | 202 Swift tests pass with 0 failures: `SnifLeafDomainTests` (16), `SnifLeafApplicationTests` (16), `SnifLeafCoreTests` (37), `SharedTests` (18), `SnifLeaf-macOSTests` (115). |
| Shared Rust core (`snifleaf-core`) and Swift FFI | Verified | `cargo test --locked` passes 14 tests (1 unit test and 13 integration tests) covering models, bundled rules, secret redaction, legacy GRDB migration, local originals, WAL concurrency, and C FFI. |
| Single migration owner and cross engine SQLite | Verified | `RustLogStore` owns all schema migrations; GRDB opens read only for Benchmarks and reads Rust written databases cleanly; Rust store migrates legacy GRDB databases with zero data loss. |
| Bundled JSON rule catalogs | Verified | `category-rules.json`, `app-presets.json`, and `secret-rules.json` parse cleanly and all positive and negative regex examples are verified in unit tests. |
| Regular proxy and CLI capture | Verified | Bundled `mitmdump` 12.1.1 with `Vendors/snifleaf_inspector.py` captures regular proxy and CLI tagged requests on a temp port, writes masked rows to temp SQLite with 0 raw fake tokens, and exits with 0 leftover processes. |
| Stage 5 Secrets screen, masking preview, and Replay warnings | Verified | Dedicated Secrets screen, live before and after preview, optional local only originals (off by default), undoable Mask Earlier Requests, and Replay warnings for URL, header, and body placeholders are covered by unit tests. |
| HAR 1.2 export, Session archive, Diff, Replay | Verified | Covered by unit tests in `SharedTests` and `SnifLeaf-macOSTests`. |

## Not Yet Verified / Known Limits

| Area | Status | Notes |
|---|---|---|
| Live `--mode local:<app>` GUI capture | Unverified | `systemextensionsctl list` shows `org.mitmproxy.macos-redirector.network-extension` (2.0/1) in state `[activated waiting for user]`. Enable it in System Settings under General > Login Items & Extensions > Network Extensions before running live per app capture. |
| Apple Silicon without Rosetta 2 | Unverified | Bundled `Vendors/mitmproxy.app` 12.1.1 is Intel `x86_64` and requires Rosetta 2 on arm64 Macs. |
| Capture content limits | Known limit | `Vendors/snifleaf_inspector.py` skips image, font, JS, CSS, and PDF responses and truncates bodies over 100 KB while preserving the first 100 KB for secret scanning. |
| Certificate pinned macOS apps | Known limit | Apps that pin their own TLS certificates reject the local mitmproxy CA, so HTTPS bodies cannot be decrypted. |
| iOS target (`SnifLeaf/iOS`) | Untouched | Active development and verification focus on `SnifLeaf-macOS`. |
