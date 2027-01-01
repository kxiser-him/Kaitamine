import Foundation
#if canImport(Security)
import Security
#endif

/// Unauthenticated claims from embedded.mobileprovision. A profile's entitlement
/// keys describe its permissions, not the entitlements of the executable.
public struct ProvisioningSummary: Sendable, Equatable {
    public let name: String?
    public let teamIdentifier: String?
    public let expirationDate: Date?
    public let entitlementKeys: [String]
    public let certificates: [CertificateSummary]

    public static func parse(_ data: Data) throws -> ProvisioningSummary {
        guard data.count <= 2 * 1024 * 1024 else { throw ProfileError.limit }
        let payload = try CMS.payload(data)
        let profile: Profile
        do {
            profile = try PropertyListDecoder().decode(Profile.self, from: payload)
        } catch IPAError.sizeLimit {
            throw ProfileError.limit
        } catch {
            throw ProfileError.invalid
        }
        let keys = profile.Entitlements?.names ?? []
        let certificates = profile.DeveloperCertificates?.values ?? []
        guard certificates.count <= 32, keys.count <= 256 else { throw ProfileError.limit }
        let team = profile.TeamIdentifier?.values.first
        guard profile.Name != nil || team != nil || profile.ExpirationDate != nil ||
                !keys.isEmpty || !certificates.isEmpty,
              profile.ExpirationDate.map({ $0 >= Date.distantPast && $0 <= Date.distantFuture }) ?? true,
              (keys + [profile.Name, team].compactMap { $0 }).allSatisfy(validLabel)
        else { throw ProfileError.invalid }
        return ProvisioningSummary(name: profile.Name, teamIdentifier: team, expirationDate: profile.ExpirationDate,
                                   entitlementKeys: keys.sorted(), certificates: try certificates.map(CertificateSummary.read))
    }

    fileprivate static func validLabel(_ text: String) -> Bool {
        text.utf8.count <= 512 && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
    }

    // Decode only the fields we display. In particular, never collect device IDs.
    private struct Profile: Decodable {
        let Name: String?
        let TeamIdentifier: MetadataList<String>?
        let ExpirationDate: Date?
        let Entitlements: Keys?
        let DeveloperCertificates: MetadataList<Data>?
    }

    private struct Keys: Decodable {
        struct Key: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init?(intValue: Int) { return nil }
            init(stringValue: String) { self.stringValue = stringValue }
        }

        let names: [String]

        init(from decoder: Decoder) throws {
            names = try decoder.container(keyedBy: Key.self).allKeys.map(\.stringValue)
        }
    }
}

/// A developer certificate listed by the profile, not proof of who signed the IPA.
public struct CertificateSummary: Sendable, Equatable {
    public let subject: String?
    public let expirationDate: Date?
    public let sha256: String

    fileprivate static func read(_ data: Data) throws -> CertificateSummary {
        guard data.count <= 64 * 1024 else { throw ProfileError.limit }
        var der = TLV(data)
        var cert = try der.take(0x30)
        var tbs = try cert.take(0x30)
        _ = try cert.take(0x30) // signature algorithm
        _ = try cert.take(0x03) // signature bits
        guard der.empty, cert.empty else { throw ProfileError.invalid }
        if tbs.next == 0xa0 { _ = try tbs.take(0xa0) } // explicit version
        _ = try tbs.take(0x02) // serial
        _ = try tbs.take(0x30) // algorithm
        _ = try tbs.take(0x30) // issuer
        var validity = try tbs.take(0x30)
        _ = try tbs.take(0x30) // subject
        _ = try tbs.take(0x30) // public key
        _ = try validity.time()
        let expiry = try validity.time()
        guard validity.empty else { throw ProfileError.invalid }
        #if canImport(Security)
        guard let certificate = SecCertificateCreateWithData(nil, data as CFData) else { throw ProfileError.invalid }
        let label = SecCertificateCopySubjectSummary(certificate) as String?
        let subject = label.flatMap { ProvisioningSummary.validLabel($0) ? $0 : nil }
        #else
        let subject: String? = nil
        #endif
        return CertificateSummary(subject: subject, expirationDate: expiry, sha256: try PackageIntegrity.sha256(data))
    }
}

private enum ProfileError: LocalizedError {
    case invalid, limit

