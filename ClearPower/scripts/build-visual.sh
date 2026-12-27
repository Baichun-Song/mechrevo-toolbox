#!/bin/bash
# Builds ClearPower with the full Sankey power-flow visualisation and local EC
# charge control. No privileged helper / XPC daemon is bundled or required.
set -euo pipefail
cd "$(dirname "$0")/.."
ARCH=${ARCH:-x86_64}
VERSION=0.8.1
swift build -c release --arch "$ARCH" --disable-sandbox
BIN=".build/${ARCH}-apple-macosx/release"
APP=dist/ClearPower.app
C="$APP/Contents"
rm -rf "$APP"
mkdir -p "$C/MacOS" "$C/Resources"
cp "$BIN/ClearPower" "$C/MacOS/ClearPower"
if [ -f "/Applications/ClearPower.app/Contents/Resources/ClearPower.icns" ]; then
  cp "/Applications/ClearPower.app/Contents/Resources/ClearPower.icns" "$C/Resources/"
fi
sed "s/@VERSION@/$VERSION/g" Resources/Info.plist | sed '/NSAppleEventsUsageDescription/d' > "$C/Info.plist"
printf 'APPL????' > "$C/PkgInfo"
codesign -f -s - "$APP"
echo "Built $APP (visual, $VERSION, $ARCH)"
