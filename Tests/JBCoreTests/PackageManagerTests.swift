import XCTest
@testable import JBCore

final class PackageManagerTests: XCTestCase {
    func testSimpleDependencyOrdering() throws {
        let base = PackageManifest(identifier: "com.example.base", name: "Base", version: "1.0")
        let addon = PackageManifest(identifier: "com.example.addon", name: "Addon", version: "1.0", depends: ["com.example.base"])

        let order = try DependencyResolver.resolveInstallOrder(
            requesting: ["com.example.addon"],
            available: [base, addon]
        )

        XCTAssertEqual(order.map(\.identifier), ["com.example.base", "com.example.addon"])
    }

    func testMissingDependencyThrows() {
        let addon = PackageManifest(identifier: "com.example.addon", name: "Addon", version: "1.0", depends: ["com.example.missing"])

        XCTAssertThrowsError(
            try DependencyResolver.resolveInstallOrder(requesting: ["com.example.addon"], available: [addon])
        ) { error in
            XCTAssertEqual(error as? DependencyResolutionError, .packageNotFound(identifier: "com.example.missing"))
        }
    }

    func testCircularDependencyThrows() {
        let a = PackageManifest(identifier: "a", name: "A", version: "1.0", depends: ["b"])
        let b = PackageManifest(identifier: "b", name: "B", version: "1.0", depends: ["a"])

        XCTAssertThrowsError(
            try DependencyResolver.resolveInstallOrder(requesting: ["a"], available: [a, b])
        )
    }

    func testConflictDetected() {
        let a = PackageManifest(identifier: "a", name: "A", version: "1.0")
        let b = PackageManifest(identifier: "b", name: "B", version: "1.0", conflicts: ["a"])

        XCTAssertThrowsError(
            try DependencyResolver.resolveInstallOrder(requesting: ["a", "b"], available: [a, b])
        ) { error in
            XCTAssertEqual(error as? DependencyResolutionError, .conflictDetected(a: "b", b: "a"))
        }
    }

    func testRootlessPathLayout() {
        XCTAssertEqual(RootlessLayout.path(for: .binaries), "/var/jb/usr/bin")
        XCTAssertEqual(RootlessLayout.path(for: .libraries), "/var/jb/usr/lib")
        XCTAssertEqual(RootlessLayout.path(for: .applications), "/var/jb/Applications")
        XCTAssertEqual(RootlessLayout.path(for: .packageDatabase), "/var/jb/var/lib/dpkg")
        XCTAssertEqual(RootlessLayout.path(for: .tweaks), "/var/jb/Library/MobileSubstrate/DynamicLibraries")
    }

    func testDiamondDependencyResolvesSharedDependencyExactlyOnce() throws {
        // base <- left, base <- right, top depends on [left, right]
        let base = PackageManifest(identifier: "base", name: "Base", version: "1.0")
        let left = PackageManifest(identifier: "left", name: "Left", version: "1.0", depends: ["base"])
        let right = PackageManifest(identifier: "right", name: "Right", version: "1.0", depends: ["base"])
        let top = PackageManifest(identifier: "top", name: "Top", version: "1.0", depends: ["left", "right"])

        let order = try DependencyResolver.resolveInstallOrder(
            requesting: ["top"],
            available: [base, left, right, top]
        )

        XCTAssertEqual(order.filter { $0.identifier == "base" }.count, 1,
                        "A shared transitive dependency must only appear once in the install order")
        XCTAssertEqual(Set(order.map(\.identifier)), ["base", "left", "right", "top"])
        // base must still come before both left and right.
        let baseIndex = try XCTUnwrap(order.firstIndex { $0.identifier == "base" })
        let leftIndex = try XCTUnwrap(order.firstIndex { $0.identifier == "left" })
        let rightIndex = try XCTUnwrap(order.firstIndex { $0.identifier == "right" })
        XCTAssertLessThan(baseIndex, leftIndex)
        XCTAssertLessThan(baseIndex, rightIndex)
    }

    func testSelfDependencyIsTreatedAsCircular() {
        let a = PackageManifest(identifier: "a", name: "A", version: "1.0", depends: ["a"])
        XCTAssertThrowsError(
            try DependencyResolver.resolveInstallOrder(requesting: ["a"], available: [a])
        ) { error in
            guard case .circularDependency = error as? DependencyResolutionError else {
                return XCTFail("Expected circularDependency, got \(error)")
            }
        }
    }

    func testConflictDetectedSymmetricallyFromEitherDirection() {
        // Here the ALREADY-RESOLVED package (a) is the one declaring the
        // conflict, rather than the newly-visited one (b) — exercises the
        // `already.conflicts.contains(manifest.identifier)` branch instead
        // of `manifest.conflicts.contains(already.identifier)`.
        let a = PackageManifest(identifier: "a", name: "A", version: "1.0", conflicts: ["b"])
        let b = PackageManifest(identifier: "b", name: "B", version: "1.0")

        XCTAssertThrowsError(
            try DependencyResolver.resolveInstallOrder(requesting: ["a", "b"], available: [a, b])
        ) { error in
            XCTAssertEqual(error as? DependencyResolutionError, .conflictDetected(a: "b", b: "a"))
        }
    }

