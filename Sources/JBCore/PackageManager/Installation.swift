import Foundation

public enum InstallationCapability: Equatable, Sendable {
    case available
    case unavailable(reason: String)

    public var isAvailable: Bool { self == .available }
}

/// Inventory is independent of plan state. Saving a plan cannot create an installed record.
public enum InstallationState: Equatable, Sendable {
    case unknown
    case absent
    case installed(version: String)
}

public enum InstallationError: LocalizedError, Equatable, Sendable {
    case unavailable(reason: String)

    public var errorDescription: String? {
        switch self {
        case .unavailable(let reason): return reason
        }
    }
}

public protocol PackageInstalling: Sendable {
    var capability: InstallationCapability { get }
    func state(of identifier: String) -> InstallationState
    func install(_ plan: PackagePlan) async throws
}

public struct UnavailableInstaller: PackageInstalling {
    private let reason = "This build can inspect and save plans only. No package installer or installed inventory is available."

    public init() {}
    public var capability: InstallationCapability { .unavailable(reason: reason) }
    public func state(of identifier: String) -> InstallationState { .unknown }
    public func install(_ plan: PackagePlan) async throws {
        throw InstallationError.unavailable(reason: reason)
    }
}
