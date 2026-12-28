import MonitorCore
import SwiftUI

/// The outlines from `Map/world.json`, in map units, and the country of each address.
@MainActor struct World {
    struct Country { let code: String, center: CGPoint, outline: Path }

    let size: CGSize
    let countries: [Country]
    let lookup: CountryLookup

    /// nil without the map files, for example when the app was not made with `build.sh`.
    static let shared: World? = Bundle.main.resourceURL.flatMap { try? World(folder: $0) }

    init(folder: URL) throws {
        struct File: Decodable {
            struct Country: Decodable { let code: String, center: [Double], rings: [[Double]] }
            let width, height: Double
            let countries: [Country]
        }
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: folder.appending(path: "world.json")))
        size = CGSize(width: file.width, height: file.height)
        countries = file.countries.map { country in
            var outline = Path()
            for ring in country.rings {
                outline.addLines(stride(from: 0, to: ring.count - 1, by: 2).map { CGPoint(x: ring[$0], y: ring[$0 + 1]) })
                outline.closeSubpath()
            }
            return Country(code: country.code, center: CGPoint(x: country.center[0], y: country.center[1]), outline: outline)
        }
        lookup = try CountryLookup(file: folder.appending(path: "countries.bin"))
    }

    /// Disputed areas have no code, like addresses without a country. They must not get those connections.
    func center(of code: String) -> CGPoint? { code.isEmpty ? nil : countries.first { $0.code == code }?.center }
}

/// All open connections to one country.
struct Place: Identifiable {
    /// Empty for local and unknown addresses.
    let id: String
    let connections: [Connection]
    let traffic: Traffic

    var name: String { id.isEmpty ? "Lokal oder unbekannt" : Locale(identifier: "de").localizedString(forRegionCode: id) ?? id }
    var bytes: Int64 { traffic.bytesIn + traffic.bytesOut }

    /// The most data first.
    static func all(_ connections: [Connection], country: (String) -> String?) -> [Place] {
        Dictionary(grouping: connections) { country($0.remote.host) ?? "" }
            .map { code, rows in
                Place(id: code, connections: rows, traffic: Traffic(bytesIn: rows.reduce(0) { $0 + $1.bytesIn }, bytesOut: rows.reduce(0) { $0 + $1.bytesOut }))
            }
            .sorted { ($0.bytes, $1.id) > ($1.bytes, $0.id) }
    }
}

struct MapView: View {
    let model: MonitorModel
    @State private var selected: String?

