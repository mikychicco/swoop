#!/bin/bash
# Builds build/Swoop.app (menu bar app, no Dock icon, ad-hoc signed) and build/swoop (CLI).
# Works with the Command Line Tools alone; Xcode is not needed.
#
#   scripts/build-app.sh           # release build
#   scripts/build-app.sh debug     # debug build
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
VERSION="0.1.0"
APP="build/Swoop.app"

swift build -c "$CONFIG" --product SwoopApp
swift build -c "$CONFIG" --product swoop
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/SwoopApp" "$APP/Contents/MacOS/Swoop"
cp "$BIN/swoop" build/swoop

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>dev.swoop.Swoop</string>
    <key>CFBundleName</key><string>Swoop</string>
    <key>CFBundleDisplayName</key><string>Swoop</string>
    <key>CFBundleExecutable</key><string>Swoop</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>NSDesktopFolderUsageDescription</key>
    <string>Swoop watches your Desktop for new files and suggests which project folder each one belongs in. Nothing leaves your Mac.</string>
    <key>NSDownloadsFolderUsageDescription</key>
    <string>Swoop watches Downloads for new files and suggests which project folder each one belongs in. Nothing leaves your Mac.</string>
    <key>NSDocumentsFolderUsageDescription</key>
    <string>Swoop reads your project folders to learn what belongs where. Nothing leaves your Mac.</string>
    <key>NSHumanReadableCopyright</key><string>© 2026 Michele Balsamo</string>
</dict>
</plist>
PLIST

plutil -lint "$APP/Contents/Info.plist" >/dev/null
codesign --force --sign - --timestamp=none "$APP"

echo "Built $APP and build/swoop ($CONFIG)."
echo "Run:  open $APP"
