#if DEBUG
import Compression
import Foundation

/// For invented Office files in the tests and the demo. The app itself never writes one.
public enum ZipWriter {
    public static func write(_ parts: [(name: String, data: Data)], packs: (String) -> Bool = { _ in true }) throws -> Data {
        var out = Data(), list = Data()
        func put(_ d: inout Data, _ x: Int, _ size: Int) { for k in 0..<size { d.append(UInt8(truncatingIfNeeded: x >> (8 * k))) } }
        for p in parts {
            let crc = CRC.of(p.data), name = Array(p.name.utf8)
            var packed = p.data, method = 0
            if packs(p.name), !p.data.isEmpty {
                var room = Data(count: p.data.count + 1_024)
                let size = room.count
                let n = room.withUnsafeMutableBytes { to in p.data.withUnsafeBytes { from in
                    compression_encode_buffer(to.bindMemory(to: UInt8.self).baseAddress!, size, from.bindMemory(to: UInt8.self).baseAddress!, from.count, nil, COMPRESSION_ZLIB)
                } }
                if n > 0, n < p.data.count { packed = room.prefix(n); method = 8 }
            }
            guard p.data.count < 0xFFFF_FFFF, out.count + packed.count < 0xFFFF_0000 else { throw Trouble("too large") }
            // The same work gives the same file: every part has the date 1 January 1980
            func head(_ d: inout Data) { put(&d, 20, 2); put(&d, 0x800, 2); put(&d, method, 2); put(&d, 0, 2); put(&d, 0x21, 2); put(&d, Int(crc), 4); put(&d, packed.count, 4); put(&d, p.data.count, 4); put(&d, name.count, 2); put(&d, 0, 2) }
            let at = out.count
            put(&out, 0x0403_4B50, 4); head(&out); out.append(contentsOf: name); out.append(packed)
            put(&list, 0x0201_4B50, 4); put(&list, 20, 2); head(&list); put(&list, 0, 2); put(&list, 0, 2); put(&list, 0, 2); put(&list, 0, 4); put(&list, at, 4); list.append(contentsOf: name)
        }
        let at = out.count
        out.append(list)
        put(&out, 0x0605_4B50, 4); put(&out, 0, 4); put(&out, parts.count, 2); put(&out, parts.count, 2); put(&out, list.count, 4); put(&out, at, 4); put(&out, 0, 2)
        return out
    }
}
#endif
