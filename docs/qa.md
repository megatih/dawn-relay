# Dawn Relay 4.3 player QA

28 December 2026 · Apple M6 · macOS

**All 25 missions cleared. Seven findings fixed and retested.** No blocking issue surfaced in the tested routes. The full campaign was automated. Live sessions covered the opening, all six objective types, the five bosses, the ending and entry into Veteran.

[Mission results](qa/campaign.csv) · [Reproduction steps](testing.md)

## Fixes by priority

P1 affects what players can use, P2 affects controls or visibility, and P3 affects how players understand the game. Every item below was retested.

### P1 · Locked specialists deployed with the saved role

At Barracks level 1, choose Loadout → Spec III → Drone operator → Test range. In 4.2 the model changed, yet the selected operator fielded zero drones.

The range now assigns roles from the trial kit before spawning the squad. Two drones were present on the first approach and still active after contact. Esc left the saved loadout intact.

### P2 · Crew and shields changed at first contact

With the full test colony, entering the range showed 15 soldiers and 11 Fortress shields. Four seconds later, nine soldiers and four shields disappeared without a hit.

The range starts at its practice values of six crew and seven Fortress shields, or four for other shields. They stay consistent through the countdown.

### P2 · Defense guns obscured the squad

Deploy to Colony Under Siege with a center mount. Cross it with a wide formation. The gun and its glow covered soldiers and made hit positions hard to judge.

Guns now fade as soldiers cross their lane. Deck rings mark mount locations. Distant lanes stay solid. Fire origin, targeting and damage are unchanged.

### P2 · A specialist marked USED could join twice

Assign Drone operator in Spec I. Click the same role in Spec II and launch a trial. The trial accepted an incompatible kit.

Used entries are disabled. The duplicate test now retains one operator and two drones. A TRIAL marker distinguishes a selected locked item from equipped gear.

### P2 · Abilities looked ready during the countdown

Start a trial or expedition with charged abilities and press E or Space during approach. Heavy could create a stationary attack before combat, and Pulse could fire later without a fresh press.

Charged abilities now show Standby during approach. Mouse and keyboard presses leave both charges alone until combat starts. Steering and priority still work immediately.

### P3 · Extra targets looked like a counting error

Iron Foundry needs four cores to extract. The fifth earns a bonus star. Destroying six could show 6/4, and rescue beacons had the same problem.

Briefings give the actual target for the mission or expedition. Once met, the HUD pairs the total with a check. The colony previews bonus goals after the opening tips, when no restart is pending.

### P3 · The guide omitted consequences of breaches

How to Play mentioned the streak and Pulse penalty but left out hull, guns and salvage. Locked equipment trials were easy to miss.

The guide now explains disabling guns, losing hull and Harvester theft, along with how to try locked gear.

## Native play and automation

The signed app ran in a temporary home. The tester started slot 1, tried a locked Drone operator, steered with A/D, changed targeting with Q, paused, quit during First Light and relaunched. Continue offered Mission 01 interrupted. Restart returned to the opening gates with the saved squad. The tester resized the window from 2880 × 1684 to 1800 × 1144 Retina pixels including the title bar, entered 6720 × 3780 full screen and returned to the smaller window. The Metal drawable is capped at 3840 × 2160.

The live encounters used a separate native QA build with the game’s AppKit controls, Metal renderer and combat code. It loaded earned deployments, replayed the lead-up and handed over the closing stretch of First Light, Storm Coast, Iron Foundry, Colony Under Siege and Ashfall, plus the full boss fights. The tester used live steering, targeting and ability inputs alongside automated dodging and firing. The World Eater defeat led to the transmission and results. Clicking Veteran returned to mission one with the upgraded colony.

The first checkpoint session captured individual frames and ran more slowly. The second boss sequence ran without capture. The live final results showed 1,306 kills and 1,140 salvage for the final battle. The scripted run recorded 1,315 kills and 1,105 salvage. Both showed 70 stars and 20 perfect missions.

![Five bosses and the last collapse](images/bosses.jpg)

The full run used scripted input from an empty slot. It steered at 60 simulation steps per second and rendered selected frames. It bought upgrades through the colony UI, used the Armory and built four structures from salvage. It read back each deployment checkpoint and the clear saved at each arrival. No levels were unlocked by the test driver. The run earned 70 of 75 stars with 20 perfect missions. This is one repeatable route, so it cannot predict a new player’s win rate.

