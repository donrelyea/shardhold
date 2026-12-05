class_name DeterminismTest
extends RefCounted

const SEED := 12345
const TICKS := 2000
const MAP := "res://data/map_skirmish.json"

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
	if not failures.is_empty():
		_report(0)
		return 1
	var started = Time.get_ticks_msec()
	print("Match A (%d ticks)..." % TICKS)
	var a = _play(true)
	print("Match B (%d ticks)..." % TICKS)
	var b = _play(true)
	_check(a.h0 == b.h0, "initial state diverged before the first command")
	_check(a.hash == b.hash, "two live runs diverged: %s vs %s" % [StateHash.hex(a.hash), StateHash.hex(b.hash)])
	_check(a.commands_hash == b.commands_hash, "command streams diverged (%d vs %d commands)" % [a.command_count, b.command_count])
	_check_match_activity(a.sim)
	print("Replaying recorded command stream...")
	var replay = _replay(a)
	_check(replay.h0 == a.h0, "replay initial hash differs from the recording")
	_check(not replay.desync, "replay checksum mismatch: " + replay.reason)
	_check(replay.hash == a.hash, "replay final hash %s != live %s" % [StateHash.hex(replay.hash), StateHash.hex(a.hash)])
	var elapsed = Time.get_ticks_msec() - started
	_report(elapsed)
	if failures.is_empty():
		print("DETERMINISM PASS")
		print("seed=%d" % SEED)
		print("ticks=%d" % TICKS)
		print("hash=%s" % StateHash.hex(a.hash))
		print("checksums=%d" % a.log.checksums.size())
		print("commands=%d" % a.command_count)
		print("replay=%s" % replay.path)
		print("ms=%d" % elapsed)
		_print_summary(a.sim)
		return 0
	return 1


func smoke() -> int:
	failures = []
	print("Shardhold smoke (AI only, two runs)")
	var h1 = _smoke_once()
	var h2 = _smoke_once()
	_check(h1 == h2, "smoke runs diverged")
	_check(h1 != 0, "smoke hash was zero")
	if failures.is_empty():
		print("SMOKE PASS hash=%s" % StateHash.hex(h1))
		return 0
	_report(0)
	return 1


func _smoke_once() -> int:
	var sim = _make(true, false)
	var guard = 0
	while sim.tick < 600 and guard < 600:
		sim.step()
		guard += 1
	return sim.last_hash


func _play(record: bool) -> Dictionary:
	var sim = _make(true, record)
	var scenario = ScenarioDriver.new()
	var h0 = sim.last_hash
	while sim.tick < TICKS:
		scenario.before(sim)
		sim.step()
		if sim.tick % 500 == 0:
			print("  tick %d hash %s" % [sim.tick, StateHash.hex(sim.last_hash)])
	var ch = 0
	var cc = 0
	if sim.recorder != null:
		sim.recorder.ticks = sim.tick
		ch = _commands_hash(sim.recorder)
		cc = sim.recorder.commands.size()
	return {
		"sim": sim,
		"hash": sim.last_hash,
		"h0": h0,
		"log": sim.recorder,
		"commands_hash": ch,
		"command_count": cc,
	}


func _replay(bundle: Dictionary) -> Dictionary:
	var path = "user://replays/determinism.json"
	var log: ReplayLog = bundle.log
	log.ticks = bundle.sim.tick
	if not log.save(path):
		failures.append("could not write " + path)
		return {"hash": 0, "h0": 0, "desync": true, "reason": "write failed", "path": path}
	var loaded = ReplayLog.load_file(path)
	if loaded == null:
		failures.append("could not read replay")
		return {"hash": 0, "h0": 0, "desync": true, "reason": "read failed", "path": path}
	var sim = _make(false, false)
	var h0 = sim.last_hash
	sim.install_replay(loaded)
	while sim.tick < TICKS and not sim.desync:
		sim.step()
	return {
		"hash": sim.last_hash,
		"h0": h0,
		"desync": sim.desync,
		"reason": sim.desync_reason,
		"path": ProjectSettings.globalize_path(path),
	}


func _make(with_ai: bool, record: bool) -> SimWorld:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = with_ai
	if record:
		sim.recorder = ReplayLog.new(SEED, "skirmish")
	sim.setup(MAP)
	return sim


