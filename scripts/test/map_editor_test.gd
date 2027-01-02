class_name MapEditorTest
extends RefCounted

## Save/load of a painted map, and a match on that map that stays deterministic.
## The shipped maps stay on the procedural painter.

const SEED := 12345
const TICKS := 500

var failures: Array = []


func run() -> int:
	failures = []
	print("Shardhold map editor test")
	_check_builtin_files()
	_check_procedural_still_paints()
	_check_round_trip()
	_check_painted_is_exact()
	_check_baked_copy_matches()
	_check_undo_fill_resize()
	_check_canvas_resize_rebuilds_texture()
	_check_validation()
	_check_bridge()
	_check_catalog_and_lan_body()
	var hash = _check_sim()
	var forest = _check_dark_forest()
	if failures.is_empty():
		print("MAP EDITOR PASS")
		print("painted_hash=%s" % hash)
		print("dark_forest_hash=%s" % forest)
		return 0
	for item in failures:
		print("FAIL ", item)
	print("MAP EDITOR FAIL %d" % failures.size())
	return 1


func _check_builtin_files() -> void:
	for path in ["res://data/map_skirmish.json", "res://data/map_crossroads.json"]:
		var text = FileAccess.get_file_as_string(path)
		_check(text.find("\"format\"") < 0, path + " stays a procedural map")
		var def = JSON.parse_string(text)
		_check(typeof(def) == TYPE_DICTIONARY, path + " parses")
		_check(not MapPaint.is_painted(def), path + " is not painted")


func _check_procedural_still_paints() -> void:
	for path in ["res://data/map_skirmish.json", "res://data/map_crossroads.json"]:
		var def = JSON.parse_string(FileAccess.get_file_as_string(path))
		var a: Dictionary = MapBuilder.build(def)
		var b: Dictionary = MapBuilder.build(def)
		_check(_bytes_equal(a["terrain"], b["terrain"]), path + " terrain is stable")
		_check(_bytes_equal(a["road"], b["road"]), path + " roads are stable")
		_check(_count(a["terrain"], SimConst.TILE_WATER) > 0, path + " still has water")
		_check(_count(a["terrain"], SimConst.TILE_TREE) > 0, path + " still has trees")
		_check(_count(a["road"], 1) > 0, path + " still generates roads")


func _check_round_trip() -> void:
	var doc := MapDocument.showcase()
	var text = doc.to_json()
	var loaded = MapDocument.from_text(text)
	_check(bool(loaded["ok"]), "showcase reloads: " + str(loaded["error"]))
	_check(not bool(loaded["baked"]), "showcase is painted, not a generated copy")
	var again: MapDocument = loaded["doc"]
	_check(again.id == "ford", "id round trip")
	_check(again.width == doc.width and again.height == doc.height, "size round trip")
	_check(again.timber_per_tree == doc.timber_per_tree, "timber round trip")
	_check(_bytes_equal(again.tiles, doc.tiles), "tiles round trip")
	_check(_bytes_equal(again.roads, doc.roads), "roads round trip")
	_check(_mines_equal(again.gold_mines, doc.gold_mines), "gold round trip")
	_check(_mines_equal(again.stone_mines, doc.stone_mines), "stone round trip")
	_check(again.starts.size() == doc.starts.size(), "start count")
	for i in doc.starts.size():
		_check(int(again.starts[i]["player"]) == int(doc.starts[i]["player"]), "start player")
		_check(int(again.starts[i]["hall_x"]) == int(doc.starts[i]["hall_x"]), "start x")
		_check(int(again.starts[i]["hall_y"]) == int(doc.starts[i]["hall_y"]), "start y")
		_check(bool(again.starts[i]["enabled"]) == bool(doc.starts[i]["enabled"]), "start enabled")


