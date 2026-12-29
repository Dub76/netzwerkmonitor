import AppKit
import Testing
@testable import MonitorCore
@testable import Netzwerkmonitor

private let header = ",interface,state,bytes_in,bytes_out,"
private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func sample(_ lines: String...) -> [SocketRow] {
    var parser = NettopParser()
    _ = parser.feed(header)
    for line in lines { _ = parser.feed(line) }
    return parser.feed(header) ?? []
}

private func temporaryFile() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "\(UUID())/log.sqlite")
}

private func connection(_ host: String = "192.0.2.1", seen: Date = now, blockedBy: String? = nil) -> Connection {
    Connection(started: now, lastSeen: seen, pid: 7, program: "/usr/bin/curl", transport: "tcp4", local: "10.0.0.2:5000",
               remote: Endpoint(host: host, port: 443), direction: .outgoing, bytesIn: 5, bytesOut: 6, blockedBy: blockedBy)
}

@Test func readsEndpoints() {
    #expect(Endpoint("192.0.2.1:443") == Endpoint(host: "192.0.2.1", port: 443))
    #expect(Endpoint("example.com:443") == Endpoint(host: "example.com", port: 443))
    #expect(Endpoint("fe80::1%en0.49153") == Endpoint(host: "fe80::1%en0", port: 49153))
    #expect(Endpoint("[2001:db8::1]:443") == Endpoint(host: "2001:db8::1", port: 443))
    for wildcard in ["*:*", "*.*", "*:5353", "*.5353", ""] { #expect(Endpoint(wildcard) == nil) }
}

@Test func readsNettopSample() {
    let rows = sample("AirPlay Receive.1345,,,0,0,", "tcp4 *:5000<->*:*,,Listen,,,",
                      "Foo, Inc.99,,,34543,39371,", "tcp4 10.0.0.2:61548<->192.0.2.24:5223,en0,Established,34543,39371,")
    #expect(rows.count == 2)
    #expect(rows[0].process == "AirPlay Receive" && rows[0].pid == 1345 && rows[0].state == "Listen")
    #expect(rows[1] == SocketRow(pid: 99, process: "Foo, Inc", transport: "tcp4", local: "10.0.0.2:61548",
                                 remote: "192.0.2.24:5223", state: "Established", bytesIn: 34543, bytesOut: 39371))
}

@Test func ignoresLinesBeforeTheFirstHeader() {
    var parser = NettopParser()
    #expect(parser.feed("apsd.578,,,1,1,") == nil)
    #expect(parser.feed(header) == nil)
    #expect(parser.feed(header) == [])
}

@Test func followsAConnectionUntilItEnds() {
    var tracker = ConnectionTracker()
    let first = tracker.update(sample("curl.7,,,1,1,", "tcp4 10.0.0.2:5000<->192.0.2.1:443,en0,Established,10,20,"), at: now) { _ in "/usr/bin/curl" }
    #expect(first.count == 1 && first[0].program == "/usr/bin/curl" && first[0].direction == .outgoing)

    let idle = tracker.update(sample("curl.7,,,1,1,", "tcp4 10.0.0.2:5000<->192.0.2.1:443,en0,Established,10,20,"), at: now + 2) { _ in nil }
    #expect(idle.isEmpty)

    let ended = tracker.update([], at: now + 4) { _ in nil }
    #expect(ended.map(\.id) == first.map(\.id) && ended[0].lastSeen == now + 2)
    #expect(tracker.active.isEmpty)
}

@Test func ignoresSocketsThatNeverConnected() {
    var tracker = ConnectionTracker()
    _ = tracker.update(sample("new.7,,,0,0,", "tcp4 10.0.0.2:5000<->192.0.2.1:443,en0,Closed,,,",
                              "tcp4 10.0.0.2:5001<->192.0.2.1:443,en0,Closed,5,6,"), at: now) { _ in nil }
    #expect(tracker.active.map(\.local) == ["10.0.0.2:5001"])
}

