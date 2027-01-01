# Changelog

## 0.3.0 · build 4 · Unreleased

- Inspect a local IPA for app identity, version, minimum iOS, a declared PNG and optional profile metadata.
- Save, replace or remove summaries in a bounded local library. Share test notes through the system share sheet.
- Add 26 core tests, an Apple icon layout test and a reproducible sample archive. Package an unsigned arm64 build after Simulator checks.
- Actual phone testing requires Apple signing. App installation and signature verification are unavailable.

## 0.2.1 · build 3 · Unreleased

Local package checks now report changed files and reject ambiguous metadata. Saved plans are protected during overlapping app operations. CI now records separate build and test evidence for Linux, macOS and an iPhone Simulator.

- Reject unknown index and manifest fields, including misspelled constraints. Remove extension fields before importing an older custom index.
- Share a checked, bounded file reader between imports, checksum checks and saved plans. Reject final-component symlinks, nonregular files and detectable mid-read changes.
- Serialize snapshot access across store instances, explain denied access and full storage, and exercise real writer termination on Linux.
- Include the supplied shield as a development icon and check each test name against the 103-case Linux baseline, excluding two Linux-only cases on macOS.
- Generate the Xcode project, resolve Swift packages and run hosted tests on an eligible Simulator in CI. Keep the unsigned device compile separate.

This is a development candidate. Apple validation and owner approval are outstanding. No package installation, sideloading or jailbreak support is included.

## 0.2.0 · Development snapshot

Introduced local JSON package inspection, dependency previews, optional file checks, atomic saved plans, diagnostic history and an initial Apple validation script. The Linux baseline had 85 passing XCTest cases.
