class_name OrganicMoveTest
extends RefCounted

## Movement on the showcase map only. Not part of the determinism run.
## Groups walk the river bank past each bend, then two groups cross the
## bridge in opposite directions at the same time.
## Waypoints are the scaled road and the bridge on the 72x54 map.

const MAP := "res://data/map_organic.json"
const STUCK_TICKS := 80
const BANK_BUDGET := 900
const BRIDGE_BUDGET := 900


func run() -> int:
	var sim = SimWorld.new(DataLibrary.load_default(), 12345)
	sim.ai_enabled = false
	sim.setup(MAP)
	print("ORGANIC MOVE map %s %dx%d" % [sim.map_id, sim.map_w, sim.map_h])
	var bridges = _bridge_tiles(sim)
	print("bridge tiles %d" % bridges.size())
	var bad_bridge = 0
	for t in bridges:
		var p: Vector2i = t
		if not sim.is_walkable(p.x, p.y):
			bad_bridge += 1
			print("  bridge not walkable %d,%d terrain %d" % [p.x, p.y, sim.terrain[p.y * sim.map_w + p.x]])
	if bridges.size() < 6 or bad_bridge > 0:
		print("ORGANIC MOVE FAIL bridge span")
		return 1
	var failed = 0
	failed += _bank_march(sim)
	failed += _bridge_cross(sim)
	if failed == 0:
		print("ORGANIC MOVE PASS")
		return 0
	print("ORGANIC MOVE FAIL parts %d" % failed)
	return 1


func _bank_march(sim: SimWorld) -> int:
	var spots = _open_near(sim, Vector2i(12, 21), 8)
	if spots.size() < 8:
		print("bank spawn only found %d tiles" % spots.size())
		return 1
	var units = _spawn(sim, spots, "human_shieldman")
	var bends = [Vector2i(24, 21), Vector2i(33, 27), Vector2i(33, 37), Vector2i(63, 36)]
	print("bank group %d" % units.size())
	for goal in bends:
		var g: Vector2i = goal
		if not sim.is_walkable(g.x, g.y):
			print("bank waypoint not walkable %d,%d" % [g.x, g.y])
			return 1
		var result = _march(sim, units, g, BANK_BUDGET, "bank", 4)
		print("  bank arrive %d,%d ticks %d stuck %d water %d" % [g.x, g.y, result["ticks"], result["stuck"].size(), result["water"].size()])
		if not result["ok"]:
			_print_stuck(result)
			for e in units:
				print("  unit %d tile %d,%d order %d dest %d,%d" % [e.id, int(e.x / SimConst.FP), int(e.y / SimConst.FP), e.order, e.dest_tx, e.dest_ty])
			return 1
	return 0


func _bridge_cross(sim: SimWorld) -> int:
	var north = _spawn(sim, _open_near(sim, Vector2i(45, 24), 6), "human_shieldman")
	var south = _spawn(sim, _open_near(sim, Vector2i(45, 42), 6), "orc_ravager")
	if north.size() < 6 or south.size() < 6:
		print("bridge spawn %d/%d" % [north.size(), south.size()])
		return 1
	var ids_n: Array = []
	var ids_s: Array = []
	for e in north:
		ids_n.append(e.id)
	for e in south:
		ids_s.append(e.id)
	sim.issue(0, SimCommand.Type.MOVE, ids_n, 0, 45, 40, "")
	sim.issue(0, SimCommand.Type.MOVE, ids_s, 0, 45, 26, "")
	var both: Array = []
	both.append_array(north)
	both.append_array(south)
	var started = sim.tick
	var still: Dictionary = {}
	var water: Array = []
	var stuck: Array = []
	var arrived_n = -1
	var arrived_s = -1
	while sim.tick - started < BRIDGE_BUDGET:
		sim.step()
		_note_water(sim, both, water)
		_note_stuck(both, still, stuck)
		if arrived_n < 0 and _all_near(north, Vector2i(45, 40), 4):
			arrived_n = sim.tick - started
			print("  north group arrived tick %d" % arrived_n)
		if arrived_s < 0 and _all_near(south, Vector2i(45, 26), 4):
			arrived_s = sim.tick - started
			print("  south group arrived tick %d" % arrived_s)
		if arrived_n >= 0 and arrived_s >= 0:
			break
	print("bridge cross north %d south %d budget %d stuck %d water %d" % [arrived_n, arrived_s, sim.tick - started, stuck.size(), water.size()])
	if arrived_n < 0 or arrived_s < 0 or stuck.size() > 0 or water.size() > 0:
		_print_stuck({"stuck": stuck, "water": water})
		return 1
	return 0


