# KaiSideloading 0.3.0 · build 4

This development branch adds a read-only IPA inspector alongside the JSON package planner. See [the phone checklist](../README.md#try-the-ipa-inspector) and the [branch checks](https://github.com/kxiser-him/Kaitamine/actions/workflows/checks.yml?query=branch%3Adevelopment%2Fv0.3.0). Results must be matched to the commit under test. The iOS deployment minimum is 16. Physical device validation is outstanding.

## What inspection means

- PackageInspector serializes coordinated reads. The file descriptor stays open through the metadata read. ZIP32, one top-level app, UTF-8 paths, stored or deflated records and no encryption. Maximum 32,768 entries, 8 MiB directory, 1 MiB Info.plist and 2 MiB each for a PNG and embedded profile. No ZIP64 or asset catalog decoding.
- Check names, local bounds, sizes and CRC for selected entries. No full-archive verification, executable reading, extraction to disk or app execution. A successful read says nothing about safety or installability.
- Profile entitlement names describe the profile only. Fingerprints identify listed certificate bytes. Neither CMS signatures nor the app signer, effective permissions, revocation or trust chain are verified. Profiles may be missing or unsupported.
- The library stores up to 512 app summaries within 1 MiB in Application Support. Saves replace by case-insensitive bundle ID after user confirmation. A lock serializes changes within this process. Atomic replacement preserves the previous snapshot until commit. A damaged snapshot requires an explicit reset. Icons, paths and profiles stay out of the library.

## Verification

Run the scripts in the README. The inventory includes 129 core cases on Linux and 127 on macOS, with two more hosted tests on iOS. The example IPA is test data only. The device product in Apple CI is unsigned and must be kept separate from that fixture. Check file picking, security-scoped access, large text, VoiceOver, feedback sharing and relaunch on hardware. No installation, signing, jailbreak or device support claims are made.
