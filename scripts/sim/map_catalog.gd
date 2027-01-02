class_name MapCatalog
extends RefCounted

## Built-in maps plus painted maps saved under user://maps.
## Inbox files are copies a LAN host sent. They load for that match and stay
## out of the picker so the list is the maps you saved.

const RIVER := "res://data/map_skirmish.json"
const CROSSROADS := "res://data/map_crossroads.json"
const DARK_FOREST := "res://data/map_what_lurks_beyond_the_dark_forest.json"
const DARK_FOREST_LABEL := "What Lurks Beyond the Dark Forest"


static func fill(button: OptionButton, for_lan: bool) -> void:
	button.clear()
	var maps = list_maps(for_lan)
	for i in maps.size():
		button.add_item(str(maps[i]["label"]), i)
		button.set_item_metadata(i, str(maps[i]["path"]))


static func choice(button: OptionButton) -> Dictionary:
	if button == null or button.selected < 0:
		return {"label": "River skirmish", "path": RIVER}
	return {
		"label": button.get_item_text(button.selected),
		"path": str(button.get_item_metadata(button.selected)),
	}


static func list_maps(for_lan: bool) -> Array:
	var river_label = "River skirmish"
	var cross_label = "Crossroads" if for_lan else "Crossroads (4 starts, 1v1)"
	var maps: Array = [
		{"label": river_label, "path": RIVER},
		{"label": cross_label, "path": CROSSROADS},
		{"label": DARK_FOREST_LABEL, "path": DARK_FOREST},
	]
	var custom = _custom()
	custom.sort_custom(func(a, b):
		return str(a["label"]) < str(b["label"])
	)
	maps.append_array(custom)
	return maps


static func maps_dir() -> String:
	DirAccess.make_dir_recursive_absolute("user://maps")
	return ProjectSettings.globalize_path("user://maps")


static func save_path(map_id: String) -> String:
	DirAccess.make_dir_recursive_absolute("user://maps")
	return "user://maps/%s.json" % slug(map_id)


static func slug(map_id: String) -> String:
	var cleaned = map_id.strip_edges().to_lower()
	var out := ""
	for i in cleaned.length():
		var ch = cleaned[i]
		var ok = (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9")
		if ok:
			out += ch
		elif ch == " " or ch == "-" or ch == "_":
			if out != "" and not out.ends_with("_"):
				out += "_"
	if out == "":
		out = "untitled"
	if out.length() > 40:
		out = out.substr(0, 40)
	return out


static func body_for(path: String) -> String:
	if path.begins_with("res://"):
		return ""
	return FileAccess.get_file_as_string(path)


static func write_inbox(body: String) -> String:
	var parsed = JSON.parse_string(body)
	if typeof(parsed) != TYPE_DICTIONARY:
		return ""
	DirAccess.make_dir_recursive_absolute("user://maps")
	var id = slug(str(parsed.get("id", "custom")))
	var path = "user://maps/inbox_%s_%s_%s.json" % [id, str(absi(body.hash())), str(body.length())]
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(body)
	file.close()
	return path


static func path_for_id(map_id: String) -> String:
	var key = map_id.strip_edges().to_lower()
	if key.begins_with("map_"):
		key = key.substr(4)
	if key == "skirmish" or key == "river" or key == "river_skirmish":
		return RIVER
	if key == "crossroads":
		return CROSSROADS
	if key == "what_lurks_beyond_the_dark_forest" or key == "dark_forest":
		return DARK_FOREST
	if map_id.begins_with("res://") and FileAccess.file_exists(map_id):
		return map_id
	var custom = "user://maps/%s.json" % slug(map_id)
	if FileAccess.file_exists(custom):
		return custom
	for row in list_maps(true):
		var path = str(row["path"])
		var text = FileAccess.get_file_as_string(path)
		var parsed = JSON.parse_string(text)
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		if str(parsed.get("id", "")).to_lower() == map_id.to_lower():
			return path
		if path.get_file().get_basename().to_lower() == key:
			return path
	return ""


static func player_ids(path: String) -> Array:
	var text = FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var ids: Array = []
	for start in parsed.get("starts", []):
		if typeof(start) != TYPE_DICTIONARY:
			continue
		var pid = int(start.get("player", -1))
		if pid >= 0 and not ids.has(pid):
			ids.append(pid)
	ids.sort()
	return ids


static func has_players(path: String, count: int) -> bool:
	var ids = player_ids(path)
	for i in count:
		if not ids.has(i):
			return false
	return true


static func slot_warning(path: String, count: int) -> String:
	if has_players(path, count):
		return ""
	var ids = player_ids(path)
	if ids.is_empty():
		return "This map has no player starts."
	var shown := PackedStringArray()
	for pid in ids:
		shown.append(str(int(pid) + 1))
	return "This map has starts for player %s. A %d-player game needs a start for each player." % [", ".join(shown), count]


static func _custom() -> Array:
	var dir = DirAccess.open("user://maps")
	if dir == null:
		return []
	var out: Array = []
	dir.list_dir_begin()
	var name = dir.get_next()
	while name != "":
		if not dir.current_is_dir() and name.ends_with(".json") and not name.begins_with("inbox_") and not name.begins_with("."):
			var path = "user://maps/%s" % name
			var label = _label(path, name)
			if label != "":
				out.append({"label": label, "path": path})
		name = dir.get_next()
	dir.list_dir_end()
	return out


static func _label(path: String, filename: String) -> String:
	var text = FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return ""
	var id = str(parsed.get("id", "")).strip_edges()
	if id == "":
		id = filename.get_basename()
	return id
