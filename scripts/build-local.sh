#!/bin/sh
# Build a local development bundle without installing or launching it.
set -eu
cd "$(dirname "$0")/.."
build_product() {
    swift build --disable-automatic-resolution --product "$1"
}
build_product Rotary
bin=$(swift build --disable-automatic-resolution --show-bin-path)
app="build/Rotary.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "Resources/Info.plist" "$contents/Info.plist"
cp "$bin/Rotary" "$contents/MacOS/Rotary"
printf 'Built %s\n' "$app"