    func testRequestingSameIdentifierTwiceDoesNotDuplicate() throws {
        let a = PackageManifest(identifier: "a", name: "A", version: "1.0")
        let order = try DependencyResolver.resolveInstallOrder(requesting: ["a", "a"], available: [a])
        XCTAssertEqual(order.count, 1)
    }

    func testDuplicateIdentifiersInAvailableDoNotCrash() throws {
        // Regression test: resolveInstallOrder previously built its lookup
        // table with `Dictionary(uniqueKeysWithValues:)`, which traps at
        // runtime if `available` has two manifests sharing an identifier
        // (e.g. the same package offered by two repos). It must now
        // gracefully keep the first one instead of crashing the process.
        let first = PackageManifest(identifier: "dup", name: "First", version: "1.0")
        let second = PackageManifest(identifier: "dup", name: "Second", version: "2.0")

        let order = try DependencyResolver.resolveInstallOrder(requesting: ["dup"], available: [first, second])

        XCTAssertEqual(order.count, 1)
        XCTAssertEqual(order.first?.name, "First", "The first-listed manifest for a duplicate identifier should win")
    }

    func testPackageManifestDefaultsAreSensible() {
        let manifest = PackageManifest(identifier: "x", name: "X", version: "1.0")
        XCTAssertEqual(manifest.architecture, "iphoneos-arm64")
        XCTAssertTrue(manifest.depends.isEmpty)
        XCTAssertTrue(manifest.conflicts.isEmpty)
        XCTAssertNil(manifest.maintainer)
        XCTAssertNil(manifest.sha256)
    }

    func testRepositoryIndexRoundTripsThroughJSON() throws {
        let manifest = PackageManifest(identifier: "x", name: "X", version: "1.0", depends: ["y"])
        let index = RepositoryIndex(
            sourceURL: try XCTUnwrap(URL(string: "https://example.com/repo")),
            label: "Example Repo",
            packages: [manifest]
        )

        let data = try JSONEncoder().encode(index)
        let decoded = try JSONDecoder().decode(RepositoryIndex.self, from: data)

        XCTAssertEqual(decoded, index)
    }
}

extension PackageManagerTests {
    private func repository(_ packages: [PackageManifest]) throws -> LocalRepository {
        let url = try XCTUnwrap(URL(string: "https://example.org"))
        return LocalRepository(data: try JSONEncoder().encode(RepositoryIndex(sourceURL: url, label: "Test", packages: packages)))
    }

    func testLocalPlanOnly() throws {
        let base = PackageManifest(identifier: "base", name: "Base", version: "1")
        let plan = try PackagePlan(requesting: ["base"], repository: repository([base]))
        XCTAssertEqual(plan.ordered, [base])
        XCTAssertFalse(plan.installationAvailable)
        XCTAssertThrowsError(try repository([base, base]).load()) {
            XCTAssertEqual($0 as? RepositoryError, .duplicate("base"))
        }
    }

    func testInvalidLocalData() throws {
        XCTAssertThrowsError(try LocalRepository(data: Data()).load())
        XCTAssertThrowsError(try LocalRepository(data: Data(count: 1_048_577)).load()) {
            XCTAssertEqual($0 as? RepositoryError, .tooLarge)
        }
        for item in [PackageManifest(identifier: "../bad", name: "X", version: "1"),
                     PackageManifest(identifier: "x", name: "X", version: "1", installedSize: -1),
                     PackageManifest(identifier: "x", name: "X", version: "1", sha256: "bad")] {
            XCTAssertThrowsError(try repository([item]).load()) {
                XCTAssertEqual($0 as? RepositoryError, .invalidManifest(item.identifier))
            }
        }
    }

    func testSelfConflict() {
        let item = PackageManifest(identifier: "x", name: "X", version: "1", conflicts: ["x"])
        XCTAssertThrowsError(try DependencyResolver.resolveInstallOrder(requesting: ["x"], available: [item])) {
            XCTAssertEqual($0 as? DependencyResolutionError, .conflictDetected(a: "x", b: "x"))
        }
    }

    func testDepthLimit() {
        let items = (0...128).map { PackageManifest(identifier: String($0), name: "Item", version: "1", depends: [String($0 + 1)]) }
        XCTAssertThrowsError(try DependencyResolver.resolveInstallOrder(requesting: ["0"], available: items)) {
            XCTAssertEqual($0 as? DependencyResolutionError, .dependencyDepthExceeded)
        }
    }
}
