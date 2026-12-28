import SwiftUI

/// The colors for sent and received data in the menu bar and the panel.
struct ChartColors: Equatable {
    /// System colors, they fit a light or dark background by themselves. Without red, that means blocked.
    static let palettes: [(name: String, colors: ChartColors)] = [
        ("Standard", ChartColors()),
        ("Wiese", ChartColors(sent: .systemGreen, received: .systemBlue)),
        ("Beere", ChartColors(sent: .systemPink, received: .systemIndigo)),
        ("Ozean", ChartColors(sent: .systemMint, received: .systemBlue)),
        ("Kontrast", ChartColors(sent: .systemYellow, received: .systemBlue)),
        ("Graphit", ChartColors(sent: .labelColor, received: .systemGray)),
    ]

    var sent: NSColor
    var received: NSColor

    init(sent: NSColor = .systemOrange, received: NSColor = .systemTeal) { (self.sent, self.received) = (sent, received) }

    init(from defaults: UserDefaults) {
        let palette = Self.palettes.first { $0.name == defaults.string(forKey: "palette") }?.colors ?? ChartColors()
        sent = Self.color(defaults, "sentColor") ?? palette.sent
        received = Self.color(defaults, "receivedColor") ?? palette.received
    }

    /// A palette is stored by its name, because stored color values can not adapt to light and dark.
    func save(to defaults: UserDefaults) {
        let palette = Self.palettes.first { $0.colors == self }?.name
        defaults.set(palette, forKey: "palette")
        defaults.set(palette == nil ? Self.components(sent) : nil, forKey: "sentColor")
        defaults.set(palette == nil ? Self.components(received) : nil, forKey: "receivedColor")
    }

    private static func color(_ defaults: UserDefaults, _ key: String) -> NSColor? {
        guard let rgb = defaults.array(forKey: key) as? [Double], rgb.count == 3 else { return nil }
        return NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
    }

    private static func components(_ color: NSColor) -> [Double]? {
        color.usingColorSpace(.sRGB).map { [$0.redComponent, $0.greenComponent, $0.blueComponent] }
    }
}

struct SettingsView: View {
    @Bindable var model: MonitorModel

    var body: some View {
        Form {
            Section("Farbvorgaben") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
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
            VStack(spacing: 4) {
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
            ForEach([8, 14, 6, 16, 11], id: \.self) { Capsule().fill(Color(nsColor: color)).frame(width: 5, height: $0) }
        }
        .frame(height: 16, alignment: Alignment(horizontal: .center, vertical: alignment))
    }
}
