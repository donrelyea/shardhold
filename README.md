# Shardhold

Shardhold is an original 1990s-style fantasy RTS, the Warcraft II / StarCraft era, built in Godot 4. The simulation is deterministic and lockstep-ready: every order is a command, replays are the command stream, and the picture on screen is only interpolation. It was built with Grok Build and Grok Bot.

Humans, Orcs, Elves, Dwarves, and Goblins are playable against an AI. The art is original placeholder sprites, one silhouette per class.

![Skirmish menu](docs/screenshots/skirmish-menu.png)

![An elf base](docs/screenshots/elf-base.png)

![A skirmish fight](docs/screenshots/skirmish-fight.png)

![Orcs in a line](docs/screenshots/orc-line.png)

![The build card at 1280×720, with Siege Workshop on the second row](docs/screenshots/build-menu.png)

![Tutorial: march four Shieldmen to the banner](docs/screenshots/tutorial-march.png)

![Tutorial: the Mage Tower build tree](docs/screenshots/tutorial-foundations.png)

![Tutorial: the orc camp before the attack](docs/screenshots/tutorial-battle.png)

![Forty soldiers opening into lanes after the river bridge](docs/screenshots/formation-choke.png)

![A human base with the painted terrain and buildings](docs/screenshots/phase4-base.png)

![Shieldmen meeting orc infantry](docs/screenshots/phase4-battle.png)

## Features

- Three races, eleven units each, and the full tier-1 through tier-3 building list. Stats, costs, and the damage matrix are JSON.
- Gold, timber, and stone. Supply comes from buildings, with a hard cap of 160. Upkeep taxes only gold.
- Fog of war, projectiles, production queues, rally points, repair, and town-hall rebuilds.
- A Lumber Mill accepts timber and, once finished, cuts timber costs by 10% and trains archers 20% faster. A Watchtower is vision only until that mill exists. It then upgrades into a Guard Tower, which fires on its own, never misses, and picks siege, then spellcasters, then anyone else on land, sea, or air. Cannon Towers stay separate: splash, and they cannot hit air.
- Blacksmith buttons list each upgrade's cost and prerequisites. An unmet prerequisite is marked MISSING. The button fills a progress bar while the research runs. Melee Weapons also makes infantry and pike cost 10% less gold and train 20% faster.
- Very Easy and Easy AI, plus a Sandbox mode that gathers and builds until you order an attack.
- Replays (F8 / F9) store the match setup, including factions, AI, and map, and a headless determinism test that runs the same match twice and through a replay.
- A map editor for custom skirmish and LAN maps: paint tiles, roads, bridges, mines, and starts, then check that every start can reach its resources.

## How to run

You need Godot 4.7.x, standard build, not .NET. 4.7.2 is the version this project was made with.

**Mac.** Unzip or clone, open Godot, choose Import, select `project.godot`, and press F5. The first launch may need System Settings → Privacy & Security → Open Anyway.

**Windows.** Install Godot 4.7.x, open Godot, Import `project.godot`, and press F5. If you run the test from a terminal, use `godot.exe --headless --path . -- --determinism-test` after one editor import.

**Linux.** Same import, then F5. The headless test is `godot --headless --path . -- --determinism-test`.

If Godot opens an older copy of the project, close it and import this folder. Two folders both named Shardhold confuse the editor.

## Getting started on Mac

1. Unzip `Shardhold-phase5a.zip`. You should see a `Shardhold-phase5a` folder with `project.godot` inside it. If you still have an older Shardhold folder, delete or rename it before importing. Godot may open the old copy.
2. Open **Godot 4.7.x** (4.7.2 stable is the version this project was made with; use the standard build, not .NET).
3. Choose **Import**, select `project.godot` inside that folder, and confirm.
4. Press **F5**, or open `scenes/main.tscn` and run it.

macOS may ask you to allow Godot the first time you open it (System Settings → Privacy & Security, or the "Open Anyway" button on the Gatekeeper dialog). After that, the editor and the game window start normally.

This build is a five-faction skirmish, with painted sprites, sound, and LAN play on top of the same lockstep. Stats, costs, and the damage matrix live in `data/`. The simulation is still a 20-tick integer lockstep: orders are commands, replays hash-match, and the picture on screen is only interpolation. A group move shares one path and spreads across as many lanes as the corridor allows, then closes up only on the narrow tiles. The command card wraps its buttons to the window, and a building you cannot build yet stays on the card, disabled, with a tooltip that names what it needs.

