import Foundation

public enum PlanStoreError: LocalizedError, Equatable {
    case invalidSnapshot
    case snapshotTooLarge

    public var errorDescription: String? {
        switch self {
        case .invalidSnapshot: return "The saved plan is damaged or incompatible. Remove it and import the original index again."
        case .snapshotTooLarge: return "The saved plan exceeds the snapshot size limit. Choose a smaller selection."
        }
    }
}

/// One serialized writer per app session. Only a complete plan replaces the previous
/// snapshot, so an interrupted save cannot expose pending steps as completed.
public actor PlanStore {
    private struct Snapshot: Codable {
        let schema: Int
        let index: RepositoryIndex
        let requested: [String]
    }

    private let file: URL
    // Re-encoding can expand strings, and the snapshot also stores root identifiers.
    private static let limit = 3 * LocalRepository.byteLimit

    public init(file: URL) {
        self.file = file
    }

    public func save(_ plan: PackagePlan) throws {
        try Task.checkCancellation()
        let index = RepositoryIndex(sourceURL: plan.source, label: plan.label, packages: plan.ordered)
        let data = try JSONEncoder().encode(Snapshot(schema: 1, index: index, requested: plan.requested))
        guard data.count <= Self.limit else { throw PlanStoreError.snapshotTooLarge }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Task.checkCancellation()
        try data.write(to: file, options: .atomic)
    }

    /// Only restore from a committed snapshot. Never replay an installation or
    /// persist a prior file hash result, which might refer to different bytes now.
    public func restore(firmware: FirmwareVersion) throws -> PackagePlan? {
        try Task.checkCancellation()
        let data: Data
        do {
            data = try LocalRepository.read(file: file, limit: Self.limit)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return nil
        } catch RepositoryError.tooLarge {
            throw PlanStoreError.snapshotTooLarge
        }
        let record: Snapshot
        do {
            record = try JSONDecoder().decode(Snapshot.self, from: data)
        } catch is DecodingError {
            throw PlanStoreError.invalidSnapshot
        }
        guard record.schema == 1, record.requested.count <= record.index.packages.count else {
            throw PlanStoreError.invalidSnapshot
        }
        let plan = try PackagePlan(requesting: record.requested, index: record.index, firmware: firmware)
        guard plan.requested == record.requested, plan.ordered == record.index.packages else {
            throw PlanStoreError.invalidSnapshot
        }
        return plan
    }

    public func clear() throws {
        try Task.checkCancellation()
        do {
            guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw RepositoryError.invalidFile
            }
            try FileManager.default.removeItem(at: file)
        } catch CocoaError.fileReadNoSuchFile {
            return
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }
}
