class_name ReplaySetupTest
extends RefCounted

## Replay version 3 stores the match setup. Version 2 files still load.

const SEED := 12345
const MAP := "res://data/map_skirmish.json"
const DON_REPLAY := "/cursor/stores/bot/shardhold/slowdown-1fps.json"

var failures: Array = []


func run() -> int:
	failures = []
	print("Shardhold replay setup test")
	_check_v3_roundtrip()
	_check_v2_defaults()
	_check_don_replay()
	if failures.is_empty():
		print("REPLAY SETUP PASS")
		return 0
	for line in failures:
		print("REPLAY SETUP FAIL ", line)
	return 1


func check_file(args: PackedStringArray) -> int:
	failures = []
	var at = args.find("--replay-check")
	if at < 0 or at + 1 >= args.size():
		print("REPLAY CHECK FAIL missing path")
		return 1
	var path = str(args[at + 1])
	var factions: Array = []
	var fac_at = args.find("--factions")
	if fac_at >= 0 and fac_at + 1 < args.size():
		factions = ReplayLog.parse_factions_arg(str(args[fac_at + 1]))
	var result = _play_file(path, factions)
	print("replay factions=%s,%s ticks=%d hash=%s desync=%s" % [
		result.get("faction0", ""),
		result.get("faction1", ""),
		int(result.get("tick", 0)),
		StateHash.hex(int(result.get("hash", 0))),
		str(result.get("desync", true)),
	])
	if bool(result.get("ok", false)):
		print("REPLAY CHECK PASS")
		return 0
	print("REPLAY CHECK FAIL ", str(result.get("reason", "")))
	return 1


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)


func _check_v3_roundtrip() -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = true
	sim.ai_profile = "very_easy"
	sim.sandbox = true
	sim.faction_override[0] = "dwarf"
	sim.faction_override[1] = "elf"
	sim.recorder = ReplayLog.new(SEED, "skirmish")
	sim.setup(MAP)
	sim.set_ai_player(1, true)
	sim.players[0].omniscient = true
	sim.last_hash = sim.hash_state()
	sim.recorder.checksums.clear()
	sim.recorder.add_checksum(0, sim.last_hash)
	sim.note_replay_setup()
	_check(sim.players[0].faction == "dwarf" and sim.players[1].faction == "elf", "recorded dwarf vs elf")
	var worker = null
	for e in sim.entities:
		if e.alive and e.kind == SimEntity.Kind.UNIT and e.owner == 0 and e.role == "worker":
			worker = e
			break
	_check(worker != null, "dwarf worker spawned")
	if worker != null:
		sim.issue(0, SimCommand.Type.MOVE, [worker.id], 0, worker.x / SimConst.FP + 2, worker.y / SimConst.FP, "", 1)
	for _i in 240:
		sim.step()
	sim.recorder.ticks = sim.tick
	var path = "user://replays/setup_v3.json"
	_check(sim.recorder.save(path), "wrote v3 replay")
	var loaded = ReplayLog.load_file(path)
	_check(loaded != null and loaded.version == 3, "loaded version 3")
	if loaded == null:
		return
	_check(str(loaded.setup.get("factions", ["", ""])[0]) == "dwarf", "setup stored dwarf")
	_check(str(loaded.setup.get("ai_profile", "")) == "very_easy", "setup stored difficulty")
	_check(bool(loaded.setup.get("sandbox", false)), "setup stored sandbox")
	_check(int(loaded.setup.get("player_count", 0)) == 2, "setup stored player count")
	var replay = SimWorld.new(DataLibrary.load_default(), loaded.seed)
	var map_file = loaded.apply_before_setup(replay)
	replay.setup(map_file)
	loaded.apply_after_setup(replay)
	replay.last_hash = replay.hash_state()
	replay.ai_enabled = false
	replay.install_replay(loaded)
	_check(replay.players[0].faction == "dwarf" and replay.players[1].faction == "elf", "v3 replay rebuilt dwarf vs elf")
	_check(replay.sandbox, "v3 replay rebuilt sandbox")
	_check(replay.players[0].omniscient, "v3 replay rebuilt omniscient")
	while replay.tick < sim.tick and not replay.desync:
		replay.step()
	_check(not replay.desync, "v3 replay desync %s" % replay.desync_reason)
	_check(replay.last_hash == sim.last_hash, "v3 replay hash %s != %s" % [StateHash.hex(replay.last_hash), StateHash.hex(sim.last_hash)])


