#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=1.0.0
swift build -c release --arch arm64
mkdir -p dist .build/Icon.iconset
stage=$(mktemp -d .build/package.XXXXXX)
app="$stage/DevClean.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp "$(swift build -c release --arch arm64 --show-bin-path)/DevClean" "$app/Contents/MacOS/"
swift Scripts/Icon.swift
iconutil -c icns .build/Icon.iconset -o "$app/Contents/Resources/Icon.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>DevClean</string>
<key>CFBundleExecutable</key><string>DevClean</string>
<key>CFBundleIdentifier</key><string>com.github.phakhawatchu.DevClean</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>Icon</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict --deep "$app"
if [[ -e dist/DevClean.app ]]; then mv dist/DevClean.app "$stage/previous.app"; fi
mv "$app" dist/
cd dist
zip="DevClean-$version-arm64.zip"
ditto -c -k --keepParent DevClean.app "$zip"
zip -j "$zip" ../LICENSE
shasum -a 256 "$zip" > "$zip.sha256"