The front menu lists Tutorial, then Skirmish. The tutorial is six short lessons played in order. Each one has an objective and a hint on screen. Finish a lesson and the next one unlocks. That progress is saved on this computer. The lessons are camera and orders, gathering, the build tree (a Mage Tower waits on a Keep), training, formations, and one small battle. Construction and training run quicker in a lesson than they do in a skirmish, so the lesson stays short. The skirmish itself is unchanged.

The skirmish menu is your race (Humans, Orcs, or Elves), the opponent's race, the map, difficulty, an optional Sandbox toggle, and a seed. Very Easy is the default. You start with a hall, seven workers, and a stockpile of gold, timber, and stone. Destroy every enemy building to win. A destroyed town hall can be rebuilt by a worker if anything else of yours is still standing.

Very Easy gathers with one worker on gold and one on timber, pauses gathering on and off, waits eight minutes before the first attack, and then sends waves of three tier-1 units. It does not build siege, does not replace destroyed buildings, and does not chase workers. Easy is the Phase 1 opponent: it builds toward siege and attacks in a line. Sandbox keeps the AI on the economy and tells it never to attack.

F4 is a dev key. It grants 5000 gold, timber, and stone and reveals the map for your side. In Sandbox, F6 orders the AI army to attack your base, F7 then a click aims that attack, and F5 tells it to retreat and hold. F10 and F11 place a soldier for you or for the AI. All of these go through the command queue, so a replay that contains them plays them back. They are not match rules.

Three maps ship: River skirmish, Crossroads, which has four start corners and is played 1v1 on the south-west and north-east, and What Lurks Beyond the Dark Forest. Custom maps from the editor show up in the same map list.

## LAN

From the front menu, one Mac hosts and the others join. The host picks the map, the seed, and 2, 3, or 4 players. The map has to have a start for each of those players, so River stays a 2-player map and Crossroads can seat 4. A custom map seats however many starts it has. Each player picks a faction and a color, readies, and the host starts. For a painted custom map, the host sends the file with the lobby, and the other players do not need a copy in advance. Built-in maps are still named by their usual path, with no extra file attached.

Games on the same Wi-Fi show up in the join list. The host sends a UDP beacon on port 24765, one copy to each interface's subnet broadcast (and to this computer, so a second instance on the same machine can see it). The match itself is ENet on UDP port 24766.

The host screen says HOSTING and shows the game name, the LAN address, the port, how many players have joined, and that the beacon is broadcasting. The name starts as the computer's name and can be edited. The join screen lists each host's name, address, map, and player count, and it shows this computer's own address. While the list is empty it says it is searching. If nothing appears after about ten seconds, it points at Join by IP. That field connects straight to the address on the host screen, so a missed beacon cannot block the game.

macOS may ask to allow Local Network access, and it may ask to allow incoming connections the first time you host. Allow both. The incoming-connections prompt is the firewall. The Local Network prompt is privacy: without it, discovery packets are dropped and the list stays empty. A packaged Mac build includes a short note for the right-click Open step and that permission.

The match is the same command queue as a skirmish, with a 4-tick delay that grows with the lobby ping (up to 12). The debug panel shows ping and delay. If a packet is late the game pauses on "Waiting for player". If someone leaves, it waits about 15 seconds and then ends. A hash mismatch stops on "Desync detected" and writes both digests under `user://desync/` (`local.txt` and `remote.txt`).

Skirmish against the AI, Sandbox, and replays are unchanged.

## Map editor

The front menu opens the editor. It starts as grass. The tools on the left paint grass, water, trees, rock, and roads, with brush sizes 1, 3, and 5. Fill floods the connected tiles of one kind. Undo and redo step back through those strokes. Right-drag pans, and the wheel zooms. The minimap jumps the view.

Gold and stone are 2x2 mines. The amount boxes set how much is in the ground. A bridge is a click on water: the editor cuts a grass deck along the channel, at most 4 tiles long, and leaves water on both sides. That is the shape the game already draws as a wooden bridge. There is no separate bridge tile.

A start is a 4x4 hall. Players 1 and 2 are the skirmish. Players 3 and 4 stay closed there and open when a LAN host picks 3 or 4 players. "Open in skirmish" is the same flag the shipped Crossroads map uses for its extra corners. Map check walks from each hall and reports a start that cannot reach gold, timber, or a stone mine.

