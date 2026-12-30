import SeparCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: AppModel?

    /// Closing the window keeps the app in the menu bar; quitting restores the previous DNS.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model?.prepareToQuit() ?? true ? .terminateNow : .terminateCancel
    }
}

@main
enum Main {
    static func main() {
        let arguments = CommandLine.arguments
        if arguments.count == 3, arguments[1] == Watchdog.flag, let pid = pid_t(arguments[2]) {
            Watchdog.run(pid: pid)
        } else {
            SeparApp.main()
        }
    }
}

struct SeparApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Separ", id: "main") {
            ContentView(model: model).onAppear { delegate.model = model }
        }
        .windowResizability(.contentSize)

        MenuBarExtra("Separ", systemImage: model.isEnabled ? "checkmark.shield.fill" : "shield.slash") {
            MenuContent(model: model)
        }
    }
}

private struct MenuContent: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.isEnabled ? model.language("فعال: \(model.selected.name)", "On: \(model.selected.name)") : model.language("غیرفعال", "Off"))
        Button(model.isEnabled ? model.language("غیرفعال کردن", "Turn Off") : model.language("فعال کردن", "Turn On"), action: model.toggle).disabled(model.isBusy)
        Picker(model.language("سرور", "Server"), selection: Binding(get: { model.selectedID }, set: { id in
            if let server = model.servers.first(where: { $0.id == id }) { model.select(server) }
        })) {
            ForEach(model.servers) { Text(verbatim: "\($0.name) (\($0.kind))").tag($0.id) }
        }
        .disabled(model.isEnabled || model.isBusy)
        Picker(model.language("زبان", "Language"), selection: $model.language) {
            ForEach(Language.allCases) { Text($0.name).tag($0) }
        }
        Divider()
        Button(model.language("نمایش پنجره", "Show Window")) {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button(model.language("خروج", "Quit Separ")) { NSApp.terminate(nil) }
    }
}
