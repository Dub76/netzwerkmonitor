import Foundation
import SQLite3

public struct StoreError: Error, LocalizedError {
    let message: String
    public var errorDescription: String? { message }
}

/// The log of all connections in one SQLite file.
final class ConnectionStore {
    private var database: OpaquePointer?

    init(file: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        // Created first, so that the log is never readable for other users.
        if !files.fileExists(atPath: file.path) {
            guard files.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw StoreError(message: "Cannot create \(file.path)")
            }
        }
        guard sqlite3_open(file.path, &database) == SQLITE_OK else { throw error }
        sqlite3_busy_timeout(database, 2000)
        // SQLite only knows the lower case of A to Z. This is the same rule as in `Connection.matches`.
        let code = sqlite3_create_function(database, "contains", 2, SQLITE_UTF8 | SQLITE_DETERMINISTIC, nil, { context, _, values in
            guard let text = sqlite3_value_text(values?[0]), let search = sqlite3_value_text(values?[1]) else { return sqlite3_result_int(context, 0) }
            sqlite3_result_int(context, String(cString: text).localizedCaseInsensitiveContains(String(cString: search)) ? 1 : 0)
        }, nil, nil)
        guard code == SQLITE_OK else { throw error }
        try run("PRAGMA journal_mode = WAL")
        try run("PRAGMA synchronous = NORMAL")
        try run("""
            CREATE TABLE IF NOT EXISTS connections (
                id TEXT PRIMARY KEY, started REAL NOT NULL, last_seen REAL NOT NULL, pid INTEGER, program TEXT NOT NULL,
                transport TEXT NOT NULL, local TEXT NOT NULL, remote_host TEXT NOT NULL, remote_port INTEGER NOT NULL,
                direction TEXT NOT NULL, bytes_in INTEGER NOT NULL, bytes_out INTEGER NOT NULL, blocked_by TEXT)
            """)
        try run("CREATE INDEX IF NOT EXISTS connections_last_seen ON connections (last_seen)")
    }

    deinit { sqlite3_close(database) }

    func save(_ connections: [Connection]) throws {
        guard !connections.isEmpty else { return }
        try run("BEGIN")
        do {
            for c in connections {
                try run("""
                    INSERT INTO connections VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT (id) DO UPDATE SET last_seen = excluded.last_seen, bytes_in = excluded.bytes_in, bytes_out = excluded.bytes_out
                    """, [c.id.uuidString, c.started.timeIntervalSince1970, c.lastSeen.timeIntervalSince1970, c.pid.map { Int64($0) },
                          c.program, c.transport, c.local, c.remote.host, Int64(c.remote.port), c.direction.rawValue,
                          c.bytesIn, c.bytesOut, c.blockedBy])
            }
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    /// Newest first.
    func connections(since date: Date = .distantPast, search: String = "", onlyBlocked: Bool = false, hidesLocal: Bool = false, limit: Int = -1) throws -> [Connection] {
        var result: [Connection] = []
        try run("""
            SELECT * FROM connections WHERE last_seen >= ?1 AND (?3 = 0 OR blocked_by IS NOT NULL)
            AND (?2 = '' OR contains(program, ?2) OR contains(remote_host, ?2) OR CAST(remote_port AS TEXT) = ?2)
            AND (?4 = 0 OR NOT (remote_host LIKE '127.%' OR remote_host IN ('::1', 'fe80::1%lo0', 'localhost')))
            ORDER BY last_seen DESC LIMIT ?5
            """, [date.timeIntervalSince1970, search, Int64(onlyBlocked ? 1 : 0), Int64(hidesLocal ? 1 : 0), Int64(limit)]) { row in
            func text(_ column: Int32) -> String? { sqlite3_column_text(row, column).map { String(cString: $0) } }
            func time(_ column: Int32) -> Date { Date(timeIntervalSince1970: sqlite3_column_double(row, column)) }
            result.append(Connection(
                id: text(0).flatMap(UUID.init) ?? UUID(), started: time(1), lastSeen: time(2),
                pid: sqlite3_column_type(row, 3) == SQLITE_NULL ? nil : sqlite3_column_int(row, 3),
                program: text(4) ?? "", transport: text(5) ?? "", local: text(6) ?? "",
                remote: Endpoint(host: text(7) ?? "", port: Int(sqlite3_column_int(row, 8))),
                direction: text(9).flatMap(Direction.init) ?? .outgoing,
                bytesIn: sqlite3_column_int64(row, 10), bytesOut: sqlite3_column_int64(row, 11), blockedBy: text(12)))
        }
        return result
    }

    func delete(before date: Date) throws {
        try run("DELETE FROM connections WHERE last_seen < ?", [date.timeIntervalSince1970])
    }

    private var error: StoreError { StoreError(message: String(cString: sqlite3_errmsg(database))) }

    private func run(_ sql: String, _ values: [Any?] = [], row: (OpaquePointer?) -> Void = { _ in }) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { throw error }
        defer { sqlite3_finalize(statement) }
        let copyText = unsafeBitCast(-1, to: sqlite3_destructor_type.self) // SQLITE_TRANSIENT
        for (index, value) in zip(Int32(1)..., values) {
            let code = switch value {
            case let text as String: sqlite3_bind_text(statement, index, text, -1, copyText)
            case let number as Int64: sqlite3_bind_int64(statement, index, number)
            case let number as Double: sqlite3_bind_double(statement, index, number)
            default: sqlite3_bind_null(statement, index)
            }
            guard code == SQLITE_OK else { throw error }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: row(statement)
            case SQLITE_DONE: return
            default: throw error
            }
        }
    }
}
