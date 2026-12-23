import XCTest
@testable import JBCore

final class DiagnosticsTests: XCTestCase {
    func testAllDiagnosticsRunWithoutCrashingAndReturnFiveChecks() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4")
        let firmware = FirmwareVersion(major: 27, minor: 1)
        let results = DiagnosticsEngine.runAll(device: device, firmware: firmware)
        XCTAssertEqual(results.count, 5)
    }

    func testDeviceSupportedCheckPassesForA14() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4")
        let firmware = FirmwareVersion(major: 27, minor: 1)
        let results = DiagnosticsEngine.runAll(device: device, firmware: firmware)
        let check = results.first { $0.name.contains("Target model") }
        XCTAssertEqual(check?.passed, true)
    }

    func testDeviceSupportedCheckFailsForNonA14() {
        let device = DeviceIdentity(machineIdentifier: "iPhone16,2") // A17 Pro
        let firmware = FirmwareVersion(major: 27, minor: 1)
        let results = DiagnosticsEngine.runAll(device: device, firmware: firmware)
        let check = results.first { $0.name.contains("Target model") }
        XCTAssertEqual(check?.passed, false)
    }

    func testFirmwareRangeCheckPassesWithin27Point0To27Point3() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4")
        for minor in 0...3 {
            let results = DiagnosticsEngine.runAll(device: device, firmware: FirmwareVersion(major: 27, minor: minor))
            let check = results.first { $0.name.contains("curated range") }
            XCTAssertEqual(check?.passed, true, "iOS 27.\(minor) should be in curated range")
        }
    }

    func testFirmwareRangeCheckFailsOutsideRange() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4")
        let results = DiagnosticsEngine.runAll(device: device, firmware: FirmwareVersion(major: 27, minor: 4))
        let check = results.first { $0.name.contains("curated range") }
        XCTAssertEqual(check?.passed, false)

        let resultsOldOS = DiagnosticsEngine.runAll(device: device, firmware: FirmwareVersion(major: 18, minor: 0))
        let checkOldOS = resultsOldOS.first { $0.name.contains("curated range") }
        XCTAssertEqual(checkOldOS?.passed, false)
    }

    func testSimulatedDeviceCheckFailsWhenSimulated() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4", isSimulated: true)
        let results = DiagnosticsEngine.runAll(device: device, firmware: FirmwareVersion(major: 27, minor: 1))
        let check = results.first { $0.name.contains("iPhone identity") }
        XCTAssertEqual(check?.passed, false, "A simulated identity should fail the 'physical device' check")
    }

    func testSimulatedDeviceCheckPassesWhenNotSimulated() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4", isSimulated: false)
        let results = DiagnosticsEngine.runAll(device: device, firmware: FirmwareVersion(major: 27, minor: 1))
        let check = results.first { $0.name.contains("iPhone identity") }
        XCTAssertEqual(check?.passed, true)
    }

    func testUnlockProviderCheckAlwaysFailsInThisShippedBuild() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4")
        let results = DiagnosticsEngine.runAll(device: device, firmware: FirmwareVersion(major: 27, minor: 1))
        let check = results.first { $0.name.contains("unlock provider") }
        XCTAssertEqual(check?.passed, false)
    }

    func testSandboxCheckAlwaysReportsInformationalPass() {
        // This check is purely informational (`passed: true` is hardcoded by
        // design — it reports a fact, it doesn't grade it), so it must never
        // fail regardless of the home directory format.
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4")
        let results = DiagnosticsEngine.runAll(device: device, firmware: FirmwareVersion(major: 27, minor: 1))
        let check = results.first { $0.name.contains("container path") }
        XCTAssertEqual(check?.passed, true)
    }
}

extension DiagnosticsTests {
    func testMalformedIdentifiersCannotPassIPhoneCheck() {
        for identifier in ["iPhone", "iPhone13", "iPhone13,", "iPhoneABC,1", "iPhone0,1", "iPhone13,4,5"] {
            let device = DeviceIdentity(machineIdentifier: identifier)
            XCTAssertFalse(device.hasIPhoneIdentifier, identifier)
            let snapshot = StatusSnapshot(device: device, firmware: FirmwareVersion(major: 27, minor: 0))
            XCTAssertEqual(snapshot.checks.first { $0.name.contains("iPhone identity") }?.passed, false)
        }
    }

    func testSimulatedSnapshotNeverConfirmsTarget() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4", isSimulated: true)
        let date = Date(timeIntervalSince1970: 123)
        let snapshot = StatusSnapshot(device: device, firmware: FirmwareVersion(major: 27, minor: 3), timestamp: date)
        XCTAssertEqual(snapshot.timestamp, date)
        XCTAssertEqual(snapshot.checks.first { $0.name == "Target model" }?.passed, false)
        XCTAssertEqual(snapshot.attentionCount, 3)
        XCTAssertEqual(snapshot.compatibility.summary, "No confirmed support")
        XCTAssertEqual(snapshot.compatibility.verification, .unverifiedDefault)
    }

    #if targetEnvironment(simulator)
    func testSimulatorDoesNotReportHostKernelBuild() {
        XCTAssertNil(FirmwareVersion.current().buildNumber)
        XCTAssertTrue(DeviceIdentity.current().isSimulated)
    }
    #endif
}

extension DiagnosticsTests {
    func testHistoryIsBoundedAndNewestFirst() {
        var history = DiagnosticHistory()
        XCTAssertTrue(history.entries.isEmpty)
        for n in 0...22 {
            let snapshot = StatusSnapshot(device: .init(machineIdentifier: "unknown"),
                                          firmware: .init(major: 27, minor: 0),
                                          timestamp: Date(timeIntervalSince1970: TimeInterval(n)))
            history.record(snapshot)
        }
        XCTAssertEqual(history.entries.count, 20)
        XCTAssertEqual(history.entries.first?.timestamp, Date(timeIntervalSince1970: 22))
        XCTAssertEqual(history.entries.last?.timestamp, Date(timeIntervalSince1970: 3))
        XCTAssertFalse(history.entries.flatMap(\.checks).contains { $0.detail.contains(NSHomeDirectory()) })
    }
}
