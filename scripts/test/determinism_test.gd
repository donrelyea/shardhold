class_name DeterminismTest
extends RefCounted

const SEED := 12345
const TICKS := 6000
const MAPS := ["res://data/map_skirmish.json", "res://data/map_crossroads.json"]

var failures: Array = []


func run() -> int:
	failures = []
	print("Shardhold determinism test")
	_check_math()
	_check_rules()
	_check_grid_path()
	_check_map_path()
	_check_combat()
	_check_supply_cap()
	_check_wide_farms()
	_check_edge_spawns()
	_check_sandbox_wave()
	_check_formations()
	_check_siege_workshops()
	_check_lockstep()
	_check_lost_prereq()
	if not failures.is_empty():
		_report(0)
		return 1
	var started = Time.get_ticks_msec()
	var hashes = []
	for map_path in MAPS:
		print("Map %s" % map_path.get_file())
		var a = _play(map_path, true)
		var b = _play(map_path, true)
		_check(a.hash == b.hash, "%s live runs diverged %s vs %s" % [map_path.get_file(), StateHash.hex(a.hash), StateHash.hex(b.hash)])
		_check(a.commands_hash == b.commands_hash, "%s command streams diverged" % map_path.get_file())
		var replay = _replay(a, map_path)
		_check(not replay.desync, "%s replay desync %s" % [map_path.get_file(), replay.reason])
		_check(replay.hash == a.hash, "%s replay %s != %s" % [map_path.get_file(), StateHash.hex(replay.hash), StateHash.hex(a.hash)])
		_check_progress(a.sim, map_path.get_file())
		hashes.append(StateHash.hex(a.hash))
		print("  hash %s commands %d" % [StateHash.hex(a.hash), a.command_count])
	var elapsed = Time.get_ticks_msec() - started
	if failures.is_empty():
		print("DETERMINISM PASS")
		print("seed=%d" % SEED)
		print("ticks=%d" % TICKS)
		print("hash_skirmish=%s" % hashes[0])
		print("hash_crossroads=%s" % hashes[1])
		print("ms=%d" % elapsed)
		return 0
	_report(elapsed)
	return 1


func smoke() -> int:
	failures = []
	print("Shardhold smoke")
	var h1 = _smoke_once()
	var h2 = _smoke_once()
	_check(h1 == h2 and h1 != 0, "smoke diverged")
	if failures.is_empty():
		print("SMOKE PASS hash=%s" % StateHash.hex(h1))
		return 0
	_report(0)
	return 1


func _smoke_once() -> int:
	var sim = _make(MAPS[0], false)
	while sim.tick < 800:
		sim.step()
	return sim.last_hash


func _hash_stride() -> int:
	var args = OS.get_cmdline_user_args()
	var at = args.find("--hash-stride")
	if at >= 0 and at + 1 < args.size():
		return maxi(1, int(args[at + 1]))
	return 1000


func _play(map_path: String, record: bool) -> Dictionary:
	var sim = _make(map_path, record)
	var h0 = sim.last_hash
	while sim.tick < TICKS:
		sim.step()
		if sim.tick % _hash_stride() == 0:
			print("  tick %d hash %s" % [sim.tick, StateHash.hex(sim.last_hash)])
		if _match_over(sim) and sim.tick > 30:
			break
	var ch = 0
	var cc = 0
	if sim.recorder != null:
		sim.recorder.ticks = sim.tick
		ch = _commands_hash(sim.recorder)
		cc = sim.recorder.commands.size()
	return {"sim": sim, "hash": sim.last_hash, "h0": h0, "log": sim.recorder, "commands_hash": ch, "command_count": cc, "ticks": sim.tick}


func _replay(bundle: Dictionary, map_path: String) -> Dictionary:
	var path = "user://replays/determinism_%s.json" % map_path.get_file().get_basename()
	var log: ReplayLog = bundle.log
	log.ticks = bundle.ticks
	if not log.save(path):
		failures.append("could not write replay")
		return {"hash": 0, "desync": true, "reason": "write"}
	var loaded = ReplayLog.load_file(path)
	var sim = SimWorld.new(DataLibrary.load_default(), loaded.seed)
	var map_file = loaded.apply_before_setup(sim)
	sim.setup(map_file)
	loaded.apply_after_setup(sim)
	sim.last_hash = sim.hash_state()
	sim.ai_enabled = false
	sim.install_replay(loaded)
	while sim.tick < bundle.ticks and not sim.desync:
		sim.step()
	return {"hash": sim.last_hash, "desync": sim.desync, "reason": sim.desync_reason}


func _make(map_path: String, record: bool) -> SimWorld:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = true
	sim.ai_profile = "easy"
	if record:
		sim.recorder = ReplayLog.new(SEED, map_path.get_file().get_basename())
	sim.setup(map_path)
	for i in sim.players.size():
		sim.set_ai_player(i, true)
	return sim


func _match_over(sim) -> bool:
	var alive = 0
	for p in sim.players:
		if not p.defeated:
			alive += 1
	return alive <= 1


func _check_math() -> void:
	_check(7 / 2 == 3, "integer division")
	_check(MathU.isqrt(1024 * 1024) == 1024, "isqrt")


func _check_rules() -> void:
	var lib = DataLibrary.load_default()
	var dmg = lib.compute_damage(10, "normal", "medium", 3)
	_check(dmg == 7, "10 normal vs medium/3 armor expected 7, got %d" % dmg)
	_check(lib.keep_gold(100, 61) == 70, "levy")
	_check(lib.keep_gold(100, 101) == 40, "tithe")
	_check(lib.supply_cap == 160, "hard cap")
	var stone = lib.resource(SimConst.RES_STONE)
	_check(stone != null and not stone.stub, "stone is gatherable")
	_check(lib.unit("human_shieldman") != null and lib.unit("orc_ogre_brute") != null, "roster")
	_check(lib.unit("elf_grovetender") != null and lib.unit("elf_shadow_ranger") != null, "elf roster")
	_check(lib.building("elf_town_hall") != null and lib.building("elf_farm").supply_provided == 10, "elf moonwell")
	_check(lib.ai_profiles.has("very_easy") and int(lib.ai_profiles["very_easy"].get("first_attack", 0)) >= 9600, "very easy waits")
	_check(lib.building("human_citadel") != null and lib.building("orc_bombard_tower") != null, "buildings")
	var stubs = 0
	var live = 0
	for row in lib.abilities:
		if bool(row.get("implemented", false)):
			live += 1
		else:
			stubs += 1
	_check(live >= 22 and stubs == 0, "abilities implemented %d stubbed %d" % [live, stubs])


