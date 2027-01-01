import Foundation
import CKaiZIP
#if os(Linux)
import Glibc
#else
import Darwin
#endif

public enum IPAError: Error, LocalizedError, Equatable {
    case wrongFileType, invalidArchive, unsupportedArchive, unsafeEntry, sizeLimit, missingApp, multipleApps
    case corruptEntry, invalidInfo, invalidIcon, unreadable

    public var errorDescription: String? {
        switch self {
        case .wrongFileType: return "Select a local file with the .ipa extension."
        case .invalidArchive: return "The file is incomplete or not a standard ZIP archive."
        case .unsupportedArchive: return "Choose a single, unencrypted ZIP32 archive with stored or deflated files."
        case .unsafeEntry: return "The archive contains an unsafe path, a link or duplicate entries."
        case .sizeLimit: return "The archive index or a requested metadata file exceeds the inspection limit."
        case .missingApp: return "No main app found. Expected Payload/AppName.app/Info.plist."
        case .multipleApps: return "The archive declares more than one top-level app."
        case .corruptEntry: return "The file headers, decompressed length or checksum do not agree."
        case .invalidInfo: return "The app needs a valid Info.plist with an identifier, version and build."
        case .invalidIcon: return "The declared PNG icon is missing a supported image header."
        case .unreadable: return "Could not read the IPA. Check file access or select a downloaded copy."
        }
    }
}

/// Read only the directory and explicitly requested entries. Never turn archive paths
/// into filesystem URLs or allocate memory proportional to the size of the whole IPA.
struct IPAArchive {
    private struct Entry {
        let name: String
        let flags, method, crc, compressed, size, offset: Int
    }

    private let descriptor: Int32
    private let entries: [String: (entry: Entry, boundary: Int)]
    let bundle: String

    // The descriptor is borrowed from LocalFileReader.withFile for this inspection.
    init(descriptor: Int32, size: Int64) throws {
        guard size >= 22 else { throw IPAError.invalidArchive }
        guard size <= UInt32.max else { throw IPAError.unsupportedArchive }
        let length = Int(size)
        let start = max(0, length - 22 - 65_535)
        let tail = try Self.read(descriptor, at: start, count: length - start)
        let candidates = stride(from: tail.count - 22, through: 0, by: -1)
        guard let end = candidates.first(where: {
            tail[$0] == 0x50 && tail.u32($0) == 0x06054b50 && $0 + 22 + tail.u16($0 + 20) == tail.count
        }) else { throw IPAError.invalidArchive }

        let count = tail.u16(end + 10), bytes = tail.u32(end + 12), offset = tail.u32(end + 16)
        guard tail.u32(end + 4) == 0, tail.u16(end + 8) == count, count != 0xffff,
              offset != 0xffffffff, bytes != 0xffffffff else { throw IPAError.unsupportedArchive }
        guard count <= 32_768, bytes <= 8 * 1024 * 1024 else { throw IPAError.sizeLimit }
        guard offset + bytes == start + end, bytes >= count * 46 else { throw IPAError.invalidArchive }
        let data = try Self.read(descriptor, at: offset, count: bytes)
        var cursor = 0, index = [Entry](), roots = Set<String>()
        var paths = Set<String>()
        for _ in 0..<count {
            try Task.checkCancellation()
            guard cursor + 46 <= data.count, data.u32(cursor) == 0x02014b50 else { throw IPAError.invalidArchive }
            let nameLength = data.u16(cursor + 28)
            let nameStart = cursor + 46, nameEnd = nameStart + nameLength
            let next = nameEnd + data.u16(cursor + 30) + data.u16(cursor + 32)
            guard next <= data.count, (1...1024).contains(nameLength),
                  let name = String(data: data[nameStart..<nameEnd], encoding: .utf8) else {
                throw IPAError.invalidArchive
            }
            let entry = Entry(name: name, flags: data.u16(cursor + 8), method: data.u16(cursor + 10),
                              crc: data.u32(cursor + 16), compressed: data.u32(cursor + 20),
                              size: data.u32(cursor + 24), offset: data.u32(cursor + 42))
            guard data.u16(cursor + 34) == 0, entry.flags & ~0x080e == 0,
                  (entry.method == 0 && entry.flags & 6 == 0) || entry.method == 8, entry.offset != 0xffffffff,
                  entry.compressed != 0xffffffff, entry.size != 0xffffffff else {
                throw IPAError.unsupportedArchive
            }
            let mode = data.u16(cursor + 40) & 0xf000
            let directory = name.hasSuffix("/")
            let path = directory ? String(name.dropLast()) : name
            // ZIP separators are literal bytes. A combining mark immediately
            // after a slash can make Swift treat the pair as a single Character.
            let parts = path.utf8.split(separator: 0x2f, omittingEmptySubsequences: false)
            guard mode == 0 || mode == (directory ? 0x4000 : 0x8000),
                  directory ? entry.size == 0 : data.u16(cursor + 38) & 0x10 == 0,
                  !path.isEmpty, !path.utf8.contains(0x5c), !path.utf8.contains(0x3a),
                  path.rangeOfCharacter(from: .controlCharacters) == nil,
                  parts.allSatisfy({ !$0.isEmpty && !$0.elementsEqual(".".utf8) && !$0.elementsEqual("..".utf8) }),
                  paths.insert(path.lowercased()).inserted else {
                throw IPAError.unsafeEntry
            }
            guard entry.method != 0 || entry.compressed == entry.size else { throw IPAError.corruptEntry }
            if parts.count >= 2, parts[0].elementsEqual("Payload".utf8) {
                let app = String(decoding: parts[1], as: UTF8.self)
                if app.hasSuffix(".app"), app.count > 4 {
                    guard parts.count > 2 || directory else { throw IPAError.unsafeEntry }
                    roots.insert("Payload/" + app + "/")
                }
            }
            index.append(entry)
            cursor = next
        }
        guard cursor == bytes else { throw IPAError.invalidArchive }
        // A central directory may list files in any order. Bound each local
        // header, payload and optional descriptor by the next physical record.
        var records = [String: (entry: Entry, boundary: Int)]()
        var boundary = offset
        for entry in index.sorted(by: { $0.offset > $1.offset }) {
            let trailer = entry.flags & 8 == 0 ? 0 : 12
            guard entry.offset + 30 + entry.name.utf8.count + entry.compressed + trailer <= boundary
            else { throw IPAError.invalidArchive }
            records[entry.name] = (entry, boundary)
            boundary = entry.offset
        }
        guard roots.count <= 1 else { throw IPAError.multipleApps }
        guard let root = roots.first, records[root + "Info.plist"] != nil else { throw IPAError.missingApp }
        self.descriptor = descriptor
        self.entries = records
        self.bundle = root
    }

