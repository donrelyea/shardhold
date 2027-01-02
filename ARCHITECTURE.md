# Architecture

Shardhold's match is a lockstep simulation with a view bolted on. The view can drop frames, zoom, and interpolate. None of that is allowed to change the outcome of a tick.

## Two clocks

The simulation runs at **20 ticks per second**. `GameSession` accumulates frame delta and calls `SimWorld.step()` once per 50 ms, at most five times in one frame so a hitch cannot fast-forward the match. Between ticks the view lerps each entity from `prev_x/prev_y` to `x/y`. That lerp is a float and it is thrown away. The next tick reads `x` and `y`, which are integers.

Replay and the headless test do not use the accumulator. They call `step()` in a loop for a fixed number of ticks.

## What a tick does

`SimWorld.step()` is the only way time moves.

1. Apply every command whose execution tick is the new tick. Sort is `(player id, sequence)`.
2. Copy positions into `prev_x/prev_y` for the renderer.
3. Recompute supply from living units and training queues.
4. Advance buildings: construction progress is on the worker, then training, hall and tower upgrades, and research. Towers fire.
5. Advance units in ascending id order. Each unit claims its tile, then the next path tile if nobody with a lower id holds it. Melee damage is buffered. Ranged and siege spawn projectile entities.
6. Move projectiles with integer steps. On impact they write the damage buffer, including splash and line hits.
7. Apply the damage buffer in ascending target id.
8. Remove the dead, unblock their tiles, and add units that finished training this tick.
9. Nudge living units apart from the pre-nudge snapshot.
10. Recompute supply (used and the cap from halls and farms), hall tier, and defeat (no buildings left).
11. Recompute fog: visible tiles drop to explored, then each friendly unit and finished building reveals a radius. The fog grid is in the hash.
12. Advance the match RNG once. Hash the state, including fog and researched tech. Checksums land every 100 ticks.
13. If the AI is enabled, `EasyAI` reads `data/ai.json` and enqueues commands for every player flagged as AI.

Units spawned by training do not act on the tick they appear. Damage landed on this tick does not stop the target from swinging, because hit points change only after every unit has taken its turn.

## Commands

A command is a `SimCommand`: tick, sequence, player, type, entity ids, an optional target id, a tile coordinate, and an optional type name. Types are move, attack-move, attack, gather, stop, train, build, and tunnel.

`SimWorld.issue()` stamps the command with `current tick + INPUT_DELAY` (4) and the next sequence number. The player, the scripted human in the test, and `OrcAI` all go through `issue()`. Nothing else mutates orders.

Build with a target id continues an existing construction site. Build without one spends resources and creates the site if the footprint is legal. Train spends resources and supply immediately and appends to that building's queue. A command that cannot be paid, or that does not fit, is ignored. Ignoring it is deterministic.

Input never talks to the simulation. `InputRouter` turns mouse and keyboard into button, key, and wheel events. `GameSession` turns those into selections (local UI state) or into commands. Control groups, the camera, and the drag box are not in the hash.

## Numbers

Positions, speeds, ranges, and hit points are integers. One tile is `SimConst.FP` (1024) fixed-point units. Speeds in the data files are fixed-point units per tick. Distance uses an integer square root. The only random source is `SimRng`, an xorshift32 seeded once when the world is created. Each tick consumes one value so the stream stays aligned even when no system needs a roll. Combat does not roll.

Godot's physics server is not in the match. Pathfinding is a custom A* over the blocked grid: cost 10 orthogonal, 14 diagonal, diagonals forbidden when they would cut a blocked corner. Ties break on f, then g, then x, then y. The blocked grid is terrain plus building and resource occupancy. Units do not block tiles. The same walk grid is labeled into connected regions whenever it is rebuilt. If the start and the goal are both walkable and sit in different regions, the search returns empty immediately. A failed full-map flood is what dropped a match to 1 fps when the river bridge was walled off and workers kept asking for trees on the far bank. Separation is a capped integer push, skipped for a worker who is already on a legal tile next to the thing they are gathering, building, or delivering to, so a nudge cannot kick them off the drop-off.