func _check_grid_path() -> void:
	var walk = PackedByteArray()
	walk.resize(25)
	walk.fill(0)
	walk[12] = 1
	var pf = Pathfinder.new()
	var p1 = pf.find(walk, 5, 5, Vector2i(0, 2), Vector2i(4, 2))
	var p2 = pf.find(walk, 5, 5, Vector2i(0, 2), Vector2i(4, 2))
	_check(p1.size() == p2.size() and not p1.is_empty(), "stable path")


func _check_map_path() -> void:
	for map_path in MAPS:
		var sim = SimWorld.new(DataLibrary.load_default(), SEED)
		sim.ai_enabled = false
		sim.setup(map_path)
		var left = sim.town_hall(0)
		var right = sim.town_hall(1)
		_check(left != null and right != null, "halls on " + map_path)
		if left == null or right == null:
			continue
		var start = sim._nearest_walkable(left.tile_x + left.fw + 1, left.tile_y + 1)
		var goal = sim._nearest_walkable(right.tile_x - 1, right.tile_y + 1)
		var path = sim.debug_path(start, goal)
		if path.is_empty():
			print(sim.debug_ascii(0, 0, mini(sim.map_w, 40), mini(sim.map_h, 20)))
		_check(not path.is_empty(), "path across " + map_path)


func _check_combat() -> void:
	var sim = _make(MAPS[0], false)
	sim.ai_enabled = false
	var spot = _open_pair(sim)
	_check(spot.x >= 0, "open tiles")
	if spot.x < 0:
		return
	var a = sim.debug_spawn(0, "human_shieldman", spot.x, spot.y)
	var b = sim.debug_spawn(1, "orc_ravager", spot.x + 1, spot.y)
	var expect = sim._outgoing_damage(a, b)
	var before = b.hp
	sim.issue(0, SimCommand.Type.ATTACK, [a.id], b.id, 0, 0, "", 1)
	sim.step()
	_check(b.hp == before - expect, "melee hp %d expected drop %d" % [b.hp, expect])
	var bow = sim.debug_spawn(0, "human_longbowman", spot.x, spot.y + 3)
	var before_p = sim.entities.size()
	sim.issue(0, SimCommand.Type.ATTACK, [bow.id], b.id, 0, 0, "", 1)
	sim.step()
	var shots = 0
	for e in sim.entities:
		if e.kind == SimEntity.Kind.PROJECTILE:
			shots += 1
	for e in sim._incoming:
		if e.kind == SimEntity.Kind.PROJECTILE:
			shots += 1
	_check(shots >= 1, "longbow fired a projectile")
	_check(sim.entities.size() >= before_p, "projectile tracked")


func _check_supply_cap() -> void:
	var sim = _make(MAPS[0], false)
	sim.ai_enabled = false
	var cap = sim.supply_cap_of(0)
	_check(cap == 10, "hall provides 10 supply, got %d" % cap)
	var guard = 0
	var x = 20
	var y = 20
	while sim.supply_of(0) < cap and guard < 40:
		if sim.is_walkable(x, y):
			sim.debug_spawn(0, "human_peasant", x, y)
		x += 2
		if x > 40:
			x = 20
			y += 2
		guard += 1
	var hall = sim.town_hall(0)
	var gold_before = sim.players[0].gold
	sim.issue(0, SimCommand.Type.TRAIN, [hall.id], 0, 0, 0, "human_peasant", 1)
	sim.step()
	_check(sim.players[0].gold == gold_before, "train at supply cap spends nothing")
	sim.debug_spawn_building(0, "human_farm", 24, 30)
	_check(sim.supply_cap_of(0) == 18, "farm adds 8 supply, cap %d" % sim.supply_cap_of(0))


func _check_wide_farms() -> void:
	var lib = DataLibrary.load_default()
	for bid in ["human_farm", "orc_farm", "elf_farm", "dwarf_farm", "goblin_farm"]:
		var farm = lib.building(bid)
		_check(farm != null and farm.fw == 3 and farm.fh == 3, bid + " is 3x3")
	for map_path in MAPS:
		var sim = _make(map_path, false)
		sim.ai_enabled = false
		for pid in 2:
			var bid = "human_farm" if pid == 0 else "orc_farm"
			_check_placed_farm(sim, pid, bid, map_path.get_file())
	var extra = _make(MAPS[0], false)
	extra.ai_enabled = false
	for bid in ["elf_farm", "dwarf_farm", "goblin_farm"]:
		_check_placed_farm(extra, 0, bid, MAPS[0].get_file())


func _check_placed_farm(sim, pid: int, bid: String, map_name: String) -> void:
	var hall = sim.town_hall(pid)
	_check(hall != null, map_name + " has a hall")
	if hall == null:
		return
	var spot = _farm_ring(sim, pid, bid, hall.tile_x + hall.fw / 2, hall.tile_y + hall.fh / 2)
	_check(spot.x >= 0, "%s ring finds a 3x3 %s" % [map_name, bid])
	if spot.x < 0:
		return
	var built = sim.debug_spawn_building(pid, bid, spot.x, spot.y)
	_check(built != null and built.fw == 3 and built.fh == 3, "placed 3x3 " + bid)
	if built == null:
		return
	var worker_id = 0
	for id in sim.units_with_role(pid, "worker"):
		worker_id = int(id)
		break
	var worker = sim.entity_by_id(worker_id)
	_check(worker != null, "worker for " + bid)
	if worker == null:
		return
	var here = sim.tile_of_pos(worker.x, worker.y)
	var goals = sim._adjacent_walkable(built.tile_x, built.tile_y, built.fw, built.fh)
	var reached = false
	for g in goals:
		if g == here or not sim._path(here, g, pid).is_empty():
			reached = true
			break
	_check(not goals.is_empty() and reached, "worker paths to the 3x3 " + bid)
	var north = Vector2i(built.tile_x + 1, built.tile_y - 1)
	var south = Vector2i(built.tile_x + 1, built.tile_y + built.fh)
	if sim.is_walkable(north.x, north.y) and sim.is_walkable(south.x, south.y):
		var around = sim._path(north, south, pid)
		_check(not around.is_empty(), "path goes around " + bid)
		var stepped = false
		for t in around:
			if t.x >= built.tile_x and t.x < built.tile_x + built.fw and t.y >= built.tile_y and t.y < built.tile_y + built.fh:
				stepped = true
		_check(not stepped, "path stays off " + bid)


