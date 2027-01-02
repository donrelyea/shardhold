class_name GameSession
extends Node

## Owns one match: fixed-tick sim, view interpolation, and the input router.

const STEP := 1.0 / 20.0
const MAP := "res://data/map_skirmish.json"
## Item ids are the faction. Both the player list and the opponent list use
## these ids, so a row labeled Orcs is always "orc". Index 0 is human.
const FACTION_IDS := ["human", "orc", "elf", "dwarf", "goblin"]
const FACTION_LABELS := [
	"Humans (Vellmark Kingdoms)",
	"Orcs (Gorrak Clans)",
	"Elves (The Sylvaran Courts)",
	"Dwarves (The Durnhold Deepfolk)",
	"Goblins (The Snagtooth Warband)",
]
const FACTION_SHORT := ["Humans", "Orcs", "Elves", "Dwarves", "Goblins"]
const TEAM_COLORS := [
	[64, 118, 196],
	[176, 48, 42],
	[46, 140, 70],
	[212, 176, 48],
	[120, 64, 168],
	[196, 112, 42],
	[42, 150, 160],
	[220, 220, 220],
]

var demo_mode: bool = false
var replay_path: String = ""
var replay_factions: String = ""
var tunnel_preview: Array = []
var sim: SimWorld
var scenario: ScenarioDriver
var playing_replay: bool = false
var replay_done: bool = false
var replay_until: int = 0
var paused: bool = false
var acc: float = 0.0
var alpha: float = 0.0
var seed_value: int = 12345
var selected: Array = []
var groups: Array = []
var group_at: Array = []
var arming: String = ""
var build_type: String = ""
var hover_tile: Vector2i = Vector2i.ZERO
var drag_from: Vector2 = Vector2.ZERO
var drag_to: Vector2 = Vector2.ZERO
var drag_active: bool = false
var left_held: bool = false
var status_text: String = ""
var status_until: float = 0.0
var camera: Camera2D
var router: InputRouter
var hud: Hud
var world: WorldView
var shot_busy: bool = false
var end_after_shots: bool = false
var demo_quit: int = 2000
var shot_ticks: Array = [250, 420]
var shots_taken: Dictionary = {}
var shots_mode: bool = false
var path_shots: bool = false
var match_map: String = "res://data/map_skirmish.json"
var p1_faction: String = "human"
var p2_faction: String = "orc"
var ai_profile: String = "very_easy"
var sandbox_mode: bool = false
var both_ai: bool = false
var menu_layer: CanvasLayer
var menu_race: OptionButton
var menu_enemy: OptionButton
var menu_map: OptionButton
var menu_diff: OptionButton
var menu_sandbox: CheckBox
var menu_seed: LineEdit
var local_slot: int = 0
var audio: AudioDirector
var lan: LanSession
var lan_name: LineEdit
var lan_ip: LineEdit
var lan_port: LineEdit
var lan_map: OptionButton
var lan_slots: OptionButton
var lan_seed: LineEdit
var opt_sliders: Dictionary = {}
var cursor_mode: String = ""
var move_preview: Array = []
var flash_tiles: Array = []
var flash_until: float = 0.0
var preview_lock: bool = false
var preview_turn: int = 0
var preview_sel: String = ""
var forced_tip: String = ""
var force_tree: bool = false
var phase4d_shots: bool = false
var art_shots: bool = false
var review_shots: bool = false
var terrain_shots: bool = false
var showcase_shots: bool = false
var lan_ui_shots: bool = false
var ranged_shots: bool = false
var gather_shots: bool = false
var ochre_stills: bool = false
var build_ui_shots: bool = false
var art_ui_shots: bool = false
var hud_shots: bool = false
var tunnel_shots: bool = false
var painted_bases: bool = false
var tutorial: TutorialLesson = null
var tutorial_saved: bool = false
var tutorial_shots: bool = false
var scale_stills: String = ""
var orc_size_shots: bool = false
var hide_chrome: bool = false
var editor_shots: bool = false
var menu_slots: int = 0
var map_editor: MapEditor
var menu_warn: Label
var host_warn: Label
var _join_sig: String = "\t"
var _fullscreen_at: int = -1000


func _ready() -> void:
	for i in 10:
		groups.append([])
		group_at.append(0)
	scenario = ScenarioDriver.new()
	_install_app_menu()
	_build_view()
	if replay_path != "":
		_start_replay(replay_path)
	elif path_shots:
		_capture_path_shots()
	elif phase4d_shots:
		_capture_phase4d()
	elif art_shots:
		_capture_art_shots()
	elif review_shots:
		_capture_review_shots()
	elif terrain_shots:
		_capture_terrain_shots()
	elif showcase_shots:
		_capture_showcase()
	elif lan_ui_shots:
		_capture_lan_ui()
	elif ranged_shots:
		_capture_ranged_shots()
	elif gather_shots:
		_capture_gather_shots()
	elif ochre_stills:
		_capture_ochre()
	elif build_ui_shots:
		_capture_build_ui()
	elif art_ui_shots:
		_capture_art_ui()
	elif hud_shots:
		_capture_hud_shots()
	elif tunnel_shots:
		_capture_tunnel_shots()
	elif painted_bases:
		_capture_painted_bases()
	elif tutorial_shots:
		_capture_tutorial_shots()
	elif editor_shots:
		_capture_editor_shots()
	elif scale_stills != "":
		_capture_scale_stills()
	elif orc_size_shots:
		_capture_orc_size_shots()
	elif shots_mode:
		_open_menu()
		_capture_menu_then_match()
	else:
		_open_menu()


func _build_view() -> void:
	world = WorldView.new()
	world.name = "World"
	world.session = self
	add_child(world)
	camera = Camera2D.new()
	camera.name = "Camera"
	camera.enabled = true
	camera.position_smoothing_enabled = false
	# Zoom 1 is native: one painted source pixel is one screen pixel.
	camera.zoom = Vector2.ONE
	world.add_child(camera)
	camera.make_current()
	router = InputRouter.new()
	router.name = "Input"
	add_child(router)
	var layer = CanvasLayer.new()
	layer.name = "CanvasLayer"
	layer.layer = 10
	add_child(layer)
	hud = Hud.new()
	hud.name = "Hud"
	layer.add_child(hud)
	hud.stop_pressed.connect(_order_stop)
	hud.attack_pressed.connect(_arm_attack)
	hud.build_pressed.connect(_arm_build)
	hud.train_pressed.connect(_order_train)
	hud.upgrade_pressed.connect(_order_upgrade)
	hud.research_pressed.connect(_order_research)
	hud.ability_pressed.connect(_order_ability)
	hud.sandbox_pressed.connect(_sandbox_action)
	hud.lesson_menu_pressed.connect(_tutorial_menu)
	hud.lesson_next_pressed.connect(_tutorial_next)
	var box = Control.new()
	box.name = "DragBox"
	box.set_anchor(SIDE_LEFT, 0.0, false)
	box.set_anchor(SIDE_TOP, 0.0, false)
	box.set_anchor(SIDE_RIGHT, 1.0, false)
	box.set_anchor(SIDE_BOTTOM, 1.0, false)
	box.offset_left = 0.0
	box.offset_top = 0.0
	box.offset_right = 0.0
	box.offset_bottom = 0.0
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.draw.connect(_draw_drag.bind(box))
	layer.add_child(box)
	box.set_process(true)
	audio = AudioDirector.new()
	audio.name = "Audio"
	audio.session = self
	add_child(audio)


func _draw_drag(c: Control) -> void:
	if not drag_active:
		return
	var rect = Rect2(drag_from, drag_to - drag_from).abs()
	c.draw_rect(rect, Color(0.9, 0.85, 0.4, 0.15))
	c.draw_rect(rect, Color("f0d56a"), false, 1.5)


func _start_match(next_seed: int, with_ai: bool) -> void:
	seed_value = next_seed
	playing_replay = false
	replay_done = false
	paused = false
	acc = 0.0
	alpha = 0.0
	arming = ""
	selected.clear()
	scenario = ScenarioDriver.new()
	var lib = DataLibrary.load_default()
	sim = SimWorld.new(lib, seed_value)
	sim.ai_enabled = with_ai
	sim.ai_profile = ai_profile
	sim.sandbox = sandbox_mode
	if menu_slots > 0:
		sim.open_starts = menu_slots
	menu_slots = 0
	if p1_faction != "":
		sim.faction_override[0] = p1_faction
	if p2_faction != "":
		sim.faction_override[1] = p2_faction
	sim.recorder = ReplayLog.new(seed_value, match_map.get_file().get_basename())
	sim.setup(match_map)
	if with_ai:
		sim.set_ai_player(1, true)
	if both_ai:
		sim.set_ai_player(0, true)
	sim.note_replay_setup()
	world.sim = sim
	world.seen_rev = -1
	_center_on_hall(local_slot)
	_say("Match seed %d." % seed_value)


func _start_tutorial(index: int) -> void:
	if not TutorialLesson.is_open(index):
		return
	_begin_tutorial(index)


func _begin_tutorial(index: int) -> void:
	if index < 0 or index >= TutorialLesson.count():
		return
	var lesson: TutorialLesson = TutorialLesson.all()[index]
	_close_menu()
	tutorial = lesson
	tutorial_saved = false
	forced_tip = ""
	force_tree = false
	sandbox_mode = false
	both_ai = false
	p1_faction = "human"
	p2_faction = "orc"
	ai_profile = "very_easy"
	match_map = lesson.map_path
	local_slot = 0
	_start_match(lesson.seed, false)
	lesson.prepare(sim)
	status_text = ""
	if hud != null:
		hud.clear_lesson_chrome()
	if camera != null:
		camera.zoom = Vector2(lesson.zoom, lesson.zoom)
	var focus = lesson.camera_tile
	center_camera(Vector2((float(focus.x) + 0.5) * SimConst.TILE_PX, (float(focus.y) + 0.5) * SimConst.TILE_PX))


func _finish_tutorial() -> bool:
	if tutorial == null or tutorial_saved or sim == null:
		return false
	if not tutorial.done(sim):
		return false
	tutorial_saved = true
	TutorialLesson.mark_cleared(tutorial.id)
	paused = true
	return true


func _tutorial_menu() -> void:
	paused = true
	_open_tutorial()


func _tutorial_next() -> void:
	if tutorial == null:
		return
	var nxt = tutorial.index + 1
	if nxt >= TutorialLesson.count():
		_drop_match()
		_open_skirmish()
		return
	_begin_tutorial(nxt)


func _drop_match() -> void:
	tutorial = null
	tutorial_saved = false
	forced_tip = ""
	force_tree = false
	paused = false
	selected.clear()
	arming = ""
	sim = null
	if world != null:
		world.clear_match()


func _open_tutorial() -> void:
	_close_menu()
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 20
	menu_layer.name = "Tutorial"
	add_child(menu_layer)
	var panel = _menu_panel(280)
	panel.offset_left = -390
	panel.offset_right = 390
	var box = _menu_box(panel)
	var title = Label.new()
	title.text = "Tutorial"
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)
	box.add_child(_menu_label("Six short lessons. Finish one to unlock the next. Progress is saved on this computer."))
	var cleared = TutorialLesson.cleared_ids()
	var rows = TutorialLesson.all()
	for i in rows.size():
		var lesson: TutorialLesson = rows[i]
		var open = TutorialLesson.is_open(i)
		var text = "%d   %s — %s" % [i + 1, lesson.title, lesson.teaches]
		if cleared.has(lesson.id):
			text += "   ·  done"
		elif not open:
			text += "   ·  locked"
		var button = _menu_button(box, text, _start_tutorial.bind(i))
		button.disabled = not open
	_menu_button(box, "Back", _open_menu)


func _capture_tutorial_shots() -> void:
	shot_busy = true
	await _shoot_lesson(0, "tutorial-march", "army")
	await _shoot_lesson(2, "tutorial-foundations", "worker")
	await _shoot_lesson(3, "tutorial-muster", "barracks")
	await _shoot_lesson(5, "tutorial-battle", "army")
	get_tree().quit(0)


func _shoot_lesson(index: int, stem: String, pick: String) -> void:
	_begin_tutorial(index)
	shot_busy = true
	preview_lock = true
	move_preview.clear()
	selected.clear()
	if pick == "worker":
		for id in sim.units_with_role(0, "worker"):
			selected = [id]
			break
		forced_tip = "human_mage_tower"
		force_tree = true
	elif pick == "barracks":
		for id in sim.buildings_with_role(0, "barracks"):
			selected = [id]
			break
	else:
		for e in sim.entities:
			if e.alive and e.owner == 0 and e.kind == SimEntity.Kind.UNIT and e.role != "worker":
				selected.append(e.id)
	if hud != null:
		hud.sync(self)
	await get_tree().process_frame
	await get_tree().process_frame
	if tutorial != null:
		var focus = tutorial.camera_tile
		center_camera(Vector2((float(focus.x) + 0.5) * SimConst.TILE_PX, (float(focus.y) + 0.5) * SimConst.TILE_PX))
	preview_lock = true
	move_preview.clear()
	if hud != null:
		hud.sync(self)
	await RenderingServer.frame_post_draw
	_save_named(stem, true)


func _start_replay(path: String) -> void:
	var log = ReplayLog.load_file(path)
	if log == null:
		_say("Could not read that replay.")
		_start_match(seed_value, true)
		return
	playing_replay = true
	replay_done = false
	paused = false
	replay_until = log.ticks
	seed_value = log.seed
	selected.clear()
	var lib = DataLibrary.load_default()
	sim = SimWorld.new(lib, log.seed)
	sim.recorder = null
	var overrides = ReplayLog.parse_factions_arg(replay_factions)
	var map_file = log.apply_before_setup(sim, overrides)
	sim.setup(map_file)
	log.apply_after_setup(sim)
	sim.last_hash = sim.hash_state()
	sim.ai_enabled = false
	sim.install_replay(log)
	match_map = map_file
	world.sim = sim
	world.seen_rev = -1
	_center_on_hall(local_slot)
	_say("Playing replay (%d ticks)." % log.ticks)


func _process(delta: float) -> void:
	if lan != null:
		var was = lan.state
		lan.poll(delta)
		if was != "playing" and lan.state == "playing" and sim == null:
			_start_lan_match()
		if menu_layer != null and (lan.state == "lobby" or lan.state == "joining" or lan.state == "browsing"):
			_refresh_lobby_labels()
	if audio != null:
		audio.observe(sim)
	if sim == null:
		if hud != null:
			hud.visible = false
		_update_cursor()
		return
	if not preview_lock:
		hover_tile = _tile_at(_mouse())
		_refresh_move_preview()
	_update_cursor()
	if left_held:
		drag_to = _mouse()
		if drag_from.distance_to(drag_to) > 6.0:
			drag_active = true
	_prune_selection()
	if status_text != "" and Time.get_ticks_msec() / 1000.0 > status_until:
		status_text = ""
	_apply_camera(delta)
	if not shot_busy:
		_drain_input()
		_advance(delta)
		_read_reject()
		_guard_build_arm()
	if hud != null:
		hud.sync(self)
		if menu_layer != null:
			hud.visible = false
	var box = get_node_or_null("CanvasLayer/DragBox")
	if box != null:
		box.queue_redraw()


func _advance(delta: float) -> void:
	if paused or menu_layer != null:
		return
	if shots_mode and sim != null:
		var goal = demo_quit
		for mark in shot_ticks:
			if int(mark) > sim.tick:
				goal = int(mark)
				break
		var burst = 0
		while sim.tick < goal and burst < 250:
			sim.step()
			burst += 1
		if sim.tick >= goal or _want_shot(sim.tick):
			if sim.tick >= 300:
				camera.zoom = _shot_zoom(1.05)
				center_camera(Vector2(30 * SimConst.TILE_PX, 30 * SimConst.TILE_PX))
			else:
				camera.zoom = _shot_zoom(1.15)
				_center_on_hall(local_slot)
			_capture(sim.tick, sim.tick >= demo_quit)
		return
	if playing_replay and sim.tick >= replay_until:
		replay_done = true
		paused = true
		return
	if lan != null and lan.state == "desync":
		paused = true
		_say(lan.status)
		return
	if lan != null and lan.state == "ended":
		paused = true
		_say(lan.status)
		return
	if lan != null and lan.state == "playing" and not lan.ready_to_step():
		lan.note_wait(delta)
		var wait = "Waiting for player…"
		if lan.opponent_left:
			wait = lan.status
		_say(wait)
		return
	acc += delta
	var steps = 0
	while acc >= STEP and steps < 5:
		if lan != null and lan.state == "playing" and not lan.ready_to_step():
			lan.note_wait(0.0)
			break
		acc -= STEP
		if demo_mode and not playing_replay:
			scenario.before(sim)
		if tutorial != null and not playing_replay:
			tutorial.coach(sim)
		sim.step()
		if _finish_tutorial():
			break
		if lan != null and lan.state == "playing":
			lan.after_step()
		steps += 1
		if (demo_mode or shots_mode) and _want_shot(sim.tick):
			if shots_mode and sim.tick >= 5000:
				camera.zoom = _shot_zoom(0.85)
				_center_on_action()
			elif shots_mode and sim.tick >= 4000:
				camera.zoom = _shot_zoom(0.9)
				_center_on_hall(local_slot)
			elif shots_mode:
				camera.zoom = _shot_zoom(1.15)
				_center_on_hall(local_slot)
			_capture(sim.tick, sim.tick >= demo_quit)
			return
		if playing_replay and sim.tick >= replay_until:
			replay_done = true
			paused = true
			break
	if steps >= 5:
		acc = 0.0
	alpha = clampf(acc / STEP, 0.0, 1.0)
	if (demo_mode or shots_mode) and sim.tick >= demo_quit and not end_after_shots:
		_capture(sim.tick, true)


