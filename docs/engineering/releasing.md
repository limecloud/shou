# Releases and online updates

English | [简体中文](../zh-CN/engineering/releasing.md)

## Version and artifacts

Set both `CFBundleShortVersionString` and `CFBundleVersion` in `apps/macos/Info.plist` and `ShouCLI.version` to the release version. The Git tag must be `v` followed by that version. The build number increases with every release so Sparkle can compare versions.

The release produces a universal macOS DMG, app ZIP, independent CLI archive, signed `appcast.xml` and `SHA256SUMS`. macOS 14 is the deployment minimum. macOS ZIP and DMG contain the same app; the CLI archive includes its rules, schema and localization resources. v0.27.0 also includes self-contained Windows x64/ARM64 portable preview ZIPs. CI stages macOS npm packages; registry publication is recorded separately.

## Signing

The application embeds a Sparkle Ed25519 public key in `SUPublicEDKey`. Put the matching base64 private seed in the repository secret `SPARKLE_PRIVATE_KEY`; never commit it. Preserve a protected backup: existing installations trust that public key for future updates.

The workflow reads the secret into a temporary file with mode `0600`, uses it to sign updates, and removes that temporary copy. Sparkle verifies archives before extraction and requires signed feeds. The app's update feed points at the latest GitHub release's `appcast.xml`. Both archive URLs and checksums refer to the immutable versioned release.

Sparkle update signatures are separate from Apple Developer ID signing and notarization. Release workflows require these repository secrets; ordinary branch/PR checks retain ad-hoc signatures and do not read release credentials.

| Secret | Value |
| --- | --- |
| `APPLE_CERTIFICATE` | Single-line base64 PKCS#12 containing the certificate chain and private key |
| `APPLE_CERTIFICATE_PASSWORD` | PKCS#12 export password |
| `APPLE_SIGNING_IDENTITY` | `Developer ID Application: <organization> (<team ID>)` |
| `APPLE_TEAM_ID` | Ten-character Apple developer team identifier |
| `APPLE_ID` | Apple account authorized for notarization |
| `APPLE_PASSWORD` | An App-specific password generated for that account, never its login password |

`scripts/apple-signing.py run --notarize -- <command>` imports the certificate into a private temporary keychain, selects its unique fingerprint, and restores the keychain list and removes temporary credentials on exit. Sparkle executables, XPC services, Updater, framework, CLI and application are signed from the inside out, preserving existing entitlements and checking the team, Hardened Runtime and trusted timestamp. The app must pass notarization and stapling before ZIP/DMG creation; the DMG is then separately signed, notarized and stapled. Sparkle signatures and SHA-256 cover the final bytes. Both native npm CLIs are signed and their enclosing apps notarized before platform-package hashes are generated; raw CLI executables cannot carry a stapled ticket and require the system to retrieve their code's notarization ticket online.

Submission IDs and results are retained as workflow artifacts. Query the original ID after a timeout or unknown result instead of automatically resubmitting. `.github/workflows/macos-signing.yml` manually builds, signs and notarizes the universal app/DMG from `main`, uploading validation artifacts without creating a Release, signing Sparkle updates or publishing npm packages. Existing public downloads retain the signing status of their actual versioned artifacts.

## Verification and publication

1. Run `sh scripts/test.sh --native-trash-purge` and review the actual logs. This explicitly enables native catalog cleanup, restoration, and permanent removal of generated fixtures. Default catalog checks restore without purging; some CLI checks independently remove their own generated fixtures permanently. No checks may target personal data.
2. In a controlled environment with the Apple credentials above, run `python3 scripts/apple-signing.py run --notarize -- sh scripts/release-macos.sh v0.27.0 /absolute/path/to/private-key-file`. This builds both CPU architectures, tests the release core and packaged CLI, inspects DMG/ZIP/CLI archives, checks notarization tickets and update signatures, and rejects modified archives/feeds. Missing signing/notarization configuration stops packaging without falling back to ad-hoc signatures.
3. Review all source, documentation, runtime resources, and release notes before committing. Obtain any user-required submission approval before commit, push, or publication.
4. Push the version tag. `.github/workflows/release.yml` runs all tests, including native cleanup and restoration of over 100,000 files, optimized authorization-index transfer/catalog regressions, and release packaging on Apple Silicon and Intel, then builds and validates the universal release. Only successful jobs reach publication. Manual reruns require an existing tag.
5. The publication job checks transferred SHA-256 checksums, stages assets in a draft, and publishes after upload. It refuses to replace a published release. Confirm the final release downloads and check updates from an installed app.

The release calls the native Windows workflow with the same source commit as macOS. It builds self-contained WinUI and CLI payloads for x64 and ARM64 and runs Core, Presentation, native Platform and CLI checks on each architecture. The x64 runner verifies startup and shutdown before packaging. The Windows 11 ARM64 runner verifies the same-source ARM64 archives and starts the packaged application natively. `package-windows.py` validates architecture, runtimes, version, dependency notices and SHA-256. Both Windows architecture checks and the macOS jobs must pass before publishing the verified archives.

