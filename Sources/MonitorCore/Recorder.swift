import Darwin
import Foundation

/// Watches the network and writes every connection to the log.
public actor Recorder {
    public static let defaultFile = URL.applicationSupportDirectory.appending(path: "Netzwerkmonitor/connections.sqlite")
    private static let keepFor: TimeInterval = 30 * 24 * 3600

    private let store: ConnectionStore
    private var tracker: ConnectionTracker
    private var lastSample: Date?
    private var lastCleanup = Date.distantPast
    private var parser = NettopParser()
    private var problems: [Source: String] = [:]

    public init(file: URL = defaultFile) throws {
        store = try ConnectionStore(file: file)
        tracker = ConnectionTracker(resuming: try store.connections(since: Self.bootTime).filter { $0.blockedBy == nil })
    }

    /// The connections that are open now.
    public var active: [Connection] { tracker.active }

    /// The last problem while reading or saving, nil when all is well.
    public var problem: String? { problems.values.first }

    /// Newest first, blocked ones included.
    public func log(search: String = "", onlyBlocked: Bool = false, limit: Int = -1) throws -> [Connection] {
        try store.connections(search: search, onlyBlocked: onlyBlocked, limit: limit)
    }

    /// Programs with the latest traffic, newest first.
    public private(set) var recentPrograms: [String] = []

    /// Bytes per second to and from other computers.
    public private(set) var rate = Traffic()

    /// Runs until the task is cancelled.
    public func run() async {
        async let connections: Void = watch(.nettop)
        async let blocked: Void = watch(.lulu)
        _ = await (connections, blocked)
    }

    private enum Source {
        case nettop, lulu

        var command: [String] { self == .nettop ? NettopParser.command : LuLuLog.command }
    }

    /// Reads a program's output and starts it again if it ends.
    private func watch(_ source: Source) async {
        while !Task.isCancelled {
            if source == .nettop { parser = NettopParser() }
            do {
                for try await line in lines(of: source.command) {
                    do { try handle(line, from: source) } catch { problems[source] = error.localizedDescription }
                }
                if !Task.isCancelled { problems[source] = "\(source.command[0]) ended" }
            } catch {
                problems[source] = error.localizedDescription
            }
            try? await Task.sleep(for: .seconds(5))
        }
    }

    private func handle(_ line: String, from source: Source) throws {
        switch source {
        case .nettop:
            guard let rows = parser.feed(line) else { return }
            try record(rows)
        case .lulu:
            // The first line is a notice from the log tool, it shows that the stream runs.
            if let connection = LuLuLog.parse(line) { try store.save([connection]) }
        }
        problems[source] = nil
    }

    private func record(_ rows: [SocketRow]) throws {
        let now = Date()
        let changed = tracker.update(rows, at: now, path: Self.path)
        try store.save(changed)
        recentPrograms = Self.recent(recentPrograms, adding: changed)
        if let lastSample {
            let seconds = max(now.timeIntervalSince(lastSample), 1)
            rate = Traffic(bytesIn: Int64(Double(tracker.traffic.bytesIn) / seconds), bytesOut: Int64(Double(tracker.traffic.bytesOut) / seconds))
        }
        lastSample = now
        if now.timeIntervalSince(lastCleanup) > 24 * 3600 {
            try store.delete(before: now - Self.keepFor)
            lastCleanup = now
        }
    }

    /// Apps with traffic now come first. Within both groups the order stays, so that the list does not jump.
    static func recent(_ programs: [String], adding changed: [Connection]) -> [String] {
        var busy: [String: String] = [:]
        for connection in changed where !connection.remote.isThisMac { busy[connection.appName] = connection.program }
        let known = programs.map { (name: Connection.appName(of: $0), program: $0) }
        let new = busy.filter { name, _ in !known.contains { $0.name == name } }.sorted { $0.key < $1.key }.map(\.value)
        return Array((new + known.filter { busy[$0.name] != nil }.map(\.program) + known.filter { busy[$0.name] == nil }.map(\.program)).prefix(5))
    }

    private static func path(of pid: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }

    /// Process ids are only unique until the next restart of the Mac.
    private static var bootTime: Date {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0 else { return .now }
        return Date(timeIntervalSince1970: Double(time.tv_sec))
    }
}
