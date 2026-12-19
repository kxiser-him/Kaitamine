> Historical account supplied with the archive. The new audit checked public metadata separately. No fork is planned.

# Engineering review — full pass

## Environment constraints (checked again at the start of this review)

- No Swift toolchain is installed in this build environment (`which swift`
  returns nothing).
- No outbound network access (`curl` to `download.swift.org` timed out with
  no connection at all; `apt-get update` fails to resolve any mirror).
- Therefore: **no part of this review was verified by an actual compiler
  run.** Every fix below was found and verified by manual, line-by-line
  reading against known Swift/Foundation API signatures, plus mechanical
  brace/paren-balance checks across every file. This is a real limitation,
  not a formality — please run `swift build && swift test` yourself and
  report back anything that still doesn't compile.

## Real bugs found and fixed

### 1. `sysctlbyname` is Darwin-only — would fail to compile on Linux

`DeviceIdentity.current()` called `sysctlbyname` unconditionally. That
symbol does not exist in Glibc; any attempt to `swift build` this package on
Linux (e.g. in CI, or in a container exactly like the one this project was
built in) would fail at compile time with an unresolved symbol. Fixed with
`#if canImport(Darwin)` guards and a clearly-labeled non-Darwin fallback
(`"unknown-non-darwin-host"`), so the package is actually buildable/testable
off Apple platforms, which matters for CI and for anyone without a Mac.

Same issue existed for the `kern.osversion` build-number read added in this
pass — guarded the same way from the start.

### 2. Hardcoded firmware version (the bug you flagged directly)

`JBApp.swift` had `@State private var firmware = FirmwareVersion(major: 27,
minor: 0)` with a comment admitting it was a placeholder. The app would
report "iOS 27.0" on a device running 27.3, or on a device running iOS 16,
with no way to distinguish the two. Fixed by adding `FirmwareVersion
.current()`, which reads `ProcessInfo.processInfo.operatingSystemVersion`
(public, cross-platform Foundation API) plus the build string via
`kern.osversion`, and wiring that into the app instead of the hardcoded
value.

### 3. Silent mis-parsing in `FirmwareVersion.init?(versionString:)`

The original implementation was:
```swift
let parts = versionString.split(separator: ".").compactMap { Int($0) }
guard parts.count >= 2 else { return nil }
```
`compactMap` silently **drops** components that fail to parse as `Int`
instead of failing the whole parse. `"27.abc.1"` would split into
`["27","abc","1"]`, `compactMap` would drop `"abc"`, leaving `[27, 1]` —
parsed as version **27.1.0**, silently wrong, with no error raised. This is
a real correctness bug, not a style nitpick: it could misreport a firmware
version. Fixed by validating every component and failing the whole parse on
any invalid one; added regression tests (`testFirmwareVersionRejectsNonNumericComponent`
and others) that pin this behavior.

### 4. `Dictionary(uniqueKeysWithValues:)` crashes on duplicate package identifiers

`DependencyResolver.resolveInstallOrder` built its lookup table with
`Dictionary(uniqueKeysWithValues: available.map { ($0.identifier, $0) })`.
This Swift standard library initializer **traps the process** (not throws —
an actual runtime crash) if any two elements share a key. Two packages with
the same identifier (e.g. the same tweak offered by two configured repos) is
a realistic scenario for a package manager, not an edge case, so this would
have crashed real usage. Fixed with the `uniquingKeysWith:` variant (first
occurrence wins), with a regression test
(`testDuplicateIdentifiersInAvailableDoNotCrash`).

### 5. No distinction between "verified" and "we have no data" compatibility

Priority #8 in the review request. The original `CompatibilityResult` had
only an `availability: UnlockAvailability` field. A reader could reasonably
(but wrongly) assume `.notPubliclyKnown` meant "independently confirmed that
nothing exists" rather than "the matrix simply has no entries proving
otherwise" — those are different epistemic claims and conflating them is
exactly the kind of thing that leads to someone trusting a default as if it
were a finding. Added `VerificationStatus` (`.verified(source:)` /
`.unverifiedDefault`) as a separate, mandatory field on `CompatibilityResult`,
and every iOS 27 entry in the matrix now explicitly carries
`.unverifiedDefault`. `.verified` is defined but intentionally unused
anywhere right now — there is nothing to cite yet.