func _farm_ring(sim, pid: int, building_id: String, ox: int, oy: int) -> Vector2i:
	var data = sim.lib.building(building_id)
	if data == null:
		return Vector2i(-1, -1)
	for r in range(4, 11):
		for y in range(oy - r, oy + r + 1):
			for x in range(ox - r, ox + r + 1):
				if absi(x - ox) != r and absi(y - oy) != r:
					continue
				if x < 2 or y < 2 or x + data.fw > sim.map_w - 2 or y + data.fh > sim.map_h - 2:
					continue
				if sim.can_place(pid, building_id, x, y):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


func _check_edge_spawns() -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.setup(MAPS[0])
	var sides = ["north", "south", "west", "east"]
	for side in sides:
		var spot = _edge_spot(sim, side, 3, 3)
		_check(spot.x >= 0, "barracks fits on the " + side + " edge")
		if spot.x < 0:
			continue
		var built = sim.debug_spawn_building(0, "human_barracks", spot.x, spot.y)
		_check(built != null, "placed barracks on " + side)
		if built == null:
			continue
		var rally_x = clampi(spot.x + 4, 0, sim.map_w - 1)
		var rally_y = clampi(spot.y, 0, sim.map_h - 1)
		if not sim.is_walkable(rally_x, rally_y):
			rally_x = spot.x
			rally_y = clampi(spot.y + 4, 0, sim.map_h - 1)
		built.rally_set = true
		built.rally_tx = rally_x
		built.rally_ty = rally_y
		var before = sim.entities.size() + sim._incoming.size()
		var spawned = sim._spawn_unit_near(built, "human_shieldman")
		_check(spawned, "spawned beside " + side + " barracks")
		var newbie = null
		for e in sim._incoming:
			if e.kind == SimEntity.Kind.UNIT and e.type_id == "human_shieldman":
				newbie = e
		if newbie == null:
			for e in sim.entities:
				if e.kind == SimEntity.Kind.UNIT and e.type_id == "human_shieldman" and e.id >= before:
					newbie = e
		_check(newbie != null, "found the new unit on " + side)
		if newbie == null:
			continue
		var tx = newbie.x / SimConst.FP
		var ty = newbie.y / SimConst.FP
		_check(tx >= 0 and ty >= 0 and tx < sim.map_w and ty < sim.map_h, side + " spawn stays on the map (%d,%d)" % [tx, ty])
		_check(sim.is_walkable(tx, ty), side + " spawn tile is walkable")
		_check(tx < built.tile_x or tx >= built.tile_x + built.fw or ty < built.tile_y or ty >= built.tile_y + built.fh, side + " spawn is outside the footprint")
		_check(newbie.order == SimEntity.Order.MOVE and newbie.dest_tx == rally_x and newbie.dest_ty == rally_y, side + " unit walks to the rally")
	var pocket = _seal_pocket(sim)
	_check(pocket.x >= 0, "found a grass tile to seal")
	if pocket.x >= 0:
		_check(not sim.can_place(0, "human_palisade", pocket.x, pocket.y), "a building with no exit tile is rejected")


func _edge_spot(sim, side: String, fw: int, fh: int) -> Vector2i:
	var x0 = 2
	var y0 = 2
	var x1 = sim.map_w - fw - 2
	var y1 = sim.map_h - fh - 2
	var coords: Array = []
	if side == "north":
		for x in range(8, x1):
			coords.append(Vector2i(x, y0))
	elif side == "south":
		for x in range(8, x1):
			coords.append(Vector2i(x, y1))
	elif side == "west":
		for y in range(8, y1):
			coords.append(Vector2i(x0, y))
	else:
		for y in range(8, y1):
			coords.append(Vector2i(x1, y))
	for c in coords:
		if sim.can_place(0, "human_barracks", c.x, c.y):
			return c
	return Vector2i(-1, -1)


func _seal_pocket(sim) -> Vector2i:
	for y in range(10, sim.map_h - 10):
		for x in range(10, sim.map_w - 10):
			if sim.terrain[y * sim.map_w + x] != SimConst.TILE_GRASS:
				continue
			for ty in range(y - 1, y + 2):
				for tx in range(x - 1, x + 2):
					if tx == x and ty == y:
						continue
					sim.terrain[ty * sim.map_w + tx] = SimConst.TILE_ROCK
			return Vector2i(x, y)
	return Vector2i(-1, -1)


func _check_sandbox_wave() -> void:
	var first = _sandbox_once()
	var second = _sandbox_once()
	_check(first == second and first != 0, "sandbox wave diverged")
	var sim = _sandbox_world()
	sim.issue(0, SimCommand.Type.DEBUG, [], 0, 0, 0, "ai_attack", 1)
	while sim.tick < 8:
		sim.step()
	var moving = 0
	for e in sim.entities:
		if e.alive and e.owner == 1 and e.kind == SimEntity.Kind.UNIT and e.order == SimEntity.Order.ATTACK_MOVE:
			moving += 1
	_check(moving >= 3, "sandbox attack sends the AI army, got %d" % moving)
	var held = _sandbox_world()
	held.issue(0, SimCommand.Type.DEBUG, [], 0, 0, 0, "ai_hold", 1)
	while held.tick < 8:
		held.step()
	_check(held.ai_hold, "sandbox hold flag")
	var back = 0
	for e in held.entities:
		if e.alive and e.owner == 1 and e.order == SimEntity.Order.MOVE:
			back += 1
	_check(back >= 3, "sandbox retreat orders")
	var spawned = _sandbox_world()
	var spot = Vector2i(-1, -1)
	for y in range(20, 40):
		for x in range(20, 40):
			if spawned.is_walkable(x, y) and spawned._unit_on_tile(x, y) == 0:
				spot = Vector2i(x, y)
				break
		if spot.x >= 0:
			break
	_check(spot.x >= 0, "open tile for a dev spawn")
	if spot.x >= 0:
		spawned.issue(0, SimCommand.Type.DEBUG, [], 1, spot.x, spot.y, "spawn:orc_ravager", 1)
		spawned.step()
		spawned.step()
		var found = false
		for e in spawned.entities:
			if e.alive and e.type_id == "orc_ravager" and e.owner == 1 and e.x / SimConst.FP == spot.x and e.y / SimConst.FP == spot.y:
				found = true
		_check(found, "dev spawn landed on the clicked tile")


