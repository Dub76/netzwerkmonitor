import Foundation

public enum CSV {
    /// Semicolons and a byte order mark, so that a German Excel opens the file correctly.
    public static func text(_ connections: [Connection]) -> String {
        let header = ["Beginn", "Zuletzt gesehen", "App", "Programm", "Ziel", "Port", "Protokoll", "Richtung", "Empfangen (Bytes)", "Gesendet (Bytes)", "Blockiert durch"]
        let rows = connections.map { c in
            [c.started.formatted(.iso8601), c.lastSeen.formatted(.iso8601), c.appName, c.program, c.remote.host, String(c.remote.port),
             c.transport, c.direction == .incoming ? "eingehend" : "ausgehend", String(c.bytesIn), String(c.bytesOut), c.blockedBy ?? ""]
        }
        return "\u{FEFF}" + ([header] + rows).map { $0.map(field).joined(separator: ";") + "\r\n" }.joined()
    }

    private static func field(_ text: String) -> String {
        guard text.contains(where: { $0 == ";" || $0 == "\"" || $0.isNewline }) else { return text }
        return "\"" + text.replacing("\"", with: "\"\"") + "\""
    }
}
