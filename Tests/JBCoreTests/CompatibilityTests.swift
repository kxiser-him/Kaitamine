import XCTest
@testable import JBCore

final class CompatibilityTests: XCTestCase {

    // MARK: - DeviceIdentity: SoC mapping

    func testIPhone12ProMaxIdentifiesAsA14() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4")
        XCTAssertEqual(device.socFamily, .a14)
    }

    func testAllIPhone12FamilyMembersIdentifyAsA14() {
        for id in ["iPhone13,1", "iPhone13,2", "iPhone13,3", "iPhone13,4"] {
            XCTAssertEqual(DeviceIdentity(machineIdentifier: id).socFamily, .a14, "\(id) should map to A14")
        }
    }

    func testUnknownMachineIdentifierFallsBackGracefully() {
        let device = DeviceIdentity(machineIdentifier: "NotARealDevice,1")
        XCTAssertEqual(device.socFamily, .unknown)
    }

    func testOtherSoCFamiliesStillMapCorrectly() {
        XCTAssertEqual(DeviceIdentity(machineIdentifier: "iPhone11,8").socFamily, .a12)   // iPhone XR
        XCTAssertEqual(DeviceIdentity(machineIdentifier: "iPhone12,8").socFamily, .a13)   // iPhone SE 2nd gen
        XCTAssertEqual(DeviceIdentity(machineIdentifier: "iPhone14,5").socFamily, .a15)   // iPhone 13
        XCTAssertEqual(DeviceIdentity(machineIdentifier: "iPhone15,3").socFamily, .a16)   // iPhone 14 Pro Max
        XCTAssertEqual(DeviceIdentity(machineIdentifier: "iPhone16,2").socFamily, .a17Pro) // iPhone 15 Pro Max
        XCTAssertEqual(DeviceIdentity(machineIdentifier: "iPhone17,1").socFamily, .a18Pro) // iPhone 16 Pro
    }

    // MARK: - DeviceIdentity: marketing name

    func testMarketingNameKnownForIPhone12ProMax() {
        XCTAssertEqual(DeviceIdentity(machineIdentifier: "iPhone13,4").marketingName, "iPhone 12 Pro Max")
    }

    func testMarketingNameNilForUnmappedIdentifierRatherThanGuessed() {
        XCTAssertNil(DeviceIdentity(machineIdentifier: "iPhone99,9").marketingName,
                     "Unmapped identifiers must return nil, never a fabricated name")
    }

    // MARK: - DeviceIdentity: simulator + injection

    func testCurrentUsesSimulatorModelIdentifierWhenPresent() {
        let device = DeviceIdentity.current(environment: ["SIMULATOR_MODEL_IDENTIFIER": "iPhone13,4"])
        XCTAssertEqual(device.machineIdentifier, "iPhone13,4")
        XCTAssertEqual(device.socFamily, .a14)
        XCTAssertTrue(device.isSimulated)
    }

    func testCurrentIgnoresEmptySimulatorEnvironmentValue() {
        // An empty string should not be treated as a valid simulator identifier.
        let device = DeviceIdentity.current(environment: ["SIMULATOR_MODEL_IDENTIFIER": ""])
        #if targetEnvironment(simulator)
        XCTAssertTrue(device.isSimulated)
        #else
        XCTAssertFalse(device.isSimulated)
        #endif
    }

    func testCurrentWithoutSimulatorEnvironmentIsNotFlaggedSimulated() {
        let device = DeviceIdentity.current(environment: [:])
        #if targetEnvironment(simulator)
        XCTAssertTrue(device.isSimulated)
        #else
        XCTAssertFalse(device.isSimulated)
        #endif
    }

    // MARK: - FirmwareVersion parsing

    func testFirmwareVersionParsingTwoComponents() {
        let v = FirmwareVersion(versionString: "27.1")
        XCTAssertEqual(v?.major, 27)
        XCTAssertEqual(v?.minor, 1)
        XCTAssertEqual(v?.patch, 0)
    }

    func testFirmwareVersionParsingThreeComponents() {
        let v = FirmwareVersion(versionString: "27.1.2")
        XCTAssertEqual(v?.major, 27)
        XCTAssertEqual(v?.minor, 1)
        XCTAssertEqual(v?.patch, 2)
    }

    func testFirmwareVersionRejectsNonNumericComponent() {
        // Regression test: the original implementation used
        // `.compactMap { Int($0) }`, which silently DROPPED non-numeric
        // components instead of failing the parse. "27.abc.1" parsed as
        // major=27, minor=1, patch=0 — silently wrong. Must now return nil.
        XCTAssertNil(FirmwareVersion(versionString: "27.abc.1"))
        XCTAssertNil(FirmwareVersion(versionString: "abc.1"))
        XCTAssertNil(FirmwareVersion(versionString: "27.1.abc"))
    }

    func testFirmwareVersionRejectsTooFewComponents() {
        XCTAssertNil(FirmwareVersion(versionString: "27"))
        XCTAssertNil(FirmwareVersion(versionString: ""))
    }

    func testFirmwareVersionRejectsTooManyComponents() {
        XCTAssertNil(FirmwareVersion(versionString: "27.1.2.3"))
    }

    func testFirmwareVersionRejectsEmptyComponent() {
        // "27..1" would split into ["27", "", "1"]; "" must not parse as Int.
        XCTAssertNil(FirmwareVersion(versionString: "27..1"))
    }

    func testFirmwareOrdering() {
        XCTAssertLessThan(FirmwareVersion(major: 27, minor: 0), FirmwareVersion(major: 27, minor: 1))
        XCTAssertLessThan(FirmwareVersion(major: 26, minor: 9), FirmwareVersion(major: 27, minor: 0))
        XCTAssertLessThan(FirmwareVersion(major: 27, minor: 1, patch: 0), FirmwareVersion(major: 27, minor: 1, patch: 1))
    }

    func testFirmwareDisplayStringOmitsZeroPatchButIncludesBuild() {
        XCTAssertEqual(FirmwareVersion(major: 27, minor: 1).displayString, "27.1")
        XCTAssertEqual(FirmwareVersion(major: 27, minor: 1, patch: 2).displayString, "27.1.2")
        XCTAssertEqual(
            FirmwareVersion(major: 27, minor: 1, buildNumber: "23A5301b").displayString,
            "27.1 (23A5301b)"
        )
    }

    // MARK: - FirmwareVersion.current()

    func testCurrentFirmwareReturnsPlausibleValues() {
        // Can't assert a specific iOS version here since this may run on
        // macOS or Linux during `swift test`, but it must return *something*
        // sane rather than crash or return nonsense negative numbers.
        let current = FirmwareVersion.current()
        XCTAssertGreaterThan(current.major, 0)
        XCTAssertGreaterThanOrEqual(current.minor, 0)
        XCTAssertGreaterThanOrEqual(current.patch, 0)
    }

    // MARK: - CompatibilityMatrix

    func testCompatibilityMatrixNeverReportsAvailableForIOS27() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4")
        for minor in 0...3 {
            let firmware = FirmwareVersion(major: 27, minor: minor)
            let result = CompatibilityMatrix.evaluate(device: device, firmware: firmware)
            XCTAssertEqual(result.availability, .notPubliclyKnown,
                            "iOS 27.\(minor) must never be reported as publiclyAvailable without a citable source.")
        }
    }

    func testCompatibilityMatrixMarksIOS27AsUnverifiedDefault() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4")
        let result = CompatibilityMatrix.evaluate(device: device, firmware: FirmwareVersion(major: 27, minor: 1))
        XCTAssertEqual(result.verification, .unverifiedDefault,
                        "No iOS 27 entry should claim .verified without an attached citable source.")
    }

    func testCompatibilityMatrixOutOfScopeMajorVersion() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4")
        let result = CompatibilityMatrix.evaluate(device: device, firmware: FirmwareVersion(major: 18, minor: 0))
        XCTAssertEqual(result.availability, .notPubliclyKnown)
        XCTAssertEqual(result.verification, .unverifiedDefault)
    }

    func testCompatibilityMatrixOutOfScopeDeviceFamily() {
        // An A17 Pro device (iPhone 15 Pro Max) is outside this project's
        // curated A14 scope even on iOS 27.
        let device = DeviceIdentity(machineIdentifier: "iPhone16,2")
        let result = CompatibilityMatrix.evaluate(device: device, firmware: FirmwareVersion(major: 27, minor: 1))
        XCTAssertEqual(result.availability, .notPubliclyKnown)
        XCTAssertTrue(result.notes.contains("A14"))
    }

    func testVerificationStatusEqualityDistinguishesSources() {
        XCTAssertNotEqual(
            VerificationStatus.verified(source: "https://example.com/a"),
            VerificationStatus.verified(source: "https://example.com/b")
        )
        XCTAssertNotEqual(VerificationStatus.verified(source: "x"), VerificationStatus.unverifiedDefault)
    }
}

