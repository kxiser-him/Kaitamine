import Foundation
import XCTest
@testable import JBCore

final class PackageIntegrityTests: XCTestCase {
    private let abcDigest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

    private func manifest(_ digest: String?, size: Int? = nil) -> PackageManifest {
        PackageManifest(identifier: "sample", name: "Sample", version: "1", downloadSize: size, sha256: digest)
    }

    private func file(_ data: Data = Data("abc".utf8)) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("artifact")
        try data.write(to: url)
        return url
    }

    func testKnownDigestAndExactSize() throws {
        try PackageIntegrity.verify(file: file(), for: manifest(abcDigest.uppercased(), size: 3))
    }

    func testEmptyFileAndMultipleChunks() throws {
        let empty = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        try PackageIntegrity.verify(file: file(Data()), for: manifest(empty, size: 0))
        let millionAs = "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"
        try PackageIntegrity.verify(file: file(Data(repeating: 97, count: 1_000_000)), for: manifest(millionAs))
    }

    func testMissingAndMalformedDigests() throws {
        let url = try file()
        XCTAssertThrowsError(try PackageIntegrity.verify(file: url, for: manifest(nil))) {
            XCTAssertEqual($0 as? PackageIntegrityError, .missingDigest)
        }
        for digest in ["", "abc", String(repeating: "z", count: 64)] {
            XCTAssertThrowsError(try PackageIntegrity.verify(file: url, for: manifest(digest))) {
                XCTAssertEqual($0 as? PackageIntegrityError, .malformedDigest)
            }
        }
    }

    func testSizeMismatchAndSameSizeCorruption() throws {
        let url = try file()
        XCTAssertThrowsError(try PackageIntegrity.verify(file: url, for: manifest(abcDigest, size: 2))) {
            XCTAssertEqual($0 as? PackageIntegrityError, .sizeMismatch(expected: 2, actual: 3))
        }
        try Data("abd".utf8).write(to: url)
        XCTAssertThrowsError(try PackageIntegrity.verify(file: url, for: manifest(abcDigest, size: 3))) {
            XCTAssertEqual($0 as? PackageIntegrityError, .digestMismatch)
        }
    }

    func testRejectsDirectoriesLinksAndRemoteURLs() throws {
        let url = try file()
        let folder = url.deletingLastPathComponent()
        let link = folder.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
        let remote = try XCTUnwrap(URL(string: "https://example.org/artifact"))
        for input in [folder, link, remote] {
            XCTAssertThrowsError(try PackageIntegrity.verify(file: input, for: manifest(abcDigest))) {
                XCTAssertEqual($0 as? PackageIntegrityError, .notRegularFile)
            }
        }
    }

    func testMissingFileReportsReadFailure() throws {
        let missing = try file().appendingPathExtension("missing")
        XCTAssertThrowsError(try PackageIntegrity.verify(file: missing, for: manifest(abcDigest))) {
            XCTAssertEqual($0 as? PackageIntegrityError, .unreadable)
        }
    }

    func testCancelledTaskCannotConfirmFile() async throws {
        let url = try file()
        let item = manifest(abcDigest)
        let check = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try PackageIntegrity.verify(file: url, for: item)
        }
        do {
            try await check.value
            XCTFail("Cancelled verification must throw")
        } catch is CancellationError {}
    }
}
