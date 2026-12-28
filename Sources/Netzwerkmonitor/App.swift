import MonitorCore
import SwiftUI

@main
struct NetzwerkmonitorApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppDelegate.model

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Window("Netzwerkmonitor", id: "monitor") {
            MonitorView(model: model)
                // The Dock icon and the menus are only there while the window is open.
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate()
                    model.isWindowOpen = true
                }
                .onDisappear {
                    model.isWindowOpen = false
                    NSApp.setActivationPolicy(.accessory)
                }
        }
        .defaultSize(width: 980, height: 600)
        .defaultLaunchBehavior(.suppressed)
        .commands {
            CommandGroup(replacing: .importExport) {
                Button("Als CSV exportieren …") { Task { await model.export() } }.keyboardShortcut("e")
            }
            CommandGroup(before: .toolbar) {
                ForEach(Array(Scope.allCases.enumerated()), id: \.element) { index, scope in
                    Button(scope.rawValue) { model.scope = scope }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                }
                Divider()
                Toggle("Lokale Verbindungen ausblenden", isOn: $model.hidesLocal).keyboardShortcut("l", modifiers: [.command, .shift])
                Divider()
            }
            CommandGroup(after: .appInfo) {
                Button("LuLu öffnen") { model.openLuLu() }.keyboardShortcut("l")
            }
            ToolbarCommands()
        }
    }
}

private struct MenuBarLabel: View {
    let model: MonitorModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("↓ \(perSecond(model.rate.bytesIn))  ↑ \(perSecond(model.rate.bytesOut))")
            .monospacedDigit()
            .onAppear { AppDelegate.openMonitor = { openWindow(id: "monitor") } }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let snapshotFolder = ProcessInfo.processInfo.environment["MONITOR_SNAPSHOT"].map { URL(filePath: $0) }
    @MainActor static let model = MonitorModel(sample: snapshotFolder == nil ? nil : Snapshot.rows)

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let folder = Self.snapshotFolder else { return }
        Task {
            await Snapshot.write(to: folder)
            exit(0)
        }
    }

    /// Only views can open SwiftUI windows, so the menu bar label leaves its action here.
    @MainActor static var openMonitor: (() -> Void)?

    /// Opening the app again shows the window, also when the menu bar has no room for the item.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Self.openMonitor?()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) { Self.model.stop() }
}