func _want_shot(tick: int) -> bool:
	if shots_taken.has(tick):
		return false
	return shot_ticks.has(tick)


func _capture(tick: int, finish: bool) -> void:
	if shot_busy:
		return
	shot_busy = true
	shots_taken[tick] = true
	if finish:
		end_after_shots = true
	await RenderingServer.frame_post_draw
	var img = get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("/tmp/shardhold-shots")
	var path = "/tmp/shardhold-shots/tick_%04d.png" % tick
	var err = img.save_png(path)
	print("SHOT ", path, " err=", err, " hash=", StateHash.hex(sim.last_hash), " tick=", sim.tick)
	var art_dir = "/opt/cursor/artifacts"
	if DirAccess.dir_exists_absolute(art_dir):
		img.save_png("%s/shardhold-tick-%04d.png" % [art_dir, tick])
	shot_busy = false
	if finish:
		var note = FileAccess.open("/tmp/shardhold-shots/hash.txt", FileAccess.WRITE)
		if note != null:
			note.store_string("tick=%d\nhash=%s\n" % [sim.tick, StateHash.hex(sim.last_hash)])
			note.close()
		get_tree().quit(0)


func _install_app_menu() -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_GLOBAL_MENU):
		return
	if NativeMenu.has_system_menu(NativeMenu.APPLICATION_MENU_ID):
		var app := NativeMenu.get_system_menu(NativeMenu.APPLICATION_MENU_ID)
		if not _menu_has(app, "Quit"):
			NativeMenu.add_separator(app)
			NativeMenu.add_item(app, "Quit Shardhold", _quit_game, Callable(), "quit", KEY_MASK_META | KEY_Q)
	if NativeMenu.has_system_menu(NativeMenu.WINDOW_MENU_ID):
		var window := NativeMenu.get_system_menu(NativeMenu.WINDOW_MENU_ID)
		if not _menu_has(window, "Minimize"):
			NativeMenu.add_item(window, "Close", _quit_game, Callable(), "close", KEY_MASK_META | KEY_W)
			NativeMenu.add_item(window, "Minimize", _minimize_window, Callable(), "min", KEY_MASK_META | KEY_M)
			NativeMenu.add_item(window, "Toggle Full Screen", _toggle_fullscreen, Callable(), "full", KEY_MASK_META | KEY_F)
			NativeMenu.add_item(window, "Full Screen", _toggle_fullscreen, Callable(), "full2", KEY_MASK_CTRL | KEY_MASK_META | KEY_F)


func _menu_has(menu: RID, label: String) -> bool:
	var count = NativeMenu.get_item_count(menu)
	for i in count:
		if NativeMenu.get_item_text(menu, i) == label:
			return true
	return false


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if key.echo or not key.pressed:
		return
	var action = MacKeys.action_for(key.keycode, key.meta_pressed, key.ctrl_pressed, _window_is_fullscreen())
	if action == MacKeys.Action.GAME:
		return
	if action == MacKeys.Action.QUIT or action == MacKeys.Action.CLOSE:
		_quit_game()
	elif action == MacKeys.Action.MINIMIZE:
		_minimize_window()
	elif action == MacKeys.Action.TOGGLE_FULLSCREEN:
		_toggle_fullscreen()
	elif action == MacKeys.Action.LEAVE_FULLSCREEN:
		# Esc in full screen only changes the window mode. Pause and the menu stay as they are.
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	get_viewport().set_input_as_handled()


func _window_is_fullscreen() -> bool:
	var mode = DisplayServer.window_get_mode()
	return mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


func _quit_game() -> void:
	get_tree().quit()


func _minimize_window() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)


func _toggle_fullscreen() -> void:
	var now = Time.get_ticks_msec()
	if now - _fullscreen_at < 80:
		return
	_fullscreen_at = now
	if _window_is_fullscreen():
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _drain_input() -> void:
	if router == null:
		return
	for ev in router.drain():
		var kind = str(ev.get("t", ""))
		if kind == "key" and bool(ev.get("pressed", false)):
			_on_key(int(ev.get("key", 0)), bool(ev.get("shift", false)), bool(ev.get("ctrl", false)))
		elif kind == "wheel":
			_zoom(int(ev.get("dir", 0)), ev.get("pos", Vector2.ZERO))
		elif kind == "mmove":
			var rel: Vector2 = ev.get("rel", Vector2.ZERO)
			camera.position -= rel / camera.zoom.x
			_clamp_camera()
		elif kind == "down" and str(ev.get("button", "")) == "left":
			_left_down(ev.get("pos", Vector2.ZERO), bool(ev.get("shift", false)))
		elif kind == "up" and str(ev.get("button", "")) == "left":
			_left_up(ev.get("pos", Vector2.ZERO), bool(ev.get("shift", false)))
		elif kind == "down" and str(ev.get("button", "")) == "right":
			_right_down(ev.get("pos", Vector2.ZERO), bool(ev.get("ctrl", false)))
		elif kind == "move":
			pass
	if drag_active:
		drag_to = _mouse()


func _on_key(key: int, shift: bool, ctrl: bool) -> void:
	if key == KEY_ESCAPE:
		arming = ""
		if not shift:
			selected.clear()
		return
	if key == KEY_P:
		paused = not paused
		_say("Paused." if paused else "Running.")
		return
	if key == KEY_F2:
		_start_match(seed_value, true)
		return
	if key == KEY_F3:
		_start_match(seed_value + 1, true)
		return
	if key == KEY_F4 and sim != null and not playing_replay:
		sim.issue(local_slot, SimCommand.Type.DEBUG, [], 0, 0, 0, "reveal")
		_say("Dev: granted 5000 of each resource and revealed the map.")
		return
	if key == KEY_F5 and sim != null and not playing_replay and sim.sandbox:
		_sandbox_action("hold")
		return
	if key == KEY_F6 and sim != null and not playing_replay and sim.sandbox:
		_sandbox_action("attack")
		return
	if key == KEY_F7 and sim != null and not playing_replay and sim.sandbox:
		_sandbox_action("attack_point")
		return
	if key == KEY_F10 and sim != null and not playing_replay:
		_sandbox_action("spawn_ally")
		return
	if key == KEY_F11 and sim != null and not playing_replay:
		_sandbox_action("spawn_enemy")
		return
	if key == KEY_F8:
		_save_replay()
		return
	if key == KEY_F9:
		_start_replay("user://replays/manual.json")
		return
	if playing_replay or demo_mode:
		return
	if key == KEY_A and not ctrl:
		_arm_attack()
		return
	if key == KEY_S and not ctrl:
		_order_stop()
		return
	if key == KEY_COMMA or key == KEY_PERIOD:
		if sim != null and not playing_replay:
			preview_turn += -1 if key == KEY_COMMA else 1
			_refresh_move_preview()
		return
	if _build_hotkey(key):
		return
	if key == KEY_T:
		_hotkey_train(0)
		return
	if key == KEY_N:
		_hotkey_tunnel()
		return
	if key == KEY_R:
		_hotkey_train(1)
		return
	if key >= KEY_1 and key <= KEY_9:
		var slot = key - KEY_1
		if ctrl:
			groups[slot] = selected.duplicate()
			_say("Group %d set (%d)." % [slot + 1, selected.size()])
		else:
			_recall_group(slot, shift)


func _left_down(pos: Vector2, _shift: bool) -> void:
	if playing_replay or demo_mode:
		return
	left_held = true
	drag_from = pos
	drag_to = pos
	drag_active = false


func _left_up(pos: Vector2, shift: bool) -> void:
	if playing_replay or demo_mode:
		drag_active = false
		return
	left_held = false
	var moved = drag_from.distance_to(pos) > 6.0
	drag_active = false
	if arming == "attack" and not moved:
		_order_attack_move(pos)
		return
	if arming == "build" and not moved:
		_order_build(pos)
		return
	if arming == "tunnel_travel" and not moved:
		_order_tunnel_travel_at(pos)
		return
	if arming == "ai_attack" and not moved:
		var atk = _tile_at(pos)
		sim.issue(local_slot, SimCommand.Type.DEBUG, [], 0, atk.x, atk.y, "ai_attack")
		arming = ""
		_say("AI attack wave ordered.")
		return
	if (arming == "spawn_ally" or arming == "spawn_enemy") and not moved:
		_spawn_at(_tile_at(pos), 0 if arming == "spawn_ally" else _ai_side())
		arming = ""
		return
	if moved:
		_box_select(drag_from, pos, shift)
	else:
		_click_select(pos, shift)


func _right_down(pos: Vector2, ctrl: bool = false) -> void:
	if playing_replay or demo_mode:
		return
	if arming == "walk":
		_order_uprooted_walk(pos)
		arming = ""
		return
	if arming == "tunnel_travel":
		_order_tunnel_travel_at(pos)
		return
	if arming != "":
		arming = ""
		_say("Cancelled.")
		return
	var tile = _tile_at(pos)
	if not _pointer_over_ui() and _ground_order_kind(tile) == "tunnel":
		_order_tunnel_enter_at(tile)
		return
	if not _pointer_over_ui() and _ground_order_kind(tile) == "move":
		var units = _selected_movable()
		var walkers = _selected_uprooted_ids()
		var issued = false
		if not units.is_empty():
			var goals = _preview_goals(units, tile)
			if not goals.is_empty():
				sim.issue(local_slot, SimCommand.Type.MOVE, units, 0, tile.x, tile.y, "", -1, goals)
				_flash_goals(goals)
				_say("Moving %d." % goals.size())
				issued = true
		if not walkers.is_empty():
			_issue_building_walk(walkers, tile)
			issued = true
		if issued:
			return
	_order_context(pos, ctrl)


func _click_select(pos: Vector2, shift: bool) -> void:
	var id = _pick(_screen_to_world(pos))
	if id == 0:
		if not shift:
			selected.clear()
		return
	if shift:
		if selected.has(id):
			selected.erase(id)
		else:
			selected.append(id)
	else:
		selected = [id]


func _box_select(a: Vector2, b: Vector2, shift: bool) -> void:
	var wa = _screen_to_world(a)
	var wb = _screen_to_world(b)
	var rect = Rect2(wa, wb - wa).abs()
	var ids: Array = []
	for e in sim.entities:
		if not e.alive or e.owner != local_slot or e.kind != SimEntity.Kind.UNIT or e.in_tunnel:
			continue
		var px = float(e.x) / float(SimConst.FP) * SimConst.TILE_PX
		var py = float(e.y) / float(SimConst.FP) * SimConst.TILE_PX
		if rect.has_point(Vector2(px, py)):
			ids.append(e.id)
	if shift:
		for id in ids:
			if not selected.has(id):
				selected.append(id)
	else:
		selected = ids
	if not drag_active:
		pass


func _refresh_move_preview() -> void:
	move_preview = []
	tunnel_preview = []
	_note_selection()
	if sim == null or playing_replay or sim.players.is_empty():
		return
	if _pointer_over_ui():
		return
	if _ground_order_kind(hover_tile) != "move":
		return
	var units = _selected_movable()
	var walkers = _selected_uprooted_ids()
	if units.is_empty() and walkers.is_empty():
		return
	if not units.is_empty():
		move_preview = _preview_goals(units, hover_tile)
		tunnel_preview = sim.preview_tunnel_entries(units, hover_tile, local_slot)
	elif not walkers.is_empty():
		move_preview = [[int(walkers[0]), hover_tile.x, hover_tile.y]]


func _preview_goals(units: Array, tile: Vector2i) -> Array:
	if preview_turn == 0:
		return sim.plan_group_goals(units, tile, local_slot)
	var facing = sim.preview_facing(units, tile, local_slot, preview_turn)
	return sim.plan_group_goals(units, tile, local_slot, facing)


func _note_selection() -> void:
	var ids: Array = selected.duplicate()
	ids.sort()
	var sig = ""
	for id in ids:
		sig += "%d," % int(id)
	if sig == preview_sel:
		return
	preview_sel = sig
	preview_turn = 0


func _pointer_over_ui() -> bool:
	var hovered = get_viewport().gui_get_hovered_control()
	return hovered != null


func _ground_order_kind(tile: Vector2i) -> String:
	var e = _entity_at(tile)
	if e == null:
		return "move"
	if e.kind == SimEntity.Kind.RESOURCE:
		return "gather"
	if e.kind == SimEntity.Kind.BUILDING and e.owner == local_slot and not e.complete:
		return "build"
	if e.kind == SimEntity.Kind.BUILDING and e.owner == local_slot and e.hp < e.hp_max:
		return "repair"
	if e.kind == SimEntity.Kind.BUILDING and e.owner == local_slot and e.complete and e.role == "tunnel" and not _selected_movable().is_empty():
		return "tunnel"
	if e.owner >= 0 and e.owner != local_slot and e.kind != SimEntity.Kind.RESOURCE:
		return "attack"
	return "move"


func _selected_movable() -> Array:
	var ids: Array = []
	for id in selected:
		var e = sim.entity_by_id(int(id))
		if e != null and e.alive and e.owner == local_slot and e.kind == SimEntity.Kind.UNIT and not e.in_tunnel:
			ids.append(e.id)
	return ids


func _selected_building_ids() -> Array:
	var ids: Array = []
	for id in selected:
		var e = sim.entity_by_id(int(id))
		if e != null and e.alive and e.owner == local_slot and e.kind == SimEntity.Kind.BUILDING and e.complete:
			ids.append(e.id)
	return ids


func _selected_uprooted_ids() -> Array:
	var ids: Array = []
	for id in _selected_building_ids():
		var e = sim.entity_by_id(int(id))
		if e != null and e.uprooted:
			ids.append(e.id)
	return ids


func _faction_walks() -> bool:
	if sim == null or local_slot < 0 or local_slot >= sim.players.size():
		return false
	var fac = sim.lib.faction(sim.players[local_slot].faction)
	return fac != null and fac.mobile_buildings


func _issue_building_walk(ids: Array, tile: Vector2i) -> void:
	if ids.is_empty():
		return
	sim.issue(local_slot, SimCommand.Type.WALK, ids, 0, tile.x, tile.y, "")
	flash_tiles.clear()
	flash_tiles.append(tile)
	flash_until = Time.get_ticks_msec() / 1000.0 + 0.55
	_say("The grove walks.")


func _order_uprooted_walk(pos: Vector2) -> void:
	var ids = _selected_uprooted_ids()
	if ids.is_empty():
		ids = _selected_building_ids()
	if ids.is_empty():
		return
	_issue_building_walk(ids, _tile_at(pos))


func _flash_goals(goals: Array) -> void:
	flash_tiles.clear()
	for row in goals:
		flash_tiles.append(Vector2i(int(row[1]), int(row[2])))
	flash_until = Time.get_ticks_msec() / 1000.0 + 0.55


func _order_context(pos: Vector2, ctrl: bool = false) -> void:
	var units = _selected_unit_ids()
	var world = _screen_to_world(pos)
	var tile = _tile_at(pos)
	if units.is_empty():
		var walkers = _selected_uprooted_ids()
		if not walkers.is_empty():
			_issue_building_walk(walkers, tile)
			return
		var hall = _single_building()
		if hall != null:
			if _faction_walks() and ctrl:
				sim.issue(local_slot, SimCommand.Type.WALK, [hall.id], 0, tile.x, tile.y, "")
				flash_tiles.clear()
				flash_tiles.append(tile)
				flash_until = Time.get_ticks_msec() / 1000.0 + 0.55
				_say("The grove pulls up its roots.")
			else:
				sim.issue(local_slot, SimCommand.Type.RALLY, [hall.id], 0, tile.x, tile.y, "")
				_say("Rally set.")
		return
	var picked = _pick(world)
	if picked != 0:
		var e = sim.entity_by_id(picked)
		if e.kind == SimEntity.Kind.RESOURCE:
			var workers = _selected_role("worker")
			var others = _selected_not_role("worker")
			if not workers.is_empty():
				var res = sim.lib.resource(e.resource_type)
				sim.issue(local_slot, SimCommand.Type.GATHER, workers, e.id, 0, 0, "")
			if not others.is_empty():
				sim.issue(local_slot, SimCommand.Type.MOVE, others, 0, tile.x, tile.y, "")
			return
		if e.kind == SimEntity.Kind.BUILDING and e.owner == local_slot and e.complete and e.hp < e.hp_max:
			var fixers = _selected_role("worker")
			if not fixers.is_empty():
				sim.issue(local_slot, SimCommand.Type.REPAIR, fixers, e.id, 0, 0, "")
				return
		if e.kind == SimEntity.Kind.BUILDING and e.owner == local_slot and not e.complete:
			var builders = _selected_role("worker")
			if not builders.is_empty():
				sim.issue(local_slot, SimCommand.Type.BUILD, builders, e.id, 0, 0, "")
				return
		if e.kind == SimEntity.Kind.BUILDING and e.owner == local_slot and e.complete and e.role == "tunnel":
			order_tunnel_enter(e.id)
			return
		if e.owner >= 0 and e.owner != local_slot and e.kind != SimEntity.Kind.RESOURCE:
			sim.issue(local_slot, SimCommand.Type.ATTACK, units, e.id, 0, 0, "")
			return
	sim.issue(local_slot, SimCommand.Type.MOVE, units, 0, tile.x, tile.y, "")


func _order_attack_move(pos: Vector2) -> void:
	var units = _selected_unit_ids()
	if units.is_empty():
		_say("Select units first.")
		arming = ""
		return
	var tile = _tile_at(pos)
	sim.issue(local_slot, SimCommand.Type.ATTACK_MOVE, units, 0, tile.x, tile.y, "")
	arming = ""