    var body: some View {
        if let world = World.shared {
            let places = Place.all(model.rows) { world.lookup.country(of: $0) }
            HStack(spacing: 0) {
                WorldMap(world: world, places: places, colors: model.colors, selected: $selected)
                    .overlay(alignment: .bottomLeading) { legend }
                Divider()
                sidebar(places).frame(width: 260)
            }
        } else {
            ContentUnavailableView("Karte fehlt", systemImage: "map", description: Text("Die Kartendaten sind nicht in der App enthalten."))
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label { Text("Überwiegend gesendet") } icon: { Circle().fill(Color(nsColor: model.colors.sent)).frame(width: 8, height: 8) }
            Label { Text("Überwiegend empfangen") } icon: { Circle().fill(Color(nsColor: model.colors.received)).frame(width: 8, height: 8) }
            Link("Standorte geschätzt nach DB-IP.com", destination: URL(string: "https://db-ip.com")!)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(12)
    }

    private func sidebar(_ places: [Place]) -> some View {
        List(selection: $selected) {
            Section("Länder") {
                ForEach(places) { place in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(place.name).lineLimit(1)
                            Text("\(place.connections.count) offen").font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(place.bytes, format: .byteCount(style: .file)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .tag(place.id)
                }
            }
            if let place = places.first(where: { $0.id == selected }) {
                Section(place.name) {
                    let apps = Dictionary(grouping: place.connections, by: \.appName).sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
                    ForEach(apps, id: \.key) { name, rows in
                        Button { (model.scope, model.search) = (.log, Connection.appSearch(for: rows[0].program)) } label: {
                            HStack {
                                ProgramIcon(program: rows[0].program, size: 16)
                                Text(name).lineLimit(1)
                                Spacer()
                                Text("\(rows.count)").monospacedDigit().foregroundStyle(.secondary)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .help("\(name) im Protokoll zeigen\n" + Set(rows.map(\.remote.host)).sorted().joined(separator: "\n"))
                        // Otherwise the arrow keys select the app as if it were a country.
                        .selectionDisabled()
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if places.isEmpty {
                if model.search.isEmpty { ContentUnavailableView("Keine offenen Verbindungen", systemImage: "network") } else { ContentUnavailableView.search(text: model.search) }
            }
        }
    }
}

private struct WorldMap: View {
    let world: World
    let places: [Place]
    let colors: ChartColors
    @Binding var selected: String?
    /// Lines start in the country that is set on this Mac. The real location would need a permission or a request to the internet.
    private let home = Locale.current.region?.identifier
    @State private var zoom = 1.0
    @State private var middle = CGPoint(x: 0.5, y: 0.5)
    @State private var dragStart: CGPoint?
    @State private var zoomStart: Double?

    var body: some View {
        GeometryReader { geometry in
            let transform = transform(in: geometry.size)
            Canvas { context, _ in draw(context, transform) }
                .contentShape(.rect)
                .gesture(SpatialTapGesture().onEnded { select(at: $0.location, transform) })
                .gesture(DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        let start = dragStart ?? middle
                        dragStart = start
                        middle = clamped(CGPoint(x: start.x - value.translation.width / transform.a / world.size.width,
                                                 y: start.y - value.translation.height / transform.d / world.size.height))
                    }
                    .onEnded { _ in dragStart = nil })
                .simultaneousGesture(MagnifyGesture()
                    .onChanged { value in
                        let start = zoomStart ?? zoom
                        zoomStart = start
                        setZoom(start * value.magnification)
                    }
                    .onEnded { _ in zoomStart = nil })
        }
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("Weltkarte. Dieselben Länder stehen in der Liste daneben.")
        .overlay(alignment: .topTrailing) {
            ControlGroup {
                Button("Verkleinern", systemImage: "minus") { setZoom(zoom / 2) }.disabled(zoom <= 1)
                Button("Vergrößern", systemImage: "plus") {
                    // The first step goes to the interesting place, not to the middle of the Atlantic.
                    if zoom == 1, let point = (selected.flatMap(world.center) ?? home.flatMap(world.center)) {
                        middle = CGPoint(x: point.x / world.size.width, y: point.y / world.size.height)
                    }
                    setZoom(zoom * 2)
                }
                .disabled(zoom >= 16)
            }
            .labelStyle(.iconOnly)
            .fixedSize()
            .padding(12)
        }
    }

    private func setZoom(_ value: Double) {
        zoom = min(max(value, 1), 16)
        middle = zoom == 1 ? CGPoint(x: 0.5, y: 0.5) : clamped(middle)
    }

    private func clamped(_ point: CGPoint) -> CGPoint {
        let edge = 0.5 / zoom
        return CGPoint(x: min(max(point.x, edge), 1 - edge), y: min(max(point.y, edge), 1 - edge))
    }

    /// From map units to the view.
    private func transform(in size: CGSize) -> CGAffineTransform {
        let scale = min(size.width / world.size.width, size.height / world.size.height) * zoom
        return CGAffineTransform(translationX: size.width / 2, y: size.height / 2).scaledBy(x: scale, y: scale)
            .translatedBy(x: -middle.x * world.size.width, y: -middle.y * world.size.height)
    }

    private func color(_ place: Place) -> Color { Color(nsColor: place.traffic.bytesOut > place.traffic.bytesIn ? colors.sent : colors.received) }

    private func radius(_ place: Place) -> Double { min(4 + 2 * log2(Double(place.connections.count)), 14) }

    private func draw(_ context: GraphicsContext, _ transform: CGAffineTransform) {
        let byCode = Dictionary(uniqueKeysWithValues: places.map { ($0.id, $0) })
        for country in world.countries {
            let outline = country.outline.applying(transform)
            let place = country.code.isEmpty ? nil : byCode[country.code]
            context.fill(outline, with: .color(place.map { color($0).opacity(country.code == selected ? 0.55 : 0.25) } ?? .primary.opacity(0.1)))
            context.stroke(outline, with: .color(Color(nsColor: .windowBackgroundColor)), lineWidth: 0.5)
        }
        let start = home.flatMap(world.center)?.applying(transform)
        // The selected country can be gone, when its last connection ended or the search hides it.
        let hasSelection = selected.map { byCode[$0] != nil } ?? false
        // The largest last, so that they are on top.
        for place in places.reversed() {
            guard let end = world.center(of: place.id)?.applying(transform) else { continue }
            let isDimmed = hasSelection && selected != place.id
            if let start, place.id != home {
                var line = Path()
                line.move(to: start)
                line.addQuadCurve(to: end, control: CGPoint(x: (start.x + end.x) / 2, y: min(start.y, end.y) - abs(end.x - start.x) * 0.2))
                context.stroke(line, with: .color(color(place).opacity(isDimmed ? 0.2 : 0.8)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
            let radius = radius(place)
            let dot = Path(ellipseIn: CGRect(x: end.x - radius, y: end.y - radius, width: radius * 2, height: radius * 2))
            context.fill(dot, with: .color(color(place).opacity(isDimmed ? 0.4 : 1)))
            context.stroke(dot, with: .color(Color(nsColor: .windowBackgroundColor)), lineWidth: 1)
        }
    }

    /// The nearest dot, or the country under the pointer. A click elsewhere ends the selection.
    private func select(at point: CGPoint, _ transform: CGAffineTransform) {
        let dots = places.compactMap { place in
            world.center(of: place.id).map { $0.applying(transform) }.map { (place.id, hypot($0.x - point.x, $0.y - point.y) - radius(place)) }
        }
        if let nearest = dots.min(by: { $0.1 < $1.1 }), nearest.1 < 4 {
            selected = nearest.0
        } else {
            let position = point.applying(transform.inverted())
            let code = world.countries.first { !$0.code.isEmpty && $0.outline.contains(position) }?.code
            selected = places.first { $0.id == code }?.id
        }
    }
}
