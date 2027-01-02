#!/bin/sh
# Build Rotary Preview: Rotary to try out, with real devices or pretend ones. An
# app of its own, neither installed nor opened by this.
set -eu
cd "$(dirname "$0")/.."
sh scripts/check-barkit.sh
swift build --disable-automatic-resolution --configuration release --product RotaryPreview
bin=$(swift build --disable-automatic-resolution --configuration release --show-bin-path)
app="build/Rotary Preview.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS"
cp "Resources/RotaryPreview-Info.plist" "$contents/Info.plist"
# Shown in the window, so that an old copy can be told from a new one.
plutil -insert RotaryPreviewBuild -string "Built $(date '+%-d %B, %H:%M') from $(git describe --always --dirty)" \
    "$contents/Info.plist"
cp "$bin/RotaryPreview" "$contents/MacOS/RotaryPreview"
mkdir -p "$contents/Resources/Licenses"
cp LICENSE "$contents/Resources/Licenses/Rotary.txt"
cp Vendor/BarKit/LICENSE "$contents/Resources/Licenses/BarKit.txt"
cp Vendor/iRemote/LICENSE "$contents/Resources/Licenses/iRemote.txt"
# macOS remembers permissions by signature. With a development certificate they
# outlast a new build. Without one it has to ask again each time.
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')
codesign --force --sign "${identity:--}" "$app"
printf 'Built %s\n' "$app"