func _order_build(pos: Vector2) -> void:
	var workers = _selected_role("worker")
	if workers.is_empty():
		_say("Select a worker to build.")
		arming = ""
		return
	var gate = sim.build_gate(local_slot, build_type)
	if gate != "":
		_say(gate)
		arming = ""
		return
	var tile = _tile_at(pos)
	if not sim.can_place(local_slot, build_type, tile.x, tile.y):
		_say("No valid spot.")
		return
	workers.sort()
	sim.issue(local_slot, SimCommand.Type.BUILD, [workers[0]], 0, tile.x, tile.y, build_type)
	arming = ""
	_say("Building.")


func _order_stop() -> void:
	if playing_replay or demo_mode:
		return
	var units = _selected_unit_ids()
	if units.is_empty():
		return
	sim.issue(local_slot, SimCommand.Type.STOP, units, 0, 0, 0, "")


func _order_train(unit_id: String) -> void:
	if playing_replay or demo_mode:
		return
	var building = _single_building()
	if building == null:
		return
	var reason = sim.train_block_reason(building.id, unit_id)
	if reason != "":
		_say(reason)
		return
	sim.issue(local_slot, SimCommand.Type.TRAIN, [building.id], 0, 0, 0, unit_id)


func _hotkey_train(index: int) -> void:
	var building = _single_building()
	if building == null or not building.complete:
		return
	var data = sim.lib.building(building.type_id)
	if data == null or index < 0 or index >= data.trains.size():
		return
	_order_train(str(data.trains[index]))


func _arm_attack() -> void:
	if playing_replay or demo_mode:
		return
	if _selected_unit_ids().is_empty():
		_say("Select units first.")
		return
	arming = "attack"


func _arm_build(type_id: String) -> void:
	if playing_replay or demo_mode:
		return
	if _selected_role("worker").is_empty():
		_say("Select a worker first.")
		return
	var gate = sim.build_gate(local_slot, type_id)
	if gate != "":
		arming = ""
		_say(gate)
		return
	build_type = type_id
	arming = "build"


func _build_hotkey(key: int) -> bool:
	if sim == null or ctrl_down():
		return false
	var role = {
		KEY_B: "barracks",
		KEY_F: "farm",
		KEY_L: "lumber_mill",
		KEY_V: "watchtower",
		KEY_M: "mage_tower",
		KEY_K: "blacksmith",
		KEY_Y: "archery",
		KEY_H: "stable",
		KEY_C: "temple",
		KEY_G: "siege",
		KEY_U: "storehouse",
		KEY_O: "market",
		KEY_N: "elite_hall",
		KEY_X: "palisade",
		KEY_Z: "stone_wall",
		KEY_J: "gate",
	}.get(key, "")
	if role == "":
		return false
	if _selected_role("worker").is_empty():
		_say("Select a worker first.")
		return true
	var fac = sim.lib.faction(sim.players[local_slot].faction)
	if fac == null:
		return true
	var bid = str(fac.buildings_by_role.get(role, ""))
	if bid != "":
		_arm_build(bid)
	return true


func ctrl_down() -> bool:
	return Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META)


func _guard_build_arm() -> void:
	if arming != "build" or sim == null:
		return
	var gate = sim.build_gate(local_slot, build_type)
	if gate == "":
		return
	arming = ""
	_say(gate)


func _read_reject() -> void:
	if sim == null or sim.reject_tick != sim.tick or sim.reject_player != local_slot:
		return
	if sim.reject_note == "":
		return
	arming = ""
	_say(sim.reject_note)


func _recall_group(slot: int, additive: bool) -> void:
	var kept: Array = []
	for id in groups[slot]:
		var e = sim.entity_by_id(int(id))
		if e != null and e.alive and e.owner == local_slot:
			kept.append(int(id))
	groups[slot] = kept
	if kept.is_empty():
		return
	if additive:
		for id in kept:
			if not selected.has(id):
				selected.append(id)
	else:
		selected = kept.duplicate()
	var now = Time.get_ticks_msec()
	if now - int(group_at[slot]) < 350:
		_center_on_selection()
	group_at[slot] = now


func _apply_camera(delta: float) -> void:
	if camera == null or router == null or sim == null or shot_busy:
		return
	var pan = Vector2.ZERO
	var edge = router.edge_vector()
	pan += edge
	if router.is_held(KEY_UP) or router.is_held(KEY_W):
		pan.y -= 1.0
	if router.is_held(KEY_DOWN):
		pan.y += 1.0
	if router.is_held(KEY_LEFT) or router.is_held(KEY_Q):
		pan.x -= 1.0
	if router.is_held(KEY_RIGHT) or router.is_held(KEY_D) or router.is_held(KEY_E):
		pan.x += 1.0
	var free_pan = selected.is_empty() and arming == ""
	if router.is_held(KEY_A) and free_pan:
		pan.x -= 1.0
	if router.is_held(KEY_S) and free_pan:
		pan.y += 1.0
	if pan != Vector2.ZERO:
		camera.position += pan.normalized() * (760.0 / camera.zoom.x) * delta
	if demo_mode and sim.tick % 80 == 0:
		_center_on_action()
	_clamp_camera()


func _zoom(dir: int, screen_pos: Vector2) -> void:
	var old_z = camera.zoom.x
	var z = old_z * (1.12 if dir > 0 else 1.0 / 1.12)
	# 0.22 restores the old widest view (about 90 tiles across a 1280 px window).
	# 1.0 is native building art. 2.4 is for inspecting pixels.
	z = clampf(z, 0.22, 2.4)
	var vp = get_viewport().get_visible_rect().size
	var rel = screen_pos - vp * 0.5
	var world_before = camera.position + rel / old_z
	camera.zoom = Vector2(z, z)
	camera.position = world_before - rel / z
	_clamp_camera()


func center_camera(world_px: Vector2) -> void:
	if camera == null:
		return
	camera.position = world_px
	_clamp_camera()


func _clamp_camera() -> void:
	if sim == null or camera == null:
		return
	var vp = get_viewport().get_visible_rect().size
	var half = vp / (2.0 * camera.zoom.x)
	var map_px = Vector2(sim.map_w * SimConst.TILE_PX, sim.map_h * SimConst.TILE_PX)
	var zoom = camera.zoom.x
	var top_pad = 32.0 / zoom
	var band = 168.0
	if hud != null:
		band = hud.command_band_height()
	var bot_pad = band / zoom
	var side_pad = 16.0 / zoom
	var min_x = half.x - side_pad
	var max_x = map_px.x - half.x + side_pad
	var min_y = half.y - top_pad
	var max_y = map_px.y - half.y + bot_pad
	if min_x > max_x:
		camera.position.x = map_px.x * 0.5
	else:
		camera.position.x = clampf(camera.position.x, min_x, max_x)
	if min_y > max_y:
		camera.position.y = map_px.y * 0.5
	else:
		camera.position.y = clampf(camera.position.y, min_y, max_y)
	# Snap so world pixels land on screen pixels. Keeps 1:1 art from shimmering.
	var zsnap = camera.zoom.x
	if zsnap > 0.0:
		camera.position = (camera.position * zsnap).round() / zsnap


func _center_on_crowd() -> void:
	var best_x = 0.0
	var best_y = 0.0
	var best_n = 0
	for e in sim.entities:
		if not e.alive or e.kind != SimEntity.Kind.UNIT or e.role == "worker":
			continue
		var n = 0
		var ax = 0.0
		var ay = 0.0
		for o in sim.entities:
			if not o.alive or o.kind != SimEntity.Kind.UNIT or o.role == "worker":
				continue
			var dx = o.x - e.x
			var dy = o.y - e.y
			if dx * dx + dy * dy > 10 * 1024 * 10 * 1024:
				continue
			n += 1
			ax += float(o.x) / float(SimConst.FP) * SimConst.TILE_PX
			ay += float(o.y) / float(SimConst.FP) * SimConst.TILE_PX
		if n > best_n:
			best_n = n
			best_x = ax / n
			best_y = ay / n
	if best_n == 0:
		_center_on_hall(local_slot)
		return
	center_camera(Vector2(best_x, best_y))


func _center_on_siege() -> void:
	for e in sim.entities:
		if e.alive and e.kind == SimEntity.Kind.UNIT and e.role == "siege":
			var px = float(e.x) / float(SimConst.FP) * SimConst.TILE_PX
			var py = float(e.y) / float(SimConst.FP) * SimConst.TILE_PX
			center_camera(Vector2(px, py))
			return
	_center_on_base(local_slot)


func _center_on_base(player: int) -> void:
	var accx = 0.0
	var accy = 0.0
	var n = 0
	for e in sim.entities:
		if not e.alive or e.owner != player or e.kind != SimEntity.Kind.BUILDING:
			continue
		accx += float(e.tile_x * 2 + e.fw) * 0.5 * SimConst.TILE_PX
		accy += float(e.tile_y * 2 + e.fh) * 0.5 * SimConst.TILE_PX
		n += 1
	if n == 0:
		_center_on_hall(player)
		return
	center_camera(Vector2(accx / n, accy / n))


func _center_on_hall(player: int) -> void:
	var hall = sim.town_hall(player)
	if hall == null:
		return
	var px = (hall.tile_x + hall.fw * 0.5) * SimConst.TILE_PX
	var py = (hall.tile_y + hall.fh * 0.5) * SimConst.TILE_PX
	center_camera(Vector2(px, py))


func _center_on_selection() -> void:
	if selected.is_empty():
		return
	var accx = 0.0
	var accy = 0.0
	var n = 0
	for id in selected:
		var e = sim.entity_by_id(int(id))
		if e == null:
			continue
		accx += float(e.x) / float(SimConst.FP) * SimConst.TILE_PX
		accy += float(e.y) / float(SimConst.FP) * SimConst.TILE_PX
		n += 1
	if n > 0:
		center_camera(Vector2(accx / n, accy / n))


func _center_on_action() -> void:
	var accx = 0.0
	var accy = 0.0
	var n = 0
	for e in sim.entities:
		if not e.alive or e.kind != SimEntity.Kind.UNIT or e.owner != local_slot:
			continue
		if e.role == "worker":
			continue
		accx += float(e.x) / float(SimConst.FP) * SimConst.TILE_PX
		accy += float(e.y) / float(SimConst.FP) * SimConst.TILE_PX
		n += 1
	if n == 0:
		_center_on_hall(local_slot)
		return
	center_camera(Vector2(accx / n, accy / n))


func _save_replay() -> void:
	if sim == null or sim.recorder == null:
		_say("Nothing to save.")
		return
	sim.recorder.ticks = sim.tick
	var path = "user://replays/manual.json"
	if sim.recorder.save(path):
		_say("Replay saved. Press F9 to watch it.")
		print("Replay: ", ProjectSettings.globalize_path(path))
	else:
		_say("Could not save the replay.")


func _screen_to_world(screen: Vector2) -> Vector2:
	var vp = get_viewport().get_visible_rect().size
	var rel = screen - vp * 0.5
	return camera.position + rel / camera.zoom.x


func _tile_at(screen: Vector2) -> Vector2i:
	var world = _screen_to_world(screen)
	var tx = int(floor(world.x / float(SimConst.TILE_PX)))
	var ty = int(floor(world.y / float(SimConst.TILE_PX)))
	tx = clampi(tx, 0, sim.map_w - 1)
	ty = clampi(ty, 0, sim.map_h - 1)
	return Vector2i(tx, ty)


func _mouse() -> Vector2:
	return get_viewport().get_mouse_position()


func _pick(world: Vector2) -> int:
	var best = 0
	var reach = 18.0 * float(SimConst.VISUAL_SCALE)
	var reach_sq = reach * reach
	var best_d = reach_sq
	var lib = SpriteLib.get_shared()
	for e in sim.entities:
		if not e.alive or e.kind != SimEntity.Kind.UNIT or e.in_tunnel:
			continue
		var px = float(e.x) / float(SimConst.FP) * SimConst.TILE_PX
		var py = float(e.y) / float(SimConst.FP) * SimConst.TILE_PX
		var sim_pos = Vector2(px, py)
		var spec = lib.unit_spec(e.type_id)
		var chrome = lib.chrome_scale_of(spec)
		if chrome > 0.0:
			# Tall painted bodies sit above the sim point. A capsule from that
			# point up through the idle cell, with the radius scaled by
			# chrome_scale, lets a click on the torso or head select the unit.
			var unit_reach = reach * chrome
			var lift = 16.0 if e.ability == "flying" else 0.0
			var foot = sim_pos + Vector2(0.0, 10.0 * float(SimConst.VISUAL_SCALE) - lift)
			var idle_up = lib.pivot_of(spec, "idle").y * lib.render_scale_of(spec, "idle")
			var head = Vector2(foot.x, foot.y - idle_up)
			if _dist_to_segment_sq(world, sim_pos, head) >= unit_reach * unit_reach:
				continue
			var rank = world.distance_squared_to(sim_pos)
			if best == 0 or rank < best_d:
				best_d = rank
				best = e.id
			continue
		var d = world.distance_squared_to(sim_pos)
		if d < reach_sq and (best == 0 or d < best_d):
			best_d = d
			best = e.id
	if best != 0:
		return best
	var tx = int(floor(world.x / float(SimConst.TILE_PX)))
	var ty = int(floor(world.y / float(SimConst.TILE_PX)))
	for e in sim.entities:
		if not e.alive or e.kind != SimEntity.Kind.BUILDING:
			continue
		if tx >= e.tile_x and ty >= e.tile_y and tx < e.tile_x + e.fw and ty < e.tile_y + e.fh:
			return e.id
	for e in sim.entities:
		if not e.alive or e.kind != SimEntity.Kind.RESOURCE:
			continue
		if tx >= e.tile_x and ty >= e.tile_y and tx < e.tile_x + e.fw and ty < e.tile_y + e.fh:
			return e.id
	return 0


func _dist_to_segment_sq(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab = b - a
	var len_sq = ab.length_squared()
	if len_sq <= 0.0001:
		return p.distance_squared_to(a)
	var t = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_squared_to(a + ab * t)


func _selected_unit_ids() -> Array:
	var ids: Array = []
	for id in selected:
		var e = sim.entity_by_id(int(id))
		if e != null and e.alive and e.owner == local_slot and e.kind == SimEntity.Kind.UNIT and not e.in_tunnel:
			ids.append(e.id)
	return ids


func _selected_role(role: String) -> Array:
	var ids: Array = []
	for id in _selected_unit_ids():
		var e = sim.entity_by_id(int(id))
		if e != null and e.role == role:
			ids.append(e.id)
	return ids


func _selected_not_role(role: String) -> Array:
	var ids: Array = []
	for id in _selected_unit_ids():
		var e = sim.entity_by_id(int(id))
		if e != null and e.role != role:
			ids.append(e.id)
	return ids


func _single_building():
	var found = null
	var n = 0
	for id in selected:
		var e = sim.entity_by_id(int(id))
		if e == null or not e.alive or e.owner != local_slot:
			continue
		if e.kind == SimEntity.Kind.UNIT:
			return null
		if e.kind == SimEntity.Kind.BUILDING:
			found = e
			n += 1
	if n == 1:
		return found
	return null


func _say(text: String) -> void:
	status_text = text
	status_until = Time.get_ticks_msec() / 1000.0 + 5.0


func _prune_selection() -> void:
	var kept: Array = []
	for id in selected:
		var e = sim.entity_by_id(int(id))
		if e != null and e.alive and not (e.kind == SimEntity.Kind.UNIT and e.in_tunnel):
			kept.append(int(id))
	selected = kept


func _open_menu() -> void:
	if tutorial != null:
		_drop_match()
	_close_menu()
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 20
	menu_layer.name = "Front"
	add_child(menu_layer)
	var panel = _menu_panel(280)
	var box = _menu_box(panel)
	var title = Label.new()
	title.text = "Shardhold"
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)
	box.add_child(_menu_label("Start with the tutorial, or jump into a skirmish or a LAN game."))
	_menu_button(box, "Tutorial", _open_tutorial)
	_menu_button(box, "Skirmish", _open_skirmish)
	_menu_button(box, "Host LAN game", _open_lan_host)
	_menu_button(box, "Join LAN game", _open_lan_join)
	_menu_button(box, "Map editor", _open_editor)
	_menu_button(box, "Options", _open_options)


func _open_editor() -> void:
	_close_menu()
	_dismiss_editor()
	map_editor = MapEditor.new()
	map_editor.name = "MapEditor"
	map_editor.closed.connect(_close_editor)
	add_child(map_editor)
	if router != null:
		router.set_process_unhandled_input(false)
	if world != null:
		world.visible = false
	if hud != null:
		hud.visible = false


func _close_editor() -> void:
	_dismiss_editor()
	_open_menu()


func _dismiss_editor() -> void:
	if map_editor != null:
		if map_editor.closed.is_connected(_close_editor):
			map_editor.closed.disconnect(_close_editor)
		map_editor.queue_free()
		map_editor = null
	if router != null:
		router.set_process_unhandled_input(true)
	if world != null:
		world.visible = true
	if hud != null:
		hud.visible = true


