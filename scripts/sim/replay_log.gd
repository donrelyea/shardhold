class_name ReplayLog
extends RefCounted

var version: int = SimConst.REPLAY_VERSION
var seed: int = 0
var map_id: String = ""
var ticks: int = 0
var commands: Array = []
var checksums: Array = []


func _init(seed_value: int = 0, map_name: String = "") -> void:
	seed = seed_value
	map_id = map_name


func add_command(cmd: SimCommand) -> void:
	commands.append(cmd.to_dict())


func add_checksum(tick: int, hash_value: int) -> void:
	checksums.append({"tick": tick, "hash": hash_value & 0xFFFFFFFF})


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
	if int(data.get("version", 0)) != SimConst.REPLAY_VERSION:
		push_error("Replay version mismatch")
		return null
	var log = ReplayLog.new(int(data.get("seed", 0)), str(data.get("map", "")))
	log.ticks = int(data.get("ticks", 0))
	for row in data.get("commands", []):
		log.commands.append(row)
	for row in data.get("checksums", []):
		log.checksums.append({"tick": int(row["tick"]), "hash": int(row["hash"]) & 0xFFFFFFFF})
	return log
