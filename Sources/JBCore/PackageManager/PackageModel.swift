import Foundation

/// A package manifest entry, modeled on the Debian-control-file style used
/// by Cydia/Sileo/Zebra-compatible repos (APT-style). This is a widely used,
/// openly documented format; nothing here is upstream source, it's an
/// original implementation of the public format spec.
public struct PackageManifest: Codable, Equatable, Sendable {
    public let identifier: String       // e.g. "com.example.tweak"
    public let name: String
    public let version: String
    public let architecture: String     // e.g. "iphoneos-arm64"
    public let maintainer: String?
    public let depends: [String]
    public let conflicts: [String]
    /// Optional constraints apply only to identifiers already listed in depends.
    public let requirements: [String: String]?
    public let minimumIOS: String?
    public let description: String?
    public let downloadSize: Int?
    public let installedSize: Int?
    public let sha256: String?

    public init(
        identifier: String,
        name: String,
        version: String,
        architecture: String = "iphoneos-arm64",
        maintainer: String? = nil,
        depends: [String] = [],
        conflicts: [String] = [],
        requirements: [String: String]? = nil,
        minimumIOS: String? = nil,
        description: String? = nil,
        downloadSize: Int? = nil,
        installedSize: Int? = nil,
        sha256: String? = nil
    ) {
        self.identifier = identifier
        self.name = name
        self.version = version
        self.architecture = architecture
        self.maintainer = maintainer
        self.depends = depends
        self.conflicts = conflicts
        self.requirements = requirements
        self.minimumIOS = minimumIOS
        self.description = description
        self.downloadSize = downloadSize
        self.installedSize = installedSize
        self.sha256 = sha256
    }
}

/// A repository index: a named source URL plus the packages it currently
/// advertises. Parsing/serialization only — no network fetch logic is
/// wired to a live URL in this scaffold.
public struct RepositoryIndex: Codable, Equatable, Sendable {
    public let sourceURL: URL
    public let label: String
    public var packages: [PackageManifest]

    public init(sourceURL: URL, label: String, packages: [PackageManifest] = []) {
        self.sourceURL = sourceURL
        self.label = label
        self.packages = packages
    }
}

/// Rootless path layout, matching the publicly documented convention used by
/// modern rootless jailbreaks (payload lives under a prefix rather than
/// overlaying `/`, e.g. Dopamine's documented use of a dedicated prefix).
/// This is a path-layout convention, not code copied from any tool.
public enum RootlessLayout {
    public static let prefix = "/var/jb"

    public static func path(for category: PathCategory) -> String {
        "\(prefix)/\(category.rawValue)"
    }

    public enum PathCategory: String, Sendable {
        case binaries = "usr/bin"
        case libraries = "usr/lib"
        case applications = "Applications"
        case packageDatabase = "var/lib/dpkg"
        case tweaks = "Library/MobileSubstrate/DynamicLibraries"
    }
}