    var errorDescription: String? {
        switch self {
        case .invalid: return "The embedded provisioning profile is malformed or unsupported."
        case .limit: return "The embedded provisioning profile exceeds the inspection limits."
        }
    }
}

private enum CMS {
    // RFC 5652 ContentInfo -> SignedData -> EncapsulatedContentInfo. Never
    // search for plist markers in certificates, signatures or trailing bytes.
    static func payload(_ data: Data) throws -> Data {
        var file = TLV(data)
        var content = try file.take(0x30)
        let pkcs7: [UInt8] = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x07]
        guard try content.take(0x06).bytes.elementsEqual(pkcs7 + [2]) else { throw ProfileError.invalid }
        var explicit = try content.take(0xa0)
        var signed = try explicit.take(0x30)
        _ = try signed.take(0x02) // version
        _ = try signed.take(0x31) // digest algorithms
        var info = try signed.take(0x30)
        guard try info.take(0x06).bytes.elementsEqual(pkcs7 + [1]) else { throw ProfileError.invalid }
        var octets = try info.take(0xa0)
        if signed.next == 0xa0 { _ = try signed.take(0xa0) } // certificates
        if signed.next == 0xa1 { _ = try signed.take(0xa1) } // revocations
        _ = try signed.take(0x31) // signer infos (opaque)
        guard file.empty, content.empty, explicit.empty, signed.empty, info.empty else { throw ProfileError.invalid }

        var payload = Data()
        if octets.next == 0x24 {
            var chunks = try octets.take(0x24)
            var count = 0
            while !chunks.empty {
                count += 1
                guard count <= 4096 else { throw ProfileError.limit }
                payload.append(contentsOf: try chunks.take(0x04).bytes)
            }
        } else {
            payload = Data(try octets.take(0x04).bytes)
        }
        guard octets.empty, !payload.isEmpty else { throw ProfileError.invalid }
        return payload
    }
}

/// A single bounded ASN.1 tag/length/value cursor. CMS can use BER indefinite
/// lengths on constructed nodes. Only descend to find their end markers.
private struct TLV {
    private(set) var bytes: ArraySlice<UInt8>
    var next: UInt8? { bytes.first }
    var empty: Bool { bytes.isEmpty }

    init(_ data: Data) { bytes = Array(data)[...] }
    private init(_ slice: ArraySlice<UInt8>) { bytes = slice }

    mutating func take(_ tag: UInt8, depth: Int = 0) throws -> TLV {
        guard depth < 12, bytes.popFirst() == tag, let first = bytes.popFirst() else { throw ProfileError.invalid }
        if first == 0x80 {
            guard tag & 0x20 != 0 else { throw ProfileError.invalid }
            let start = bytes
            while let child = next, child != 0 {
                _ = try take(child, depth: depth + 1)
            }
            let end = bytes.startIndex
            guard bytes.popFirst() == 0, bytes.popFirst() == 0 else { throw ProfileError.invalid }
            return TLV(start[..<end])
        }
        var size = Int(first)
        if first > 0x80 {
            let width = Int(first & 0x7f)
            guard width <= 4, width <= bytes.count else { throw ProfileError.invalid }
            size = bytes.prefix(width).reduce(0) { $0 * 256 + Int($1) }
            bytes.removeFirst(width)
        }
        guard size <= bytes.count else { throw ProfileError.invalid }
        let slice = bytes.prefix(size)
        bytes.removeFirst(size)
        return TLV(slice)
    }

    mutating func time() throws -> Date {
        guard let tag = next, tag == 0x17 || tag == 0x18 else { throw ProfileError.invalid }
        let field = try take(tag).bytes
        guard field.count == (tag == 0x17 ? 13 : 15), field.last == 90,
              field.dropLast().allSatisfy({ (48...57).contains($0) }) else { throw ProfileError.invalid }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = tag == 0x17 ? "yyMMddHHmmss'Z'" : "yyyyMMddHHmmss'Z'"
        // RFC 5280 maps two-digit years into 1950...2049.
        format.twoDigitStartDate = Date(timeIntervalSince1970: -631_152_000)
        guard let date = format.date(from: String(decoding: field, as: UTF8.self)) else { throw ProfileError.invalid }
        return date
    }
}
