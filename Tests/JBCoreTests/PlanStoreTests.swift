import Foundation
import XCTest
@testable import JBCore

final class PlanStoreTests: XCTestCase {
    private let firmware = FirmwareVersion(major: 27, minor: 1)

    private func file() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("plan.json")
    }

    private func index() throws -> RepositoryIndex {
        RepositoryIndex(sourceURL: try XCTUnwrap(URL(string: "https://example.org")), label: "Local", packages: [
            PackageManifest(identifier: "app", name: "App", version: "2", depends: ["dep"], minimumIOS: "16.1"),
            PackageManifest(identifier: "dep", name: "Dependency", version: "1"),
            PackageManifest(identifier: "other", name: "Other", version: "3")
        ])
    }

    func testFileIngestionIsBoundedAndRejectsFolders() throws {
        let url = try file()
        let example = try index()
        try JSONEncoder().encode(example).write(to: url)
        XCTAssertEqual(try LocalRepository(file: url).load(), example)
        try Data(count: 1_048_577).write(to: url)
        XCTAssertThrowsError(try LocalRepository(file: url)) {
            XCTAssertEqual($0 as? RepositoryError, .tooLarge)
        }
        XCTAssertThrowsError(try LocalRepository(file: url.deletingLastPathComponent())) {
            XCTAssertEqual($0 as? RepositoryError, .invalidFile)
        }
    }

    func testSaveReopenAndClearWithoutInstallation() async throws {
        let url = try file()
        let store = PlanStore(file: url)
        let initial = try await store.restore(firmware: firmware)
        XCTAssertNil(initial)
        let plan = try PackagePlan(requesting: ["app", "app"], index: index(), firmware: firmware)
        try await store.save(plan)
        let reopened = PlanStore(file: url)
        let restored = try await reopened.restore(firmware: firmware)
        XCTAssertEqual(restored?.requested, ["app"])
        XCTAssertEqual(restored?.ordered.map(\.identifier), ["dep", "app"])
        XCTAssertEqual(restored?.installationAvailable, false)
        try await reopened.clear()
        let empty = try await reopened.restore(firmware: firmware)
        XCTAssertNil(empty)
    }

    func testInterruptedReplacementRetainsPreviousSelection() async throws {
        let url = try file()
        let store = PlanStore(file: url)
        let original = try PackagePlan(requesting: ["app"], index: index(), firmware: firmware)
        try await store.save(original)
        let replacement = try PackagePlan(requesting: ["other"], index: index())
        let cancellation = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await store.save(replacement)
        }
        do {
            try await cancellation.value
            XCTFail("Cancelled transaction must not replace last saved plan")
        } catch is CancellationError {}
        let restored = try await PlanStore(file: url).restore(firmware: firmware)
        XCTAssertEqual(restored?.ordered, original.ordered)
        try await store.save(replacement)
        let final = try await store.restore(firmware: firmware)
        XCTAssertEqual(final?.requested, ["other"])
    }

    func testReopenRechecksCurrentFirmware() async throws {
        let store = PlanStore(file: try file())
        try await store.save(PackagePlan(requesting: ["app"], index: index(), firmware: firmware))
        do {
            _ = try await store.restore(firmware: FirmwareVersion(major: 16, minor: 0))
            XCTFail("Saved metadata cannot override firmware checks")
        } catch let error as DependencyResolutionError {
            XCTAssertEqual(error, .minimumIOS("app", "16.1"))
        }
    }

    func testCorruptionAndUnsupportedSchemaAreReported() async throws {
        let url = try file()
        let store = PlanStore(file: url)
        try await store.save(PackagePlan(requesting: ["app"], index: index(), firmware: firmware))
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        fields["schema"] = 2
        for data in [Data("{".utf8), try JSONSerialization.data(withJSONObject: fields)] {
            try data.write(to: url)
            do {
                _ = try await store.restore(firmware: firmware)
                XCTFail("Invalid records must fail closed")
            } catch let error as PlanStoreError {
                XCTAssertEqual(error, .invalidSnapshot)
            }
        }
    }

    func testUnavailableInstallerDoesNotInventInventory() async throws {
        let installer: any PackageInstalling = UnavailableInstaller()
        let plan = try PackagePlan(requesting: ["dep"], index: index())
        guard case .unavailable(let reason) = installer.capability else { return XCTFail("Expected unavailable") }
        XCTAssertFalse(reason.isEmpty)
        XCTAssertEqual(installer.state(of: "dep"), .unknown)
        do {
            try await installer.install(plan)
            XCTFail("An unsupported operation cannot succeed")
        } catch let error as InstallationError {
            XCTAssertEqual(error, .unavailable(reason: reason))
            XCTAssertEqual(error.localizedDescription, reason)
        }
        XCTAssertEqual(installer.state(of: "dep"), .unknown)
    }
}

