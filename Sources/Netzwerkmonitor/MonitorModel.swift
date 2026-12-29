import AppKit
import MonitorCore

enum Scope: String, CaseIterable, Identifiable {
    case active = "Aktiv", log = "Protokoll", blocked = "Blockiert", map = "Karte"
    var id: Self { self }
    /// Shows the open connections, not the log.
    var isLive: Bool { self == .active || self == .map }
}

@MainActor @Observable
final class MonitorModel {
    static let logLimit = 5000

    var scope = Scope.active { didSet { reload() } }
    var hidesLocal = UserDefaults.standard.bool(forKey: "hidesLocal") {
        didSet {
            UserDefaults.standard.set(hidesLocal, forKey: "hidesLocal")
            reload()
        }
    }
    var colors = ChartColors(from: .standard) { didSet { colors.save(to: .standard) } }
    var search = "" { didSet { reload() } }
    var sortOrder = [KeyPathComparator(\Connection.started, order: .reverse)] { didSet { rows.sort(using: sortOrder) } }
    /// The table is only kept up to date while someone can see it.
    var isWindowOpen = false { didSet { reload() } }
    private(set) var rows: [Connection] = []
    private(set) var rate = Traffic()
    /// The last five rates, twenty seconds, for the menu bar. In whole KB/s and averages of two samples, because drawing there
    /// costs more CPU time than all the recording.
    private(set) var latestRates = [Traffic](repeating: Traffic(), count: 5)
    @ObservationIgnored private var previousRate = Traffic()
    @ObservationIgnored private var samples = [Traffic](repeating: Traffic(), count: 50)
    /// The highest rate of each six seconds of the last five minutes, oldest first. Only kept up to date while the panel is open,
    /// because macOS keeps the closed panel and would draw the charts again and again.
    private(set) var history = [Traffic](repeating: Traffic(), count: 50)
    private(set) var recentPrograms: [String] = []
    /// Open connections per app name.
    private(set) var openCounts: [String: Int] = [:]
    private(set) var recentlyBlocked: [Connection] = []
    var isPanelOpen = false { didSet { Task { await refreshPanel() } } }
    private(set) var problem: String?

    @ObservationIgnored private var recorder: Recorder?
    @ObservationIgnored private var recording: Task<Void, Never>?
    @ObservationIgnored private var reloading: Task<Void, Never>?
    @ObservationIgnored private var activity: (any NSObjectProtocol)?

    /// `sample` is for snapshots: the model shows these rows and records nothing.
    init(sample: [Connection]? = nil) {
        if let sample {
            (rows, rate) = (sample, Traffic(bytesIn: 1_240_000, bytesOut: 86_000))
            guard !sample.isEmpty else { return }
            history = (0..<50).map { index in
                let (bytesIn, bytesOut): (Int, Int) = (index % 13 == 4 ? 1_100_000 : index * 2_000, index % 17 == 9 ? 789_000 : 40_000)
                return Traffic(bytesIn: Int64(bytesIn), bytesOut: Int64(bytesOut))
            }
            recentPrograms = sample.map(\.program)
            openCounts = ["Mail": 12, "sshd-session": 1]
            recentlyBlocked = sample.filter { $0.blockedBy != nil }
            return
        }
        do {
            let recorder = try Recorder()
            self.recorder = recorder
            // Without this macOS slows the app down as soon as its window is closed.
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Netzwerkprotokoll")
            recording = Task { await recorder.run() }
            Task { await refreshRegularly(recorder) }
        } catch is AlreadyRecording {
            exit(0)
        } catch {
            problem = error.localizedDescription
        }
    }

    func stop() { recording?.cancel() }