@Test func connectionToAListeningPortIsIncoming() {
    var tracker = ConnectionTracker()
    let changed = tracker.update(sample("launchd.1,,,0,0,", "tcp6 *.22<->*.*,,Listen,,,",
                                        "sshd.50,,,1,1,", "tcp6 fe80::1%en0.22<->fe80::2%en0.50000,en0,Established,1,1,"), at: now) { _ in nil }
    #expect(changed.count == 1 && changed[0].direction == .incoming && changed[0].program == "sshd")
}

@Test func lowerByteCountIsANewConnection() {
    var tracker = ConnectionTracker()
    _ = tracker.update(sample("curl.7,,,0,0,", "tcp4 10.0.0.2:5000<->192.0.2.1:443,en0,Established,10,20,"), at: now) { _ in nil }
    let changed = tracker.update(sample("curl.7,,,0,0,", "tcp4 10.0.0.2:5000<->192.0.2.1:443,en0,Established,1,2,"), at: now + 2) { _ in nil }
    #expect(Set(changed.map(\.id)).count == 2)
    #expect(tracker.active.map(\.bytesIn) == [1])
}

@Test func resumesStoredConnections() {
    var tracker = ConnectionTracker(resuming: [connection()])
    let id = tracker.active[0].id
    let changed = tracker.update(sample("curl.7,,,0,0,", "tcp4 10.0.0.2:5000<->192.0.2.1:443,en0,Established,50,60,"), at: now + 60) { _ in nil }
    #expect(changed.map(\.id) == [id] && changed[0].bytesIn == 50 && changed[0].started == now)

    // Ended while the app was not running: already in the log, nothing to save.
    var later = ConnectionTracker(resuming: [connection()])
    #expect(later.update([], at: now + 60) { _ in nil }.isEmpty && later.active.isEmpty)
}

@Test func readsLuLuLogEntry() throws {
    let line = #"{"timestamp":"2026-12-28 07:58:20.798430+0100","eventMessage":"blocked \/Applications\/My App.app\/Contents\/MacOS\/My App -> 192.0.2.1:443 (rule: RULE: pid: all, endpoint addr: *, action: 0)"}"#
    let blocked = try #require(LuLuLog.parse(line))
    #expect(blocked.program == "/Applications/My App.app/Contents/MacOS/My App" && blocked.appName == "My App")
    #expect(blocked.remote == Endpoint(host: "192.0.2.1", port: 443))
    #expect(blocked.blockedBy == "RULE: pid: all, endpoint addr: *, action: 0")
    #expect(abs(blocked.started.timeIntervalSince(try Date("2026-12-28T06:58:20Z", strategy: .iso8601)) - 0.798) < 0.01)
    #expect(LuLuLog.parse(line)?.id == blocked.id)
    #expect(LuLuLog.parse(line.replacingOccurrences(of: "20.798430", with: "20.798431"))?.id != blocked.id)
    #expect(LuLuLog.parse("Filtering the log data using \"subsystem == ...\"") == nil)
}

@Test func storesUpdatesAndDeletes() throws {
    let file = temporaryFile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let store = try ConnectionStore(file: file)
    var open = connection()
    let blocked = connection("2001:db8::1", seen: now - 100, blockedBy: "it's a rule")
    try store.save([open, blocked])
    open.bytesIn = 500
    open.lastSeen = now + 10
    try store.save([open])
    #expect(try ConnectionStore(file: file).connections() == [open, blocked])
    #expect(try store.connections(limit: 1) == [open])

    try store.delete(before: now)
    #expect(try store.connections() == [open])
    let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
}

@Test func searchesTheLog() throws {
    let file = temporaryFile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let store = try ConnectionStore(file: file)
    let (open, blocked) = (connection(seen: now + 1), connection("example.com", blockedBy: "rule"))
    try store.save([open, blocked])
    for (search, expected) in [("", [open, blocked]), ("CURL", [open, blocked]), ("Example", [blocked]), ("443", [open, blocked]), ("44", []), ("%", [])] {
        #expect(try store.connections(search: search) == expected)
        #expect([open, blocked].filter { $0.matches(search) } == expected)
    }
    #expect(try store.connections(onlyBlocked: true) == [blocked])

    var umlaut = connection(seen: now + 2)
    umlaut.id = UUID()
    umlaut.program = "/Applications/Übersicht.app/Contents/MacOS/Übersicht"
    try store.save([umlaut])
    #expect(try store.connections(search: "übersicht") == [umlaut] && umlaut.matches("übersicht"))
    try store.delete(before: now + 3)
    try store.save([open, blocked])

    let local = ["127.0.0.1", "127.0.0.53", "::1", "fe80::1%lo0", "localhost"].map { connection($0) }
    try store.save(local)
    #expect(local.allSatisfy(\.remote.isThisMac) && !open.remote.isThisMac)
    #expect(try store.connections(hidesLocal: true) == [open, blocked])
    #expect(try store.connections().count == 7)
}

