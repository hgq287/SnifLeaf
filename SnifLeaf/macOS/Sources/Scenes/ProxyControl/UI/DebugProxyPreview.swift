//
//  DebugProxyPreview.swift
//  SnifLeaf-macOS
//
//  Debug builds only. Lets the Proxy Control screen be checked in its running look
//  without starting mitmproxy or touching the system proxy. Only the screen's drawing
//  changes: the process manager is not told anything.
//

#if DEBUG
import Foundation

enum DebugProxyPreview {
    /// Set SNIFLEAF_PREVIEW_PROXY_RUNNING=1 to draw the screen as if the proxy were running,
    /// with a few sample console lines.
    static let environmentKey = "SNIFLEAF_PREVIEW_PROXY_RUNNING"

    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment[environmentKey] != nil
    }

    static func sampleLog(now: Date = Date()) -> ProxyConsoleLog {
        var log = ProxyConsoleLog()
        let lines = [
            "Loading script snifleaf_inspector.py",
            "HTTP(S) proxy listening at *:8080.",
            "[::1]:52144: client connect",
            "[::1]:52144: server connect api.example.test:443",
            "[::1]:52151: Client TLS handshake failed. The client does not trust the proxy certificate for cdn.example.test.",
            "[::1]:52158: POST https://api.example.test/v1/batch << 200 OK 21b",
            "[::1]:52144: client disconnect",
        ]
        for (index, line) in lines.enumerated() {
            log.append(output: line, at: now.addingTimeInterval(Double(index * 3 - 30)))
        }
        return log
    }
}
#endif
