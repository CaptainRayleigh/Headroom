#!/bin/zsh
# Builds TokenRings.app into ./build (release, ad-hoc signed).
# Usage: scripts/build-app.sh [version]
set -euo pipefail
cd "${0:A:h}/.."
VERSION="${1:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.1.0}"

swift build -c release --package-path App
BIN="$(swift build -c release --package-path App --show-bin-path)/TokenRings"

APP="build/TokenRings.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/TokenRings"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>TokenRings</string>
  <key>CFBundleDisplayName</key><string>TokenRings</string>
  <key>CFBundleIdentifier</key><string>com.tokenrings.app</string>
  <key>CFBundleExecutable</key><string>TokenRings</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $APP (v$VERSION)"
