import Foundation
import XCTest
@testable import JBCore

final class IPAInspectionTests: XCTestCase {
    private var fields: [String: Any] {
        ["CFBundleIdentifier": "com.example.demo", "CFBundleShortVersionString": "1.02",
         "CFBundleVersion": "04", "CFBundleName": "Demo"]
    }

    private func info(_ changes: [String: Any]) throws -> AppInfo {
        let data = try PropertyListSerialization.data(fromPropertyList: fields.merging(changes) { _, rhs in rhs },
                                                       format: .xml, options: 0)
        return try AppInfo.decode(data)
    }

    func testReadSampleSaveAndRestore() async throws {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: IPAInspectionTests.self)
        #endif
        let url = try XCTUnwrap(bundle.url(forResource: "Example", withExtension: "ipa"))
        let bytes = try Data(contentsOf: url)
        let result = try await PackageInspector().inspectIPA(url)
        XCTAssertEqual(result.app.name, "Sample Reader")
        XCTAssertEqual(result.app.bundleIdentifier, "org.example.reader")
        XCTAssertEqual(result.app.version, "2.0")
        XCTAssertEqual(result.app.build, "7")
        XCTAssertEqual(result.app.minimumOS, "16.0")
        guard case .absent = result.profile, case .available(let png) = result.icon else {
            return XCTFail("Expected a declared PNG and no embedded profile")
        }
        XCTAssertTrue(IPAInspection.hasBoundedPNGHeader(png))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try FileManager.default.removeItem(at: file) }
        try await IPALibrary(file: file).save(result.app)
        let restored = try await IPALibrary(file: file).load()
        XCTAssertEqual(restored, [result.app])
        XCTAssertEqual(try Data(contentsOf: url), bytes)
    }

    func testXMLNameFallbackAndDisplayVersions() throws {
        let app = try info([:]).summary()
        XCTAssertEqual(app.name, "Demo")
        XCTAssertEqual(app.version, "1.02")
        XCTAssertEqual(app.build, "04")
        XCTAssertNil(app.minimumOS)
        XCTAssertEqual(try info(["CFBundleDisplayName": "Reader"]).summary().name, "Reader")
    }

    func testRejectInvalidOrOversizedAppInformation() throws {
        for changes: [String: Any] in [["CFBundleVersion": 12], ["CFBundleIdentifier": "bad..id"],
                                       ["CFBundlePackageType": "BNDL"], ["MinimumOSVersion": "17.bad"],
                                       ["CFBundleDisplayName": "Bad\nname"]] {
            XCTAssertThrowsError(try info(changes).summary()) { XCTAssertEqual($0 as? IPAError, .invalidInfo) }
        }
        XCTAssertThrowsError(try AppInfo.decode(Data("invalid".utf8)))
        XCTAssertThrowsError(try AppInfo.decode(Data(count: 1_048_577))) {
            XCTAssertEqual($0 as? IPAError, .sizeLimit)
        }
    }

    func testOnlyBundleLocalIconNamesAreConsidered() throws {
        for name in ["../x", "dir/icon", "C:\\bad.png", "a:b", "a\u{0a}b", ""] {
            XCTAssertThrowsError(try info(["CFBundleIconFile": name]).iconCandidates())
        }
        XCTAssertThrowsError(try info(["CFBundleIconFiles": Array(repeating: "icon", count: 65)])) {
            XCTAssertEqual($0 as? IPAError, .sizeLimit)
        }
        XCTAssertTrue(try info(["CFBundleIconFiles": ["Icon"]]).iconCandidates().contains("Icon@2x.png"))
        XCTAssertEqual(try info(["CFBundleIconFile": "Logo.png"]).iconCandidates().first, "Logo.png")
    }

    func testRejectTruncatedAndOutOfBoundsIconHeaders() {
        var png = Data([137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82,0,0,4,0,0,0,0,1]) + Data(count: 9)
        XCTAssertTrue(IPAInspection.hasBoundedPNGHeader(png))
        XCTAssertFalse(IPAInspection.hasBoundedPNGHeader(png.prefix(32)))
        png[19] = 1
        XCTAssertFalse(IPAInspection.hasBoundedPNGHeader(png))
        png[18] = 0
        png[23] = 0
        XCTAssertFalse(IPAInspection.hasBoundedPNGHeader(png))
    }

    func testWrongExtensionAndMissingFile() async throws {
        let inspector = PackageInspector()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            _ = try await inspector.inspectIPA(url)
            XCTFail("Expected an extension error")
        } catch IPAError.wrongFileType {}
        do {
            _ = try await inspector.inspectIPA(url.appendingPathExtension("IPA"))
            XCTFail("Expected a missing file error")
        } catch {
            // Apple file coordination may surface the provider's error first.
            XCTAssertTrue(error as? IPAError == .unreadable || error is CocoaError)
        }
    }
}
