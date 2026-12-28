import CryptoKit
import Foundation

/// Reads the entries that LuLu writes to the system log for each blocked connection.
enum LuLuLog {
    private static let filter = ["--style", "ndjson", "--predicate",
                                 #"subsystem == "com.objective-see.lulu" AND eventMessage BEGINSWITH "blocked""#]
    /// `script` ends the stream together with this app, also after a crash. On its own it would stay until LuLu blocks again.
    static let command = ["/usr/bin/script", "-q", "/dev/null", "/usr/bin/log", "stream"] + filter

    static func command(since date: Date) -> [String] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return ["/usr/bin/log", "show", "--start", formatter.string(from: date)] + filter
    }

    private struct Entry: Decodable {
        let timestamp: String
        let eventMessage: String
    }

    /// Message format: `blocked <path> -> <endpoint> (rule: <rule>)`
    static func parse(_ line: String) -> Connection? {
        guard let entry = try? JSONDecoder().decode(Entry.self, from: Data(line.utf8)),
              let time = date(entry.timestamp),
              let match = entry.eventMessage.wholeMatch(of: /blocked (.+?) -> (\S+) \(rule: (.*)\)/.dotMatchesNewlines()),
              let remote = Endpoint(match.2) else { return nil }
        // The same entry always gets the same id, so reading it twice does not store it twice.
        let hash = Array(SHA256.hash(data: Data((entry.timestamp + entry.eventMessage).utf8)))
        let id = hash.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
        return Connection(id: id, started: time, lastSeen: time, program: String(match.1), transport: "", local: "",
                          remote: remote, direction: .outgoing, blockedBy: String(match.3))
    }

    private static func date(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        return formatter.date(from: text)
    }
}
