import Foundation
#if os(Linux)
import Glibc
import CKaiCrypto
#else
import Darwin
import CryptoKit
#endif

public enum PackageIntegrityError: Error, Equatable, Sendable, LocalizedError {
    case missingDigest
    case malformedDigest
    case notRegularFile
    case unreadable
    case fileChanged
    case sizeMismatch(expected: Int, actual: Int64)
    case digestMismatch
    case hashingUnavailable

    public var errorDescription: String? {
        switch self {
        case .missingDigest: return "The manifest has no SHA-256 checksum for this package."
        case .malformedDigest: return "The SHA-256 checksum must contain exactly 64 hexadecimal digits."
        case .notRegularFile: return "Choose a regular local file. Folders and symbolic links are unsupported."
        case .unreadable: return "Could not read the selected file. Check access and select it again."
        case .fileChanged: return "The file size changed during verification. Try again with a stable copy."
        case let .sizeMismatch(expected, actual): return "Expected \(expected) bytes, but the file has \(actual) bytes."
        case .digestMismatch: return "The file's SHA-256 checksum differs from the package manifest."
        case .hashingUnavailable: return "The system could not compute the SHA-256 checksum."
        }
    }
}

public enum PackageIntegrity {
    /// Checks the selected bytes against metadata only. This cannot authenticate a publisher.
    /// The caller must hold any required security-scoped access for the duration of the read.
    public static func verify(file: URL, for manifest: PackageManifest) throws {
        try Task.checkCancellation()
        guard let digest = manifest.sha256 else { throw PackageIntegrityError.missingDigest }
        guard digest.utf8.count == 64, digest.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            throw PackageIntegrityError.malformedDigest
        }
        guard file.isFileURL else { throw PackageIntegrityError.notRegularFile }

        // Check the opened descriptor, avoiding a second path lookup. Never block opening a FIFO.
        let fd = file.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        }
        guard fd >= 0 else {
            throw errno == ELOOP ? PackageIntegrityError.notRegularFile : PackageIntegrityError.unreadable
        }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw PackageIntegrityError.unreadable }
        guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            throw PackageIntegrityError.notRegularFile
        }
        let size = Int64(info.st_size)
        if let expected = manifest.downloadSize, Int64(expected) != size {
            throw PackageIntegrityError.sizeMismatch(expected: expected, actual: size)
        }

        let actual = try checksum(fd: fd, size: size)
        try Task.checkCancellation()
        guard actual == digest.lowercased() else { throw PackageIntegrityError.digestMismatch }
    }

    private static func checksum(fd: Int32, size: Int64) throws -> String {
        #if os(Linux)
        guard let context = EVP_MD_CTX_new() else { throw PackageIntegrityError.hashingUnavailable }
        defer { EVP_MD_CTX_free(context) }
        guard EVP_DigestInit_ex(context, EVP_sha256(), nil) == 1 else {
            throw PackageIntegrityError.hashingUnavailable
        }
        #else
        var hasher = SHA256()
        #endif

        var remaining = size
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            try Task.checkCancellation()
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw PackageIntegrityError.unreadable }
            if count == 0 { break }
            guard count <= remaining else { throw PackageIntegrityError.fileChanged }
            remaining -= Int64(count)
            #if os(Linux)
            guard buffer.withUnsafeBytes({ EVP_DigestUpdate(context, $0.baseAddress, count) }) == 1 else {
                throw PackageIntegrityError.hashingUnavailable
            }
            #else
            buffer.withUnsafeBytes { hasher.update(bufferPointer: UnsafeRawBufferPointer(rebasing: $0.prefix(count))) }
            #endif
        }
        guard remaining == 0 else { throw PackageIntegrityError.fileChanged }

        #if os(Linux)
        var bytes = [UInt8](repeating: 0, count: 32)
        var length: UInt32 = 0
        guard EVP_DigestFinal_ex(context, &bytes, &length) == 1, length == bytes.count else {
            throw PackageIntegrityError.hashingUnavailable
        }
        #else
        let bytes = hasher.finalize()
        #endif
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}
