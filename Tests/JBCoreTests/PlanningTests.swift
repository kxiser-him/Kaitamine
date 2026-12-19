import Foundation
import XCTest
@testable import JBCore

final class PlanningTests: XCTestCase {
    private func index(_ items: [PackageManifest], source: String = "https://example.org/") throws -> RepositoryIndex {
        RepositoryIndex(sourceURL: try XCTUnwrap(URL(string: source)), label: "Tests", packages: items)
    }

    private func package(_ id: String, _ version: String = "1", depends: [String] = [],
                         conflicts: [String] = [], rules: [String: String]? = nil) -> PackageManifest {
        PackageManifest(identifier: id, name: id, version: version, depends: depends,
                        conflicts: conflicts, requirements: rules)
    }

    func testMalformedJSONAndMissingFields() {
        for text in ["{", "[]", "{}", #"{"label":"Broken","sourceURL":"https://example.org","packages":[{}]}"#] {
            XCTAssertThrowsError(try LocalRepository(data: Data(text.utf8)).load()) {
                XCTAssertEqual($0 as? RepositoryError, .malformedJSON)
            }
        }
    }

    func testRejectsCredentialsAndNonHTTPS() throws {
        for source in ["http://example.org", "https://user:password@example.org", "file:///tmp/index"] {
            let data = try JSONEncoder().encode(index([], source: source))
            XCTAssertThrowsError(try LocalRepository(data: data).load()) {
                XCTAssertEqual($0 as? RepositoryError, .invalidSource)
            }
        }
    }

    func testCustomRepositoryCannotBypassValidation() throws {
        struct External: PackageRepository {
            let index: RepositoryIndex
            func load() throws -> RepositoryIndex { index }
        }
        let repository = External(index: try index([package("p"), package("p", "2")]))
        XCTAssertThrowsError(try PackagePlan(requesting: ["p"], repository: repository)) {
            XCTAssertEqual($0 as? RepositoryError, .duplicate("p"))
        }
    }

    func testRejectsAmbiguousDeclarationsAndRepeatedEdges() throws {
        for item in [package("p", depends: ["x", "x"]), package("p", conflicts: ["x", "x"]),
                     package("p", depends: ["x"], conflicts: ["x"])] {
            XCTAssertThrowsError(try index([item]).validated()) {
                XCTAssertEqual($0 as? RepositoryError, .invalidManifest("p"))
            }
        }
        XCTAssertThrowsError(try index([package("p", rules: ["x": "=1"])]).validated()) {
            XCTAssertEqual($0 as? RepositoryError, .invalidRequirement("p"))
        }
    }

    func testVersionSyntaxAndBounds() {
        for invalid in ["1.0-beta", " 1", "1.", "1..2", "1.0.0.1", "+1", "4294967296", "1.-2"] {
            XCTAssertNil(PackageVersion(invalid))
            XCTAssertThrowsError(try index([package("p", invalid)]).validated()) {
                XCTAssertEqual($0 as? RepositoryError, .invalidVersion("p"))
            }
        }
        for invalid in ["1.1", ">=1.", "==2", "~1", ">= 1", "<"] {
            XCTAssertThrowsError(try index([package("p", depends: ["x"], rules: ["x": invalid])]).validated()) {
                XCTAssertEqual($0 as? RepositoryError, .invalidRequirement("p"))
            }
        }
    }

    func testNumericNotLexicalComparisonsAndPaddedEquality() throws {
        for rule in [">1.2", ">=1.10", "<=1.10.0", "<2", "=1.10"] {
            let items = [package("app", depends: ["base"], rules: ["base": rule]), package("base", "1.10.0")]
            let data = try JSONEncoder().encode(index(items))
            let plan = try PackagePlan(requesting: ["app"], repository: LocalRepository(data: data))
            XCTAssertEqual(plan.ordered.map(\.identifier), ["base", "app"])
        }
    }

    func testVersionCheckedEvenWhenSharedDependencyAlreadyResolved() throws {
        let items = [package("left", depends: ["base"], rules: ["base": "=1.0"]),
                     package("right", depends: ["base"], rules: ["base": ">=2"]),
                     package("base"), package("app", depends: ["left", "right"])]
        XCTAssertThrowsError(try PackagePlan(requesting: ["app"], index: index(items))) {
            XCTAssertEqual($0 as? DependencyResolutionError,
                           .incompatibleVersion(parent: "right", dependency: "base", required: ">=2", actual: "1"))
            XCTAssertTrue($0.localizedDescription.contains(">=2"))
        }
    }

    func testMinimumIOSAndArchitectureAreCheckedOnlyForSelection() throws {
        let items = try index([PackageManifest(identifier: "p", name: "P", version: "1", architecture: "all", minimumIOS: "16.2"),
                               PackageManifest(identifier: "x", name: "X", version: "1", architecture: "amd64")])
        let version = FirmwareVersion(major: 16, minor: 2)
        XCTAssertThrowsError(try PackagePlan(requesting: ["p"], index: items))
        XCTAssertThrowsError(try PackagePlan(requesting: ["p"], index: items, firmware: .init(major: 16, minor: 1))) {
            XCTAssertEqual($0 as? DependencyResolutionError, .minimumIOS("p", "16.2"))
        }
        XCTAssertNoThrow(try PackagePlan(requesting: ["p"], index: items, firmware: version))
        XCTAssertThrowsError(try PackagePlan(requesting: ["x"], index: items, firmware: version)) {
            XCTAssertEqual($0 as? DependencyResolutionError, .unsupportedArchitecture("x", "amd64"))
        }
    }

