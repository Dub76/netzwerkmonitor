import Foundation

/// Finds the country of an address in `Map/countries.bin`, without asking the internet. `tools/make_map.py` describes the format.
public struct CountryLookup: Sendable {
    private let data: Data
    private let count4: Int
    private let count6: Int

    public init(file: URL) throws {
        data = try Data(contentsOf: file, options: .mappedIfSafe)
        guard data.count >= 8 else { throw CocoaError(.fileReadCorruptFile) }
        (count4, count6) = data.withUnsafeBytes { (Int($0.loadUnaligned(as: UInt32.self)), Int($0.loadUnaligned(fromByteOffset: 4, as: UInt32.self))) }
        guard data.count == 8 + count4 * 6 + count6 * 10 else { throw CocoaError(.fileReadCorruptFile) }
    }

    /// Two letters like `DE`, nil for local and unknown addresses.
    public func country(of host: String) -> String? {
        let address = String(host.prefix { $0 != "%" })
        var v4 = in_addr(), v6 = in6_addr()
        let index: Int? = if inet_pton(AF_INET, address, &v4) == 1 {
            range(of: UInt32(bigEndian: v4.s_addr), count: count4, offset: 8)
        } else if inet_pton(AF_INET6, address, &v6) == 1 {
            range(of: withUnsafeBytes(of: v6) { UInt64(bigEndian: $0.loadUnaligned(as: UInt64.self)) }, count: count6, offset: 8 + count4 * 4)
                .map { $0 + count4 }
        } else { nil }
        guard let index else { return nil }
        let start = data.startIndex + 8 + count4 * 4 + count6 * 8 + index * 2
        let code = String(decoding: data[start..<start + 2], as: UTF8.self)
        return code == "ZZ" ? nil : code
    }

    /// The last range that starts at or before the address.
    private func range<Number: FixedWidthInteger>(of address: Number, count: Int, offset: Int) -> Int? {
        data.withUnsafeBytes { bytes in
            var (low, high) = (0, count)
            while low < high {
                let middle = (low + high) / 2
                let start = Number(littleEndian: bytes.loadUnaligned(fromByteOffset: offset + middle * MemoryLayout<Number>.size, as: Number.self))
                if start <= address { low = middle + 1 } else { high = middle }
            }
            return low > 0 ? low - 1 : nil
        }
    }
}
