class_name HudTest
extends Node

## Every unit and building resolves a painted portrait or icon, or a clean fallback.
## The console also keeps fixed bay widths while a long training queue fills
## the selection tray, for every playable race.


class HudSession extends RefCounted:
	var sim: SimWorld
	var local_slot: int = 0
	var selected: Array = []
	var hide_chrome: bool = false
	var lan = null
	var playing_replay: bool = false
	var replay_done: bool = false
	var paused: bool = false
	var status_text: String = ""
	var status_until: float = 0.0
	var arming: String = ""
	var tutorial = null
	var tutorial_saved: bool = false
	var forced_tip: String = ""
	var force_tree: bool = false
	var camera = null


const RACES := ["human", "orc", "elf", "dwarf", "goblin"]
const VIEW := Vector2i(1280, 720)
const VIEW_WIDE := Vector2i(1920, 1080)


func _ready() -> void:
	var code = await run()
	get_tree().quit(code)


func run() -> int:
	var art = HudArt.get_shared()
	var lib = SpriteLib.get_shared()
	var failed = false
	var units = _read_array("res://data/units.json")
	var buildings = _read_array("res://data/buildings.json")
	if units.is_empty() or buildings.is_empty():
		print("HUD FAIL data")
		return 1
	for row in units:
		var uid = str(row.get("id", ""))
		if uid == "":
			print("HUD FAIL unit missing id")
			failed = true
			continue
		var painted = art.portrait_texture(uid)
		if painted != null:
			continue
		var spec = lib.unit_spec(uid)
		if spec.is_empty():
			print("HUD FAIL unit %s has no portrait and no sprite fallback" % uid)
			failed = true
		else:
			print("HUD fallback portrait %s" % uid)
	for row in buildings:
		var bid = str(row.get("id", ""))
		if bid == "":
			print("HUD FAIL building missing id")
			failed = true
			continue
		var icon = art.icon_texture(bid)
		if icon != null:
			continue
		# Missing command icon: the button stays text-only.
		print("HUD fallback icon %s" % bid)
		var spec_b = lib.building_spec(bid)
		if spec_b.is_empty():
			print("HUD FAIL building %s has no icon and no sprite fallback" % bid)
			failed = true
	for panel_name in art.doc.get("panels", {}).keys():
		if art.panel_texture(str(panel_name), true) == null:
			print("HUD FAIL panel %s" % panel_name)
			failed = true
	for res_id in ["res_gold", "res_timber", "res_stone", "res_supply"]:
		if art.icon_texture(res_id) == null:
			print("HUD FAIL resource %s" % res_id)
			failed = true
	for cmd in ["cmd_stop", "cmd_attack_move"]:
		if art.icon_texture(cmd) == null:
			print("HUD FAIL command %s" % cmd)
			failed = true
	if failed:
		print("HUD FAIL")
		return 1
	var layout_fail = await _check_queue_layout()
	if layout_fail:
		print("HUD FAIL")
		return 1
	var label_fail = await _check_command_labels()
	if label_fail:
		print("HUD FAIL")
		return 1
	var name_fail = await _check_building_names()
	if name_fail:
		print("HUD FAIL")
		return 1
	print("HUD PASS")
	return 0


func _check_queue_layout() -> bool:
	DisplayServer.window_set_size(VIEW)
	var hud = Hud.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	await get_tree().process_frame
	await get_tree().process_frame
	var failed = false
	for faction in RACES:
		if await _check_race_queue(hud, str(faction)):
			failed = true
	hud.queue_free()
	return failed


