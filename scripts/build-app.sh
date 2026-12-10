#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
project_dir="$PWD"
app="$project_dir/dist/Morrow Reader.app"
products="$(swift build -c release --show-bin-path)"
swift build -c release

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/MorrowReader" "$app/Contents/MacOS/"
/usr/bin/ditto "$products/MorrowReader_MorrowReader.bundle" "$app/Contents/Resources/MorrowReader_MorrowReader.bundle"
icon_work="$(mktemp -d /tmp/morrow-reader-icon.XXXXXX)"
trap 'rm -rf "$icon_work"' EXIT
mkdir -p "$icon_work/MorrowReader.iconset"
for points in 16 32 128 256 512; do
    /usr/bin/sips -z "$((points * 2))" "$((points * 2))" \
        Sources/MorrowReader/Resources/MorrowReaderIcon.png \
        --out "$icon_work/MorrowReader.iconset/icon_${points}x${points}@2x.png" >/dev/null
    /usr/bin/sips -z "$points" "$points" \
        Sources/MorrowReader/Resources/MorrowReaderIcon.png \
        --out "$icon_work/MorrowReader.iconset/icon_${points}x${points}.png" >/dev/null
done
/usr/bin/iconutil -c icns "$icon_work/MorrowReader.iconset" -o "$app/Contents/Resources/MorrowReader.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
    <key>CFBundleDisplayName</key><string>Morrow Reader</string>
    <key>CFBundleName</key><string>Morrow Reader</string>
    <key>CFBundleIdentifier</key><string>com.morrowreader.desktop</string>
    <key>CFBundleExecutable</key><string>MorrowReader</string>
    <key>CFBundleIconFile</key><string>MorrowReader</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.5.0</string>
    <key>CFBundleVersion</key><string>15</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>PDF</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Alternate</string>
            <key>LSItemContentTypes</key><array><string>com.adobe.pdf</string></array>
        </dict>
    </array>
</dict>
</plist>
PLIST
/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
printf '\n%s\n' "$app"
