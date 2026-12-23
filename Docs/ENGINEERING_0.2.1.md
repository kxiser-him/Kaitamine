# KaiSideloading 0.2.1 engineering report

**Development build 3, unreleased.** The Linux core and local CI scripts have been exercised. Apple compilation, Simulator execution, device behavior and hosted Actions remain unverified.

## Audit

All 42 project files matched the previous 0.2.0 source archive byte for byte. Its SHA-256 is `c725bba0554a6fbfa7cbb22cfa493a870116d127adff3cc5b9b4d5a2ef7b7225`. A fresh baseline build passed 85 XCTest cases. The input had a generated .build directory but no Git history or exclusion rules. The development branch starts with the original source snapshot.

The architecture is unchanged. SwiftPM builds JBCore and its tests with the Linux-only CKaiCrypto system module or Apple CryptoKit. XcodeGen creates the iOS 16 JBApp and JBAppTests targets. Both fixtures, the app entry point and Info.plist exist. The project now explicitly assigns fixture resources and PrivacyInfo.xcprivacy. File timestamp access is declared for app storage and user-selected files. Check the generated privacy report on the Apple toolchain before distribution. The development asset catalog now includes a 1024 × 1024 shield reconstructed from the owner’s reference. Asset compilation, publisher identity in LICENSE, signing team and non-example bundle ID are outstanding.

## Fixes

| Risk | Change and evidence |
|---|---|
| Stale or partial bytes | LocalFileReader opens a regular file once, refuses final symlinks, streams bounded chunks and rechecks identity, length and modification time. Tests cover nonregular files, cancellation, replacement, truncation and size limits. These checks detect observable changes. They cannot guarantee authenticity or an immutable file. |
| Silent constraint loss | PackageModel and LocalRepository reject unknown fields, invalid minimums, invalid ports, control characters and malformed imports. Tests include corrupted bytes and exact limits. Custom fields accepted in 0.2.0 must be removed. Duplicate JSON object keys remain subject to Foundation decoding behavior. |
| Overlapping plan stores | PlanStore coordinates the short filesystem operations of all instances in the app process. Encoding, decoding and dependency checks stay outside the lock. Tests interleave 80 operations across two stores. Concurrent writers still use last committed save semantics. No cross-process writer coordination is assumed. |
| Failed saves and recovery | Read-only directory, corrupt selections and symlink tests check that prior data survives and failures are surfaced. A Linux-only XCTest child hits a 1 KiB file size limit during a real atomic replacement and exits from SIGXFSZ. The parent verifies the original bytes and reopens the original plan. This does not establish iOS termination behavior, power-loss durability or recovery of in-flight installations. |
| Missing CI evidence | Scripts/check-core.sh runs both build configurations and checks actual XML counts. Serial SwiftPM initially emitted only an empty Swift Testing report, so XCTest runs in parallel. Scripts/check-apple.sh generates the project, resolves packages, intersects eligible Xcode destinations with available iPhone Simulators, builds for testing, runs hosted tests and compiles unsigned against the device SDK. Checks uploads logs, XML and available xcresult bundles even after a failed build. |

## Validation record

The final executable sources, tests and workflows were checked from a clean Git export. Environment was Debian 13 x86_64, Swift 6.1.2 and OpenSSL 3.5.7.

| Check | Actual result |
|---|---|
| Linux Debug and Release | 103 passed, 0 failed, 0 skipped in each configuration. All 85 original names appear in both XML reports. |
| Complete concurrency checking with warnings as errors | 103 XCTest cases passed on Linux. SwiftPM warned about disabled per-user caches. |
| Simulator selection helper | 2 selection tests and 3 XCTest report checks passed with synthetic input. |
| Project checks | actionlint 1.7.12 passed, shell syntax passed, YAML, plist, privacy manifest and fixture paths checked. |
| iOS frontend | Syntax parsing passed for arm64 iOS 16 and its Simulator target. No SDK type checking. |
| Apple build attempt | Stopped at missing xcodebuild, exit 127. No XcodeGen, Xcode SDK or Simulator available locally. No physical testing. |
| Publication | The owner created the private Kaitamine repository. This work targets development/v0.2.1 only. No release is authorized. |

The macOS and hosted suites differ from Linux. FIFO and writer-termination tests are Linux-specific. A simulated build-number check and a hosted layout smoke test require the Apple Simulator.

## Release gates

1. Run Checks on the dedicated development branch. Review the actual generated project, Apple logs, XCTest summaries and result bundles.
2. Run the README sample on Simulator and signed hardware. Verify document-picker permissions, file changes, protected-storage failures, app termination and relaunch. Check iOS 16 separately from the deployment target setting.
3. Complete distribution metadata, review the privacy manifest with the target SDK and obtain owner approval. The app provides inspection only. Installation, inventory discovery, jailbreak support and device compatibility are unverified or unavailable.

The CI check compares the XCTest report against the recorded method names in `Scripts/core-tests.txt`. Extra tests cannot mask missing baseline cases. Only the two Linux-specific cases are excluded on macOS.
