# Shardhold

## Getting started on Mac

1. Unzip `Shardhold-phase0.zip`. You should see a `Shardhold` folder with `project.godot` inside it.
2. Open **Godot 4.7.x** (4.7.2 stable is the version this project was made with; use the standard build, not .NET).
3. Choose **Import**, select `project.godot` inside that folder, and confirm.
4. Press **F5**, or open `scenes/main.tscn` and run it.

macOS may ask you to allow Godot the first time you open it (System Settings → Privacy & Security, or the "Open Anyway" button on the Gatekeeper dialog). After that, the editor and the game window start normally.

Phase 0 of a top-down fantasy RTS in the Warcraft II / StarCraft line: a square tile grid, colored-box placeholders, and a simulation that can be recorded and replayed to the same state.

This build is an engine skeleton. There is no finished art, no audio, and no network code. Humans and Orcs are data, not a full faction roster. The thing it has to prove is the architecture: every order is a command, the simulation does not use frame time or floating-point game state, and a recorded match replays to the same hash.

The window is a 64×64 skirmish. You are the blue Humans in the south-west. The red Orcs in the north-east are a scripted opponent. Your three peasants start idle. Right-click the gold mine and the trees, then build a barracks and train troops.

There is no main menu. F2 restarts the same seed. F3 restarts on the next seed.

## Controls

| Action | Binding |
| --- | --- |
| Select | Left click. Drag a box to select your units. Shift adds. |
| Move / gather / attack | Right click ground, a tree, a gold mine, or an enemy. |
| Resume construction | Right-click your unfinished building with a worker selected. |
| Attack-move | `A`, then left click. Also the button on the command card. |
| Stop | `S`, or the Stop button. |
| Build barracks | `B` with a worker selected, then left click a legal footprint. Right click or Esc cancels. |
| Train | Select your Town Hall or Barracks and press the button, or `T` / `R` for the first and second unit. |
| Control groups | Ctrl or Cmd plus `1`–`9` to assign. Press the number to recall. Press it twice to center the camera. |
| Camera | Arrow keys, edge scroll, middle-mouse drag. `W` `Q` `E` `D` pan as well. `A` and `S` pan only when nothing is selected, because those keys are orders. |
| Zoom | Mouse wheel, toward the cursor. |
| Pause | `P` |
| Save replay | `F8` writes `user://replays/manual.json` |
| Watch that replay | `F9`. The camera still works. Orders do not. |

Orders are applied 4 simulation ticks (0.2 seconds) after you issue them. That delay is the lockstep input buffer. It is small, and it is why a click does not move a unit on the same frame.

The top bar is gold, timber, stone, supply, and the upkeep band. Stone stays at 0. The left panel is the debug overlay: tick, state hash, FPS, seed, supply, and the same upkeep band.

## Supply and upkeep

Supply is the number of living units plus units sitting in a training queue. The hard cap is **160**. Only gold is taxed, and only when a worker drops it off:

| Supply | Gold kept |
| --- | --- |
| 0–60 | 100% (Untaxed) |
| 61–100 | 70% (Levy) |
| 101–160 | 40% (Tithe) |

The bands live in `data/upkeep.json`.

## Run the determinism test

From a terminal, with Godot on your PATH or passed in:

```sh
# Mac, typical app layout
tools/run_determinism_test.sh /Applications/Godot.app/Contents/MacOS/Godot

# or, if `godot` is already on PATH
godot --headless --path /path/to/Shardhold -- --determinism-test
```

The test is headless. It does not open a window. A passing run prints `DETERMINISM PASS` and exits 0. It:

1. Checks integer division, the damage example, and the upkeep bands.
2. Checks that A* around a blocked tile is stable, and that the skirmish map has a path from hall to hall.
3. Spawns a footman and a grunt on adjacent tiles and checks the damage formula.
4. Fills supply to 160 and checks that training is rejected, then frees one point and checks that training spends gold.
5. Plays a 2000-tick scripted match twice (human script + orc AI) and requires the same final hash and the same command stream.
6. Writes the replay to `user://replays/determinism.json`, loads it, plays it back with the AI turned off, and requires every recorded checksum and the final hash to match.

On macOS that `user://` file is under `~/Library/Application Support/Godot/app_userdata/Shardhold/replays/`. On Linux it is under `~/.local/share/godot/app_userdata/Shardhold/replays/`.

A shorter boot check, two 600-tick AI-only runs:

```sh
godot --headless --path /path/to/Shardhold -- --smoke
```

## What is in this phase

- 64×64 test map: grass, trees, two gold mines, rocks, a river with one bridge, a couple of ponds.
- Deterministic 8-direction A* (cardinal cost 10, diagonal 14, no corner cutting).
- Workers mine gold and chop timber, then haul the load to the town hall. Gold is taxed on deposit.
- Town hall trains the worker. Barracks trains a melee unit and a ranged unit. A worker places a 3×3 barracks with a green or red footprint.
- Melee and ranged combat, hit points, armor, death. Damage is `base × type modifier × 10 / (10 + armor)` in integer arithmetic. The modifier is a percent from `data/combat.json` (100 means ×1).
- A scripted Orc opponent that gathers, builds a barracks, trains a handful of units, and attack-moves. It uses the same command queue as the player.
- Replay record and playback. F8 / F9 in game, and the headless test above.
- Debug overlay with tick, hash, FPS, and the upkeep band.

## What is stubbed

- **Stone.** It is a resource id, a stockpile, a HUD counter, and a row in `data/resources.json` with `"stub": true`. There is no stone on the map. Ordering a worker onto stone is rejected.
- **Audio.** None.
- **Art.** Flat colored tiles and shapes. Workers are circles, melee units are squares, ranged units are diamonds, buildings are blocks with a lighter top edge.
- **Ranged attacks** resolve on the tick they fire. There is no projectile entity.
- **Fog of war, heroes, upgrades, farms, and a second production building.** Not in this phase. Supply is not produced by buildings; the cap is global.
- **The Orc player** is a script, not a reactive Easy AI. It does not retreat, scout, or repair.
- **Multiplayer.** The command stream and the fixed tick are the seam. There is no socket code.
- **Web export.** `export_presets.cfg` has a Web preset. You still need the matching export templates installed from the editor (Editor → Manage Export Templates) before Project → Export will produce HTML. This repository does not contain a built web package.

## Phase 1

A full Humans vs Orcs skirmish against an Easy AI:

- The rest of the v1 roster and buildings, including a supply building, with stone gathering turned on in data.
- Rally points, a real build queue UI, and attack-move formations that hold together.
- An Easy AI with a build order, a second production cycle, and a retreat when the wave dies.
- Fog of war driven by the sim, still integer and still in the checksum.
- One more map, and a lockstep host/client that ships the same command records the replay already stores.
- Replace the colored blocks one unit at a time without touching the simulation.
