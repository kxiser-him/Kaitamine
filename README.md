# Kaitamine

Kaitamine is an independent iOS engineering project focused on package inspection, validation, device identification, firmware detection, storage reliability, and diagnostic tooling.

## KaiSideloading · 0.3.0 development · build 4

This branch brings the KaiSideloading Swift project into the Kaitamine repository. The app keeps its original display name. Its research target is the iPhone 12 Pro Max on iOS 27.0–27.3. This range has no verified device support. The deployment floor of iOS 16 is a build setting.

The app reads device and firmware details, validates package metadata, plans dependencies, checks local files and saves the selection. The Linux baseline covers 129 core tests. The IPA inspector reads app details and embedded profile claims locally. Only an explicit save adds a summary to your library. Check the [Actions results](https://github.com/kxiser-him/Kaitamine/actions) for each commit. Signed hardware testing remains open.

This build cannot install packages or apps, determine installed inventory, unlock a device, or validate jailbreak compatibility. The Linux-tested library and Apple-only screens have separate verification status in the [engineering report](Docs/ENGINEERING_0.3.0.md) and [changelog](CHANGELOG.md). See also [scope](Docs/SCOPE.md) and [licenses](Docs/LICENSE_AUDIT.md).

## Run the checks

Keep the JBApp scheme and JBCore library at the repository root. Swift tools 5.9 or newer and Python 3 are required. The Linux build used Debian 13, Swift 6.1.2, pkg-config, zlib1g-dev and libssl-dev. Apple builds use CryptoKit, Security and the system zlib. No external Swift packages are needed.

```sh
# Debian or Ubuntu prerequisites, after installing Swift
sudo apt-get install -y python3 pkg-config libssl-dev zlib1g-dev
bash Scripts/check-core.sh
```

For Apple builds use a Mac with Xcode 15 or newer, its command-line tools selected, Python 3 and an available iPhone Simulator running iOS 16 or later. Install XcodeGen with Homebrew if missing. Run these commands from the repository root.

```sh
brew install xcodegen
bash Scripts/check-core.sh
bash Scripts/check-apple.sh
```

The core script resolves dependencies, compiles Release and runs Debug and Release XCTest with XML reports. The Apple script generates JBApp.xcodeproj, resolves the local library and selects the newest eligible iPhone Simulator. It builds for testing, runs the hosted tests without rebuilding, then compiles unsigned against the iPhone SDK. It verifies the target and arm64 architecture before packaging a development IPA and SHA-256 digest in the Apple artifacts. This unsigned file cannot be installed directly. A failed command stops that script. Edit project.yml for lasting Xcode project changes.

The Checks workflow runs on pushes, pull requests and manual dispatch. It uses ubuntu-24.04 and macos-15. Find the per-run logs, XML and any Xcode result bundles in the Actions run artifacts, retained for 14 days. Local commands write to ignored artifacts/ subdirectories. Runner images, Xcode and Homebrew can change. Use the recorded versions when reproducing a failure. The Actions dependencies are pinned to commits.

To exercise a real device, set a unique development bundle identifier and signing team in Xcode. Check the deployment floor and intended OS separately. Successful compilation alone cannot establish runtime compatibility.

## Try the IPA inspector

1. Build on a Mac using the Apple steps above. For a physical phone, open JBApp.xcodeproj, select the JBApp target, set a unique bundle ID and your development team under Signing & Capabilities, and enable automatic signing. Pair your iPhone with Xcode, enable Developer Mode if prompted, select the phone and choose Product → Run. Keep signing credentials in Xcode.
2. Save [Example.ipa](Tests/JBCoreTests/Fixtures/Example.ipa) to Files. This small, non-installable sample contains a plist and a PNG only. Generate it again with `python3 Scripts/make-sample-ipa.py`.
3. Choose IPA inspector → Open IPA. Expect Sample Reader 2.0, build 7, minimum iOS 16.0, a blue icon and no embedded profile. Save the summary and reopen the app. Check the library, then swipe to remove it. Confirm the original file is still in Files.
4. Use the speech bubble on the status screen to share feedback. Include the step, expected result and actual behavior. Omit identifiers, credentials and private app metadata.

## Try the package sample after the Apple build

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
- Optional fields include `description` (up to 4,096 UTF-8 bytes, allowing tabs and line breaks), `maintainer`, `downloadSize` and `installedSize` in bytes, and a 64-character hexadecimal `sha256`. Checksum verification needs a supplied digest. A match checks bytes against that index. It cannot establish source authenticity.
- The importer validates metadata throughout the index. A preview checks the selected roots and reachable dependencies. Unknown index or package fields now fail import. Use the exact field names to avoid losing misspelled constraints. Omit unsupported extension fields. The lower-level resolver keeps its original first-entry behavior for duplicate IDs. App imports and PackagePlan reject duplicate IDs.
- Saving replaces one snapshot in the app's Application Support directory using atomic file replacement. Reopening validates the stored metadata and rebuilds the plan against current firmware. A rejected plan cannot be executed. An interrupted save leaves the last committed state as the recovery point. There is no package installation transaction to resume.

## Contributing and licensing

Please include reproducible steps, the OS version and redacted diagnostic details when reporting bugs. This independent project has no affiliation with Apple. The source includes a draft MIT license with an unresolved copyright holder. The project owner must finalize attribution and artwork rights before distribution.
