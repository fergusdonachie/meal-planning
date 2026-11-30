#!/bin/zsh
# Builds "The Weekly Table.app" (universal arm64 + x86_64) and a drag-to-install DMG into macos/build/.
# Usage: macos/build.sh [--install]   (--install copies the app into ~/Applications)
set -euo pipefail
cd "$(dirname "$0")"
NAME="The Weekly Table"
VERSION="1.3.0"
OUT=build
APP="$OUT/$NAME.app"
rm -rf "$OUT"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Binary
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos13.0" main.swift Shop.swift -o "$OUT/bin-$arch"
done
lipo -create "$OUT"/bin-* -output "$APP/Contents/MacOS/WeeklyTable"; rm "$OUT"/bin-*

# Shop window: the supermarket companion panel, unchanged, plus the Chrome API shim
mkdir -p "$APP/Contents/Resources/shop"
cp ../extension/{panel.html,panel.css,panel.js,model.js,product-reader.js} chrome-shim.js "$APP/Contents/Resources/shop/"

# Icon
swift make_icon.swift "$OUT/icon.png"
ICONSET="$OUT/AppIcon.iconset"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$OUT/icon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$OUT/icon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"; rm -rf "$ICONSET" "$OUT/icon.png"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>uk.donachie.weeklytable</string>
  <key>CFBundleExecutable</key><string>WeeklyTable</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.food-and-drink</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>uk.donachie.weeklytable.signin</string>
    <key>CFBundleURLSchemes</key><array><string>weeklytable</string></array>
  </dict></array>
</dict></plist>
PLIST

# Ad-hoc sign so Gatekeeper treats it as one bundle (not notarised)
codesign --force --deep --sign - "$APP"

# DMG with an Applications shortcut
STAGE="$OUT/dmg"; trap 'rm -rf "$STAGE"' EXIT; mkdir -p "$STAGE"; cp -R "$APP" "$STAGE/"; ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$NAME" -srcfolder "$STAGE" -ov -format UDZO "$OUT/TheWeeklyTable-$VERSION.dmg" >/dev/null
rm -rf "$STAGE"

if [[ "${1:-}" == "--install" ]]; then
  mkdir -p ~/Applications; rm -rf ~/Applications/"$NAME.app"; cp -R "$APP" ~/Applications/
  # Make weeklytable:// sign-in links open the installed copy, not the build output.
  LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  "$LSR" -u "$PWD/$APP" "$PWD/$STAGE/$NAME.app" 2>/dev/null || true
  "$LSR" -f ~/Applications/"$NAME.app"
  echo "Installed to ~/Applications/$NAME.app"
fi
echo "Built $APP and $OUT/TheWeeklyTable-$VERSION.dmg"
