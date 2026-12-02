# Contributing to Morrow Reader

Morrow Reader is a native macOS PDF reader focused on reading and translation in one window. Contributions are welcome through focused issues and pull requests.

## Before You Start

- Search existing issues before opening a new one.
- Keep bug reports reproducible. Include the macOS version, steps to reproduce, expected behavior, and actual behavior.
- Do not include PDF contents, selected text, API keys, browser cookies, or other credentials in an issue, screenshot, log, or pull request.

## Development

Requirements:

- macOS 15 or newer
- Swift 6 toolchain

Build and run:

```sh
./scripts/build-app.sh
open 'dist/Morrow Reader.app'
```

Run the tests:

```sh
./scripts/test.sh
```

The app uses SwiftUI, AppKit, and PDFKit. Translation providers are implemented as network API adapters, and configured credentials are stored in the macOS Keychain.

## Pull Requests

- Describe the user-visible change and the reason for it.
- Keep unrelated refactors out of the same pull request.
- Add or update tests when behavior changes.
- Run the full test suite and `./scripts/build-app.sh` before opening the pull request.
- Preserve local data boundaries. Never commit credentials, user documents, downloaded translation data, build output, or local IDE state.

By contributing, you agree that your contribution is licensed under the repository's MIT License.