func _check_math() -> void:
	_check(7 / 2 == 3, "integer division 7/2 must be 3")
	_check(MathU.isqrt(0) == 0, "isqrt(0)")
	_check(MathU.isqrt(1) == 1, "isqrt(1)")
	_check(MathU.isqrt(10) == 3, "isqrt(10)")
	_check(MathU.isqrt(1024 * 1024) == 1024, "isqrt(1024^2)")
	_check(MathU.formation_offset(0) == Vector2i.ZERO, "formation origin")
	_check(MathU.octile(0, 0, 3, 1) == 34, "octile 3,1 -> 14+20")


func _check_rules() -> void:
	var lib = DataLibrary.load_default()
	var dmg = lib.compute_damage(8, "melee", "medium", 2)
	_check(dmg == 6, "damage 8 * 100 * 10 / (100 * 12) expected 6, got %d" % dmg)
	_check(lib.keep_gold(100, 0) == 100, "upkeep at 0")
	_check(lib.keep_gold(100, 60) == 100, "upkeep at 60")
	_check(lib.keep_gold(100, 61) == 70, "upkeep at 61")
	_check(lib.keep_gold(100, 100) == 70, "upkeep at 100")
	_check(lib.keep_gold(100, 101) == 40, "upkeep at 101")
	_check(lib.keep_gold(100, 160) == 40, "upkeep at 160")
	_check(lib.keep_gold(1, 101) == 0, "upkeep truncates")
	_check(lib.supply_cap == 160, "supply cap")
	var stone = lib.resource(SimConst.RES_STONE)
	_check(stone != null and stone.stub, "stone is stubbed in data")
	_check(lib.upkeep_label(10) == "Untaxed", "untaxed label")
	_check(lib.upkeep_label(80).begins_with("Levy"), "levy label")
	_check(lib.upkeep_label(140).begins_with("Tithe"), "tithe label")


func _check_grid_path() -> void:
	var walk = PackedByteArray()
	walk.resize(25)
	walk.fill(0)
	walk[2 + 2 * 5] = 1
	var pf = Pathfinder.new()
	var p1 = pf.find(walk, 5, 5, Vector2i(0, 2), Vector2i(4, 2))
	var p2 = pf.find(walk, 5, 5, Vector2i(0, 2), Vector2i(4, 2))
	_check(not p1.is_empty(), "path around a blocked tile")
	_check(p1.size() == p2.size(), "path length unstable")
	var same = p1.size() == p2.size()
	if same:
		for i in p1.size():
			if p1[i] != p2[i]:
				same = false
	_check(same, "repeated A* diverged")
	if not p1.is_empty():
		_check(p1[p1.size() - 1] == Vector2i(4, 2), "path did not end on the goal")


func _check_map_path() -> void:
	var sim = _make(false, false)
	var left = sim.town_hall(0)
	var right = sim.town_hall(1)
	if left == null or right == null:
		_check(false, "both town halls should exist")
		return
	var start = Vector2i(left.tile_x + left.fw + 1, left.tile_y + 1)
	var goal = Vector2i(right.tile_x - 1, right.tile_y + 1)
	if not sim.is_walkable(start.x, start.y):
		start = sim._nearest_walkable(start.x, start.y)
	if not sim.is_walkable(goal.x, goal.y):
		goal = sim._nearest_walkable(goal.x, goal.y)
	var path: Array = sim.debug_path(start, goal)
	if path.is_empty():
		print(sim.debug_ascii(0, 0, sim.map_w, sim.map_h))
		_check(false, "no path from human hall to orc hall")
	else:
		_check(true, "")


