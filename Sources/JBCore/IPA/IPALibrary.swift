import Foundation

public enum IPALibraryError: LocalizedError, Equatable {
    case invalidMetadata
    case invalidSnapshot
    case capacity
    case permissionDenied
    case storageFull

    public var errorDescription: String? {
        switch self {
        case .invalidMetadata: return "Check the app name, bundle identifier, version, build and minimum iOS."
        case .invalidSnapshot: return "The library is damaged or incompatible. Clear it to start over."
        case .capacity: return "The library is limited to 512 apps and 1 MiB. Remove a saved entry before adding more."
        case .permissionDenied: return "Access to the local app library was denied. Check storage access and retry."
        case .storageFull: return "There is not enough space to save the app library. Free some storage and retry."
        }
    }
}

// Refuse unexpected fields rather than dropping them on the next edit.
private struct LibraryKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }

    static func fields<Key: CodingKey>(_ type: Key.Type, from decoder: Decoder) throws -> KeyedDecodingContainer<Key> {
        let keys = try decoder.container(keyedBy: LibraryKey.self).allKeys
        guard keys.allSatisfy({ Key(stringValue: $0.stringValue) != nil }) else {
            throw IPALibraryError.invalidSnapshot
        }
        return try decoder.container(keyedBy: type)
    }
}

/// A user-saved description, without the archive, file URL, icon or provisioning data.
public struct LibraryApp: Codable, Sendable, Equatable, Identifiable {
    public let name: String
    public let bundleIdentifier: String
    public let version: String
    public let build: String
    public let minimumOS: String?
    public let addedAt: Date
    public var id: String { bundleIdentifier }

    public init(name: String, bundleIdentifier: String, version: String, build: String,
                minimumOS: String? = nil, addedAt: Date = Date()) throws {
        guard Self.label(name, max: 256), Self.label(version, max: 64), Self.label(build, max: 64),
              (1...255).contains(bundleIdentifier.utf8.count),
              bundleIdentifier.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".-".contains($0)) }),
              bundleIdentifier.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty }),
              minimumOS.map({ $0.utf8.count <= 32 && (FirmwareVersion(versionString: $0)?.major ?? 0) > 0 }) ?? true,
              addedAt >= .distantPast && addedAt <= .distantFuture else { throw IPALibraryError.invalidMetadata }
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.build = build
        self.minimumOS = minimumOS
        self.addedAt = addedAt
    }

    private static func label(_ value: String, max: Int) -> Bool {
        value.utf8.count <= max && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            value.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
    }

    public init(from decoder: Decoder) throws {
        let fields = try LibraryKey.fields(CodingKeys.self, from: decoder)
        try self.init(name: fields.decode(String.self, forKey: .name),
                      bundleIdentifier: fields.decode(String.self, forKey: .bundleIdentifier),
                      version: fields.decode(String.self, forKey: .version),
                      build: fields.decode(String.self, forKey: .build),
                      minimumOS: fields.decodeIfPresent(String.self, forKey: .minimumOS),
                      addedAt: fields.decode(Date.self, forKey: .addedAt))
    }
}

/// One record per case-insensitive bundle identifier. The last app saved appears first.
public actor IPALibrary {
    private static let storageLock = NSLock()
    private static let countLimit = 512
    private static let byteLimit = 1_048_576
    private let file: URL

    public init(file: URL) { self.file = file }

    private struct Snapshot: Codable {
        let schema: Int
        let apps: [LibraryApp]

        init(_ apps: [LibraryApp]) {
            schema = 1
            self.apps = apps
        }

        init(from decoder: Decoder) throws {
            let fields = try LibraryKey.fields(CodingKeys.self, from: decoder)
            schema = try fields.decode(Int.self, forKey: .schema)
            guard schema == 1 else { throw IPALibraryError.invalidSnapshot }
            var entries = try fields.nestedUnkeyedContainer(forKey: .apps)
            var loaded: [LibraryApp] = []
            var seen = Set<String>()
            while !entries.isAtEnd {
                try Task.checkCancellation()
                guard loaded.count < IPALibrary.countLimit else { throw IPALibraryError.capacity }
                let app = try entries.decode(LibraryApp.self)
                guard seen.insert(app.id.lowercased()).inserted else { throw IPALibraryError.invalidSnapshot }
                loaded.append(app)
            }
            apps = loaded
        }
    }

    // Multiple scenes can each hold a different actor for the same file. Keep the
    // entire read-modify-write sequence in one critical section without suspension.
    private func access<T>(_ operation: () throws -> T) throws -> T {
        guard file.isFileURL, ["", "localhost"].contains(file.host?.lowercased() ?? ""),
              !file.path.utf8.contains(0) else { throw RepositoryError.invalidFile }
        do {
            return try Self.storageLock.withLock {
                try Task.checkCancellation()
                return try operation()
            }
        } catch CocoaError.fileReadNoPermission, CocoaError.fileWriteNoPermission, CocoaError.fileWriteVolumeReadOnly {
            throw IPALibraryError.permissionDenied
        } catch CocoaError.fileWriteOutOfSpace {
            throw IPALibraryError.storageFull
        }
    }

    private func read() throws -> [LibraryApp] {
        do {
            let data = try LocalRepository.read(file: file, limit: Self.byteLimit)
            return try JSONDecoder().decode(Snapshot.self, from: data).apps
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return []
        } catch RepositoryError.tooLarge {
            throw IPALibraryError.capacity
        } catch is DecodingError, IPALibraryError.invalidMetadata {
            throw IPALibraryError.invalidSnapshot
        }
    }

    public func load() throws -> [LibraryApp] {
        try access { try read() }
    }

    @discardableResult
    public func save(_ app: LibraryApp) throws -> [LibraryApp] {
        try update(id: app.id, replacement: app)
    }

    @discardableResult
    public func remove(id: String) throws -> [LibraryApp] {
        try update(id: id, replacement: nil)
    }

    private func update(id: String, replacement: LibraryApp?) throws -> [LibraryApp] {
        try access {
            var apps = try read()
            let key = id.lowercased()
            if let index = apps.firstIndex(where: { $0.id.lowercased() == key }) {
                apps.remove(at: index)
            } else if replacement == nil {
                return apps
            }
            if let replacement { apps.insert(replacement, at: 0) }
            guard apps.count <= Self.countLimit else { throw IPALibraryError.capacity }
            let data = try JSONEncoder().encode(Snapshot(apps))
            guard data.count <= Self.byteLimit else { throw IPALibraryError.capacity }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Task.checkCancellation()
            try data.write(to: file, options: .atomic)
            return apps
        }
    }

    /// Explicit recovery also works if the JSON can no longer be decoded.
    public func clear() throws {
        try access {
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
                guard attributes[.type] as? FileAttributeType == .typeRegular else { throw RepositoryError.invalidFile }
                try FileManager.default.removeItem(at: file)
            } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
                return
            }
        }
    }
}