func _check_race_queue(hud: Hud, faction: String) -> bool:
	var sim = SimWorld.new(DataLibrary.load_default(), 12345)
	sim.ai_enabled = false
	sim.faction_override[0] = faction
	sim.faction_override[1] = "orc" if faction != "orc" else "human"
	sim.setup("res://data/map_skirmish.json")
	if sim.players.is_empty() or sim.players[0].faction != faction:
		print("HUD FAIL faction setup ", faction)
		return true
	sim.players[0].gold = 20000
	sim.players[0].timber = 20000
	sim.players[0].stone = 20000
	_raise_tier(sim, faction)
	_add_supply(sim, faction)
	var session = HudSession.new()
	session.sim = sim
	session.local_slot = 0
	var longest = _longest_unit(sim, faction)
	if not await _check_all_train_buttons(hud, session, sim, faction):
		return true
	var trainer = _trainer_for(sim, faction, longest)
	if trainer == null or longest == "":
		print("HUD FAIL no trainer for %s %s" % [faction, longest])
		return true
	session.selected = [trainer.id]
	hud.sync(session)
	await get_tree().process_frame
	await get_tree().process_frame
	var before_buttons = hud.command_button_rects()
	var before_console = hud.console_rects()
	if before_buttons.is_empty():
		print("HUD FAIL %s has no command buttons" % faction)
		return true
	if not _has_train_button(hud, longest):
		print("HUD FAIL %s missing train button for %s" % [faction, longest])
		return true
	var queued = 0
	for _i in 5:
		if sim.train_block_reason(trainer.id, longest) != "":
			break
		sim.issue(0, SimCommand.Type.TRAIN, [trainer.id], 0, 0, 0, longest, 1)
		queued += 1
		sim.step()
	if queued < 3:
		print("HUD FAIL %s queued only %d of %s (%s)" % [faction, queued, longest, sim.train_block_reason(trainer.id, longest)])
		return true
	# Keep the building selected while the queue text grows.
	session.selected = [trainer.id]
	hud.sync(session)
	await get_tree().process_frame
	await get_tree().process_frame
	var after_buttons = hud.command_button_rects()
	var after_console = hud.console_rects()
	var moved = _rects_moved(before_buttons, after_buttons) or _console_moved(before_console, after_console)
	var tray_text = hud.stats_label.text
	print("HUD QUEUE %s %s queued=%d tray='%s'" % [faction, longest, trainer.queue.size(), tray_text])
	if moved:
		print("HUD FAIL %s command card moved after queue" % faction)
		_print_rects("before", before_buttons, before_console)
		_print_rects("after", after_buttons, after_console)
		return true
	if hud.stats_label.autowrap_mode == TextServer.AUTOWRAP_OFF:
		print("HUD FAIL %s tray stats do not wrap" % faction)
		return true
	# A long unit name on the portrait must not shove Stop sideways either.
	var soldier = sim.debug_spawn(0, longest, trainer.tile_x + 4, trainer.tile_y + 4)
	if soldier != null:
		session.selected = [soldier.id]
		hud.sync(session)
		await get_tree().process_frame
		await get_tree().process_frame
		var stop_before = _button_rect(hud, "stop")
		var card_before = hud.console_rects()
		soldier.hp = 1
		hud.sync(session)
		await get_tree().process_frame
		var stop_after = _button_rect(hud, "stop")
		if stop_before.size.x > 0.0 and stop_after.position.distance_to(stop_before.position) > 0.5:
			print("HUD FAIL %s Stop moved after long name" % faction)
			return true
		if _console_moved(card_before, hud.console_rects()):
			print("HUD FAIL %s console moved on unit select" % faction)
			return true
	return false


