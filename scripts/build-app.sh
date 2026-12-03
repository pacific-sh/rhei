#!/bin/sh
# Builds build/Rhei.app from the Swift package, ready to drag into /Applications.
# A release names its version: scripts/build-app.sh 0.2
set -eu
cd "$(dirname "$0")/.."

version="${1:-}"
app=build/Rhei.app
contents="$app/Contents"

build_binary() {
    swift build -c release --product Rhei
}

assemble_bundle() {
    binary="$(swift build -c release --show-bin-path)/Rhei"

    rm -rf "$app"
    mkdir -p "$contents/MacOS" "$contents/Resources"

    cp "$binary" "$contents/MacOS/Rhei"
    cp Resources/AppIcon.icns "$contents/Resources/"
    cp Resources/Info.plist "$contents/"
}

stamp_version() {
    [ -n "$version" ] || return 0

    plutil -replace CFBundleShortVersionString -string "$version" "$contents/Info.plist"
    plutil -replace CFBundleVersion -string "$version" "$contents/Info.plist"
}

# A stable certificate keeps the app the same to the keychain across rebuilds.
# Without one the signature is ad hoc, and the keychain asks after every build.
sign() {
    certificate=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ { print $2; exit }')

    codesign --force --sign "${certificate:--}" "$app" 2>/dev/null || codesign --force --sign - "$app"
}

build_binary
assemble_bundle
stamp_version
sign

echo "$app"
