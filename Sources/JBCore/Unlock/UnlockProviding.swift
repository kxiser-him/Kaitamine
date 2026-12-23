import Foundation

/// Represents the outcome of attempting to establish an unlocked
/// (jailbroken) execution environment.
public enum UnlockState: Sendable, Equatable {
    case locked
    case unlocked(capabilities: UnlockCapabilities)
}

/// Capabilities an unlock implementation claims to provide. This struct is
/// data-only; nothing in JBCore infers these from heuristics, and nothing
/// sets `codeSigningBypassed = true` without a real provider doing real work.
public struct UnlockCapabilities: Sendable, Equatable {
    public var codeSigningBypassed: Bool
    public var rootFilesystemWritable: Bool
    public var tweakInjectionAvailable: Bool

    public init(codeSigningBypassed: Bool = false, rootFilesystemWritable: Bool = false, tweakInjectionAvailable: Bool = false) {
        self.codeSigningBypassed = codeSigningBypassed
        self.rootFilesystemWritable = rootFilesystemWritable
        self.tweakInjectionAvailable = tweakInjectionAvailable
    }
}

public enum UnlockError: Error, Sendable {
    /// Thrown by any provider that has no real exploit implementation.
    /// This is the only kind of "unlock" this project ships with.
    case unlockUnavailable(reason: String)
}

/// The seam between "everything this project actually implements" and "the
/// one thing it deliberately does not": establishing a jailbroken state.
///
/// A real implementation of this protocol requires an independently
/// disclosed, responsibly-sourced primitive for the target iOS version —
/// something this project does not produce. See `Docs/SCOPE.md`.
///
/// Anyone wiring in a real provider should implement this protocol in a
/// SEPARATE module/target that this package depends on, not by editing
/// `UnavailableUnlockProvider` in place — that keeps the "no exploit code
/// lives in this repository" property auditable at the file-list level.
public protocol UnlockProviding: Sendable {
    /// Human-readable name of this provider, shown in diagnostics.
    var providerName: String { get }

    /// Attempts to transition into an unlocked state. The stub
    /// implementation always throws; a real one would perform (and be
    /// responsible for the legality/ethics of) the actual exploit chain.
    func attemptUnlock(device: DeviceIdentity, firmware: FirmwareVersion) async throws -> UnlockState
}

/// The only `UnlockProviding` implementation shipped by this project.
/// Always fails, explicitly and loudly, rather than silently reporting a
/// locked device as unlocked or fabricating partial capabilities.
public struct UnavailableUnlockProvider: UnlockProviding {
    public var providerName: String { "UnavailableUnlockProvider (no exploit implementation present)" }

    public init() {}

    public func attemptUnlock(device: DeviceIdentity, firmware: FirmwareVersion) async throws -> UnlockState {
        throw UnlockError.unlockUnavailable(
            reason: """
            No unlock primitive is implemented for \(device.machineIdentifier) \
            on iOS \(firmware.displayString). This project does not contain \
            exploit code; see Docs/SCOPE.md for why, and UnlockProviding for \
            the interface a real implementation would need to satisfy.
            """
        )
    }
}
