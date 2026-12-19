import Foundation

public enum PlanStoreError: LocalizedError, Equatable {
    case invalidSnapshot
    case snapshotTooLarge
    case permissionDenied
    case storageFull

    public var errorDescription: String? {
        switch self {
        case .invalidSnapshot: return "The saved plan is damaged or incompatible. Remove it and import the original index again."
        case .snapshotTooLarge: return "The saved plan exceeds the snapshot size limit. Choose a smaller selection."
        case .permissionDenied: return "Access to local plan storage was denied. Check device access and retry."
        case .storageFull: return "There is not enough space to save this plan. Free some storage and retry."
        }
    }
}

/// Only complete snapshots are published. Separate instances can address the
/// same app-local file, so serialize just their filesystem operations in process.
public actor PlanStore {
    private struct Snapshot: Codable {
        let schema: Int
        let index: RepositoryIndex
        let requested: [String]
    }

    private static let storageLock = NSLock()
    private let file: URL
    // Re-encoding can expand strings, and the snapshot also stores root identifiers.
    private static let limit = 3 * LocalRepository.byteLimit

    public init(file: URL) {
        self.file = file
    }

    private func access<T>(_ operation: () throws -> T) throws -> T {
        guard file.isFileURL, ["", "localhost"].contains(file.host?.lowercased() ?? ""),
              !file.path.utf8.contains(0) else { throw RepositoryError.invalidFile }
        do {
            return try Self.storageLock.withLock {
                try Task.checkCancellation()
                return try operation()
            }
        } catch CocoaError.fileReadNoPermission, CocoaError.fileWriteNoPermission, CocoaError.fileWriteVolumeReadOnly {
            throw PlanStoreError.permissionDenied
        } catch CocoaError.fileWriteOutOfSpace {
            throw PlanStoreError.storageFull
        }
    }

    // Only the final filename may be missing. Reject a directory, special file or
    // symlink instead of overwriting or recursively deleting it.
    private func hasSnapshot() throws -> Bool {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { throw RepositoryError.invalidFile }
            return true
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return false
        }
    }

    public func save(_ plan: PackagePlan) throws {
        try Task.checkCancellation()
        let index = RepositoryIndex(sourceURL: plan.source, label: plan.label, packages: plan.ordered)
        let data = try JSONEncoder().encode(Snapshot(schema: 1, index: index, requested: plan.requested))
        guard data.count <= Self.limit else { throw PlanStoreError.snapshotTooLarge }
        try access {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            _ = try hasSnapshot()
            try Task.checkCancellation()
            try data.write(to: file, options: .atomic)
        }
    }

    /// Recompute the plan against current firmware. Never restore a cached file
    /// verification result or execute operations from a previous session.
    public func restore(firmware: FirmwareVersion) throws -> PackagePlan? {
        let data: Data
        do {
            data = try access { try LocalRepository.read(file: file, limit: Self.limit) }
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
        guard record.schema == 1, !record.requested.isEmpty, record.requested.count <= record.index.packages.count else {
            throw PlanStoreError.invalidSnapshot
        }
        let plan = try PackagePlan(requesting: record.requested, index: record.index, firmware: firmware)
        guard plan.requested == record.requested, plan.ordered == record.index.packages else {
            throw PlanStoreError.invalidSnapshot
        }
        return plan
    }

    public func clear() throws {
        try access {
            if try hasSnapshot() {
                try FileManager.default.removeItem(at: file)
            }
        }
    }
}