func _sandbox_world():
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = true
	sim.sandbox = true
	sim.ai_profile = "very_easy"
	sim.setup(MAPS[0])
	sim.set_ai_player(1, true)
	var hall = sim.town_hall(1)
	sim.debug_spawn(1, "orc_ravager", hall.tile_x - 2, hall.tile_y + 2)
	sim.debug_spawn(1, "orc_ravager", hall.tile_x - 2, hall.tile_y + 4)
	sim.debug_spawn(1, "orc_spearbiter", hall.tile_x - 3, hall.tile_y + 3)
	return sim


func _sandbox_once() -> int:
	var sim = _sandbox_world()
	var home = sim.town_hall(0)
	sim.issue(0, SimCommand.Type.DEBUG, [], 0, home.tile_x + 1, home.tile_y + 1, "ai_attack", 1)
	while sim.tick < 40:
		sim.step()
	return sim.last_hash


func _check_formations() -> void:
	_check_phase4d()
	var move_a = _bridge_cross()
	var move_b = _bridge_cross()
	_check(move_a == move_b and move_a != 0, "bridge crossing diverged")
	_check_forest_cross()
	_check_edge_clamp()
	_check_split_banks()
	_check_explicit_goals()
	var fight_a = _melee_blob()
	var fight_b = _melee_blob()
	_check(fight_a == fight_b and fight_a != 0, "formation attack diverged")
	_check_workers_yield()


func _bridge_cross() -> int:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.setup(MAPS[0])
	var ids: Array = []
	var n = 0
	for y in range(24, 36):
		for x in range(18, 26):
			if n >= 40:
				break
			if not sim.is_walkable(x, y):
				continue
			var u = sim.debug_spawn(0, "human_shieldman", x, y)
			if u != null:
				ids.append(u.id)
				n += 1
		if n >= 40:
			break
	if ids.size() < 40:
		failures.append("could not place 40 soldiers west of the bridge")
		return 0
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 40, 30, "", 1)
	var bad = 0
	var limit = 2600
	while sim.tick < limit:
		sim.step()
		var east = 0
		for id in ids:
			var e = sim.entity_by_id(int(id))
			if e == null:
				continue
			if not _on_ground(sim, e):
				bad += 1
			if e.x / SimConst.FP >= 32:
				east += 1
		if east == ids.size():
			break
	var oscillating = 0
	var arrived = 0
	for id in ids:
		var e = sim.entity_by_id(int(id))
		if e == null:
			continue
		if e.x / SimConst.FP >= 32:
			arrived += 1
		if e.order == SimEntity.Order.MOVE and e.path.is_empty() and e.repath_tries > 24 and e.x / SimConst.FP < 32:
			oscillating += 1
	var by_x = {}
	for id in ids:
		var e2 = sim.entity_by_id(int(id))
		if e2 == null:
			continue
		var xx = e2.x / SimConst.FP
		if xx >= 34 and xx <= 42:
			by_x[xx] = int(by_x.get(xx, 0)) + 1
	var deepest = 0
	for key in by_x.keys():
		deepest = maxi(deepest, int(by_x[key]))
	print("LANES tick=%d deepest_column=%d" % [sim.tick, deepest])
	_check(arrived == ids.size(), "bridge group crossed %d/%d by tick %d" % [arrived, ids.size(), sim.tick])
	_check(bad == 0, "bridge group stepped off the ground")
	_check(oscillating == 0, "bridge group oscillating %d" % oscillating)
	_check(deepest > 1, "group uses more than one lane after the choke, deepest %d" % deepest)
	_check(sim.tick < 2387, "group crossed at tick %d, not faster than the old single-file 2387" % sim.tick)
	return sim.last_hash


func _check_forest_cross() -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.setup(MAPS[0])
	var ids: Array = []
	var n = 0
	for y in range(40, 48):
		for x in range(8, 16):
			if n >= 30:
				break
			if not sim.is_walkable(x, y):
				continue
			var u = sim.debug_spawn(0, "human_shieldman", x, y)
			if u != null:
				ids.append(u.id)
				n += 1
	var buried = sim.debug_spawn(0, "human_shieldman", 19, 37)
	if buried == null or sim.is_walkable(19, 37):
		failures.append("forest tile did not accept the buried soldier")
		return
	ids.append(buried.id)
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 48, 28, "", 1)
	var bad = 0
	var crossed = -1
	while sim.tick < 2800:
		sim.step()
		var east = 0
		for id in ids:
			var e = sim.entity_by_id(int(id))
			if e == null:
				continue
			if not _on_ground(sim, e):
				bad += 1
			if e.x / SimConst.FP >= 32:
				east += 1
		if east == ids.size():
			crossed = sim.tick
			break
	print("FOREST tick=%d bad=%d" % [sim.tick, bad])
	_check(bad == 0, "forest group left walkable ground")
	_check(crossed > 0, "forest group did not clear the river by tick %d" % sim.tick)
	var buried_now = sim.entity_by_id(buried.id)
	_check(buried_now != null and buried_now.x / SimConst.FP >= 32, "soldier who started in the trees did not cross")


func _check_edge_clamp() -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.setup(MAPS[0])
	var ids: Array = []
	for y in [8, 9, 10]:
		var u = sim.debug_spawn(1, "orc_ravager", 2, y)
		if u != null:
			ids.append(u.id)
	var wet = sim.debug_spawn(1, "orc_ravager", 0, 9)
	if wet == null:
		failures.append("could not spawn the edge soldier")
		return
	ids.append(wet.id)
	sim.issue(1, SimCommand.Type.MOVE, ids, 0, 0, 9, "", 1)
	var bad = 0
	var end_stuck = 0
	while sim.tick < 800:
		sim.step()
		for id in ids:
			var e = sim.entity_by_id(int(id))
			if e == null:
				continue
			if not _on_ground(sim, e):
				bad += 1
	for id in ids:
		var e2 = sim.entity_by_id(int(id))
		if e2 == null:
			continue
		if e2.stuck_for > end_stuck:
			end_stuck = e2.stuck_for
		var tx = e2.x / SimConst.FP
		var ty = e2.y / SimConst.FP
		_check(tx >= 2 and ty >= 2 and tx < sim.map_w - 2 and ty < sim.map_h - 2, "unit still on the border at %d,%d" % [tx, ty])
	print("EDGE bad=%d stuck=%d" % [bad, end_stuck])
	_check(bad == 0, "edge group left the map or stood on blocked ground")
	_check(end_stuck < 40, "edge group froze, stuck_for %d" % end_stuck)


