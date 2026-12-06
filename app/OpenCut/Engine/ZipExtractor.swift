import Compression
import Foundation

/// Extracts a ZIP archive (stored or deflated entries, as made by `zip`, Finder, Files or Python's `zipfile`), so a model
/// pack can be imported as the `.zip` downloaded from the Releases page. iOS has no public unzip API; this reads the
/// central directory and inflates each entry with the Compression framework (raw deflate).
///
/// Refuses what it cannot do safely: encrypted entries, ZIP64, names that leave the target folder, symbolic links,
/// more than `maxEntries` entries or `maxTotalBytes` once extracted.
enum ZipExtractor {
    static let maxEntries = 10_000
    static let maxTotalBytes: UInt64 = 4 << 30

    enum Failure: LocalizedError, Equatable {
        case notAZip
        case unsupported(String)
        case unsafeName(String)
        case damaged(String)

        var errorDescription: String? {
            switch self {
            case .notAZip: String(localized: "Este arquivo não é um ZIP válido.")
            case .unsupported(let what): String(localized: "Este ZIP usa um recurso que o OpenCut não lê (\(what)). Descompacte-o no app Arquivos e importe a pasta.")
            case .unsafeName(let name): String(localized: "O ZIP tem um nome de arquivo não permitido: \(name).")
            case .damaged(let name): String(localized: "O ZIP está danificado (\(name)). Baixe-o de novo.")
            }
        }
    }

    /// One file or folder of the archive.
    struct Entry: Equatable, Sendable {
        let path: String
        let method: UInt16
        let compressedSize: UInt64
        let size: UInt64
        let localHeaderOffset: UInt64
        let isFolder: Bool
    }

    /// Extracts `archive` into `folder` (created if needed). Returns the paths written, relative to `folder`.
    @discardableResult
    static func extract(_ archive: URL, to folder: URL) throws -> [String] {
        let data: Data
        do { data = try Data(contentsOf: archive, options: .alwaysMapped) } catch { throw Failure.notAZip }
        return try extract(data, to: folder)
    }

