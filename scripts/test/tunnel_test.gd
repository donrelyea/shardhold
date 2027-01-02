class_name TunnelTest
extends RefCounted

## Dwarf tunnels: enter, travel, emerge, capacity, ejection, replay, lockstep,
## and the same GameSession command path the HUD and right-click use.

const SEED := 12345
const MAP := "res://data/map_skirmish.json"

var failures: Array = []


func run() -> int:
	failures = []
	print("Shardhold tunnel test")
	_check_enter_emerge()
	_check_travel()
	_check_capacity()
	_check_siege_blocked()
	_check_eject_on_destroy()
	_check_replay_and_lockstep()
	_check_input_path()
	_check_group_route()
	_check_siege_fallback()
	_check_gather_route()
	if failures.is_empty():
		print("TUNNEL PASS")
		return 0
	for line in failures:
		print("TUNNEL FAIL ", line)
	return 1


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)


func _dwarf_world() -> SimWorld:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.faction_override[0] = "dwarf"
	sim.faction_override[1] = "orc"
	sim.setup(MAP)
	sim.players[0].gold = 5000
	sim.players[0].timber = 5000
	sim.players[0].stone = 5000
	return sim


func _open_pair(sim: SimWorld) -> Array:
	var spots: Array = []
	for y in range(4, sim.map_h - 6):
		for x in range(4, sim.map_w - 6):
			if sim.can_place(0, "dwarf_tunnel", x, y):
				spots.append(Vector2i(x, y))
				if spots.size() >= 8:
					break
		if spots.size() >= 8:
			break
	if spots.size() < 2:
		return []
	var a: Vector2i = spots[0]
	var b: Vector2i = spots[0]
	var best = -1
	for spot in spots:
		var d = MathU.octile(a.x, a.y, spot.x, spot.y)
		if d > best:
			best = d
			b = spot
	return [a, b]


func _mouths(sim: SimWorld) -> Array:
	var pair = _open_pair(sim)
	if pair.size() < 2:
		return []
	var a = sim.debug_spawn_building(0, "dwarf_tunnel", pair[0].x, pair[0].y)
	var b = sim.debug_spawn_building(0, "dwarf_tunnel", pair[1].x, pair[1].y)
	return [a, b]


func _soldier_near(sim: SimWorld, mouth: SimEntity, dx: int = 0):
	var tx = mouth.tile_x - 1 + dx
	var ty = mouth.tile_y + mouth.fh
	if not sim.is_walkable(tx, ty):
		tx = mouth.tile_x + mouth.fw
		ty = mouth.tile_y
	return sim.debug_spawn(0, "dwarf_ironshield", tx, ty)


func _step_n(sim: SimWorld, n: int) -> void:
	for _i in n:
		sim.step()


func _check_enter_emerge() -> void:
	var sim = _dwarf_world()
	var mouths = _mouths(sim)
	_check(mouths.size() == 2 and mouths[0] != null and mouths[1] != null, "spawn two mouths")
	if mouths.size() < 2:
		return
	var unit = _soldier_near(sim, mouths[0])
	_check(unit != null, "spawn ironshield")
	if unit == null:
		return
	sim.issue(0, SimCommand.Type.TUNNEL, [unit.id], mouths[0].id, 0, 0, "enter", 1)
	_step_n(sim, 40)
	_check(unit.in_tunnel, "unit entered the mouth")
	_check(sim.tunnel_count(0) == 1, "network holds one unit")
	_check(sim.tunnel_waiting_count(0) == 1, "unit is waiting")
	var fog_before = sim.fog_at(0, unit.x / SimConst.FP, unit.y / SimConst.FP)
	sim.issue(0, SimCommand.Type.TUNNEL, [mouths[1].id], mouths[1].id, 0, 0, "emerge", 1)
	_step_n(sim, 8)
	_check(not unit.in_tunnel, "unit emerged")
	_check(sim.tunnel_count(0) == 0, "network empty after emerge")
	var dist = MathU.octile(unit.x / SimConst.FP, unit.y / SimConst.FP, mouths[1].tile_x, mouths[1].tile_y)
	_check(dist <= 40, "emerged near the chosen mouth")
	_check(fog_before >= 0, "fog query stayed valid")


