# Release builds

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
