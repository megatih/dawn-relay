#!/bin/bash
# A headless checkout check. Interactive Metal tests are in script/study.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PATH:$HOME/.blood/bin"
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --core ) ]]; then
    echo "usage: $0 [--core]" >&2
    exit 2
fi
for file in script/*.sh; do
    bash -n "$file"
done
for asset in assets/images/{Relay.icns,forge/models.bin} assets/audio/{Ascension,Impulse}.m4a; do
    if [[ ! -s "$asset" ]]; then
        echo "Missing game asset: $asset" >&2
        exit 1
    fi
done
plutil -lint native/Info.plist
blood --version
blood check
BLOOD_NO_VERDICT_CACHE=1 blood test
blood lint
mkdir -p build
blood build -o build/core
if [[ $# -eq 0 ]]; then
    ./script/build_and_run.sh --build
fi