func _check_travel() -> void:
	var sim = _dwarf_world()
	var mouths = _mouths(sim)
	if mouths.size() < 2:
		_check(false, "travel mouths")
		return
	var unit = _soldier_near(sim, mouths[0])
	sim.issue(0, SimCommand.Type.TUNNEL, [unit.id], mouths[1].id, 0, 0, "travel", 1)
	var entered = false
	for _i in 80:
		sim.step()
		if unit.in_tunnel:
			entered = true
			break
	_check(entered, "travel entered a mouth")
	_check(unit.tunnel_dest_id == mouths[1].id, "travel destination set")
	_check(sim.tunnel_transit_count(0) == 1, "unit counted in transit")
	var guard = 0
	while unit.in_tunnel and guard < 120:
		sim.step()
		guard += 1
	_check(not unit.in_tunnel, "travel emerged")
	var dist = MathU.octile(unit.x / SimConst.FP, unit.y / SimConst.FP, mouths[1].tile_x, mouths[1].tile_y)
	_check(dist <= 40, "travel emerged at the destination")
	_check(guard >= SimConst.TUNNEL_TRAVEL_MIN, "travel waited the minimum delay")


func _check_capacity() -> void:
	var sim = _dwarf_world()
	var mouths = _mouths(sim)
	if mouths.is_empty():
		_check(false, "capacity mouths")
		return
	var ids: Array = []
	for i in 13:
		var u = sim.debug_spawn(0, "dwarf_delver", mouths[0].tile_x - 2, mouths[0].tile_y + mouths[0].fh + (i % 3))
		if u != null:
			ids.append(u.id)
	_check(ids.size() == 13, "spawned 13 delvers")
	sim.issue(0, SimCommand.Type.TUNNEL, ids, mouths[0].id, 0, 0, "enter", 1)
	_step_n(sim, 80)
	_check(sim.tunnel_count(0) == SimConst.TUNNEL_CAPACITY, "capacity capped at 12, got %d" % sim.tunnel_count(0))
	var outside = 0
	for id in ids:
		var e = sim.entity_by_id(int(id))
		if e != null and not e.in_tunnel:
			outside += 1
	_check(outside == 1, "one delver stayed outside, got %d" % outside)


func _check_siege_blocked() -> void:
	var sim = _dwarf_world()
	var mouths = _mouths(sim)
	if mouths.is_empty():
		_check(false, "siege mouths")
		return
	var ram = sim.debug_spawn(0, "dwarf_iron_ram", mouths[0].tile_x - 1, mouths[0].tile_y + mouths[0].fh)
	_check(ram != null, "spawn iron ram")
	if ram == null:
		return
	_check(not sim.can_use_tunnel(ram), "siege cannot use tunnels")
	sim.issue(0, SimCommand.Type.TUNNEL, [ram.id], mouths[0].id, 0, 0, "enter", 1)
	_step_n(sim, 30)
	_check(not ram.in_tunnel, "iron ram stayed on the map")


func _check_eject_on_destroy() -> void:
	var sim = _dwarf_world()
	var mouths = _mouths(sim)
	if mouths.size() < 2:
		_check(false, "eject mouths")
		return
	var unit = _soldier_near(sim, mouths[0])
	sim.issue(0, SimCommand.Type.TUNNEL, [unit.id], mouths[0].id, 0, 0, "enter", 1)
	_step_n(sim, 40)
	_check(unit.in_tunnel, "unit waiting before destroy")
	var hp = unit.hp
	sim.debug_remove(mouths[0].id)
	_check(not unit.in_tunnel, "waiting unit ejected when its mouth died")
	_check(unit.alive and unit.hp == hp, "ejection dealt no damage")
	# Last mouth: enter the remaining one, then destroy it.
	var unit2 = _soldier_near(sim, mouths[1], 1)
	sim.issue(0, SimCommand.Type.TUNNEL, [unit2.id], mouths[1].id, 0, 0, "enter", 1)
	_step_n(sim, 40)
	_check(unit2.in_tunnel, "second unit waiting in last mouth")
	sim.debug_remove(mouths[1].id)
	_check(not unit2.in_tunnel, "last mouth ejected everyone inside")
	_check(unit2.alive, "last-mouth ejection left the unit alive")


