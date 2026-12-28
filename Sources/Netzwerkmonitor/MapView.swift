import MonitorCore
import SwiftUI

/// The outlines from `Map/world.json`, in map units, and the country of each address.
@MainActor struct World {
    struct Country { let code: String, center: CGPoint, outline: Path }

    let size: CGSize
    let countries: [Country]
    let lookup: CountryLookup
    /// The country at each point of a coarse grid, as index into `countries` plus 1. 0 is water.
    private let grid: [UInt16]
    private let gridWidth: Int
    /// Map units per grid point.
    private static let gridStep = 4.0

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
        gridWidth = Int(size.width / Self.gridStep)
        grid = Self.makeGrid(countries, width: gridWidth, height: Int(size.height / Self.gridStep))
    }

    /// Paints each country in its own color. Reading a pixel is much faster than searching the outlines for each dot of the map.
    private static func makeGrid(_ countries: [Country], width: Int, height: Int) -> [UInt16] {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            context.setShouldAntialias(false)
            context.translateBy(x: 0, y: Double(height))
            context.scaleBy(x: 1 / gridStep, y: -1 / gridStep)
            for (index, country) in countries.enumerated() {
                context.setFillColor(red: Double((index + 1) % 256) / 255, green: Double((index + 1) / 256) / 255, blue: 0, alpha: 1)
                context.addPath(country.outline.cgPath)
                context.fillPath()
            }
        }
        return (0..<width * height).map { UInt16(pixels[$0 * 4]) + UInt16(pixels[$0 * 4 + 1]) * 256 }
    }

    /// nil on water, empty for disputed areas.
    func code(at point: CGPoint) -> String? {
        let x = Int(point.x / Self.gridStep), y = Int(point.y / Self.gridStep)
        guard point.x >= 0, point.y >= 0, x < gridWidth, y * gridWidth + x < grid.count else { return nil }
        let index = Int(grid[y * gridWidth + x])
        return index == 0 ? nil : countries[index - 1].code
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
            VStack(spacing: 0) {
                WorldMap(world: world, places: places, colors: model.colors, selected: $selected)
                    .overlay(alignment: .bottomLeading) { legend }
                    .overlay(alignment: .topLeading) {
                        if let place = places.first(where: { $0.id == selected }) { apps(of: place) }
                    }
                Divider()
                countryBar(places)
            }
            .overlay {
                if places.isEmpty {
                    if model.search.isEmpty { ContentUnavailableView("Keine offenen Verbindungen", systemImage: "network") } else { ContentUnavailableView.search(text: model.search) }
                }
            }
        } else {
            ContentUnavailableView("Karte fehlt", systemImage: "map", description: Text("Die Kartendaten sind nicht in der App enthalten."))
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label { Text("Gesendet") } icon: { Circle().fill(Color(nsColor: model.colors.sent)).frame(width: 8, height: 8) }
            Label { Text("Empfangen") } icon: { Circle().fill(Color(nsColor: model.colors.received)).frame(width: 8, height: 8) }
            Link("Standorte geschätzt nach DB-IP.com", destination: URL(string: "https://db-ip.com")!)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(12)
    }

    private func countryBar(_ places: [Place]) -> some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(places) { place in
                        let isSelected = place.id == selected
                        Button { selected = isSelected ? nil : place.id } label: {
                            VStack(alignment: .leading) {
                                Text(place.name).fontWeight(.semibold).lineLimit(1)
                                Text(place.bytes, format: .byteCount(style: .file)).monospacedDigit()
                                Text("\(place.connections.count) offen").font(.callout).foregroundStyle(.secondary)
                            }
                            .frame(width: 140, alignment: .leading)
                            .padding(8)
                            .background(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.3)) : AnyShapeStyle(.quaternary), in: .rect(cornerRadius: 8))
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .help(place.name)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(12)
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(.bar)
            // Unwrapped, because an optional never equals the id of a card.
            .onChange(of: selected) { if let selected { withAnimation { reader.scrollTo(selected) } } }
        }
    }

    private func apps(of place: Place) -> some View {
        let apps = Dictionary(grouping: place.connections, by: \.appName).sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
        let sent = place.traffic.bytesOut.formatted(.byteCount(style: .file)), received = place.traffic.bytesIn.formatted(.byteCount(style: .file))
        return VStack(alignment: .leading, spacing: 8) {
            Text(place.name).fontWeight(.semibold).lineLimit(1)
            Text("↑ \(sent)   ↓ \(received)")
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                .accessibilityLabel("\(sent) gesendet, \(received) empfangen")
            // Scrolls only when the apps do not fit.
            ViewThatFits(in: .vertical) {
                appRows(apps)
                ScrollView { appRows(apps) }
            }
        }
        .padding(12)
        .frame(width: 220)
        .background(.regularMaterial, in: .rect(cornerRadius: 10))
        .padding(12)
    }

    private func appRows(_ apps: [(key: String, value: [Connection])]) -> some View {
        VStack(spacing: 6) {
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
            }
        }
    }
}

