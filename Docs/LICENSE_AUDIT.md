# Reference inventory

GitHub repository contents and license API observations during the audit. Branches can change. These observations cover root licenses only. No permission assessment for individual components, assets or dependencies has been made.

| Reference | Root license | Structure observed and relevance |
|---|---|---|
| [Dopamine](https://github.com/opa334/Dopamine/blob/3.x/LICENSE.md) | MIT | Application and Packages are separate. Keep app views outside core. |
| [Fugu15](https://github.com/LinusHenze/Fugu15) | Unverified | GitHub API returned 404. No structure confirmed. |
| [palera1n](https://github.com/palera1n/palera1n/blob/main/LICENSE) | MIT | docs and packaging separate from src |
| [Undecimus](https://github.com/pwn20wndstuff/Undecimus/blob/master/LICENSE) | BSD-3-Clause | Resources, apt and Xcode project are distinct |
| [Sileo](https://github.com/Sileo/Sileo/blob/main/LICENSE) | BSD-4-Clause | Separate backend tests and demo. Review advertising terms before reuse. |
| [ElleKit](https://github.com/opa334/ellekit/blob/main/LICENSE) | BSD-3-Clause | Separate logger, test and packaging directories |

## Per-file ledger

No vendored files identified. Before reuse record path, immutable revision, copyright, terms, required notices and changes. Preserve headers. The project's own MIT holder is still a placeholder. Confirm ownership before distribution.

## KaiSideloading 0.2.0

Linux links the system OpenSSL libcrypto through a local module map and a header importing openssl/evp.h. The tested system version is OpenSSL 3.5.7 (Apache-2.0). No OpenSSL source or binary is bundled. Review the [OpenSSL license](https://openssl-library.org/source/license/) for the actual library shipped if distributing Linux binaries. Apple targets use SDK CryptoKit. No third-party package manager implementation was imported.

## Development artwork

The app icon is a Blender reconstruction of the shield supplied by the project owner for KaiSideloading. The 1024 × 1024 PNG is in the iOS asset catalog. No third-party app icons were imported. Confirm redistribution rights before public distribution.