func _check_combat() -> void:
	var sim = _make(false, false)
	var spot = _open_pair(sim)
	if spot.x < 0:
		_check(false, "no open tile pair for combat")
		return
	var foot = sim.debug_spawn(0, "human_footman", spot.x, spot.y)
	var grunt = sim.debug_spawn(1, "orc_grunt", spot.x + 1, spot.y)
	var to_grunt = sim.lib.compute_damage(foot.damage, foot.attack_type, grunt.armor_type, grunt.armor)
	var to_foot = sim.lib.compute_damage(grunt.damage, grunt.attack_type, foot.armor_type, foot.armor)
	var foot_max: int = int(foot.hp)
	var grunt_max: int = int(grunt.hp)
	sim.issue(0, SimCommand.Type.ATTACK, [foot.id], grunt.id, 0, 0, "", 1)
	sim.step()
	_check(grunt.hp == grunt_max - to_grunt, "grunt hp %d, expected %d" % [grunt.hp, grunt_max - to_grunt])
	_check(foot.hp == foot_max - to_foot, "footman hp %d, expected %d (grunt should answer)" % [foot.hp, foot_max - to_foot])
	_check(sim.damage_events >= 2, "expected both units to swing, events=%d" % sim.damage_events)


func _check_supply_cap() -> void:
	var sim = _make(false, false)
	var guard = 0
	var x = 4
	var y = 4
	while sim.supply_of(0) < sim.lib.supply_cap and guard < 500:
		while not sim.is_walkable(x, y) and y < sim.map_h - 2:
			x += 1
			if x >= sim.map_w - 2:
				x = 4
				y += 1
		if y >= sim.map_h - 2:
			break
		sim.debug_spawn(0, "human_worker", x, y)
		x += 2
		guard += 1
	_check(sim.supply_of(0) == sim.lib.supply_cap, "filled supply to %d" % sim.supply_of(0))
	var hall = sim.town_hall(0)
	var gold_before: int = sim.players[0].gold
	sim.issue(0, SimCommand.Type.TRAIN, [hall.id], 0, 0, 0, "human_worker", 1)
	sim.step()
	_check(sim.players[0].gold == gold_before, "rejected train should not spend gold")
	_check(sim.queue_len(hall.id) == 0, "rejected train should not enter the queue")
	var victim: int = sim.entities[sim.entities.size() - 1].id
	sim.debug_remove(victim)
	_check(sim.supply_of(0) == sim.lib.supply_cap - 1, "supply after removal is %d" % sim.supply_of(0))
	var cost: int = sim.lib.unit("human_worker").gold
	var before: int = sim.players[0].gold
	sim.issue(0, SimCommand.Type.TRAIN, [hall.id], 0, 0, 0, "human_worker", 1)
	sim.step()
	_check(sim.queue_len(hall.id) == 1, "train under the cap should queue")
	_check(sim.players[0].gold == before - cost, "train should spend %d gold" % cost)


func _check_match_activity(sim) -> void:
	var human = sim.players[0]
	var orc = sim.players[1]
	_check(human.gold_deposited > 0, "humans gathered no gold")
	_check(orc.gold_deposited > 0, "orcs gathered no gold")
	_check(human.timber_deposited > 0 or orc.timber_deposited > 0, "nobody gathered timber")
	_check(sim.count_buildings_role(0, "barracks") >= 1, "human barracks missing")
	_check(sim.count_buildings_role(1, "barracks") >= 1, "orc barracks missing")
	_check(human.units_trained + orc.units_trained >= 2, "expected trained units, got %d" % (human.units_trained + orc.units_trained))
	_check(sim.damage_events > 0, "armies never traded damage")


func _open_pair(sim) -> Vector2i:
	for y in range(24, 44):
		for x in range(16, 28):
			if sim.is_walkable(x, y) and sim.is_walkable(x + 1, y):
				if sim._unit_on_tile(x, y) == 0 and sim._unit_on_tile(x + 1, y) == 0:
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
		for id in c["entities"]:
			h = StateHash.mix(h, int(id))
	return h


func _print_summary(sim) -> void:
	for p in sim.players:
		print("player %d %s gold=%d timber=%d stone=%d supply=%d deposited_gold=%d deposited_timber=%d trained=%d defeated=%s" % [
			p.id, p.faction, p.gold, p.timber, p.stone, p.supply,
			p.gold_deposited, p.timber_deposited, p.units_trained, str(p.defeated)
		])
	print("entities=%d damage_events=%d" % [sim.entities.size(), sim.damage_events])


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failures.append(msg)
		printerr("FAIL: " + msg)


func _report(elapsed: int) -> void:
	if failures.is_empty():
		return
	printerr("DETERMINISM FAIL (%d)" % failures.size())
	for msg in failures:
		printerr(" - " + msg)
	printerr("elapsed_ms=%d" % elapsed)
