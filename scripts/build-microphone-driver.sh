#!/bin/bash
# Local build only. Does not install, unload or restart an audio service.
set -euo pipefail
cd "$(dirname "$0")/.."
src=Tools/RemoteInput/Driver
out="$PWD/build/driver"
bundle="$out/RotaryMicrophone.driver"
worker="${1:-/Applications/Rotary.app/Contents/MacOS/RotaryVoice}"
codesign --verify --strict "$worker"
team=$(codesign -dv "$worker" 2>&1 | sed -n 's/^TeamIdentifier=//p')
[[ "$team" =~ ^[A-Z0-9]{10}$ ]]
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2;exit}')
test -n "$identity"
mkdir -p "$bundle/Contents/MacOS"
plutil -lint "$src/Info.plist"
cp "$src/Info.plist" "$bundle/Contents/"
flags=(-O2 -Wall -Wextra -Wno-unused-parameter -Werror -framework CoreFoundation)
clang "${flags[@]}" -fvisibility=hidden -bundle "-DROTARY_TEAM=\"$team\"" "$src/Driver.c" \
    -framework Security -o "$bundle/Contents/MacOS/RotaryMicrophone"
codesign --force --options runtime --sign "$identity" "$bundle"
codesign --verify --strict --deep -R="anchor apple generic and certificate leaf[subject.OU] = \"$team\"" "$bundle"
clang "${flags[@]}" -fobjc-arc -c "$src/WorkerTests.m" -o "$out/WorkerTests.o" -Wno-unused-command-line-argument
clang "${flags[@]}" "$src/HostTests.c" "$out/WorkerTests.o" -framework Foundation \
    -framework CoreAudio -framework AudioToolbox -o "$out/HostTests"
pid=$(pgrep -x -u "$(id -u)" RotaryVoice)
[[ "$pid" =~ ^[0-9]+$ ]]
"$out/HostTests" "$bundle" "$pid"
echo "Validated $bundle"