Save writes `user://maps/<name>.json`. On a Mac build that folder is under Application Support for Shardhold. Skirmish and Host LAN list those files under River skirmish, Crossroads, and What Lurks Beyond the Dark Forest. Load can open a painted copy of River or Crossroads, or the built-in painted map. Saving writes a new file. The built-in map files are not modified.

The file format is the usual map JSON plus `"format": "painted"`. `tiles` and `roads` are one string per row. Tile characters are `.` grass, `~` water, `#` rock, `T` tree, `G` gold, `S` stone. Roads are `.` and `+`. The mine lists, not the letters G and S, decide where the gold and stone actually are. A headless check of save/load and of a match on a painted map is `godot --headless --path . -- --map-editor-test`.

## Options and sound

Options has sliders for Master, Music, SFX, Voice, and UI. The effects and the faction barks are synthesized. Put real music in `audio/music/` as `menu.ogg` and `match.ogg`. That folder's README is the drop-in note.

## Art

Sprites are sheets described by JSON manifests. The current pixels are painted in code. A later Blender pass can replace the PNGs without changing the renderer. The camera, directions, frame counts, and the team-color mask are in `docs/ART_PIPELINE.md`. Sources and the license are in `ASSETS.md`.

## Controls

| Action | Binding |
| --- | --- |
| Select | Left click. Drag a box to select your units. Shift adds. |
| Move | Right-click the ground. With units selected, the tiles they will take light up under the cursor as you move the mouse, facing the way they are walking. Gold tiles are the infantry front. Blue tiles are archers, siege, and mages in the back. `,` turns that facing one step counter-clockwise and `.` turns it clockwise, 45 degrees each press. The facing snaps back to the direction of travel when the selection changes. Faint lines connect a unit to its tile when that line stays on open ground. Select one unit and right-click a tile to send only that unit there. Units start a quarter second apart. |
| Resume construction | Right-click your unfinished building with a worker selected. |
| Attack-move | `A`, then left click. Also the button on the command card. |
| Stop | `S`, or the Stop button. |
| Dwarf tunnels | Select units and right-click your Tunnel Mouth, or press `N`. Select a mouth and press Emerge here, or `N`. Send through on the command card, then click the destination mouth. A move, attack-move, or gather order across a blocked river uses the same mouths on its own when one mouth sits on the unit's bank and another sits on the goal's bank. The entry mouth lights up in the move preview. Siege stays on its own bank. The network still holds 12 units; the rest wait at the entrance. |
| Build | With a worker selected, use the command buttons, then left click a legal footprint. Right click or Esc cancels. |
| Repair | Right-click your damaged building with a worker selected. |
| Rally | Select one rooted building and right-click the ground. New units walk there. The queue holds 5. |
| Uproot / walk | Elves: select a finished building and press Uproot, or Ctrl+right-click it. Right-click the ground to walk. The grove roots itself on arrival. Root plants it early. |
| Train | Select a production building and press the unit button, or `T` / `R` for the first and second. |
| Upgrade / research | Select the building. Keep, towers, and walls upgrade in place. Weapon, armor, and Masonry research at the blacksmith. |
| Abilities | Shield Wall, Berserk, and Flame Burst are buttons on the unit. Mend, Brace, Lance Charge, Banner Aura, and Fight Back run on their own. Other abilities are listed in `data/abilities.json` with `"implemented": false`. |
| Control groups | Ctrl or Cmd plus `1`–`9` to assign. Press the number to recall. Press it twice to center the camera. |
| Camera | Arrow keys, edge scroll, middle-mouse drag. `W` `Q` `E` `D` pan as well. `A` and `S` pan only when nothing is selected, because those keys are orders. |
| Zoom | Mouse wheel, toward the cursor. |
| Pause | `P` |
| Save replay | `F8` writes `user://replays/manual.json`, including factions, AI, sandbox, and the map. |
| Watch that replay | `F9`. The camera still works. Orders do not. An older replay that never stored factions starts as Humans vs Orcs. Pass `--factions dwarf,elf` to play that file as another matchup. Version 2 files also keep the old land-only move, so a checksum recorded before automatic tunnel routing still matches. |
| Dev grant | `F4` adds 5000 of each resource and reveals the map. Dev only. |
| AI attack | Sandbox only. The **AI: Attack now** button, or `F6`, sends the AI army at your town hall. **AI: Attack point** or `F7`, then a click, aims that wave at a map tile. |
| AI retreat | Sandbox only. **AI: Retreat/Hold**, or `F5`, walks the AI army home and holds it. Press again to release the hold. |
| Dev spawn | `F10`, then a click, spawns one of your soldiers. `F11`, then a click, spawns an AI soldier. The same buttons are on the sandbox command card. Dev only. |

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