func _march(sim: SimWorld, units: Array, goal: Vector2i, budget: int, label: String, radius: int = 4) -> Dictionary:
	var ids: Array = []
	for e in units:
		ids.append(e.id)
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, goal.x, goal.y, "")
	var started = sim.tick
	var still: Dictionary = {}
	var water: Array = []
	var stuck: Array = []
	while sim.tick - started < budget:
		sim.step()
		_note_water(sim, units, water)
		_note_stuck(units, still, stuck)
		if _all_near(units, goal, radius):
			return {"ok": stuck.is_empty() and water.is_empty(), "ticks": sim.tick - started, "stuck": stuck, "water": water, "label": label}
		if not stuck.is_empty():
			break
	return {"ok": false, "ticks": sim.tick - started, "stuck": stuck, "water": water, "label": label}


func _note_water(sim: SimWorld, units: Array, water: Array) -> void:
	for e in units:
		if not e.alive:
			continue
		var tx = int(e.x / SimConst.FP)
		var ty = int(e.y / SimConst.FP)
		if tx < 0 or ty < 0 or tx >= sim.map_w or ty >= sim.map_h:
			continue
		if sim.terrain[ty * sim.map_w + tx] == SimConst.TILE_WATER:
			water.append("%d at %d,%d tick %d" % [e.id, tx, ty, sim.tick])


func _note_stuck(units: Array, still: Dictionary, stuck: Array) -> void:
	for e in units:
		var key = e.id
		var tile = Vector2i(int(e.x / SimConst.FP), int(e.y / SimConst.FP))
		if not still.has(key) or still[key]["tile"] != tile:
			still[key] = {"tile": tile, "since": 0}
		else:
			still[key]["since"] = int(still[key]["since"]) + 1
			if int(still[key]["since"]) == STUCK_TICKS and e.order == SimEntity.Order.MOVE:
				stuck.append("%d held %d,%d for %d ticks" % [e.id, tile.x, tile.y, STUCK_TICKS])


func _all_near(units: Array, goal: Vector2i, radius: int) -> bool:
	for e in units:
		var tx = int(e.x / SimConst.FP)
		var ty = int(e.y / SimConst.FP)
		if absi(tx - goal.x) > radius or absi(ty - goal.y) > radius:
			return false
	return true


func _spawn(sim: SimWorld, spots: Array, type_id: String) -> Array:
	var out: Array = []
	for s in spots:
		var p: Vector2i = s
		var e = sim.debug_spawn(0, type_id, p.x, p.y)
		if e == null:
			continue
		e.auto_acquire = false
		out.append(e)
	return out


func _open_near(sim: SimWorld, seed: Vector2i, count: int) -> Array:
	var out: Array = []
	for r in range(0, 8):
		for y in range(seed.y - r, seed.y + r + 1):
			for x in range(seed.x - r, seed.x + r + 1):
				if absi(x - seed.x) != r and absi(y - seed.y) != r:
					continue
				if not sim.is_walkable(x, y):
					continue
				var tile = Vector2i(x, y)
				if out.has(tile):
					continue
				out.append(tile)
				if out.size() >= count:
					return out
	return out


func _bridge_tiles(sim: SimWorld) -> Array:
	var view = WorldView.new()
	view.sim = sim
	view.sprites = SpriteLib.get_shared()
	view._cache_terrain_flags()
	var out: Array = []
	for y in sim.map_h:
		for x in sim.map_w:
			if view._flag(view._bridge_row, x, y):
				out.append(Vector2i(x, y))
	return out


func _print_stuck(result: Dictionary) -> void:
	for row in result["stuck"]:
		print("  stuck ", row)
	for row in result["water"]:
		print("  water ", row)