func _check_split_banks() -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.setup(MAPS[0])
	var west: Array = []
	for y in [22, 23, 24]:
		var u = sim.debug_spawn(0, "human_shieldman", 26, y)
		if u != null:
			west.append(u.id)
	var east: Array = []
	for i in 12:
		var u2 = sim.debug_spawn(0, "human_shieldman", 36 + (i % 3), 28 + i / 3)
		if u2 != null:
			east.append(u2.id)
	var ids = west.duplicate()
	ids.append_array(east)
	_check(west.size() == 3 and east.size() == 12, "split group placed")
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 44, 30, "", 1)
	var bad = 0
	var through = {}
	var idle_early = 0
	var arrived = -1
	while sim.tick < 2200:
		sim.step()
		var home = 0
		for id in ids:
			var e = sim.entity_by_id(int(id))
			if e == null:
				continue
			if not _on_ground(sim, e):
				bad += 1
			var tx = e.x / SimConst.FP
			var ty = e.y / SimConst.FP
			if west.has(id) and tx >= 30 and tx <= 31 and ty >= 29 and ty <= 32:
				through[id] = true
			if sim.tick >= 2 and e.order == SimEntity.Order.IDLE and maxi(absi(tx - e.dest_tx), absi(ty - e.dest_ty)) > e.arrive_r:
				idle_early += 1
			if maxi(absi(tx - e.dest_tx), absi(ty - e.dest_ty)) <= e.arrive_r:
				home += 1
		if home == ids.size() and arrived < 0:
			arrived = sim.tick
			break
	print("SPLIT tick=%d bad=%d through=%d" % [sim.tick, bad, through.size()])
	_check(bad == 0, "split group stood on blocked ground")
	_check(idle_early == 0, "a soldier went idle before reaching his tile")
	_check(through.size() == west.size(), "west soldiers did not use the bridge")
	_check(arrived > 0, "split group did not arrive by tick %d" % sim.tick)


func _check_explicit_goals() -> void:
	var goals = [[0, 14, 22], [0, 15, 22], [0, 16, 22]]
	var ids: Array = []
	var a = _explicit_world(ids, goals)
	ids.clear()
	var b = _explicit_world(ids, goals)
	_check(a != 0 and a == b, "explicit goals diverged")
	var replay_sim = SimWorld.new(DataLibrary.load_default(), SEED)
	replay_sim.ai_enabled = false
	replay_sim.setup(MAPS[0])
	var replay_ids: Array = []
	for x in [8, 9, 10]:
		var u = replay_sim.debug_spawn(0, "human_shieldman", x, 20)
		if u != null:
			replay_ids.append(u.id)
	var pairs: Array = []
	for i in replay_ids.size():
		pairs.append([replay_ids[i], 14 + i, 22])
	var host = SimWorld.new(DataLibrary.load_default(), SEED)
	host.ai_enabled = false
	host.recorder = ReplayLog.new(SEED, "skirmish")
	host.setup(MAPS[0])
	var host_ids: Array = []
	for x in [8, 9, 10]:
		var spawned = host.debug_spawn(0, "human_shieldman", x, 20)
		if spawned != null:
			host_ids.append(spawned.id)
	var host_pairs: Array = []
	for i in host_ids.size():
		host_pairs.append([host_ids[i], 14 + i, 22])
		var e = host.entity_by_id(int(host_ids[i]))
		_check(e != null, "explicit spawn")
	host.issue(0, SimCommand.Type.MOVE, host_ids, 0, 14, 22, "", 1, host_pairs)
	while host.tick < 500:
		host.step()
	for i in host_ids.size():
		var done = host.entity_by_id(int(host_ids[i]))
		_check(done != null and done.dest_tx == 14 + i and done.dest_ty == 22, "explicit dest %d" % i)
		_check(done.x / SimConst.FP == done.dest_tx and done.y / SimConst.FP == done.dest_ty, "explicit arrival %d" % i)
	_check(host.recorder.commands.size() > 0, "explicit command recorded")
	var row = host.recorder.commands[0]
	var restored = SimCommand.from_dict(row)
	_check(restored.goal_ids.size() == host_ids.size(), "replay kept the tile list")
	var ghost = SimWorld.new(DataLibrary.load_default(), SEED)
	ghost.ai_enabled = false
	ghost.setup(MAPS[0])
	for x in [8, 9, 10]:
		ghost.debug_spawn(0, "human_shieldman", x, 20)
	ghost._enqueue(SimCommand.from_dict(row))
	while ghost.tick < 500:
		ghost.step()
	_check(ghost.last_hash == host.last_hash, "replayed explicit goals hash")
	print("EXPLICIT hash=%s" % StateHash.hex(host.last_hash))


func _explicit_world(ids: Array, _unused: Array) -> int:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.setup(MAPS[0])
	for x in [8, 9, 10]:
		var u = sim.debug_spawn(0, "human_shieldman", x, 20)
		if u != null:
			ids.append(u.id)
	var pairs: Array = []
	for i in ids.size():
		pairs.append([ids[i], 14 + i, 22])
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 14, 22, "", 1, pairs)
	while sim.tick < 500:
		sim.step()
	return sim.last_hash


func _on_ground(sim, e) -> bool:
	var tx = e.x / SimConst.FP
	var ty = e.y / SimConst.FP
	if tx < 0 or ty < 0 or tx >= sim.map_w or ty >= sim.map_h:
		return false
	return sim.is_walkable(tx, ty)


