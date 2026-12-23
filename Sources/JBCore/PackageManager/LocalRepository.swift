import Foundation

public protocol PackageRepository {
    func load() throws -> RepositoryIndex
}

public enum RepositoryError: Error, Equatable, LocalizedError {
    case tooLarge
    case invalidSource
    case duplicate(String)
    case invalidManifest(String)
    case malformedJSON
    case invalidVersion(String)
    case invalidRequirement(String)
    case invalidFile
    case unknownField

    public var errorDescription: String? {
        switch self {
        case .tooLarge: return "Choose an index up to 1 MiB with at most 2,048 packages and 256 links per package."
        case .invalidSource: return "Provide a repository name and an HTTPS address without credentials, a query or a fragment."
        case .duplicate(let id): return "Multiple entries for \(id). Keep one version per identifier."
        case .invalidManifest(let id):
            let shown = RepositoryIndex.validID(id) ? id : "a package"
            return "Invalid metadata for \(shown). Check identifiers, links, fields, sizes and SHA-256."
        case .malformedJSON: return "Expected a JSON index with sourceURL, label and packages. Each package needs identifier, name, version, architecture, depends and conflicts."
        case .invalidVersion(let id): return "Invalid version for \(id). Use one to three decimal components and at least two for minimumIOS."
        case .invalidRequirement(let id): return "Check \(id)’s dependency rules. Use a declared dependency and a comparison such as >=1.2."
        case .unknownField: return "Unexpected index or package field. Check field names and capitalization against ExampleIndex.json."
        case .invalidFile: return "Choose a regular local file."
        }
    }
}

public struct LocalRepository: PackageRepository, Sendable {
    static let byteLimit = 1_048_576
    private let data: Data

    public init(data: Data) { self.data = data }

    /// Call from a background context while the document picker grant is active.
    public init(file: URL) throws {
        data = try Self.read(file: file, limit: Self.byteLimit)
    }

    static func read(file: URL, limit: Int) throws -> Data {
        var bytes = Data()
        do {
            try LocalFileReader.stream(file, checkSize: { size in
                guard size <= limit else { throw RepositoryError.tooLarge }
            }) { chunk in
                bytes.append(contentsOf: chunk)
            }
        } catch LocalFileReader.Failure.notRegular {
            throw RepositoryError.invalidFile
        }
        return bytes
    }

    public func load() throws -> RepositoryIndex {
        try Task.checkCancellation()
        guard data.count <= Self.byteLimit else { throw RepositoryError.tooLarge }
        do {
            return try JSONDecoder().decode(RepositoryIndex.self, from: data).validated()
        } catch is DecodingError {
            throw RepositoryError.malformedJSON
        }
    }
}

extension RepositoryIndex {
    /// Called at both import and planning boundaries, including alternate repositories.
    func validated() throws -> Self {
        guard packages.count <= Self.packageLimit else { throw RepositoryError.tooLarge }
        guard sourceURL.scheme?.lowercased() == "https",
              sourceURL.absoluteString.utf8.count <= 2048,
              let host = sourceURL.host, !host.isEmpty, host.utf8.count <= 253,
              host.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              sourceURL.port.map({ (1...65535).contains($0) }) ?? true,
              sourceURL.query == nil, sourceURL.fragment == nil,
              sourceURL.user == nil, sourceURL.password == nil,
              Self.validLabel(label) else { throw RepositoryError.invalidSource }

        var seen = Set<String>()
        for item in packages {
            try Task.checkCancellation()
            let id = item.identifier
            guard Self.validID(id) else { throw RepositoryError.invalidManifest(id) }
            guard seen.insert(id).inserted else { throw RepositoryError.duplicate(id) }
            guard item.depends.count + item.conflicts.count <= 256 else { throw RepositoryError.tooLarge }
            let dependencies = Set(item.depends)
            guard dependencies.count == item.depends.count,
                  Set(item.conflicts).count == item.conflicts.count,
                  dependencies.isDisjoint(with: item.conflicts),
                  item.depends.allSatisfy(Self.validID), item.conflicts.allSatisfy(Self.validID),
                  !item.conflicts.contains(id), Self.validLabel(item.name), Self.validID(item.architecture),
                  item.maintainer.map(Self.validLabel) ?? true,
                  item.description.map(Self.validDescription) ?? true,
                  (item.downloadSize ?? 0) >= 0, (item.installedSize ?? 0) >= 0,
                  item.sha256.map({ $0.utf8.count == 64 && $0.allSatisfy { $0.isASCII && $0.isHexDigit } }) ?? true
            else { throw RepositoryError.invalidManifest(id) }
            guard PackageVersion(item.version) != nil,
                  item.minimumIOS.map({ $0.utf8.count <= 32 && (FirmwareVersion(versionString: $0)?.major ?? 0) > 0 }) ?? true
            else { throw RepositoryError.invalidVersion(id) }
            for (key, value) in item.requirements ?? [:] {
                guard dependencies.contains(key), VersionRequirement(value) != nil
                else { throw RepositoryError.invalidRequirement(id) }
            }
        }
        return self
    }

    private static func validDescription(_ text: String) -> Bool {
        let disallowed = CharacterSet.controlCharacters.subtracting(CharacterSet(charactersIn: "\n\t\r"))
        return text.utf8.count <= 4096 && text.rangeOfCharacter(from: disallowed) == nil
    }

    private static func validLabel(_ text: String) -> Bool {
        (1...256).contains(text.utf8.count) &&
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            text.rangeOfCharacter(from: .controlCharacters) == nil
    }

    fileprivate static func validID(_ id: String) -> Bool {
        guard id.utf8.count <= 128, let first = id.first, first.isLetter || first.isNumber else { return false }
        return id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ".+-".contains($0)) }
    }
}

/// A plan is immutable. Validation must succeed for every selected package.
public struct PackagePlan: Sendable {
    public let ordered: [PackageManifest]
    public let requested: [String]
    public let source: URL
    public let label: String
    public var installationAvailable: Bool { UnavailableInstaller().capability.isAvailable }

    public init(requesting ids: [String], repository: any PackageRepository, firmware: FirmwareVersion? = nil) throws {
        try self.init(requesting: ids, index: repository.load(), firmware: firmware)
    }

    public init(requesting ids: [String], index: RepositoryIndex, firmware: FirmwareVersion? = nil) throws {
        guard !ids.isEmpty else { throw DependencyResolutionError.emptyRequest }
        let validated = try index.validated()
        let packages = try DependencyResolver.resolveInstallOrder(requesting: ids, available: validated.packages)
        for item in packages {
            guard ["iphoneos-arm64", "all"].contains(item.architecture) else {
                throw DependencyResolutionError.unsupportedArchitecture(item.identifier, item.architecture)
            }
            if let text = item.minimumIOS, let minimum = FirmwareVersion(versionString: text) {
                guard let firmware, firmware >= minimum else {
                    throw DependencyResolutionError.minimumIOS(item.identifier, text)
                }
            }
        }
        var seen = Set<String>()
        requested = ids.filter { seen.insert($0).inserted }
        source = index.sourceURL
        label = index.label
        ordered = packages
    }
}