## Damage and upkeep

```
damage = base * modifier * armor_k / (100 * (armor_k + armor))
```

`armor_k` is 10. `modifier` is a percent from `data/combat.json` (100 is a fair fight). The worked example the test locks in: base 8, modifier 100, armor 2 → 6.

Gold dropped at a completed drop-off building is multiplied by the band in `data/upkeep.json` and divided by 100. Timber is not taxed. Supply above 160 cannot be trained. The cap and the bands are data.

## Data

| File | Contents |
| --- | --- |
| `data/units.json` | Hit points, armor, speed, attack, cost, train time, carry size, role. |
| `data/buildings.json` | Footprint, cost, build time, what it trains, whether it accepts resources. |
| `data/factions.json` | Which unit and building ids a side uses, and the placeholder color. |
| `data/combat.json` | Armor constant and the attack-type / armor-type table. |
| `data/upkeep.json` | Supply cap and gold-keep bands. |
| `data/resources.json` | Gold, timber, and stone. Stone is marked `stub`. |
| `data/map_skirmish.json` | Map size, river, bridge, forests, mines, and the two starts. |

JSON numbers come back as floats from the parser. The loader casts every stat to int before the simulation can see it. Colors are read by the view only.

The map painter in `MapBuilder` turns each forest and rock rectangle into a deterministic blob with a ragged edge, then lays a visual road between the starts, mines, quarries, and bridge. It does not use the match RNG. The road mask is not part of the state hash, so the same file is the same grid on every machine.

A custom map sets `"format"` to `"painted"` and stores the exact grid. `tiles` is one string per row, using `.` grass, `~` water, `#` rock, `T` tree, `G` gold, and `S` stone. `roads` uses `.` and `+`. Gold and stone tiles are rewritten from `gold_mines` and `stone_mines`, which are the footprints the simulation spawns. A bridge is not its own tile: it is grass across a water gap of at most four tiles, the shape the view already draws as a deck. Procedural shipped maps omit `format`, so this path does not run for them and their grids do not change. `data/map_what_lurks_beyond_the_dark_forest.json` is a shipped painted map. The editor writes custom maps under `user://maps/`.

## Replay

`ReplayLog` stores the seed, the map id, the command list, the tick count, and a checksum every 100 ticks plus tick 0. Version 3 also stores the match setup: each player's faction, which players are AI, the AI profile, sandbox, omniscient, player count, open starts, work pace, and the map path. A painted or `user://` map is embedded so the file still loads if the original is gone. F8 writes that JSON. The determinism test writes the same shape and loads it back.

Playback creates a new world from that setup, turns the AI off, and enqueues the recorded commands. It does not re-decide anything. The scripted human and the Orc AI exist only while recording. That is what "the command stream is the match" means: a future netcode can ship the same records. A version 2 file has no setup block. It loads as Humans vs Orcs, which is what those maps already spawn, unless `--factions` names another pair.

The state hash is a 32-bit FNV-1a. Every step is masked with `0xFFFFFFFF`, so it does not depend on 64-bit overflow. It mixes the tick, the RNG state, the next entity id, each player's stockpile and supply, and every living entity's position, order, cargo, health, path ends, and queue. The view's interpolation alpha is not in it.

## Where the code sits

```
scripts/sim/        SimWorld and everything it is allowed to touch
scripts/render/     camera, picking, HUD, drawing
scripts/test/       determinism test and the scripted human used by that test and by --demo
scenes/main.tscn    empty root; main.gd either runs a test or adds a GameSession
```

`main.gd` looks at the arguments after `--`. `--determinism-test` and `--smoke` never instance the view. `--replay <file>` plays a file back. The skirmish menu is the normal start.

## Phase 1 additions

- `data/units.json`, `buildings.json`, `combat.json`, `upgrades.json`, `techs.json`, `abilities.json`, and `ai.json` are the balance. `future_races.json` records the four unbuilt races and is not loaded into a match.
- New commands: rally, research, upgrade, repair, ability, attack-ground, trade, gate. They use the same 4-tick delay and the same replay record as move and train.
- `LockstepHost` owns two `SimWorld`s. The authority runs the AI. Each new command is copied onto the peer before the peer steps. A hash mismatch sets `desync`. Replacing `deliver` with a socket is the networking step. The game does not open a port.
- Replay version is 3. Version 2 files still load. The hash mixes fog bytes and the tech list, so a fog bug fails the test the same way a damage bug does.

