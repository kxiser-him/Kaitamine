import Foundation
import XCTest
@testable import JBCore

final class ProvisioningSummaryTests: XCTestCase {
    // These unsigned ContentInfo fixtures test structure only. They must
    // never be treated as evidence of trust or of executable entitlements.
    private let oid: [UInt8] = [42, 134, 72, 134, 247, 13, 1, 7]

    private func tlv(_ tag: UInt8, _ bytes: [UInt8], ber: Bool = false) -> [UInt8] {
        if ber { return [tag, 128] + bytes + [0, 0] }
        let count = bytes.count
        if count < 128 { return [tag, UInt8(count)] + bytes }
        if count < 256 { return [tag, 129, UInt8(count)] + bytes }
        return [tag, 130, UInt8(count >> 8), UInt8(count & 255)] + bytes
    }

    private func wrap(_ fields: [String: Any], chunked: Bool = false,
                      contentType: UInt8 = 2, innerType: UInt8 = 1) throws -> Data {
        let data = try PropertyListSerialization.data(fromPropertyList: fields,
                                                     format: chunked ? .binary : .xml, options: 0)
        let body: [UInt8]
        if chunked {
            let first = tlv(4, Array(data.prefix(15)))
            let rest = tlv(4, Array(data.dropFirst(15)))
            body = tlv(0x24, first + rest, ber: true)
        } else {
            body = tlv(4, Array(data))
        }
        let inner = tlv(6, oid + [innerType]) + tlv(0xa0, body, ber: chunked)
        let versionAndDigests: [UInt8] = [2, 1, 1, 0x31, 0]
        let signed = versionAndDigests + tlv(0x30, inner) + [0x31, 0]
        let outer = tlv(6, oid + [contentType]) + tlv(0xa0, tlv(0x30, signed), ber: chunked)
        return Data(tlv(0x30, outer, ber: chunked))
    }

    func testProfileSelectsOnlyDisplayMetadata() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let data = try wrap(["Name": "Sample", "TeamIdentifier": ["TEAM", "Other"], "ExpirationDate": date,
                             "ProvisionedDevices": ["fixture"],
                             "Entitlements": ["keychain-access-groups": ["sample"], "application-identifier": "example"]])
        let result = try ProvisioningSummary.parse(data)
        XCTAssertEqual(result.name, "Sample")
        XCTAssertEqual(result.teamIdentifier, "TEAM")
        XCTAssertEqual(result.expirationDate, date)
        XCTAssertEqual(result.entitlementKeys, ["application-identifier", "keychain-access-groups"])
        XCTAssertTrue(result.certificates.isEmpty)
    }

    func testChunkedBERProfileAndMissingOptionalFields() throws {
        let result = try ProvisioningSummary.parse(wrap(["Name": "Only a name"], chunked: true))
        XCTAssertEqual(result.name, "Only a name")
        XCTAssertNil(result.expirationDate)
        XCTAssertNil(result.teamIdentifier)
        XCTAssertTrue(result.entitlementKeys.isEmpty)
    }

    func testDeveloperCertificateFingerprintAndExpiry() throws {
        // Synthetic self-signed public X.509 test certificate. No key material is required.
        let base64 = """
        MIIBezCCASGgAwIBAgIURiFkE1TiYK18ZoCKvDfHN2W9y0gwCgYIKoZIzj0EAwIwEzERMA8GA1UEAwwIS2FpIFRlc3QwHhcN
        MjYxMjIyMTE0NjIyWhcNMjYxMjI0MTE0NjIyWjATMREwDwYDVQQDDAhLYWkgVGVzdDBZMBMGByqGSM49AgEGCCqGSM49AwEH
        A0IABIjd8vMHeNz3FQ1EXMb2gUQ5guVw6kyOyg8BKv1JesDI9z96z2FNE67H7bM6QYW0xMPZMkP08Wm4hhIPpl6x0aujUzBR
        MB0GA1UdDgQWBBTvgok13MFa2vC1V6FbjzTaVDUBgTAfBgNVHSMEGDAWgBTvgok13MFa2vC1V6FbjzTaVDUBgTAPBgNVHRMB
        Af8EBTADAQH/MAoGCCqGSM49BAMCA0gAMEUCIQCpCsLD6SHRcn7FUm0dEFQeDRmdkEsOSWf6YUkDMgbemAIgVh51KYFZItlS
        P6b4ITr954wgdnZqM7H3vP8cbQRkd7k=
        """
        let certificate = try XCTUnwrap(Data(base64Encoded: base64, options: .ignoreUnknownCharacters))
        let profile = try ProvisioningSummary.parse(wrap(["DeveloperCertificates": [certificate]]))
        let summary = try XCTUnwrap(profile.certificates.first)
        XCTAssertEqual(summary.sha256, "d6a474e14eed191014d5b8ba2cbbbaf9eccea130b27a0bf4262780e414d1edc9")
        XCTAssertEqual(summary.expirationDate, Date(timeIntervalSince1970: 1_798_112_782))
        #if canImport(Security)
        XCTAssertEqual(summary.subject, "Kai Test")
        #else
        XCTAssertNil(summary.subject)
        #endif
    }

    func testRejectsWrongCMSContentAndTrailingPlists() throws {
        let fields = ["Name": "Decoy"]
        let raw = try PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0)
        XCTAssertThrowsError(try ProvisioningSummary.parse(raw))
        XCTAssertThrowsError(try ProvisioningSummary.parse(wrap(fields, contentType: 1)))
        XCTAssertThrowsError(try ProvisioningSummary.parse(wrap(fields, innerType: 2)))
        XCTAssertThrowsError(try ProvisioningSummary.parse(wrap(fields) + raw))
    }

    func testRejectsTruncationInvalidLengthsAndExcessiveNesting() throws {
        let data = try wrap(["Name": "Sample"], chunked: true)
        for length in 0..<data.count {
            XCTAssertThrowsError(try ProvisioningSummary.parse(data.prefix(length)))
        }
        XCTAssertThrowsError(try ProvisioningSummary.parse(Data([0x30, 0x84, 255, 255, 255, 255])))
        let deep = (0..<16).reduce([UInt8]()) { bytes, _ in tlv(0x30, bytes, ber: true) }
        XCTAssertThrowsError(try ProvisioningSummary.parse(Data(deep)))
    }

    func testRejectsInvalidFieldsAndExcessiveProfileSizes() throws {
        for fields: [String: Any] in [[:], ["Name": "x\ny"], ["TeamIdentifier": "TEAM"],
                                      ["Name": "   "], ["Name": "a\u{2028}b"],
                                      ["TeamIdentifier": Array(repeating: "TEAM", count: 65)],
                                      ["Name": "x", "ExpirationDate": 5], ["Entitlements": true],
                                      ["DeveloperCertificates": [Data([0, 1, 2])]],
                                      ["DeveloperCertificates": Array(repeating: Data([1]), count: 33)]] {
            XCTAssertThrowsError(try ProvisioningSummary.parse(wrap(fields)))
        }
        XCTAssertThrowsError(try ProvisioningSummary.parse(Data(repeating: 0, count: 2 * 1024 * 1024 + 1)))
    }
}