func _check_painted_is_exact() -> void:
	var doc := MapDocument.new()
	doc.blank(32, 32, "bare")
	doc.place_start(0, 4, 20, true)
	doc.place_start(1, 22, 6, true)
	doc.place_mine(false, 10, 16, 10000)
	doc.place_mine(false, 22, 12, 10000)
	doc.paint_rect(4, 4, 3, 2, SimConst.TILE_TREE)
	doc.paint_rect(24, 20, 3, 2, SimConst.TILE_TREE)
	doc.paint_rect(8, 8, 2, 2, SimConst.TILE_WATER)
	var built: Dictionary = MapBuilder.build(doc.to_dict())
	_check(_bytes_equal(built["terrain"], doc.tiles), "painted tiles are not reshaped")
	_check(_bytes_equal(built["road"], doc.roads), "painted roads are not rerouted")
	_check(_count(built["road"], 1) == 0, "a painted map does not invent roads")
	_check(_count(built["terrain"], SimConst.TILE_TREE) == 12, "tree tiles stay as painted")
	_check(_count(built["terrain"], SimConst.TILE_GOLD) == 8, "gold tiles come from the mines")


func _check_baked_copy_matches() -> void:
	var text = FileAccess.get_file_as_string("res://data/map_skirmish.json")
	var loaded = MapDocument.from_text(text)
	_check(bool(loaded["ok"]) and bool(loaded["baked"]), "river opens as a painted copy")
	var doc: MapDocument = loaded["doc"]
	_check(doc.id.ends_with("_copy"), "copy id does not replace the original")
	var built: Dictionary = MapBuilder.build(doc.to_dict())
	_check(_bytes_equal(built["terrain"], doc.tiles), "painted copy matches the generated river")
	_check(_bytes_equal(built["road"], doc.roads), "painted copy keeps the generated roads")
	var original = FileAccess.get_file_as_string("res://data/map_skirmish.json")
	_check(original == text, "opening a copy does not rewrite the shipped map")


func _check_undo_fill_resize() -> void:
	var doc := MapDocument.new()
	doc.blank(24, 24, "edit")
	doc.begin_stroke()
	doc.paint_brush(6, 6, 3, SimConst.TILE_WATER)
	doc.end_stroke()
	_check(doc.tile_at(6, 6) == SimConst.TILE_WATER, "brush paints the center")
	_check(doc.tile_at(5, 5) == SimConst.TILE_WATER, "brush 3 covers a neighbor")
	_check(doc.tile_at(3, 3) == SimConst.TILE_GRASS, "brush 3 stays local")
	_check(doc.undo(), "undo works")
	_check(doc.tile_at(6, 6) == SimConst.TILE_GRASS, "undo restores grass")
	_check(doc.redo(), "redo works")
	_check(doc.tile_at(6, 6) == SimConst.TILE_WATER, "redo restores water")
	doc.fill_at(6, 6, SimConst.TILE_ROCK)
	_check(doc.tile_at(6, 6) == SimConst.TILE_ROCK, "fill replaces the pool")
	_check(doc.tile_at(5, 7) == SimConst.TILE_ROCK, "fill covers the connected water")
	_check(doc.tile_at(0, 0) == SimConst.TILE_GRASS, "fill stops at a different tile")
	doc.paint_brush(2, 2, 1, SimConst.TILE_TREE)
	doc.resize_to(40, 30)
	_check(doc.width == 40 and doc.height == 30, "map grows")
	_check(doc.tile_at(2, 2) == SimConst.TILE_TREE, "growth keeps the old corner")
	doc.place_start(0, 34, 24, true)
	doc.resize_to(30, 24)
	var kept = false
	for start in doc.starts:
		if int(start["player"]) == 0:
			kept = true
	_check(not kept, "a start that no longer fits is dropped")