## Phase 3 movement

A group move does not share one path. `plan_group_goals` picks one walkable tile per selected unit in a compact shape around the click, facing the direction of travel, and only on tiles reachable from that click. Water, trees, buildings, and the map edge are never chosen. The front of that shape is the side farthest from the group's current centroid. Infantry and other melee units take the front tiles. Archers, siege, mages, and healers take the back tiles. Within each of those groups the nearest unit takes the nearest tile. Each unit then gets its own A* path. Marches start closest-first, a quarter second apart (`MOVE_STAGGER` is 5 ticks). Ties break by unit id. A soldier on the far bank of the river therefore paths through the bridge instead of steering at a shared point across the water. The same assignment is used for attack-move, including the AI line.

`plan_group_goals` takes an optional facing. The default is the direction of travel. Comma and period rotate that facing one eighth of a turn, counter-clockwise and clockwise. The preview uses the rotated facing immediately, and a right-click stores those tiles on the command. Changing the selection clears the rotation. Arrow keys and Q/E still pan the camera.

The highlighted tiles are presentation only. Gold tiles are the melee front and blue tiles are the ranged back. A right-click sends those exact tiles inside the move command (`goals`), so lockstep, LAN, and replays stay deterministic. Select one unit and right-click a tile to assign just that unit. While the mouse is over the map and the selection is yours, the tiles follow the cursor. They hide when the cursor is over an enemy, a resource, or a building, because that right-click is attack, gather, or repair.

Units that have already taken their tile hold it. A later soldier may walk through a friendly who is still moving, or through a friendly standing on his own tile, so a two-wide bridge does not deadlock. Separation never resolves onto a blocked tile. A unit that is standing on water, trees, or outside the map is snapped to the nearest walkable tile. After too many failed searches the unit takes the nearest reachable tile and stops. Attack-move still acquires an enemy in range. Soldiers push workers off their tile. The hash schema constant is 7, and it mixes `depart_tick`.

The command card is a grid inside a vertical scroll. Column count and button size follow the viewport, the panel stays between the top bar and the bottom edge, and buttons that still do not fit scroll. A build button stays visible when its requirement is unmet. It is disabled, and the tooltip is the requirement text.

A finished Lumber Mill cuts timber prices by 10% and archer training time by 20%. Melee Weapons, at any level, cuts infantry and pike gold by 10% and their training time by 20%. Guard towers (`arrow_tower`) acquire by priority: siege, then casters and healers, then everyone else, and the bolt ignores evade. Their `target_domain` is `all`. Cannon towers (`bombard_tower`) stay on `surface`, so ground and sea only, and they still splash. The player does not pick a tower's target.

## Phase 4 presentation and LAN

Art, audio, and the network session sit outside the tick. `SpriteLib` loads `data/art/**/*.json` and a PNG if one is present, otherwise `ProcArt` fills that same grid. Team color is a mask mix at draw time. `team_r/g/b` on a player is not hashed.

`AudioDirector` owns the Master, Music, SFX, Voice, and UI buses. It watches the world after the tick and never writes back.

`LanSession` is an ENet peer plus a UDP beacon. Local `issue` still enqueues the command, then the session broadcasts that record. A remote command is enqueued as-is, with the sender's tick and sequence. A peer steps only when every other peer has acknowledged far enough that no further command can still arrive for the next tick. The delay starts at 4 and rises with ping. Hashes ride along with those acknowledgements.

## Tutorial

The tutorial is a list of short matches, not a second simulation. `TutorialLesson` picks a small map in `data/map_tutorial_*.json`, then `prepare()` spawns the extra soldiers and sets `SimWorld.work_pace`. Those maps use the same fields as River skirmish and Crossroads. Nothing was added to the map schema. Soldiers, the pre-built barracks, and the orc warband are created after `setup()`, the way debug spawn already works.