func _check_replay_and_lockstep() -> void:
	var sim = _dwarf_world()
	sim.recorder = ReplayLog.new(SEED, "skirmish")
	var mouths = _mouths(sim)
	if mouths.size() < 2:
		_check(false, "replay mouths")
		return
	var unit = _soldier_near(sim, mouths[0])
	sim.issue(0, SimCommand.Type.TUNNEL, [unit.id], mouths[0].id, 0, 0, "enter")
	_step_n(sim, 50)
	sim.issue(0, SimCommand.Type.TUNNEL, [mouths[1].id], mouths[1].id, 0, 0, "emerge")
	_step_n(sim, 12)
	var live_hash = sim.last_hash
	var log = sim.recorder
	var replay = SimWorld.new(DataLibrary.load_default(), SEED)
	replay.ai_enabled = false
	replay.faction_override[0] = "dwarf"
	replay.faction_override[1] = "orc"
	replay.setup(MAP)
	replay.players[0].gold = 5000
	replay.players[0].timber = 5000
	replay.players[0].stone = 5000
	# Replay worlds must rebuild the same debug mouths and unit, then play the log.
	var rm = _mouths(replay)
	var ru = _soldier_near(replay, rm[0])
	replay.install_replay(log)
	while replay.tick < sim.tick:
		replay.step()
	_check(ru != null and not replay.desync, "replay stayed in sync")
	_check(replay.last_hash == live_hash, "replay hash %s != %s" % [StateHash.hex(replay.last_hash), StateHash.hex(live_hash)])

	var a = _dwarf_world()
	var b = _dwarf_world()
	var am = _mouths(a)
	var bm = _mouths(b)
	var au = _soldier_near(a, am[0])
	var bu = _soldier_near(b, bm[0])
	a.issue(0, SimCommand.Type.TUNNEL, [au.id], am[1].id, 0, 0, "travel", 1)
	b.issue(0, SimCommand.Type.TUNNEL, [bu.id], bm[1].id, 0, 0, "travel", 1)
	var ok = true
	for _i in 140:
		a.step()
		b.step()
		if a.last_hash != b.last_hash:
			ok = false
			break
	_check(ok, "lockstep pair hashes matched")
	_check(not au.in_tunnel and not bu.in_tunnel, "lockstep travelers emerged")


func _check_input_path() -> void:
	var sim = _dwarf_world()
	var mouths = _mouths(sim)
	if mouths.size() < 2:
		_check(false, "input mouths")
		return
	var unit = _soldier_near(sim, mouths[0])
	var session = GameSession.new()
	session.sim = sim
	session.local_slot = 0
	session.selected = [unit.id]
	session.order_tunnel_enter(mouths[0].id)
	_step_n(sim, 40)
	_check(unit.in_tunnel, "UI enter path put the unit underground")
	session.selected = [mouths[1].id]
	session.order_tunnel_emerge()
	_step_n(sim, 8)
	_check(not unit.in_tunnel, "UI emerge path brought the unit out")
	session.selected = [unit.id]
	session.order_tunnel_travel(mouths[0].id)
	var rode = false
	for _i in 100:
		sim.step()
		if unit.in_tunnel:
			rode = true
			break
	_check(rode, "UI travel path entered the network")
	session.free()


func _block_bridge(sim: SimWorld) -> int:
	var n = 0
	for y in range(29, 33):
		for x in range(30, 32):
			if not sim.is_walkable(x, y):
				continue
			var tower = sim.debug_spawn_building(0, "dwarf_arcane_tower", x, y)
			if tower != null:
				n += 1
	return n