func _check_canvas_resize_rebuilds_texture() -> void:
	var editor := MapEditor.new()
	editor.doc.blank(48, 48, "resize_tex")
	var canvas := MapEditor.MapCanvas.new()
	canvas.editor = editor
	canvas._ensure_tex(editor.doc)
	_check(canvas.tex != null, "editor canvas builds a texture")
	_check(canvas.tex.get_width() == 48 and canvas.tex.get_height() == 48, "editor texture starts at 48")
	editor.doc.begin_stroke()
	editor.doc.resize_to(96, 96)
	editor.doc.end_stroke()
	editor.doc.paint_rect(10, 10, 4, 3, SimConst.TILE_WATER)
	editor.doc.paint_rect(20, 20, 3, 3, SimConst.TILE_TREE)
	editor.doc.place_mine(false, 30, 30, 8000)
	editor.doc.place_start(0, 4, 4, true)
	canvas._ensure_tex(editor.doc)
	_check(canvas.tex != null, "editor canvas rebuilds after a resize")
	_check(canvas.tex.get_width() == 96 and canvas.tex.get_height() == 96, "editor texture follows a 96x96 map")
	var img: Image = canvas.tex.get_image()
	_check(img != null, "resized editor texture can be read")
	if img != null:
		_check(img.get_pixel(10, 10).b > img.get_pixel(10, 10).g, "painted water is visible after resize")
		_check(img.get_pixel(20, 20).g < 0.35, "painted trees are visible after resize")
		_check(img.get_pixel(30, 30).r > 0.7, "placed gold is visible after resize")
	canvas.free()
	editor.free()


func _check_validation() -> void:
	var good := MapDocument.showcase()
	var problems = good.validate()
	if not problems.is_empty():
		_check(false, "showcase should be playable: " + "\n".join(problems))
	var walled := MapDocument.new()
	walled.blank(32, 32, "walled")
	walled.place_start(0, 12, 12, true)
	walled.place_start(1, 24, 24, true)
	for x in range(8, 20):
		walled.paint_rect(x, 8, 1, 1, SimConst.TILE_ROCK)
		walled.paint_rect(x, 19, 1, 1, SimConst.TILE_ROCK)
	for y in range(8, 20):
		walled.paint_rect(8, y, 1, 1, SimConst.TILE_ROCK)
		walled.paint_rect(19, y, 1, 1, SimConst.TILE_ROCK)
	walled.paint_rect(10, 10, 1, 1, SimConst.TILE_TREE)
	walled.place_mine(false, 2, 2, 8000)
	walled.place_mine(false, 26, 26, 8000)
	var bad = walled.validate()
	var text = "\n".join(bad)
	_check(text.find("Player 1 cannot reach a gold mine") >= 0, "walled start fails the gold check, got: " + text)
	_check(text.find("Player 2 cannot reach a gold mine") < 0, "the open start can still reach gold, got: " + text)


func _check_bridge() -> void:
	var doc := MapDocument.showcase()
	var path = "user://maps/editor_bridge.json"
	DirAccess.make_dir_recursive_absolute("user://maps")
	var file = FileAccess.open(path, FileAccess.WRITE)
	_check(file != null, "bridge file opens")
	if file == null:
		return
	file.store_string(doc.to_json())
	file.close()
	var sim := SimWorld.new(DataLibrary.load_default(), SEED)
	sim.setup(path)
	var view := WorldView.new()
	view.sim = sim
	var bridges = 0
	for y in sim.map_h:
		for x in sim.map_w:
			if view._is_bridge(x, y):
				bridges += 1
	_check(bridges > 0, "the game recognizes the painted bridge")
	_check(sim.players.size() >= 2, "both starts spawn")
	view.free()


