# Security Policy

## Reporting a vulnerability

If you find a security issue in SnifLeaf, please do not open a public GitHub issue. Email `hgq287@gmail.com` with a short description, steps to reproduce, and any affected files or versions. You can expect an initial reply within a few days.

## Local proxy and privacy notes

- SnifLeaf runs `mitmdump` locally on `127.0.0.1:8080` and stores captured traffic only on your Mac.
- By default, SnifLeaf redacts `Authorization`, `Proxy-Authorization`, `Cookie`, and `Set-Cookie` header values before saving rows to SQLite. You can change this setting in Settings under Privacy.
- SnifLeaf keeps its mitmproxy CA files in `~/Library/Application Support/SnifLeaf/mitmproxy` instead of `~/.mitmproxy`. Treat that folder as private because the CA private key can sign certificates trusted by your Mac if you installed it in Keychain Access.
- SnifLeaf does not change macOS system proxy settings automatically and does not send telemetry.
