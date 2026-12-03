#!/bin/sh
# Builds build/Rhei.app from the Swift package, ready to drag into /Applications.
set -eu
cd "$(dirname "$0")/.."

swift build -c release --product Rhei
binary="$(swift build -c release --show-bin-path)/Rhei"

app=build/Rhei.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Rhei"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Rhei</string>
    <key>CFBundleDisplayName</key><string>Rhei</string>
    <key>CFBundleIdentifier</key><string>app.rhei.mac</string>
    <key>CFBundleExecutable</key><string>Rhei</string>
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
codesign --force --sign "${identity:--}" "$app" 2>/dev/null \
    || codesign --force --sign - "$app" 2>/dev/null \
    || echo "warning: $app is not signed" >&2
echo "$app"