@Test func countsOnlyNewTrafficToOtherComputers() {
    var tracker = ConnectionTracker()
    func update(_ bytes: Int, _ local: Int) {
        _ = tracker.update(sample("curl.7,,,0,0,", "tcp4 10.0.0.2:5000<->192.0.2.1:443,en0,Established,\(bytes),\(bytes * 2),",
                                  "tcp4 127.0.0.1:5001<->127.0.0.1:80,lo0,Established,\(local),\(local),"), at: now) { _ in nil }
    }
    update(1000, 1000)
    #expect(tracker.traffic == Traffic())
    update(1100, 9000)
    #expect(tracker.traffic == Traffic(bytesIn: 100, bytesOut: 200))
    update(30, 9000) // the port was used again
    #expect(tracker.traffic == Traffic(bytesIn: 30, bytesOut: 60))
}

@Test func recentProgramsStartWithTheBusyOnes() {
    func busy(_ program: String, _ host: String = "192.0.2.1") -> Connection {
        var row = connection(host)
        row.program = program
        return row
    }
    let mail = "/Applications/Mail.app/Contents/MacOS/Mail"
    #expect(Recorder.recent(["/a", "/b", mail], adding: [busy(mail), busy("/c"), busy("/d", "127.0.0.1")], at: now) == ["/c", mail, "/a", "/b"])
    #expect(Recorder.recent(["/a", "/b"], adding: [busy("/b"), busy("/a")], at: now) == ["/a", "/b"])
    // Seen last before this sample, so it ended.
    #expect(Recorder.recent(["/a"], adding: [connection(seen: now - 60)], at: now) == ["/a"])
}

@Test func reportsMissingSamples() async throws {
    let file = temporaryFile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let recorder = try Recorder(file: file)
    #expect(await recorder.problem(at: .now) == nil)
    #expect(await recorder.problem(at: .now + 16) != nil)
}

@Test func appSearchFindsHelpers() {
    let app = "/Applications/Mail.app/Contents/"
    var helper = connection()
    helper.program = app + "Frameworks/Helper.app/Contents/MacOS/Helper"
    #expect(helper.matches(Connection.appSearch(for: app + "MacOS/Mail")))
    #expect(Connection.appSearch(for: helper.program) == "/Applications/Mail.app/")
    #expect(Connection.appSearch(for: "/usr/bin/curl") == "/usr/bin/curl")
}

