# Development

## Build the game

Use an Apple silicon Mac running macOS 15 or later with Xcode and the Metal compiler. Check that `xcrun -sdk macosx metal --version` and `xcrun -sdk macosx --find metallib` work. If the compiler is missing, install the Metal toolchain in Xcode's Components settings.

The package pins [Blood 0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25). If you already have this compiler on PATH, skip the download. Otherwise, these commands install it under a temporary directory for this shell. Keep the compiler and its standard library together outside the game directory.

```sh
tools=$(mktemp -d)
archive=blood-0.0.25-macos-arm64.tar.gz
curl --proto '=https' -fsSL -o "$tools/$archive" "https://github.com/anomalyco/blood/releases/download/v0.0.25/$archive" &&
    (cd "$tools" && echo "d480f13c805a11a829297fd5dcc9cb0cef71fbcbbacae87725dd3edaabdbe566  $archive" | shasum -a 256 -c -) &&
    tar -xzf "$tools/$archive" -C "$tools" &&
    export PATH="$tools:$PATH"
blood --version
```

From the repository root, run `blood run --release` to use loose assets and compile shaders at runtime. This uses the same save folder as the packaged game. To keep a playtest separate, run `HOME="$(mktemp -d)" blood run --release` with Blood already on PATH.

| Command | Result |
| --- | --- |
| `./script/build_and_run.sh --build` | Compile the release executable and Metal library, bundle the resources in `dist/Dawn Relay.app`, ad hoc sign and verify |
| `./script/build_and_run.sh` | Build and open the app |
| `./script/build_and_run.sh --verify` | Build under `build/`, open a temporary copy with isolated saves, check that it stays alive for four seconds and close that copy |
| `./script/build_and_run.sh --debug` | Build and launch under LLDB |
| `./script/build_and_run.sh --logs` | Launch and stream logs for Dawn Relay |

The local packaging script does not submit the app to Apple for notarization. See [testing](testing.md) for the full verification command and the native campaign driver.

## Code map

| Path | Responsibility |
| --- | --- |
| [package.blood](../package.blood) and [main.blood](../main.blood) | Toolchain and native links, platform boundary, screen state, event loop and saves |
| [game/campaign](../game/campaign) | Mission goals, colony economics, save slots, expeditions and defense waves |
| [game/combat](../game/combat) | Formations, encounters, collision, weapons and movement |
| [ui](../ui) | Menu, colony, Armory and HUD controls |
| [renderer](../renderer) | Assemble camera, meshes, articulated units and effects from the simulation |
| [native/host.m](../native/host.m) | AppKit window, input, audio mixing and Metal command encoding |
| [shaders/relay.metal](../shaders/relay.metal) | Visibility, lighting, surfaces, water and compositing |
| [game/audio.blood](../game/audio.blood) | Sound synthesis and score state |

## Art pipeline

The packed mesh bank is included. To regenerate it, run `./script/forge.sh`. On first use, the script downloads [Bloodshot v0.1.1](https://github.com/anomalyco/bloodshot/tree/ff7732d4d40683674059ffa9d87e336167136947) into `build/ascension/bloodshot` and installs its own pinned Blood compiler. The script checks the toolkit commit before using it. It compiles and lints `script/forge.blood.in`, exports a GLB, then packs 151 parts at three detail levels into `assets/images/forge/models.bin`. The GLB stays in `build/ascension/forge.glb`. Regeneration replaces the tracked model bank, so review its diff before committing.

The bank contains 261,171 vertices, 335,140 triangles, six 128 × 128 surface layers and five 512 × 96 flow maps.

Bloodshot traces currents around boulders. Metal samples scene color and depth for water reflections and refraction, blending in sky where the reflected view leaves the screen. Dry scenes skip the water pass. Material swatches encode pigment variation, tangent slopes and roughness. Blood composes the parts into 18 building types, articulated craft, armored units, weapons, vegetation, rocks and water. For distant enemies, the renderer uses lighter bodies, wings and alternating groups of legs. A seven-metre overlap blends them into the close-up rigs. Metal selects mesh detail, compacts visible instances and performs indirect draws for camera and shadow passes. Contact shading uses scene depth in the colony and armory. MetalFX can scale the 3D scene on supported hardware. The interface stays at output resolution.

## Audio

Eight sections of the 128-second orchestral and electronic score share a playback clock. The mixer changes sections on the beat and crossfades according to enemy pressure, squad condition, bosses and mission results. A drum and bass layer responds to combat intensity. Panned effects briefly lower the score during impacts. A low descending signal marks a breach. A rising D–A–D figure sounds at a gate as gunfire briefly recedes.
