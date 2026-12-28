import MonitorCore
import SwiftUI

struct MonitorView: View {
    @Bindable var model: MonitorModel
    @State private var selection = Set<Connection.ID>()

    var body: some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar(model: model) }
            .searchable(text: $model.search, prompt: "App, Adresse oder Port")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Ansicht", selection: $model.scope) {
                        ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Toggle("Lokale Verbindungen ausblenden", systemImage: "house", isOn: $model.hidesLocal)
                        .help("Verbindungen innerhalb dieses Macs ausblenden (⇧⌘L)")
                    Button("Als CSV exportieren …", systemImage: "square.and.arrow.up") { Task { await model.export() } }
                        .help("Angezeigte Verbindungen als CSV exportieren (⌘E)")
                    Button("LuLu öffnen", systemImage: "shield.lefthalf.filled") { model.openLuLu() }
                        .help("Regeln zum Blockieren und Freigeben in LuLu ändern (⌘L)")
                }
            }
            .frame(minWidth: 820, minHeight: 360)
    }

    @ViewBuilder private var content: some View {
        if model.scope == .map {
            MapView(model: model)
        } else {
            table.overlay { if model.rows.isEmpty { emptyState } }
        }
    }

    private var table: some View {
        Table(model.rows, selection: $selection, sortOrder: $model.sortOrder) {
            TableColumn("App", value: \.appName) { row in
                Label { Text(row.appName) } icon: { ProgramIcon(program: row.program, size: 16) }
                    .help(row.program)
            }
            .width(min: 120, ideal: 180)
            TableColumn("Gegenstelle", value: \.remote.host) { Text($0.remote.host).monospacedDigit().help($0.remote.host) }
                .width(min: 110, ideal: 180)
            TableColumn("Port", value: \.remote.port) { Text(String($0.remote.port)).monospacedDigit() }
                .width(50)
            TableColumn("Status", value: \.status) { row in
                Label(row.status, systemImage: row.statusSymbol)
                    .foregroundStyle(row.blockedBy == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.red))
                    .help(row.blockedBy ?? row.transport)
            }
            .width(min: 95, ideal: 105)
            TableColumn("Empfangen", value: \.bytesIn) { Text($0.bytesIn, format: .byteCount(style: .file)).monospacedDigit() }
                .width(min: 70, ideal: 85).alignment(.trailing)
            TableColumn("Gesendet", value: \.bytesOut) { Text($0.bytesOut, format: .byteCount(style: .file)).monospacedDigit() }
                .width(min: 70, ideal: 85).alignment(.trailing)
            TableColumn("Beginn", value: \.started) { Text($0.started, format: .dateTime.day().month().hour().minute().second()).monospacedDigit() }
                .width(min: 110, ideal: 130)
        }
        .alternatingRowBackgrounds(model.rows.isEmpty ? .disabled : .enabled)
        .contextMenu(forSelectionType: Connection.ID.self) { ids in
            if let row = model.rows.first(where: { ids.contains($0.id) }) {
                Button("Adresse kopieren") {
                    NSPasteboard.general.clearContents()
                    let hosts = Set(model.rows.filter { ids.contains($0.id) }.map(\.remote.host))
                    NSPasteboard.general.setString(hosts.sorted().joined(separator: "\n"), forType: .string)
                }
                if ids.count == 1 {
                    Button("Nur „\(row.appName)“ anzeigen") { model.search = Connection.appSearch(for: row.program) }
                    if row.program.hasPrefix("/") {
                        Button("Programm im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: row.program)]) }
                    }
                }
                Divider()
                Button("LuLu öffnen") { model.openLuLu() }
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if !model.search.isEmpty {
            ContentUnavailableView.search(text: model.search)
        } else if model.scope == .blocked {
            ContentUnavailableView("Nichts blockiert", systemImage: "nosign", description: Text("Hier stehen Verbindungen, die LuLu blockiert, während diese App läuft."))
        } else {
            ContentUnavailableView("Noch keine Verbindungen", systemImage: "network", description: Text("Neue Verbindungen erscheinen nach wenigen Sekunden."))
        }
    }
}

/// A view of its own, so that a new rate does not update the table.
private struct StatusBar: View {
    let model: MonitorModel

    var body: some View {
        HStack {
            if let problem = model.problem {
                Label("Aufzeichnung gestört: \(problem)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            } else if !model.scope.isLive, model.rows.count == MonitorModel.logLimit {
                Text("Neueste \(model.rows.count) Einträge, der Export enthält alle")
            } else {
                Text(model.rows.count == 1 ? "1 Verbindung" : "\(model.rows.count) Verbindungen")
            }
            Spacer()
            Text("↓ \(perSecond(model.rate.bytesIn))   ↑ \(perSecond(model.rate.bytesOut))")
                .accessibilityLabel("Empfang \(perSecond(model.rate.bytesIn)), Versand \(perSecond(model.rate.bytesOut))")
        }
        .font(.callout)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

func perSecond(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file, spellsOutZero: false)) + "/s"
}

extension Connection {
    var status: String { blockedBy != nil ? "Blockiert" : direction == .incoming ? "Eingehend" : "Ausgehend" }
    var statusSymbol: String { blockedBy != nil ? "nosign" : direction == .incoming ? "arrow.down.left" : "arrow.up.right" }
}

/// The icon of an app, or a plain symbol for system programs, which all share the same Finder icon.
struct ProgramIcon: View {
    let program: String
    let size: CGFloat

    var body: some View {
        if let icon = Self.appIcon(program) {
            Image(nsImage: icon).resizable().frame(width: size, height: size)
        } else {
            Image(systemName: "gearshape.fill")
                .font(.system(size: size * 0.55))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color.gray.gradient, in: .rect(cornerRadius: size * 0.25))
        }
    }

    /// The table asks for icons on every redraw, and macOS loads them from disk.
    private static var cache: [String: NSImage] = [:]

    private static func appIcon(_ program: String) -> NSImage? {
        guard let end = program.range(of: ".app/") else { return nil }
        if let icon = cache[program] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: program[..<end.lowerBound] + ".app")
        cache[program] = icon
        return icon
    }
}
