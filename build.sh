#!/bin/bash
# Builds MechrevoEC.kext, MechrevoToolbox.app (with MechrevoWidget.appex), and mrctl into ./dist
set -euo pipefail
cd "$(dirname "$0")"
rm -rf dist && mkdir -p dist

echo "==> 1/4 Building MechrevoEC.kext (x86_64)"
make -C kext clean all
cp -R kext/build/MechrevoEC.kext dist/

echo "==> 2/4 Building MechrevoToolbox & mrctl (SwiftPM release x86_64)"
(cd app && swift build -c release --arch x86_64 --disable-sandbox)
BIN=app/.build/x86_64-apple-macosx/release
APP=dist/MechrevoToolbox.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

RES="$PWD/$APP/Contents/Resources"
if [ -f assets/AppIcon-1024.png ]; then
  ICONSET=$(mktemp -d)/AppIcon.iconset
  mkdir -p "$ICONSET"
  for sz in 16 32 128 256 512; do
    sips -z $sz $sz assets/AppIcon-1024.png --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
    sips -z $((sz*2)) $((sz*2)) assets/AppIcon-1024.png --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$RES/AppIcon.icns"
  rm -rf "$(dirname "$ICONSET")"
fi

cp "$BIN/MechrevoToolbox" "$APP/Contents/MacOS/"
cp -R app/Resources/*.lproj "$RES/"
cp "$BIN/mrctl" dist/

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key><string>en</string>
	<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
	<key>CFBundleExecutable</key><string>MechrevoToolbox</string>
	<key>CFBundleIconFile</key><string>AppIcon</string>
	<key>CFBundleIconName</key><string>AppIcon</string>
	<key>CFBundleIdentifier</key><string>local.mechrevo.Toolbox</string>
	<key>CFBundleURLTypes</key><array><dict>
		<key>CFBundleURLName</key><string>local.mechrevo.Toolbox</string>
		<key>CFBundleURLSchemes</key><array><string>mechrevotoolbox</string></array>
	</dict></array>
	<key>CFBundleName</key><string>Mechrevo Toolbox</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>1.1.15</string>
	<key>CFBundleVersion</key><string>27</string>
	<key>LSMinimumSystemVersion</key><string>13.0</string>
	<key>LSUIElement</key><true/>
	<key>NSBluetoothAlwaysUsageDescription</key><string>Connect to the external Mechrevo water cooler over Bluetooth LE.</string>
	<key>NSBluetoothPeripheralUsageDescription</key><string>Connect to the external Mechrevo water cooler over Bluetooth LE.</string>
</dict>
</plist>
PLIST

echo "==> 3/4 Building MechrevoWidget.appex (WidgetKit macOS 14+)"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
APPEX="$APP/Contents/PlugIns/MechrevoWidget.appex"
mkdir -p "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"

xcrun swiftc -O -parse-as-library -application-extension -module-name MechrevoWidget \
  -target x86_64-apple-macos14.0 -sdk "$(xcrun --show-sdk-path --sdk macosx)" \
  app/Widget/MechrevoWidget.swift app/Sources/MechrevoKit/WidgetSnapshot.swift \
  -Xlinker -e -Xlinker _NSExtensionMain \
  -o "$APPEX/Contents/MacOS/MechrevoWidget"

cp -R app/Resources/*.lproj "$APPEX/Contents/Resources/"
cat > "$APPEX/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key><string>en</string>
	<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
	<key>CFBundleDisplayName</key><string>Mechrevo Toolbox</string>
	<key>CFBundleExecutable</key><string>MechrevoWidget</string>
	<key>CFBundleIdentifier</key><string>local.mechrevo.Toolbox.Widget</string>
	<key>CFBundleName</key><string>MechrevoWidget</string>
	<key>CFBundlePackageType</key><string>XPC!</string>
	<key>CFBundleShortVersionString</key><string>$VERSION</string>
	<key>CFBundleVersion</key><string>$BUILD</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
	<key>LSMinimumSystemVersion</key><string>14.0</string>
	<key>NSExtension</key>
	<dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>
</dict>
</plist>
PLIST

echo "==> 4/4 Code signing bundles (ad-hoc with stable bundle-ID designated requirement)"
codesign -f -s - -r='designated => identifier "local.mechrevo.Toolbox.Widget"' \
  --entitlements app/Widget/MechrevoWidget.entitlements "$APPEX"
codesign -f -s - -r='designated => identifier "local.mechrevo.Toolbox"' "$APP"
codesign -f -s - dist/mrctl
echo "Done: $(ls dist)"