private struct WorldMap: View {
    let world: World
    let places: [Place]
    let colors: ChartColors
    @Binding var selected: String?
    /// The country that is set on this Mac, the first zoom step goes there.
    private let home = Locale.current.region?.identifier
    @State private var zoom = 1.0
    @State private var middle = CGPoint(x: 0.5, y: 0.5)
    @State private var dragStart: CGPoint?
    @State private var zoomStart: Double?
    @State private var size = CGSize.zero
    @State private var pointer = CGPoint.zero
    @State private var scrollMonitor: Any?

    var body: some View {
        GeometryReader { geometry in
            let transform = transform(in: geometry.size)
            Canvas { context, size in draw(context, size, transform) }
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
                .onContinuousHover { phase in
                    guard case .active(let point) = phase else { return stopScrolling() }
                    pointer = point
                    if scrollMonitor == nil { scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { scroll($0) ? nil : $0 } }
                }
                .onDisappear { stopScrolling() }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("Weltkarte. Dieselben Länder stehen in der Leiste darunter.")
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

    /// SwiftUI has no gesture for the mouse wheel. The wheel zooms, two fingers on a trackpad or Magic Mouse move the map.
    /// Returns false for events that belong to a list above the map.
    private func scroll(_ event: NSEvent) -> Bool {
        guard event.window?.contentView?.hitTest(event.locationInWindow)?.enclosingScrollView == nil, size.width > 0 else { return false }
        let transform = transform(in: size)
        // Only a wheel has no phases.
        guard event.phase.isEmpty, event.momentumPhase.isEmpty else {
            middle = clamped(CGPoint(x: middle.x - event.scrollingDeltaX / transform.a / world.size.width,
                                     y: middle.y - event.scrollingDeltaY / transform.d / world.size.height))
            return true
        }
        // Forward always zooms in, also with natural scrolling.
        let delta = event.scrollingDeltaY * (event.isDirectionInvertedFromDevice ? -1 : 1)
        // A slow turn of a simple wheel can report only a tenth of a line, but each notch must be visible.
        let lines = event.hasPreciseScrollingDeltas ? delta / 10 : delta == 0 ? 0 : copysign(max(abs(delta), 1), delta)
        let target = pointer.applying(transform.inverted())
        setZoom(zoom * pow(1.2, min(max(lines, -3), 3)))
        // The place under the pointer stays there.
        let scale = self.transform(in: size).a
        middle = clamped(CGPoint(x: (target.x - (pointer.x - size.width / 2) / scale) / world.size.width,
                                 y: (target.y - (pointer.y - size.height / 2) / scale) / world.size.height))
        return true
    }

    private func stopScrolling() {
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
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

    /// The bars stand on the center of the country, like in the app icon: sent up, received down.
    private func bars(_ place: Place, at center: CGPoint) -> (sent: CGRect, received: CGRect) {
        // From 1 KB to 100 MB, each step of ten adds the same length.
        func length(_ bytes: Int64) -> Double { 4 + 38 * min(max(log10(Double(max(bytes, 1)) / 1000) / 5, 0), 1) }
        let sent = length(place.traffic.bytesOut), received = length(place.traffic.bytesIn)
        return (CGRect(x: center.x - 3.5, y: center.y - 1.5 - sent, width: 7, height: sent),
                CGRect(x: center.x - 3.5, y: center.y + 1.5, width: 7, height: received))
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ transform: CGAffineTransform) {
        let codes = Set(places.map(\.id)).subtracting([""])
        // The selected country can be gone, when its last connection ended or the search hides it.
        let hasSelection = selected.map { id in places.contains { $0.id == id } } ?? false
        let sent = Color(nsColor: colors.sent), received = Color(nsColor: colors.received)

        // Zooming in splits the dots, so that small countries get some too and their number on the screen stays the same.
        let level = max(0, floor(log2(88 * transform.a / (size.width / 120))))
        let step = 88 / pow(2, level), rowStep = step * 0.866, radius = step * 0.31 * transform.a
        let visible = CGRect(origin: .zero, size: size).applying(transform.inverted()).intersection(CGRect(origin: .zero, size: world.size))
        guard !visible.isNull else { return }
        var land = Path(), active = Path(), highlighted = Path()
        for row in Int(visible.minY / rowStep)...Int(visible.maxY / rowStep) {
            let shift = row.isMultiple(of: 2) ? 0 : step / 2
            for column in Int(visible.minX / step)...Int(visible.maxX / step) {
                let point = CGPoint(x: Double(column) * step + shift, y: Double(row) * rowStep)
                guard let code = world.code(at: point) else { continue }
                let center = point.applying(transform)
                let dot = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                if !codes.contains(code) { land.addEllipse(in: dot) } else if hasSelection, code == selected { highlighted.addEllipse(in: dot) } else { active.addEllipse(in: dot) }
            }
        }
        context.fill(land, with: .color(.primary.opacity(0.15)))
        context.fill(active, with: .color(received.opacity(hasSelection ? 0.35 : 0.6)))
        context.fill(highlighted, with: .color(received))

        // The largest last, so that they are on top. The selected one above all.
        for place in places.reversed().filter({ $0.id != selected }) + places.filter({ $0.id == selected }) {
            guard let center = world.center(of: place.id)?.applying(transform) else { continue }
            let bars = bars(place, at: center)
            var context = context
            context.opacity = hasSelection && selected != place.id ? 0.35 : 1
            for (bar, color) in [(bars.sent, sent), (bars.received, received)] {
                let shape = Path(roundedRect: bar, cornerRadius: 2.5)
                context.stroke(shape, with: .color(Color(nsColor: .windowBackgroundColor)), lineWidth: 2.5)
                context.fill(shape, with: .color(color))
            }
        }
    }

    /// The nearest bars, or the country under the pointer. A click elsewhere ends the selection.
    private func select(at point: CGPoint, _ transform: CGAffineTransform) {
        let distances = places.compactMap { place in
            world.center(of: place.id).map { center in
                let bars = bars(place, at: center.applying(transform))
                let frame = bars.sent.union(bars.received)
                return (place.id, hypot(max(frame.minX - point.x, 0, point.x - frame.maxX), max(frame.minY - point.y, 0, point.y - frame.maxY)))
            }
        }
        if let nearest = distances.min(by: { $0.1 < $1.1 }), nearest.1 < 4 {
            selected = nearest.0
        } else {
            let position = point.applying(transform.inverted())
            let code = world.countries.first { !$0.code.isEmpty && $0.outline.contains(position) }?.code
            selected = places.first { $0.id == code }?.id
        }
    }
}
