# KaiSideloading engineering audit and milestone

## Before changes

Reviewed the 25 project files in the workspace against JBResearch-0.1.0-dev.tar.gz (SHA-256 `03a65d1b93d23dfc88591d19c3c6931364f2ebea4e311c9b6303cb39342c3a7d`). No source differences or Git history. The earlier CODEX_ENGINEERING_AUDIT.md describes a different baseline.

- **Working on Linux.** Swift 6.1.2 rebuilt JBCore and ran all 54 XCTest cases in a fresh scratch directory. Reviewed 27 compatibility, 9 diagnostics, 16 package and 2 provider tests. They cover table lookups, parsing, scope, simulated identity, graph ordering, validation and the throwing provider. No evidence of an unlocked device or of live iPhone behavior.
- **Build boundary.** SwiftPM tools 5.9, iOS 16 and macOS 13, one library and one test target, no external packages. The SwiftUI entry point lives outside SwiftPM. XcodeGen defines the iPhone JBApp target and hosted JBAppTests using the local library, Swift 5 mode and the same iOS 16 minimum. NavigationStack and LabeledContent fit that target on inspection. YAML, plist and SwiftUI syntax parsed. No generated project, XcodeGen, Xcode, Apple SDK, signing, simulator or device here. The old CI built for testing only.
- **Partial reporting.** Compatibility tracks one model and four minor series including patches. All results remain unverified. Simulator kernel builds can reflect macOS. Any identifier starting with iPhone passed a diagnostic. The UI hard-coded status and had no package workflow or visible log. Container shape is informational. Unused layout constants and hypothetical unlock states are inert. Only the throwing provider ships.
- **Critical gaps.** PackagePlan accepts unchecked custom repositories. SHA-256 format alone proves nothing about content. Versions and architectures are opaque. Duplicate edges and contradictory declarations pass. No recoverable plan, explicit installation error or installed inventory. Root selection, conflicts, mixed versions and interrupted work need end-to-end tests.
- **Resource review.** No evident retain cycle or existing shared mutable core state. Synchronous graph building on the UI actor would block rendering. The 1 MiB guard runs after allocation, conflict checks scan every prior package, DFS copies its path per edge and its depth limit depends on root ordering. Metadata failures are opaque to users. The license holder remains a placeholder.
- **Priorities.** First add unsigned device compilation and hosted Simulator execution to Apple checks. Then validate a bounded, immutable selection before saving a plan. Finally connect file import, inspection, recovery and user-visible errors while keeping installation unavailable.

## 0.2.0 changes and file inventory

| Files | Result |
|---|---|
| project.yml, .github/workflows/checks.yml, Scripts/check-apple.sh, Sources/JBApp/Info.plist | KaiSideloading display name, explicit plist ownership, iPhone Release build and hosted Simulator test command. JBApp scheme and iOS 16 minimum retained. |
| Package.swift, Sources/CKaiCrypto/{module.modulemap,shim.h} | Test fixtures and Linux-only system OpenSSL adapter. Apple uses CryptoKit. No remote Swift packages. |
| JBCore/Compatibility/{DeviceIdentity,FirmwareCompatibility}.swift, Diagnostics/DiagnosticsEngine.swift | Reject malformed identifiers, avoid host kernel builds in Simulator, derive the status from compatibility evidence, retain the latest 20 session snapshots. |
| JBCore/PackageManager/{PackageModel,LocalRepository,PackageVersion,DependencyResolver}.swift | Enforce validation for every repository. Numeric comparisons, minimum OS and target architecture checks. Iterative traversal, cached heights and reverse conflict lookup replace recursive path copies and pairwise scans. |
| JBCore/PackageManager/{PackageInspector,PackageIntegrity,Installation,PlanStore}.swift | Off-main-actor local document reads, streaming size and SHA-256 checks, explicit unavailable installer and unknown inventory. One optional atomic metadata snapshot. Revalidate on restore. |
| JBApp/{JBApp,PackageBrowser,PackageDetails}.swift | Status, session log, document picker, selection, dependency order, package detail, checksum, save and recovery views. Existing SwiftUI lists retained. |
| JBCoreTests/{DiagnosticsTests,PackageIntegrityTests,PlanStoreTests,PlanningTests}.swift, Fixtures/{ExampleIndex.json,Example.txt}, JBAppTests/StatusViewTests.swift | 31 new Linux cases, one additional Simulator-only check and a hosted compact-width layout smoke test. Original 54 test bodies preserved. |
| README.md, Docs/{SCOPE,LICENSE_AUDIT,KAI_MILESTONE}.md | Reproduction steps, example workflow, format limits, license and engineering records. |

Source paths are relative to Sources and test paths to Tests unless specified.

## Verification

- Debian 13 x86_64, Swift/SwiftPM 6.1.2 and OpenSSL 3.5.7. Linux XCTest totals progressed through 54, 56, 63, 74, 80, 82 and 85. During development a test helper exceeded the type-checker's time budget and an existing test caught a changed invalid-ID error. Both were fixed without weakening assertions.
- Final Linux Debug and Release each passed **85 XCTest cases with 0 failures**. Debug also passed complete concurrency checking with compiler warnings treated as errors. SwiftPM reported that user-level configuration and security caches were inaccessible. Builds used writable scratch directories. The separate Swift Testing runner has no tests. The reported counts are XCTest only.
- Verified JSON import through planning, file check, conflict, atomic save and reopen using the included sample. Negative cases include corruption, unsupported versions, cycles, reversed conflicts, invalid files, pre-commit cancellation and unsupported installation. No power-loss or process-kill testing.
- iPhone and Simulator Swift frontend syntax parsing, YAML configuration paths, plist and shell syntax passed. Scripts/check-apple.sh stopped at xcodebuild (missing command, exit 127). No XcodeGen execution, Apple type checking or linking, Simulator run, device installation, signed build or hosted CI result. Apple-only tests are excluded from the Linux count.

## Limits and next three tasks

This release is a local inspector. It cannot install or sideload packages, query inventory, run tweaks, obtain root access or unlock devices. All iOS 27 results remain unverified. The numeric JSON profile supports one version per ID. File matches do not authenticate publishers. No downloads, package writes or installation recovery are implemented. The last committed metadata snapshot is the only persistent state.

1. Run the Apple script on macOS, resolve SDK diagnostics and execute the fixture workflow in Simulator, including VoiceOver, cancellation and relaunch.
2. Sign a development build and verify actual device, firmware, document-provider access and build reporting on iPhone13,4. Test the iOS 16 deployment floor separately.
3. Exercise abrupt termination during plan replacement, storage failures, and large malformed indexes. Specify trusted source authentication before considering any network integration.