Open the project in the editor once before the first command-line run, so Godot can register scripts. The test is headless. A passing run prints `DETERMINISM PASS` and exits 0. It checks the damage formula (`10` Normal versus Medium armor 3 is `7`), upkeep, paths on both maps, a melee hit plus a longbow projectile, farm supply, spawns beside buildings on all four map edges, a 400-tick loopback lockstep, then a full Easy-versus-Easy match on both maps for 6000 ticks, twice, plus a replay. Smoke is two 800-tick runs:

```sh
godot --headless --path /path/to/Shardhold -- --smoke
```

On macOS that `user://` file is under `~/Library/Application Support/Godot/app_userdata/Shardhold/replays/`. On Linux it is under `~/.local/share/godot/app_userdata/Shardhold/replays/`.

## Architecture

The match is a 20-tick-per-second simulation. `SimWorld.step()` is the only way time moves. Orders wait 4 ticks in one shared command queue, the same records a replay stores. Combat, economy, fog, and the AI all read JSON and use integer math and one seeded RNG. The renderer only interpolates. A loopback lockstep host runs a second world on those commands and compares a checksum every tick, so a real network later is a transport swap. Details are in `ARCHITECTURE.md`.

## Roadmap

Saurians. A socket transport beside the loopback host. Painted art and audio after that. Dwarves and Goblins are in. Elf buildings can walk. Dwarf Tunnel Mouths form one underground network. Large groups share a path and march in lanes, and they still wait on a moving friend instead of re-pathing every tick.

## What works

- Humans, Orcs, Elves, Dwarves, and Goblins. Humans and Orcs keep the v1 roster. Elves regenerate and can uproot a building. Dwarves are slower, tougher, and mine extra stone. Delvers can raise a Tunnel Mouth; every mouth a player owns is one network. Goblin cutters arrive in pairs, and the gas-bag is only hit by ranged fire. Costs and the damage matrix in `data/` are the design-doc starting numbers.
- Units and buildings are drawn as small original sprites, one silhouette per class, tinted with the faction color. Selection rings and health bars stay on top.
- Gold, timber, and stone on both maps. Workers haul each load to a building that accepts it. An Orc Haul Yard takes all three.
- Farms and halls provide supply. The upkeep bands are unchanged.
- The hall upgrades to Keep and then Castle (or Stronghold and Fortress). Palisades upgrade to stone walls. Watchtowers upgrade into arrow, bombard, and arcane towers.
- Production queues of 5, rally points, repair, and rebuilding a town hall.
- Ranged and siege attacks are projectile entities. Catapults splash. Ballistae hit a line of tiles.
- Fog of war is part of the simulation hash. The minimap uses it.
- Very Easy, Easy, and Sandbox. All three use the same command queue. The numbers are `data/ai.json`. Armies attack-move into a spaced line instead of one tile.
- `scripts/sim/lockstep_host.gd` runs a shadow world on those same command records and compares hashes. The determinism test runs it. It is not an online match.
- F8 / F9 replays. Version 3 stores factions, which players are AI, difficulty, sandbox, omniscient, player count, and the map. Version 2 files still load as Humans vs Orcs, or with `--factions`.

## What is stubbed

- Saurians are named in `data/future_races.json` and are not playable. Elf groves can uproot and walk (Ctrl+right-click a building, or the Uproot button, then right-click the ground). They root on arrival, or when you press Root. A real network socket is not in yet. The AI does not issue tunnel orders. A player's own move or gather can still send units through mouths that player already owns.
- No audio. The unit pictures are generated in the view from the class and the faction color.
- The market trades 100 of one resource for 70 or 80 of another. No caravan walks the map.
- The lockstep host is still two local worlds. It does not open a socket.
- Web export still needs the editor's export templates. The preset is in `export_presets.cfg`.

Workers may overlap while they walk, so a builder is not frozen behind a claim. Soldiers reserve the next tile and sidestep when it is taken. A crowded tile can still look tight.

## Next

Saurians, then a socket transport next to the loopback host. Audio comes after a painted sprite pass.