extension PlanStoreTests {
    func testDocumentImportAndStableMultiSelection() async throws {
        let url = try file()
        let inspector = PackageInspector()
        let original = try index()
        try JSONEncoder().encode(original).write(to: url)
        let loaded = try await inspector.load(url)
        XCTAssertEqual(loaded, original)
        let plan = try await inspector.preview(index: loaded, selection: ["other", "app"], firmware: firmware)
        XCTAssertEqual(plan.ordered.map(\.identifier), ["dep", "app", "other"])
        try Data("abc".utf8).write(to: url)
        let item = PackageManifest(identifier: "test", name: "Example", version: "1",
                                   sha256: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        try await inspector.verify(url, for: item)
        do {
            _ = try await inspector.load(url)
            XCTFail("Malformed JSON must propagate to the caller")
        } catch let error as RepositoryError {
            XCTAssertEqual(error, .malformedJSON)
        }
    }
}

extension PlanStoreTests {
    func testMissingParentAndDirectorySafety() async throws {
        let url = try file().appendingPathComponent("plan.json")
        let store = PlanStore(file: url)
        let initial = try await store.restore(firmware: firmware)
        XCTAssertNil(initial)
        try await store.clear()
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        do {
            try await store.clear()
            XCTFail("Plan removal should never delete a directory")
        } catch let error as RepositoryError {
            XCTAssertEqual(error, .invalidFile)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testBundledExampleFromImportToRecovery() async throws {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: PlanStoreTests.self)
        #endif
        let source = try XCTUnwrap(bundle.url(forResource: "ExampleIndex", withExtension: "json"))
        let artifact = try XCTUnwrap(bundle.url(forResource: "Example", withExtension: "txt"))
        let inspector = PackageInspector()
        let loaded = try await inspector.load(source)
        let plan = try await inspector.preview(index: loaded, selection: ["sample.reader"], firmware: firmware)
        XCTAssertEqual(plan.ordered.map(\.identifier), ["sample.text", "sample.reader"])
        let item = try XCTUnwrap(plan.ordered.last)
        try await inspector.verify(artifact, for: item)
        let store = PlanStore(file: try file())
        try await store.save(plan)
        let restored = try await store.restore(firmware: firmware)
        XCTAssertEqual(restored?.ordered, plan.ordered)
        XCTAssertThrowsError(try PackagePlan(requesting: ["sample.reader", "sample.legacy"], index: loaded, firmware: firmware)) {
            XCTAssertEqual($0 as? DependencyResolutionError, .conflictDetected(a: "sample.legacy", b: "sample.reader"))
        }
    }
}

extension PlanStoreTests {
    func testTwoStoresShareOnlyCompleteSnapshots() async throws {
        let url = try file()
        let stores = [PlanStore(file: url), PlanStore(file: url)]
        let version = firmware
        let plans = try ["app", "other"].map { try PackagePlan(requesting: [$0], index: index(), firmware: version) }
        try await stores[0].save(plans[0])
        try await withThrowingTaskGroup(of: [String].self) { group in
            for operation in 0..<80 {
                group.addTask {
                    let store = stores[operation % stores.count]
                    if operation % 4 < 2 {
                        try await store.save(plans[operation % plans.count])
                    }
                    let current = try await store.restore(firmware: version)
                    return current?.ordered.map(\.identifier) ?? []
                }
            }
            for try await observed in group {
                XCTAssertTrue(observed == ["dep", "app"] || observed == ["other"], "Observed incomplete plan")
            }
        }
    }

    func testDeniedWriteKeepsPreviousPlan() async throws {
        let url = try file()
        let folder = url.deletingLastPathComponent()
        let store = PlanStore(file: url)
        let original = try PackagePlan(requesting: ["app"], index: index(), firmware: firmware)
        try await store.save(original)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        addTeardownBlock {
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        }
        guard !FileManager.default.isWritableFile(atPath: folder.path) else {
            throw XCTSkip("This test host can write despite a read-only directory mode")
        }
        do {
            try await store.save(PackagePlan(requesting: ["other"], index: index()))
            XCTFail("Saving in a read-only directory should fail")
        } catch let error as PlanStoreError {
            XCTAssertEqual(error, .permissionDenied)
        }
        let recovered = try await PlanStore(file: url).restore(firmware: firmware)
        XCTAssertEqual(recovered?.ordered, original.ordered)
    }

