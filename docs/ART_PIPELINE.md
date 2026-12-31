# Art pipeline

Phase 4 drawing goes through `scripts/render/sprite_lib.gd`. That loader reads a JSON manifest and a PNG sheet. It does not know whether the pixels were painted by `scripts/render/proc_art.gd` or exported from Blender. If the PNG path in the manifest exists, that file is used. If it does not, the procedural painter fills the same rectangle layout in memory so the game still runs.

A later phase can replace every sheet with pre-rendered 3D (Blender or anything else) without changing the renderer. Drop the PNGs at the paths below, or point the manifest at new files.

## Unit sheets

One manifest per unit: `data/art/units/<id>.json`.

Each animation is its own PNG:

- width = frame width × frame count
- height = frame height × direction count
- columns are frames, left to right, starting at 0
- rows are directions, top to bottom

Default frame size is 48×48. `pivot` is the foot point, in pixels from the top-left of the frame. The default pivot is `[24, 44]`. The foot sits on the ground under the character. An animation may set its own `frame_size`, `pivot`, and `render_scale`. The view draws every animation from the same ground point: the foot is fixed, and the cell's pivot is subtracted, so a larger attack or death frame does not make the body jump. Death plays at 8 fps and holds its last frame.

Human, Orc, Goblin, and Elf idle, walk, attack, death, work, and carry sheets are 2× art, drawn at `render_scale` 1.0 like the painted buildings. Human foot units idle and walk at 96×96 with pivot `[48, 88]`. The seven Orc foot units, including the Ogre Brute, were re-rendered larger: each idle and walk cell is sized to that unit's painted body, with its own pivot, still at `render_scale` 1.0. Those manifests set `chrome_scale` (1.475 for the six regular units, 1.967 for the Ogre Brute) so the selection ring, health bar, team flag, click pick, and HUD portrait follow the bigger body instead of the cell padding. Goblin and Elf units use the same contract: each idle and walk cell is sized to that unit's painted body, with its own pivot, at `render_scale` 1.0, and each manifest sets `chrome_scale` so the ring, bar, flag, click pick, and portrait follow the body. Units that omit `chrome_scale` keep the old idle-cell chrome. Human mounts idle and walk at 128×128 with pivot `[64, 100]`. The Orc Boar Rider still uses that 128×128 mount cell. The Goblin Wolf Rider uses a 128×120 mount cell. The Elf Stagrider uses a 160×152 mount cell. Siege engines do not share that cart cell. Each siege animation has its own non-square cell and pivot, all on one ground point, at `render_scale` 1.0 and with no team mask. The unit `frame_size` and `pivot` are the idle cell. Walk stays 6 frames at 10 fps and may use a different cell. Attack is 4 frames at 12 fps and releases on frame 1. Death is 5 frames at 8 fps and holds the last frame. `human_trebuchet` and `orc_war_wagon` are sheets and manifests only. They are not entries in `data/units.json`, so they are not trained, built, or used by the AI. Attack and death cells on the rest of the roster are often larger than the idle cell, with their own pivot on the same ground point, so a swing or a fallen body has room inside the cell. The Grovetender, like the Peasant, the Drudge, and the Grubber, also ships work and carry_gold, carry_timber, and carry_stone sheets. The Gas-Bag Bomber is a flying unit: the view lifts the sprite 16 world pixels above the pivot and draws a ground shadow under the basket, and the selection ring stays on that ground point. Dwarf manifests omit `render_scale` and stay on the 48×48 grid. The view reads `render_scale` per animation, then falls back to the unit, then to `VISUAL_SCALE`. Ranged attacks release on frame 1 unless a manifest sets `release_frame`.

Directions, in this order:

| Row | Name | Facing |
| --- | --- | --- |
| 0 | s | toward the camera |
| 1 | sw | |
| 2 | w | |
| 3 | nw | |
| 4 | n | away from the camera |
| 5 | ne | |
| 6 | e | |
| 7 | se | |

Default animations:

