import Foundation
#if canImport(Darwin)
import Darwin

func systemString(_ key: String) -> String? {
    var count = 0
    guard sysctlbyname(key, nil, &count, nil, 0) == 0, count > 1 else { return nil }
    var bytes = [CChar](repeating: 0, count: count)
    guard sysctlbyname(key, &bytes, &count, nil, 0) == 0,
          count > 1, count <= bytes.count, bytes[count - 1] == 0 else { return nil }
    return String(bytes: bytes.prefix(count - 1).map { UInt8(bitPattern: $0) }, encoding: .utf8)
}
#endif

/// Identifies the physical device using only public, documented APIs. No
/// private frameworks, no entitlement-gated calls — the same class of
/// identification any App Store app can legally perform.
public struct DeviceIdentity: Equatable, Sendable {
    /// Raw machine identifier, e.g. "iPhone13,4" for iPhone 12 Pro Max.
    /// On the Simulator this is the *simulated* model identifier (read from
    /// `SIMULATOR_MODEL_IDENTIFIER`), not the host Mac's own identifier.
    public let machineIdentifier: String

    /// SoC family as derived from the machine identifier table below.
    public let socFamily: SoCFamily

    /// True if this identity was derived from `SIMULATOR_MODEL_IDENTIFIER`
    /// rather than a real device's `hw.machine`. Diagnostics and the app UI
    /// should surface this, since compatibility data means something
    /// different on a simulated device.
    public let isSimulated: Bool

    public enum SoCFamily: String, Sendable, CaseIterable {
        case a12
        case a13
        case a14
        case a15
        case a16
        case a17Pro
        case a18
        case a18Pro
        case unknown
    }

    public init(machineIdentifier: String, isSimulated: Bool = false) {
        self.machineIdentifier = machineIdentifier
        self.socFamily = Self.socFamily(forMachineIdentifier: machineIdentifier)
        self.isSimulated = isSimulated
    }

    /// Checks identifier shape only. This does not authenticate the hardware.
    public var hasIPhoneIdentifier: Bool {
        guard machineIdentifier.hasPrefix("iPhone") else { return false }
        let fields = machineIdentifier.dropFirst(6).split(separator: ",", omittingEmptySubsequences: false)
        return fields.count == 2 && fields.allSatisfy {
            !$0.isEmpty && $0.first != "0" && $0.utf8.allSatisfy { (48...57).contains($0) }
        }
    }

    /// Best-known marketing name for a small, explicitly-curated set of
    /// identifiers. Returns `nil` rather than guessing for anything not in
    /// the table — this must never silently fabricate a name.
    public var marketingName: String? {
        Self.marketingNames[machineIdentifier]
    }

    private static let marketingNames: [String: String] = [
        "iPhone13,1": "iPhone 12 mini",
        "iPhone13,2": "iPhone 12",
        "iPhone13,3": "iPhone 12 Pro",
        "iPhone13,4": "iPhone 12 Pro Max"
    ]

    /// Resolves the current device identity.
    ///
    /// - On a real device, reads the public `hw.machine` sysctl (Darwin
    ///   only — see `systemString` below).
    /// - On the iOS Simulator, `hw.machine` reports the *host Mac's*
    ///   architecture (e.g. "arm64"), not an iPhone identifier, so this
    ///   checks `SIMULATOR_MODEL_IDENTIFIER` first, which Xcode sets to the
    ///   identifier of the device being simulated.
    /// - On a non-Darwin host (e.g. Linux, for `swift test` in CI), there is
    ///   no `hw.machine` to read at all; this returns a clearly-labeled
    ///   "unknown-non-darwin-host" identifier rather than failing to build.
    ///
    /// `environment` is injectable so tests can simulate the Simulator
    /// environment-variable path deterministically without an actual
    /// Simulator.
    public static func current(environment: [String: String] = ProcessInfo.processInfo.environment) -> DeviceIdentity {
        if let simulatorModel = environment["SIMULATOR_MODEL_IDENTIFIER"], !simulatorModel.isEmpty {
            return DeviceIdentity(machineIdentifier: simulatorModel, isSimulated: true)
        }

        #if targetEnvironment(simulator)
        return DeviceIdentity(machineIdentifier: "unknown", isSimulated: true)
        #elseif canImport(Darwin)
        return DeviceIdentity(machineIdentifier: systemString("hw.machine") ?? "unknown")
        #else
        return DeviceIdentity(machineIdentifier: "unknown-non-darwin-host")
        #endif
    }

    /// Explicit, publicly-documented machine-identifier -> SoC table.
    /// Extend this rather than inferring from numeric ranges; Apple's
    /// identifier scheme is not strictly sequential by SoC generation.
    private static let machineToSoC: [String: SoCFamily] = [
        // A12
        "iPhone11,2": .a12, "iPhone11,4": .a12, "iPhone11,6": .a12, "iPhone11,8": .a12,
        // A13
        "iPhone12,1": .a13, "iPhone12,3": .a13, "iPhone12,5": .a13,

        "iPhone12,8": .a13,

        // A14 — iPhone 12 family, including iPhone13,4 (iPhone 12 Pro Max),
        // the target device for this project.
        "iPhone13,1": .a14, // iPhone 12 mini
        "iPhone13,2": .a14, // iPhone 12
        "iPhone13,3": .a14, // iPhone 12 Pro
        "iPhone13,4": .a14, // iPhone 12 Pro Max

        // A15
        "iPhone14,2": .a15, "iPhone14,3": .a15, "iPhone14,4": .a15, "iPhone14,5": .a15,
        "iPhone14,6": .a15, "iPhone14,7": .a15, "iPhone14,8": .a15,

        // A16
        "iPhone15,2": .a16, "iPhone15,3": .a16,

        // A17 Pro
        "iPhone16,1": .a17Pro, "iPhone16,2": .a17Pro,

        // A18 / A18 Pro (iPhone 16 line)
        "iPhone17,1": .a18Pro, "iPhone17,2": .a18Pro,
        "iPhone17,3": .a18, "iPhone17,4": .a18
    ]

    private static func socFamily(forMachineIdentifier id: String) -> SoCFamily {
        machineToSoC[id] ?? .unknown
    }
}
