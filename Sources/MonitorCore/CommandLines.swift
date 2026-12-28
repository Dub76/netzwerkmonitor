import Foundation

/// Starts a program and gives its output line by line. The program stops when the reader stops.
func lines(of command: [String]) -> AsyncThrowingStream<String, Error> {
    AsyncThrowingStream { continuation in
        let process = Process()
        let output = Pipe()
        // Stays open: without input nettop uses a whole CPU core.
        let input = Pipe()
        process.executableURL = URL(filePath: command[0])
        process.arguments = Array(command.dropFirst())
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        let buffer = LineBuffer()
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                continuation.finish()
            } else {
                for line in buffer.append(data) { continuation.yield(line) }
            }
        }
        continuation.onTermination = { _ in
            output.fileHandleForReading.readabilityHandler = nil
            if process.isRunning { process.terminate() }
            try? input.fileHandleForWriting.close()
        }
        do { try process.run() } catch { continuation.finish(throwing: error) }
    }
}

/// Only the readability handler uses it, and that runs one call at a time.
private final class LineBuffer: @unchecked Sendable {
    private var rest = Data()

    func append(_ data: Data) -> [String] {
        rest.append(data)
        var parts = rest.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        rest = Data(parts.removeLast())
        // A terminal ends its lines with \r\n.
        return parts.map { String(decoding: $0.last == UInt8(ascii: "\r") ? $0.dropLast() : $0, as: UTF8.self) }
    }
}