| Name | Frames | FPS |
| --- | --- | --- |
| idle | 4 | 8 |
| walk | 6 | 10 |
| attack | 4 | 12 |
| death | 5 | 8 |

A ranged attack may set `release_frame` to the frame where the weapon leaves the hand. The view holds that frame on the tick the shot is spawned, then plays the rest of the cycle across the attack cooldown.

The background is transparent. Playback uses the `fps` in the manifest, not a number in code.

## Camera for pre-renders

Match the game's top-down 3/4 view, the Warcraft II / StarCraft pitch: about 50 to 60 degrees down from horizontal, looking toward north, so south faces the camera. Use an orthographic camera, or a very long lens, so a unit does not change size as it crosses the frame.

The visual tile is 64 pixels on the ground at zoom 1, so one source pixel of a painted building is one screen pixel. Unit sheets are still painted on the 32 pixel grid and nearest-upscaled. Frame a unit so the foot pivot lands on that 32 pixel grid. Keep one frame size and pivot for every direction of an animation. A different animation, such as death, may use a larger cell if its pivot puts the feet on the same ground point.

Render all 8 directions as real views. The procedural stand-in mirrors three of them. A pre-render should not. The renderer indexes the row by direction name and does not mirror.

## Team color

Each animation has a sibling mask PNG, same width, height, and grid. `team_color.channel` is `r` for a procedural stand-in. The red channel is the mix: 0 leaves the color pixel unchanged, 255 replaces it with the player color. Green, blue, and alpha on the mask are ignored.

Paint the mask on tabards, shields, banners, pennants, and trim that should follow the player. Do not put it on skin, weapons, or roofs unless that surface is meant to change with the team.

A finished painted or 3D sheet sets `team_color.channel` to `none`. The renderer leaves those pixels alone and draws a small team flag beside the sprite, so a human-versus-human or orc-versus-orc match still reads. The flag uses the LAN color when one was picked, otherwise a color per player slot. The minimap uses that same color. Procedural stand-ins keep `"channel": "r"`.

A building manifest may set `flag_mount` to `[x, y]` in that building's idle frame pixels, measured from the top-left of the frame like `fx_anchors`. The pole base sits on that point, usually the main spire tip, and the offset follows `render_scale`. When the field is absent, the view keeps the default roof placement. Construct frames whose spire is still short drop the mount onto the paint in that frame. Damaged frames use the same mount as idle. Wall and fence tiles still skip the flag.

## Buildings

One manifest per building: `data/art/buildings/<id>.json`.

Buildings have a single direction, `s`, the same 3/4 camera. Painted Human, Orc, Goblin, Elf, and Dwarf sheets are authored at 64 pixels per tile and set `render_scale` to 1.0. Procedural stand-ins omit `render_scale` and are nearest-upscaled from the 32 pixel grid. Frame size covers the footprint plus the roof overhang. For 1x stand-ins:

- width = footprint width × 32 + 16
- height = footprint height × 32 + 28

For painted 2x sheets, use 64 in place of 32 (and double the overhang). Pivot is the bottom center of the footprint, in source pixels, near the bottom of the frame (`pivot` in the manifest).

| Animation | Frames | How it is played |
| --- | --- | --- |
| construct | 4 | foundation, scaffold and frame, walls and roof, nearly done. The frame is `progress / build_time`, not fps. The team flag stays hidden until `flag_from_frame` (2). |
| idle | 1 | finished building |
| damaged | 3 | light below 75% HP, medium below 50%, heavy below 25%. The frame is chosen by those integer compares. It does not loop. |
| rubble | 1 | after the sim removes a finished building, the view holds this frame for 6 s, then fades it over 1.5 s. Render-only. A building cancelled before it was finished plays a short dust puff instead. |

