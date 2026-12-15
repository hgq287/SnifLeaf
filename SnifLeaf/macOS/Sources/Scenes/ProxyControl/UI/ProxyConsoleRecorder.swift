//
//  ProxyConsoleRecorder.swift
//  SnifLeaf-macOS
//
//  Collects mitmdump output for the Console Output card. The window owns one, so the
//  lines are kept while the user looks at other screens.
//

import Foundation
import Combine
import Shared

@MainActor
final class ProxyConsoleRecorder: ObservableObject {
    @Published private(set) var log = ProxyConsoleLog()

    private weak var proxy: MitmProcessManager?
    private var subscriptions = Set<AnyCancellable>()

    /// Starts listening to a process manager. Calling it again with the same one does nothing.
    func attach(to proxy: MitmProcessManager) {
        guard self.proxy !== proxy else { return }
        self.proxy = proxy
        subscriptions.removeAll()

        proxy.$latestMitmLog
            .receive(on: DispatchQueue.main)
            .sink { [weak self] line in self?.log.append(output: line) }
            .store(in: &subscriptions)

        // Only changes are written down, not the value at the moment of attaching.
        proxy.$isProxyRunning
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isRunning in
                self?.log.appendNotice(isRunning ? "Proxy started." : "Proxy stopped.", kind: isRunning ? .good : .warning)
            }
            .store(in: &subscriptions)
    }
}