`work_pace` multiplies construction, training, hall upgrades, and gathering. It defaults to 1. Skirmish, LAN, and replays never change it, and it is not mixed into the state hash, so the locked match hashes stay on the same path. The tutorial sets it to 10 so a Keep does not take a full minute.

Objectives are read off the simulation: units standing on a banner, resources deposited, finished buildings, a rally flag, a spread formation, or a dead warband. The live match does not script the player's orders. The battle lesson's `coach()` sends one attack-move for the orcs once the player's line is close, through `issue()`, and otherwise they hold. The headless drill uses the same `issue()` door as `ScenarioDriver`.

Progress is `user://tutorial.json`, a list of cleared lesson ids. The first lesson is always open. Clearing one unlocks the next. The picture, the objective panel, and the menu are view state and are not hashed.

## Still outside the tick

Audio. Saurians are names in `future_races.json` and are not loaded into a match. A socket transport is not wired; `LockstepHost` is still the loopback pair.

## Dwarf tunnels

A dwarf Delver can build a Tunnel Mouth (`dwarf_tunnel`) after a Shield Hall. Every finished mouth a player owns is one network. Capacity is 12 units. Workers and soldiers may enter. Siege engines may not. The Bombardier may.

`TUNNEL` uses the same 4-tick queue and replay record as every other order. `name` is `enter`, `travel`, or `emerge`. Enter walks the units to a mouth and hides them. Travel does the same, then holds them for `16 + octile/10` ticks, capped at 80. Emerge places waiting units on the nearest open tiles around the selected mouth. Units underground stay alive for supply, do not reveal fog, and cannot be targeted. If a mouth dies, units waiting in it or traveling to it eject on the nearest open tiles with no damage. If the last mouth dies, everyone still inside ejects. The AI does not issue tunnel orders.

A version 2 replay keeps the old land-only move, so a file recorded before this routing still checksum-matches. Version 3 and live matches use the new route. A move, attack-move, or gather whose goal sits on another landmass uses those same mouths when the owner has one mouth on the unit's region and another on the goal's region. The connected-region labels decide that in one lookup per mouth. The unit walks to the nearest entrance, rides to the exit nearest the goal, then continues to the assigned tile. The decision is made inside the sim from the existing command. Capacity stays 12: units already at the mouth enter in id order, and the rest wait. Siege cannot enter, so an unreachable siege order keeps the old nearest-reachable stop. A worker with no connecting mouths still fails the gather without a full-map search.

Tunnel fields are mixed into the state hash only when a unit is underground or walking into a mouth. Resume tiles for an automatic ride are mixed only while that ride is pending. Empty fields stay out, so the locked skirmish and crossroads hashes do not move. The schema constant stays 7.

## Phase 2 additions

- Training searches outward rings for the nearest in-bounds, walkable, unoccupied tile and then pathfinds to the rally. A footprint with no exit tile cannot be placed. The camera clamp leaves room for the top bar and the command panel, so a unit on the bottom row can sit above the HUD.
- `data/ai.json` has `very_easy` (first attack at tick 9600, T1 waves of 3, gathering pauses, no siege, no rebuilds) and the menu defaults to it. Sandbox is a match flag: the AI still gathers and builds, and `_fight` returns immediately. A debug command can still order that army: `ai_attack` calls `EasyAI.order_attack`, which enqueues the same attack-move line the Easy AI uses, and `ai_hold` walks them home. `spawn:` creates one unit on a legal tile. F4 grants 5000 of each resource and sets that player omniscient. Sandbox, hold, and omniscient are in the hash. The hash schema constant is 4.
- Elves are a third faction. Their buildings have 80% hit points and regenerate 1 HP a second. Moonwells give 10 supply. Grovetenders take timber without felling the tree. The hash schema constant is 4.
- Abilities and the six unique techs run inside the tick. Evasion is `(source id, target id, tick) mod 5`, not an extra RNG draw. The match RNG still advances once per tick.
- Unit pictures are generated in the view from the role and the faction color. They are not in the hash.
