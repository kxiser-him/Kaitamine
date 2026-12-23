import Foundation

/// A parsed iOS build, e.g. "27.1 (build 23A5301b)".
public struct FirmwareVersion: Equatable, Comparable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let buildNumber: String?

    public init(major: Int, minor: Int, patch: Int = 0, buildNumber: String? = nil) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.buildNumber = buildNumber
    }

    /// Parses strings like "27.1.1" or "27.0". Unlike the previous
    /// implementation, this rejects the whole string if ANY dot-separated
    /// component fails to parse as an integer, rather than silently
    /// dropping bad components. (The old version parsed "27.abc.1" as
    /// 27.1.0 instead of failing — a real parsing bug, not just a style
    /// issue, since it could misreport a version.)
    public init?(versionString: String) {
        let rawParts = versionString.split(separator: ".", omittingEmptySubsequences: false)
        guard rawParts.count >= 2, rawParts.count <= 3 else { return nil }

        var parsed: [Int] = []
        for part in rawParts {
            guard part.utf8.allSatisfy({ (48...57).contains($0) }), let value = Int(part) else { return nil }
            parsed.append(value)
        }

        self.major = parsed[0]
        self.minor = parsed[1]
        self.patch = parsed.count > 2 ? parsed[2] : 0
        self.buildNumber = nil
    }

    public static func < (lhs: FirmwareVersion, rhs: FirmwareVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        // Stable identity tie-break only. Build labels do not establish chronology.
        switch (lhs.buildNumber, rhs.buildNumber) {
        case (nil, .some): return true
        case let (.some(a), .some(b)): return a < b
        default: return false
        }
    }

    public var displayString: String {
        var s = "\(major).\(minor)"
        if patch != 0 { s += ".\(patch)" }
        if let build = buildNumber { s += " (\(build))" }
        return s
    }

    /// Resolves the OS version of the host actually running this code,
    /// using `ProcessInfo.processInfo.operatingSystemVersion` (public,
    /// cross-platform Foundation API — on a real iPhone this returns the
    /// installed iOS version; on a Mac during `swift test` it returns the
    /// macOS version, which is expected and fine for unit testing).
    ///
    /// This replaces the previous behavior of hardcoding `FirmwareVersion(
    /// major: 27, minor: 0)` in the app layer regardless of what was
    /// actually installed, which the engineering review correctly flagged:
    /// it meant the UI could show "27.0" on a device running 27.3, or on a
    /// device running iOS 16, with no way to tell the difference.
    public static func current() -> FirmwareVersion {
        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        return FirmwareVersion(
            major: osVersion.majorVersion,
            minor: osVersion.minorVersion,
            patch: osVersion.patchVersion,
            buildNumber: readBuildNumberViaSysctl()
        )
    }

    /// A Simulator shares the host kernel. Its build is not the simulated iOS build.
    private static func readBuildNumberViaSysctl() -> String? {
        #if canImport(Darwin) && !targetEnvironment(simulator)
        return systemString("kern.osversion")
        #else
        return nil
        #endif
    }
}

/// What this project currently knows, publicly, about whether a given
/// (device, firmware) pair has a working unlock path. This matrix contains
/// NO exploit information — only "is there a known public jailbreak for
/// this combination," which is the same kind of fact tracked on community
/// compatibility wikis.
public enum UnlockAvailability: String, Sendable {
    /// A public, disclosed jailbreak is known to exist for this exact
    /// (device, firmware) combination.
    case publiclyAvailable
    /// No confirming record exists in this project.
    case notPubliclyKnown
    /// This firmware version is known to be patched against previously
    /// disclosed primitives (e.g. Apple fixed the relevant CVE).
    case knownPatched
}

/// Distinguishes data this project can actually back with a citable public
/// source from data that is simply "we have no information, so we default
/// to the safe assumption." These are easy to conflate if a single
/// `availability` enum is the only signal — a reader could assume
/// `.notPubliclyKnown` means "we checked and confirmed nothing exists" when
/// it may just mean "no one has entered data for this combination yet."
/// This type makes that distinction explicit and mandatory to read.
public enum VerificationStatus: Sendable, Equatable {
    /// Backed by a specific, citable public source (a disclosure writeup, a
    /// vendor release note, etc.). `source` should be a URL or precise
    /// citation, not a vague description.
    case verified(source: String)
    /// No independent confirmation exists either way; this is the matrix's
    /// default/fallback judgment, not a researched conclusion.
    case unverifiedDefault
}

public struct CompatibilityResult: Sendable {
    public let device: DeviceIdentity
    public let firmware: FirmwareVersion
    public let availability: UnlockAvailability
    public let verification: VerificationStatus
    public let notes: String

    public var summary: String {
        guard case .verified = verification else { return "No confirmed support" }
        switch availability {
        case .notPubliclyKnown: return "No confirmed support"
        case .knownPatched: return "Reported patched"
        case .publiclyAvailable: return "Public report on file"
        }
    }
}

/// Scope describes research interest only. No build has verified support.
public enum CompatibilityMatrix {
    public static func tracks(_ firmware: FirmwareVersion) -> Bool {
        firmware.major == 27 && (0...3).contains(firmware.minor) && firmware.patch >= 0
    }

    public static func targets(_ device: DeviceIdentity) -> Bool {
        device.machineIdentifier == "iPhone13,4"
    }

    public static func evaluate(device: DeviceIdentity, firmware: FirmwareVersion) -> CompatibilityResult {
        let notes: String
        if device.isSimulated {
            notes = "Simulator results cannot verify physical device compatibility."
        } else if !targets(device) {
            notes = "Outside the research target of iPhone 12 Pro Max (A14)."
        } else if !tracks(firmware) {
            notes = "Outside the tracked iOS 27.0–27.3 range."
        } else {
            notes = "This model and version are in scope. The project has no verified jailbreak for this build."
        }
        return CompatibilityResult(device: device, firmware: firmware, availability: .notPubliclyKnown,
                                   verification: .unverifiedDefault, notes: notes)
    }
}