func _check_catalog_and_lan_body() -> void:
	var doc := MapDocument.showcase()
	var body = doc.to_json()
	var inbox = MapCatalog.write_inbox(body)
	_check(inbox != "" and inbox.find("inbox_") >= 0, "lan copy is stored aside")
	_check(FileAccess.get_file_as_string(inbox) == body, "lan copy matches the host file")
	_check(MapCatalog.has_players(inbox, 2), "showcase seats two players")
	_check(not MapCatalog.has_players(inbox, 4), "showcase does not seat four")
	_check(MapCatalog.slot_warning(MapCatalog.RIVER, 2) == "", "river seats a skirmish")
	_check(MapCatalog.slot_warning(MapCatalog.RIVER, 4) != "", "river refuses a 4 player game")
	_check(MapCatalog.slot_warning(MapCatalog.CROSSROADS, 4) == "", "crossroads seats 4")
	var listed = false
	for entry in MapCatalog.list_maps(true):
		if str(entry["path"]).find("inbox_") >= 0:
			listed = true
	_check(not listed, "received lan copies stay out of the map list")
	var lan := LanSession.new()
	var packet := {"k": "start", "map": MapCatalog.RIVER}
	lan.map_body = ""
	lan._attach_body(packet)
	_check(not packet.has("body"), "built-in maps add no body field")
	lan.map_body = body
	lan._attach_body(packet)
	_check(str(packet.get("body", "")) == body, "a custom map rides along in the packet")


func _check_dark_forest() -> String:
	var path = MapCatalog.DARK_FOREST
	var text = FileAccess.get_file_as_string(path)
	_check(text != "", "dark forest file loads")
	var def = JSON.parse_string(text)
	_check(typeof(def) == TYPE_DICTIONARY and MapPaint.is_painted(def), "dark forest is a painted map")
	if typeof(def) != TYPE_DICTIONARY:
		return ""
	_check(str(def.get("id", "")) == "what_lurks_beyond_the_dark_forest", "dark forest id")
	var loaded = MapDocument.from_text(text)
	_check(bool(loaded["ok"]), "dark forest document: " + str(loaded["error"]))
	_check(not bool(loaded["baked"]), "dark forest is not rewritten as a generated copy")
	if not bool(loaded["ok"]):
		return ""
	var doc: MapDocument = loaded["doc"]
	var problems = doc.validate()
	if problems.is_empty():
		print("DARK FOREST map check: no problems")
	else:
		print("DARK FOREST map check:")
		for line in problems:
			print("  " + line)
	var listed_skirmish = false
	var listed_lan = false
	for entry in MapCatalog.list_maps(false):
		if str(entry["path"]) == path:
			listed_skirmish = true
			_check(str(entry["label"]) == MapCatalog.DARK_FOREST_LABEL, "skirmish label")
			_check(str(entry["path"]).begins_with("res://"), "skirmish path is built-in")
	for entry in MapCatalog.list_maps(true):
		if str(entry["path"]) == path:
			listed_lan = true
			_check(str(entry["label"]) == MapCatalog.DARK_FOREST_LABEL, "lan label")
	_check(listed_skirmish, "skirmish lists the dark forest")
	_check(listed_lan, "lan lists the dark forest")
	var maps = MapCatalog.list_maps(false)
	_check(maps.size() >= 3 and str(maps[2]["path"]) == path, "dark forest is a built-in, after the procedural maps")
	_check(MapCatalog.body_for(path) == "", "built-in dark forest has no lan body")
	_check(MapCatalog.slot_warning(path, 2) == "", "dark forest seats two players")
	_check(MapCatalog.slot_warning(path, 4) != "", "dark forest does not seat four")
	var lan := LanSession.new()
	var packet := {"k": "start", "map": path}
	lan.map_body = MapCatalog.body_for(path)
	lan._attach_body(packet)
	_check(str(packet.get("map", "")) == path and not packet.has("body"), "lan sends only the res:// path")
	var a = _play(path, true)
	var b = _play(path, true)
	_check(a.hash == b.hash and a.hash != 0, "dark forest runs diverged %s vs %s" % [StateHash.hex(a.hash), StateHash.hex(b.hash)])
	_check(a.players >= 2 and a.halls >= 2, "dark forest spawned both halls")
	var replay = _replay(a, path)
	_check(not replay.desync, "dark forest replay desync " + str(replay.reason))
	_check(replay.hash == a.hash, "dark forest replay %s != %s" % [StateHash.hex(replay.hash), StateHash.hex(a.hash)])
	_check(FileAccess.get_file_as_string(path) == text, "the built-in file was not rewritten")
	var sim := _make(path, false)
	var left = sim.town_hall(0)
	var right = sim.town_hall(1)
	if left != null and right != null:
		var start = sim._nearest_walkable(left.tile_x + left.fw + 1, left.tile_y + 1)
		var goal = sim._nearest_walkable(right.tile_x - 1, right.tile_y + 1)
		var across = sim.debug_path(start, goal)
		if across.is_empty():
			print("DARK FOREST path between halls: none")
		else:
			print("DARK FOREST path between halls: %d tiles" % across.size())
	return StateHash.hex(a.hash)


