class_name MapFitTest
extends RefCounted

## The enlarged maps still place both starts on grass, and a worker can walk
## from one start to the other. Not part of the hashed match.


const MAPS := [
	"res://data/map_skirmish.json",
	"res://data/map_crossroads.json",
	"res://data/map_organic.json",
]


func run() -> int:
	var failed = 0
	for path in MAPS:
		failed += _check_map(path)
	if failed == 0:
		print("MAP FIT PASS")
		return 0
	print("MAP FIT FAIL %d" % failed)
	return 1


func _check_map(path: String) -> int:
	var sim = SimWorld.new(DataLibrary.load_default(), 12345)
	sim.ai_enabled = false
	sim.setup(path)
	print("MAP %s %dx%d starts %d mines %d" % [sim.map_id, sim.map_w, sim.map_h, sim.players.size(), _mines(sim)])
	var bad = 0
	var halls: Array = []
	for e in sim.entities:
		if e.kind != SimEntity.Kind.BUILDING or e.role != "town_hall":
			continue
		halls.append(e)
		if _foot_blocked(sim, e):
			print("  hall %d sits on blocked ground at %d,%d" % [e.owner, e.tile_x, e.tile_y])
			bad += 1
	if halls.size() < 2:
		print("  expected two halls, found %d" % halls.size())
		return bad + 1
	halls.sort_custom(func(a, b): return a.owner < b.owner)
	var a: SimEntity = halls[0]
	var b: SimEntity = halls[1]
	var from = _beside(sim, a)
	var goal = _beside(sim, b)
	var path_tiles = sim._path(from, goal, a.owner)
	print("  path %d,%d -> %d,%d length %d" % [from.x, from.y, goal.x, goal.y, path_tiles.size()])
	if path_tiles.is_empty():
		print("  no path between starts")
		bad += 1
	if _mines(sim) < 1:
		print("  no gold")
		bad += 1
	return bad


func _foot_blocked(sim: SimWorld, e: SimEntity) -> bool:
	for y in range(e.tile_y, e.tile_y + e.fh):
		for x in range(e.tile_x, e.tile_x + e.fw):
			if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
				return true
			var t: int = sim.terrain[y * sim.map_w + x]
			if t == SimConst.TILE_WATER or t == SimConst.TILE_ROCK:
				return true
	return false


func _beside(sim: SimWorld, hall: SimEntity) -> Vector2i:
	for y in range(hall.tile_y - 2, hall.tile_y + hall.fh + 2):
		for x in range(hall.tile_x - 2, hall.tile_x + hall.fw + 2):
			if sim.is_walkable(x, y):
				return Vector2i(x, y)
	return Vector2i(hall.tile_x, hall.tile_y)


func _mines(sim: SimWorld) -> int:
	var n = 0
	for e in sim.entities:
		if e.kind == SimEntity.Kind.RESOURCE and e.resource_type == SimConst.RES_GOLD:
			n += 1
	return n