func _capture_editor_shots() -> void:
	shots_mode = false
	_open_editor()
	map_editor.show_showcase()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	map_editor.focus_shot_wide()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("map-editor-overview")
	map_editor.focus_shot_bridge()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("map-editor-bridge")
	var path = map_editor.save_current()
	_dismiss_editor()
	if path == "":
		print("EDITOR SHOT save failed")
		get_tree().quit(1)
		return
	p1_faction = "human"
	p2_faction = "orc"
	ai_profile = "very_easy"
	sandbox_mode = true
	match_map = path
	_start_match(12345, false)
	if sim != null and sim.players.size() > 0:
		sim.players[0].omniscient = true
	for _i in 8:
		sim.step()
	camera.zoom = _zoom_px(22)
	center_camera(Vector2(24 * SimConst.TILE_PX, 26 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("map-editor-ingame")
	get_tree().quit(0)


func _open_skirmish() -> void:
	_close_menu()
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 20
	add_child(menu_layer)
	var panel = Panel.new()
	panel.set_anchor(SIDE_LEFT, 0.5, false)
	panel.set_anchor(SIDE_RIGHT, 0.5, false)
	panel.set_anchor(SIDE_TOP, 0.5, false)
	panel.set_anchor(SIDE_BOTTOM, 0.5, false)
	panel.offset_left = -280
	panel.offset_right = 280
	panel.offset_top = -280
	panel.offset_bottom = 280
	menu_layer.add_child(panel)
	var box = VBoxContainer.new()
	box.set_anchor(SIDE_LEFT, 0.0, false)
	box.set_anchor(SIDE_RIGHT, 1.0, false)
	box.set_anchor(SIDE_TOP, 0.0, false)
	box.set_anchor(SIDE_BOTTOM, 1.0, false)
	box.offset_left = 18
	box.offset_right = -18
	box.offset_top = 16
	box.offset_bottom = -16
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	var title = Label.new()
	title.text = "Shardhold skirmish"
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)
	box.add_child(_menu_label("Your kingdom"))
	menu_race = OptionButton.new()
	_fill_factions(menu_race, false)
	menu_race.focus_mode = Control.FOCUS_NONE
	box.add_child(menu_race)
	box.add_child(_menu_label("Opponent"))
	menu_enemy = OptionButton.new()
	_fill_factions(menu_enemy, false)
	menu_enemy.select(1)
	menu_enemy.focus_mode = Control.FOCUS_NONE
	box.add_child(menu_enemy)
	box.add_child(_menu_label("Map"))
	menu_map = OptionButton.new()
	MapCatalog.fill(menu_map, false)
	menu_map.focus_mode = Control.FOCUS_NONE
	box.add_child(menu_map)
	menu_warn = _menu_label("")
	menu_warn.visible = false
	box.add_child(menu_warn)
	box.add_child(_menu_label("AI difficulty"))
	menu_diff = OptionButton.new()
	menu_diff.add_item("Very Easy", 0)
	menu_diff.add_item("Easy", 1)
	menu_diff.select(0)
	menu_diff.focus_mode = Control.FOCUS_NONE
	box.add_child(menu_diff)
	menu_sandbox = CheckBox.new()
	menu_sandbox.text = "Sandbox: the AI never attacks"
	menu_sandbox.focus_mode = Control.FOCUS_NONE
	box.add_child(menu_sandbox)
	box.add_child(_menu_label("Seed"))
	menu_seed = LineEdit.new()
	menu_seed.text = "12345"
	menu_seed.focus_mode = Control.FOCUS_ALL
	box.add_child(menu_seed)
	var start = Button.new()
	start.text = "Start skirmish"
	start.focus_mode = Control.FOCUS_NONE
	start.pressed.connect(_begin_from_menu)
	box.add_child(start)
	_menu_button(box, "Back", _open_menu)


func _menu_label(text: String) -> Label:
	var lab = Label.new()
	lab.text = text
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return lab


func _close_menu() -> void:
	if menu_layer != null:
		menu_layer.queue_free()
		menu_layer = null


func _menu_panel(half_h: float) -> Panel:
	var panel = Panel.new()
	panel.name = "Panel"
	panel.set_anchor(SIDE_LEFT, 0.5, false)
	panel.set_anchor(SIDE_RIGHT, 0.5, false)
	panel.set_anchor(SIDE_TOP, 0.5, false)
	panel.set_anchor(SIDE_BOTTOM, 0.5, false)
	panel.offset_left = -300
	panel.offset_right = 300
	panel.offset_top = -half_h
	panel.offset_bottom = half_h
	var frame = StyleBoxFlat.new()
	frame.bg_color = Color("16130f")
	frame.border_color = Color("8d7344")
	frame.set_border_width_all(2)
	frame.content_margin_left = 8
	frame.content_margin_right = 8
	frame.content_margin_top = 6
	frame.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", frame)
	menu_layer.add_child(panel)
	return panel


func _menu_box(panel: Panel) -> VBoxContainer:
	var box = VBoxContainer.new()
	box.name = "Box"
	box.set_anchor(SIDE_LEFT, 0.0, false)
	box.set_anchor(SIDE_RIGHT, 1.0, false)
	box.set_anchor(SIDE_TOP, 0.0, false)
	box.set_anchor(SIDE_BOTTOM, 1.0, false)
	box.offset_left = 18
	box.offset_right = -18
	box.offset_top = 16
	box.offset_bottom = -16
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	return box


func _menu_button(box: VBoxContainer, text: String, callback: Callable) -> Button:
	var button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(callback)
	box.add_child(button)
	return button


func _faction_button() -> OptionButton:
	var pick = OptionButton.new()
	_fill_factions(pick, true)
	pick.focus_mode = Control.FOCUS_NONE
	return pick


func _fill_factions(button: OptionButton, short_names: bool) -> void:
	var labels = FACTION_SHORT if short_names else FACTION_LABELS
	for i in FACTION_IDS.size():
		button.add_item(labels[i], i)


func _color_button() -> OptionButton:
	var pick = OptionButton.new()
	var names = ["Blue", "Red", "Green", "Gold", "Purple", "Orange", "Teal", "White"]
	for i in names.size():
		pick.add_item(names[i], i)
	pick.focus_mode = Control.FOCUS_NONE
	return pick


func _open_options() -> void:
	_close_menu()
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 20
	menu_layer.name = "Options"
	add_child(menu_layer)
	var box = _menu_box(_menu_panel(260))
	var title = Label.new()
	title.text = "Options"
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)
	box.add_child(_menu_label("Volumes. Music in audio/music/ replaces the placeholder beds."))
	opt_sliders.clear()
	for bus_name in ["Master", "Music", "SFX", "Voice", "UI"]:
		box.add_child(_menu_label(bus_name))
		var slider = HSlider.new()
		slider.min_value = 0
		slider.max_value = 100
		slider.step = 1
		var current = 80.0
		if audio != null:
			current = audio.bus_linear(bus_name) * 100.0
		slider.value = current
		slider.focus_mode = Control.FOCUS_NONE
		var captured = bus_name
		slider.value_changed.connect(func(v):
			if audio != null:
				audio.set_bus_linear(captured, float(v) / 100.0)
		)
		box.add_child(slider)
		opt_sliders[bus_name] = slider
	_menu_button(box, "Back", _open_menu)


func _open_lan_host() -> void:
	_close_menu()
	if lan != null:
		lan.close()
	lan = LanSession.new()
	lan.refresh_lan_info()
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 20
	menu_layer.name = "LanHost"
	add_child(menu_layer)
	var box = _menu_box(_menu_panel(320))
	var title = Label.new()
	title.text = "Host a LAN game"
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)
	var preview = _menu_label("This computer is %s.\nLAN address %s.\nPlayers who cannot see the game can Join by IP on port %d." % [_computer_name(), _lan_ip_text(lan), LanSession.DEFAULT_PORT])
	preview.name = "HostPreview"
	box.add_child(preview)
	box.add_child(_menu_label("Game name"))
	lan_name = LineEdit.new()
	lan_name.text = _computer_name()
	lan_name.focus_mode = Control.FOCUS_ALL
	box.add_child(lan_name)
	box.add_child(_menu_label("Map"))
	lan_map = OptionButton.new()
	MapCatalog.fill(lan_map, true)
	lan_map.focus_mode = Control.FOCUS_NONE
	box.add_child(lan_map)
	box.add_child(_menu_label("Players"))
	lan_slots = OptionButton.new()
	lan_slots.add_item("2 players", 2)
	lan_slots.add_item("3 players", 3)
	lan_slots.add_item("4 players", 4)
	lan_slots.focus_mode = Control.FOCUS_NONE
	box.add_child(lan_slots)
	host_warn = _menu_label("")
	host_warn.visible = false
	box.add_child(host_warn)
	box.add_child(_menu_label("Your faction"))
	menu_race = _faction_button()
	box.add_child(menu_race)
	box.add_child(_menu_label("Seed"))
	lan_seed = LineEdit.new()
	lan_seed.text = "12345"
	lan_seed.focus_mode = Control.FOCUS_ALL
	box.add_child(lan_seed)
	_menu_button(box, "Host", _confirm_host)
	_menu_button(box, "Back", _open_menu)


func _confirm_host() -> void:
	var players = 2
	if lan_slots != null:
		players = lan_slots.get_selected_id()
	var picked = MapCatalog.choice(lan_map)
	var path = str(picked["path"])
	var label = str(picked["label"])
	var warning = MapCatalog.slot_warning(path, players)
	if warning != "":
		if host_warn != null:
			host_warn.text = warning
			host_warn.visible = true
		_say(warning)
		return
	if host_warn != null:
		host_warn.visible = false
	var parsed = int(lan_seed.text) if lan_seed != null else 12345
	if parsed == 0 and (lan_seed == null or lan_seed.text != "0"):
		parsed = 12345
	var who = lan_name.text if lan_name != null else "Host"
	if not lan.host_lobby(who, label, path, parsed, players, MapCatalog.body_for(path)):
		_say(lan.status)
		return
	lan.pick_faction = _faction_choice(menu_race.get_selected_id() if menu_race != null else 0)
	lan.set_pick(lan.pick_faction, 0, true)
	_show_lobby()


func _open_lan_join() -> void:
	_close_menu()
	if lan != null and (lan.state == "idle" or lan.state == "lobby"):
		lan.close()
		lan = null
	if lan == null:
		lan = LanSession.new()
	_join_sig = "\t"
	lan.listen_for_games()
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 20
	menu_layer.name = "LanJoin"
	add_child(menu_layer)
	var box = _menu_box(_menu_panel(340))
	var title = Label.new()
	title.text = "Join a LAN game"
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)
	var own = _menu_label("This computer: %s" % _lan_ip_text(lan))
	own.name = "OwnIP"
	box.add_child(own)
	var found = Label.new()
	found.name = "Found"
	found.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	found.text = "Searching for games on your network…"
	box.add_child(found)
	var hint = Label.new()
	hint.name = "Hint"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color("e0b15a"))
	box.add_child(hint)
	var scroll = ScrollContainer.new()
	scroll.name = "GameScroll"
	scroll.custom_minimum_size = Vector2(0, 150)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	var list = VBoxContainer.new()
	list.name = "Games"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	box.add_child(_menu_label("Join by IP"))
	lan_ip = LineEdit.new()
	lan_ip.placeholder_text = "192.168.1.20"
	lan_ip.focus_mode = Control.FOCUS_ALL
	box.add_child(lan_ip)
	lan_port = LineEdit.new()
	lan_port.placeholder_text = "Port"
	lan_port.text = "24766"
	lan_port.focus_mode = Control.FOCUS_ALL
	box.add_child(lan_port)
	_menu_button(box, "Join by IP", _confirm_join_manual)
	_menu_button(box, "Back", _leave_browse)


func _confirm_join_manual() -> void:
	var ip = lan_ip.text.strip_edges() if lan_ip != null else ""
	var port = int(lan_port.text) if lan_port != null else LanSession.DEFAULT_PORT
	if ip == "":
		_say("Enter an IP address.")
		return
	if not lan.join_game(ip, port):
		_say(lan.status)
		return
	_show_lobby()


func _join_found(ip: String, port: int) -> void:
	if not lan.join_game(ip, port):
		_say(lan.status)
		return
	_show_lobby()


func _leave_browse() -> void:
	if lan != null and lan.state == "browsing":
		lan.close()
		lan = null
	_open_menu()


func _refresh_lobby_labels() -> void:
	if lan == null or menu_layer == null:
		return
	if menu_layer.name == "LanJoin" or lan.state == "browsing":
		_refresh_join_list()
		return
	if menu_layer.name != "Lobby":
		return
	var status = menu_layer.find_child("Status", true, false)
	if status != null:
		var ping = ""
		if lan.ping_ms > 0:
			ping = "  Ping %d ms." % lan.ping_ms
		status.text = lan.status + ping
	var detail = menu_layer.find_child("HostDetail", true, false)
	if detail != null and lan.is_host:
		detail.text = _hosting_text()
	var slots_lab = menu_layer.find_child("Slots", true, false)
	if slots_lab != null:
		slots_lab.text = _slot_lines()


func _refresh_join_list() -> void:
	var found = menu_layer.find_child("Found", true, false)
	var hint = menu_layer.find_child("Hint", true, false)
	var list = menu_layer.find_child("Games", true, false)
	var own = menu_layer.find_child("OwnIP", true, false)
	if own != null:
		own.text = "This computer: %s" % _lan_ip_text(lan)
	var spin = "|/-\\"
	var frame = int(Time.get_ticks_msec() / 150) % spin.length()
	if found != null:
		if lan.games.is_empty():
			found.text = "%s  Searching for games on your network…" % spin.substr(frame, 1)
		else:
			found.text = "Games on your network"
	if hint != null:
		hint.text = _join_hint()
	if list == null:
		return
	var sig = _games_signature()
	if sig == _join_sig:
		return
	_join_sig = sig
	for child in list.get_children():
		list.remove_child(child)
		child.free()
	for key in lan.games.keys():
		var info = lan.games[key]
		var addr = str(info.get("ip", key))
		var adv = str(info.get("advertised", ""))
		var shown = addr
		if adv != "" and adv != addr:
			shown = "%s (host %s)" % [addr, adv]
		var label = "%s    %s    %s    %d/%d players" % [info["name"], shown, info["map"], info["players"], info["max"]]
		var button = Button.new()
		button.text = label
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_join_found.bind(addr, int(info["port"])))
		list.add_child(button)


func _games_signature() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for key in lan.games.keys():
		var info = lan.games[key]
		parts.append("%s|%s|%s|%s|%s|%s" % [key, info.get("name", ""), info.get("ip", ""), info.get("map", ""), info.get("players", 0), info.get("max", 0)])
	parts.sort()
	return "|".join(parts)


func _join_hint() -> String:
	if lan == null:
		return ""
	if not lan.discover_bound:
		return lan.beacon_note if lan.beacon_note != "" else "Discovery is not listening. Use Join by IP."
	if not lan.games.is_empty():
		return ""
	var waited = Time.get_ticks_msec() - lan.discover_started_msec
	if lan.discover_started_msec == 0 or waited < 10000:
		return ""
	return "No games have appeared. Use Join by IP with the address shown on the host screen. On a Mac, allow Local Network access if macOS asks: System Settings, Privacy & Security, Local Network."


func _hosting_text() -> String:
	var where = _lan_ip_text(lan)
	var cast = "Broadcasting on UDP %d." % LanSession.BEACON_PORT
	if not lan.broadcasting:
		cast = lan.beacon_note if lan.beacon_note != "" else "Not broadcasting."
	return "%s\n%s\nGame port %d\nPlayers %d/%d\n%s" % [lan.game_name, where, lan.listen_port, lan.seated_count(), lan.max_players, cast]


func _slot_lines() -> String:
	var lines: PackedStringArray = PackedStringArray()
	for row in lan.slots:
		var who = str(row.get("name", ""))
		if who == "":
			who = "empty"
		lines.append("Player %d  %s  %s" % [int(row.get("slot", 0)) + 1, who, str(row.get("faction", ""))])
	return "\n".join(lines)


func _lan_ip_text(session: LanSession) -> String:
	if session == null or session.lan_ips.is_empty():
		return "no LAN address found"
	return ", ".join(session.lan_ips)


func _computer_name() -> String:
	if OS.get_name() == "macOS":
		var mac = _read_cmd("/usr/sbin/scutil", PackedStringArray(["--get", "ComputerName"]))
		if mac == "":
			mac = _read_cmd("scutil", PackedStringArray(["--get", "ComputerName"]))
		mac = mac.strip_edges()
		if mac != "":
			return mac
	var env = OS.get_environment("COMPUTERNAME").strip_edges()
	if env != "":
		return env
	var host = _read_cmd("hostname", PackedStringArray(["-s"])).strip_edges()
	if host == "":
		host = OS.get_environment("HOSTNAME").strip_edges()
	if host.find(".") >= 0:
		host = host.split(".")[0]
	if host == "":
		return "Shardhold"
	return host


func _read_cmd(path: String, args: PackedStringArray) -> String:
	var out: Array = []
	OS.execute(path, args, out, true)
	var text = ""
	for line in out:
		text += str(line)
	return text


func _on_host_name_changed(value: String) -> void:
	if lan == null or not lan.is_host:
		return
	var who = value.strip_edges()
	if who == "":
		return
	lan.game_name = who
	lan.player_name = who
	if lan.slots.size() > 0:
		lan.slots[0]["name"] = who
	lan._broadcast_lobby()


