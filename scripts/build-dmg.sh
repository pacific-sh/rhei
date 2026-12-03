#!/bin/sh
# Packs build/Rhei.app into build/Rhei.dmg, beside a shortcut to /Applications.
set -eu
cd "$(dirname "$0")/.."

app=build/Rhei.app
image=build/Rhei.dmg
volume=$(mktemp -d)

trap 'rm -rf "$volume"' EXIT

cp -R "$app" "$volume/"
ln -s /Applications "$volume/Applications"

hdiutil create -quiet -ov -format UDZO -volname Rhei -srcfolder "$volume" "$image"

echo "$image"
