# SnifLeaf

SnifLeaf is a native macOS app for inspecting HTTP and HTTPS traffic. It uses the bundled mitmproxy to capture requests and responses, and stores them locally so you can review them later.

## Features

- Capture HTTP and HTTPS traffic while the system proxy points to SnifLeaf
- Browse captured requests and responses
- Search captured logs
- Inspect headers and bodies
- Keep captured logs in a local SQLite database

## Requirements

- macOS 15 or later
- Xcode 16 or later, if you build from source

## Build and run

```bash
git clone https://github.com/hgq287/SnifLeaf.git
cd SnifLeaf
open SnifLeaf.xcodeproj
```

mitmdump is already bundled with the app. You do not need to install mitmproxy separately.

## Capture traffic

1. Open SnifLeaf and start the proxy.
2. In System Settings, open Network, select your network, and open the proxy settings. Turn on Web Proxy (HTTP) and Secure Web Proxy (HTTPS). Set the server to `127.0.0.1` and the port to `8080`.
3. To inspect HTTPS traffic, open http://mitm.it in your browser, download the certificate, and trust it in Keychain Access.
4. When you finish, stop the proxy in SnifLeaf and turn the system proxy off.

The proxy and certificate steps are required before SnifLeaf can read HTTPS traffic.

## Screenshots

### Proxy control

![Proxy control](Assets/proxy-control.jpg)

### Log details

![Log details](Assets/log-details.jpg)

### Live traffic

![Live traffic](Assets/live-logs.jpg)

### Benchmarks

![Benchmarks](Assets/benchmarks.jpg)

## Contributing

Contributions are welcome. You can open an issue, send a pull request, or improve the documentation.

## License

MIT License. See [LICENSE](LICENSE) for details.

Copyright 2026 [Hg Q.](https://hgq287.github.io)
