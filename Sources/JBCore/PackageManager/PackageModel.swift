import Foundation

/// A package manifest entry, modeled on the Debian-control-file style used
/// by Cydia/Sileo/Zebra-compatible repos (APT-style). This is a widely used,
/// openly documented format; nothing here is upstream source, it's an
/// original implementation of the public format spec.
public struct PackageManifest: Codable, Equatable, Sendable {
    fileprivate enum CodingKeys: String, CodingKey {
        case identifier, name, version, architecture, maintainer, depends, conflicts
        case requirements, minimumIOS, description, downloadSize, installedSize, sha256
    }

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
    static let packageLimit = 2048
    private enum CodingKeys: String, CodingKey { case sourceURL, label, packages }

    public let sourceURL: URL
    public let label: String
    public var packages: [PackageManifest]

    public init(sourceURL: URL, label: String, packages: [PackageManifest] = []) {
        self.sourceURL = sourceURL
        self.label = label
        self.packages = packages
    }
}

// Synthesized Codable would silently discard misspelled constraints such as
// "minimumIos". Apply the same strict profile to imported and restored indexes.
extension RepositoryIndex {
    private struct Field: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    private static func checkFields<Key: CodingKey>(_ decoder: Decoder, _ type: Key.Type) throws {
        let names = try decoder.container(keyedBy: Field.self).allKeys
        guard names.allSatisfy({ Key(stringValue: $0.stringValue) != nil }) else {
            throw RepositoryError.unknownField
        }
    }

    public init(from decoder: Decoder) throws {
        try Self.checkFields(decoder, CodingKeys.self)
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        sourceURL = try fields.decode(URL.self, forKey: .sourceURL)
        label = try fields.decode(String.self, forKey: .label)
        var entries = try fields.nestedUnkeyedContainer(forKey: .packages)
        packages = []
        while !entries.isAtEnd {
            try Task.checkCancellation()
            guard packages.count < Self.packageLimit else { throw RepositoryError.tooLarge }
            let entry = try entries.superDecoder()
            try Self.checkFields(entry, PackageManifest.CodingKeys.self)
            packages.append(try PackageManifest(from: entry))
        }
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
