# Engineering audit • archive baseline

Input SHA-256 `2289ca96c34f2caeebd5a5283645f070a1456c87cfeff5146574b4e64662d7ed`. Reviewed all 22 files including documentation, notices, configuration, app, six library sources and four XCTest files. No Git history supplied.

## Condition and evidence

Small, dependency-free SwiftPM library with sensible separation of identification, reporting, package planning and an unavailable provider. SwiftUI lives outside SwiftPM. Keep these boundaries. The model maps iPhone13,4 to iPhone 12 Pro Max and A14. Injected identifiers test the table only. No verified iOS 27 compatibility, package installer or successful unlock exists here.

Debian 13 x86_64, Git 2.56.1. Swift and SwiftPM initially absent. Fetched the official Debian 12 Swift 6.1.2 distribution into /tmp. Python parsed project.yml and Info.plist. XcodeGen, Xcode, Apple SDKs and Simulator absent. Cannot generate or validate the project, type-check SwiftUI or Darwin calls, test deployment availability, sign, install, or confirm physical arm64 behavior here.

Baseline swift build succeeded. swift test passed 46 XCTest cases (23 compatibility, 9 diagnostics, 12 package, 2 provider). This confirms Linux behavior for the tested inputs including the throwing stub. No Apple execution.

## Findings before edits

- High build risk. Xcode SWIFT_VERSION 5.9 confuses tools version with language mode. Use 5.0. The library minimum of 15 can legally serve an app targeting 16. LabeledContent needs 16. Align minima for one supported baseline. XcodeGen info generation competes with the checked-in plist.
- High reporting risk. Matrix accepts all 27.x and all A14 models, diagnostics stop at 27.3, and the UI checks only the major version. The project lacks evidence for claims about worldwide availability. Missing simulator metadata and non-Darwin hosts can pass the physical device check. Container path shape cannot establish sandbox state.
- Incorrect A12 entries for iPhone12,1/3/5. Both Darwin sysctl reads ignore return codes. Signed firmware components parse as integers. Build metadata affects equality but never ordering, violating Comparable.
- Resolver skips self-conflicts, takes first duplicate, recursively copies paths and lacks version solving or input bounds. Codable alone provides no metadata validation. Four force unwraps in package tests. No production force unwrap or duplicate declarations found.
- MIT holder placeholder blocks release. ThirdParty contains only instructions. No imported source apparent, provenance cannot be independently reconstructed. GitHub reports BSD licenses for Sileo and ElleKit despite MIT labels. Fugu15 URL returned 404.

## Three priorities

1. Establish repeatable core builds and an Apple CI build with consistent language, plist and deployment settings.
2. Correct identity, firmware and reporting errors with boundary tests and confirm hardware output separately.
3. Validate local metadata and graph behavior before exposing package plans. Keep installation unavailable.

## Changes after baseline

- Package.swift, project.yml and JBApp/Info.plist now share an iOS 16 baseline, Xcode Swift 5 language mode and a single checked-in plist with version settings from the project. This drops the library's previous iOS 15 declaration. Added .github/workflows/checks.yml for Linux and macOS tests and Simulator compilation. CI itself has not run.
- DeviceIdentity and FirmwareCompatibility share checked Darwin reads. Simulator builds retain simulated status without environment data. Fixed A13 mappings, rejected signed decimal strings and added deterministic build tie-breaking. The direct integer initializer still accepts arbitrary values.
- DiagnosticsEngine and JBApp use shared scope rules, hide home paths, distinguish identity from hardware verification and show unavailable status. Added refresh, accessible icons and aggregate OSLog counts. Swift frontend syntax check only for JBApp.
- LocalRepository validates JSON snapshots up to 1 MiB with HTTPS source labels and unique identifiers. PackagePlan cannot install. DependencyResolver rejects self-conflicts and limits traversal to 128 active nodes. Direct resolver keeps first duplicate. No version solving, authenticity check, persistent inventory or UI integration. Use small trusted samples. Conflict scanning remains quadratic.
- CompatibilityTests, DiagnosticsTests and PackageManagerTests updated. Removed test force unwraps. Linux debug XCTest passed 50 cases after scope fixes and 54 after package additions. Release library compiled. The provider and its tests remain unchanged.
- README, SCOPE, NOTICE and LICENSE_AUDIT replace unsupported claims. Removed unverified upstream commentary from LICENSE while preserving the MIT grant. Marked prior review and provenance historical. Reference review covered top-level structure and licensing only. Detailed upstream design history and Apple build-specific research remain open.
