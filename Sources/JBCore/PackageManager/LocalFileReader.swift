import Foundation
#if os(Linux)
import Glibc
#else
import Darwin
#endif

/// Shared input path for selected artifacts, repository indexes and saved snapshots.
/// Callers must discard any partial result if the read throws.
enum LocalFileReader {
    enum Failure: LocalizedError, Equatable {
        case notRegular
        case changed

        var errorDescription: String? {
            switch self {
            case .notRegular: return "Choose a regular local file. Folders and symbolic links are unsupported."
            case .changed: return "The selected file changed during the read. Try again with a stable copy."
            }
        }
    }

    static func stream(_ file: URL, checkSize: (Int64) throws -> Void = { _ in },
                       consume: (UnsafeRawBufferPointer) throws -> Void) throws {
        try withFile(file) { fd, size in
            var remaining = size
            try checkSize(remaining)
            var buffer = [UInt8](repeating: 0, count: 64 * 1024)
            while true {
                try Task.checkCancellation()
                let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
                if count < 0 && errno == EINTR { continue }
                guard count >= 0 else { throw CocoaError(.fileReadUnknown) }
                if count == 0 { break }
                guard count <= remaining else { throw Failure.changed }
                remaining -= Int64(count)
                try buffer.withUnsafeBytes { try consume(UnsafeRawBufferPointer(rebasing: $0.prefix(count))) }
            }
            try Task.checkCancellation()
            guard remaining == 0 else { throw Failure.changed }
        }
    }

    /// The borrowed descriptor is valid only during the synchronous operation.
    /// Both sequential and random-access readers verify the file before returning.
    static func withFile<T>(_ file: URL, operation: (Int32, Int64) throws -> T) throws -> T {
        try Task.checkCancellation()
        guard file.isFileURL, ["", "localhost"].contains(file.host?.lowercased() ?? ""),
              !file.path.utf8.contains(0) else { throw Failure.notRegular }

        return try file.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw Failure.notRegular }
            // Validate and read the same open descriptor. Never wait for a FIFO writer.
            let fd = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW | O_NOCTTY)
            guard fd >= 0 else {
                switch errno {
                case ELOOP, ENXIO, EISDIR: throw Failure.notRegular
                case ENOENT: throw CocoaError(.fileReadNoSuchFile)
                case EACCES, EPERM: throw CocoaError(.fileReadNoPermission)
                default: throw CocoaError(.fileReadUnknown)
                }
            }
            defer { close(fd) }
            var initial = stat()
            guard fstat(fd, &initial) == 0 else { throw CocoaError(.fileReadUnknown) }
            guard initial.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), initial.st_size >= 0 else {
                throw Failure.notRegular
            }
            let result = try operation(fd, Int64(initial.st_size))
            try Task.checkCancellation()
            // A rename can replace the selected path while leaving the open file intact.
            // This last lookup only checks identity and metadata. It never supplies bytes.
            var final = stat()
            guard lstat(path, &final) == 0, unchanged(initial, final) else {
                throw Failure.changed
            }
            return result
        }
    }

    private static func unchanged(_ before: stat, _ after: stat) -> Bool {
        guard before.st_dev == after.st_dev, before.st_ino == after.st_ino,
              before.st_size == after.st_size else { return false }
        #if os(Linux)
        let (oldTime, newTime) = (before.st_mtim, after.st_mtim)
        #else
        let (oldTime, newTime) = (before.st_mtimespec, after.st_mtimespec)
        #endif
        return oldTime.tv_sec == newTime.tv_sec && oldTime.tv_nsec == newTime.tv_nsec
    }
}
