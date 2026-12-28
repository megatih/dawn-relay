#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
base="$PWD"
studio=build/ascension/bloodshot
revision=ff7732d4d40683674059ffa9d87e336167136947
if [[ ! -d "$studio" ]]; then
    git clone --depth 1 --branch v0.1.1 https://github.com/anomalyco/bloodshot.git "$studio"
fi
if [[ "$(git -C "$studio" rev-parse HEAD)" != "$revision" ]]; then
    echo "Expected Bloodshot v0.1.1 ($revision) in $studio. Existing checkout left untouched." >&2
    exit 1
fi
if [[ ! -x "$studio/.toolchain/blood-0.0.23-f3fc22cb0/bin/blood" ]]; then
    (cd "$studio" && ./scripts/bloodshot setup)
fi
mkdir -p assets/images/forge
cp script/forge.blood.in "$studio/src/examples/flagship/forge.blood"
cd "$studio"
./scripts/bloodshot build forge
target/forge --lint --json
target/forge --export-glb "$base/build/ascension/forge.glb" --at f0
target/forge --bank "$base/assets/images/forge/models.bin"
