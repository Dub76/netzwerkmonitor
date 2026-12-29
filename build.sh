#!/bin/sh
# Builds the app, installs it to ~/Applications and starts it. With --dmg it only writes the disk image for a release to dist.
set -e
cd "$(dirname "$0")"
version=0.1.0
swift build -c release -Xswiftc -gnone
app="dist/Netzwerkmonitor.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Netzwerkmonitor" "$app/Contents/MacOS/"
# Removes the paths of this Mac.
strip -x "$app/Contents/MacOS/Netzwerkmonitor"
# swift build records the deployment target as SDK, and macOS then draws the old window style with square corners.
vtool -set-build-version macos 15.0 "$(xcrun --show-sdk-version)" -replace -output "$app/Contents/MacOS/Netzwerkmonitor" "$app/Contents/MacOS/Netzwerkmonitor"
# Resources is generated from the icon file, again when that changed.
if [ ! -f Resources/Assets.car ] || [ -n "$(find Icon -newer Resources/Assets.car)" ]; then tools/make_icon.sh; fi
cp LICENSE Resources/Assets.car Resources/AppIcon.icns Map/countries.bin Map/world.json "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.dub76.netzwerkmonitor</string>
  <key>CFBundleName</key><string>Netzwerkmonitor</string>
  <key>CFBundleExecutable</key><string>Netzwerkmonitor</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>de</string>
  <key>CFBundleLocalizations</key><array><string>de</string></array>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --options runtime --sign - "$app"
[ "$1" = --no-install ] && exit
if [ "$1" = --dmg ]; then
  stage=$(mktemp -d)
  ditto "$app" "$stage/Netzwerkmonitor.app"
  ln -s /Applications "$stage/Applications"
  dmg="Netzwerkmonitor-$version-arm64.dmg"
  hdiutil create -quiet -ov -volname "Netzwerkmonitor" -srcfolder "$stage" -format UDZO "dist/$dmg"
  (cd dist && shasum -a 256 "$dmg" > "$dmg.sha256")
  exit
fi
mkdir -p "$HOME/Applications"
ditto "$app" "$HOME/Applications/Netzwerkmonitor.app"
# macOS can start the app again by itself after pkill, so look first.
pkill -x Netzwerkmonitor || true
sleep 1
pgrep -qx Netzwerkmonitor || open "$HOME/Applications/Netzwerkmonitor.app"
