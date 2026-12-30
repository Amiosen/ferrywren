#!/bin/sh
# Builds macos/build/Ferrywren.app. Needs only Command Line Tools and Go.
# "./build-app.sh dmg" also packs it into macos/build/Ferrywren.dmg.
set -eu
cd "$(dirname "$0")"
[ -x core/bin/sing-box ] || ./build-core.sh
(cd core && go build -trimpath -ldflags "-s -w" -o bin/fwcore ./cmd/fwcore)
(cd macos && swift build -c release)

app=${APP:-macos/build/Ferrywren.app}
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp macos/.build/release/Ferrywren "$app/Contents/MacOS/"
cp core/bin/sing-box core/bin/fwcore "$app/Contents/Resources/"
cp -R core/data "$app/Contents/Resources/data"
cp macos/AppIcon.icns LICENSE "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Ferrywren</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>app.ferrywren.mac</string>
  <key>CFBundleExecutable</key><string>Ferrywren</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --deep --sign - "$app"
echo "Built $app"

if [ "${1:-}" = dmg ]; then
  stage=$(mktemp -d)
  cp -R "$app" "$stage/"
  ln -s /Applications "$stage/Applications"
  hdiutil create -quiet -volname Ferrywren -srcfolder "$stage" -ov -format UDZO macos/build/Ferrywren.dmg
  rm -rf "$stage"
  echo "Built macos/build/Ferrywren.dmg"
fi
