#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PATH:$HOME/.blood/bin"
mode="${1:-run}"
case "$mode" in
    run|--build|--verify|--debug|--logs|--telemetry) ;;
    *) echo "usage: $0 [--build|--verify|--logs|--telemetry|--debug]" >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || exit 2
mkdir -p build
app="$PWD/dist/Dawn Relay.app"
if [[ "$mode" == --verify ]]; then
    smoke=$(mktemp -d "$PWD/build/smoke.XXXXXX")
    app="$smoke/Dawn Relay.app"
fi
contents="$app/Contents"
bin="$contents/MacOS/Dawn Relay"
mkdir -p "$contents/MacOS" "$contents/Resources"
blood build --release -o build/relay
xcrun -sdk macosx metal -fmodules-cache-path=build/metal-cache -c shaders/relay.metal -o build/relay.air
xcrun -sdk macosx metallib build/relay.air -o "$contents/Resources/relay.metallib"
cp build/relay "$bin"
cp assets/images/forge/models.bin assets/audio/Ascension.m4a assets/audio/Impulse.m4a assets/images/Relay.icns "$contents/Resources"
cp native/Info.plist "$contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
case "$mode" in
    --build) ;;
    --verify)
        # Use private save slots and only signal the child we launched.
        HOME="$smoke" "$bin" &
        child=$!
        trap 'kill -TERM "$child" 2>/dev/null || true; wait "$child" 2>/dev/null || true' EXIT
        sleep 4
        kill -0 "$child"
        echo "Dawn Relay stayed running for four seconds."
        ;;
    --debug) exec lldb "$bin" ;;
    --logs|--telemetry)
        open -n "$app"
        /usr/bin/log stream --style compact --predicate 'process == "Dawn Relay"'
        ;;
    run) open "$app" ;;
esac
