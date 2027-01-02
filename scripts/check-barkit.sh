#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
manifest="$PWD/scripts/BarKit.sha256"
export LC_ALL=C
test ! -L Vendor && test ! -L Vendor/BarKit || exit 1
cd Vendor/BarKit
if [ -n "$(find . -type l -print)" ]; then
    echo "BarKit must contain only in-repository files." >&2
    exit 1
fi
expected=$(cut -c 67- "$manifest")
actual=$(find . -type f -print | sed 's|^\./||' | sort)
if [ "$actual" != "$expected" ]; then
    echo "The bundled BarKit files differ from the pinned revision." >&2
    exit 1
fi
shasum -a 256 --quiet --check "$manifest"