func _melee_blob() -> int:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.setup(MAPS[0])
	var spot = _open_block(sim, 18, 10)
	if spot.x < 0:
		failures.append("no open field for the attack group")
		return 0
	var ids: Array = []
	var n = 0
	for y in range(spot.y, spot.y + 8):
		for x in range(spot.x, spot.x + 6):
			if n >= 40:
				break
			var u = sim.debug_spawn(0, "human_shieldman", x, y)
			if u != null:
				ids.append(u.id)
				n += 1
		if n >= 40:
			break
	var foes: Array = []
	for i in 8:
		var foe = sim.debug_spawn(1, "orc_ravager", spot.x + 12 + (i % 3), spot.y + 2 + i / 3)
		if foe != null:
			foe.hp = 50000
			foe.hp_max = 50000
			foe.auto_acquire = false
			foe.damage = 0
			foes.append(foe.id)
	if ids.size() < 40 or foes.size() < 8:
		failures.append("could not place the attack group")
		return 0
	sim.issue(0, SimCommand.Type.ATTACK_MOVE, ids, 0, spot.x + 13, spot.y + 4, "", 1)
	while sim.tick < 2000:
		sim.step()
	var engaged = 0
	var oscillating = 0
	for id in ids:
		var e = sim.entity_by_id(int(id))
		if e == null:
			continue
		var near = false
		for fid in foes:
			var foe = sim.entity_by_id(int(fid))
			if foe == null or not foe.alive:
				continue
			var dx = absi(e.x / SimConst.FP - foe.x / SimConst.FP)
			var dy = absi(e.y / SimConst.FP - foe.y / SimConst.FP)
			if maxi(dx, dy) <= 5 or sim._in_range(e, foe):
				near = true
		if e.order == SimEntity.Order.ATTACK and near:
			engaged += 1
		if e.path.is_empty() and e.repath_tries > 24 and e.order == SimEntity.Order.MOVE:
			oscillating += 1
	_check(engaged == ids.size(), "attack group engaged %d/%d" % [engaged, ids.size()])
	_check(oscillating == 0, "attack group oscillating %d" % oscillating)
	return sim.last_hash


func _open_block(sim, w: int, h: int) -> Vector2i:
	for y in range(8, sim.map_h - h - 8):
		for x in range(8, sim.map_w - w - 8):
			var ok = true
			for yy in h:
				if not ok:
					break
				for xx in w:
					if not sim.is_walkable(x + xx, y + yy):
						ok = false
						break
			if ok:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _check_workers_yield() -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.setup(MAPS[0])
	var workers: Array = []
	for i in 8:
		var w = sim.debug_spawn(0, "human_peasant", 22, 16 + i)
		if w != null:
			workers.append(w.id)
	var soldiers: Array = []
	for i in 8:
		var s = sim.debug_spawn(0, "human_shieldman", 18, 16 + i)
		if s != null:
			soldiers.append(s.id)
	_check(workers.size() == 8 and soldiers.size() == 8, "worker line placed")
	sim.issue(0, SimCommand.Type.MOVE, soldiers, 0, 28, 19, "", 1)
	while sim.tick < 400:
		sim.step()
	var passed = 0
	var alive = 0
	for id in soldiers:
		var e = sim.entity_by_id(int(id))
		if e != null and e.x / SimConst.FP > 22:
			passed += 1
	for id in workers:
		var e = sim.entity_by_id(int(id))
		if e != null and e.alive:
			alive += 1
	_check(passed == soldiers.size(), "soldiers passed the workers %d/%d" % [passed, soldiers.size()])
	_check(alive == workers.size(), "workers survived the push")


func _check_siege_workshops() -> void:
	for faction_id in ["human", "orc", "elf", "dwarf", "goblin"]:
		var sim = SimWorld.new(DataLibrary.load_default(), SEED)
		sim.ai_enabled = false
		sim.faction_override[0] = faction_id
		sim.setup(MAPS[0])
		var fac = sim.lib.faction(faction_id)
		var siege_id = str(fac.buildings_by_role.get("siege", ""))
		var siege = sim.lib.building(siege_id)
		_check(siege != null and siege.buildable, faction_id + " has a buildable siege workshop")
		if siege == null:
			continue
		var locked = sim.requirement_text(0, siege)
		_check(not sim._requirements_met(0, siege), faction_id + " siege starts locked")
		_check(locked.find("keep") >= 0, faction_id + " requirement text names the keep (" + locked + ")")
		sim.debug_spawn_building(0, str(fac.buildings_by_role["keep"]), 18, 18)
		sim.debug_spawn_building(0, str(fac.buildings_by_role["blacksmith"]), 24, 18)
		_check(sim._requirements_met(0, siege), faction_id + " siege unlocks with keep and blacksmith")
		_check(sim.requirement_text(0, siege) == "", faction_id + " requirement text clears")
		var spot = _open_block(sim, siege.fw, siege.fh)
		_check(spot.x >= 0 and sim.can_place(0, siege_id, spot.x, spot.y), faction_id + " can place the siege workshop")


func _check_lockstep() -> void:
	var host = LockstepHost.new(DataLibrary.load_default(), SEED, MAPS[0], "easy")
	var ok = true
	var n = 0
	while n < 400 and ok:
		ok = host.step_pair()
		n += 1
	_check(ok, "lockstep desync at tick %d" % host.desync_tick)
	_check(host.authority.last_hash == host.peer.last_hash, "lockstep final hash")


func _check_progress(sim, label: String) -> void:
	var built = 0
	var trained = 0
	var stone = 0
	var seen = 0
	for p in sim.players:
		trained += p.units_trained
		stone += p.stone_deposited
		for i in p.fog.size():
			if int(p.fog[i]) > 0:
				seen += 1
	for e in sim.entities:
		if e.kind == SimEntity.Kind.BUILDING and e.owner >= 0 and e.type_id != "human_town_hall" and e.type_id != "orc_town_hall" and e.type_id != "human_keep" and e.type_id != "orc_keep":
			if e.complete or e.progress > 0:
				built += 1
	_check(built > 0, label + " built something")
	_check(trained > 0, label + " trained something")
	_check(seen > 50, label + " fog explored")
	_check(stone > 0, label + " gathered stone")


func _open_pair(sim) -> Vector2i:
	for y in range(24, 40):
		for x in range(18, 28):
			if sim.is_walkable(x, y) and sim.is_walkable(x + 1, y) and sim.is_walkable(x, y + 3):
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _commands_hash(log: ReplayLog) -> int:
	var h = StateHash.OFFSET
	h = StateHash.mix(h, log.commands.size())
	for c in log.commands:
		h = StateHash.mix(h, int(c["tick"]))
		h = StateHash.mix(h, int(c["seq"]))
		h = StateHash.mix(h, int(c["player"]))
		h = StateHash.mix(h, int(c["type"]))
		h = StateHash.mix(h, int(c["target"]))
		h = StateHash.mix(h, int(c["x"]))
		h = StateHash.mix(h, int(c["y"]))
		h = StateHash.text(h, str(c["name"]))
	return h


func _check_phase4d() -> void:
	_check_guard_gate()
	_check_tower_fight()
	_check_mill_bonus()
	_check_march_stagger()
	_check_front_rank()
	_check_rotated_front()


func _fresh() -> SimWorld:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.setup(MAPS[0])
	return sim