func _check_all_train_buttons(hud: Hud, session: HudSession, sim: SimWorld, faction: String) -> bool:
	var checked = 0
	for bid in sim.lib.buildings.keys():
		var b = sim.lib.building(str(bid))
		if b == null or b.faction != faction or b.trains.is_empty():
			continue
		var spot = _open_build_tile(sim, b.fw, b.fh)
		if spot.x < 0:
			print("HUD FAIL %s no tile for %s" % [faction, b.id])
			return false
		var built = sim.debug_spawn_building(0, b.id, spot.x, spot.y)
		if built == null:
			print("HUD FAIL %s could not spawn %s" % [faction, b.id])
			return false
		session.selected = [built.id]
		hud.sync(session)
		await get_tree().process_frame
		for unit_id in b.trains:
			if not _has_train_button(hud, str(unit_id)):
				print("HUD FAIL %s missing train button %s on %s" % [faction, unit_id, b.id])
				return false
			checked += 1
		var before = hud.command_button_rects()
		var console_before = hud.console_rects()
		hud.stats_label.text = "Training %s  99.9s  +4 queued  extra status that used to shove the card" % _longest_unit(sim, faction)
		await get_tree().process_frame
		await get_tree().process_frame
		if _rects_moved(before, hud.command_button_rects()) or _console_moved(console_before, hud.console_rects()):
			print("HUD FAIL %s buttons moved after forced long tray text on %s" % [faction, b.id])
			return false
	print("HUD TRAINS %s buttons=%d" % [faction, checked])
	return checked > 0


func _raise_tier(sim: SimWorld, faction: String) -> void:
	var fac = sim.lib.faction(faction)
	if fac == null:
		return
	var keep_id = str(fac.buildings_by_role.get("keep", ""))
	if keep_id == "":
		keep_id = str(fac.buildings_by_role.get("citadel", ""))
	if keep_id == "":
		return
	var spot = _open_build_tile(sim, 3, 3)
	if spot.x >= 0:
		sim.debug_spawn_building(0, keep_id, spot.x, spot.y)


func _add_supply(sim: SimWorld, faction: String) -> void:
	var fac = sim.lib.faction(faction)
	if fac == null:
		return
	var farm_id = str(fac.buildings_by_role.get("farm", ""))
	if farm_id == "":
		return
	for _i in 8:
		var spot = _open_build_tile(sim, 3, 3)
		if spot.x < 0:
			return
		sim.debug_spawn_building(0, farm_id, spot.x, spot.y)


func _longest_unit(sim: SimWorld, faction: String) -> String:
	var best = ""
	var best_n = -1
	for uid in sim.lib.units.keys():
		var u = sim.lib.unit(str(uid))
		if u == null or u.faction != faction:
			continue
		var n = u.display_name.length()
		if n > best_n or (n == best_n and u.display_name < best):
			best_n = n
			best = u.id
	return best


func _trainer_for(sim: SimWorld, faction: String, unit_id: String):
	var u = sim.lib.unit(unit_id)
	if u == null:
		return null
	for bid in sim.lib.buildings.keys():
		var b = sim.lib.building(str(bid))
		if b == null or b.faction != faction:
			continue
		if not b.trains.has(unit_id):
			continue
		var spot = _open_build_tile(sim, b.fw, b.fh)
		if spot.x < 0:
			continue
		var built = sim.debug_spawn_building(0, b.id, spot.x, spot.y)
		if built != null:
			return built
	return null


func _open_build_tile(sim: SimWorld, fw: int, fh: int) -> Vector2i:
	for y in range(6, sim.map_h - fh - 6):
		for x in range(6, sim.map_w - fw - 6):
			var ok = true
			for yy in fh:
				if not ok:
					break
				for xx in fw:
					if not sim.is_walkable(x + xx, y + yy):
						ok = false
						break
			if ok:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _has_train_button(hud: Hud, unit_id: String) -> bool:
	for entry in hud._buttons:
		var spec = entry["spec"]
		if str(spec.get("kind", "")) == "train" and str(spec.get("id", "")) == unit_id:
			return true
	return false


func _button_rect(hud: Hud, kind: String) -> Rect2:
	for entry in hud._buttons:
		if str(entry["spec"].get("kind", "")) == kind:
			var btn: Button = entry["button"]
			if is_instance_valid(btn):
				return btn.get_global_rect()
	return Rect2()


func _rects_moved(before: Array, after: Array) -> bool:
	if before.size() != after.size():
		return true
	for i in before.size():
		var a: Rect2 = before[i]
		var b: Rect2 = after[i]
		if a.position.distance_to(b.position) > 0.5 or absf(a.size.x - b.size.x) > 0.5:
			return true
	return false


