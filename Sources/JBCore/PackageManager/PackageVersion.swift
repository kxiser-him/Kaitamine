/// The JSON profile accepts one to three decimal components. This is intentionally
/// narrower than Debian versions. Padding makes 1, 1.0 and 1.0.0 equivalent.
struct PackageVersion: Comparable {
    private let components: [UInt32]

    init?(_ text: String) {
        guard text.utf8.count <= 32 else { return nil }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var values = [UInt32](repeating: 0, count: 3)
        for (index, part) in parts.enumerated() {
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = UInt32(part) else { return nil }
            values[index] = value
        }
        components = values
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.components.lexicographicallyPrecedes(rhs.components)
    }
}

struct VersionRequirement {
    private enum Comparison: String, CaseIterable {
        case atLeast = ">=", atMost = "<=", greater = ">", less = "<", exact = "="
    }

    private let comparison: Comparison
    private let version: PackageVersion

    init?(_ text: String) {
        guard let op = Comparison.allCases.first(where: { text.hasPrefix($0.rawValue) }),
              let target = PackageVersion(String(text.dropFirst(op.rawValue.count))) else { return nil }
        comparison = op
        version = target
    }

    func accepts(_ actual: PackageVersion) -> Bool {
        switch comparison {
        case .atLeast: return actual >= version
        case .atMost: return actual <= version
        case .greater: return actual > version
        case .less: return actual < version
        case .exact: return actual == version
        }
    }
}