@MainActor @Test func findsCountries() throws {
    let world = try World(folder: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Map").standardized)
    for (host, country) in [("8.8.8.8", "US"), ("193.99.144.80", "DE"), ("2a02:2e0:3fe:1001:302::", "DE"), ("192.168.1.1", nil), ("127.0.0.1", nil),
                            ("0.0.0.0", nil), ("255.255.255.255", nil), ("::1", nil), ("fe80::1%en0", nil), ("fd00::1", nil), ("example.com", nil)] as [(String, String?)] {
        #expect(world.lookup.country(of: host) == country, "\(host)")
    }
    #expect(world.center(of: "SG") != nil && world.center(of: "GI") != nil && world.center(of: "") == nil)
    for country in ["US", "DE", "BR", "AU"] { #expect(world.code(at: try #require(world.center(of: country))) == country) }
    #expect(world.code(at: CGPoint(x: -1, y: 0)) == nil && world.code(at: CGPoint(x: world.size.width, y: world.size.height)) == nil)

    var large = connection("8.8.8.8")
    large.bytesIn = 1000
    let places = Place.all([connection("193.99.144.80"), large, connection("8.8.4.4"), connection("10.0.0.1")]) { world.lookup.country(of: $0) }
    #expect(places.map(\.id) == ["US", "", "DE"] || places.map(\.id) == ["US", "DE", ""])
    #expect(places[0].connections.count == 2 && places[0].traffic == Traffic(bytesIn: 1005, bytesOut: 12))
}

@Test func remembersColors() throws {
    let name = "test-\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(ChartColors(from: defaults) == ChartColors())
    let colors = ChartColors(sent: NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1), received: NSColor(srgbRed: 0, green: 0.5, blue: 1, alpha: 1))
    colors.save(to: defaults)
    #expect(ChartColors(from: defaults) == colors)
    for palette in ChartColors.palettes {
        palette.colors.save(to: defaults)
        #expect(ChartColors(from: defaults) == palette.colors)
        // One changed color must not turn the other one into a fixed value, black bars can not be seen in dark mode.
        let mixed = ChartColors(sent: palette.colors.sent, received: colors.received)
        mixed.save(to: defaults)
        #expect(ChartColors(from: defaults) == mixed)
    }
    // Stored before the palette got its new name.
    defaults.set("Icon", forKey: "sentColor")
    defaults.set("Icon", forKey: "receivedColor")
    #expect(ChartColors(from: defaults) == ChartColors.palettes.first { $0.name == "Petrol" }?.colors)
}

@Test func writesShortRates() {
    let german = Locale(identifier: "de_DE")
    for (bytes, text) in [(0, "0 K"), (499, "0 K"), (86_000, "86 K"), (999_499, "999 K"), (999_500, "1,0 M"), (1_240_000, "1,2 M"),
                          (9_960_000, "10 M"), (340_000_000, "340 M"), (2_500_000_000, "2,5 G")] as [(Int64, String)] {
        #expect(compactRate(bytes, locale: german) == text)
    }
}

@Test func writesCSV() {
    var row = connection(blockedBy: #"a "quoted"; rule"#)
    row.program = "/Applications/A;B.app/Contents/MacOS/A"
    let lines = CSV.text([row]).split(separator: "\r\n")
    #expect(lines.count == 2 && lines[0].hasPrefix("\u{FEFF}Beginn;"))
    #expect(lines[1] == #"2027-01-15T08:00:00Z;2027-01-15T08:00:00Z;"A;B";"/Applications/A;B.app/Contents/MacOS/A";192.0.2.1;443;tcp4;ausgehend;5;6;"a ""quoted""; rule""#)
}

@Test func allowsOneRecorderPerLog() throws {
    let file = temporaryFile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    var first: Recorder? = try Recorder(file: file)
    #expect(throws: AlreadyRecording.self) { try Recorder(file: file) }
    withExtendedLifetime(first) {}
    first = nil
    #expect(throws: Never.self) { try Recorder(file: file) }
}

/// Uses the real network of this Mac: `LIVE=1 swift test --filter live`
@Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE"] != nil))
func liveRecording() async throws {
    let file = temporaryFile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let recorder = try Recorder(file: file)
    let task = Task { await recorder.run() }
    try await Task.sleep(for: .seconds(4))
    // The session keeps the connection open for a while, so that a sample must contain it.
    let (_, response) = try await URLSession.shared.data(for: URLRequest(url: URL(string: "https://objective-see.org")!, cachePolicy: .reloadIgnoringLocalCacheData))
    #expect((response as? HTTPURLResponse)?.statusCode == 200)
    let curl = try Process.run(URL(filePath: "/usr/bin/curl"), arguments: ["-s", "-o", "/dev/null", "-m", "5", "https://objective-see.org"])
    curl.waitUntilExit()
    try await Task.sleep(for: .seconds(6))
    let (active, log, problem) = (await recorder.active, try await recorder.log(limit: 1000), await recorder.problem)
    task.cancel()
    await task.value
    print("active \(active.count), log \(log.count), incoming \(log.count { $0.direction == .incoming }), blocked \(log.count { $0.blockedBy != nil }), full paths \(log.count { $0.program.hasPrefix("/") }), curl exit \(curl.terminationStatus)")
    #expect(problem == nil)
    #expect(!active.isEmpty && log.contains { $0.pid == getpid() && $0.remote.port == 443 })
}
