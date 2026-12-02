#!/bin/sh
# Builds build/Trope.app from the Swift package, ready to drag into /Applications.
set -eu
cd "$(dirname "$0")/.."

swift build -c release --product Trope
binary="$(swift build -c release --show-bin-path)/Trope"

app=build/Trope.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Trope"
cp Resources/AppIcon.icns Resources/AppIcon-Dark.png "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Trope</string>
    <key>CFBundleDisplayName</key><string>Trope</string>
    <key>CFBundleIdentifier</key><string>app.trope.mac</string>
    <key>CFBundleExecutable</key><string>Trope</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
# A stable certificate keeps the app the same to the keychain across rebuilds;
# without one, sign ad hoc (the keychain will then ask after every build).
identity=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')
codesign --force --sign "${identity:--}" "$app" >/dev/null 2>&1 || codesign --force --sign - "$app" >/dev/null 2>&1 || true
echo "$app"
