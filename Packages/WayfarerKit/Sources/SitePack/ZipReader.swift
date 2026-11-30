import Compression
import Foundation

/// A small reader for the zips site packs arrive in (build plan, Phase 3): the central directory,
/// stored and deflated entries, and a CRC-32 check. Deflate goes through Apple's Compression
/// framework, so there is no third-party dependency. ZIP64, encryption and multi-disk archives
/// are refused; site packs never need them.
public enum ZipReader {
    public struct ZipError: Error, Sendable, Equatable, CustomStringConvertible {
        public var reason: String
        public var description: String { reason }
        init(_ reason: String) { self.reason = reason }
    }

    /// Every file in the archive by path. A single folder that holds everything (as when a
    /// folder is zipped in Finder) is stripped, and macOS metadata (`__MACOSX/`, dot files) is skipped.
    public static func files(in data: Data) throws(ZipError) -> [String: Data] {
        let bytes = [UInt8](data)
        let eocd = try findEndOfCentralDirectory(bytes)
        let count = Int(u16(bytes, eocd + 10))
        let size = Int(u32(bytes, eocd + 12))
        var offset = Int(u32(bytes, eocd + 16))
        guard u16(bytes, eocd + 4) == 0, u16(bytes, eocd + 6) == 0 else { throw ZipError("multi-disk zips are not supported") }
        guard offset + size <= bytes.count, count != 0xFFFF, offset != 0xFFFF_FFFF else { throw ZipError("ZIP64 or damaged central directory") }

        var result: [String: Data] = [:]
        for _ in 0 ..< count {
            guard offset + 46 <= bytes.count, u32(bytes, offset) == 0x0201_4B50 else { throw ZipError("damaged central directory") }
            let flags = u16(bytes, offset + 8)
            let method = u16(bytes, offset + 10)
            let crc = u32(bytes, offset + 16)
            let compressedSize = Int(u32(bytes, offset + 20))
            let size = Int(u32(bytes, offset + 24))
            let nameLength = Int(u16(bytes, offset + 28))
            let extraLength = Int(u16(bytes, offset + 30))
            let commentLength = Int(u16(bytes, offset + 32))
            let localOffset = Int(u32(bytes, offset + 42))
            guard offset + 46 + nameLength <= bytes.count else { throw ZipError("damaged central directory") }
            let nameBytes = Array(bytes[(offset + 46) ..< (offset + 46 + nameLength)])
            let name = String(bytes: nameBytes, encoding: .utf8) ?? String(decoding: nameBytes, as: Unicode.ASCII.self)
            offset += 46 + nameLength + extraLength + commentLength

            if name.hasSuffix("/") { continue }
            guard flags & 1 == 0 else { throw ZipError("\(name): encrypted entries are not supported") }
            guard compressedSize != 0xFFFF_FFFF, size != 0xFFFF_FFFF else { throw ZipError("\(name): ZIP64 is not supported") }
            let path = try safePath(name)
            guard !isMetadata(path) else { continue }

            guard localOffset + 30 <= bytes.count, u32(bytes, localOffset) == 0x0403_4B50 else { throw ZipError("\(name): damaged entry") }
            let start = localOffset + 30 + Int(u16(bytes, localOffset + 26)) + Int(u16(bytes, localOffset + 28))
            guard start + compressedSize <= bytes.count else { throw ZipError("\(name): truncated") }
            let stored = Array(bytes[start ..< (start + compressedSize)])

            let content: [UInt8]
            switch method {
            case 0: content = stored
            case 8: content = try inflate(stored, size: size, name: name)
            default: throw ZipError("\(name): compression method \(method) is not supported")
            }
            guard content.count == size, crc32(content) == crc else { throw ZipError("\(name): checksum mismatch") }
            result[path] = Data(content)
        }
        return stripSharedFolder(result)
    }

    // MARK: Helpers

    static func findEndOfCentralDirectory(_ bytes: [UInt8]) throws(ZipError) -> Int {
        guard bytes.count >= 22 else { throw ZipError("not a zip file") }
        let lowest = max(0, bytes.count - 22 - 65_535)
        var i = bytes.count - 22
        while i >= lowest {
            if u32(bytes, i) == 0x0605_4B50 { return i }
            i -= 1
        }
        throw ZipError("not a zip file")
    }

    static func inflate(_ input: [UInt8], size: Int, name: String) throws(ZipError) -> [UInt8] {
        if size == 0 { return [] }
        var output = [UInt8](repeating: 0, count: size)
        // COMPRESSION_ZLIB is raw DEFLATE (RFC 1951), which is what zip entries hold.
        let written = output.withUnsafeMutableBufferPointer { out in
            input.withUnsafeBufferPointer { inp in
                compression_decode_buffer(out.baseAddress!, size, inp.baseAddress!, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw ZipError("\(name): could not inflate") }
        return output
    }

    /// Refuses absolute paths and `..`, so an archive can't write outside the pack folder.
    static func safePath(_ name: String) throws(ZipError) -> String {
        let parts = name.replacingOccurrences(of: "\\", with: "/").split(separator: "/", omittingEmptySubsequences: true)
        guard !name.hasPrefix("/"), !parts.isEmpty, !parts.contains("..") else { throw ZipError("\(name): unsafe path") }
        return parts.joined(separator: "/")
    }

    static func isMetadata(_ path: String) -> Bool {
        path.hasPrefix("__MACOSX/") || path.split(separator: "/").contains { $0.hasPrefix(".") }
    }

    static func stripSharedFolder(_ files: [String: Data]) -> [String: Data] {
        let tops = Set(files.keys.map { $0.split(separator: "/").first.map(String.init) ?? $0 })
        guard tops.count == 1, let top = tops.first, files.keys.allSatisfy({ $0.hasPrefix(top + "/") }) else { return files }
        return Dictionary(uniqueKeysWithValues: files.map { (String($0.key.dropFirst(top.count + 1)), $0.value) })
    }

    static func u16(_ b: [UInt8], _ i: Int) -> UInt16 { UInt16(b[i]) | UInt16(b[i + 1]) << 8 }
    static func u32(_ b: [UInt8], _ i: Int) -> UInt32 { UInt32(u16(b, i)) | UInt32(u16(b, i + 2)) << 16 }

    static let crcTable: [UInt32] = (0 ..< 256).map { n in
        var c = UInt32(n)
        for _ in 0 ..< 8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    public static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in bytes { c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}

extension SitePackLoader {
    /// Loads a pack from a zip: the same checks as a folder.
    public static func load(zip data: Data) throws(ZipReader.ZipError) -> (pack: SitePack?, report: ValidationReport) {
        load(files: try ZipReader.files(in: data))
    }
}
