import Foundation

/// Serializes document reads and planning away from the SwiftUI main actor.
/// File URLs are used only for the duration of a picker request.
public actor PackageInspector {
    public init() {}

    public func load(_ url: URL) throws -> RepositoryIndex {
        try read(url) { try LocalRepository(file: $0).load() }
    }

    /// Reuse the same security scope and provider coordination as package imports.
    public func inspectIPA(_ url: URL) throws -> IPAInspection {
        guard url.pathExtension.lowercased() == "ipa" else { throw IPAError.wrongFileType }
        return try read(url) { local in
            do {
                return try LocalFileReader.withFile(local) { fd, size in
                    try IPAInspection(archive: IPAArchive(descriptor: fd, size: size))
                }
            } catch is CocoaError {
                throw IPAError.unreadable
            }
        }
    }

    public func verify(_ url: URL, for item: PackageManifest) throws {
        try read(url) { try PackageIntegrity.verify(file: $0, for: item) }
    }

    public func preview(index: RepositoryIndex, selection: Set<String>, firmware: FirmwareVersion) throws -> PackagePlan {
        // Stable root order makes a repeated selection deterministic.
        try PackagePlan(requesting: selection.sorted(), index: index, firmware: firmware)
    }

    private func read<Value>(_ url: URL, perform: @escaping (URL) throws -> Value) throws -> Value {
        try Task.checkCancellation()
        guard url.isFileURL else { throw RepositoryError.invalidFile }
        #if canImport(Darwin)
        // Container files can already be accessible without a security scope.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result: Result<Value, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { local in
            result = Result { try perform(local) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw RepositoryError.invalidFile }
        return try result.get()
        #else
        return try perform(url)
        #endif
    }
}
