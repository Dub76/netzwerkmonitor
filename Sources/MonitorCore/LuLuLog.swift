import Foundation

/// Reads the entries that LuLu writes to the system log for each blocked connection.
enum LuLuLog {
    static let command = ["/usr/bin/log", "stream", "--style", "ndjson", "--predicate",
                          #"subsystem == "com.objective-see.lulu" AND eventMessage BEGINSWITH "blocked""#]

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
        return Connection(started: time, lastSeen: time, program: String(match.1), transport: "", local: "",
                          remote: remote, direction: .outgoing, blockedBy: String(match.3))
    }

    private static func date(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        return formatter.date(from: text)
    }
}