    func contains(_ filename: String) -> Bool { entries[bundle + filename] != nil }

    func data(_ filename: String, limit: Int) throws -> Data {
        try Task.checkCancellation()
        guard let (e, boundary) = entries[bundle + filename] else { throw IPAError.corruptEntry }
        // Keep a fixed ceiling even if a future caller supplies Int.max.
        let budget = min(limit, 8 * 1024 * 1024)
        guard e.size <= budget, e.compressed <= budget + 65_536 else { throw IPAError.sizeLimit }
        let local = try Self.read(descriptor, at: e.offset, count: 30)
        let nameLength = local.u16(26)
        let start = e.offset + 30 + nameLength + local.u16(28)
        let end = start + e.compressed
        guard local.u32(0) == 0x04034b50, local.u16(6) == e.flags, local.u16(8) == e.method,
              nameLength == e.name.utf8.count, end <= boundary,
              try Self.read(descriptor, at: e.offset + 30, count: nameLength).elementsEqual(e.name.utf8)
        else { throw IPAError.corruptEntry }
        if e.flags & 8 == 0 {
            guard local.u32(14) == e.crc, local.u32(18) == e.compressed, local.u32(22) == e.size
            else { throw IPAError.corruptEntry }
        } else {
            // A streaming writer can put the CRC and lengths after the data.
            // Local fields can be zero or already populated. When present,
            // their values must agree with the descriptor and directory.
            guard [0, e.crc].contains(local.u32(14)),
                  [0, e.compressed].contains(local.u32(18)),
                  [0, e.size].contains(local.u32(22)) else { throw IPAError.corruptEntry }
            let remaining = boundary - end
            guard remaining >= 12 else { throw IPAError.corruptEntry }
            let trailer = try Self.read(descriptor, at: end, count: min(16, remaining))
            func matches(_ i: Int) -> Bool {
                trailer.u32(i) == e.crc && trailer.u32(i + 4) == e.compressed && trailer.u32(i + 8) == e.size
            }
            guard matches(0) || (trailer.count == 16 && trailer.u32(0) == 0x08074b50 && matches(4))
            else { throw IPAError.corruptEntry }
        }

        let bytes = try Self.read(descriptor, at: start, count: e.compressed)
        let decoded: Data
        if e.method == 0 {
            guard bytes.count == e.size else { throw IPAError.corruptEntry }
            decoded = bytes
        } else {
            // One spare byte distinguishes an overlong stream from the exact limit.
            var output = Data(count: e.size + 1)
            let success = bytes.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
                output.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) in
                    kai_inflate_entry(src.bindMemory(to: UInt8.self).baseAddress, src.count,
                                      dst.bindMemory(to: UInt8.self).baseAddress, dst.count, e.size)
                }
            }
            guard success != 0 else { throw IPAError.corruptEntry }
            output.removeLast()
            decoded = output
        }
        let checksum = decoded.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            kai_zip_crc32(p.bindMemory(to: UInt8.self).baseAddress, p.count)
        }
        guard Int(checksum) == e.crc else { throw IPAError.corruptEntry }
        return decoded
    }

    private static func read(_ fd: Int32, at offset: Int, count: Int) throws -> Data {
        var data = Data(count: count)
        try data.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            guard let base = buffer.baseAddress else { return }
            var done = 0
            while done < count {
                try Task.checkCancellation()
                let n = pread(fd, base.advanced(by: done), min(65_536, count - done), off_t(offset + done))
                if n < 0 && errno == EINTR { continue }
                guard n >= 0 else { throw IPAError.unreadable }
                guard n > 0 else { throw LocalFileReader.Failure.changed }
                done += n
            }
        }
        return data
    }
}

// Each call follows a bounds check for the entire fixed-width ZIP header.
private extension Data {
    func u16(_ p: Int) -> Int { Int(self[p]) | Int(self[p + 1]) << 8 }
    func u32(_ p: Int) -> Int { u16(p) | u16(p + 2) << 16 }
}