extension CompatibilityTests {
    func testStrictDecimalComponents() {
        for value in ["+27.1", "27.-1", "27.1.+0", "27. 1", "27." + String(repeating: "9", count: 40)] {
            XCTAssertNil(FirmwareVersion(versionString: value))
        }
    }

    func testBuildTieBreak() {
        let versions = [nil, "A", "B"].map { FirmwareVersion(major: 27, minor: 1, buildNumber: $0) }
        XCTAssertEqual(versions.reversed().sorted(), versions)
    }

    func testModelScopeAndChip() {
        for id in ["iPhone12,1", "iPhone12,3", "iPhone12,5"] {
            XCTAssertEqual(DeviceIdentity(machineIdentifier: id).socFamily, .a13)
        }
        XCTAssertFalse(CompatibilityMatrix.targets(DeviceIdentity(machineIdentifier: "iPhone13,3")))
        XCTAssertTrue(CompatibilityMatrix.tracks(FirmwareVersion(major: 27, minor: 3, patch: 1)))
        XCTAssertFalse(CompatibilityMatrix.tracks(FirmwareVersion(major: 27, minor: 4)))
    }

    func testSimulatorCannotConfirmTarget() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4", isSimulated: true)
        let result = CompatibilityMatrix.evaluate(device: device, firmware: FirmwareVersion(major: 27, minor: 1))
        XCTAssertTrue(result.notes.contains("Simulator"))
        XCTAssertEqual(result.verification, .unverifiedDefault)
    }
}
