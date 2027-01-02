#!/bin/sh
# Build a local development bundle without installing or launching it.
set -eu
cd "$(dirname "$0")/.."
sh scripts/check-barkit.sh
build_product() {
    swift build --disable-automatic-resolution --product "$1"
}
build_product Rotary
bin=$(swift build --disable-automatic-resolution --show-bin-path)
app="build/Rotary.app"
contents="$app/Contents"
if [ -e "$contents/MacOS/RemoteCapture" ] || [ -e "$contents/MacOS/RotaryVoice" ]; then
    echo "Move the old microphone build out of build/Rotary.app first." >&2
    exit 1
fi
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "Resources/Info.plist" "$contents/Info.plist"
cp "$bin/Rotary" "$contents/MacOS/Rotary"
mkdir -p "$contents/Resources/Licenses"
cp LICENSE "$contents/Resources/Licenses/Rotary.txt"
cp Vendor/BarKit/LICENSE "$contents/Resources/Licenses/BarKit.txt"
cp Vendor/iRemote/LICENSE "$contents/Resources/Licenses/iRemote.txt"
printf 'Built %s\n' "$app"
