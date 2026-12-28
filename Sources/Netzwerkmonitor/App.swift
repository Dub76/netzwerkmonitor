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

struct MenuBarLabel: View {
    let model: MonitorModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(nsImage: Self.image(model.rate))
            .accessibilityLabel("Netzwerk: \(perSecond(model.rate.bytesOut)) gesendet, \(perSecond(model.rate.bytesIn)) empfangen")
            .onAppear { AppDelegate.openMonitor = { openWindow(id: "monitor") } }
    }

    /// Drawn as an image, because a menu bar label can not have two lines of text. The width is fixed, so that other items do not move.
    static func image(_ rate: Traffic) -> NSImage {
        let size = NSSize(width: 39, height: 20)
        let image = NSImage(size: size, flipped: true) { _ in
            // The same colors as in the panel.
            for (line, arrow, color, bytes) in [(0.0, "↑", NSColor.systemPurple, rate.bytesOut), (1.0, "↓", .systemBlue, rate.bytesIn)] {
                let text = NSAttributedString(string: compactRate(bytes), attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium), .foregroundColor: NSColor.labelColor])
                let y = line * 10 - 0.5
                NSAttributedString(string: arrow, attributes: [.font: NSFont.systemFont(ofSize: 10, weight: .heavy), .foregroundColor: color])
                    .draw(at: NSPoint(x: 0, y: y - 1))
                text.draw(at: NSPoint(x: size.width - text.size().width, y: y))
            }
            return true
        }
        // Not a template, that would remove the colors. Drawn again each time, so that the text fits a light or dark menu bar.
        image.cacheMode = .never
        return image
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
