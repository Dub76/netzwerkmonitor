import Foundation

public enum Direction: String, Sendable {
    case incoming, outgoing
}

public struct Endpoint: Hashable, Sendable {
    public let host: String
    public let port: Int

    public init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    /// Reads `1.2.3.4:443`, `example.com:443`, `[fe80::1]:443` and the BSD form `fe80::1%en0.443`. Wildcards give nil.
    public init?(_ text: some StringProtocol) {
        let isBareIPv6 = !text.hasPrefix("[") && text.count(where: { $0 == ":" }) > 1
        guard let separator = text.lastIndex(of: isBareIPv6 ? "." : ":"),
              let port = Int(text[text.index(after: separator)...]) else { return nil }
        let host = text[..<separator].trimmingCharacters(in: ["[", "]"])
        guard !host.isEmpty, host != "*" else { return nil }
        self.init(host: host, port: port)
    }

    /// The log search has the same rule in SQL.
    public var isThisMac: Bool { host.hasPrefix("127.") || ["::1", "fe80::1%lo0", "localhost"].contains(host) }
}

public struct Traffic: Equatable, Sendable {
    public var bytesIn: Int64
    public var bytesOut: Int64

    public init(bytesIn: Int64 = 0, bytesOut: Int64 = 0) {
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
    }
}

/// At most four characters plus a space, for the menu bar: `0 K`, `86 K`, `1,2 M`, `340 M`.
public func compactRate(_ bytes: Int64, locale: Locale = .current) -> String {
    var value = Double(bytes) / 1000
    var units = ["K", "M", "G"][...]
    // 999.5 would be shown as 1000.
    while value >= 999.5, units.count > 1 {
        value /= 1000
        units.removeFirst()
    }
    let digits = units.first != "K" && value < 9.95 ? 1 : 0
    return value.formatted(.number.precision(.fractionLength(digits)).locale(locale)) + " " + units.first!
}

public struct Connection: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var started: Date
    public var lastSeen: Date
    public var pid: Int32?
    /// Full path of the program, or the short process name if macOS does not give the path.
    public var program: String
    public var transport: String
    public var local: String
    public var remote: Endpoint
    public var direction: Direction
    public var bytesIn: Int64
    public var bytesOut: Int64
    /// The LuLu rule that blocked the connection, nil if it was not blocked.
    public var blockedBy: String?

    public init(id: UUID = UUID(), started: Date, lastSeen: Date, pid: Int32? = nil, program: String, transport: String, local: String,
                remote: Endpoint, direction: Direction, bytesIn: Int64 = 0, bytesOut: Int64 = 0, blockedBy: String? = nil) {
        (self.id, self.started, self.lastSeen, self.pid, self.program) = (id, started, lastSeen, pid, program)
        (self.transport, self.local, self.remote, self.direction) = (transport, local, remote, direction)
        (self.bytesIn, self.bytesOut, self.blockedBy) = (bytesIn, bytesOut, blockedBy)
    }

    /// Same rule as the search in the log: part of the program path or address, or the exact port.
    public func matches(_ search: String) -> Bool {
        search.isEmpty || program.localizedCaseInsensitiveContains(search)
            || remote.host.localizedCaseInsensitiveContains(search) || String(remote.port) == search
    }

    /// `Safari` for `/Applications/Safari.app/Contents/MacOS/Safari`; helpers count as their outer app.
    public var appName: String { Self.appName(of: program) }

    /// Finds all programs of the same app in the log: the path up to the outer `.app`, or the whole path without one.
    public static func appSearch(for program: String) -> String {
        program.range(of: ".app/").map { String(program[..<$0.upperBound]) } ?? program
    }

    public static func appName(of program: String) -> String {
        let parts = program.split(separator: "/")
        if let bundle = parts.first(where: { $0.hasSuffix(".app") }) { return String(bundle.dropLast(4)) }
        return parts.last.map(String.init) ?? program
    }
}