func _show_lobby() -> void:
	_close_menu()
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 20
	menu_layer.name = "Lobby"
	add_child(menu_layer)
	var box = _menu_box(_menu_panel(340))
	var title = Label.new()
	title.text = "LAN lobby"
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)
	if lan != null and lan.is_host:
		var hosting = Label.new()
		hosting.name = "Hosting"
		hosting.text = "HOSTING"
		hosting.add_theme_font_size_override("font_size", 28)
		hosting.add_theme_color_override("font_color", Color("d4b06a"))
		box.add_child(hosting)
		var detail = _menu_label(_hosting_text())
		detail.name = "HostDetail"
		box.add_child(detail)
		box.add_child(_menu_label("Game name"))
		var name_edit = LineEdit.new()
		name_edit.name = "HostName"
		name_edit.text = lan.game_name
		name_edit.focus_mode = Control.FOCUS_ALL
		name_edit.text_changed.connect(_on_host_name_changed)
		box.add_child(name_edit)
	var status = Label.new()
	status.name = "Status"
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.text = lan.status if lan != null else ""
	box.add_child(status)
	box.add_child(_menu_label("Map %s. Seed %d. Delay is chosen from ping when the host starts." % [lan.map_label, lan.seed_value]))
	var slots_lab = _menu_label(_slot_lines())
	slots_lab.name = "Slots"
	box.add_child(slots_lab)
	box.add_child(_menu_label("Your faction and color"))
	menu_race = _faction_button()
	if lan != null:
		menu_race.select(_faction_index(lan.pick_faction))
	box.add_child(menu_race)
	var colors = _color_button()
	colors.select(lan.pick_color if lan != null else 0)
	box.add_child(colors)
	var ready = CheckBox.new()
	ready.text = "Ready"
	ready.button_pressed = lan.pick_ready if lan != null else false
	ready.focus_mode = Control.FOCUS_NONE
	box.add_child(ready)
	var push = func():
		if lan == null:
			return
		lan.set_pick(_faction_choice(menu_race.get_selected_id()), colors.selected, ready.button_pressed)
	menu_race.item_selected.connect(func(_i): push.call())
	colors.item_selected.connect(func(_i): push.call())
	ready.toggled.connect(func(_v): push.call())
	if lan != null and lan.is_host:
		_menu_button(box, "Start match", _host_press_start)
	_menu_button(box, "Leave", _leave_lan)


func _host_press_start() -> void:
	if lan == null:
		return
	lan.host_start()
	if lan.state == "playing":
		_start_lan_match()


func _leave_lan() -> void:
	if lan != null:
		lan._send({"k": "bye"})
		lan.close()
		lan = null
	local_slot = 0
	_open_menu()


func _start_lan_match() -> void:
	if lan == null or sim != null:
		return
	_close_menu()
	local_slot = lan.slot
	seed_value = lan.seed_value
	match_map = lan.map_path
	playing_replay = false
	paused = false
	acc = 0.0
	selected.clear()
	var lib = DataLibrary.load_default()
	sim = SimWorld.new(lib, seed_value)
	sim.ai_enabled = false
	sim.open_starts = lan.max_players
	var factions = lan.config_factions()
	for key in factions.keys():
		sim.faction_override[int(key)] = str(factions[key])
	sim.recorder = ReplayLog.new(seed_value, match_map.get_file().get_basename())
	sim.setup(match_map)
	sim.note_replay_setup()
	var colors = lan.config_colors()
	for key in colors.keys():
		var idx = int(colors[key]) % TEAM_COLORS.size()
		var rgb = TEAM_COLORS[idx]
		var pid = int(key)
		if pid >= 0 and pid < sim.players.size():
			sim.players[pid].team_r = int(rgb[0])
			sim.players[pid].team_g = int(rgb[1])
			sim.players[pid].team_b = int(rgb[2])
	lan.attach(sim)
	world.sim = sim
	world.seen_rev = -1
	_center_on_hall(local_slot)
	_say("LAN match. Input delay %d. Ping %d ms." % [lan.input_delay, lan.ping_ms])


func _faction_index(faction_id: String) -> int:
	if faction_id == "orc":
		return 1
	if faction_id == "elf":
		return 2
	if faction_id == "dwarf":
		return 3
	if faction_id == "goblin":
		return 4
	return 0


func _update_cursor() -> void:
	if sprites_ready() == false:
		return
	var mode = "cursor_pointer"
	if sim != null and not selected.is_empty() and arming == "":
		var hit = _entity_at(hover_tile) if hover_tile != Vector2i(-99999, -99999) else null
		if hit != null and hit.kind == SimEntity.Kind.RESOURCE:
			mode = "cursor_gather"
		elif hit != null and hit.owner >= 0 and hit.owner != local_slot:
			mode = "cursor_attack"
		else:
			mode = "cursor_move"
	if mode == cursor_mode:
		return
	cursor_mode = mode
	var lib = SpriteLib.get_shared()
	var tex = ImageTexture.create_from_image(lib.cursor_image(mode))
	Input.set_custom_mouse_cursor(tex, Input.CURSOR_ARROW, lib.cursor_hotspot(mode))


func sprites_ready() -> bool:
	return SpriteLib.shared != null or true


func _entity_at(tile: Vector2i):
	if sim == null:
		return null
	for e in sim.entities:
		if not e.alive:
			continue
		if e.kind == SimEntity.Kind.UNIT:
			if e.in_tunnel:
				continue
			if e.x / SimConst.FP == tile.x and e.y / SimConst.FP == tile.y:
				return e
		elif tile.x >= e.tile_x and tile.y >= e.tile_y and tile.x < e.tile_x + e.fw and tile.y < e.tile_y + e.fh:
			return e
	return null


static func faction_id_for_item(item_id: int) -> String:
	if item_id < 0 or item_id >= FACTION_IDS.size():
		return "human"
	return FACTION_IDS[item_id]


func _faction_choice(which: int) -> String:
	return faction_id_for_item(which)


func _begin_from_menu() -> void:
	p1_faction = _faction_choice(menu_race.get_selected_id())
	p2_faction = _faction_choice(menu_enemy.get_selected_id())
	var picked = MapCatalog.choice(menu_map)
	var warning = MapCatalog.slot_warning(str(picked["path"]), 2)
	if warning != "":
		if menu_warn != null:
			menu_warn.text = warning
			menu_warn.visible = true
		return
	if menu_warn != null:
		menu_warn.visible = false
	match_map = str(picked["path"])
	menu_slots = 2
	ai_profile = "easy" if menu_diff.selected == 1 else "very_easy"
	sandbox_mode = menu_sandbox.button_pressed
	var parsed = int(menu_seed.text)
	if parsed == 0 and menu_seed.text != "0":
		parsed = 12345
	if menu_layer != null:
		menu_layer.queue_free()
		menu_layer = null
	_start_match(parsed, true)


