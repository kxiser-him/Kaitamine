import Foundation

/// A single diagnostic check result. Checks here are strictly read-only and
/// use only public APIs — they report facts about the running environment,
/// they do not attempt to change it.
public struct DiagnosticResult: Sendable, Identifiable {
    public var id: String { name }
    public let name: String
    public let passed: Bool
    public let detail: String
}

public enum DiagnosticsEngine {
    /// Runs all available read-only diagnostics and returns their results.
    /// None of these checks require, assume, or report an unlocked device.
    public static func runAll(device: DeviceIdentity, firmware: FirmwareVersion) -> [DiagnosticResult] {
        [
            checkDeviceSupported(device: device),
            checkSimulatedDevice(device: device),
            checkFirmwareInCuratedRange(firmware: firmware),
            checkUnlockProviderPresence(),
            checkSandboxState()
        ]
    }

    /// Flags Simulator-derived identities explicitly. A simulated
    /// `iPhone13,4` identity is NOT evidence about any real device's
    /// compatibility — it only reflects what Xcode's Simulator is
    /// pretending to be, which matters for every other diagnostic reading
    /// this function returns alongside it.
    private static func checkSimulatedDevice(device: DeviceIdentity) -> DiagnosticResult {
        let recognized = !device.isSimulated && device.hasIPhoneIdentifier
        return DiagnosticResult(
            name: "Non-simulator iPhone identity",
            passed: recognized,
            detail: device.isSimulated ? "Simulator identity." :
                (recognized ? "Reported iPhone identifier. Hardware authenticity is unverified." : "No iPhone identity detected.")
        )
    }

    private static func checkDeviceSupported(device: DeviceIdentity) -> DiagnosticResult {
        DiagnosticResult(
            name: "Target model",
            passed: !device.isSimulated && CompatibilityMatrix.targets(device),
            detail: device.isSimulated ? "A simulated model cannot confirm a hardware match." :
                "Research covers iPhone 12 Pro Max (iPhone13,4) only."
        )
    }

    private static func checkFirmwareInCuratedRange(firmware: FirmwareVersion) -> DiagnosticResult {
        let inRange = CompatibilityMatrix.tracks(firmware)
        return DiagnosticResult(
            name: "Firmware within iOS 27.0–27.3 curated range",
            passed: inRange,
            detail: inRange
                ? "iOS \(firmware.displayString) is within the 27.0–27.3 range this project tracks."
                : "iOS \(firmware.displayString) is outside the 27.0–27.3 range this project currently tracks."
        )
    }

    /// Reports whether a real (non-stub) unlock provider has been linked in.
    /// This will be `false` in every build of this project as published,
    /// by design.
    private static func checkUnlockProviderPresence(provider: UnlockProviding = UnavailableUnlockProvider()) -> DiagnosticResult {
        let isRealProvider = !(provider is UnavailableUnlockProvider)
        return DiagnosticResult(
            name: "Real unlock provider linked",
            passed: isRealProvider,
            detail: isRealProvider
                ? "A non-stub UnlockProviding implementation (\(provider.providerName)) is linked."
                : "No unlock provider is available in this build. Unlock-dependent features are unavailable."
        )
    }

    /// Path format only. This cannot verify sandbox enforcement.
    private static func checkSandboxState() -> DiagnosticResult {
        let home = NSHomeDirectory()
        let looksContainerized = home.contains("/Containers/Data/Application/") || home.contains("/var/mobile/Containers/")
        return DiagnosticResult(
            name: "Process container path (informational only)",
            passed: true,
            detail: looksContainerized
                ? "Home path resembles a standard app container. This is expected and is not itself evidence of a jailbroken or non-jailbroken state."
                : "Home directory does not match the standard device container path format; likely running in a simulator or non-iOS host during development."
        )
    }
}

/// All sections of a status refresh refer to the same observations.
public struct StatusSnapshot: Identifiable, Sendable {
    public let id = UUID()
    public let timestamp: Date
    public let compatibility: CompatibilityResult
    public let checks: [DiagnosticResult]

    public init(device: DeviceIdentity = .current(), firmware: FirmwareVersion = .current(), timestamp: Date = Date()) {
        self.timestamp = timestamp
        compatibility = CompatibilityMatrix.evaluate(device: device, firmware: firmware)
        checks = DiagnosticsEngine.runAll(device: device, firmware: firmware)
    }

    public var attentionCount: Int { checks.filter { !$0.passed }.count }
}

/// Session-only snapshots. No home paths or package contents are recorded.
public struct DiagnosticHistory: Sendable {
    public private(set) var entries: [StatusSnapshot] = []

    public init() {}

    public mutating func record(_ snapshot: StatusSnapshot) {
        entries.insert(snapshot, at: 0)
        if entries.count > 20 { entries.removeLast() }
    }
}
