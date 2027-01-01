import Foundation
#if os(Linux)
import CKaiCrypto
#else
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
        case .notRegularFile: return LocalFileReader.Failure.notRegular.errorDescription
        case .unreadable: return "Could not read the selected file. Check access and select it again."
        case .fileChanged: return LocalFileReader.Failure.changed.errorDescription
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
        let actual: String
        do {
            actual = try checksum(file: file, expectedSize: manifest.downloadSize)
        } catch LocalFileReader.Failure.notRegular {
            throw PackageIntegrityError.notRegularFile
        } catch LocalFileReader.Failure.changed {
            throw PackageIntegrityError.fileChanged
        } catch is CocoaError {
            throw PackageIntegrityError.unreadable
        }
        try Task.checkCancellation()
        guard actual == digest.lowercased() else { throw PackageIntegrityError.digestMismatch }
    }

    private static func checksum(file: URL, expectedSize: Int?) throws -> String {
        try digest { update in
            try LocalFileReader.stream(file, checkSize: { size in
                if let expectedSize, size != expectedSize {
                    throw PackageIntegrityError.sizeMismatch(expected: expectedSize, actual: size)
                }
            }, consume: update)
        }
    }

    static func sha256(_ data: Data) throws -> String {
        try digest { update in try data.withUnsafeBytes(update) }
    }

    private static func digest(_ supply: ((UnsafeRawBufferPointer) throws -> Void) throws -> Void) throws -> String {
        #if os(Linux)
        guard let context = EVP_MD_CTX_new() else { throw PackageIntegrityError.hashingUnavailable }
        defer { EVP_MD_CTX_free(context) }
        guard EVP_DigestInit_ex(context, EVP_sha256(), nil) == 1 else {
            throw PackageIntegrityError.hashingUnavailable
        }
        #else
        var hasher = SHA256()
        #endif

        try supply { chunk in
            #if os(Linux)
            guard EVP_DigestUpdate(context, chunk.baseAddress, chunk.count) == 1 else {
                throw PackageIntegrityError.hashingUnavailable
            }
            #else
            hasher.update(bufferPointer: chunk)
            #endif
        }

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
