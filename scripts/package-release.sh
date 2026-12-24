#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"

app="$root/dist/Morrow Reader.app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
release="$root/dist/release"
archive="$release/MorrowReader-$version-macos-arm64"
mount="$(mktemp -d /tmp/morrow-reader-dmg.XXXXXX)"
mounted=false
cleanup() {
    if [[ "$mounted" == true ]]; then
        hdiutil detach "$mount" >/dev/null
    fi
    rmdir "$mount" 2>/dev/null || true
}
stage="$(mktemp -d /tmp/morrow-reader-stage.XXXXXX)"
trap 'rm -rf "$stage"; cleanup' EXIT

for required in "$app" "$app/Contents/Info.plist"; do
    [[ -e "$required" ]] || {
        printf 'Missing %s. Run ./scripts/build-app.sh first.\n' "$required" >&2
        exit 1
    }
done

architectures="$(/usr/bin/lipo -archs "$app/Contents/MacOS/MorrowReader")"
if [[ "$architectures" != "arm64" ]]; then
    printf 'Expected an arm64 build, found %s.\n' "$architectures" >&2
    exit 1
fi

rm -rf "$release"
mkdir -p "$release"

/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app" "$archive.zip"

/usr/bin/ditto "$app" "$stage/Morrow Reader.app"
ln -s /Applications "$stage/Applications"
hdiutil create \
    -volname "Morrow Reader" \
    -srcfolder "$stage" \
    -fs HFS+ \
    -format UDZO \
    -ov \
    "$archive.dmg" >/dev/null

hdiutil attach "$archive.dmg" -mountpoint "$mount" -nobrowse -readonly -quiet >/dev/null
mounted=true
/usr/bin/codesign --verify --strict "$mount/Morrow Reader.app"
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    python3 - "$mount/Morrow Reader.app/Contents/MacOS/MorrowReader" "$(swift build -c release --show-bin-path)" <<'PY'
import os
from pathlib import Path
import subprocess
import sys

# SwiftPM embeds an absolute fallback path which exists only on the build host.
bundle = Path(sys.argv[2]) / "MorrowReader_MorrowReader.bundle"
hidden = bundle.with_suffix(".bundle.smoke-test")
if hidden.exists():
    raise FileExistsError(hidden)
bundle.rename(hidden)
try:
    result = subprocess.run([sys.argv[1]], cwd="/", env={**os.environ, "MORROW_VERIFY_PACKAGED_APP": "1"},
                            stdout=subprocess.PIPE, text=True, timeout=30, check=True)
    if "MORROW_READY: visible PDF window and translation catalog" not in result.stdout:
        raise RuntimeError("The mounted app exited before the PDF window was ready")
    print(result.stdout.strip())
finally:
    hidden.rename(bundle)
print("Mounted app opened the reader, loaded the translation catalog and opened the sample PDF.")
PY
fi
[[ -L "$mount/Applications" ]] && [[ "$(readlink "$mount/Applications")" == "/Applications" ]] || {
    printf 'The DMG does not contain the Applications shortcut.\n' >&2
    exit 1
}
hdiutil detach "$mount" >/dev/null
mounted=false
hdiutil verify "$archive.dmg" >/dev/null

(
    cd "$release"
    shasum -a 256 "$(basename "$archive.zip")" "$(basename "$archive.dmg")" > SHA256SUMS.txt
shasum -a 256 -c SHA256SUMS.txt
)

printf '%s\n' "$archive.dmg" "$archive.zip" "$release/SHA256SUMS.txt"
