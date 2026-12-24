# Release builds

## AtomGit update mirror

After publishing a stable GitHub release, mirror the same files to [AtomGit](https://atomgit.com/MT3166/morrow-reader/releases). The update repository contains downloads and release notes. The source and build workflows live on GitHub.

Use Python 3.11 or later and an authenticated GitHub CLI. Supply an AtomGit release-write token through the publishing process's `ATOMGIT_TOKEN` environment variable. Run `python scripts/sync-atomgit.py v0.7.1` with the current stable tag. Keep the token out of the application and repository.

The script compares SHA-256 digests, resumes incomplete prereleases and promotes the release only after all downloads match GitHub. If an existing asset differs, it stops. Verify the public [latest release API](https://api.atomgit.com/api/v5/repos/MT3166/morrow-reader/releases/latest?type=latest) after publishing. Clients use this endpoint first, so a missing mirror sync delays update notifications.

## macOS

The GitHub release provides:

- `MorrowReader-<version>-macos-arm64.dmg` for drag-and-drop installation.
- `MorrowReader-<version>-macos-arm64.zip` as an alternate app archive.
- `SHA256SUMS.txt` for checking the download.

These initial builds target Apple Silicon Macs running macOS 15 or newer. They use an ad-hoc code signature and are not notarized by Apple. On first launch, macOS may require **System Settings → Privacy & Security → Open Anyway**. Do not disable Gatekeeper globally.

Build the app and package it:

```sh
./scripts/test.sh
./scripts/build-app.sh
./scripts/package-release.sh
```

Developer ID signing, notarization, and universal binary distribution require the corresponding Apple Developer account assets and supported Intel build environment.

The **Build macOS release** workflow runs the same commands on an Apple Silicon runner and attaches the packages as a workflow artifact. Run it against the release commit and enter the version from `scripts/build-app.sh`.

## Windows 11 x64

Build and test from the repository root on Windows:

```powershell
npm --prefix windows ci
npm --prefix windows test
npm --prefix windows run package:installer
```

The installer is per-user and retains the reader's local data. The output directory defaults to `dist/windows-installer/`. For a signed release, set `MORROW_WINDOWS_PUBLISHER` to the signing certificate's publisher name and configure the certificate for electron-builder. The build requires successful signing when the publisher is set. The installed updater verifies the downloader's SHA-512 metadata and the installer's Authenticode publisher before installation.

Set `windows/package.json` and its lockfile to the release version. Attach these files together to the stable `v<version>` release in `MT3166/morrow-reader`:

- `MorrowReader-<version>-windows-x64-setup.exe`
- `MorrowReader-<version>-windows-x64-setup.exe.blockmap`
- `latest.yml`

Keep the Windows assets on each subsequent stable signed release so the latest release has a complete Windows update. For an unsigned release, publish the setup executable and portable ZIP for manual downloads. The signed update channel requires an Authenticode-verified setup executable and matching update metadata. Build commands produce local artifacts. Installation and upgrade can be checked with two consecutive signed builds before publishing. The `package` script builds the portable folder.
