#!/bin/bash
# Builds ClearPower Lite: menu-bar battery indicator + MechrevoToolbox entry point.
set -euo pipefail
cd "$(dirname "$0")/.."
(cd app 2>/dev/null || true)
swift build -c release --arch x86_64 --disable-sandbox
BIN=.build/x86_64-apple-macosx/release/ClearPower
APP=dist/ClearPower.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ClearPower"
if [ -f "/Applications/ClearPower.app/Contents/Resources/ClearPower.icns" ]; then
  cp "/Applications/ClearPower.app/Contents/Resources/ClearPower.icns" "$APP/Contents/Resources/"
fi
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleDisplayName</key><string>ClearPower</string>
    <key>CFBundleExecutable</key><string>ClearPower</string>
    <key>CFBundleIconFile</key><string>ClearPower</string>
    <key>CFBundleIdentifier</key><string>org.clearpower.ClearPower</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>ClearPower</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.8.0</string>
    <key>CFBundleVersion</key><string>0.8.0</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
codesign -f -s - "$APP"
echo "Built $APP"
