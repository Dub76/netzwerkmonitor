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

        Settings { SettingsView(model: model) }
    }
}

struct MenuBarLabel: View {
    let model: MonitorModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let current = model.latestRates.last ?? Traffic()
        Image(nsImage: Self.image(model.latestRates, model.colors))
            .accessibilityLabel("Netzwerk: \(perSecond(current.bytesOut)) gesendet, \(perSecond(current.bytesIn)) empfangen")
            .onAppear { AppDelegate.openMonitor = { openWindow(id: "monitor") } }
    }

    /// Drawn as an image, because a menu bar label can not have two lines of text. The width is fixed, so that other items do not move.
    static func image(_ rates: [Traffic], _ colors: ChartColors) -> NSImage {
        let size = NSSize(width: 49, height: 20)
        let image = NSImage(size: size, flipped: true) { _ in
            let current = rates.last ?? Traffic()
            // The same colors as in the panel, the same shape as the app icon.
            drawHalf(rates.map(\.bytesOut), colors.sent, up: true)
            drawHalf(rates.map(\.bytesIn), colors.received, up: false)
            drawText(current.bytesOut, y: -0.5)
            drawText(current.bytesIn, y: 9)
            return true
        }
        // Not a template, that would remove the colors. Drawn again each time, so that the text fits a light or dark menu bar.
        image.cacheMode = .never
        return image

        func drawHalf(_ values: [Int64], _ color: NSColor, up: Bool) {
            for (index, bytes) in values.enumerated() {
                // From 1 KB/s to 10 MB/s, each step of ten adds the same height. Below that a dot stays.
                let share = min(max(log10(Double(max(bytes, 1)) / 1000) / 4, 0), 1)
                let height = 2.5 + 6 * share
                color.withAlphaComponent(share > 0 ? 1 : 0.45).setFill()
                let frame = NSRect(x: Double(index) * 3.5, y: up ? 9.5 - height : 10.5, width: 2.5, height: height)
                NSBezierPath(roundedRect: frame, xRadius: 1.25, yRadius: 1.25).fill()
            }
        }

        func drawText(_ bytes: Int64, y: Double) {
            let parts = compactRate(bytes).split(separator: " ")
            let text = NSMutableAttributedString(string: String(parts[0]), attributes: [.font: numberFont, .foregroundColor: NSColor.labelColor])
            text.append(NSAttributedString(string: "\u{200A}" + parts[1], attributes: [.font: unitFont, .foregroundColor: NSColor.secondaryLabelColor]))
            text.draw(at: NSPoint(x: size.width - text.size().width, y: y - 1))
        }
    }

    // Made once, looking up a font takes longer than drawing the text.
    private static let numberFont = font(10), unitFont = font(8)

    private static func font(_ size: Double) -> NSFont {
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        return font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? font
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
    /// Set by the panel, only its view can close it.
    @MainActor static var closePanel: (() -> Void)?

    /// Opening the app again shows the window, also when the menu bar has no room for the item.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Self.openMonitor?()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) { Self.model.stop() }
}