    func testStoreRejectsSymbolicLinkForEveryOperation() async throws {
        let url = try file()
        let link = url.appendingPathExtension("alias")
        let original = try PackagePlan(requesting: ["dep"], index: index())
        try await PlanStore(file: url).save(original)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
        let store = PlanStore(file: link)
        do {
            try await store.save(original)
            XCTFail("Cannot replace a symlink")
        } catch RepositoryError.invalidFile {}
        do {
            _ = try await store.restore(firmware: firmware)
            XCTFail("Cannot follow a symlink")
        } catch RepositoryError.invalidFile {}
        do {
            try await store.clear()
            XCTFail("Cannot remove a symlink")
        } catch RepositoryError.invalidFile {}
        XCTAssertTrue(FileManager.default.fileExists(atPath: link.path))
        let recovered = try await PlanStore(file: url).restore(firmware: firmware)
        XCTAssertEqual(recovered?.ordered, original.ordered)
    }

    func testCorruptSelectionIsRejectedWithoutOverwritingSnapshot() async throws {
        let url = try file()
        let store = PlanStore(file: url)
        try await store.save(PackagePlan(requesting: ["app"], index: index(), firmware: firmware))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        for selection in [[], ["app", "app"], ["dep"]] {
            json["requested"] = selection
            let data = try JSONSerialization.data(withJSONObject: json)
            try data.write(to: url)
            do {
                _ = try await store.restore(firmware: firmware)
                XCTFail("A mismatched selection must not be restored")
            } catch PlanStoreError.invalidSnapshot {}
            XCTAssertEqual(try Data(contentsOf: url), data)
        }
    }
}

#if os(Linux)
import Glibc

private extension PlanStore {
    // Dispatch workers can mask SIGXFSZ. Unblock it only on the child thread
    // that performs the synchronous save, with no suspension between the two.
    func interruptWriteInChild(_ plan: PackagePlan) throws {
        var signals = sigset_t()
        sigemptyset(&signals)
        sigaddset(&signals, SIGXFSZ)
        signal(SIGXFSZ) { _ in _exit(73) }
        var limit = rlimit(rlim_cur: 1024, rlim_max: 1024)
        guard pthread_sigmask(SIG_UNBLOCK, &signals, nil) == 0,
              setrlimit(__rlimit_resource_t(RLIMIT_FSIZE.rawValue), &limit) == 0 else {
            return XCTFail("Cannot set child file limit")
        }
        try save(plan)
    }
}

extension PlanStoreTests {
    /// A file size limit kills only a child XCTest runner during the replacement
    /// write. The parent reopens the file through a new store after child exit.
    func testProcessExitDuringAtomicWrite() async throws {
        let key = "KAI_INTERRUPTED_WRITE_TEST"
        if let directory = ProcessInfo.processInfo.environment[key],
           UUID(uuidString: directory) != nil, CommandLine.arguments.count == 2,
           CommandLine.arguments[1] == "JBCoreTests.PlanStoreTests/testProcessExitDuringAtomicWrite" {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(directory).appendingPathComponent("plan.json")
            let large = PackageManifest(identifier: "large", name: "Large", version: "1",
                                        description: String(repeating: "x", count: 4096))
            let source = try RepositoryIndex(sourceURL: XCTUnwrap(URL(string: "https://example.org")),
                                             label: "Replacement", packages: [large])
            let replacement = try PackagePlan(requesting: ["large"], index: source)
            try await PlanStore(file: url).interruptWriteInChild(replacement)
            return XCTFail("Expected a write interruption")
        }

        let url = try file()
        let original = try PackagePlan(requesting: ["app"], index: index(), firmware: firmware)
        try await PlanStore(file: url).save(original)
        let committed = try Data(contentsOf: url)
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        child.arguments = ["JBCoreTests.PlanStoreTests/testProcessExitDuringAtomicWrite"]
        child.environment = ProcessInfo.processInfo.environment.merging([key: url.deletingLastPathComponent().lastPathComponent]) { _, new in new }
        child.standardOutput = FileHandle.nullDevice
        try child.run()
        child.waitUntilExit()
        XCTAssertEqual(child.terminationStatus, 73)
        XCTAssertEqual(try Data(contentsOf: url), committed)
        let recovered = try await PlanStore(file: url).restore(firmware: firmware)
        XCTAssertEqual(recovered?.ordered, original.ordered)
    }
}
#endif