    private func refreshRegularly(_ recorder: Recorder) async {
        var round = 0
        while true {
            let (newRate, newProblem) = (await recorder.rate, await recorder.problem)
            let isWindowVisible = isWindowVisible
            // macOS keeps the closed panel and would draw its tiles again with every new rate.
            if isPanelOpen || isWindowVisible, rate != newRate { rate = newRate }
            if round % 2 == 1, CGDisplayIsAsleep(CGMainDisplayID()) == 0 {
                func average(_ value: KeyPath<Traffic, Int64>) -> Int64 { ((previousRate[keyPath: value] + newRate[keyPath: value]) / 2 + 500) / 1000 * 1000 }
                let newLatest = Array(latestRates.dropFirst()) + [Traffic(bytesIn: average(\.bytesIn), bytesOut: average(\.bytesOut))]
                if latestRates != newLatest { latestRates = newLatest }
            }
            previousRate = newRate
            if round % 3 == 0 { samples = samples.dropFirst() + [newRate] } else {
                samples[49] = Traffic(bytesIn: max(samples[49].bytesIn, newRate.bytesIn), bytesOut: max(samples[49].bytesOut, newRate.bytesOut))
            }
            await refreshPanel()
            if problem != newProblem { problem = newProblem }
            // Reading and sorting the log costs more than the short list of open connections.
            if isWindowVisible, scope.isLive || round % 5 == 0 { reload() }
            round += 1
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// False while the window is minimized or completely covered.
    private var isWindowVisible: Bool {
        NSApp.windows.contains { $0.identifier?.rawValue.hasPrefix("monitor") == true && $0.occlusionState.contains(.visible) }
    }

    private func refreshPanel() async {
        guard isPanelOpen, let recorder else { return }
        let newRate = await recorder.rate
        if rate != newRate { rate = newRate }
        history = samples
        recentPrograms = await recorder.recentPrograms
        openCounts = Dictionary(await recorder.active.map { ($0.appName, 1) }, uniquingKeysWith: +)
        // One app that keeps trying should not fill the whole list.
        let blocked = (try? await recorder.log(onlyBlocked: true, limit: 2000)) ?? []
        var seen = Set<String>()
        recentlyBlocked = Array(blocked.filter { seen.insert($0.appName).inserted }.prefix(3))
    }

    private func reload() {
        guard isWindowOpen, let recorder else { return }
        reloading?.cancel()
        reloading = Task {
            do {
                let result = try await connections(recorder, limit: Self.logLimit)
                guard !Task.isCancelled else { return }
                let sorted = result.sorted(using: sortOrder)
                // `lastSeen` changes every time but is not shown. Without this check the whole table is built again.
                if !rows.elementsEqual(sorted, by: { ($0.id, $0.bytesIn, $0.bytesOut) == ($1.id, $1.bytesIn, $1.bytesOut) }) { rows = sorted }
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func connections(_ recorder: Recorder, limit: Int) async throws -> [Connection] {
        let search = search.trimmingCharacters(in: .whitespaces)
        return switch scope {
        case .active, .map: await recorder.active.filter { $0.matches(search) && !(hidesLocal && $0.remote.isThisMac) }
        case .log, .blocked: try await recorder.log(search: search, onlyBlocked: scope == .blocked, hidesLocal: hidesLocal, limit: limit)
        }
    }

    /// Exports what the current scope and search match, without the row limit of the table.
    func export() async {
        guard let recorder else { return }
        do {
            let all = try await connections(recorder, limit: -1)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.commaSeparatedText]
            panel.nameFieldStringValue = "Netzwerk \(scope.rawValue) \(Date.now.formatted(.iso8601.year().month().day())).csv"
            guard panel.runModal() == .OK, let file = panel.url else { return }
            // Not on the main thread, a full log takes about a second.
            try await Task.detached { try CSV.text(all).write(to: file, atomically: true, encoding: .utf8) }.value
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func openLuLu() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.objective-see.lulu.app") else {
            let alert = NSAlert()
            alert.messageText = "LuLu ist nicht installiert"
            alert.runModal()
            return
        }
        AppDelegate.closePanel?()
        NSWorkspace.shared.openApplication(at: app, configuration: .init())
    }
}