func _check_lost_prereq() -> void:
	var sim = _fresh()
	sim.players[0].gold = 5000
	sim.players[0].timber = 5000
	sim.players[0].stone = 5000
	var keep = sim.debug_spawn_building(0, "human_keep", 30, 30)
	var smith = sim.debug_spawn_building(0, "human_blacksmith", 24, 30)
	_check(keep != null and smith != null, "prereq buildings spawned")
	var ready = sim.requirement_card(0, sim.lib.building("human_mage_tower"))
	_check(ready.find("[x] Keep") >= 0, "mage tower card checks off Keep")
	keep.alive = false
	keep.hp = 0
	var lost = sim.requirement_card(0, sim.lib.building("human_mage_tower"))
	_check(lost.find("[ ] Keep") >= 0, "destroyed Keep is unchecked")
	_check(lost.find("Upgrade to Keep") >= 0, "card says how to get the Keep")
	_check(lost.find("Town Hall") >= 0, "Keep chain includes the Town Hall")
	var worker = null
	for e in sim.entities:
		if e.alive and e.owner == 0 and e.role == "worker":
			worker = e
			break
	_check(worker != null, "worker present")
	var spot = Vector2i(-1, -1)
	for y in range(4, 34):
		for x in range(4, 44):
			if sim.can_place(0, "human_mage_tower", x, y):
				spot = Vector2i(x, y)
				break
		if spot.x >= 0:
			break
	_check(spot.x >= 0, "open tile for the mage tower")
	var before = worker.order
	sim.issue(0, SimCommand.Type.BUILD, [worker.id], 0, spot.x, spot.y, "human_mage_tower", 1)
	sim.step()
	_check(worker.order == before, "worker was not sent to build")
	_check(sim.reject_note.find("Keep") >= 0, "build rejected with the keep reason")
	var built = false
	for e2 in sim.entities:
		if e2.alive and e2.type_id == "human_mage_tower":
			built = true
	_check(not built, "mage tower was not created")
	print("LOST PREREQ rejected")


func _check_guard_gate() -> void:
	var sim = _fresh()
	var tower = sim.debug_spawn_building(0, "human_watchtower", 22, 22)
	sim.debug_spawn_building(0, "human_archery", 8, 22)
	_check(tower != null, "watchtower placed")
	sim.issue(0, SimCommand.Type.UPGRADE, [tower.id], 0, 0, 0, "human_arrow_tower", 1)
	sim.step()
	_check(tower.upgrade_to == "", "guard tower upgraded without a lumber mill")
	sim.debug_spawn_building(0, "human_lumber_mill", 14, 18)
	sim.issue(0, SimCommand.Type.UPGRADE, [tower.id], 0, 0, 0, "human_arrow_tower", 1)
	sim.step()
	_check(tower.upgrade_to == "human_arrow_tower", "lumber mill did not unlock the guard tower")
	var guard = 0
	while tower.role != "arrow_tower" and guard < 420:
		sim.step()
		guard += 1
	_check(tower.role == "arrow_tower" and tower.damage > 0, "guard tower upgrade did not finish")
	print("GUARD upgrade ticks=%d" % guard)


func _check_tower_fight() -> void:
	var sim = _fresh()
	var tower = sim.debug_spawn_building(0, "human_arrow_tower", 20, 20)
	var foot = sim.debug_spawn(1, "human_shieldman", 22, 20)
	var mage = sim.debug_spawn(1, "human_battlemage", 24, 20)
	var siege = sim.debug_spawn(1, "human_ballista", 26, 20)
	_check(tower != null and foot != null and mage != null and siege != null, "tower targets placed")
	sim.step()
	var shot = _projectile_at(sim, siege.id)
	_check(shot != null, "guard tower did not shoot the siege engine first")
	siege.alive = false
	siege.hp = 0
	foot.alive = false
	foot.hp = 0
	mage.hp = 400
	mage.hp_max = 400
	var found_mage = false
	for _i in 40:
		sim.step()
		if _projectile_at(sim, mage.id) != null:
			found_mage = true
			break
	_check(found_mage, "guard tower did not switch to the spellcaster")
	mage.alive = false
	mage.hp = 0
	var air = sim.debug_spawn(1, "human_shieldman", 20, 23)
	air.domain = "air"
	air.hp = 500
	air.hp_max = 500
	var air_hp = air.hp
	for _j in 30:
		sim.step()
	_check(air.hp < air_hp, "guard tower could not hit an air unit")
	var cannon = sim.debug_spawn_building(0, "human_bombard_tower", 40, 20)
	var flyer = sim.debug_spawn(1, "human_shieldman", 43, 20)
	flyer.domain = "air"
	flyer.hp = 400
	flyer.hp_max = 400
	var splash_air = sim.debug_spawn(1, "human_shieldman", 46, 21)
	splash_air.domain = "air"
	splash_air.hp = 400
	splash_air.hp_max = 400
	var ground = sim.debug_spawn(1, "human_shieldman", 46, 20)
	ground.hp = 400
	ground.hp_max = 400
	var flyer_hp = flyer.hp
	var splash_hp = splash_air.hp
	var ground_hp = ground.hp
	for _k in 80:
		sim.step()
	_check(ground.hp < ground_hp, "cannon tower did not shoot the ground unit")
	_check(flyer.hp == flyer_hp and splash_air.hp == splash_hp, "cannon tower hit an air unit")
	var sure = _fresh()
	var guard_tower = sure.debug_spawn_building(0, "human_arrow_tower", 20, 20)
	var dodge = sure.debug_spawn(1, "human_shieldman", 22, 20)
	dodge.ability = "evade"
	dodge.armor = 0
	dodge.armor_type = "unarmored"
	dodge.auto_acquire = false
	dodge.attack_range = 0
	dodge.hp = 500
	dodge.hp_max = 500
	var per = sure._outgoing_damage(guard_tower, dodge)
	var before = sure.damage_events
	var hp0 = dodge.hp
	for _n in 24 * 6:
		sure.step()
	guard_tower.attack_range = 0
	for _n in 30:
		sure.step()
	var shots = sure.damage_events - before
	_check(per > 0 and shots >= 6, "guard tower never-miss setup")
	_check(hp0 - dodge.hp == shots * per, "guard tower missed a shot")
	print("TOWER shots=%d dmg=%d" % [shots, per])


func _projectile_at(sim: SimWorld, target_id: int):
	for e in sim.entities:
		if e.alive and e.kind == SimEntity.Kind.PROJECTILE and e.target_id == target_id:
			return e
	for e in sim._incoming:
		if e.alive and e.kind == SimEntity.Kind.PROJECTILE and e.target_id == target_id:
			return e
	return null


