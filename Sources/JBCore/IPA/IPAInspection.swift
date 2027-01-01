import Foundation

/// A missing optional resource is different from one we found but could not interpret.
public enum IPAResource<Value: Sendable>: Sendable {
    case absent
    case unavailable(String)
    case available(Value)
}

/// In-memory metadata only. Only the app summary can be saved to the library.
public struct IPAInspection: Sendable {
    public let app: LibraryApp
    public let icon: IPAResource<Data>
    public let profile: IPAResource<ProvisioningSummary>

    init(archive: IPAArchive) throws {
        let info = try AppInfo.decode(archive.data("Info.plist", limit: 1_048_576))
        app = try info.summary()
        if let name = try info.iconCandidates().first(where: archive.contains) {
            let data = try archive.data(name, limit: 2_097_152)
            icon = Self.hasBoundedPNGHeader(data) ? .available(data) : .unavailable(IPAError.invalidIcon.localizedDescription)
        } else {
            icon = .absent
        }

        let filename = "embedded.mobileprovision"
        if archive.contains(filename) {
            // Keep archive read failures fatal. An unsupported CMS format only
            // affects the profile display and must never appear as "absent".
            let data = try archive.data(filename, limit: 2_097_152)
            do {
                profile = .available(try ProvisioningSummary.parse(data))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                profile = .unavailable(error.localizedDescription)
            }
        } else {
            profile = .absent
        }
    }

    // Only a size preflight. The Apple image decoder must still accept the PNG.
    static func hasBoundedPNGHeader(_ data: Data) -> Bool {
        guard data.count >= 33,
              data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82])
        else { return false }
        func dimension(_ offset: Int) -> UInt32 {
            data.dropFirst(offset).prefix(4).reduce(0) { ($0 << 8) | UInt32($1) }
        }
        return (1...1024).contains(dimension(16)) && (1...1024).contains(dimension(20))
    }
}

/// Decode known fields only. Preserve display versions as strings, including leading zeros.
struct AppInfo: Decodable {
    let CFBundleIdentifier: String
    let CFBundleShortVersionString: String
    let CFBundleVersion: String
    let CFBundleDisplayName: String?
    let CFBundleName: String?
    let CFBundlePackageType: String?
    let MinimumOSVersion: String?
    let CFBundleIconFile: String?
    let CFBundleIconFiles: MetadataList<String>?
    let CFBundleIcons: Icons?

    struct Icons: Decodable {
        let CFBundlePrimaryIcon: Primary?
        struct Primary: Decodable {
            let CFBundleIconFiles: MetadataList<String>?
        }
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= 1_048_576 else { throw IPAError.sizeLimit }
        do {
            return try PropertyListDecoder().decode(Self.self, from: data)
        } catch IPAError.sizeLimit {
            throw IPAError.sizeLimit
        } catch {
            throw IPAError.invalidInfo
        }
    }

    func summary() throws -> LibraryApp {
        guard CFBundlePackageType == nil || CFBundlePackageType == "APPL",
              let name = CFBundleDisplayName ?? CFBundleName else { throw IPAError.invalidInfo }
        do {
            return try LibraryApp(name: name, bundleIdentifier: CFBundleIdentifier,
                                  version: CFBundleShortVersionString, build: CFBundleVersion,
                                  minimumOS: MinimumOSVersion)
        } catch {
            throw IPAError.invalidInfo
        }
    }

    func iconCandidates() throws -> [String] {
        let primary = CFBundleIcons?.CFBundlePrimaryIcon?.CFBundleIconFiles?.values ?? []
        let legacy = CFBundleIconFiles?.values ?? []
        guard primary.count + legacy.count <= 64 else { throw IPAError.sizeLimit }
        var names = Array(primary.reversed())
        names.append(contentsOf: legacy.reversed())
        if let CFBundleIconFile { names.append(CFBundleIconFile) }
        var candidates = [String]()
        for name in names {
            guard (1...255).contains(name.utf8.count), name != ".", name != "..",
                  !name.utf8.contains(where: { [47, 58, 92].contains($0) }),
                  name.rangeOfCharacter(from: .controlCharacters) == nil else { throw IPAError.unsafeEntry }
            let explicit = name.lowercased().hasSuffix(".png")
            let stem = explicit ? String(name.dropLast(4)) : name
            if explicit { candidates.append(name) }
            candidates += ["@3x", "@2x", ""].flatMap { scale in
                [stem + scale + "~iphone.png", stem + scale + ".png"]
            }
        }
        return candidates
    }
}

/// Binary plists can reference one object many times. Limit the number of
/// items before decoding them, even when the encoded file itself is small.
struct MetadataList<Element: Decodable>: Decodable {
    let values: [Element]

    init(from decoder: Decoder) throws {
        var list = try decoder.unkeyedContainer()
        let limit = Element.self == Data.self ? 32 : 64
        guard (list.count ?? 0) <= limit else { throw IPAError.sizeLimit }
        var result: [Element] = []
        while !list.isAtEnd {
            guard result.count < limit else { throw IPAError.sizeLimit }
            let item = try list.decode(Element.self)
            if let data = item as? Data, data.count > 65_536 { throw IPAError.sizeLimit }
            if let text = item as? String, text.utf8.count > 512 { throw IPAError.sizeLimit }
            result.append(item)
        }
        values = result
    }
}
