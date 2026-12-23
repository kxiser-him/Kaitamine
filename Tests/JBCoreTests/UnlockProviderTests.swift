import XCTest
@testable import JBCore

final class UnlockProviderTests: XCTestCase {
    /// This is the single most important test in the project: the shipped
    /// provider must never report a successful unlock.
    func testUnavailableProviderAlwaysThrows() async {
        let provider = UnavailableUnlockProvider()
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4")
        let firmware = FirmwareVersion(major: 27, minor: 1)

        do {
            _ = try await provider.attemptUnlock(device: device, firmware: firmware)
            XCTFail("UnavailableUnlockProvider must always throw, never return .unlocked")
        } catch let error as UnlockError {
            switch error {
            case .unlockUnavailable:
                break // expected
            }
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testDiagnosticsReportsNoRealProviderLinked() {
        let device = DeviceIdentity(machineIdentifier: "iPhone13,4")
        let firmware = FirmwareVersion(major: 27, minor: 1)
        let results = DiagnosticsEngine.runAll(device: device, firmware: firmware)
        let providerCheck = results.first { $0.name == "Real unlock provider linked" }
        XCTAssertEqual(providerCheck?.passed, false, "Shipped build must report no real unlock provider linked.")
    }
}