| Boss | Final hit after spawn | Crew remaining | Stars |
| --- | ---: | ---: | ---: |
| Hive Colossus | 12.57 s | 18 | 3/3 |
| Siege Leviathan | 22.58 s | 18 | 3/3 |
| Swarm Queen | 25.88 s | 15 | 3/3 |
| Iron Cathedral | 23.72 s | 18 | 3/3 |
| World Eater | 27.75 s | 21 | 3/3 |

The times above come from the scripted run at 60 steps per second. The bonus clock stops on the last hit, before the collapse.

All 122 tests passed with cached verdicts disabled, including all 55 Armory entries across six tabs, three save slots, replacement and restore, expedition and defense restarts, wave extraction, Veteran progression and all six ending choices. The 55 entries include repeated specialist choices across the three slots. Side mode coverage included screen checks and automated tests. A complete manual Veteran campaign and an endless run were outside this pass. Blood check, lint and the native build passed. The app and an extracted copy of its ZIP passed strict signature verification. The signature is local and the app is not notarized.

## Metal performance

4.3 averaged 59.37–60.00 FPS, with occasional longer intervals in combat. The longest confirmed interval was 50.0 ms between frames 2 and 3. The apparent 66.7 ms arrival gap spans frames 476 to 480 with three missing timestamps, so it cannot establish a hitch. A fresh 4.2 run showed similar GPU times and the same five long combat intervals across both resolutions. These short runs do not establish sustained performance or a speedup.

| Scene | Output | Valid frames | Avg FPS | GPU p95 | Gaps | Longest | 4.2 FPS | 4.2 GPU p95 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Combat | 2880 × 1620 | 477 | 59.37 | 22.87 ms | 4 | 50.0 ms | 59.50 | 23.61 ms |
| Combat | 3840 × 2160 | 1200 | 59.95 | 21.02 ms | 1 | 33.3 ms | 59.95 | 20.80 ms |
| Colony | 2880 × 1620 | 474 | 60.00 | 22.02 ms | 0 | 16.7 ms | 60.00 | 22.04 ms |
| Colony | 3840 × 2160 | 1200 | 60.00 | 20.82 ms | 0 | 16.7 ms | 60.00 | 20.63 ms |
| Approaches and arrivals | 2880 × 1620 | 475 | 60.00 | 22.88 ms | 0 | 16.7 ms | 59.62 | 22.83 ms |
| Approaches and arrivals | 3840 × 2160 | 1200 | 60.00 | 21.14 ms | 0 | 16.7 ms | 59.95 | 21.35 ms |

Each scene ran for 1,680 frames on Apple M6. The table uses consecutive valid frame pairs for average FPS (1,000 divided by mean presentation interval in ms) and the nearest rank for GPU p95. Gaps count intervals over 25 ms. Skipped frame IDs, invalid timestamps and intervals across the resolution change are excluded. All columns refer to 4.3 except the last two, which use a fresh 4.2 run. The 3D scene rendered at 2880 × 1620 or 3456 × 1944 with MetalFX upscaling at 4K. The UI rendered at output resolution. The combat test used 24 soldiers and peaked at 2,098 effects.

| Raw timings | 4.3 | 4.2 control |
| --- | --- | --- |
| Combat | [CSV](qa/bench.csv) | [CSV](qa/control-bench.csv) |
| Colony | [CSV](qa/worldbench.csv) | [CSV](qa/control-worldbench.csv) |
| Approaches and arrivals | [CSV](qa/arrivalbench.csv) | [CSV](qa/control-arrivalbench.csv) |

## Design and balance recommendations

These are observations for a future playtest. The changes leave combat balance, rewards and progression costs intact.

1. **Review the sabotage medal first.** The scripted pilot destroyed all six targets on each of the four sabotage missions but took 15–20 hits. The ten-hit goal cost four of the five missed stars. Show the live hit count beside the optional goal, then test that threshold with newer players.
2. **Give surplus salvage a purpose.** The run ended with 16,385 salvage after maxing the three core facilities and building four additional structures. Try optional base projects or alternate tower upgrades in a future playtest. This route did not fill every plot.
3. **Test drone readability in dense fights.** The camera can line up several orbiting drones at the edge of a wide formation. Try staggered heights and compare how quickly players pick out warning circles against the Queen and Iron Cathedral.
