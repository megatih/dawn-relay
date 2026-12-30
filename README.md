# Dawn Relay

[![BloodPkg](https://bloodpkg.org/badge/megatih/dawn-relay.svg)](https://bloodpkg.org/pkg/megatih/dawn-relay/)

> [!TIP]
> **[LATEST UPDATE: Play DAWN RELAY in your browser!](https://megatih.synology.me/dawnrelay/)**

**A squad shooter and colony defense game for Apple silicon.** Steer a squad through upgrade gates, hold the road against alien swarms and spend the salvage on a colony that can survive the next siege.

[Download for Mac](https://github.com/megatih/dawn-relay/releases/latest) · [Player guide](docs/player-guide.md) · [How I built Dawn Relay](https://megatih.github.io/2026-12-28-building-dawn-relay-with-blood-and-codex/) · [Build from source](#build-from-source) · [Playtest results](docs/qa.md)

![A shielded squad fights the Swarm Queen in Heart of the Swarm](docs/images/swarm-queen.jpg)

## Play on Mac

You need **macOS 15 or later** on **Apple silicon**. Dawn Relay runs offline.

The [4.4.0 release](https://github.com/megatih/dawn-relay/releases/tag/v4.4.0) includes `Dawn-Relay.zip`, a checksum and license notices. **The app is ad hoc signed and has not been notarized by Apple.** macOS may block it on first launch. Read [Apple's app security guidance](https://support.apple.com/en-us/102445) or build from source below.

Download the ZIP and `SHA256SUMS.txt` into the same folder. In that folder, run `shasum -a 256 -c SHA256SUMS.txt`. After the check passes, expand the ZIP, move **Dawn Relay.app** to Applications and open it.

Choose **New Game** and an empty save slot. [Quick Tutorials](docs/player-guide.md#starting-a-colony) are on by default. Click **Got it** or press Return to dismiss each tip. You can disable or reset them for each colony in **Settings**.

Press Return in the colony to deploy. The squad fires automatically. Use the opening countdown to line up with your first upgrade gate.

| Action | Control |
| --- | --- |
| Steer | Mouse, A / D or ← / → |
| Change target priority | Q |
| Fire a charged heavy weapon | E |
| Release a charged pulse | Space |
| Pause or go back | Esc |
| Toggle full screen | Control–Command–F |

Combat includes bright flashes and camera shake. **Settings** offers reduced flashes, shake controls and a larger pointer. The [player guide](docs/player-guide.md) explains saving, recovery, building placement and specialist replacements.

## From the road to the Relay

| Storm Coast | The colony |
| --- | --- |
| ![Escort a convoy through a coastal storm](docs/images/storm-coast.jpg) | ![A fully developed colony with building levels and power use](docs/images/colony.jpg) |
| Protect the convoy and choose between extra crew and a specialist. | Connect buildings to the Relay, balance power and position defenses across 25 plots. |

- **Campaign** spans 25 missions, six objectives and five bosses. Try locked gear in the Armory before investing in upgrades.
- **Hold the Line** lets you build defenses across five lanes. Bank your haul between waves or keep fighting into endless mode.
- **Expeditions** offer branching routes, weather and perks. Veteran missions track a separate set of scores.

## How I built Dawn Relay

I gave myself a small project to try out Blood and Codex. Could I make one of those games where you steer a handful of soldiers through a gate and come out with an army?

The first playable version took 29 minutes. In [my illustrated development diary](https://megatih.github.io/2026-12-28-building-dawn-relay-with-blood-and-codex/), I follow the game from that five-mission prototype through the 4.3 playtest, explain why turning off the sound took the frame rate from 42 to 60 FPS, and share how much time and how many tokens Codex used.

## Build from source

Install [Blood 0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25) on your PATH and Xcode with the Metal toolchain. The model bank, icon and music are included.

```sh
git clone https://github.com/megatih/dawn-relay.git
cd dawn-relay
./script/build_and_run.sh --build
open "dist/Dawn Relay.app"
```

For a development run, use `blood run --release` at the repository root. Run `./script/verify.sh` to test and package the game.

[Architecture and asset generation](docs/development.md) · [Testing](docs/testing.md) · [Contributing](CONTRIBUTING.md) · [Changelog](CHANGELOG.md) · [Security](SECURITY.md)

## License

[MIT](LICENSE) covers the game code and original assets, including the music, icon and model bank. See [third-party notices](THIRD_PARTY_NOTICES.md) for the tools and platform components.
