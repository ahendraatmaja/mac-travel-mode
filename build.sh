#!/bin/bash
# Build "build/Travel Mode.app" from src/. Needs the Xcode Command Line Tools (xcode-select --install).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/build/Travel Mode.app"
VERSION="$(cat "$ROOT/VERSION")"
BUNDLE_ID="io.github.ahendraatmaja.mac-travel-mode"
# Where "Check for Updates" looks for releases (owner/name on GitHub). Forks: set UPDATE_REPO.
UPDATE_REPO="${UPDATE_REPO:-ahendraatmaja/mac-travel-mode}"
[[ "$UPDATE_REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || { echo "UPDATE_REPO must look like owner/name"; exit 1; }

if ! /usr/bin/xcrun --find swiftc >/dev/null 2>&1; then
  echo "Travel Mode needs the Xcode Command Line Tools. Run: xcode-select --install"; exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"
RES="$APP/Contents/Resources"

# App (window + optional menu bar icon), universal: Apple silicon + Intel
OBJ="$ROOT/build/obj"; mkdir -p "$OBJ"
for arch in arm64 x86_64; do
  /usr/bin/xcrun swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" \
    -o "$OBJ/TravelMode-$arch" "$ROOT/src/app/main.swift"
done
/usr/bin/lipo -create -output "$APP/Contents/MacOS/TravelMode" "$OBJ/TravelMode-arm64" "$OBJ/TravelMode-x86_64"

# Helpers and the script the app drives (also universal)
ARCHS=(-arch arm64 -arch x86_64 -mmacosx-version-min=13.0)
/usr/bin/xcrun clang "${ARCHS[@]}" -O2 -o "$RES/bin/lockscreen" "$ROOT/src/lockscreen.c"
"$RES/bin/lockscreen" --check
/usr/bin/xcrun clang "${ARCHS[@]}" -fobjc-arc -O2 -o "$RES/bin/wifiname" "$ROOT/src/wifiname.m" \
  -framework Foundation -framework SystemConfiguration
/usr/bin/xcrun clang "${ARCHS[@]}" -fobjc-arc -O2 -o "$RES/bin/hotspot" "$ROOT/src/hotspot.m" \
  -framework Foundation -framework CoreWLAN -framework Security
# The hotspot helper reads a password from the keychain, so no other program may load code into it.
/usr/bin/codesign --force --options runtime -s - -i "$BUNDLE_ID.hotspot" "$RES/bin/hotspot" 2>/dev/null
cp "$ROOT/src/bin/travel-mode" "$RES/bin/travel-mode"
chmod +x "$RES/bin/travel-mode"
cp "$ROOT/assets/TravelMode.icns" "$RES/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>TravelMode</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>Travel Mode</string>
  <key>CFBundleDisplayName</key><string>Travel Mode</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
  <key>TMUpdateRepo</key><string>$UPDATE_REPO</string>
</dict>
</plist>
PLIST

/usr/bin/codesign --force --deep -s - "$APP" 2>/dev/null
/usr/bin/codesign --verify "$APP"
echo "Built $APP ($VERSION)"
