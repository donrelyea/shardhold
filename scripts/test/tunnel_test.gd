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
