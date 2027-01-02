class_name ReplayLog
extends RefCounted

var version: int = SimConst.REPLAY_VERSION
var seed: int = 0
var map_id: String = ""
var ticks: int = 0
var commands: Array = []
var checksums: Array = []
## Match setup written by replay version 3. Empty on version 2 files.
var setup: Dictionary = {}


func _init(seed_value: int = 0, map_name: String = "") -> void:
	seed = seed_value
	map_id = map_name


func add_command(cmd: SimCommand) -> void:
	commands.append(cmd.to_dict())


func add_checksum(tick: int, hash_value: int) -> void:
	checksums.append({"tick": tick, "hash": hash_value & 0xFFFFFFFF})


func capture_setup(sim: SimWorld) -> void:
	if sim == null:
		return
	var factions: Array = []
	var ai_players: Array = []
	var omniscient: Array = []
	for p in sim.players:
		factions.append(str(p.faction))
		ai_players.append(1 if p.is_ai else 0)
		omniscient.append(1 if p.omniscient else 0)
	var path = sim.map_path
	var body = ""
	if path != "":
		body = FileAccess.get_file_as_string(path)
	var painted = false
	if body != "":
		var parsed = JSON.parse_string(body)
		painted = typeof(parsed) == TYPE_DICTIONARY and str(parsed.get("format", "")) == "painted"
	var store_body = painted or path.begins_with("user://")
	setup = {
		"map_id": sim.map_id if sim.map_id != "" else map_id,
		"map_path": path,
		"map_hash": _text_hash(body) if body != "" else 0,
		"player_count": sim.players.size(),
		"open_starts": sim.open_starts,
		"factions": factions,
		"ai_players": ai_players,
		"ai_enabled": sim.ai_enabled,
		"ai_profile": sim.ai_profile,
		"sandbox": sim.sandbox,
		"ai_hold": sim.ai_hold,
		"omniscient": omniscient,
		"work_pace": sim.work_pace,
	}
	if store_body and body != "":
		setup["map_json"] = body
	if sim.map_id != "":
		map_id = sim.map_id
	seed = sim.seed


func save(path: String) -> bool:
	var base = path.get_base_dir()
	if base != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(base))
	var payload = {
		"version": version,
		"seed": seed,
		"map": map_id,
		"ticks": ticks,
		"commands": commands,
		"checksums": checksums,
	}
	if version >= 3 and not setup.is_empty():
		payload["setup"] = setup
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Could not write replay: " + path)
		return false
	file.store_string(JSON.stringify(payload, "  "))
	file.close()
	return true


static func load_file(path: String) -> ReplayLog:
	var text = FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Could not read replay: " + path)
		return null
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Replay is not an object: " + path)
		return null
	var ver = int(data.get("version", 0))
	if ver != 2 and ver != 3:
		push_error("Replay version mismatch")
		return null
	var log = ReplayLog.new(int(data.get("seed", 0)), str(data.get("map", "")))
	log.version = ver
	log.ticks = int(data.get("ticks", 0))
	for row in data.get("commands", []):
		log.commands.append(row)
	for row in data.get("checksums", []):
		log.checksums.append({"tick": int(row["tick"]), "hash": int(row["hash"]) & 0xFFFFFFFF})
	if ver >= 3 and typeof(data.get("setup", {})) == TYPE_DICTIONARY:
		log.setup = data.get("setup", {})
	return log


## Apply factions, map, and flags before SimWorld.setup().
## Version 2 files use Human vs Orc unless faction_override is already filled.
func apply_before_setup(sim: SimWorld, faction_override: Array = []) -> String:
	var path = resolve_map_path()
	if sim == null:
		return path
	sim.map_path = path
	if not faction_override.is_empty():
		for i in faction_override.size():
			sim.faction_override[i] = str(faction_override[i])
	elif version >= 3 and setup.has("factions"):
		var factions: Array = setup.get("factions", [])
		for i in factions.size():
			sim.faction_override[i] = str(factions[i])
	elif version < 3:
		if not sim.faction_override.has(0):
			sim.faction_override[0] = "human"
		if not sim.faction_override.has(1):
			sim.faction_override[1] = "orc"
	if version >= 3:
		sim.open_starts = int(setup.get("open_starts", 0))
		sim.sandbox = bool(setup.get("sandbox", false))
		sim.ai_profile = str(setup.get("ai_profile", sim.ai_profile))
		sim.work_pace = int(setup.get("work_pace", 1))
		sim.ai_hold = bool(setup.get("ai_hold", false))
	return path


## Restore flags that setup() does not write. Playback still turns the AI off
## because the recorded commands already include every AI order.
func apply_after_setup(sim: SimWorld) -> void:
	if sim == null or version < 3:
		return
	var omniscient: Array = setup.get("omniscient", [])
	for i in omniscient.size():
		if i < sim.players.size():
			sim.players[i].omniscient = int(omniscient[i]) != 0
	var ai_players: Array = setup.get("ai_players", [])
	for i in ai_players.size():
		if i < sim.players.size():
			sim.players[i].is_ai = int(ai_players[i]) != 0


func resolve_map_path() -> String:
	if version >= 3:
		var embedded = str(setup.get("map_json", ""))
		if embedded != "":
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://replays"))
			var embedded_path = "user://replays/_embedded_map.json"
			var file = FileAccess.open(embedded_path, FileAccess.WRITE)
			if file != null:
				file.store_string(embedded)
				file.close()
				return embedded_path
		var stored_path = str(setup.get("map_path", ""))
		if stored_path != "" and FileAccess.file_exists(stored_path):
			return stored_path
		var stored_id = str(setup.get("map_id", map_id))
		var found = MapCatalog.path_for_id(stored_id)
		if found != "":
			return found
	var from_id = MapCatalog.path_for_id(map_id)
	if from_id != "":
		return from_id
	return MapCatalog.RIVER


static func parse_factions_arg(text: String) -> Array:
	var out: Array = []
	if text.strip_edges() == "":
		return out
	var parts = text.split(",", false)
	for part in parts:
		var faction = str(part).strip_edges().to_lower()
		if faction != "":
			out.append(faction)
	return out


static func _text_hash(text: String) -> int:
	var h = StateHash.OFFSET
	h = StateHash.text(h, text)
	return h
