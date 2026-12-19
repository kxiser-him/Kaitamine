import Foundation

public enum DependencyResolutionError: Error, Sendable, Equatable, LocalizedError {
    case packageNotFound(identifier: String)
    case conflictDetected(a: String, b: String)
    case circularDependency(path: [String])
    case dependencyDepthExceeded
    case emptyRequest
    case incompatibleVersion(parent: String, dependency: String, required: String, actual: String)
    case unsupportedArchitecture(String, String)
    case minimumIOS(String, String)

    public var errorDescription: String? {
        switch self {
        case .packageNotFound(let id): return "The index is missing \(id). Import a complete index."
        case .conflictDetected(let a, let b): return "\(a) conflicts with \(b). They cannot share a plan."
        case .circularDependency(let path): return "Dependency cycle: " + path.joined(separator: " → ")
        case .dependencyDepthExceeded: return "A dependency chain exceeds 128 packages."
        case .emptyRequest: return "Select at least one package to plan."
        case let .incompatibleVersion(parent, dependency, required, actual):
            return "\(parent) requires \(dependency) \(required). This index provides \(actual)."
        case let .unsupportedArchitecture(id, arch): return "\(id) targets \(arch). Expected iphoneos-arm64 or all."
        case let .minimumIOS(id, version): return "\(id) requires a known iOS version of \(version) or later."
        }
    }
}

/// Pure graph planning. Use PackagePlan for validation of untrusted indexes.
public enum DependencyResolver {
    public static func resolveInstallOrder(
        requesting identifiers: [String],
        available: [PackageManifest]
    ) throws -> [PackageManifest] {
        // Compatibility for direct callers. Repository imports reject duplicate IDs.
        let byID = Dictionary(available.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        var resolved: [PackageManifest] = []
        var heights: [String: Int] = [:]
        var blockedBy: [String: String] = [:]
        var path: [String] = []
        var visiting: Set<String> = []

        // A stack of the next child index for each active node avoids deep Swift
        // recursion on the smaller stacks used by background workers.
        for root in identifiers where heights[root] == nil {
            path.append(root)
            visiting.insert(root)
            var nextChild = [0]
            while let id = path.last {
                try Task.checkCancellation()
                guard let item = byID[id] else { throw DependencyResolutionError.packageNotFound(identifier: id) }
                let depth = path.count - 1
                if nextChild[depth] < item.depends.count {
                    let child = item.depends[nextChild[depth]]
                    nextChild[depth] += 1
                    guard let dependency = byID[child] else {
                        throw DependencyResolutionError.packageNotFound(identifier: child)
                    }
                    // A previously visited node can have different constraints on each incoming edge.
                    if let requirement = item.requirements?[child] {
                        guard let rule = VersionRequirement(requirement),
                              let version = PackageVersion(dependency.version), rule.accepts(version) else {
                            throw DependencyResolutionError.incompatibleVersion(
                                parent: id, dependency: child, required: requirement, actual: dependency.version)
                        }
                    }
                    if heights[child] != nil { continue }
                    guard !visiting.contains(child) else {
                        throw DependencyResolutionError.circularDependency(path: path + [child])
                    }
                    guard path.count < 128 else { throw DependencyResolutionError.dependencyDepthExceeded }
                    path.append(child)
                    visiting.insert(child)
                    nextChild.append(0)
                    continue
                }

                // Cached subtree heights keep the depth limit independent of root order.
                let height = 1 + (item.depends.compactMap { heights[$0] }.max() ?? 0)
                guard height <= 128 else { throw DependencyResolutionError.dependencyDepthExceeded }
                if let other = blockedBy[id] ?? item.conflicts.first(where: { $0 == id || heights[$0] != nil }) {
                    throw DependencyResolutionError.conflictDetected(a: id, b: other)
                }
                for other in item.conflicts where blockedBy[other] == nil { blockedBy[other] = id }
                heights[id] = height
                resolved.append(item)
                visiting.remove(id)
                path.removeLast()
                nextChild.removeLast()
            }
        }
        return resolved
    }
}
