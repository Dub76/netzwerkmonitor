import MonitorCore
import ServiceManagement
import SwiftUI

/// The panel below the menu bar item.
struct PanelView: View {
    let model: MonitorModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss
    @State private var startsAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            HStack(spacing: 8) {
                RateTile(model: model, title: "Gesendet", symbol: "arrow.up", color: model.colors.sent, value: \.bytesOut)
                RateTile(model: model, title: "Empfangen", symbol: "arrow.down", color: model.colors.received, value: \.bytesIn)
            }
            TrafficChart(model: model)
            section("Letzte Netzwerkaktivität") {
                if model.recentPrograms.isEmpty { placeholder("Noch keine", "hourglass", .secondary) }
                ForEach(model.recentPrograms, id: \.self) { program in
                    let count = model.openCounts[Connection.appName(of: program)] ?? 0
                    row(program, detail: count > 0 ? "\(count) offen" : "") { show(.log, search: Connection.appSearch(for: program)) }
                }
            }
            section("Zuletzt blockiert") {
                if model.recentlyBlocked.isEmpty { placeholder("Nichts blockiert", "checkmark.shield.fill", .green) }
                ForEach(model.recentlyBlocked) { blocked in
                    row(blocked.program, detail: blocked.remote.host, isBlocked: true) { show(.blocked, search: Connection.appSearch(for: blocked.program)) }
                }
            }
            section {
                action("Verbindungen anzeigen", "list.bullet.rectangle") { show(.active) }
                action("Regeln in LuLu verwalten …", "shield.lefthalf.filled") { model.openLuLu() }
                Toggle(isOn: Binding(get: { startsAtLogin }, set: setStartsAtLogin)) {
                    PanelLabel(title: "Beim Anmelden starten", symbol: "person.crop.circle").frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .frame(minHeight: 28)
                .padding(.horizontal, 8)
                action("Einstellungen …", "gearshape") {
                    closePanel()
                    NSApp.activate()
                    openSettings()
                }
                action("Netzwerkmonitor beenden", "power") { NSApp.terminate(nil) }
                    .help("Danach wird nichts mehr aufgezeichnet.")
            }
        }
        .padding(12)
        .frame(width: 320)
        .onAppear {
            model.isPanelOpen = true
            AppDelegate.closePanel = closePanel
            // macOS keeps the closed panel, and the setting can change in System Settings.
            startsAtLogin = SMAppService.mainApp.status == .enabled
        }
        .onDisappear { model.isPanelOpen = false }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 32, height: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("Netzwerkmonitor").font(.headline)
                if let problem = model.problem {
                    Label("Gestört: \(problem)", systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.red)
                } else {
                    HStack(spacing: 4) {
                        Circle().fill(.green).frame(width: 6, height: 6)
                        Text("Zeichnet auf").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private func section(_ title: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let title { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 8) }
            VStack(alignment: .leading, spacing: 0, content: content).padding(4).card()
        }
    }

    private func placeholder(_ text: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 20)
            Text(text).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .padding(.horizontal, 8)
    }

    private func action(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { PanelLabel(title: title, symbol: symbol) }.buttonStyle(PanelRowStyle())
    }

    private func row(_ program: String, detail: String, isBlocked: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ProgramIcon(program: program, size: 20)
                Text(Connection.appName(of: program)).lineLimit(1)
                Spacer()
                if isBlocked { Image(systemName: "nosign").foregroundStyle(.red).accessibilityLabel("Blockiert") }
                Text(detail).font(.callout).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        }
        .buttonStyle(PanelRowStyle())
        .help(program)
    }

    /// The panel lies above all windows and would cover the one that opens.
    private func closePanel() {
        guard let panel = NSApp.windows.first(where: { $0.isVisible && $0.level == .popUpMenu }) else { return }
        dismiss()
        // In case macOS ignores `dismiss` for the panel of a menu bar item.
        Task { if panel.isVisible { panel.orderOut(nil) } }
    }

    private func show(_ scope: Scope, search: String = "") {
        (model.scope, model.search) = (scope, search)
        closePanel()
        openWindow(id: "monitor")
        NSApp.activate()
    }

    private func setStartsAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSAlert(error: error).runModal()
        }
        startsAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// A view of its own, so that a new rate does not update the whole panel.
private struct RateTile: View {
    let model: MonitorModel
    let title: String
    let symbol: String
    let color: NSColor
    let value: KeyPath<Traffic, Int64>

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Only the symbol has the color, because the text must stay readable with every color.
            Label { Text(title).foregroundStyle(.secondary) } icon: { Image(systemName: symbol).foregroundStyle(Color(nsColor: color)) }
                .font(.callout.weight(.semibold))
            Text(perSecond(model.rate[keyPath: value])).font(.title2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text("max. \(perSecond(model.history.map { $0[keyPath: value] }.max() ?? 0))").font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .card()
        .accessibilityElement(children: .combine)
    }
}

private struct TrafficChart: View {
    let model: MonitorModel

    var body: some View {
        let history = model.history
        let colors = model.colors
        VStack(spacing: 4) {
            Canvas { context, size in
                let step = size.width / CGFloat(history.count)
                let middle = size.height / 2
                draw(\.bytesOut, Color(nsColor: colors.sent), up: true)
                draw(\.bytesIn, Color(nsColor: colors.received), up: false)

                func draw(_ value: KeyPath<Traffic, Int64>, _ color: Color, up: Bool) {
                    // Each half has its own scale, and at least 10 KB/s, so that background noise does not look like a big transfer.
                    let top = Double(max(history.map { $0[keyPath: value] }.max() ?? 0, 10_000))
                    let gradient = Gradient(colors: [color.opacity(0.55), color])
                    for (index, traffic) in history.enumerated() {
                        func bar(_ height: CGFloat) -> Path {
                            let frame = CGRect(x: CGFloat(index) * step + 1, y: up ? middle - 1 - height : middle + 1, width: step - 2, height: height)
                            return Path(roundedRect: frame, cornerRadius: 1.5)
                        }
                        context.fill(bar(middle - 1), with: .color(.primary.opacity(0.06)))
                        let bytes = traffic[keyPath: value]
                        guard bytes > 0 else { continue }
                        // The square root keeps small transfers visible next to a peak.
                        let height = max(2, (middle - 1) * (Double(bytes) / top).squareRoot())
                        context.fill(bar(height), with: .linearGradient(
                            gradient, startPoint: CGPoint(x: 0, y: middle), endPoint: CGPoint(x: 0, y: up ? 0 : size.height)))
                    }
                }
            }
            .frame(height: 88)
            .accessibilityHidden(true)
            HStack {
                Text("Vor 5 Minuten")
                Spacer()
                Text("Jetzt")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .card()
    }
}

private struct PanelLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 20)
            Text(title)
        }
    }
}

private extension View {
    func card() -> some View { background(.primary.opacity(0.05), in: .rect(cornerRadius: 12)) }
}

/// A row that reacts to the pointer like a menu item.
private struct PanelRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }

    private struct Row: View {
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .padding(.horizontal, 8)
                .contentShape(.rect)
                .background(.primary.opacity(configuration.isPressed ? 0.16 : isHovered ? 0.08 : 0), in: .rect(cornerRadius: 8))
                .onHover { isHovered = $0 }
        }
    }
}
