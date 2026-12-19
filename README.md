# KaiSideloading · 0.2.0 development

An iPhone status screen and local package inspector. This build cannot install packages or apps, determine installed inventory, unlock a device, or validate jailbreak compatibility. The Linux-tested library and Apple-only screens have separate verification status in the [milestone report](Docs/KAI_MILESTONE.md). See also [scope](Docs/SCOPE.md) and [licenses](Docs/LICENSE_AUDIT.md).

## Run the checks

The project retains the JBApp Xcode scheme and JBCore package. Use Swift tools 5.9 or newer. Linux checks used Swift 6.1.2 on Debian 13 with pkg-config and libssl-dev. Apple builds use the system CryptoKit framework.

```sh
swift --version
swift build -c release
swift test
```

On a Mac, install Xcode 15 or newer, Python 3, and an iPhone Simulator with iOS 16 or newer. Select that Xcode for command line use. Run from the project root.

```sh
brew install xcodegen
swift test
Scripts/check-apple.sh
```

The script generates JBApp.xcodeproj, compiles an unsigned generic iPhone Release build, then runs Debug tests on an available iPhone Simulator. It exits on a missing tool, runtime or failed build. Review the printed tool versions and destination. A successful run on a newer runtime does not establish iOS 16 runtime behavior. For device testing open the generated project, select JBApp, set your own team and bundle identifier, and use an eligible signed device. Make lasting changes in project.yml.

## Try the sample after the Apple build

Copy [ExampleIndex.json](Tests/JBCoreTests/Fixtures/ExampleIndex.json) and [Example.txt](Tests/JBCoreTests/Fixtures/Example.txt) unchanged into Files. They are fixtures, with no executable content.

1. Open Packages, choose Open JSON index and select ExampleIndex.json.
2. Select the circle beside Sample Reader. Preview the plan and review the order. Sample Text 1.10 should precede Sample Reader 2.0.
3. Tap Sample Reader, choose Check local file, and select Example.txt. Its three bytes match the sample checksum. Changing one byte should fail verification.
4. Save the plan. Reopen Packages and review the saved selection. A saved plan retains selected metadata only. Verification results are session observations and do not survive reopening.
5. Select Legacy Reader together with Sample Reader and preview again. Expect a conflict error and the previous saved plan to remain available.

## Local JSON profile

This is a constrained metadata format. The app does not fetch sources, extract archives or parse APT repositories.

- Required top-level fields are `label`, `sourceURL` (HTTPS with no credentials, query or fragment) and `packages`. Use public metadata without secrets. The file limit is 1 MiB with up to 2,048 packages.
- Each package needs `identifier`, `name`, `version`, `architecture`, `depends` and `conflicts`. Use empty arrays for no links. IDs are case sensitive ASCII, start with an alphanumeric character and may also contain dots, plus and minus signs. One version per ID, up to 256 links per item and 128 packages per dependency chain. Planning accepts `iphoneos-arm64` or `all`.
- Versions use one to three unsigned decimal components. Missing components compare as zero. Optional `requirements` maps a declared dependency to one numeric comparison such as `>=1.2`. Operators are `=`, `>`, `>=`, `<` and `<=`. No whitespace, ranges, pre-release suffixes or Debian ordering. Optional `minimumIOS` accepts major.minor or major.minor.patch.
- Optional fields include `description`, `maintainer`, `downloadSize` and `installedSize` in bytes, and a 64-character hexadecimal `sha256`. Checksum verification needs a supplied digest. A match checks bytes against that index. It cannot establish source authenticity.
- The importer validates metadata throughout the index. A preview checks the selected roots and reachable dependencies. Unknown JSON keys are ignored by Codable. Use the exact field names. The lower-level resolver keeps its original first-entry behavior for duplicate IDs. App imports and PackagePlan reject duplicate IDs.
- Saving replaces one snapshot in the app's Application Support directory using atomic file replacement. Reopening validates the stored metadata and rebuilds the plan against current firmware. A rejected plan cannot be executed. An interrupted save leaves the last committed state as the recovery point. There is no package installation transaction to resume.