func _console_moved(before: Dictionary, after: Dictionary) -> bool:
	for key in ["minimap", "tray", "card"]:
		if not before.has(key) or not after.has(key):
			return true
		var a: Rect2 = before[key]
		var b: Rect2 = after[key]
		if a.position.distance_to(b.position) > 0.5 or absf(a.size.x - b.size.x) > 0.5:
			return true
	return false


func _print_rects(tag: String, buttons: Array, console: Dictionary) -> void:
	print("  ", tag, " console ", console)
	for i in buttons.size():
		print("  ", tag, " btn ", i, " ", buttons[i])


func _check_command_labels() -> bool:
	var failed = false
	for view in [VIEW, VIEW_WIDE]:
		DisplayServer.window_set_size(view)
		var hud = Hud.new()
		hud.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(hud)
		await get_tree().process_frame
		await get_tree().process_frame
		for faction in RACES:
			if await _check_race_labels(hud, str(faction), view):
				failed = true
		hud.queue_free()
		await get_tree().process_frame
	return failed


func _check_race_labels(hud: Hud, faction: String, view: Vector2i) -> bool:
	var sim = SimWorld.new(DataLibrary.load_default(), 12345)
	sim.ai_enabled = false
	sim.faction_override[0] = faction
	sim.faction_override[1] = "orc" if faction != "orc" else "human"
	sim.setup("res://data/map_skirmish.json")
	if sim.players.is_empty() or sim.players[0].faction != faction:
		print("HUD FAIL label faction setup ", faction)
		return true
	sim.players[0].gold = 20000
	sim.players[0].timber = 20000
	sim.players[0].stone = 20000
	_raise_tier(sim, faction)
	_add_supply(sim, faction)
	var session = HudSession.new()
	session.sim = sim
	session.local_slot = 0
	var worker = null
	for e in sim.entities:
		if e.alive and e.owner == 0 and e.role == "worker":
			worker = e
			break
	if worker == null:
		print("HUD FAIL %s has no worker for label check" % faction)
		return true
	session.selected = [worker.id]
	if await _assert_labels_fit(hud, session, faction, "worker", view):
		return true
	var soldier_id = _longest_unit(sim, faction)
	var soldier = sim.debug_spawn(0, soldier_id, worker.tile_x + 3, worker.tile_y + 3)
	if soldier == null:
		print("HUD FAIL %s could not spawn %s" % [faction, soldier_id])
		return true
	session.selected = [soldier.id]
	if await _assert_labels_fit(hud, session, faction, "unit", view):
		return true
	if faction == "dwarf":
		var mouth_spot = _open_build_tile(sim, 3, 3)
		var mouth = sim.debug_spawn_building(0, "dwarf_tunnel", mouth_spot.x, mouth_spot.y)
		if mouth == null:
			print("HUD FAIL dwarf could not spawn Tunnel Mouth")
			return true
		session.selected = [soldier.id]
		if await _assert_labels_fit(hud, session, faction, "unit-tunnel", view):
			return true
		session.selected = [mouth.id]
		if await _assert_labels_fit(hud, session, faction, "tunnel", view):
			return true
	if faction == "elf":
		var hall = sim.town_hall(0)
		if hall != null:
			session.selected = [hall.id]
			if await _assert_labels_fit(hud, session, faction, "elf-hall", view):
				return true
	for bid in sim.lib.buildings.keys():
		var b = sim.lib.building(str(bid))
		if b == null or b.faction != faction:
			continue
		if b.trains.is_empty() and b.role != "blacksmith" and b.role != "town_hall" and b.role != "keep" and b.role != "citadel":
			continue
		var spot = _open_build_tile(sim, b.fw, b.fh)
		if spot.x < 0:
			print("HUD FAIL %s no tile for label check %s" % [faction, b.id])
			return true
		var built = sim.debug_spawn_building(0, b.id, spot.x, spot.y)
		if built == null:
			print("HUD FAIL %s could not spawn %s for labels" % [faction, b.id])
			return true
		session.selected = [built.id]
		if await _assert_labels_fit(hud, session, faction, b.id, view):
			return true
	return false