### 6. iPhone 12 Pro Max identification was workable but not robust

The device table was already correct for `iPhone13,4` → A14, but:
- No Simulator handling: `hw.machine` on the Simulator reports the **host
  Mac's** architecture (e.g. `arm64`), not the simulated iPhone, which would
  have made `DeviceIdentity.current()` silently misidentify any Simulator
  run as `.unknown`. Fixed by checking `SIMULATOR_MODEL_IDENTIFIER` first
  (the environment variable Xcode sets to the simulated device's real
  identifier), with the environment dictionary injectable for deterministic
  unit testing.
- No marketing-name mapping — the UI showed only the raw
  `machineIdentifier`. Added a small, explicitly-curated `marketingName`
  table ("iPhone 12 Pro Max" for `iPhone13,4`) that returns `nil` rather
  than guessing for anything not in the table.
- Added `isSimulated` as a first-class, visible field so diagnostics and the
  UI can flag "this result describes a simulated identity" rather than
  silently treating it as equivalent to a real device.

## Non-bugs noticed and left alone

- `UnlockProviding` / `UnavailableUnlockProvider` — reviewed carefully,
  intentionally **not modified**, per the explicit instruction to preserve
  the stub. It was already correct: always throws, never returns
  `.unlocked`.
- `PackageModel.swift` (manifest + repo index + rootless path layout) — no
  bugs found; added round-trip JSON tests to confirm `Codable` conformance
  actually works end to end rather than just compiling.
- `DependencyResolver`'s cycle/conflict logic itself (beyond the dictionary
  crash above) — traced by hand through diamond-dependency, self-dependency,
  and both directions of the conflict check; all correct. Added tests for
  each case rather than taking the original tests' coverage at face value.

## Style-level cleanup (not bugs, but worth noting)

- The previous `CompatibilityTests.swift` defined a private
  `XCTAssertLess` helper because stock `XCTest` already has
  `XCTAssertLessThan` — reinventing an existing assertion. Removed the
  custom helper and used the standard one.
- `DeviceIdentity.swift`'s very first draft (before the previous session's
  own self-correction) had a dead `import UIKit` and a dictionary-literal
  workaround for a duplicate-key collision; that had already been cleaned up
  before this review pass, and remains clean.

## Xcode integration (priority #3)

We generated `project.yml`, an [XcodeGen](https://github.com/yonaskolb/XcodeGen)
spec, rather than hand-writing `project.pbxproj` directly. Reasoning: pbxproj
files are plist-based but rely on manually-consistent internal object UUIDs
and cross-references that are easy to get subtly wrong by hand, and we have
no Xcode in this environment to confirm a hand-written one actually opens
without corruption. Shipping an unverified hand-rolled project file and
calling it "integrated" would reproduce the exact failure mode this review
exists to catch (claiming something works without having checked). XcodeGen
is a mature, widely-used tool specifically for generating correct
`.xcodeproj` files from a readable spec; `project.yml` was validated as
well-formed YAML in this environment (`python3 -c "import yaml; ..."`), and
`Sources/JBApp/Info.plist` was validated as a well-formed plist via Python's
`plistlib` — both confirmed parseable, though neither confirms Xcode itself
will accept every key as intended, since Xcode itself isn't available here
either.

## Test suite expansion

Previous: 3 test files, ~12 test methods, no dedicated diagnostics tests.
Now: 4 test files, ~45 test methods, including:
- Full SoC-family mapping coverage (not just A14)
- Marketing name coverage (present + correctly-absent cases)
- Simulator detection with injected environment
- Firmware parsing edge cases (the compactMap bug's regression tests)
- `FirmwareVersion.current()` sanity check
- Verification-status distinctness
- Diamond dependency resolution (dependency appears once, correct ordering)
- Self-dependency circularity
- Conflict detection from both directions
- Duplicate-request idempotency
- Duplicate-identifier crash regression test
- JSON round-trip for `RepositoryIndex`/`PackageManifest`
- Dedicated `DiagnosticsTests.swift` (previously only indirectly touched via
  one assertion in `UnlockProviderTests.swift`)

This still has not been run through an actual test runner — see
"Environment constraints" above.
