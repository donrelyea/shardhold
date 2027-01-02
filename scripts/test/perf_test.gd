class_name PerfTest
extends RefCounted

## Headless movement budget. A large mixed group is ordered across a river
## whose bridge is fully blocked, which used to flood A* on every retry.

const SEED := 12345
const MAP := "res://data/map_skirmish.json"
const GROUP := 32
const WINDOW := 240
## One tick on this skirmish stays well under a 20 Hz frame when unreachable
## goals skip A*. The old failed flood was about 10 ms per search.
const MAX_TICK_US := 80000
const AVG_TICK_US := 25000
const MAX_SEARCHES_PER_TICK := 8

var failures: Array = []


func run() -> int:
	failures = []
	print("Shardhold perf test")
	_check_blocked_bridge()
	_check_open_bridge_still_paths()
	_check_tunnel_route_budget()
	if failures.is_empty():
		print("PERF PASS")
		return 0
	for item in failures:
		print("PERF FAIL ", item)
	return 1


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)


func _world() -> SimWorld:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.setup(MAP)
	return sim


func _check_blocked_bridge() -> void:
	var sim = _world()
	var blocked = _block_bridge(sim)
	_check(blocked >= 4, "blocked the river bridge (%d tiles)" % blocked)
	var ids = _spawn_mixed(sim)
	_check(ids.size() >= GROUP, "spawned %d mixed units west of the river" % ids.size())
	if ids.size() < GROUP:
		return
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 40, 30, "", 1)
	var max_us = 0
	var sum_us = 0
	var max_searches = 0
	var skips_before = sim.path_skips
	var searches_before = sim.path_searches
	for i in WINDOW:
		var s0 = sim.path_searches
		var t0 = Time.get_ticks_usec()
		sim.step()
		var dt = Time.get_ticks_usec() - t0
		var ds = sim.path_searches - s0
		sum_us += dt
		if dt > max_us:
			max_us = dt
		if ds > max_searches:
			max_searches = ds
	var avg_us = sum_us / WINDOW
	var skips = sim.path_skips - skips_before
	var searches = sim.path_searches - searches_before
	print("blocked bridge ticks=%d avg_us=%d max_us=%d searches=%d skips=%d max_searches_tick=%d" % [
		WINDOW, avg_us, max_us, searches, skips, max_searches
	])
	_check(skips > 0, "unreachable goals skipped A* (%d skips)" % skips)
	_check(max_searches <= MAX_SEARCHES_PER_TICK, "path searches per tick %d <= %d" % [max_searches, MAX_SEARCHES_PER_TICK])
	_check(max_us <= MAX_TICK_US, "max tick %d us <= %d" % [max_us, MAX_TICK_US])
	_check(avg_us <= AVG_TICK_US, "avg tick %d us <= %d" % [avg_us, AVG_TICK_US])
	var crossed = 0
	for id in ids:
		var e = sim.entity_by_id(int(id))
		if e != null and e.alive and e.x / SimConst.FP >= 32:
			crossed += 1
	_check(crossed == 0, "no unit crossed the blocked bridge (%d crossed)" % crossed)


func _check_open_bridge_still_paths() -> void:
	var sim = _world()
	var a = sim.debug_spawn(0, "human_shieldman", 28, 30)
	var b_tile_ok = sim.is_walkable(40, 30)
	_check(a != null and b_tile_ok, "open bridge spawn")
	if a == null:
		return
	var path = sim.debug_path(Vector2i(28, 30), Vector2i(40, 30))
	_check(path.size() > 0, "open bridge still has a path, len %d" % path.size())
	var west = sim.debug_path(Vector2i(20, 30), Vector2i(24, 30))
	_check(west.size() > 0, "same-bank path still works")


func _check_tunnel_route_budget() -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.faction_override[0] = "dwarf"
	sim.faction_override[1] = "orc"
	sim.setup(MAP)
	var blocked = _block_bridge(sim)
	_check(blocked >= 4, "tunnel perf blocked the bridge (%d tiles)" % blocked)
	var west = _mouth_on_bank(sim, true)
	var east = _mouth_on_bank(sim, false)
	_check(west != null and east != null, "tunnel perf mouths")
	if west == null or east == null:
		return
	var ids: Array = []
	for y in range(18, 42):
		for x in range(18, 28):
			if ids.size() >= 24:
				break
			if not sim.is_walkable(x, y):
				continue
			var unit = sim.debug_spawn(0, "dwarf_ironshield", x, y)
			if unit != null:
				ids.append(unit.id)
		if ids.size() >= 24:
			break
	_check(ids.size() >= 24, "tunnel perf spawned %d" % ids.size())
	if ids.size() < 24:
		return
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 40, 30, "", 1)
	var max_us = 0
	var sum_us = 0
	var max_searches = 0
	var searches_before = sim.path_searches
	var window = 240
	for i in window:
		var s0 = sim.path_searches
		var t0 = Time.get_ticks_usec()
		sim.step()
		var dt = Time.get_ticks_usec() - t0
		var ds = sim.path_searches - s0
		sum_us += dt
		if dt > max_us:
			max_us = dt
		if ds > max_searches:
			max_searches = ds
	var avg_us = sum_us / window
	var searches = sim.path_searches - searches_before
	print("tunnel route ticks=%d avg_us=%d max_us=%d searches=%d max_searches_tick=%d" % [
		window, avg_us, max_us, searches, max_searches
	])
	_check(max_searches <= 48, "tunnel route searches per tick %d stayed bounded" % max_searches)
	_check(max_us <= MAX_TICK_US, "tunnel route max tick %d us <= %d" % [max_us, MAX_TICK_US])
	_check(avg_us <= AVG_TICK_US, "tunnel route avg tick %d us <= %d" % [avg_us, AVG_TICK_US])
	var routed = 0
	for id in ids:
		var e = sim.entity_by_id(int(id))
		if e != null and e.alive and (e.in_tunnel or e.tunnel_enter_id != 0 or e.x / SimConst.FP >= 32):
			routed += 1
	_check(routed >= 12, "tunnel route sent units into the network, got %d" % routed)


func _mouth_on_bank(sim: SimWorld, west: bool) -> SimEntity:
	var x0 = 20 if west else 36
	var x1 = 28 if west else 46
	for y in range(24, 40):
		for x in range(x0, x1):
			if sim.can_place(0, "dwarf_tunnel", x, y):
				return sim.debug_spawn_building(0, "dwarf_tunnel", x, y)
	return null


func _block_bridge(sim: SimWorld) -> int:
	var n = 0
	# Seal the wooden deck. Water already cuts every other crossing.
	for y in range(29, 33):
		for x in range(30, 32):
			if not sim.is_walkable(x, y):
				continue
			var tower = sim.debug_spawn_building(0, "dwarf_arcane_tower", x, y)
			if tower != null:
				n += 1
	return n


func _spawn_mixed(sim: SimWorld) -> Array:
	var kinds = [
		"human_shieldman",
		"orc_ravager",
		"elf_bladedancer",
		"dwarf_ironshield",
		"goblin_cutter",
		"human_longbowman",
		"dwarf_pikeguard",
		"elf_sylvan_archer",
	]
	var ids: Array = []
	var n = 0
	for y in range(18, 42):
		for x in range(18, 28):
			if n >= GROUP:
				break
			if not sim.is_walkable(x, y):
				continue
			var unit = sim.debug_spawn(0, str(kinds[n % kinds.size()]), x, y)
			if unit != null:
				ids.append(unit.id)
				n += 1
		if n >= GROUP:
			break
	return ids
