import Foundation

/// Turns nettop samples into connections with a beginning and an end.
struct ConnectionTracker {
    private struct Key: Hashable {
        let pid: Int32?
        let transport, local: String
        let remote: Endpoint
    }

    private var known: [Key: Connection] = [:]
    /// Bytes to and from other computers in the last sample.
    private(set) var traffic = Traffic()
    private var isFirstSample = true

    var active: [Connection] { Array(known.values) }

    /// `resuming`: connections stored before a restart. nettop counts bytes since the socket was opened, so a new entry would count them twice.
    init(resuming stored: [Connection] = []) {
        for connection in stored { known[Self.key(connection)] = connection }
    }

    /// Returns the connections to save: new ones, those with new traffic, and those that ended.
    mutating func update(_ rows: [SocketRow], at now: Date, path: (Int32) -> String?) -> [Connection] {
        // nettop does not tell the direction: a connection on a port someone listens on came from outside.
        let listening = Set(rows.filter { $0.state == "Listen" }.compactMap { Self.port($0.local) })
        var current: [Key: Connection] = [:]
        var changed: [Connection] = []

        traffic = Traffic()
        defer { isFirstSample = false }

        for row in rows {
            // Sockets without a fixed remote side (listeners, mDNS) are not connections.
            guard let remote = Endpoint(row.remote) else { continue }
            // Never connected, for example because LuLu still asks or has blocked it.
            if row.state == "Closed", row.bytesIn == 0, row.bytesOut == 0 { continue }
            let key = Key(pid: row.pid, transport: row.transport, local: row.local, remote: remote)
            defer {
                // The first sample holds everything since each socket was opened, that is no current traffic.
                if !isFirstSample, !remote.isThisMac {
                    let old = known[key].flatMap { $0.id == current[key]?.id ? $0 : nil }
                    traffic.bytesIn += row.bytesIn - (old?.bytesIn ?? 0)
                    traffic.bytesOut += row.bytesOut - (old?.bytesOut ?? 0)
                }
            }
            if var connection = known[key], connection.bytesIn <= row.bytesIn, connection.bytesOut <= row.bytesOut {
                let hasTraffic = connection.bytesIn != row.bytesIn || connection.bytesOut != row.bytesOut
                (connection.bytesIn, connection.bytesOut, connection.lastSeen) = (row.bytesIn, row.bytesOut, now)
                current[key] = connection
                if hasTraffic { changed.append(connection) }
            } else {
                if let replaced = known[key] { changed.append(replaced) }
                let isIncoming = row.transport.hasPrefix("tcp") && Self.port(row.local).map(listening.contains) == true
                let connection = Connection(
                    started: now, lastSeen: now, pid: row.pid, program: path(row.pid) ?? row.process,
                    transport: row.transport, local: row.local, remote: remote,
                    direction: isIncoming ? .incoming : .outgoing, bytesIn: row.bytesIn, bytesOut: row.bytesOut)
                current[key] = connection
                changed.append(connection)
            }
        }
        // Before the first sample `known` comes from the log, so what ended since then is already stored.
        if !isFirstSample { changed += known.filter { current[$0.key] == nil }.values }
        known = current
        return changed
    }

    private static func key(_ connection: Connection) -> Key {
        Key(pid: connection.pid, transport: connection.transport, local: connection.local, remote: connection.remote)
    }

    private static func port(_ address: String) -> Int? {
        address.lastIndex(where: { $0 == ":" || $0 == "." }).flatMap { Int(address[address.index(after: $0)...]) }
    }
}
