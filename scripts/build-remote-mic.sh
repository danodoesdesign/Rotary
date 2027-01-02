#!/bin/bash
# This private build uses the owner's Additional Tools image. Do not distribute it.
set -euo pipefail
cd "$(dirname "$0")/.."
sh scripts/check-barkit.sh
swift build -c release --disable-automatic-resolution --product Rotary
bin=$(swift build -c release --disable-automatic-resolution --show-bin-path)
mkdir -p build/input
out="$PWD/build/input"
mkdir -p "$out"
(cd Tools/RemoteInput && python3 -B embed.py "$out")
args=()
while IFS= read -r arg || [[ -n "$arg" ]]; do args+=("$arg"); done < "$out/assets.args"
swiftc -swift-version 5 -O -parse-as-library Sources/RotaryCore/SiriRemote/{VoiceReports,VoiceService}.swift Tools/RemoteInput/Daemon.swift "$out/AppleAssets.swift" "${args[@]}" -o "$out/RemoteCapture"
"$out/RemoteCapture" --verify
out="$PWD/build/input"
cd Tools/RemoteInput
clang -Wall -O2 -DROTARY_HAL=1 -fobjc-arc -c Input.m -o "$out/Input.o"
clang -Wall -O2 -c Speex.c -o "$out/Speex.o" $(pkg-config --cflags libavcodec libavutil)
swiftc -O -parse-as-library -import-objc-header Native.h ../../Sources/RotaryCore/SiriRemote/VoiceProtocol.swift SpeexStream.swift AudioWorker.swift "$out/Input.o" "$out/Speex.o" -framework CoreAudio -framework AudioToolbox $(pkg-config --libs libavcodec libavutil) -o "$out/RotaryVoice"
cd ../..
app=build/mic/Rotary.app
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources/Licenses" "$contents/Library/LaunchDaemons"
cp Resources/Info.plist "$contents/"
plutil -insert NSAudioCaptureUsageDescription -string "Rotary routes only its muted Siri Remote audio to the selected dictation input." "$contents/Info.plist"
cp "$bin/Rotary" "$out/RotaryVoice" "$out/RemoteCapture" "$contents/MacOS/"
cp Tools/RemoteInput/org.example.review.Rotary.RemoteCapture.plist "$contents/Library/LaunchDaemons/"
cp LICENSE "$contents/Resources/Licenses/Rotary.txt"
cp Vendor/BarKit/LICENSE "$contents/Resources/Licenses/BarKit.txt"
cp Vendor/iRemote/LICENSE "$contents/Resources/Licenses/iRemote.txt"
id=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2;exit}')
test -n "$id"
codesign --force --options runtime --identifier org.example.review.Rotary.RemoteCapture --sign "$id" "$contents/MacOS/RemoteCapture"
codesign --force --identifier org.example.review.Rotary.Voice --sign "$id" "$contents/MacOS/RotaryVoice"
codesign --force --options runtime --sign "$id" "$app"
codesign --verify --strict --deep "$app"
"$contents/MacOS/RemoteCapture" --verify
plutil -lint "$contents/Library/LaunchDaemons/org.example.review.Rotary.RemoteCapture.plist"
# Run the service handshake only from /Applications/Rotary.app. Querying
# SMAppService here can associate the daemon with this temporary build.
