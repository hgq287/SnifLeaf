# SnifLeaf

SnifLeaf is a native macOS app for looking at HTTP and HTTPS traffic. It runs a bundled mitmproxy process to capture requests and responses, and saves them in a local SQLite database so you can search, inspect, and export them later.

![Live logs](Assets/live-logs.png)

## Features

- Live Logs: a table of captured requests with sorting, search, filter chips, source app attribution and filtering, column choices, and lazy body loading for large payloads.
- App Capture: run scoped CLI sessions (Claude Code, Codex CLI, or custom commands) or capture chosen macOS apps directly with `--mode local:<app>` without turning on a system proxy.
- Inspector: view headers and bodies (pretty JSON with key/item counts, decoded form fields, inline images, and plain text), search inside bodies on demand, download request or response bodies, compare two requests side by side, and copy as cURL.
- Replay and Duplicate: open an editable preview sheet to tweak method, URL, headers, or body before sending, inspect the live response, and optionally save it to logs.
- Export and Sessions: export selected or filtered requests as JSON, HAR 1.2, or a cURL shell script; save and reopen `.snifleaf-session.json` capture sessions; and delete rows with confirmation and undo.
- Secret Leak Detection and AI Agent Monitor: scan captured exchanges against `Resources/Rules/secret-rules.json` and redact matched secrets before saving to SQLite, filter flagged rows with the Secrets chip, and monitor Claude Code, Codex, and Cursor hosts against per-app allowed host lists.
- Capture Status: check proxy state, PID, uptime, bundled mitmproxy architecture, database and CA folder paths, session counters, and recent stderr output.
- Benchmarks: compare latency by category or by endpoint, with P95 and a latency histogram.
- Anomalies: flag requests that are much slower than usual for their host using a local Core ML model.
- Privacy defaults: sensitive headers (`Authorization`, `Proxy-Authorization`, `Cookie`, `Set-Cookie`) are redacted before saving, mitmproxy stores its CA in a SnifLeaf folder, and old rows are cleaned up automatically.
- Dark and light themes, and a higher contrast option.
- All data stays on your Mac.

## Requirements

- macOS 26.0 or newer (`MACOSX_DEPLOYMENT_TARGET = 26.0`).
- Xcode 26 or newer if you build from source.
- Rust toolchain (`rustc` and `cargo`, installable via `rustup`) to build the shared `snifleaf-core` library.
- Rosetta 2 on Apple Silicon Macs (the bundled mitmproxy 12.1.1 binary is Intel x86_64).

## Build and run

```bash
git clone https://github.com/hgq287/SnifLeaf.git
cd SnifLeaf
open SnifLeaf.xcodeproj
```

Select the `SnifLeaf-macOS` scheme and run it.

To run the shared Rust core tests and all Swift unit test suites from the command line:

```bash
(cd snifleaf-core && cargo test)
./Scripts/build-rust-core.sh --release
for SCHEME in SnifLeafDomainTests SnifLeafApplicationTests SnifLeafCoreTests SharedTests SnifLeaf-macOSTests; do
  xcodebuild test -project SnifLeaf.xcodeproj -scheme "$SCHEME" -configuration Debug -destination 'platform=macOS'
done
```

## Capture traffic

SnifLeaf runs without App Sandbox so it can launch the bundled `mitmdump` process directly in local and DMG builds.

1. Open SnifLeaf, go to Proxy Control or click Capture in the title bar, and start the proxy. It listens on `127.0.0.1:8080` and verifies the port is accepting connections before reporting that capture is active.
2. In System Settings, open Network, select your network, and open the proxy settings. Turn on Web Proxy (HTTP) and Secure Web Proxy (HTTPS). Set the server to `127.0.0.1` and the port to `8080`.
3. To read HTTPS traffic, open http://mitm.it in your browser while the proxy is running, download the certificate, and trust it in Keychain Access.
4. When you finish, stop the proxy in SnifLeaf and turn the system proxy off.

SnifLeaf does not change your system proxy settings for you.

### Per-app capture (no system proxy needed)

Open **App Capture** in the sidebar to capture one tool at a time:

- **CLI Session Launcher (ready now, no system approval needed):** pick **Claude Code** (`HTTPS_PROXY` and `NODE_EXTRA_CA_CERTS`), **Codex CLI** (`HTTPS_PROXY` and `CODEX_CA_CERTIFICATE`), or **Custom Command**. Copy the command or click **Launch in Terminal** while capture is running. Requests from that session are labeled with the source app automatically.
- **GUI App Capture (`--mode local:<app>`):** switch Capture Mode to **Per-App Local Capture**, toggle presets (**Cursor**, **Claude Code**, **Codex**) or running macOS apps, and optionally include child processes (such as `Cursor Helper` and `node`).
- **First-time macOS setup for GUI App Capture:** approve `org.mitmproxy.macos-redirector.network-extension` in System Settings under General, Login Items & Extensions (or Privacy & Security), and trust SnifLeaf's CA certificate in Keychain Access to read HTTPS bodies.
- **macOS limits:** local capture intercepts outbound connections and their responses. Reading HTTPS bodies requires trusting the CA certificate, and apps that pin their own TLS certificates cannot have HTTPS bodies read.

### Data locations

- Database: `~/Library/Application Support/SnifLeaf/snifleaf.sqlite3`
- mitmproxy CA and config: `~/Library/Application Support/SnifLeaf/mitmproxy`
- Optional custom rule catalogs: `~/Library/Application Support/SnifLeaf/category-rules.json`, `app-presets.json`, `secret-rules.json`, and `allowed-hosts.json`

### Bundled mitmproxy

The build copies `Vendors/mitmproxy.app` (12.1.1) and `Vendors/snifleaf_inspector.py` into the app bundle, so you do not need to install mitmproxy yourself.

The bundled mitmproxy is built for Intel (x86_64) only. On an Apple Silicon Mac it runs through Rosetta 2. If Rosetta is not installed, run `softwareupdate --install-rosetta` first.

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| Command F | Search logs |
| Command I | Show or hide the inspector |
| Command K | Clear all logs (asks first) |

## Debug options

These environment variables only work in Debug builds. They are useful for trying the app without real traffic. None of them write to the database.

| Variable | What it does |
|---|---|
| `SNIFLEAF_FAKE_LIVE_LOGS=<seconds>` | Adds a fake request every few seconds |
| `SNIFLEAF_FAKE_ANOMALIES=<count>` | Shows fake anomalies |
| `SNIFLEAF_PREVIEW_PROXY_RUNNING=1` | Shows Proxy Control as if the proxy is running |

## Screenshots

### Live logs, light theme

![Live logs in the light theme](Assets/live-logs-light.png)

### Inspector

![Inspector](Assets/inspector.png)

### Benchmarks

![Benchmarks](Assets/benchmarks.png)

### Anomalies

![Anomalies](Assets/anomalies.png)

### Proxy control

![Proxy control](Assets/proxy-control.jpg)

## Contributing

Contributions are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request, and [SECURITY.md](SECURITY.md) for security reports.

## License

MIT License. See [LICENSE](LICENSE) for details.

Copyright 2026 [Hg Q.](https://hgq287.github.io)
