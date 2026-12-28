# Testing Dawn Relay

Run the commands below from the repository root on an [Apple silicon development Mac](development.md). The automated package tests work without a game window.

```sh
./script/verify.sh
```

This checks the scripts, bundle metadata and required assets, runs `blood check`, runs the tests with verdict caching disabled, lints, builds the executable and creates a locally signed app. Use `--core` to skip packaging if the Metal compiler is unavailable. [GitHub Actions](../.github/workflows/verify.yml) uses the same commands on a macOS arm64 runner. Interactive tests and performance measurements require a local display and GPU.

## Native campaign walkthrough

```sh
./script/study.sh walk
```

Each study prints its own fresh directory under `build/anatomy/`. Keep the window open until the program exits. A walk uses an empty test slot in that directory and exercises the real screen and combat code with scripted input at 60 simulation steps per second. It buys upgrades, equips specialists, builds structures, verifies each saved checkpoint, plays all 25 missions and checks for the final results screen. It renders selected frames. Use the benchmark modes for frame timing.

A successful run writes `campaign.csv`, `frames.csv`, numbered PNGs and a `walk-*` folder with the earned checkpoints. Compare the results with the [4.3 campaign record](qa/campaign.csv). Allow about 500 MB per run.

The walkthrough accepts Quick Tutorials using Return while holding the pilot’s simulation input. Run `RELAY_TUTORIALS=off ./script/study.sh walk` for the same route with tips switched off on New Game. Compare both `campaign.csv` and `frames.csv` for identical outcomes and simulation ticks.

To play the closing sections and boss fights from the latest successful walk, run the following in the same checkout.

```sh
walk=$(ls -dt "$PWD"/build/anatomy/walk.*/walk-* | head -1)
RELAY_REPLAY="$walk" ./script/study.sh live
```

The live build replays the lead-up to each encounter, then hands over the controls. Left arrow turns assistance off, right arrow restores it. Steer with A/D. Set `RELAY_BOSSES=1` to skip directly to the five boss fights. These test controls are absent from the distributed game.

## Other inspection modes

Run `./script/study.sh MODE` to build and launch a study. Append `--build-only` to compile without opening a window. The script assembles an isolated copy from the current game and the drivers in [script](../script).

| Mode | Output |
| --- | --- |
| `still`, `fall` | Model and combat stills, or five frames of each staged boss defeat |
| `tutorial`, `tutorialclip` | Tutorial stills from New Game through advanced screens, or a 60 FPS preview of the first tips and gate encounter in the same raw format as `clip` |
| `flow` | 33 interface, campaign and inspection views |
| `review` | Armory trials, defense gun visibility, field guide and colony screens |
| `clip`, `movie`, `tour` | Raw review, model or interface footage in `frames.bgra` and `mix.f32` at 1440 × 810, 60 FPS and 44.1 kHz stereo. Allow about 280 MB per second of footage. |
| `bench` | Six combat scenes with 24 soldiers, including a drone stress test |
| `worldbench` | Full colony, orbit camera, aircraft tracking, night lighting and river |
| `arrivalbench` | Deployment, wave 19 of Hold the Line and five mission finishes |

Each benchmark writes `profile.csv` for a sequence of 1,680 frames, switching from 2880 × 1620 to 3840 × 2160. See the [4.3 QA report](qa.md#metal-performance) for the timing method and comparison data.

## Before a release

1. Run the full verification script on a clean checkout and `./script/build_and_run.sh --verify` for a short isolated launch.
2. Check a fresh slot, steering, targeting, the upgrade gates, pause and restart. Verify audio transitions, cursor alignment and text after resizing and switching to full screen.
3. Run the campaign walkthrough and inspect the captured frames. Test changes to side modes directly.
4. Extract the release ZIP to an empty folder. Verify its version, resources, architecture and signature with `codesign --verify --deep --strict --verbose=2 "Dawn Relay.app"`. Record the ZIP checksum and state the actual signing and notarization status in the release notes.