    @discardableResult
    static func extract(_ data: Data, to folder: URL) throws -> [String] {
        let entries = try readDirectory(data)
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        var written: [String] = []
        for entry in entries {
            let target = folder.appendingPathComponent(entry.path, isDirectory: entry.isFolder)
            if entry.isFolder {
                try manager.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents(of: entry, in: data).write(to: target)
            written.append(entry.path)
        }
        return written
    }

    // MARK: Reading

    /// The entries of the central directory, checked; macOS metadata (`__MACOSX/`, `._*`, `.DS_Store`) left out.
    static func readDirectory(_ data: Data) throws -> [Entry] {
        let bytes = Bytes(data)
        guard let end = bytes.findEndOfCentralDirectory() else { throw Failure.notAZip }
        let count = try Int(bytes.u16(end + 10))
        let directorySize = try UInt64(bytes.u32(end + 12))
        let directoryOffset = try UInt64(bytes.u32(end + 16))
        if count == 0xFFFF || directorySize == 0xFFFF_FFFF || directoryOffset == 0xFFFF_FFFF { throw Failure.unsupported("ZIP64") }
        guard count <= maxEntries else { throw Failure.unsupported("\(count) arquivos") }
        guard directoryOffset + directorySize <= UInt64(end) else { throw Failure.notAZip }

        var entries: [Entry] = []
        var offset = Int(directoryOffset)
        var total: UInt64 = 0
        for _ in 0 ..< count {
            guard try bytes.u32(offset) == 0x0201_4B50 else { throw Failure.notAZip }
            let flags = try bytes.u16(offset + 8)
            let method = try bytes.u16(offset + 10)
            let compressed = try UInt64(bytes.u32(offset + 20))
            let size = try UInt64(bytes.u32(offset + 24))
            let nameLength = try Int(bytes.u16(offset + 28))
            let extraLength = try Int(bytes.u16(offset + 30))
            let commentLength = try Int(bytes.u16(offset + 32))
            let madeBy = try bytes.u16(offset + 4) >> 8
            let external = try bytes.u32(offset + 38)
            let local = try UInt64(bytes.u32(offset + 42))
            let rawName = try bytes.slice(offset + 46, nameLength)
            offset += 46 + nameLength + extraLength + commentLength

            // Bit 11: UTF-8 names; older archives use CP437, which matches UTF-8 for plain ASCII names.
            let name = String(decoding: rawName, as: UTF8.self).replacingOccurrences(of: "\\", with: "/")
            if flags & 0x1 != 0 { throw Failure.unsupported("criptografia") }
            if compressed == 0xFFFF_FFFF || size == 0xFFFF_FFFF || local == 0xFFFF_FFFF { throw Failure.unsupported("ZIP64") }
            // Unix mode in the high half of the external attributes (made by Unix = 3, or macOS = 19).
            if madeBy == 3 || madeBy == 19, (external >> 16) & 0o170000 == 0o120000 { throw Failure.unsafeName(name) }
            let isFolder = name.hasSuffix("/")
            guard let path = safePath(name) else { throw Failure.unsafeName(name) }
            if isMetadata(path) { continue }
            if !isFolder, method != 0, method != 8 { throw Failure.unsupported("método \(method)") }
            total += size
            guard total <= maxTotalBytes else { throw Failure.unsupported("mais de 4 GB") }
            entries.append(Entry(path: path, method: method, compressedSize: compressed, size: size,
                                 localHeaderOffset: local, isFolder: isFolder))
        }
        return entries
    }

    /// The bytes of a file entry.
    static func contents(of entry: Entry, in data: Data) throws -> Data {
        let bytes = Bytes(data)
        let header = Int(entry.localHeaderOffset)
        guard (try? bytes.u32(header)) == 0x0403_4B50 else { throw Failure.damaged(entry.path) }
        let nameLength = try Int(bytes.u16(header + 26))
        let extraLength = try Int(bytes.u16(header + 28))
        let start = header + 30 + nameLength + extraLength
        guard let packed = try? bytes.slice(start, Int(entry.compressedSize)) else { throw Failure.damaged(entry.path) }
        switch entry.method {
        case 0:
            guard entry.compressedSize == entry.size else { throw Failure.damaged(entry.path) }
            return Data(packed)
        case 8:
            return try inflate(packed, size: Int(entry.size), name: entry.path)
        default:
            throw Failure.unsupported("método \(entry.method)")
        }
    }

    /// Raw deflate (`COMPRESSION_ZLIB` is RFC 1951 without the zlib header, as ZIP stores it).
    private static func inflate(_ packed: Data, size: Int, name: String) throws -> Data {
        if size == 0 { return Data() }
        guard !packed.isEmpty else { throw Failure.damaged(name) }
        var output = Data(count: size)
        let written = output.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) -> Int in
            packed.withUnsafeBytes { (input: UnsafeRawBufferPointer) -> Int in
                compression_decode_buffer(out.bindMemory(to: UInt8.self).baseAddress!, size,
                                          input.bindMemory(to: UInt8.self).baseAddress!, packed.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw Failure.damaged(name) }
        return output
    }

    /// A relative path that stays inside the target folder, without empty or `.` parts; nil when unsafe.
    static func safePath(_ name: String) -> String? {
        guard !name.hasPrefix("/"), !name.contains("\0") else { return nil }
        let parts = name.split(separator: "/", omittingEmptySubsequences: true).filter { $0 != "." }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        if parts.first?.contains(":") == true { return nil }
        return parts.joined(separator: "/")
    }

    /// Files macOS adds to archives.
    static func isMetadata(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        guard let last = parts.last else { return false }
        return parts.first == "__MACOSX" || last.hasPrefix("._") || last == ".DS_Store"
    }

    /// Little-endian reads over the archive, with bounds checks.
    private struct Bytes {
        let data: Data
        init(_ data: Data) { self.data = data }

        func slice(_ offset: Int, _ length: Int) throws -> Data {
            guard offset >= 0, length >= 0, offset <= data.count - length else { throw Failure.notAZip }
            let start = data.startIndex + offset
            return data.subdata(in: start ..< start + length)
        }

        func u16(_ offset: Int) throws -> UInt16 {
            guard offset >= 0, offset + 2 <= data.count else { throw Failure.notAZip }
            let i = data.startIndex + offset
            return UInt16(data[i]) | UInt16(data[i + 1]) << 8
        }

        func u32(_ offset: Int) throws -> UInt32 {
            guard offset >= 0, offset + 4 <= data.count else { throw Failure.notAZip }
            let i = data.startIndex + offset
            return UInt32(data[i]) | UInt32(data[i + 1]) << 8 | UInt32(data[i + 2]) << 16 | UInt32(data[i + 3]) << 24
        }

        /// The end-of-central-directory record: 22 bytes plus a comment of up to 65 535 bytes, at the end.
        func findEndOfCentralDirectory() -> Int? {
            guard data.count >= 22 else { return nil }
            let lowest = max(0, data.count - 22 - 0xFFFF)
            var offset = data.count - 22
            while offset >= lowest {
                if (try? u32(offset)) == 0x0605_4B50 { return offset }
                offset -= 1
            }
            return nil
        }
    }
}
