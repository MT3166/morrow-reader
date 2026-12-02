# macOS builds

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