Windows downloads are unsigned portable previews: `Shou-<version>-windows-<arch>.zip` for the app and `shou-cli-<version>-windows-<arch>.zip` for the CLI. Extract the app and run `Shou.Windows.App.exe`; no separate .NET or Windows App SDK installation is needed. There is no installer or automatic updater, and public cleanup/uninstall/startup mutation gates remain closed. Complete dual-architecture runtime, Authenticode, Velopack and clean-system acceptance in the [Windows plan](windows-native-plan.md) before claiming full Windows support.

Manual preparation can set `prepare_only=true` and `source_commit` to a full 40-character source SHA. It runs the same verification and signed packaging jobs, skips publication, and leaves the tag and public assets untouched. Source overrides are rejected outside preparation mode. Normally published versions remain immutable. If the user explicitly requests a same-version replacement, preserve the original tag, release metadata and all asset bytes, verify the complete candidate, then promote those exact bytes as a recorded manual exception. Already installed `0.19.0` builds will not discover another `0.19.0` as an update; npm versions cannot be overwritten.

## npm channel

The public CLI package remains `@limecloud/shou`. v0.27.0 references matching `shou-darwin-arm64` and `shou-darwin-x64` platform packages. Follow the [npm distribution plan](npm-distribution.md) for platform selection, native tarball tests and publication order. npm manages the CLI channel independently of desktop updates. Windows packages join a future version after native acceptance.

## Desktop update behavior

Shou self-updates start at Settings → About Shou → Check for Updates…, separately from [update discovery for other installed apps](../product/application-updates.md). macOS uses Sparkle's native window for the icon, installed/latest versions, scrollable release notes, skipping a version and installation; reminders are available when automatic checks are enabled. Settings displays the result and last check time, and synchronizes automatic checks/downloads with Sparkle. Automatic download/install is off by default and unavailable when automatic checks are off. Installation relaunch waits for ongoing Shou operations to finish.

`.github/release-notes.md` is the release-note source. `scripts/render-update-notes.py` converts paragraphs, headings and lists into escaped offline HTML. The release script embeds it in the signed feed; artifact checks require it to match the source. Notes cannot execute HTML/scripts or load remote images. This applies to feeds created by future runs of the updated pipeline; existing release assets are not modified.

Windows queries the fixed official GitHub latest stable release endpoint only after a user clicks the Settings entry. Its native dialog presents progress, versions and plain-text notes. Core compares versions numerically and requires the exact architecture, repository, version tag and ZIP filename; previews, redirects, oversized metadata and missing architecture assets are rejected. Only Download Update opens the corresponding official ZIP in a browser. Portable builds still require quitting the app and replacing its folder; settings and records live outside that folder. Automatic replacement, background reminders and downgrades are not supported, and a download is never reported as a completed installation.

For local installation rehearsal, run `python3 scripts/prepare-update-acceptance.py /path/to/Shou.app --fixture-key`. It creates isolated app identities/data and a temporary test key, then serves a signed localhost update. Only the two test copies receive the temporary public key; the private key is removed after signing without accessing production keys or the keychain. By default the installed copy is assigned version `0.0.9`, exercising the update chain with the same candidate build. Pass `--installed-app /path/to/previous/Shou.app` to establish actual previous-release compatibility. The original explicit private-key-file invocation remains available. Production feed delivery and “up to date” behavior still require checks after publication.

## v0.27.0 release target

This release uses version `0.27.0`: Git tag `v0.27.0`, macOS app, Swift CLI, `@limecloud/shou` and both macOS platform packages report that version. The Windows version is owned by `apps/windows/Directory.Build.props` and also reports `0.27.0`. GitHub distributes portable previews; Windows npm staging remains private development output. Version changes require rebuilding native payloads; changing npm metadata alone is insufficient.

[SYNC.md](../../SYNC.md) and the [Windows implementation stages](windows-native-plan.md#implementation-stages) own Windows scope and gaps. Windows 11 x64 and ARM64 each require actual runtime, controlled generated fixtures, WinUI, signing, clean installation and update evidence. Mac checks and cross-publishing cannot establish full native support; portable previews expose only verified builds and explicitly limited capabilities. Any unavailable capabilities must remain accurately described in documentation and capability discovery; a version number does not establish support.

The release workflow builds, verifies signatures and installs each native npm package offline on Apple Silicon and Intel. After both pass, it assembles the launcher with those exact dependencies and uploads `shou-npm-release`. After the public GitHub Release succeeds, `Publish npm` uses npm Trusted Publishing (OIDC) to publish the verified platform packages before the launcher and verifies registry installation on both architectures.

Before publication, align native versions, source state, documentation and update metadata, sign native payloads and recompute final-byte hashes. Follow the [npm release contract](npm-distribution.md#release-and-acceptance): publish accepted exact-version platform packages before the launcher, then verify registry installation, `npx`, version and capabilities. GitHub Release uses verified native payloads of the same version. Desktop updates and npm retain separate lifecycles. Record the tag, registry integrity, final hashes and actual acceptance after publication.
