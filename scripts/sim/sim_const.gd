class_name SimConst
extends RefCounted

## Fixed-point scale: 1024 units = 1 tile. Simulation code uses this.
const FP := 1024
## Simulation rate. Rendering may interpolate between ticks; it never advances state.
const TICK_RATE := 20
## Screen pixels per tile. Render only — the simulation never reads this.
const TILE_PX := 32
## Commands execute this many ticks after they are issued (lockstep input delay).
const INPUT_DELAY := 4
## Ticks between each soldier starting a group move. 5 ticks is a quarter second.
const MOVE_STAGGER := 5
const CHECKSUM_EVERY := 100
const REPLAY_VERSION := 2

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