func _mouth_on_bank(sim: SimWorld, west: bool) -> SimEntity:
	var x0 = 20 if west else 36
	var x1 = 28 if west else 46
	for y in range(24, 40):
		for x in range(x0, x1):
			if sim.can_place(0, "dwarf_tunnel", x, y):
				return sim.debug_spawn_building(0, "dwarf_tunnel", x, y)
	var x2 = 6 if west else 36
	var x3 = 26 if west else 56
	for y in range(8, sim.map_h - 8):
		for x in range(x2, x3):
			if sim.can_place(0, "dwarf_tunnel", x, y):
				return sim.debug_spawn_building(0, "dwarf_tunnel", x, y)
	return null


func _check_group_route() -> void:
	var sim = _dwarf_world()
	var blocked = _block_bridge(sim)
	_check(blocked >= 4, "group route blocked the bridge (%d)" % blocked)
	var west = _mouth_on_bank(sim, true)
	var east = _mouth_on_bank(sim, false)
	_check(west != null and east != null, "spawned a mouth on each bank")
	if west == null or east == null:
		return
	# Fill the network first so the group has to queue at the entrance.
	var fillers: Array = []
	for y in range(west.tile_y - 3, west.tile_y + west.fh + 4):
		for x in range(west.tile_x - 3, west.tile_x + west.fw + 4):
			if fillers.size() >= SimConst.TUNNEL_CAPACITY:
				break
			if not sim.is_walkable(x, y):
				continue
			var filler = sim.debug_spawn(0, "dwarf_delver", x, y)
			if filler != null:
				fillers.append(filler.id)
		if fillers.size() >= SimConst.TUNNEL_CAPACITY:
			break
	_check(fillers.size() == SimConst.TUNNEL_CAPACITY, "spawned %d fillers" % fillers.size())
	sim.issue(0, SimCommand.Type.TUNNEL, fillers, west.id, 0, 0, "enter", 1)
	_step_n(sim, 120)
	_check(sim.tunnel_count(0) == SimConst.TUNNEL_CAPACITY, "network filled to capacity before the group move, got %d" % sim.tunnel_count(0))
	var ids: Array = []
	for y in range(west.tile_y - 6, west.tile_y + west.fh + 8):
		for x in range(west.tile_x - 7, west.tile_x + west.fw + 6):
			if ids.size() >= 20:
				break
			if not sim.is_walkable(x, y):
				continue
			var unit = sim.debug_spawn(0, "dwarf_ironshield", x, y)
			if unit != null:
				ids.append(unit.id)
		if ids.size() >= 20:
			break
	_check(ids.size() >= 20, "spawned %d soldiers west of the river" % ids.size())
	if ids.size() < 20:
		return
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 40, 30, "", 1)
	var saw_cap = false
	var saw_queue = false
	var arrived = 0
	for _i in 900:
		sim.step()
		var inside = sim.tunnel_count(0)
		if inside >= SimConst.TUNNEL_CAPACITY:
			saw_cap = true
		var waiting = 0
		for id in ids:
			var e = sim.entity_by_id(int(id))
			if e != null and e.alive and not e.in_tunnel and e.tunnel_enter_id != 0:
				waiting += 1
		if saw_cap and waiting > 0:
			saw_queue = true
		arrived = 0
		for id in ids:
			var e2 = sim.entity_by_id(int(id))
			if e2 != null and e2.alive and not e2.in_tunnel and e2.x / SimConst.FP >= 33:
				arrived += 1
		if arrived == ids.size():
			break
	_check(saw_cap, "tunnel network reached capacity 12")
	_check(saw_queue, "extra soldiers queued at the entrance")
	_check(arrived == 0, "queued group stayed west while the network was full, %d crossed" % arrived)
	sim.issue(0, SimCommand.Type.TUNNEL, [east.id], east.id, 0, 0, "emerge", 1)
	for _k in 900:
		sim.step()
		arrived = 0
		for id in ids:
			var e4 = sim.entity_by_id(int(id))
			if e4 != null and e4.alive and not e4.in_tunnel and e4.x / SimConst.FP >= 33:
				arrived += 1
		if arrived == ids.size():
			break
	_check(arrived == ids.size(), "group crossed through the tunnel, %d/%d on the east bank" % [arrived, ids.size()])
	for _j in 400:
		sim.step()
	var on_goal = 0
	for id in ids:
		var e3 = sim.entity_by_id(int(id))
		if e3 == null or not e3.alive or e3.in_tunnel:
			continue
		if e3.x / SimConst.FP >= 33 and maxi(absi(e3.x / SimConst.FP - e3.dest_tx), absi(e3.y / SimConst.FP - e3.dest_ty)) <= 2:
			on_goal += 1
		elif e3.x / SimConst.FP >= 33 and e3.order == SimEntity.Order.IDLE:
			on_goal += 1
	_check(on_goal >= 16, "most of the group reached its slots, got %d" % on_goal)


