import Foundation
import XCTest
@testable import JBCore

final class IPALibraryTests: XCTestCase {
    private func file() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("library.json")
    }

    private func app(_ id: String = "dev.example.reader", build: String = "42") throws -> LibraryApp {
        try LibraryApp(name: "Lecteur", bundleIdentifier: id, version: "1.2", build: build, minimumOS: "16.0")
    }

    func testSaveReopenReplaceAndRemove() async throws {
        let url = try file().appendingPathComponent("library.json")
        let first = try app(), other = try app("dev.example.other")
        let store = IPALibrary(file: url)
        let empty = try await store.load()
        XCTAssertTrue(empty.isEmpty)
        try await store.save(first)
        try await store.save(other)
        let reopened = try await IPALibrary(file: url).load()
        XCTAssertEqual(reopened, [other, first])

        let update = try app("DEV.example.Reader", build: "43")
        let saved = try await store.save(update)
        XCTAssertEqual(saved, [update, other])
        let removed = try await store.remove(id: first.id)
        XCTAssertEqual(removed, [other])
        let remaining = try await IPALibrary(file: url).load()
        XCTAssertEqual(remaining, [other])
        try await store.clear()
        try await store.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testStorageContainsOnlySummaryFields() async throws {
        let url = try file()
        try await IPALibrary(file: url).save(app())
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["schema", "apps"])
        let entries = try XCTUnwrap(json["apps"] as? [[String: Any]])
        XCTAssertEqual(Set(try XCTUnwrap(entries.first).keys),
                       ["bundleIdentifier", "name", "version", "build", "minimumOS", "addedAt"])
    }

    func testInvalidMetadataRejectedAtConstructionAndDecode() throws {
        for id in ["", "com..app", "/root", "com.example.", ".app", "app id", "com.⭐", String(repeating: "a", count: 256)] {
            XCTAssertThrowsError(try app(id))
        }
        XCTAssertThrowsError(try app(build: "1\n2"))
        XCTAssertThrowsError(try LibraryApp(name: " ", bundleIdentifier: "app", version: "1", build: "1"))
        XCTAssertThrowsError(try LibraryApp(name: "App", bundleIdentifier: "app", version: "1", build: "1", minimumOS: "17.x"))
        let encoded = try JSONEncoder().encode(app())
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        fields["bundleIdentifier"] = "bad/id"
        let invalid = try JSONSerialization.data(withJSONObject: fields)
        XCTAssertThrowsError(try JSONDecoder().decode(LibraryApp.self, from: invalid))
    }

    func testDamagedLibraryRequiresExplicitReset() async throws {
        let url = try file()
        let store = IPALibrary(file: url)
        let item = try app()
        let record = try JSONSerialization.jsonObject(with: JSONEncoder().encode(item))
        let duplicate = try JSONSerialization.jsonObject(with: JSONEncoder().encode(app(item.id.uppercased())))
        let badData = try [
            Data("{".utf8),
            JSONSerialization.data(withJSONObject: ["schema": 2, "apps": []] as [String: Any]),
            JSONSerialization.data(withJSONObject: ["schema": 1, "apps": [record, duplicate]] as [String: Any]),
            JSONSerialization.data(withJSONObject: ["schema": 1, "apps": [record], "extra": 1] as [String: Any])
        ]
        for data in badData {
            try data.write(to: url)
            do {
                try await store.save(item)
                XCTFail("Saving should preserve a damaged or incompatible library.")
            } catch IPALibraryError.invalidSnapshot {}
            XCTAssertEqual(try Data(contentsOf: url), data)
        }
        try await store.clear()
        let saved = try await store.save(item)
        XCTAssertEqual(saved, [item])
    }

    func testSizeAndCountLimitsPreventReplacement() async throws {
        let url = try file()
        let store = IPALibrary(file: url)
        let items = try (0..<512).map { try app("dev.app.\($0)") }
        let entries = try JSONSerialization.jsonObject(with: JSONEncoder().encode(items))
        let full = try JSONSerialization.data(withJSONObject: ["schema": 1, "apps": entries] as [String: Any])
        for data in [Data(count: 1_048_577), full] {
            try data.write(to: url)
            do {
                try await store.save(app("another"))
                XCTFail("An oversized library must not be replaced.")
            } catch IPALibraryError.capacity {}
            XCTAssertEqual(try Data(contentsOf: url), data)
        }
        let changed = try await store.save(app(items[0].id, build: "43"))
        XCTAssertEqual(changed.count, 512)
        XCTAssertEqual(changed.first?.build, "43")
    }

    func testNoLostUpdatesAcrossLibraryActors() async throws {
        let url = try file()
        let items = try (0..<20).map { try app("dev.example.\($0)") }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for item in items {
                group.addTask { try await IPALibrary(file: url).save(item) }
            }
            try await group.waitForAll()
        }
        let restored = try await IPALibrary(file: url).load()
        XCTAssertEqual(Set(restored.map(\.id)), Set(items.map(\.id)))
    }

    func testCancelledRemovalPreservesRecord() async throws {
        let url = try file()
        let item = try app()
        let store = IPALibrary(file: url)
        try await store.save(item)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await store.remove(id: item.id)
        }
        do {
            try await task.value
            XCTFail("Cancelled removal should not commit.")
        } catch is CancellationError {}
        let reopened = try await store.load()
        XCTAssertEqual(reopened, [item])
    }

    func testSymbolicLinksAndDirectoriesAreNotLibraryFiles() async throws {
        let file = try file()
        let link = file.appendingPathExtension("link")
        let folder = file.deletingLastPathComponent()
        try await IPALibrary(file: file).save(app())
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        for target in [link, folder] {
            let store = IPALibrary(file: target)
            do {
                try await store.save(app("dev.other"))
                XCTFail("Only regular files can be replaced.")
            } catch RepositoryError.invalidFile {}
            do {
                try await store.clear()
                XCTFail("Only regular files can be cleared.")
            } catch RepositoryError.invalidFile {}
            XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
        }
    }
}
