import Foundation

/// One socket line of nettop.
struct SocketRow: Equatable {
    var pid: Int32
    var process: String
    var transport: String
    var local: String
    var remote: String
    var state: String
    var bytesIn: Int64
    var bytesOut: Int64
}

/// Collects nettop's CSV lines into samples. A sample is complete when the header of the next one arrives.
struct NettopParser {
    /// `script` gives nettop a terminal. Through a pipe its output arrives in 16 KB blocks, many seconds late.
    /// It also ends nettop when this app crashes; on its own nettop would go on and use a whole CPU core.
    static let command = ["/usr/bin/script", "-q", "/dev/null", "/usr/bin/nettop", "-L", "0", "-s", "2", "-x", "-n", "-J", "interface,state,bytes_in,bytes_out"]
    private static let header = ",interface,state,bytes_in,bytes_out,"

    private var rows: [SocketRow]?
    private var process: (name: String, pid: Int32)?

    mutating func feed(_ line: String) -> [SocketRow]? {
        if line == Self.header {
            defer { (rows, process) = ([], nil) }
            return rows
        }
        // Read from the end, because a process name can contain commas.
        let fields = line.split(separator: ",", omittingEmptySubsequences: false)
        guard rows != nil, fields.count >= 6 else { return nil }
        let name = fields.dropLast(5).joined(separator: ",")
        let values = Array(fields.suffix(5))

        if let arrow = name.range(of: "<->"), let space = name.firstIndex(of: " "), space < arrow.lowerBound {
            guard let process else { return nil }
            rows?.append(SocketRow(
                pid: process.pid, process: process.name,
                transport: String(name[..<space]),
                local: String(name[name.index(after: space)..<arrow.lowerBound]),
                remote: String(name[arrow.upperBound...]),
                state: String(values[1]),
                bytesIn: Int64(values[2]) ?? 0, bytesOut: Int64(values[3]) ?? 0))
        } else if let dot = name.lastIndex(of: "."), let pid = Int32(name[name.index(after: dot)...]) {
            process = (String(name[..<dot]), pid)
        } else {
            process = nil
        }
        return nil
    }
}