func _check_v2_defaults() -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.recorder = ReplayLog.new(SEED, "skirmish")
	sim.setup(MAP)
	for _i in 40:
		sim.step()
	sim.recorder.ticks = sim.tick
	var path = "user://replays/setup_v2.json"
	sim.recorder.version = 2
	sim.recorder.setup = {}
	_check(sim.recorder.save(path), "wrote v2 replay")
	var loaded = ReplayLog.load_file(path)
	_check(loaded != null and loaded.version == 2, "loaded version 2")
	if loaded == null:
		return
	var replay = SimWorld.new(DataLibrary.load_default(), loaded.seed)
	var map_file = loaded.apply_before_setup(replay)
	replay.setup(map_file)
	replay.ai_enabled = false
	replay.install_replay(loaded)
	_check(replay.players[0].faction == "human" and replay.players[1].faction == "orc", "v2 defaults human vs orc")
	while replay.tick < sim.tick and not replay.desync:
		replay.step()
	_check(not replay.desync, "v2 default replay desync %s" % replay.desync_reason)
	_check(replay.last_hash == sim.last_hash, "v2 default hash mismatch")

	var dwarf = SimWorld.new(DataLibrary.load_default(), SEED)
	dwarf.ai_enabled = false
	dwarf.faction_override[0] = "dwarf"
	dwarf.faction_override[1] = "elf"
	dwarf.recorder = ReplayLog.new(SEED, "skirmish")
	dwarf.setup(MAP)
	for _j in 40:
		dwarf.step()
	dwarf.recorder.ticks = dwarf.tick
	dwarf.recorder.version = 2
	dwarf.recorder.setup = {}
	var dwarf_path = "user://replays/setup_v2_dwarf.json"
	_check(dwarf.recorder.save(dwarf_path), "wrote v2 dwarf replay")
	var dwarf_log = ReplayLog.load_file(dwarf_path)
	var with_override = SimWorld.new(DataLibrary.load_default(), SEED)
	var dwarf_map = dwarf_log.apply_before_setup(with_override, ["dwarf", "elf"])
	with_override.setup(dwarf_map)
	with_override.ai_enabled = false
	with_override.install_replay(dwarf_log)
	_check(with_override.players[0].faction == "dwarf" and with_override.players[1].faction == "elf", "v2 --factions override")
	while with_override.tick < dwarf.tick and not with_override.desync:
		with_override.step()
	_check(not with_override.desync, "v2 override desync %s" % with_override.desync_reason)
	_check(with_override.last_hash == dwarf.last_hash, "v2 override hash mismatch")


func _check_don_replay() -> void:
	if not FileAccess.file_exists(DON_REPLAY):
		print("Don replay not on this machine; skip")
		return
	var result = _play_file(DON_REPLAY, ["dwarf", "elf"])
	_check(str(result.get("faction0", "")) == "dwarf" and str(result.get("faction1", "")) == "elf", "Don replay loaded as dwarf vs elf")
	_check(bool(result.get("ok", false)), "Don replay checksum %s" % str(result.get("reason", "")))
	print("Don replay hash=%s ticks=%d" % [StateHash.hex(int(result.get("hash", 0))), int(result.get("tick", 0))])


func _play_file(path: String, factions: Array) -> Dictionary:
	var log = ReplayLog.load_file(path)
	if log == null:
		return {"ok": false, "reason": "could not read"}
	var sim = SimWorld.new(DataLibrary.load_default(), log.seed)
	var map_file = log.apply_before_setup(sim, factions)
	sim.setup(map_file)
	log.apply_after_setup(sim)
	sim.last_hash = sim.hash_state()
	sim.ai_enabled = false
	sim.install_replay(log)
	var guard = 0
	var limit = maxi(log.ticks, 1)
	while sim.tick < limit and not sim.desync and guard < limit + 2:
		sim.step()
		guard += 1
	var faction0 = sim.players[0].faction if sim.players.size() > 0 else ""
	var faction1 = sim.players[1].faction if sim.players.size() > 1 else ""
	var ok = not sim.desync and sim.tick >= limit
	return {
		"ok": ok,
		"reason": sim.desync_reason if sim.desync else "",
		"hash": sim.last_hash,
		"tick": sim.tick,
		"faction0": faction0,
		"faction1": faction1,
		"desync": sim.desync,
	}
