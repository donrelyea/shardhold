# Shardhold

## Getting started on Mac

1. Unzip `Shardhold-phase1.zip`. You should see a `Shardhold` folder with `project.godot` inside it.
2. Open **Godot 4.7.x** (4.7.2 stable is the version this project was made with; use the standard build, not .NET).
3. Choose **Import**, select `project.godot` inside that folder, and confirm.
4. Press **F5**, or open `scenes/main.tscn` and run it.

macOS may ask you to allow Godot the first time you open it (System Settings → Privacy & Security, or the "Open Anyway" button on the Gatekeeper dialog). After that, the editor and the game window start normally.

Phase 1 is a Humans versus Orcs skirmish. Both races have the full 11-unit roster and the v1 building list. Stats, costs, and the damage matrix live in `data/`. The simulation is still a 20-tick integer lockstep: orders are commands, replays hash-match, and the picture on screen is only interpolation.

The game opens on a skirmish menu: your race, the opponent's race, the map, Easy difficulty (the numbers are in `data/ai.json`), and a seed. You start with a hall, seven workers, and a stockpile of gold, timber, and stone. The other side is an Easy AI that gathers, builds, scouts, defends, and attacks in waves. Destroy every enemy building to win. A destroyed town hall can be rebuilt by a worker if anything else of yours is still standing.

Two maps ship: River skirmish, and Crossroads, which has four start corners and is played 1v1 on the south-west and north-east.

## Controls

| Action | Binding |
| --- | --- |
| Select | Left click. Drag a box to select your units. Shift adds. |
| Move / gather / attack | Right click ground, a tree, a gold mine, or an enemy. |
| Resume construction | Right-click your unfinished building with a worker selected. |
| Attack-move | `A`, then left click. Also the button on the command card. |
| Stop | `S`, or the Stop button. |
| Build | With a worker selected, use the command buttons, then left click a legal footprint. Right click or Esc cancels. |
| Repair | Right-click your damaged building with a worker selected. |
| Rally | Select one building and right-click the ground. New units walk there. The queue holds 5. |
| Train | Select a production building and press the unit button, or `T` / `R` for the first and second. |
| Upgrade / research | Select the building. Keep, towers, and walls upgrade in place. Weapon, armor, and Masonry research at the blacksmith. |
| Abilities | Shield Wall, Berserk, and Flame Burst are buttons on the unit. Mend, Brace, Lance Charge, Banner Aura, and Fight Back run on their own. Other abilities are listed in `data/abilities.json` with `"implemented": false`. |
| Control groups | Ctrl or Cmd plus `1`–`9` to assign. Press the number to recall. Press it twice to center the camera. |
| Camera | Arrow keys, edge scroll, middle-mouse drag. `W` `Q` `E` `D` pan as well. `A` and `S` pan only when nothing is selected, because those keys are orders. |
| Zoom | Mouse wheel, toward the cursor. |
| Pause | `P` |
| Save replay | `F8` writes `user://replays/manual.json` |
| Watch that replay | `F9`. The camera still works. Orders do not. |

Orders are applied 4 simulation ticks (0.2 seconds) after you issue them. That delay is the lockstep input buffer. It is small, and it is why a click does not move a unit on the same frame.

The top bar is gold, timber, stone, supply against the supply your buildings provide, and the upkeep band. The left panel is the debug overlay: tick, state hash, FPS, seed, and the same band. Unexplored ground is black. Explored ground stays dim until something of yours can see it again. The minimap uses the same fog.

## Supply and upkeep

Supply is living units plus units in a training queue. Town halls provide 10 and farms provide 8, up to a hard cap of **160**. Only gold is taxed, and only when a worker drops it off:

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

Open the project in the editor once before the first command-line run, so Godot can register scripts. The test is headless. A passing run prints `DETERMINISM PASS` and exits 0. It checks the damage formula (`10` Normal versus Medium armor 3 is `7`), upkeep, paths on both maps, a melee hit plus a longbow projectile, farm supply, a 400-tick loopback lockstep, then a full Easy-versus-Easy match on both maps for 6000 ticks, twice, plus a replay. Smoke is two 800-tick runs:

```sh
godot --headless --path /path/to/Shardhold -- --smoke
```

On macOS that `user://` file is under `~/Library/Application Support/Godot/app_userdata/Shardhold/replays/`. On Linux it is under `~/.local/share/godot/app_userdata/Shardhold/replays/`.

## What works

- Both races, 11 units each, and the v1 buildings. Costs, tiers, and the damage matrix in `data/` are the design-doc starting numbers.
- Gold, timber, and stone on both maps. Workers haul each load to a building that accepts it. An Orc Haul Yard takes all three.
- Farms and halls provide supply. The upkeep bands are unchanged.
- The hall upgrades to Keep and then Castle (or Stronghold and Fortress). Palisades upgrade to stone walls. Watchtowers upgrade into arrow, bombard, and arcane towers.
- Production queues of 5, rally points, repair, and rebuilding a town hall.
- Ranged and siege attacks are projectile entities. Catapults splash. Ballistae hit a line of tiles.
- Fog of war is part of the simulation hash. The minimap uses it.
- An Easy AI for either race, through the same command queue. Its numbers are `data/ai.json`.
- `scripts/sim/lockstep_host.gd` runs a shadow world on those same command records and compares hashes. The determinism test runs it. It is not an online match.
- F8 / F9 replays.

## What is stubbed

- Abilities with `"implemented": false` in `data/abilities.json`, and the unique techs marked the same way in `data/techs.json`: Royal Engineers, Order of the Lantern, Bastion Doctrine, Spiked Hide, Pillage, and Ogre Warlords.
- Elves, Dwarves, Goblins, and Saurians are named in `data/future_races.json` and are not playable.
- No audio. Art is still flat shapes, one shape per class and a color per race.
- The market trades 100 of one resource for 70 or 80 of another. No caravan walks the map.
- Web export still needs the editor's export templates. The preset is in `export_presets.cfg`.

Units still bunch when a tile is crowded, and a squad can end up packed on the map edge. Workers are allowed to pass through each other so a builder is not stuck behind a claim; soldiers still reserve the next tile. The Easy AI spends a long time on the tier-1 base before it fields a catapult.

## Phase 2

Replace the placeholder shapes with a readable unit set, finish the stubbed abilities, and add the four future races one at a time. Turn the loopback host into a real socket transport that reconnects with a checksum. A second entry in `data/ai.json` can play a stricter counter game. Audio can follow the art.