func _check_mill_bonus() -> void:
	var sim = _fresh()
	_check(sim.timber_price(0, 15) == 15, "timber price changed with no mill")
	_check(sim.train_ticks(0, "human_longbowman") == 400, "archer time changed with no mill")
	sim.debug_spawn_building(0, "human_lumber_mill", 14, 18)
	_check(sim.timber_price(0, 15) == 13, "mill timber cut")
	_check(sim.timber_price(0, 40) == 36, "mill archer timber")
	_check(sim.train_ticks(0, "human_longbowman") == 320, "mill archer training")
	_check(sim.train_ticks(0, "human_shieldman") == 400, "mill sped up infantry")
	_check(sim.gold_price(0, "human_shieldman") == 110, "gold price changed early")
	var hall_gold = sim.players[0].gold
	var hall_timber = sim.players[0].timber
	var barracks = sim.debug_spawn_building(0, "human_barracks", 24, 16)
	sim.issue(0, SimCommand.Type.TRAIN, [barracks.id], 0, 0, 0, "human_shieldman", 1)
	sim.step()
	_check(hall_timber - sim.players[0].timber == 13, "train did not charge the mill timber price")
	_check(hall_gold - sim.players[0].gold == 110, "train gold changed before blacksmith")
	sim.players[0].techs.append("melee_weapons=1")
	_check(sim.gold_price(0, "human_shieldman") == 99, "blacksmith gold cut")
	_check(sim.train_ticks(0, "human_shieldman") == 320, "blacksmith train time")
	_check(sim.gold_price(0, "human_longbowman") == 70, "blacksmith cut archer gold")
	_check(sim.train_ticks(0, "human_halberdier") == 320 or sim.lib.unit("human_halberdier").role == "pike", "pike is foot")
	if sim.lib.unit("human_halberdier").role == "pike":
		_check(sim.train_ticks(0, "human_halberdier") == maxi(1, sim.lib.unit("human_halberdier").train_time * 80 / 100), "blacksmith pike time")
	print("MILL ok")


func _check_march_stagger() -> void:
	var sim = _fresh()
	var ids: Array = []
	for y in [20, 21, 22]:
		var u = sim.debug_spawn(0, "human_shieldman", 8, y)
		ids.append(u.id)
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 18, 21, "", 1)
	sim.step()
	var deps: Array = []
	for id in ids:
		deps.append(sim.entity_by_id(int(id)).depart_tick)
	deps.sort()
	_check(int(deps[1]) - int(deps[0]) == SimConst.MOVE_STAGGER, "stagger gap")
	_check(int(deps[2]) - int(deps[1]) == SimConst.MOVE_STAGGER, "stagger gap 2")
	_check(SimConst.MOVE_STAGGER == 5, "quarter-second stagger")
	print("STAGGER %s" % str(deps))


func _check_front_rank() -> void:
	var sim = _fresh()
	var ids: Array = []
	for y in [20, 21, 22]:
		ids.append(sim.debug_spawn(0, "human_shieldman", 10, y).id)
	for y in [20, 21]:
		ids.append(sim.debug_spawn(0, "human_longbowman", 8, y).id)
	var goals = sim.plan_group_goals(ids, Vector2i(20, 21), 0)
	var again = sim.plan_group_goals(ids, Vector2i(20, 21), 0)
	_check(goals.size() == 5 and str(goals) == str(again), "front assignment unstable")
	var sx = 0
	var sy = 0
	for id in ids:
		var at = sim.entity_by_id(int(id))
		sx += at.x / SimConst.FP
		sy += at.y / SimConst.FP
	var cx = sx / ids.size()
	var cy = sy / ids.size()
	var fx = 0
	var fy = 0
	if 20 > cx:
		fx = 1
	elif 20 < cx:
		fx = -1
	if 21 > cy:
		fy = 1
	elif 21 < cy:
		fy = -1
	var worst_front = 1000000
	var best_back = -1000000
	var front_n = 0
	var back_n = 0
	for row in goals:
		var e = sim.entity_by_id(int(row[0]))
		var score = (int(row[1]) - cx) * fx + (int(row[2]) - cy) * fy
		if sim.is_back_rank(e):
			back_n += 1
			if score > best_back:
				best_back = score
		else:
			front_n += 1
			if score < worst_front:
				worst_front = score
	_check(front_n == 3 and back_n == 2, "front rank counts")
	_check(worst_front >= best_back, "infantry were not in front of the archers")
	print("FRONT melee=%d ranged=%d" % [worst_front, best_back])


func _check_rotated_front() -> void:
	var sim = _fresh()
	var ids: Array = []
	for y in [20, 21, 22]:
		ids.append(sim.debug_spawn(0, "human_shieldman", 10, y).id)
	for y in [20, 21]:
		ids.append(sim.debug_spawn(0, "human_longbowman", 8, y).id)
	var click = Vector2i(20, 21)
	var auto_face = sim.preview_facing(ids, click, 0, 0)
	var clock = sim.rotate_facing(auto_face, 1)
	var counter = sim.rotate_facing(auto_face, -1)
	_check(clock != auto_face and counter != auto_face and clock != counter, "45 degree rotation")
	_check(sim.rotate_facing(clock, -1) == auto_face, "comma undoes period")
	var turned = sim.plan_group_goals(ids, click, 0, sim.preview_facing(ids, click, 0, 2))
	var auto = sim.plan_group_goals(ids, click, 0)
	_check(str(turned) != str(auto), "rotated tiles match the unrotated formation")
	var face = sim.preview_facing(ids, click, 0, 2)
	var worst_front = 1000000
	var best_back = -1000000
	for row in turned:
		var e = sim.entity_by_id(int(row[0]))
		var score = (int(row[1]) - 9) * face.x + (int(row[2]) - 20) * face.y
		if sim.is_back_rank(e):
			if score > best_back:
				best_back = score
		elif score < worst_front:
			worst_front = score
	_check(worst_front >= best_back, "rotated front is not the melee edge")
	print("ROTATE %s -> %s" % [str(auto_face), str(face)])


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failures.append(msg)
		printerr("FAIL: " + msg)


func _report(elapsed: int) -> void:
	printerr("DETERMINISM FAIL (%d) elapsed %d" % [failures.size(), elapsed])
	for msg in failures:
		printerr(" - " + msg)
