# Assets

Every picture and sound in this build is original. The placeholder sheets are painted by the scripts in this repository. The Human and Orc stills under `art/approved/` are the locked paint pass, and `tools/build_painted_sheets.py` turns them into the sheets in `art/sheets/`. Goblin, Elf, and Dwarf building stills and state sheets are a locked paint pass in the same folders. Nothing here is taken from Warcraft, StarCraft, or any other commercial game. Music you add yourself goes in `audio/music/`.

The game's code is under the MIT license in `LICENSE`. The generated art and sound are part of that same work.

## Pictures

| What | Where it comes from | License |
| --- | --- | --- |
| Unit sheets | `scripts/render/proc_art.gd`, using the layout in `data/art/units/*.json` | MIT, with this repository |
| Building sheets | same painter, `data/art/buildings/*.json` | MIT |
| Terrain, shores, trees, mines, bridge | same painter, `data/art/terrain.json` | MIT |
| Projectiles and blasts | same painter, `data/art/fx/*.json` | MIT |
| Icons, cursors, command-card frame | same painter, `data/art/ui.json` | MIT |
| HUD console portraits, icons, 9-slice panels | `art/ui/` mapped by `data/art/hud.json` | MIT, with this repository |

If a PNG exists at the `file` path in a manifest, the loader uses that PNG instead of the painter. See `docs/ART_PIPELINE.md` for the sheet layout a future Blender render has to match. Those replacement files are whatever license you attach to them. Do not commit copyrighted Blizzard (or other) art.

## Sound

| What | Where it comes from | License |
| --- | --- | --- |
| UI, combat, gather, alerts, voice barks | `scripts/render/audio_director.gd` synthesizes short square and noise waves (an sfxr-style buffer, not a copied sample) | MIT |
| Menu and match beds | the same script, until you add a file | MIT |
| Your soundtrack | `audio/music/menu.ogg` and `audio/music/match.ogg` | yours |

Voice barks are pitch motifs per faction, not recordings of a person. There is no sampled library and no CC0 pack in the tree. If you add one later, name it in this file with its license and author.
