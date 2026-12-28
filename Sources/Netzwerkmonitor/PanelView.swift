import Charts
import MonitorCore
import ServiceManagement
import SwiftUI

/// The panel below the menu bar item.
struct PanelView: View {
    let model: MonitorModel
    @Environment(\.openWindow) private var openWindow
    @State private var startsAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let problem = model.problem {
                Label("Aufzeichnung gestört: \(problem)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            TrafficChart(model: model)
            section("Letzte Netzwerkaktivität") {
                if model.recentPrograms.isEmpty { Text("Noch keine").foregroundStyle(.secondary) }
                ForEach(model.recentPrograms, id: \.self) { program in
                    row(program) { show(.log, search: program) }
                }
            }
            section("Zuletzt blockiert") {
                if model.recentlyBlocked.isEmpty { Text("Nichts").foregroundStyle(.secondary) }
                ForEach(model.recentlyBlocked) { blocked in
                    row(blocked.program, detail: blocked.remote.host) { show(.blocked, search: blocked.program) }
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Button("Verbindungen anzeigen") { show(.active) }
                Button("Regeln in LuLu verwalten …") { model.openLuLu() }
            }
            .buttonStyle(PanelRowStyle())
            Toggle("Beim Anmelden starten", isOn: Binding(get: { startsAtLogin }, set: setStartsAtLogin))
            Divider()
            Button("Netzwerkmonitor beenden") { NSApp.terminate(nil) }.buttonStyle(PanelRowStyle())
        }
        .padding(16)
        .frame(width: 300)
        .onAppear { model.isPanelOpen = true }
        .onDisappear { model.isPanelOpen = false }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.headline).foregroundStyle(.secondary).padding(.bottom, 4)
            content()
        }
    }

    private func row(_ program: String, detail: String = "", action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(nsImage: ProgramIcon.of(program)).resizable().frame(width: 16, height: 16)
                Text(Connection.appName(of: program)).lineLimit(1)
                Spacer()
                Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        }
        .buttonStyle(PanelRowStyle())
        .help(program)
    }

    private func show(_ scope: Scope, search: String = "") {
        (model.scope, model.search) = (scope, search)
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
private struct TrafficChart: View {
    let model: MonitorModel

    var body: some View {
        VStack(spacing: 4) {
            legend("Gesendet", "arrow.up", .purple, now: model.rate.bytesOut, peak: model.history.map(\.bytesOut).max() ?? 0)
            // Each half has its own scale, otherwise uploads disappear next to downloads.
            half(\.bytesOut, .purple, isUpward: true)
            half(\.bytesIn, .blue, isUpward: false)
            legend("Empfangen", "arrow.down", .blue, now: model.rate.bytesIn, peak: model.history.map(\.bytesIn).max() ?? 0)
            HStack {
                Text("Vor 5 Minuten")
                Spacer()
                Text("Jetzt")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func half(_ value: KeyPath<Traffic, Int64>, _ color: Color, isUpward: Bool) -> some View {
        // At least 10 KB/s, so that background noise does not look like a big transfer.
        let top = Double(max(model.history.map { $0[keyPath: value] }.max() ?? 0, 10_000))
        return Chart(Array(model.history.enumerated()), id: \.offset) { index, traffic in
            BarMark(x: .value("Zeit", index), y: .value("Rate", Double(traffic[keyPath: value]) * (isUpward ? 1 : -1)), width: 3)
                .foregroundStyle(color)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartXScale(domain: -1...50)
        .chartYScale(domain: isUpward ? 0...top : -top...0)
        .frame(height: 48)
        .accessibilityHidden(true)
    }

    private func legend(_ title: String, _ symbol: String, _ color: Color, now: Int64, peak: Int64) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(color)
            Text("\(title) \(perSecond(now))")
            Spacer()
            Text("max. \(perSecond(peak))").foregroundStyle(.secondary)
        }
        .font(.callout)
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}

/// A row that reacts to the pointer like a menu item.
private struct PanelRowStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            .contentShape(.rect)
            .background(.quaternary.opacity(configuration.isPressed ? 1 : isHovered ? 0.6 : 0), in: .rect(cornerRadius: 6).inset(by: -4))
            .onHover { isHovered = $0 }
    }
}