func _check_siege_fallback() -> void:
	var sim = _dwarf_world()
	_block_bridge(sim)
	var west = _mouth_on_bank(sim, true)
	var east = _mouth_on_bank(sim, false)
	_check(west != null and east != null, "siege mouths")
	if west == null or east == null:
		return
	var ram = sim.debug_spawn(0, "dwarf_iron_ram", 22, 30)
	_check(ram != null, "spawn iron ram west")
	if ram == null:
		return
	sim.issue(0, SimCommand.Type.MOVE, [ram.id], 0, 40, 30, "", 1)
	_step_n(sim, 240)
	_check(not ram.in_tunnel, "siege never entered the tunnel")
	_check(ram.tunnel_enter_id == 0, "siege was not routed into a mouth")
	_check(ram.x / SimConst.FP < 32, "siege stayed on the west bank")


func _check_gather_route() -> void:
	var sim = _dwarf_world()
	_block_bridge(sim)
	var west = _mouth_on_bank(sim, true)
	var east = _mouth_on_bank(sim, false)
	_check(west != null and east != null, "gather mouths")
	if west == null or east == null:
		return
	var mine = null
	for e in sim.entities:
		if e.alive and e.kind == SimEntity.Kind.RESOURCE and e.resource_type == SimConst.RES_GOLD and e.tile_x >= 40:
			mine = e
			break
	_check(mine != null, "east gold mine")
	if mine == null:
		return
	var worker = sim.debug_spawn(0, "dwarf_delver", 20, 30)
	_check(worker != null, "spawn delver west")
	if worker == null:
		return
	sim.issue(0, SimCommand.Type.GATHER, [worker.id], mine.id, 0, 0, "", 1)
	var crossed = false
	var gathered = false
	for _i in 700:
		sim.step()
		if worker.alive and not worker.in_tunnel and worker.x / SimConst.FP >= 33:
			crossed = true
		if worker.cargo > 0 or worker.order == SimEntity.Order.RETURN:
			gathered = true
			break
	_check(crossed, "worker crossed through the tunnel to gather")
	_check(gathered, "worker gathered the far mine")

	var blocked = _dwarf_world()
	_block_bridge(blocked)
	var lone = blocked.debug_spawn(0, "dwarf_delver", 20, 30)
	var far = null
	for e in blocked.entities:
		if e.alive and e.kind == SimEntity.Kind.RESOURCE and e.resource_type == SimConst.RES_GOLD and e.tile_x >= 40:
			far = e
			break
	if lone != null and far != null:
		var skips_before = blocked.path_skips
		blocked.issue(0, SimCommand.Type.GATHER, [lone.id], far.id, 0, 0, "", 1)
		_step_n(blocked, 80)
		_check(lone.x / SimConst.FP < 32, "worker without a tunnel stayed west")
		_check(blocked.path_skips > skips_before, "unreachable gather skipped A*")