    func testTypedMissingCycleAndEmptyRequestFailures() throws {
        let items = try index([package("a", depends: ["b"]), package("b", depends: ["c"]),
                               package("c", depends: ["a"]), package("x", depends: ["missing"])])
        XCTAssertThrowsError(try PackagePlan(requesting: ["x"], index: items)) {
            XCTAssertEqual($0 as? DependencyResolutionError, .packageNotFound(identifier: "missing"))
        }
        XCTAssertThrowsError(try PackagePlan(requesting: ["a"], index: items)) {
            XCTAssertEqual($0 as? DependencyResolutionError, .circularDependency(path: ["a", "b", "c", "a"]))
        }
        XCTAssertThrowsError(try PackagePlan(requesting: [], index: items)) {
            XCTAssertEqual($0 as? DependencyResolutionError, .emptyRequest)
        }
    }

    func testDepthIsIndependentOfRootOrder() throws {
        let items: [PackageManifest] = (0...128).map { i in
            let children = i < 128 ? [String(i + 1)] : []
            return package(String(i), depends: children)
        }
        let snapshot = try index(items)
        XCTAssertEqual(try PackagePlan(requesting: ["1"], index: snapshot).ordered.count, 128)
        for roots in [["0"], ["1", "0"], items.reversed().map(\.identifier)] {
            XCTAssertThrowsError(try PackagePlan(requesting: roots, index: snapshot)) {
                XCTAssertEqual($0 as? DependencyResolutionError, .dependencyDepthExceeded)
            }
        }
    }

    func testManyIndependentPackagesAndLateReverseConflict() throws {
        let items = (0..<1000).map { package("p\($0)", conflicts: ["excluded"]) }
        let snapshot = try index(items + [package("excluded")])
        let roots = items.map(\.identifier)
        XCTAssertEqual(try PackagePlan(requesting: roots, index: snapshot).ordered, items)
        XCTAssertThrowsError(try PackagePlan(requesting: roots + ["excluded"], index: snapshot)) {
            XCTAssertEqual($0 as? DependencyResolutionError, .conflictDetected(a: "excluded", b: "p0"))
        }
    }
}

extension PlanningTests {
    func testRejectsCredentialQueriesAndOversizedLabels() throws {
        for source in ["https://example.org/index?key=example", "https://example.org/#fragment"] {
            XCTAssertThrowsError(try index([], source: source).validated()) {
                XCTAssertEqual($0 as? RepositoryError, .invalidSource)
            }
        }
        let item = PackageManifest(identifier: "p", name: "Test", version: "1",
                                   maintainer: String(repeating: "x", count: 257))
        XCTAssertThrowsError(try index([item]).validated()) {
            XCTAssertEqual($0 as? RepositoryError, .invalidManifest("p"))
        }
    }
}

extension PlanningTests {
    func testImportCannotSilentlyDropMisspelledFields() throws {
        let original = try JSONEncoder().encode(index([package("reader")]))
        for field in ["minimumIos", "requirement", "sha265"] {
            var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
            var items = try XCTUnwrap(raw["packages"] as? [[String: Any]])
            items[0][field] = "incorrect"
            raw["packages"] = items
            let data = try JSONSerialization.data(withJSONObject: raw)
            XCTAssertThrowsError(try LocalRepository(data: data).load()) {
                XCTAssertEqual($0 as? RepositoryError, .unknownField)
            }
        }
    }

    func testCorruptedIndexBytesAndWrongFieldTypes() throws {
        let encoded = try JSONEncoder().encode(index([package("x")]))
        let broken = Data(#"{"sourceURL":"https://example.org","label":"Local","packages":"x"}"#.utf8)
        for data in [encoded.dropLast(), encoded + Data([0xff]), broken] {
            XCTAssertThrowsError(try LocalRepository(data: data).load()) {
                XCTAssertEqual($0 as? RepositoryError, .malformedJSON)
            }
        }
    }

    func testPackageAndLinkLimitsAtBoundaries() throws {
        let full = (0..<2048).map { package("p\($0)") }
        let encoder = JSONEncoder()
        let accepted = try LocalRepository(data: encoder.encode(index(full))).load()
        XCTAssertEqual(accepted.packages.count, 2048)
        let over = try encoder.encode(index(full + [package("extra")]))
        XCTAssertLessThan(over.count, LocalRepository.byteLimit)
        XCTAssertThrowsError(try LocalRepository(data: over).load()) {
            XCTAssertEqual($0 as? RepositoryError, .tooLarge)
        }
        let ids = full.prefix(256).map(\.identifier)
        XCTAssertNoThrow(try index([package("root", depends: ids)]).validated())
        XCTAssertThrowsError(try index([package("root", depends: ids, conflicts: ["other"])]).validated()) {
            XCTAssertEqual($0 as? RepositoryError, .tooLarge)
        }
    }

    func testRejectsSpoofedDescriptionsButAllowsLineBreaks() {
        func item(_ text: String) -> PackageManifest {
            PackageManifest(identifier: "p", name: "P", version: "1", description: text)
        }
        XCTAssertNoThrow(try index([item("First\nSecond\tcolumn")]).validated())
        for text in ["a\u{0000}b", "name\u{202E}txt"] {
            XCTAssertThrowsError(try index([item(text)]).validated()) {
                XCTAssertEqual($0 as? RepositoryError, .invalidManifest("p"))
            }
        }
    }

    func testInvalidMinimumAndInvalidPort() throws {
        let item = PackageManifest(identifier: "p", name: "P", version: "1", minimumIOS: "0.1")
        XCTAssertThrowsError(try index([item]).validated()) {
            XCTAssertEqual($0 as? RepositoryError, .invalidVersion("p"))
        }
        XCTAssertThrowsError(try index([], source: "https://example.org:0").validated()) {
            XCTAssertEqual($0 as? RepositoryError, .invalidSource)
        }
    }
}