Palisade, stone wall, and gate sheets keep the wall contract: 3 construction frames and 2 looping damaged frames, with no rubble and no fire anchors. Human and Orc walls are still the 1x stand-ins. Painted Goblin Scrap Fence, Junk Wall, and Flap Gate sheets, painted Elf Thorn Hedge, Heartwood Wall, and Living Gate sheets, and painted Dwarf Stone Fence, Deep Wall, and Hold Gate sheets, are 2x at `render_scale` 1.0. Wall and fence tiles do not plant a team flag, matching the Human and Orc walls.

Construction dust is render-only, so it is not in the simulation hash. Placing a site, each advance of the construct frame, and finishing the building each kick a dust burst along the footprint base. The mote count and size follow `fw` and `fh`, and the finishing burst is slightly larger. While a worker is on the site and construction is moving, a few warm khaki and bone motes drift low around that base and fade. Those tones stay mid-range, under about 200 luma, on the Ochre Steppe palette. A paused site emits none. Cancelling an unfinished building still plays the short dust puff.

Fire and smoke are not full-frame strips. `data/art/fx/building_fire.json` is the shared library (gouache flame loops S/M/L, glow, smoke, embers) and the PNGs live in `art/sheets/fx/building_fire/`. Each building manifest carries `fx_anchors`: fire points `[x, y, S|M|L]` and smoke vents `[x, y]` in frame pixels, plus how many of each list are active in the light, medium, and heavy states. The same anchors are kept for editing in `data/art/buildings/anchors/<id>.json`. Flames sit on those points. Smoke and embers are stamps of the painted particle textures. A warm glow uses the additive child. Nothing in that pass is simulated.

The team-color mask uses the same red-channel rule, usually on the banner. Painted Human, Orc, Goblin, Elf, and Dwarf building sheets set the channel to `none`, so the mask is never sampled.

## Terrain, projectiles, UI

The shipped ground is the Ochre Steppe v4-clean pass. Cells are 64 px in `art/sheets/terrain_2x.png`, `art/sheets/terrain_organic_2x.png`, and `art/sheets/decals_2x.png`. The view bakes the map at 64 px per tile, so the texture is not scaled. `grass_detail_0` through `grass_detail_3` replace about 7% of open grass. Decals are a render-only scatter. Painted building sheets use that same grade; team masks and the fx layers are unchanged.

`data/art/terrain.json` names every cell in `res://art/sheets/terrain_2x.png`: grass variants (`grass_0` through `grass_4`), dirt, `road`, water (`water_0` through `water_2`), shore edges (`shore_n`, `shore_e`, `shore_s`, `shore_w`, and the four inner corners), trees (`tree_0` through `tree_2`, anchor `bottom`), gold, stone, rock (`rock` and `rock_1`), and bridge. The painted sheet also carries derived cells the view blends on top of the ground: outer-corner beaches (`shore_outer_ne`, `shore_outer_nw`, `shore_outer_se`, `shore_outer_sw`) for water that only touches a tile on the diagonal, boulder overlays (`boulder_0` through `boulder_3`), wider trees (`tree_wide_0` through `tree_wide_4`, 112×128, anchor `bottom`), and the 2×2 node sprites `gold_mine` and `quarry` (160×184, pivot `[80, 172]`). Shores, trees, boulders, and the bridge are alpha-blended. Grass, water, and rock are copied opaquely. Roads are a mask from the map painter: the view draws the road tile, and feathers it where it meets grass. Dirt patches are feathered the same way. A tree variant comes from the tile coordinates (`hash % 5`), and the crown is nudged a few pixels. None of that is in the simulation hash. Water shimmer is drawn on top of those cells each frame.

`data/art/fx/*.json` is the same sheet layout for projectiles and hit effects (`arrow`, `bolt`, `boulder`, `orb`, `spark`, `blast`).

`data/art/ui.json` names icons, cursors (with a hotspot), and the command-card frame. The frame is a 48×48 image with an 8 pixel border used as a 9-slice.

Replace the PNG and keep the cell names. The view chooses a cell by those names.

## What not to ship

Do not drop in Blizzard art, or any other copyrighted render. Pre-rendered replacements have to be original models. The simulation never reads these files. Swapping a sheet cannot change a hash.
