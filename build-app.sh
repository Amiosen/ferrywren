#!/bin/sh
# Builds macos/build/Ferrywren.app. Needs only Command Line Tools and Go.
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
cp macos/AppIcon.icns "$app/Contents/Resources/"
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
