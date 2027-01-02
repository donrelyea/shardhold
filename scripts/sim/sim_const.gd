class_name SimConst
extends RefCounted

## Fixed-point scale: 1024 units = 1 tile. Simulation code uses this.
const FP := 1024
## Simulation rate. Rendering may interpolate between ticks; it never advances state.
const TICK_RATE := 20
## 1x art pixels per tile. Unpainted unit frames stay on this grid.
## Human, Orc, Goblin, Elf, and Dwarf idle/walk sheets are 2x and set render_scale to 1.
## The simulation never reads either pixel size.
const ART_PX := 32
## Screen pixels per tile at zoom 1. Painted buildings and the 2x terrain
## sheets are authored here, so one source pixel is one screen pixel.
## 1x art is nearest-upscaled by this.
const VISUAL_SCALE := 2
## Render only — the simulation never reads this. The ground image is baked
## at this size (native 2x), not painted at ART_PX and scaled up.
const TILE_PX := ART_PX * VISUAL_SCALE
## Commands execute this many ticks after they are issued (lockstep input delay).
const INPUT_DELAY := 4
## Ticks between each soldier starting a group move. 5 ticks is a quarter second.
const MOVE_STAGGER := 5
## After the last infantry unit starts marching, ranged units wait this many
## ticks so the front line is visibly ahead before anyone behind deploys.
const INFANTRY_LEAD := 5
const CHECKSUM_EVERY := 100
const REPLAY_VERSION := 3
## One dwarf tunnel network holds this many units.
const TUNNEL_CAPACITY := 12
## Shortest underground trip, in ticks. 16 ticks is 0.8 seconds.
const TUNNEL_TRAVEL_MIN := 16
## Longest underground trip, in ticks. 80 ticks is 4 seconds.
const TUNNEL_TRAVEL_MAX := 80

const TILE_GRASS := 0
const TILE_WATER := 1
const TILE_ROCK := 2
const TILE_TREE := 3
const TILE_GOLD := 4
const TILE_STONE := 5

const RES_NONE := 0
const RES_GOLD := 1
const RES_TIMBER := 2
const RES_STONE := 3