func _check_sim() -> String:
	var doc := MapDocument.showcase()
	var path = "user://maps/editor_sim.json"
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		failures.append("could not write sim map")
		return ""
	file.store_string(doc.to_json())
	file.close()
	var a = _play(path, true)
	var b = _play(path, true)
	_check(a.hash == b.hash and a.hash != 0, "painted runs diverged %s vs %s" % [StateHash.hex(a.hash), StateHash.hex(b.hash)])
	_check(a.players >= 2 and a.halls >= 2, "painted map spawned both halls")
	var replay = _replay(a, path)
	_check(not replay.desync, "painted replay desync " + str(replay.reason))
	_check(replay.hash == a.hash, "painted replay %s != %s" % [StateHash.hex(replay.hash), StateHash.hex(a.hash)])
	return StateHash.hex(a.hash)


func _play(path: String, record: bool) -> Dictionary:
	var sim := _make(path, record)
	var halls = _halls(sim)
	var players = sim.players.size()
	while sim.tick < TICKS:
		sim.step()
	if sim.recorder != null:
		sim.recorder.ticks = sim.tick
	return {"hash": sim.last_hash, "log": sim.recorder, "ticks": sim.tick, "halls": halls, "players": players}


func _replay(bundle: Dictionary, path: String) -> Dictionary:
	var log: ReplayLog = bundle.log
	log.ticks = int(bundle.ticks)
	var stored = "user://replays/editor_painted.json"
	if not log.save(stored):
		return {"hash": 0, "desync": true, "reason": "write"}
	var loaded = ReplayLog.load_file(stored)
	var sim := SimWorld.new(DataLibrary.load_default(), loaded.seed)
	var map_file = loaded.apply_before_setup(sim)
	if map_file == "" or not FileAccess.file_exists(map_file):
		map_file = path
	sim.setup(map_file)
	loaded.apply_after_setup(sim)
	sim.last_hash = sim.hash_state()
	sim.ai_enabled = false
	sim.install_replay(loaded)
	while sim.tick < int(bundle.ticks) and not sim.desync:
		sim.step()
	return {"hash": sim.last_hash, "desync": sim.desync, "reason": sim.desync_reason}


func _make(path: String, record: bool) -> SimWorld:
	var sim := SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = true
	sim.ai_profile = "easy"
	if record:
		sim.recorder = ReplayLog.new(SEED, "editor_sim")
	sim.setup(path)
	for i in sim.players.size():
		sim.set_ai_player(i, true)
	return sim


func _halls(sim: SimWorld) -> int:
	var n = 0
	for e in sim.entities:
		if e.alive and e.kind == SimEntity.Kind.BUILDING:
			n += 1
	return n


func _count(bytes: PackedByteArray, value: int) -> int:
	var n = 0
	for item in bytes:
		if int(item) == value:
			n += 1
	return n


func _bytes_equal(a: PackedByteArray, b: PackedByteArray) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i] != b[i]:
			return false
	return true


func _mines_equal(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		for key in ["x", "y", "w", "h", "amount"]:
			if int(a[i][key]) != int(b[i][key]):
				return false
	return true


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