func _assert_labels_fit(hud: Hud, session: HudSession, faction: String, tag: String, view: Vector2i) -> bool:
	hud.sync(session)
	await get_tree().process_frame
	await get_tree().process_frame
	if hud._buttons.is_empty():
		print("HUD FAIL %s %s has no command buttons at %s" % [faction, tag, view])
		return true
	for entry in hud._buttons:
		var btn: Button = entry["button"]
		if not is_instance_valid(btn):
			continue
		var need = hud.command_label_width(btn)
		var have = btn.size.x
		if need > have + 0.5:
			print("HUD FAIL %s %s label '%s' needs %.1f > button %.1f at %s" % [faction, tag, btn.text, need, have, view])
			return true
		if btn.icon != null and int(btn.get_theme_constant("icon_max_width")) != int(Hud.ICON_PX):
			print("HUD FAIL %s %s icon width changed on '%s'" % [faction, tag, btn.text])
			return true
	print("HUD LABELS %s %s buttons=%d view=%s" % [faction, tag, hud._buttons.size(), view])
	return false


func _check_building_names() -> bool:
	DisplayServer.window_set_size(VIEW)
	var hud = Hud.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	await get_tree().process_frame
	await get_tree().process_frame
	var failed = false
	var samples = {
		"human": ["human_town_hall", "human_barracks"],
		"orc": ["orc_town_hall", "orc_barracks"],
		"elf": ["elf_town_hall", "elf_barracks"],
		"dwarf": ["dwarf_town_hall", "dwarf_tunnel"],
		"goblin": ["goblin_town_hall", "goblin_barracks"],
	}
	for faction in RACES:
		if await _check_race_building_names(hud, str(faction), samples[str(faction)]):
			failed = true
	hud.queue_free()
	return failed


func _check_race_building_names(hud: Hud, faction: String, type_ids: Array) -> bool:
	var sim = SimWorld.new(DataLibrary.load_default(), 12345)
	sim.ai_enabled = false
	sim.faction_override[0] = faction
	sim.faction_override[1] = "orc" if faction != "orc" else "human"
	sim.setup("res://data/map_skirmish.json")
	var session = HudSession.new()
	session.sim = sim
	session.local_slot = 0
	var race_line = "%s building" % faction.capitalize()
	for type_id in type_ids:
		var data = sim.lib.building(str(type_id))
		if data == null:
			print("HUD FAIL missing building data ", type_id)
			return true
		var built = null
		if data.role == "town_hall":
			built = sim.town_hall(0)
		else:
			var spot = _open_build_tile(sim, data.fw, data.fh)
			if spot.x >= 0:
				built = sim.debug_spawn_building(0, data.id, spot.x, spot.y)
		if built == null:
			print("HUD FAIL %s could not select %s" % [faction, type_id])
			return true
		session.selected = [built.id]
		hud.sync(session)
		await get_tree().process_frame
		await get_tree().process_frame
		print("HUD NAME %s '%s' / '%s' lines=%d" % [faction, hud.select_label.text, hud.select_sub.text, hud.select_label.get_visible_line_count()])
		if hud.select_label.text != data.display_name:
			print("HUD FAIL %s tray name '%s' != '%s'" % [faction, hud.select_label.text, data.display_name])
			return true
		if hud.select_sub.text != race_line:
			print("HUD FAIL %s tray race '%s' != '%s'" % [faction, hud.select_sub.text, race_line])
			return true
		if hud.select_label.get_visible_line_count() < 1 or hud.select_sub.get_visible_line_count() < 1:
			print("HUD FAIL %s tray name is not drawn for %s" % [faction, type_id])
			return true
	return false


func _read_array(path: String) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_ARRAY:
		return []
	return parsed
