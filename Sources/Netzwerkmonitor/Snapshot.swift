import MonitorCore
import SwiftUI

/// For checking the design: writes the window with sample data as images and quits. MONITOR_SNAPSHOT=<folder>
@MainActor enum Snapshot {
    static let rows: [Connection] = {
        func row(_ program: String, _ host: String, _ port: Int, _ direction: Direction, _ bytesIn: Int64, _ bytesOut: Int64, blockedBy: String? = nil) -> Connection {
            Connection(started: .now, lastSeen: .now, program: program, transport: "tcp4", local: "", remote: Endpoint(host: host, port: port),
                       direction: direction, bytesIn: bytesIn, bytesOut: bytesOut, blockedBy: blockedBy)
        }
        return [
            row("/System/Applications/Mail.app/Contents/MacOS/Mail", "192.0.2.14", 993, .outgoing, 5_300_000, 41_000),
            row("/usr/bin/curl", "2001:db8:85a3:8d3:1319:8a2e:370:7348", 443, .outgoing, 0, 0, blockedBy: "RULE: curl"),
            row("/usr/libexec/sshd-session", "192.0.2.80", 50122, .incoming, 12_400, 98_100),
            row("/Applications/Ein sehr langer App-Name zum Testen.app/Contents/MacOS/A", "198.51.100.7", 443, .outgoing, 1_900_000_000, 512),
        ]
    }()

    static func write(to folder: URL) async {
        let empty = MonitorModel(sample: [])
        empty.scope = .blocked
        // Public name servers and web sites.
        let map = MonitorModel(sample: ["8.8.8.8", "8.8.4.4", "193.99.144.80", "193.0.6.139", "202.12.29.175", "200.160.2.3", "196.216.2.6", "192.168.1.1"].enumerated().map {
            Connection(started: .now, lastSeen: .now, program: rows[$0 % 3].program, transport: "tcp4", local: "", remote: Endpoint(host: $1, port: 443),
                       direction: .outgoing, bytesIn: Int64($0 * 700_000), bytesOut: 900_000)
        })
        map.scope = .map
        let views: [(String, () -> NSViewController)] = [
            ("rows", { NSHostingController(rootView: MonitorView(model: AppDelegate.model).frame(width: 980, height: 420)) }),
            ("empty", { NSHostingController(rootView: MonitorView(model: empty).frame(width: 980, height: 420)) }),
            ("map", { NSHostingController(rootView: MonitorView(model: map).frame(width: 980, height: 560)) }),
            ("panel", { NSHostingController(rootView: PanelView(model: AppDelegate.model)) }),
            ("settings", { NSHostingController(rootView: SettingsView(model: empty)) }),
            ("panel-empty", { NSHostingController(rootView: PanelView(model: empty)) }),
        ]
        let labels = HStack(spacing: 24) {
            ForEach([[Int64(0), 0, 0, 0, 0], [2, 40, 9, 300, 86], [1_200, 5_000, 800, 90, 1_240], [999_000, 5, 80_000, 0, 999_000]], id: \.self) { rates in
                Image(nsImage: MenuBarLabel.image(rates.map { Traffic(bytesIn: $0 * 1000, bytesOut: $0 * 90) }, ChartColors()))
            }
        }
        for (name, appearance, background) in [("light", NSAppearance.Name.aqua, Color.white), ("dark", .darkAqua, .black)] {
            let renderer = ImageRenderer(content: labels.padding(12).background(background))
            renderer.scale = 4
            NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
                guard let image = renderer.cgImage else { return }
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "menubar-\(name).png"))
            }
        }
        for (name, makeController) in views {
            for (scheme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let window = NSWindow(contentViewController: makeController())
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: appearance)
                window.title = "Netzwerkmonitor"
                window.makeKeyAndOrderFront(nil)
                try? await Task.sleep(for: .seconds(1))
                guard let view = window.contentView?.superview, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: image)
                try? image.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name)-\(scheme).png"))
                window.close()
            }
        }
    }
}
