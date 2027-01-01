import Foundation
import XCTest
@testable import JBCore

final class IPAArchiveTests: XCTestCase {
    private let info = "Payload/Reader.app/Info.plist"
    private let abc = Data("abc".utf8)

    // Tiny ZIP32 records with known CRC and raw DEFLATE bytes for "abc".
    // Reverse the index so tests also exercise physical vs directory order.
    private func zip(extra: [String] = [], stream: Bool = false, signature: Bool = false,
                     deflate: Bool = false, size: Int = 3, trailing: Bool = false) -> Data {
        func word(_ n: Int) -> Data { Data([UInt8(truncatingIfNeeded: n), UInt8(truncatingIfNeeded: n >> 8)]) }
        func long(_ n: Int) -> Data { word(n) + word(n >> 16) }
        var body = Data(), index = Data()
        var payload = deflate ? Data([0x4b, 0x4c, 0x4a, 0x06, 0x00]) : abc
        if trailing { payload.append(0) }
        let sizes = long(0x352441c2) + long(payload.count) + long(size)
        for path in [info] + extra {
            let name = Data(path.utf8)
            let offset = body.count
            let header = word(20) + word(stream ? 8 : 0) + word(deflate ? 8 : 0) + long(0)
            let lengths = word(name.count) + word(0)
            body += long(0x04034b50) + header + (stream ? Data(count: 12) : sizes)
            body += lengths + name + payload
            if stream {
                if signature { body += long(0x08074b50) }
                body += sizes
            }
            var record = long(0x02014b50) + word(20) + header + sizes
            record += lengths + Data(count: 10) + long(offset) + name
            index = record + index
        }
        let count = word(1 + extra.count)
        var end = long(0x06054b50) + long(0) + count + count
        end += long(index.count) + long(body.count) + word(0)
        return body + index + end
    }

    private func read(_ bytes: Data, limit: Int = 3) throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try bytes.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try LocalFileReader.withFile(url) { fd, size in
            try IPAArchive(descriptor: fd, size: size).data("Info.plist", limit: limit)
        }
    }

    private func reject(_ data: Data, _ error: IPAError, limit: Int = 3, line: UInt = #line) {
        XCTAssertThrowsError(try read(data, limit: limit), line: line) {
            XCTAssertEqual($0 as? IPAError, error, line: line)
        }
    }

    func testStoredAndDeflatedStreamingDescriptors() throws {
        for deflate in [false, true] {
            XCTAssertEqual(try read(zip(deflate: deflate), limit: .max), abc)
            for signature in [false, true] {
                let file = zip(extra: ["Other"], stream: true, signature: signature, deflate: deflate)
                XCTAssertEqual(try read(file), abc)
            }
        }
    }

    func testRejectsAmbiguousOrUnsafeNames() {
        for extra in [info.lowercased(), "../file", "/absolute", "a//b", "a\\b", "a:/b", "../\u{301}x"] {
            reject(zip(extra: [extra]), .unsafeEntry)
        }
        reject(zip(extra: ["Payload/Second.app/Info.plist"]), .multipleApps)
    }

    func testRangesCannotCrossNextPhysicalRecord() {
        var data = zip(extra: ["Other"])
        data[28] = 1 // extra-field length pushes the payload into the next record
        reject(data, .corruptEntry)
        var stream = zip(extra: ["Other"], stream: true)
        stream[28] = 1 // descriptor overlaps the next header
        reject(stream, .corruptEntry)
    }

    func testRejectsInconsistentDescriptorAndLocalValues() {
        var data = zip(stream: true)
        data[22] = 4
        reject(data, .corruptEntry)
        data = zip(stream: true)
        data[30 + info.utf8.count + abc.count] ^= 1
        reject(data, .corruptEntry)
    }

    func testChecksCRCAndExactInflatedSize() {
        var data = zip()
        data[30 + info.utf8.count] ^= 1
        reject(data, .corruptEntry)
        reject(zip(deflate: true, size: 2), .corruptEntry)
        reject(zip(deflate: true, size: 4), .corruptEntry, limit: 4)
        reject(zip(deflate: true, trailing: true), .corruptEntry)
    }

    func testRejectsTruncationAndOversizeBeforeDecoding() {
        reject(Data(), .invalidArchive)
        reject(zip().dropLast(), .invalidArchive)
        reject(zip(), .sizeLimit, limit: 2)
        reject(zip(deflate: true, size: 8 * 1024 * 1024 + 1), .sizeLimit, limit: .max)
    }
}
