#!/bin/bash
# Run as the logged-in user. Only --install and --remove request privileges.
# Never restarts Core Audio, closes apps, or selects a default device.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
action=${1:---check}
[[ $# -le 1 && $EUID != 0 ]] || { echo "Run as the logged-in user with one action." >&2; exit 2; }
bundle=RotaryMicrophone.driver
src="$PWD/build/driver/$bundle"
base=/Library/Audio/Plug-Ins
target="$base/HAL/$bundle"
app=/Applications/Rotary.app
team=${ROTARY_TEAM:?Set ROTARY_TEAM to your 10-character Apple development team identifier}
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || { echo "Invalid team identifier" >&2; exit 1; }
fail() { echo "$*" >&2; exit 1; }
verify() {
    [[ -e "$1" && ! -L "$1" ]] || fail "Missing or linked item $1"
    codesign --verify --deep --strict -R="anchor apple generic and identifier \"$2\" and certificate leaf[subject.OU] = \"$team\"" "$1"
}
driver() {
    verify "$1" org.example.review.Rotary.MicrophoneDriver
    [[ -z "$(find "$1" ! -type d ! -type f -print)" ]] || fail "Unexpected bundle contents"
    plutil -lint "$1/Contents/Info.plist"
}
worker() {
    verify "$1" org.example.review.Rotary
    local voice="$1/Contents/MacOS/RotaryVoice"
    verify "$voice" org.example.review.Rotary.Voice
    /usr/bin/grep -aqF 'org.example.review.Rotary.RemoteMicrophone' "$voice" || fail "Update Rotary before installing the driver."
}
idle() {
    local status=0
    pgrep -ixq 'Rotary|RotaryVoice|RemoteCapture|PacketLogger' || status=$?
    [[ $status == 1 ]] || fail "Quit Rotary and wait for its helper to exit first."
}
for path in "$base" "$base/HAL"; do
    [[ -d "$path" && ! -L "$path" && "$(stat -f %u "$path")" == 0 && ! -w "$path" ]] || fail "Check ownership of $path"
done
case "$action" in
    --remove)
        driver "$target"
        idle
        dest=$(sudo /usr/bin/mktemp -d "$base/.Rotary-disabled.XXXXXXXX")
        sudo /bin/mv -n "$target" "$dest/$bundle"
        [[ ! -e "$target" ]] || fail "Could not move driver"
        echo "Moved driver outside HAL to $dest. No restart requested."
        exit 0 ;;
    --check|--check-build|--install) ;;
    *) fail "Use --check-build, --check, --install or --remove." ;;
esac
if [[ "$action" == --check-build ]]; then app="$PWD/build/mic/Rotary.app"; fi
worker "$app"
driver "$src"
[[ ! -e "$target" && ! -L "$target" ]] || fail "An item already exists at $target. Leaving it alone."
echo "Verified $app and $src"
echo "Available destination $target"
[[ "$action" == --install ]] || exit 0
idle
# Stage outside the scanned HAL folder. Copy only the signed payload files.
stage=$(sudo /usr/bin/mktemp -d "$base/.Rotary-install.XXXXXXXX")
sudo /bin/chmod 755 "$stage"
dest="$stage/$bundle"
for dir in "$dest" "$dest/Contents" "$dest/Contents/MacOS" "$dest/Contents/_CodeSignature"; do
    sudo /usr/bin/install -d -o root -g wheel -m 755 "$dir"
done
for name in Info.plist _CodeSignature/CodeResources MacOS/RotaryMicrophone; do
    mode=644
    if [[ $name == MacOS/* ]]; then mode=755; fi
    sudo /usr/bin/install -o root -g wheel -m "$mode" "$src/Contents/$name" "$dest/Contents/$name"
done
driver "$dest"
idle
[[ ! -e "$target" && ! -L "$target" ]] || fail "Destination changed"
sudo /bin/mv -n "$dest" "$target"
sudo /bin/rmdir "$stage"
driver "$target"
echo "Installed $target. No restart requested."
