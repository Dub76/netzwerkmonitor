import ServiceManagement
import SwiftUI

/// The colors for sent and received data in the menu bar and the panel.
struct ChartColors: Equatable {
    /// All of them fit a light or dark background by themselves. Without red, that means blocked. The same as in Systemmonitor.
    static let palettes: [(name: String, colors: ChartColors)] = [
        ("Standard", ChartColors()),
        ("Indigo", ChartColors(sent: adaptive(light: (0.36, 0.34, 0.9), dark: (0.46, 0.44, 1)), received: adaptive(light: (0.6, 0.58, 0.95), dark: (0.33, 0.31, 0.72)))),
        ("Petrol", ChartColors(sent: adaptive(light: (0, 0.55, 0.53), dark: (0, 0.78, 0.74)), received: adaptive(light: (0.42, 0.75, 0.73), dark: (0, 0.54, 0.51)))),
        ("Wiese", ChartColors(sent: .systemGreen, received: .systemBlue)),
        ("Beere", ChartColors(sent: .systemPink, received: .systemIndigo)),
        ("Ozean", ChartColors(sent: .systemMint, received: .systemBlue)),
        ("Kontrast", ChartColors(sent: .systemYellow, received: .systemBlue)),
        ("Graphit", ChartColors(sent: .labelColor, received: .systemGray)),
    ]

    private static func adaptive(light: (Double, Double, Double), dark: (Double, Double, Double)) -> NSColor {
        NSColor(name: nil) { appearance in
            let (red, green, blue) = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        }
    }

    var sent: NSColor
    var received: NSColor

    init(sent: NSColor = .systemOrange, received: NSColor = .systemTeal) { (self.sent, self.received) = (sent, received) }

    init(from defaults: UserDefaults) {
        self.init()
        for (key, side) in Self.keys {
            if let name = defaults.string(forKey: key), let palette = Self.palettes.first(where: { $0.name == (name == "Icon" ? "Petrol" : name) }) { // its name before
                self[keyPath: side] = palette.colors[keyPath: side]
            } else if let rgb = defaults.array(forKey: key) as? [Double], rgb.count == 3 {
                self[keyPath: side] = NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
            }
        }
    }

    /// A color from a palette is stored by the palette's name, because stored color values can not adapt to light and dark.
    func save(to defaults: UserDefaults) {
        for (key, side) in Self.keys {
            let color = self[keyPath: side]
            if let palette = Self.palettes.first(where: { $0.colors[keyPath: side] == color }) {
                defaults.set(palette.name, forKey: key)
            } else if let rgb = color.usingColorSpace(.sRGB) {
                defaults.set([rgb.redComponent, rgb.greenComponent, rgb.blueComponent], forKey: key)
            }
        }
    }

    private static var keys: [(String, WritableKeyPath<ChartColors, NSColor>)] { [("sentColor", \.sent), ("receivedColor", \.received)] }
}

struct SettingsView: View {
    @Bindable var model: MonitorModel

    var body: some View {
        Form {
            Section("Farbvorgaben") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(ChartColors.palettes, id: \.name) { palette in
                        PaletteButton(name: palette.name, colors: palette.colors, isSelected: model.colors == palette.colors) { model.colors = palette.colors }
                    }
                }
            }
            Section {
                picker("Gesendet", $model.colors.sent)
                picker("Empfangen", $model.colors.received)
                LabeledContent("Vorschau") {
                    // Fixed rates, so that the colors are visible without traffic too.
                    Image(nsImage: MenuBarLabel.image([2_000, 90_000, 9_000, 1_500_000, 240_000].map { .init(bytesIn: $0, bytesOut: $0 / 3) }, model.colors))
                        .accessibilityHidden(true)
                }
            } header: {
                Text("Eigene Farben")
            } footer: {
                Text("Gilt für Menüleiste und Panel.").foregroundStyle(.secondary)
            }
            Section("Allgemein") { LoginToggle() }
        }
        .formStyle(.grouped)
        .frame(width: 400)
        .fixedSize()
    }

    private func picker(_ title: String, _ color: Binding<NSColor>) -> some View {
        ColorPicker(title, selection: Binding(get: { Color(nsColor: color.wrappedValue) }, set: { color.wrappedValue = NSColor($0) }), supportsOpacity: false)
    }
}

private struct PaletteButton: View {
    let name: String
    let colors: ChartColors
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                // The same mirrored bars as in the menu bar.
                VStack(spacing: 2) {
                    bars(colors.sent, .bottom)
                    bars(colors.received, .top)
                }
                Text(name).font(.callout)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .contentShape(.rect)
            .background(.primary.opacity(0.05), in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func bars(_ color: NSColor, _ alignment: VerticalAlignment) -> some View {
        HStack(alignment: alignment, spacing: 3) {
            ForEach([6, 10, 4, 11, 8], id: \.self) { Capsule().fill(Color(nsColor: color)).frame(width: 5, height: $0) }
        }
        .frame(height: 11, alignment: Alignment(horizontal: .center, vertical: alignment))
    }
}

private struct LoginToggle: View {
    @State private var isOn = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Bei der Anmeldung starten", isOn: Binding(get: { isOn }, set: change))
                .toggleStyle(.switch)
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear(perform: update) // it can also be changed in System Settings
    }

    private func change(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            update()
        } catch {
            update()
            problem = error.localizedDescription
        }
    }

    private func update() {
        let status = SMAppService.mainApp.status
        isOn = status == .enabled
        problem = status == .requiresApproval ? "Bitte in den Systemeinstellungen unter „Anmeldeobjekte“ erlauben." : nil
    }
}