func _capture_menu_then_match() -> void:
	shots_mode = false
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	_open_options()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-options")
	if lan != null:
		lan.close()
	lan = LanSession.new()
	lan.player_name = "Don"
	lan.host_lobby("Don's gate", "River skirmish", MAP, 12345, 2)
	lan.pick_faction = "human"
	lan.set_pick("human", 0, true)
	_show_lobby()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-lan-lobby")
	lan.close()
	lan = null
	_close_menu()
	both_ai = false
	ai_profile = "easy"
	sandbox_mode = false
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	_start_match(12345, false)
	_seed_base_shot()
	for i in 8:
		sim.step()
	camera.zoom = _shot_zoom(1.15)
	_center_on_hall(0)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-base")
	_seed_battle_shot()
	for i in 90:
		sim.step()
	camera.zoom = _shot_zoom(1.35)
	center_camera(Vector2(24 * SimConst.TILE_PX, 30 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-battle")
	get_tree().quit(0)


func _capture_path_shots() -> void:
	shots_mode = false
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	ai_profile = "very_easy"
	sandbox_mode = false
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	var ids: Array = []
	for y in [22, 23, 24]:
		var west = sim.debug_spawn(0, "human_shieldman", 26, y)
		if west != null:
			ids.append(west.id)
	for i in 12:
		var east = sim.debug_spawn(0, "human_shieldman", 36 + (i % 3), 28 + i / 3)
		if east != null:
			ids.append(east.id)
	selected = ids.duplicate()
	for _fog in 2:
		sim.step()
	preview_lock = true
	hover_tile = Vector2i(44, 30)
	_refresh_move_preview()
	camera.zoom = _shot_zoom(1.05)
	center_camera(Vector2(34 * SimConst.TILE_PX, 28 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-move-preview")
	var goals = move_preview.duplicate(true)
	move_preview = []
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 44, 30, "", 1, goals)
	_flash_goals(goals)
	var west_ids = ids.slice(0, 3)
	while sim.tick < 1400:
		sim.step()
		var on_gap = 0
		for id in west_ids:
			var e = sim.entity_by_id(int(id))
			if e == null:
				continue
			var tx = e.x / SimConst.FP
			var ty = e.y / SimConst.FP
			if tx >= 30 and tx <= 32 and ty >= 28 and ty <= 33:
				on_gap += 1
		if on_gap >= 2:
			break
	camera.zoom = _shot_zoom(1.15)
	center_camera(Vector2(32 * SimConst.TILE_PX, 30 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-split-gap")
	get_tree().quit(0)


func _capture_phase4d() -> void:
	shots_mode = false
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	ai_profile = "very_easy"
	sandbox_mode = false
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	for _fog in 2:
		sim.step()
	var tower = sim.debug_spawn_building(0, "human_watchtower", 48, 36)
	sim.debug_spawn_building(0, "human_lumber_mill", 42, 32)
	sim.issue(0, SimCommand.Type.UPGRADE, [tower.id], 0, 0, 0, "human_arrow_tower", 1)
	for _i in 140:
		sim.step()
	selected = [tower.id]
	camera.zoom = _shot_zoom(1.6)
	center_camera(Vector2(48 * SimConst.TILE_PX, 36 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-upgrade-bar")
	var guard = sim.debug_spawn_building(0, "human_arrow_tower", 48, 44)
	var victim = sim.debug_spawn(1, "orc_ravager", 52, 44)
	for _j in 8:
		sim.step()
		var flying = false
		for e in sim.entities:
			if e.alive and e.kind == SimEntity.Kind.PROJECTILE and e.target_id == victim.id:
				flying = true
		if flying:
			break
	selected = [guard.id]
	center_camera(Vector2(50 * SimConst.TILE_PX, 44 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-guard-shot")
	var smith = sim.debug_spawn_building(0, "human_blacksmith", 16, 46)
	selected = [smith.id]
	sim.issue(0, SimCommand.Type.RESEARCH, [smith.id], 0, 0, 0, "melee_weapons", 1)
	for _k in 220:
		sim.step()
	forced_tip = "melee_weapons"
	if hud != null:
		hud.sync(self)
	camera.zoom = _shot_zoom(1.15)
	center_camera(Vector2(18 * SimConst.TILE_PX, 48 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-smith-tip")
	forced_tip = ""
	var ids: Array = []
	for y in [28, 29, 30]:
		var man = sim.debug_spawn(0, "human_shieldman", 36, y)
		if man != null:
			ids.append(man.id)
	for y in [28, 29]:
		var bow = sim.debug_spawn(0, "human_longbowman", 34, y)
		if bow != null:
			ids.append(bow.id)
	selected = ids.duplicate()
	preview_lock = true
	hover_tile = Vector2i(48, 29)
	_refresh_move_preview()
	camera.zoom = _shot_zoom(1.2)
	center_camera(Vector2(44 * SimConst.TILE_PX, 29 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-formation-front")
	get_tree().quit(0)


func _capture_gather_shots() -> void:
	shots_mode = false
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	ai_profile = "very_easy"
	sandbox_mode = true
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	for _i in 2:
		sim.step()
	hide_chrome = true
	if hud != null:
		hud.visible = false
	var gold = _nearest_resource(SimConst.RES_GOLD, Vector2i(16, 40))
	var tree = _nearest_resource(SimConst.RES_TIMBER, Vector2i(gold.tile_x, gold.tile_y)) if gold != null else null
	if gold == null or tree == null:
		get_tree().quit(1)
		return
	for e in sim.entities:
		if e.kind == SimEntity.Kind.UNIT:
			e.hp = 0
			e.alive = false
	sim._remove_dead()
	_park_workers(0, "human_peasant", gold, 3)
	_park_workers(1, "orc_drudge", tree, 3)
	for _n in 8:
		sim.step()
	var mid_x = (gold.tile_x + tree.tile_x) * 0.5
	var mid_y = (gold.tile_y + tree.tile_y) * 0.5
	var span = maxi(absi(gold.tile_x - tree.tile_x), absi(gold.tile_y - tree.tile_y))
	var zoom = 1.6 if span > 10 else 2.2
	camera.zoom = _shot_zoom(zoom)
	center_camera(Vector2(mid_x * SimConst.TILE_PX, mid_y * SimConst.TILE_PX))
	for i in 8:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_save_named("gather-work-%d" % i)
		await get_tree().create_timer(0.1).timeout
	get_tree().quit(0)


func _nearest_resource(kind: int, around: Vector2i):
	var best = null
	var best_d = 1 << 30
	for e in sim.entities:
		if not e.alive or e.kind != SimEntity.Kind.RESOURCE or e.resource_type != kind:
			continue
		var d = absi(e.tile_x - around.x) + absi(e.tile_y - around.y)
		if d < best_d:
			best = e
			best_d = d
	return best


func _park_workers(owner: int, type_id: String, node: SimEntity, count: int) -> void:
	var spots: Array = []
	for y in range(node.tile_y - 1, node.tile_y + node.fh + 1):
		for x in range(node.tile_x - 1, node.tile_x + node.fw + 1):
			var inside = x >= node.tile_x and x < node.tile_x + node.fw and y >= node.tile_y and y < node.tile_y + node.fh
			if inside or not sim.is_walkable(x, y):
				continue
			spots.append(Vector2i(x, y))
	var n = 0
	for spot in spots:
		if n >= count:
			break
		var u = sim.debug_spawn(owner, type_id, spot.x, spot.y)
		if u == null:
			continue
		u.order = SimEntity.Order.GATHER
		u.target_id = node.id
		u.cargo = 0
		n += 1


func _capture_ranged_shots() -> void:
	shots_mode = false
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	ai_profile = "very_easy"
	sandbox_mode = true
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	for _i in 2:
		sim.step()
	hide_chrome = true
	if hud != null:
		hud.visible = false
	var hall = null
	for e in sim.entities:
		if e.alive and e.owner == 1 and e.role == "town_hall":
			hall = e
			break
	if hall == null:
		get_tree().quit(1)
		return
	var throwers: Array = []
	for i in 3:
		var u = sim.debug_spawn(1, "orc_axe_thrower", hall.tile_x + i, hall.tile_y + hall.fh)
		if u != null:
			throwers.append(u.id)
	var bows: Array = []
	for i in 2:
		var b = sim.debug_spawn(0, "human_longbowman", hall.tile_x + 1 + i, hall.tile_y - 2)
		if b != null:
			b.damage = 0
			bows.append(b.id)
	var keep = {}
	for id in throwers:
		keep[id] = true
	for id in bows:
		keep[id] = true
	for e in sim.entities:
		if e.kind == SimEntity.Kind.UNIT and not keep.has(e.id):
			e.hp = 0
			e.alive = false
	sim._remove_dead()
	if not throwers.is_empty() and not bows.is_empty():
		sim.issue(1, SimCommand.Type.ATTACK, throwers, bows[0], 0, 0, "", 1)
		sim.issue(0, SimCommand.Type.ATTACK, bows, throwers[0], 0, 0, "", 1)
	for _n in 16:
		sim.step()
	camera.zoom = _shot_zoom(2.1)
	center_camera(Vector2((hall.tile_x + 2) * SimConst.TILE_PX, (hall.tile_y + 2) * SimConst.TILE_PX))
	for i in 8:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_save_named("ranged-fight-%d" % i)
		await get_tree().create_timer(0.08).timeout
	get_tree().quit(0)


func _capture_lan_ui() -> void:
	shots_mode = false
	_open_lan_host()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("lan-host-setup")
	_confirm_host()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("lan-hosting")
	if lan != null:
		lan.close()
		lan = null
	_open_lan_join()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("lan-searching")
	if lan != null:
		lan.games["192.168.1.20"] = {
			"ip": "192.168.1.20",
			"name": "Don's Mac",
			"map": "River skirmish",
			"players": 1,
			"max": 2,
			"port": 24766,
			"seen": Time.get_ticks_msec(),
			"advertised": "192.168.1.20",
		}
		_join_sig = "\t"
		_refresh_lobby_labels()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("lan-games-list")
	if lan != null:
		lan.games.clear()
		lan.discover_started_msec = Time.get_ticks_msec() - 12000
		_join_sig = "\t"
		_refresh_lobby_labels()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("lan-search-hint")
	if lan != null:
		lan.close()
	get_tree().quit(0)


func _capture_showcase() -> void:
	shots_mode = false
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	ai_profile = "very_easy"
	sandbox_mode = true
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	for _i in 3:
		sim.step()
	hide_chrome = true
	if hud != null:
		hud.visible = false
	var origin = _grass_patch(14, 18)
	_place_lineup(origin)
	camera.zoom = _shot_zoom(1.15)
	center_camera(Vector2((origin.x + 8) * SimConst.TILE_PX, (origin.y + 8) * SimConst.TILE_PX))
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("lineup-races")
	camera.zoom = _shot_zoom(2.4)
	center_camera(Vector2((origin.x + 3) * SimConst.TILE_PX, (origin.y + 16) * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("mirror-footmen")
	var walkers: Array = []
	for e in sim.entities:
		if e.alive and e.owner == 0 and e.type_id == "human_shieldman":
			walkers.append(e.id)
	if walkers.size() > 0:
		sim.issue(0, SimCommand.Type.MOVE, walkers, 0, origin.x + 1, origin.y + 17, "", 1)
	for _step in 25:
		sim.step()
	for i in 8:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_save_named("footman-walk-%d" % i)
		await get_tree().create_timer(0.1).timeout
	var attacker = walkers[0] if walkers.size() > 0 else 0
	var foe = null
	if attacker != 0:
		var walker = sim.entity_by_id(attacker)
		if walker != null:
			foe = sim.debug_spawn(1, "orc_ravager", walker.x / SimConst.FP + 1, walker.y / SimConst.FP)
	if foe != null and attacker != 0:
		sim.issue(0, SimCommand.Type.ATTACK, [attacker], foe.id, 0, 0, "", 1)
		for _step in 30:
			sim.step()
		center_camera(_unit_px_of(attacker))
		for i in 4:
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			_save_named("footman-attack-%d" % i)
			await get_tree().create_timer(0.1).timeout
	if attacker != 0:
		center_camera(_unit_px_of(attacker))
		sim.debug_remove(attacker)
		for i in 6:
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			_save_named("footman-death-%d" % i)
			await get_tree().create_timer(0.12).timeout
	get_tree().quit(0)


func _unit_px_of(id: int) -> Vector2:
	var e = sim.entity_by_id(id)
	if e == null:
		return camera.position
	return Vector2(float(e.x) / float(SimConst.FP) * SimConst.TILE_PX, float(e.y) / float(SimConst.FP) * SimConst.TILE_PX)


func _grass_patch(w: int, h: int) -> Vector2i:
	var best = Vector2i(4, 8)
	var best_score = -1
	for y in range(2, sim.map_h - h - 1):
		for x in range(2, sim.map_w - w - 1):
			var score = 0
			for yy in h:
				for xx in w:
					if _shot_tile_open(x + xx, y + yy):
						score += 1
			if score == w * h:
				return Vector2i(x, y)
			if score > best_score:
				best_score = score
				best = Vector2i(x, y)
	print("GRASS partial ", best, " ", best_score, "/", w * h)
	return best


func _shot_tile_open(x: int, y: int) -> bool:
	if x < 1 or y < 1 or x >= sim.map_w - 1 or y >= sim.map_h - 1:
		return false
	if int(sim.terrain[y * sim.map_w + x]) != SimConst.TILE_GRASS:
		return false
	for e in sim.entities:
		if not e.alive:
			continue
		if e.kind == SimEntity.Kind.UNIT:
			continue
		if x >= e.tile_x and y >= e.tile_y and x < e.tile_x + e.fw and y < e.tile_y + e.fh:
			return false
	return true


func _place_lineup(origin: Vector2i) -> void:
	var x = origin.x
	var y = origin.y
	sim.debug_spawn_building(0, "human_town_hall", x, y)
	sim.debug_spawn_building(0, "human_barracks", x + 5, y)
	sim.debug_spawn_building(0, "human_farm", x + 5, y + 4)
	var archery = sim.debug_spawn_building(0, "human_archery", x + 9, y)
	if archery != null:
		archery.hp = int(archery.hp_max * 0.3)
	sim.debug_spawn_building(1, "orc_town_hall", x + 9, y + 6)
	var raising = sim.debug_spawn_building(1, "orc_barracks", x, y + 6)
	if raising != null:
		raising.complete = false
		raising.build_time = 100
		raising.progress = 45
	sim.debug_spawn_building(1, "orc_farm", x + 5, y + 8)
	sim.debug_spawn_building(1, "orc_archery", x + 5, y + 11)
	sim.debug_spawn(0, "human_peasant", x + 1, y + 14)
	var carrier = sim.debug_spawn(0, "human_peasant", x + 2, y + 14)
	if carrier != null:
		carrier.cargo = 8
		carrier.cargo_type = SimConst.RES_GOLD
	sim.debug_spawn(0, "human_shieldman", x + 1, y + 15)
	sim.debug_spawn(0, "human_shieldman", x + 2, y + 15)
	sim.debug_spawn(1, "human_shieldman", x + 4, y + 15)
	sim.debug_spawn(0, "human_longbowman", x + 3, y + 16)
	sim.debug_spawn(1, "orc_drudge", x + 6, y + 15)
	sim.debug_spawn(1, "orc_ravager", x + 7, y + 15)
	sim.debug_spawn(1, "orc_axe_thrower", x + 8, y + 15)
	for _i in 2:
		sim.step()


func _base_slots() -> Array:
	return [
		["watchtower", 0, 0],
		["arrow_tower", 2, 0],
		["bombard_tower", 4, 0],
		["arcane_tower", 6, 0],
		["town_hall", 0, 3],
		["keep", 6, 3],
		["citadel", 12, 3],
		["barracks", 0, 9],
		["archery", 5, 9],
		["stable", 10, 9],
		["mage_tower", 15, 8],
		["farm", 0, 14],
		["lumber_mill", 5, 14],
		["blacksmith", 10, 14],
		["temple", 15, 14],
		["market", 0, 19],
		["storehouse", 5, 19],
		["siege", 10, 19],
		["elite_hall", 15, 19],
	]


func _spawn_building_at(player: int, building_id: String, tx: int, ty: int):
	if tx < 2 or ty < 2 or not sim.can_place(player, building_id, tx, ty):
		return null
	return sim.debug_spawn_building(player, building_id, tx, ty)


func _spiral_building(player: int, building_id: String, origin: Vector2i, radius: int):
	var built = _spawn_building_at(player, building_id, origin.x, origin.y)
	if built != null:
		return built
	for r in range(1, radius + 1):
		for y in range(origin.y - r, origin.y + r + 1):
			for x in range(origin.x - r, origin.x + r + 1):
				if absi(x - origin.x) != r and absi(y - origin.y) != r:
					continue
				built = _spawn_building_at(player, building_id, x, y)
				if built != null:
					return built
	return null


func _focus_buildings(buildings: Array) -> Vector2:
	var min_x = 999
	var min_y = 999
	var max_x = 0
	var max_y = 0
	for e in buildings:
		min_x = mini(min_x, e.tile_x)
		min_y = mini(min_y, e.tile_y)
		max_x = maxi(max_x, e.tile_x + e.fw)
		max_y = maxi(max_y, e.tile_y + e.fh)
	# Roofs and spires stand above the footprint, so bias the frame north.
	var cx = (float(min_x + max_x) * 0.5) * SimConst.TILE_PX
	var cy = (float(min_y + max_y) * 0.5) * SimConst.TILE_PX - 48.0 * float(SimConst.VISUAL_SCALE)
	return Vector2(cx, cy)


func _plant_base(player: int, faction_id: String, prefer: Vector2i) -> Vector2:
	var faction = sim.lib.faction(faction_id)
	if faction == null:
		return Vector2.ZERO
	var placed: Array = []
	var mage = null
	for row in _base_slots():
		var role = str(row[0])
		var bid = str(faction.buildings_by_role.get(role, ""))
		var origin = Vector2i(prefer.x + int(row[1]), prefer.y + int(row[2]))
		var built = _spiral_building(player, bid, origin, 10)
		if built == null:
			push_error("No tile for " + bid)
			continue
		placed.append(built)
		if role == "mage_tower":
			mage = built
		print("PLACED ", bid, " ", built.tile_x, ",", built.tile_y, " ", built.fw, "x", built.fh)
	var soldier = "human_shieldman" if faction_id == "human" else "orc_ravager"
	if mage != null:
		var ahead = _spiral_unit(player, soldier, mage.tile_x + mage.fw / 2, mage.tile_y + mage.fh)
		var behind = _spiral_unit(player, soldier, mage.tile_x + mage.fw / 2, mage.tile_y - 1)
		if ahead != null:
			ahead.auto_acquire = false
		if behind != null:
			behind.auto_acquire = false
	if placed.is_empty():
		push_error("No open ground for the " + faction_id + " base")
		return Vector2.ZERO
	return _focus_buildings(placed)


func _spiral_unit(player: int, type_id: String, tx: int, ty: int):
	for r in range(0, 4):
		for y in range(ty - r, ty + r + 1):
			for x in range(tx - r, tx + r + 1):
				if r > 0 and absi(x - tx) != r and absi(y - ty) != r:
					continue
				if not sim.is_walkable(x, y):
					continue
				var unit = sim.debug_spawn(player, type_id, x, y)
				if unit != null:
					return unit
	return null


## Same tiles on screen before and after the 2x switch.
## 32 screen px/tile is the old default view. 64 is native painted art.
func _zoom_px(screen_px_per_tile: float) -> Vector2:
	var z = screen_px_per_tile / float(SimConst.TILE_PX)
	return Vector2(z, z)


## Capture zooms were chosen on the 32 px grid. Scale them so the same tiles stay in frame.
func _shot_zoom(z: float) -> Vector2:
	return Vector2(z, z) * (float(SimConst.ART_PX) / float(SimConst.TILE_PX))


func _gallery_hall(player: int) -> SimEntity:
	var best: SimEntity = null
	for e in sim.entities:
		if not e.alive or e.owner != player or e.kind != SimEntity.Kind.BUILDING:
			continue
		if not str(e.type_id).ends_with("town_hall"):
			continue
		if best == null:
			best = e
			continue
		# The planted gallery sits opposite the match's starting hall.
		if player == 0 and e.tile_x > best.tile_x:
			best = e
		elif player == 1 and e.tile_x < best.tile_x:
			best = e
	return best


func _capture_scale_stills() -> void:
	shots_mode = false
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	ai_profile = "very_easy"
	sandbox_mode = true
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	sim.step()
	paused = true
	hide_chrome = true
	if hud != null:
		hud.visible = false
	var human_at = _plant_base(0, "human", Vector2i(41, 28))
	var orc_at = _plant_base(1, "orc", Vector2i(10, 8))
	var vp = get_viewport().get_visible_rect().size
	get_viewport().warp_mouse(vp * 0.5)
	var tag = scale_stills
	camera.zoom = _zoom_px(32.0)
	center_camera(human_at)
	await get_tree().process_frame
	center_camera(human_at)
	await RenderingServer.frame_post_draw
	_save_named("%s-wide-human" % tag)
	center_camera(orc_at)
	await get_tree().process_frame
	center_camera(orc_at)
	await RenderingServer.frame_post_draw
	_save_named("%s-wide-orc" % tag)
	var human_hall = _gallery_hall(0)
	var orc_hall = _gallery_hall(1)
	camera.zoom = _zoom_px(64.0)
	if human_hall != null:
		var at = _sprite_focus(human_hall)
		center_camera(at)
		await get_tree().process_frame
		center_camera(at)
		await RenderingServer.frame_post_draw
		_save_named("%s-close-human-hall" % tag)
	if orc_hall != null:
		var at2 = _sprite_focus(orc_hall)
		center_camera(at2)
		await get_tree().process_frame
		center_camera(at2)
		await RenderingServer.frame_post_draw
		_save_named("%s-close-orc-hall" % tag)
	if tag == "after":
		await _pan_bases(human_at, orc_at, _zoom_px(64.0))
	get_tree().quit(0)


## In-game 1:1 stills of the enlarged Orc foot units beside Humans, with
## selection rings, health bars, and the HUD portrait.
func _capture_orc_size_shots() -> void:
	shots_mode = false
	p1_faction = "orc"
	p2_faction = "human"
	match_map = MAP
	ai_profile = "very_easy"
	sandbox_mode = true
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	sim.step()
	paused = true
	hide_chrome = false
	if hud != null:
		hud.visible = true
	for e in sim.entities:
		if e.kind == SimEntity.Kind.UNIT:
			e.hp = 0
			e.alive = false
	sim._remove_dead()
	var humans: Array = []
	var orcs: Array = []
	var human_ids = ["human_peasant", "human_shieldman", "human_longbowman", "human_cleric"]
	var orc_ids = ["orc_drudge", "orc_ravager", "orc_spearbiter", "orc_axe_thrower", "orc_bone_shaman", "orc_war_drummer", "orc_ogre_brute"]
	for i in human_ids.size():
		var h = sim.debug_spawn(1, str(human_ids[i]), 16 + i * 2, 47)
		if h != null:
			humans.append(h.id)
			h.hp = maxi(1, int(h.hp_max * 0.55))
	for i in orc_ids.size():
		var o = sim.debug_spawn(0, str(orc_ids[i]), 14 + i * 2, 50)
		if o != null:
			orcs.append(o.id)
			if i % 2 == 0:
				o.hp = maxi(1, int(o.hp_max * 0.42))
	selected = orcs.duplicate()
	selected.append_array(humans)
	camera.zoom = Vector2.ONE
	var focus = Vector2(20.0 * SimConst.TILE_PX, 51.4 * SimConst.TILE_PX)
	center_camera(focus)
	await get_tree().process_frame
	center_camera(focus)
	if hud != null:
		hud.sync(self)
	await RenderingServer.frame_post_draw
	_save_named("orc-size-lineup")
	# Battle: two lines meeting, some wounded, a mixed selection.
	for e in sim.entities:
		if e.kind == SimEntity.Kind.UNIT:
			e.hp = 0
			e.alive = false
	sim._remove_dead()
	var fight_h: Array = []
	var fight_o: Array = []
	for i in 4:
		var hs = sim.debug_spawn(1, "human_shieldman", 16 + i * 2, 47)
		var hb = sim.debug_spawn(1, "human_longbowman", 17 + i * 2, 46)
		if hs != null:
			fight_h.append(hs.id)
		if hb != null:
			fight_h.append(hb.id)
	for i in 3:
		var rav = sim.debug_spawn(0, "orc_ravager", 16 + i * 2, 50)
		var spear = sim.debug_spawn(0, "orc_spearbiter", 17 + i * 2, 51)
		if rav != null:
			fight_o.append(rav.id)
		if spear != null:
			fight_o.append(spear.id)
	var ogre = sim.debug_spawn(0, "orc_ogre_brute", 23, 50)
	var shaman = sim.debug_spawn(0, "orc_bone_shaman", 14, 51)
	var drum = sim.debug_spawn(0, "orc_war_drummer", 25, 51)
	if ogre != null:
		fight_o.append(ogre.id)
	if shaman != null:
		fight_o.append(shaman.id)
	if drum != null:
		fight_o.append(drum.id)
	if not fight_h.is_empty() and not fight_o.is_empty():
		sim.issue(1, SimCommand.Type.ATTACK, fight_h, fight_o[0], 0, 0, "", 1)
		sim.issue(0, SimCommand.Type.ATTACK, fight_o, fight_h[0], 0, 0, "", 1)
	paused = false
	for _n in 18:
		sim.step()
	paused = true
	selected = []
	if fight_o.size() > 1:
		selected.append(fight_o[0])
		selected.append(fight_o[1])
	if ogre != null and ogre.alive:
		selected.append(ogre.id)
	if not fight_h.is_empty():
		selected.append(fight_h[0])
		if fight_h.size() > 1:
			selected.append(fight_h[1])
	camera.zoom = Vector2.ONE
	var battle_at = Vector2(20.0 * SimConst.TILE_PX, 51.4 * SimConst.TILE_PX)
	center_camera(battle_at)
	await get_tree().process_frame
	center_camera(battle_at)
	if hud != null:
		hud.sync(self)
	await RenderingServer.frame_post_draw
	_save_named("orc-size-battle")
	if ogre != null and ogre.alive:
		selected = [ogre.id]
		if hud != null:
			hud.sync(self)
		center_camera(battle_at)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_save_named("orc-size-portrait")
	get_tree().quit(0)


## Bias up so a tall roof stays in frame. The 48px nudge was tuned on the 32px grid.
func _sprite_focus(e: SimEntity) -> Vector2:
	var s = float(SimConst.VISUAL_SCALE)
	var px = (e.tile_x + e.fw * 0.5) * SimConst.TILE_PX
	var py = (e.tile_y + e.fh * 0.5) * SimConst.TILE_PX - 48.0 * s
	return Vector2(px, py)


func _pan_bases(human_at: Vector2, orc_at: Vector2, zoom: Vector2) -> void:
	camera.zoom = zoom
	var vp = get_viewport().get_visible_rect().size
	DirAccess.make_dir_recursive_absolute("/tmp/shardhold-pan")
	var hold = 10
	var travel = 48
	var frames = hold + travel + hold
	for i in frames:
		var t = 0.0
		if i >= hold and i < hold + travel:
			var u = float(i - hold) / float(travel - 1)
			t = u * u * (3.0 - 2.0 * u)
		elif i >= hold + travel:
			t = 1.0
		var at = human_at.lerp(orc_at, t)
		get_viewport().warp_mouse(vp * 0.5)
		center_camera(at)
		await get_tree().create_timer(1.0 / 12.0).timeout
		center_camera(at)
		await RenderingServer.frame_post_draw
		var img = get_viewport().get_texture().get_image()
		img.save_png("/tmp/shardhold-pan/%04d.png" % i)
	print("PAN frames ", frames)


func _capture_painted_bases() -> void:
	shots_mode = false
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	ai_profile = "very_easy"
	sandbox_mode = true
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	sim.step()
	paused = true
	hide_chrome = true
	if hud != null:
		hud.visible = false
	# East meadow holds one organized base. The other faction takes the north-west grass.
	var human_at = _plant_base(0, "human", Vector2i(41, 28))
	var orc_at = _plant_base(1, "orc", Vector2i(10, 8))
	var vp = get_viewport().get_visible_rect().size
	get_viewport().warp_mouse(vp * 0.5)
	camera.zoom = _shot_zoom(0.78)
	center_camera(human_at)
	await get_tree().process_frame
	center_camera(human_at)
	await get_tree().create_timer(0.45).timeout
	await RenderingServer.frame_post_draw
	_save_named("human-base")
	center_camera(orc_at)
	await get_tree().process_frame
	center_camera(orc_at)
	await get_tree().create_timer(0.35).timeout
	await RenderingServer.frame_post_draw
	_save_named("orc-base")
	DirAccess.make_dir_recursive_absolute("/tmp/shardhold-pan")
	var hold = 14
	var travel = 36
	var frames = hold + travel + hold
	for i in frames:
		var t = 0.0
		if i >= hold and i < hold + travel:
			var u = float(i - hold) / float(travel - 1)
			t = u * u * (3.0 - 2.0 * u)
		elif i >= hold + travel:
			t = 1.0
		var at = human_at.lerp(orc_at, t)
		get_viewport().warp_mouse(vp * 0.5)
		center_camera(at)
		await get_tree().create_timer(1.0 / 12.0).timeout
		center_camera(at)
		await RenderingServer.frame_post_draw
		var img = get_viewport().get_texture().get_image()
		img.save_png("/tmp/shardhold-pan/%04d.png" % i)
	print("PAN frames ", frames)
	get_tree().quit(0)


func _capture_review_shots() -> void:
	shots_mode = false
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	ai_profile = "very_easy"
	sandbox_mode = true
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	for _i in 2:
		sim.step()
	hide_chrome = true
	if hud != null:
		hud.visible = false
	# Painted buildings around the two starting halls. Sandbox so the AI does not march off.
	sim.debug_spawn_building(0, "human_farm", 11, 46)
	sim.debug_spawn_building(0, "human_barracks", 11, 50)
	sim.debug_spawn_building(0, "human_archery", 11, 42)
	sim.debug_spawn(0, "human_shieldman", 4, 50)
	sim.debug_spawn(0, "human_shieldman", 5, 50)
	sim.debug_spawn(0, "human_longbowman", 4, 51)
	sim.debug_spawn(0, "human_longbowman", 3, 51)
	sim.debug_spawn_building(1, "orc_farm", 48, 8)
	sim.debug_spawn_building(1, "orc_barracks", 48, 11)
	sim.debug_spawn_building(1, "orc_archery", 56, 12)
	sim.debug_spawn(1, "orc_ravager", 46, 14)
	sim.debug_spawn(1, "orc_ravager", 47, 15)
	sim.debug_spawn(1, "orc_axe_thrower", 57, 16)
	sim.debug_spawn(1, "orc_axe_thrower", 58, 15)
	var carriers = 0
	for e in sim.entities:
		if not e.alive or e.owner != 1 or e.type_id != "orc_drudge":
			continue
		if carriers == 0:
			e.cargo = 8
			e.cargo_type = SimConst.RES_GOLD
		elif carriers == 1:
			e.cargo = 8
			e.cargo_type = SimConst.RES_TIMBER
		carriers += 1
		if carriers >= 2:
			break
	camera.zoom = _shot_zoom(1.05)
	center_camera(Vector2(20 * SimConst.TILE_PX, 46 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-human-base")
	center_camera(Vector2(45 * SimConst.TILE_PX, 14 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-orc-base")
	camera.zoom = _shot_zoom(0.85)
	center_camera(Vector2(26 * SimConst.TILE_PX, 30 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-forest-shore")
	var haul_a = sim.debug_spawn(0, "human_peasant", 7, 40)
	var haul_b = sim.debug_spawn(0, "human_peasant", 10, 40)
	var haul_c = sim.debug_spawn(0, "human_peasant", 7, 42)
	var haul_d = sim.debug_spawn(0, "human_peasant", 10, 42)
	if haul_a != null:
		haul_a.cargo = 10
		haul_a.cargo_type = SimConst.RES_GOLD
	if haul_b != null:
		haul_b.cargo = 10
		haul_b.cargo_type = SimConst.RES_GOLD
	if haul_d != null:
		haul_d.cargo = 10
		haul_d.cargo_type = SimConst.RES_STONE
	camera.zoom = _shot_zoom(1.8)
	center_camera(Vector2(9 * SimConst.TILE_PX, 41 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-gold-mine")
	get_tree().quit(0)


func _capture_terrain_shots() -> void:
	shots_mode = false
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	ai_profile = "very_easy"
	sandbox_mode = true
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	for _i in 2:
		sim.step()
	hide_chrome = true
	if hud != null:
		hud.visible = false
	# Forest edge, rock field, and the road between the two starts. Same frames
	# before and after the terrain pass so the outline and the road can be compared.
	await _snap_terrain(Vector2(21, 38), 2.05, "terrain-forest")
	await _snap_terrain(Vector2(41, 23), 2.15, "terrain-rocks")
	await _snap_terrain(Vector2(32, 30), 0.48, "terrain-road")
	get_tree().quit(0)


func _snap_terrain(tile: Vector2, zoom: float, stem: String) -> void:
	camera.zoom = _shot_zoom(zoom)
	center_camera(Vector2(tile.x * SimConst.TILE_PX, tile.y * SimConst.TILE_PX))
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named(stem)


func _capture_art_shots() -> void:
	shots_mode = false
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	ai_profile = "very_easy"
	sandbox_mode = false
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	for _i in 2:
		sim.step()
	hide_chrome = true
	if hud != null:
		hud.visible = false
	camera.zoom = _shot_zoom(0.82)
	center_camera(Vector2(24 * SimConst.TILE_PX, 28 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-terrain")
	var ids: Array = []
	for y in [28, 29, 30]:
		var man = sim.debug_spawn(0, "human_shieldman", 36, y)
		if man != null:
			ids.append(man.id)
	for y in [28, 29]:
		var bow = sim.debug_spawn(0, "human_longbowman", 34, y)
		if bow != null:
			ids.append(bow.id)
	selected = ids.duplicate()
	preview_lock = true
	hover_tile = Vector2i(48, 29)
	_refresh_move_preview()
	preview_turn = 2
	_refresh_move_preview()
	camera.zoom = _shot_zoom(1.15)
	center_camera(Vector2(44 * SimConst.TILE_PX, 29 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-rotate")
	preview_lock = false
	var human = Color(64.0 / 255.0, 118.0 / 255.0, 196.0 / 255.0)
	var orc = Color(178.0 / 255.0, 74.0 / 255.0, 46.0 / 255.0)
	await _save_roster("human", human, "Humans", "shardhold-human-base")
	await _save_roster("orc", orc, "Orcs", "shardhold-orc-base")
	await _save_lineup(human, orc)
	get_tree().quit(0)


func _roster_roles() -> Array:
	return ["town_hall", "keep", "citadel", "barracks", "farm", "lumber_mill", "blacksmith", "archery", "stable", "watchtower", "arrow_tower", "bombard_tower", "arcane_tower", "mage_tower", "temple", "market", "storehouse", "siege", "elite_hall", "palisade", "stone_wall", "gate"]


func _frame_tex(spec: Dictionary, anim: String, frame: int, team: Color) -> AtlasTexture:
	var atlas = AtlasTexture.new()
	atlas.atlas = world.sprites.sheet_texture(spec, anim, team)
	atlas.region = world.sprites.frame_region(spec, anim, 0, frame)
	return atlas


func _save_roster(faction_id: String, team: Color, title: String, stem: String) -> void:
	var layer = _gallery_layer(Color("243028"))
	_gallery_title(layer, title, Vector2(16, 8))
	var faction = sim.lib.faction(faction_id)
	var roles = _roster_roles()
	var cols = 6
	var cell = Vector2(200, 100)
	var origin = Vector2(16, 36)
	for i in roles.size():
		var role = str(roles[i])
		var bid = str(faction.buildings_by_role.get(role, ""))
		var spec = world.sprites.building_spec(bid)
		if spec.is_empty():
			continue
		var col = i % cols
		var row = int(i / cols)
		var at = origin + Vector2(col * cell.x, row * cell.y)
		_gallery_sprite(layer, spec, "idle", 0, team, at, Vector2(180, 74))
		_gallery_label(layer, _building_label(bid), at + Vector2(0, 74))
	var barracks = world.sprites.building_spec(str(faction.buildings_by_role.get("barracks", "")))
	var smith = world.sprites.building_spec(str(faction.buildings_by_role.get("blacksmith", "")))
	if not barracks.is_empty():
		_gallery_sprite(layer, barracks, "construct", 1, team, Vector2(16, 560), Vector2(180, 70))
		_gallery_label(layer, "Barracks under construction", Vector2(16, 632))
	if not smith.is_empty():
		_gallery_sprite(layer, smith, "damaged", 1, team, Vector2(240, 560), Vector2(180, 70))
		_gallery_label(layer, "Blacksmith damaged", Vector2(240, 632))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named(stem)
	layer.queue_free()


func _save_lineup(human: Color, orc: Color) -> void:
	var layer = _gallery_layer(Color("1e261c"))
	_gallery_title(layer, "Humans", Vector2(24, 6))
	_gallery_title(layer, "Orcs", Vector2(660, 6))
	var roles = _roster_roles()
	var hf = sim.lib.faction("human")
	var of = sim.lib.faction("orc")
	for i in roles.size():
		var role = str(roles[i])
		var col = i % 2
		var row = int(i / 2)
		var x = 16.0 + col * 640.0
		var y = 36.0 + row * 58.0
		var hid = str(hf.buildings_by_role.get(role, ""))
		var oid = str(of.buildings_by_role.get(role, ""))
		var hs = world.sprites.building_spec(hid)
		var os = world.sprites.building_spec(oid)
		if not hs.is_empty():
			_gallery_sprite(layer, hs, "idle", 0, human, Vector2(x, y), Vector2(150, 48))
		if not os.is_empty():
			_gallery_sprite(layer, os, "idle", 0, orc, Vector2(x + 160, y), Vector2(150, 48))
		_gallery_label(layer, _building_label(hid), Vector2(x + 320, y + 14))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("shardhold-lineup")
	layer.queue_free()


func _building_label(building_id: String) -> String:
	var data = sim.lib.building(building_id)
	if data == null:
		return building_id
	return data.display_name


func _gallery_layer(color: Color) -> CanvasLayer:
	var layer = CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var bg = ColorRect.new()
	bg.color = color
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(bg)
	return layer


func _gallery_title(layer: CanvasLayer, text: String, at: Vector2) -> void:
	var lab = Label.new()
	lab.text = text
	lab.position = at
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lab.add_theme_font_size_override("font_size", 22)
	lab.add_theme_color_override("font_color", Color("fff6df"))
	layer.add_child(lab)


func _gallery_label(layer: CanvasLayer, text: String, at: Vector2) -> void:
	var lab = Label.new()
	lab.text = text
	lab.position = at
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lab.add_theme_font_size_override("font_size", 13)
	lab.add_theme_color_override("font_color", Color("f0e2c0"))
	layer.add_child(lab)


func _gallery_sprite(layer: CanvasLayer, spec: Dictionary, anim: String, frame: int, team: Color, at: Vector2, size: Vector2) -> void:
	var holder = Control.new()
	holder.position = at
	holder.size = size
	holder.clip_contents = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(holder)
	var rect = TextureRect.new()
	rect.texture = _frame_tex(spec, anim, frame, team)
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(rect)


## Default-zoom still of a stretch that holds a base, a road, the bridge,
## a forest edge, and water, then a short camera pan with a squad moving.
func _capture_ochre() -> void:
	shot_busy = true
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	ai_profile = "very_easy"
	sandbox_mode = false
	_start_match(12345, true)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	for _i in 4:
		sim.step()
	world._rebuild_terrain()
	world.seen_rev = sim.terrain_rev
	print("DETAIL %d/%d DECALS %d hosts %d rejected %d" % [world.detail_grass_tiles, world.open_grass_tiles, world.decal_placed, world.decal_hosts, world.decal_rejected])
	var feature = _ochre_center()
	_plant_ochre_outpost(feature)
	world._rebuild_terrain()
	world.seen_rev = sim.terrain_rev
	print("DETAIL %d/%d DECALS %d hosts %d rejected %d" % [world.detail_grass_tiles, world.open_grass_tiles, world.decal_placed, world.decal_hosts, world.decal_rejected])
	hide_chrome = true
	if hud != null:
		hud.visible = false
	camera.zoom = Vector2.ONE
	var center = _ochre_center()
	print("OCHRE CENTER %s" % center)
	# Same camera as the first still: that search landed on (24, 34).
	# Lock it so a thinner scatter does not slide the frame.
	center = Vector2(24, 34)
	center_camera(Vector2(center.x * SimConst.TILE_PX, center.y * SimConst.TILE_PX))
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	print("OCHRE LUMA %.2f" % _frame_luma())
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("ochre-default-zoom")
	# Same camp. Zoomed out one step from the previous crop so the Orc
	# barracks on the east bank is fully in frame with the Human hall.
	camera.zoom = Vector2.ONE
	center_camera(Vector2(26 * SimConst.TILE_PX, 31 * SimConst.TILE_PX))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("ochre-team-flags")
	camera.zoom = Vector2.ONE
	center_camera(Vector2(center.x * SimConst.TILE_PX, center.y * SimConst.TILE_PX))
	hide_chrome = false
	if hud != null:
		hud.visible = true
	var ids: Array = []
	var sx = int(center.x) - 6
	var sy = int(center.y)
	for i in 6:
		var unit = sim.debug_spawn(0, "human_shieldman", sx + (i % 3), sy + int(i / 3))
		if unit == null:
			continue
		unit.auto_acquire = false
		ids.append(unit.id)
	if not ids.is_empty():
		sim.issue(0, SimCommand.Type.MOVE, ids, 0, int(center.x) + 8, int(center.y), "", 1)
	var start = Vector2((center.x - 4.0) * SimConst.TILE_PX, center.y * SimConst.TILE_PX)
	var finish = Vector2((center.x + 6.0) * SimConst.TILE_PX, (center.y + 1.0) * SimConst.TILE_PX)
	var dir = "/tmp/ochre-frames"
	DirAccess.make_dir_recursive_absolute(dir)
	var frames = 108
	for i in frames:
		var t = float(i) / float(frames - 1)
		var eased = t * t * (3.0 - 2.0 * t)
		center_camera(start.lerp(finish, eased))
		sim.step()
		if i % 2 == 0:
			sim.step()
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var frame = get_viewport().get_texture().get_image()
		frame.save_png("%s/f%04d.png" % [dir, i])
	print("OCHRE FRAMES %d" % frames)
	get_tree().quit(0)


func _frame_luma() -> float:
	var img = get_viewport().get_texture().get_image()
	var w = img.get_width()
	var h = img.get_height()
	var acc = 0.0
	var n = 0
	for y in range(0, h, 2):
		for x in range(0, w, 2):
			var c = img.get_pixel(x, y)
			acc += (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b) * 255.0
			n += 1
	if n < 1:
		return 0.0
	return acc / float(n)


func _plant_ochre_outpost(anchor: Vector2) -> void:
	# The starting halls sit too far from the river to share a default-zoom
	# frame with the bridge. Drop a small camp on the open grass beside it.
	var plan = [
		[0, "human_town_hall", -5, -1],
		[0, "human_barracks", -1, 2],
		[0, "human_farm", -6, 3],
		[0, "human_lumber_mill", 2, 2],
		[0, "human_blacksmith", -4, 3],
		[0, "human_watchtower", -1, -3],
		[0, "human_stable", 0, 0],
		[0, "human_temple", 3, -1],
		[0, "human_archery", -3, 0],
		[1, "orc_barracks", 7, 0],
		[1, "orc_watchtower", 6, -2],
	]
	var taken: Dictionary = {}
	for item in plan:
		var id = str(item[1])
		var data = sim.lib.building(id)
		if data == null:
			continue
		var spot = _ochre_pad(int(anchor.x) + int(item[2]), int(anchor.y) + int(item[3]), int(data.fw), int(data.fh), taken)
		if spot.x < 0:
			print("OCHRE no pad ", id)
			continue
		var built = sim.debug_spawn_building(int(item[0]), id, spot.x, spot.y)
		if built == null:
			print("OCHRE spawn failed ", id)
			continue
		for ty in range(spot.y, spot.y + int(data.fh)):
			for tx in range(spot.x, spot.x + int(data.fw)):
				taken[Vector2i(tx, ty)] = true
		print("OCHRE built ", id, " ", spot)


func _ochre_pad(px: int, py: int, fw: int, fh: int, taken: Dictionary) -> Vector2i:
	for r in range(0, 8):
		for y in range(py - r, py + r + 1):
			for x in range(px - r, px + r + 1):
				if r > 0 and absi(x - px) != r and absi(y - py) != r:
					continue
				if _ochre_clear(x, y, fw, fh, taken):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


func _ochre_clear(tx: int, ty: int, fw: int, fh: int, taken: Dictionary) -> bool:
	for y in range(ty, ty + fh):
		for x in range(tx, tx + fw):
			if x < 2 or y < 2 or x >= sim.map_w - 2 or y >= sim.map_h - 2:
				return false
			if taken.has(Vector2i(x, y)):
				return false
			var tile: int = sim.terrain[y * sim.map_w + x]
			if tile != SimConst.TILE_GRASS:
				return false
			if sim.road.size() == sim.map_w * sim.map_h and sim.road[y * sim.map_w + x] != 0:
				return false
			if world._flag(world._bridge_row, x, y):
				return false
	return true


func _ochre_center() -> Vector2:
	var buildings = PackedByteArray()
	buildings.resize(sim.map_w * sim.map_h)
	for e in sim.entities:
		if e == null or not e.alive or e.kind != SimEntity.Kind.BUILDING:
			continue
		for ty in range(e.tile_y, e.tile_y + e.fh):
			for tx in range(e.tile_x, e.tile_x + e.fw):
				if tx < 0 or ty < 0 or tx >= sim.map_w or ty >= sim.map_h:
					continue
				buildings[ty * sim.map_w + tx] = 1
	var best_score = -1
	var best_extra = -1
	var best = Vector2(32, 30)
	for cy in range(8, sim.map_h - 8):
		for cx in range(12, sim.map_w - 12):
			var road = 0
			var bridge = 0
			var water = 0
			var edge = 0
			var built = 0
			for y in range(cy - 4, cy + 5):
				for x in range(cx - 8, cx + 9):
					if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
						continue
					var tile: int = sim.terrain[y * sim.map_w + x]
					if sim.road.size() == sim.map_w * sim.map_h and sim.road[y * sim.map_w + x] != 0:
						road += 1
					if world._flag(world._bridge_row, x, y):
						bridge += 1
					if tile == SimConst.TILE_WATER:
						water += 1
					if buildings[y * sim.map_w + x] != 0:
						built += 1
					if _ochre_forest_edge(x, y):
						edge += 1
			var cats = 0
			if road > 0:
				cats += 1
			if bridge > 0:
				cats += 1
			if water > 0:
				cats += 1
			if edge > 0:
				cats += 1
			if built > 0:
				cats += 1
			var extra = edge + built * 4 + mini(bridge, 4) * 3 + mini(water, 6)
			if cats > best_score or (cats == best_score and extra > best_extra):
				best_score = cats
				best_extra = extra
				best = Vector2(cx, cy)
	print("OCHRE SCORE %d extra %d" % [best_score, best_extra])
	return best


func _ochre_forest_edge(x: int, y: int) -> bool:
	var tile: int = sim.terrain[y * sim.map_w + x]
	if tile == SimConst.TILE_TREE:
		return not (_ochre_tree(x, y - 1) and _ochre_tree(x + 1, y) and _ochre_tree(x, y + 1) and _ochre_tree(x - 1, y))
	if tile != SimConst.TILE_GRASS:
		return false
	return _ochre_tree(x, y - 1) or _ochre_tree(x + 1, y) or _ochre_tree(x, y + 1) or _ochre_tree(x - 1, y)


func _ochre_tree(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
		return false
	return sim.terrain[y * sim.map_w + x] == SimConst.TILE_TREE


func _save_named(stem: String, docs_copy: bool = false) -> void:
	var img = get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("/tmp/shardhold-shots")
	var path = "/tmp/shardhold-shots/%s.png" % stem
	img.save_png(path)
	if DirAccess.dir_exists_absolute("/opt/cursor/artifacts"):
		img.save_png("/opt/cursor/artifacts/%s.png" % stem)
	if docs_copy:
		var docs = ProjectSettings.globalize_path("res://docs/screenshots")
		DirAccess.make_dir_recursive_absolute(docs)
		img.save_png(docs + "/%s.png" % stem)
	print("SHOT ", path)


func _seed_base_shot() -> void:
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	sim.debug_spawn_building(0, "human_farm", 12, 46)
	sim.debug_spawn_building(0, "human_barracks", 12, 50)
	sim.debug_spawn_building(0, "human_blacksmith", 16, 46)
	sim.debug_spawn_building(0, "human_watchtower", 11, 44)
	for e in sim.entities:
		if e.alive and e.owner == 0 and e.role == "worker":
			selected = [e.id]
			break


func _seed_battle_shot() -> void:
	var ours: Array = []
	for i in 8:
		var u = sim.debug_spawn(0, "human_shieldman", 20 + (i % 4), 28 + i / 4)
		if u != null:
			ours.append(u.id)
		var foe = sim.debug_spawn(1, "orc_ravager", 26 + (i % 4), 28 + i / 4)
		if foe != null:
			foe.hp = 80
	if not ours.is_empty():
		sim.issue(0, SimCommand.Type.ATTACK_MOVE, ours, 0, 27, 30, "", 1)


func _seed_showcase() -> void:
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
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
	if not ids.is_empty():
		sim.issue(0, SimCommand.Type.MOVE, ids, 0, 40, 30, "", 1)
	for e in sim.entities:
		if e.alive and e.owner == 0 and e.role == "worker":
			selected = [e.id]
			break


func _capture_art_ui() -> void:
	shots_mode = false
	sandbox_mode = true
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
		sim.players[1].omniscient = true
	var hall = sim.town_hall(0)
	if hall == null:
		push_error("no hall for art shots")
		get_tree().quit(1)
		return
	_spawn_roster(hall.tile_x + 5, hall.tile_y + 2)
	camera.zoom = Vector2(1.35, 1.35)
	center_camera(Vector2((hall.tile_x + 8) * SimConst.TILE_PX, (hall.tile_y + 4) * SimConst.TILE_PX))
	hide_chrome = false
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("art-ui-units")
	var site = _first_open_site("human_barracks", hall.tile_x, hall.tile_y)
	var hurt = _first_open_site("human_blacksmith", hall.tile_x + 4, hall.tile_y)
	var barracks = sim.debug_spawn_building(0, "human_barracks", site.x, site.y)
	var smith = sim.debug_spawn_building(0, "human_blacksmith", hurt.x, hurt.y)
	if barracks != null:
		barracks.complete = false
		barracks.build_time = 400
		barracks.progress = 80
		var worker = sim.debug_spawn(0, "human_peasant", site.x - 1, site.y)
		if worker != null:
			worker.order = SimEntity.Order.BUILD
			worker.target_id = barracks.id
	if smith != null:
		smith.hp = maxi(1, smith.hp_max * 30 / 100)
	for _i in 20:
		await get_tree().process_frame
	if barracks != null:
		barracks.progress = 220
	for _i in 50:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	center_camera(Vector2((site.x + 2) * SimConst.TILE_PX, (site.y + 2) * SimConst.TILE_PX))
	_save_named("art-ui-construction")
	for e in sim.entities:
		if e.alive and e.owner == 0 and e.role == "worker" and e.order != SimEntity.Order.BUILD:
			selected = [e.id]
			break
	forced_tip = "human_mage_tower"
	force_tree = false
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	print("MENU HEIGHT ", hud._panel_h)
	var dbg_w = hud.debug_panel.offset_right - hud.debug_panel.offset_left
	var dbg_h = hud.debug_panel.offset_bottom - hud.debug_panel.offset_top
	print("DEBUG PANEL ", dbg_w, "x", dbg_h)
	_save_named("art-ui-build-menu")
	get_tree().quit(0)


func _spawn_roster(tx: int, ty: int) -> void:
	var kinds = [
		"human_peasant", "human_shieldman", "human_longbowman", "human_trebuchet",
		"orc_drudge", "orc_ravager", "orc_axe_thrower", "orc_skullram",
	]
	var n = 0
	for kind in kinds:
		var owner = 0 if str(kind).begins_with("human") else 1
		var col = n % 4
		var row = int(n / 4)
		sim.debug_spawn(owner, kind, tx + col * 2, ty + row * 2)
		n += 1


func _first_open_site(building_id: String, ox: int, oy: int) -> Vector2i:
	for r in range(2, 14):
		for y in range(oy - r, oy + r + 1):
			for x in range(ox - r, ox + r + 1):
				if sim.can_place(0, building_id, x, y):
					return Vector2i(x, y)
	return Vector2i(ox + 6, oy)


func _capture_build_ui() -> void:
	shots_mode = false
	sandbox_mode = true
	p1_faction = "human"
	p2_faction = "orc"
	match_map = MAP
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
		sim.players[0].gold = 40
		sim.players[0].timber = 20
		sim.players[0].stone = 0
	for e in sim.entities:
		if e.alive and e.owner == 0 and e.role == "worker":
			selected = [e.id]
			break
	hide_chrome = false
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	forced_tip = "human_mage_tower"
	force_tree = false
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	print("MENU HEIGHT ", hud._panel_h)
	_save_named("build-menu")
	force_tree = true
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("mage-tower-tree")
	forced_tip = ""
	force_tree = false
	if hud != null:
		hud._tree_id = ""
	build_type = "human_mage_tower"
	arming = "build"
	_order_build(get_viewport().get_visible_rect().size * 0.5)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("build-failed")
	get_tree().quit(0)


func _capture_hud_shots() -> void:
	shots_mode = false
	sandbox_mode = true
	match_map = MAP
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await get_tree().process_frame
	await get_tree().process_frame
	var races = [
		["dwarf", "dwarf_ironshield", "dwarf_delver"],
		["elf", "elf_starweaver", "elf_grovetender"],
		["goblin", "goblin_cutter", "goblin_grubber"],
		["human", "human_knight", "human_peasant"],
		["orc", "orc_ravager", "orc_drudge"],
	]
	for row in races:
		await _hud_shot_race(str(row[0]), str(row[1]), str(row[2]), "hud-%s-selected" % str(row[0]))
	# Multi-select on the last started match (orcs).
	var ids: Array = []
	for e in sim.entities:
		if e.alive and e.owner == 0 and e.kind == SimEntity.Kind.UNIT:
			ids.append(e.id)
	selected = ids
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("hud-multi-select")
	# Locked building requirements card.
	p1_faction = "dwarf"
	p2_faction = "orc"
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
		sim.players[0].gold = 2000
		sim.players[0].timber = 1000
		sim.players[0].stone = 400
	var hall = sim.town_hall(0)
	if hall != null:
		center_camera(Vector2((hall.tile_x + 4) * SimConst.TILE_PX, (hall.tile_y + 3) * SimConst.TILE_PX))
	for e in sim.entities:
		if e.alive and e.owner == 0 and e.role == "worker":
			selected = [e.id]
			break
	forced_tip = "dwarf_archery"
	force_tree = true
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("hud-requirements-locked")
	forced_tip = ""
	force_tree = false
	if hud != null:
		hud._tree_id = ""
		hud._toggle_dev()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("hud-dev-drawer")
	if hud != null and hud._dev_open:
		hud._toggle_dev()
	DisplayServer.window_set_size(Vector2i(1280, 720))
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("hud-1280x720")
	get_tree().quit(0)


func _capture_tunnel_shots() -> void:
	shots_mode = false
	sandbox_mode = true
	p1_faction = "dwarf"
	p2_faction = "orc"
	match_map = MAP
	DisplayServer.window_set_size(Vector2i(1280, 720))
	await get_tree().process_frame
	await get_tree().process_frame
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
		sim.players[0].gold = 2000
		sim.players[0].timber = 1000
		sim.players[0].stone = 400
	var hall = sim.town_hall(0)
	var mouth = null
	if hall != null:
		for y in range(hall.tile_y - 2, hall.tile_y + 8):
			for x in range(hall.tile_x + 5, hall.tile_x + 12):
				if sim.can_place(0, "dwarf_tunnel", x, y):
					mouth = sim.debug_spawn_building(0, "dwarf_tunnel", x, y)
					break
			if mouth != null:
				break
	if mouth != null:
		selected = [mouth.id]
		center_camera(Vector2((mouth.tile_x + 1) * SimConst.TILE_PX, (mouth.tile_y + 1) * SimConst.TILE_PX))
		var waiter = sim.debug_spawn(0, "dwarf_ironshield", mouth.tile_x - 1, mouth.tile_y + mouth.fh)
		if waiter != null:
			sim.issue(0, SimCommand.Type.TUNNEL, [waiter.id], mouth.id, 0, 0, "enter", 1)
			for _i in 30:
				sim.step()
	if hud != null:
		hud.sync(self)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named("dwarf-tunnel-mouth")
	get_tree().quit(0)


func _hud_shot_race(faction: String, unit_id: String, worker_id: String, stem: String) -> void:
	p1_faction = faction
	p2_faction = "orc" if faction != "orc" else "human"
	_start_match(12345, false)
	if sim.players.size() > 0:
		sim.players[0].omniscient = true
		sim.players[0].gold = 2000
		sim.players[0].timber = 1000
		sim.players[0].stone = 400
	var hall = sim.town_hall(0)
	var tx = 8
	var ty = 8
	if hall != null:
		tx = hall.tile_x + 5
		ty = hall.tile_y + 2
		center_camera(Vector2((hall.tile_x + 6) * SimConst.TILE_PX, (hall.tile_y + 3) * SimConst.TILE_PX))
	var spawned = sim.debug_spawn(0, unit_id, tx, ty)
	if spawned != null:
		selected = [spawned.id]
	else:
		for e in sim.entities:
			if e.alive and e.owner == 0 and e.type_id == worker_id:
				selected = [e.id]
				break
	hide_chrome = false
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_save_named(stem)


func _order_upgrade(type_id: String) -> void:
	var building = _single_building()
	if building == null:
		_say("Select the building to upgrade.")
		return
	var gate = sim.build_gate(local_slot, type_id)
	if gate != "":
		_say(gate)
		return
	sim.issue(local_slot, SimCommand.Type.UPGRADE, [building.id], 0, 0, 0, type_id)


func _sandbox_action(action: String) -> void:
	if sim == null or playing_replay:
		return
	if action == "attack":
		var hall = sim.town_hall(local_slot)
		if hall == null:
			_say("No hall to attack.")
			return
		sim.issue(local_slot, SimCommand.Type.DEBUG, [], 0, hall.tile_x + 1, hall.tile_y + 1, "ai_attack")
		_say("AI attack wave ordered on your base.")
	elif action == "attack_point":
		arming = "ai_attack"
		_say("Click the map. The AI army will attack that point.")
	elif action == "hold":
		sim.issue(local_slot, SimCommand.Type.DEBUG, [], 0, 0, 0, "ai_hold")
		_say("AI released." if sim.ai_hold else "AI retreating to its hall.")
	elif action == "spawn_ally":
		arming = "spawn_ally"
		_say("Click to spawn one of your soldiers. Dev only.")
	elif action == "spawn_enemy":
		arming = "spawn_enemy"
		_say("Click to spawn an AI soldier. Dev only.")
	elif action == "uproot":
		var ids = _selected_building_ids()
		if ids.is_empty() or not _faction_walks():
			_say("Select an elf building to uproot.")
			return
		sim.issue(local_slot, SimCommand.Type.WALK, ids, 0, 0, 0, "uproot")
		arming = ""
		_say("The grove pulls up its roots. Right-click the ground to walk.")
	elif action == "root":
		var roots = _selected_uprooted_ids()
		if roots.is_empty():
			_say("Select an uprooted building to root.")
			return
		sim.issue(local_slot, SimCommand.Type.WALK, roots, 0, 0, 0, "root")
		_say("The grove roots itself.")
	elif action == "tunnel_enter":
		_hotkey_tunnel()
	elif action == "tunnel_travel":
		arming = "tunnel_travel"
		_say("Click a Tunnel Mouth. The selected units will ride there.")
	elif action == "tunnel_emerge":
		order_tunnel_emerge()


func order_tunnel_enter(mouth_id: int) -> void:
	var units = _selected_unit_ids()
	if units.is_empty() or sim == null:
		_say("Select units first.")
		return
	sim.issue(local_slot, SimCommand.Type.TUNNEL, units, mouth_id, 0, 0, "enter")
	_say("Entering the tunnel.")


func order_tunnel_travel(dest_id: int) -> void:
	var units = _selected_unit_ids()
	if units.is_empty() or sim == null:
		_say("Select units first.")
		return
	sim.issue(local_slot, SimCommand.Type.TUNNEL, units, dest_id, 0, 0, "travel")
	_say("Riding the tunnels.")
	arming = ""


func order_tunnel_emerge() -> void:
	var mouth = _single_building()
	if mouth == null or mouth.role != "tunnel" or sim == null:
		_say("Select a Tunnel Mouth.")
		return
	sim.issue(local_slot, SimCommand.Type.TUNNEL, [mouth.id], mouth.id, 0, 0, "emerge")
	_say("Emerging from the tunnel.")


func _order_tunnel_enter_at(tile: Vector2i) -> void:
	var mouth = _entity_at(tile)
	if mouth == null or mouth.role != "tunnel":
		return
	order_tunnel_enter(mouth.id)


func _order_tunnel_travel_at(pos: Vector2) -> void:
	var tile = _tile_at(pos)
	var mouth = _entity_at(tile)
	if mouth == null or mouth.kind != SimEntity.Kind.BUILDING or mouth.role != "tunnel" or mouth.owner != local_slot:
		arming = ""
		_say("Cancelled.")
		return
	order_tunnel_travel(mouth.id)


func _hotkey_tunnel() -> void:
	if sim == null or playing_replay:
		return
	var mouth = _single_building()
	if mouth != null and mouth.role == "tunnel" and mouth.complete:
		order_tunnel_emerge()
		return
	if _selected_unit_ids().is_empty():
		_say("Select units or a Tunnel Mouth.")
		return
	var near = sim._nearest_tunnel(local_slot, 0, 0)
	var units = _selected_unit_ids()
	if not units.is_empty():
		var lead = sim.entity_by_id(int(units[0]))
		if lead != null:
			near = sim._nearest_tunnel(local_slot, lead.x, lead.y)
	if near == null:
		_say("Build a Tunnel Mouth first.")
		return
	order_tunnel_enter(near.id)


func _ai_side() -> int:
	for p in sim.players:
		if p.is_ai:
			return p.id
	return 1 if sim.players.size() > 1 else 0


func _spawn_at(tile: Vector2i, owner: int) -> void:
	if owner < 0 or owner >= sim.players.size():
		return
	var faction = sim.lib.faction(sim.players[owner].faction)
	if faction == null or faction.melee == "":
		return
	sim.issue(local_slot, SimCommand.Type.DEBUG, [], owner, tile.x, tile.y, "spawn:" + faction.melee)
	_say("Spawn ordered.")


func _order_ability(ability_id: String) -> void:
	if sim == null or selected.is_empty():
		return
	var tile = hover_tile
	sim.issue(local_slot, SimCommand.Type.ABILITY, selected, 0, tile.x, tile.y, ability_id)


func _order_research(tech_id: String) -> void:
	var building = _single_building()
	if building == null:
		return
	sim.issue(local_slot, SimCommand.Type.RESEARCH, [building.id], 0, 0, 0, tech_id)
