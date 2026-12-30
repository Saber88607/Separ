import SeparCore
import SwiftUI

enum Latency: Equatable { case measuring, milliseconds(Int), noAnswer }

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var servers: [Server]
    @Published private(set) var selectedID: String
    @Published private(set) var latency: [String: Latency] = [:]
    @Published private(set) var isEnabled = false
    @Published private(set) var isBusy = false
    @Published private(set) var error: Error?
    @Published var language: Language { didSet { store.language = language } }
    /// Non-nil while the "add server" form is open.
    @Published var form: ServerForm?

    private let controller: DNSController
    private let store: ServerStore
    private var watchdog: Process?
    private var quitWhenIdle = false

    init(controller: DNSController = DNSController(), defaults: UserDefaults = .standard) {
        self.controller = controller
        store = ServerStore(defaults: defaults)
        let all = Server.presets + store.custom
        let saved = store.selectedID
        servers = all
        language = store.language
        selectedID = all.contains { $0.id == saved } ? saved : all[0].id
        // Left over from a crash or power loss: custom DNS lasts only while the app is open.
        if controller.isEnabled {
            do { try controller.disable() } catch { self.error = error }
        }
        isEnabled = controller.isEnabled
    }

    var selected: Server { servers.first { $0.id == selectedID } ?? servers[0] }
    var isMeasuring: Bool { latency.values.contains(.measuring) }

    func isCustom(_ server: Server) -> Bool { !Server.presets.contains { $0.id == server.id } }

    // MARK: Servers

    func select(_ server: Server) {
        guard !isEnabled, !isBusy else { return }
        selectedID = server.id
        store.selectedID = server.id
        error = nil
    }

    func add(name: String, addresses: [String]) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let server = Server(id: UUID().uuidString, name: trimmed.isEmpty ? addresses[0] : trimmed, addresses: addresses)
        store.custom.append(server)
        servers.append(server)
        select(server)
        measure([server])
    }

    func remove(_ server: Server) {
        guard isCustom(server), !isEnabled, !isBusy else { return }
        store.custom.removeAll { $0.id == server.id }
        servers.removeAll { $0.id == server.id }
        latency[server.id] = nil
        if selectedID == server.id { select(servers[0]) }
    }

    func measureAll() { measure(servers) }

    private func measure(_ targets: [Server]) {
        // While active, names resolve through the active server and would skew the result.
        guard !isEnabled, !isBusy else { return }
        for server in targets where latency[server.id] != .measuring {
            guard let endpoint = server.endpoints.first else { continue }
            latency[server.id] = .measuring
            Task {
                let seconds = await DNSProbe.latency(of: endpoint)
                guard servers.contains(where: { $0.id == server.id }) else { return }
                latency[server.id] = seconds.map { .milliseconds(max(1, Int($0 * 1000))) } ?? .noAnswer
            }
        }
    }

    // MARK: On and off

    func toggle() {
        guard !isBusy else { return }
        error = nil
        isBusy = true
        let enable = !isEnabled, target = selected.endpoints, controller = self.controller
        if enable { startWatchdog() }
        Task {
            let failure = await Task.detached { () -> Error? in
                do {
                    if enable { try controller.enable(target) } else { try controller.disable() }
                    return nil
                } catch { return error }
            }.value
            isEnabled = controller.isEnabled
            error = failure
            isBusy = false
            if quitWhenIdle { quitWhenIdle = false; NSApp.terminate(nil) }
        }
    }

    /// Restores the previous DNS on quit. Returns false if quitting has to wait or was abandoned.
    func prepareToQuit() -> Bool {
        if isBusy { quitWhenIdle = true; return false }
        while controller.isEnabled {
            do { try controller.disable() } catch {
                // The window may already be closed, so the error needs its own dialog.
                self.error = error
                let alert = NSAlert()
                alert.messageText = language("تنظیمات قبلی DNS برنگشت", "Your previous DNS was not restored")
                alert.informativeText = language.describe(error)
                alert.addButton(withTitle: language("تلاش دوباره", "Try Again"))
                alert.addButton(withTitle: language("باز ماندن برنامه", "Keep Separ Open"))
                guard alert.runModal() == .alertFirstButtonReturn else { return false }
            }
        }
        isEnabled = false
        return true
    }

    private func startWatchdog() {
        guard watchdog?.isRunning != true, let executable = Bundle.main.executableURL else { return }
        let process = Process()
        process.executableURL = executable
        process.arguments = [Watchdog.flag, String(getpid())]
        try? process.run()
        watchdog = process
    }
}
