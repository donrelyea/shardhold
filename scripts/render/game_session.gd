class_name GameSession
extends Node

## Owns one match: fixed-tick sim, view interpolation, and the input router.

const STEP := 1.0 / 20.0
const PLAYER := 0
const MAP := "res://data/map_skirmish.json"

var demo_mode: bool = false
var replay_path: String = ""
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
var shot_ticks: Array = [250, 800, 1500]
var shots_taken: Dictionary = {}
var shots_mode: bool = false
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


func _ready() -> void:
	for i in 10:
		groups.append([])
		group_at.append(0)
	scenario = ScenarioDriver.new()
	_build_view()
	if replay_path != "":
		_start_replay(replay_path)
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
	world.sim = sim
	world.seen_rev = -1
	_center_on_hall(PLAYER)
	_say("Match seed %d." % seed_value)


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
	sim.ai_enabled = false
	sim.recorder = null
	sim.setup(MAP)
	sim.install_replay(log)
	world.sim = sim
	world.seen_rev = -1
	_center_on_hall(PLAYER)
	_say("Playing replay (%d ticks)." % log.ticks)


func _process(delta: float) -> void:
	if sim == null:
		return
	hover_tile = _tile_at(_mouse())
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
	if hud != null:
		hud.sync(self)
	var box = get_node_or_null("CanvasLayer/DragBox")
	if box != null:
		box.queue_redraw()


func _advance(delta: float) -> void:
	if paused:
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
			if sim.tick >= 1200:
				camera.zoom = Vector2(1.05, 1.05)
				center_camera(Vector2(36 * SimConst.TILE_PX, 30 * SimConst.TILE_PX))
			elif sim.tick >= 600:
				camera.zoom = Vector2(1.15, 1.15)
				center_camera(Vector2(32 * SimConst.TILE_PX, 30 * SimConst.TILE_PX))
			else:
				camera.zoom = Vector2(1.2, 1.2)
				_center_on_hall(PLAYER)
			_capture(sim.tick, sim.tick >= demo_quit)
		return
	if playing_replay and sim.tick >= replay_until:
		replay_done = true
		paused = true
		return
	acc += delta
	var steps = 0
	while acc >= STEP and steps < 5:
		acc -= STEP
		if demo_mode and not playing_replay:
			scenario.before(sim)
		sim.step()
		steps += 1
		if (demo_mode or shots_mode) and _want_shot(sim.tick):
			if shots_mode and sim.tick >= 5000:
				camera.zoom = Vector2(0.85, 0.85)
				_center_on_action()
			elif shots_mode and sim.tick >= 4000:
				camera.zoom = Vector2(0.9, 0.9)
				_center_on_hall(PLAYER)
			elif shots_mode:
				camera.zoom = Vector2(1.15, 1.15)
				_center_on_hall(PLAYER)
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
		sim.issue(PLAYER, SimCommand.Type.DEBUG, [], 0, 0, 0, "reveal")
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
	if key == KEY_B:
		var faction = sim.lib.faction(sim.players[PLAYER].faction)
		if faction != null:
			_arm_build(faction.barracks)
		return
	if key == KEY_T:
		_hotkey_train(0)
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
	if arming == "ai_attack" and not moved:
		var atk = _tile_at(pos)
		sim.issue(PLAYER, SimCommand.Type.DEBUG, [], 0, atk.x, atk.y, "ai_attack")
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
		var hall = _single_building()
		if hall != null:
			var tile = _tile_at(pos)
			sim.issue(PLAYER, SimCommand.Type.WALK, [hall.id], 0, tile.x, tile.y, "")
			_say("The grove pulls up its roots.")
		arming = ""
		return
	if arming != "":
		arming = ""
		_say("Cancelled.")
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
		if not e.alive or e.owner != PLAYER or e.kind != SimEntity.Kind.UNIT:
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


func _order_context(pos: Vector2, ctrl: bool = false) -> void:
	var units = _selected_unit_ids()
	var world = _screen_to_world(pos)
	var tile = _tile_at(pos)
	if units.is_empty():
		var hall = _single_building()
		if hall != null:
			var fac = sim.lib.faction(sim.players[PLAYER].faction)
			if fac != null and fac.mobile_buildings and ctrl:
				sim.issue(PLAYER, SimCommand.Type.WALK, [hall.id], 0, tile.x, tile.y, "")
				_say("The grove pulls up its roots.")
			else:
				sim.issue(PLAYER, SimCommand.Type.RALLY, [hall.id], 0, tile.x, tile.y, "")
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
				sim.issue(PLAYER, SimCommand.Type.GATHER, workers, e.id, 0, 0, "")
			if not others.is_empty():
				sim.issue(PLAYER, SimCommand.Type.MOVE, others, 0, tile.x, tile.y, "")
			return
		if e.kind == SimEntity.Kind.BUILDING and e.owner == PLAYER and e.complete and e.hp < e.hp_max:
			var fixers = _selected_role("worker")
			if not fixers.is_empty():
				sim.issue(PLAYER, SimCommand.Type.REPAIR, fixers, e.id, 0, 0, "")
				return
		if e.kind == SimEntity.Kind.BUILDING and e.owner == PLAYER and not e.complete:
			var builders = _selected_role("worker")
			if not builders.is_empty():
				sim.issue(PLAYER, SimCommand.Type.BUILD, builders, e.id, 0, 0, "")
				return
		if e.owner >= 0 and e.owner != PLAYER and e.kind != SimEntity.Kind.RESOURCE:
			sim.issue(PLAYER, SimCommand.Type.ATTACK, units, e.id, 0, 0, "")
			return
	sim.issue(PLAYER, SimCommand.Type.MOVE, units, 0, tile.x, tile.y, "")


func _order_attack_move(pos: Vector2) -> void:
	var units = _selected_unit_ids()
	if units.is_empty():
		_say("Select units first.")
		arming = ""
		return
	var tile = _tile_at(pos)
	sim.issue(PLAYER, SimCommand.Type.ATTACK_MOVE, units, 0, tile.x, tile.y, "")
	arming = ""


func _order_build(pos: Vector2) -> void:
	var workers = _selected_role("worker")
	if workers.is_empty():
		_say("Select a worker to build.")
		return
	var tile = _tile_at(pos)
	if not sim.can_place(PLAYER, build_type, tile.x, tile.y):
		_say("Can't build there.")
		return
	if not sim.can_afford_building(PLAYER, build_type):
		_say("Not enough resources.")
		return
	workers.sort()
	sim.issue(PLAYER, SimCommand.Type.BUILD, [workers[0]], 0, tile.x, tile.y, build_type)
	arming = ""
	_say("Building.")


func _order_stop() -> void:
	if playing_replay or demo_mode:
		return
	var units = _selected_unit_ids()
	if units.is_empty():
		return
	sim.issue(PLAYER, SimCommand.Type.STOP, units, 0, 0, 0, "")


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
	sim.issue(PLAYER, SimCommand.Type.TRAIN, [building.id], 0, 0, 0, unit_id)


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
	build_type = type_id
	arming = "build"


func _recall_group(slot: int, additive: bool) -> void:
	var kept: Array = []
	for id in groups[slot]:
		var e = sim.entity_by_id(int(id))
		if e != null and e.alive and e.owner == PLAYER:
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
	if camera == null or router == null or sim == null:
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
	z = clampf(z, 0.45, 2.4)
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
	var top_pad = 46.0 / zoom
	var bot_pad = 120.0 / zoom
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
		_center_on_hall(PLAYER)
		return
	center_camera(Vector2(best_x, best_y))


func _center_on_siege() -> void:
	for e in sim.entities:
		if e.alive and e.kind == SimEntity.Kind.UNIT and e.role == "siege":
			var px = float(e.x) / float(SimConst.FP) * SimConst.TILE_PX
			var py = float(e.y) / float(SimConst.FP) * SimConst.TILE_PX
			center_camera(Vector2(px, py))
			return
	_center_on_base(PLAYER)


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
		if not e.alive or e.kind != SimEntity.Kind.UNIT or e.owner != PLAYER:
			continue
		if e.role == "worker":
			continue
		accx += float(e.x) / float(SimConst.FP) * SimConst.TILE_PX
		accy += float(e.y) / float(SimConst.FP) * SimConst.TILE_PX
		n += 1
	if n == 0:
		_center_on_hall(PLAYER)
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
	var best_d = 18.0 * 18.0
	for e in sim.entities:
		if not e.alive or e.kind != SimEntity.Kind.UNIT:
			continue
		var px = float(e.x) / float(SimConst.FP) * SimConst.TILE_PX
		var py = float(e.y) / float(SimConst.FP) * SimConst.TILE_PX
		var d = world.distance_squared_to(Vector2(px, py))
		if d < best_d:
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


func _selected_unit_ids() -> Array:
	var ids: Array = []
	for id in selected:
		var e = sim.entity_by_id(int(id))
		if e != null and e.alive and e.owner == PLAYER and e.kind == SimEntity.Kind.UNIT:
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
		if e == null or not e.alive or e.owner != PLAYER:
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
	status_until = Time.get_ticks_msec() / 1000.0 + 3.0


func _prune_selection() -> void:
	var kept: Array = []
	for id in selected:
		var e = sim.entity_by_id(int(id))
		if e != null and e.alive:
			kept.append(int(id))
	selected = kept


func _open_menu() -> void:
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
	menu_race.add_item("Humans (Vellmark Kingdoms)", 0)
	menu_race.add_item("Orcs (Gorrak Clans)", 1)
	menu_race.add_item("Elves (The Sylvaran Courts)", 2)
	menu_race.add_item("Dwarves (The Durnhold Deepfolk)", 3)
	menu_race.add_item("Goblins (The Snagtooth Warband)", 4)
	menu_race.focus_mode = Control.FOCUS_NONE
	box.add_child(menu_race)
	box.add_child(_menu_label("Opponent"))
	menu_enemy = OptionButton.new()
	menu_enemy.add_item("Orcs (Gorrak Clans)", 0)
	menu_enemy.add_item("Humans (Vellmark Kingdoms)", 1)
	menu_enemy.add_item("Elves (The Sylvaran Courts)", 2)
	menu_enemy.add_item("Dwarves (The Durnhold Deepfolk)", 3)
	menu_enemy.add_item("Goblins (The Snagtooth Warband)", 4)
	menu_enemy.focus_mode = Control.FOCUS_NONE
	box.add_child(menu_enemy)
	box.add_child(_menu_label("Map"))
	menu_map = OptionButton.new()
	menu_map.add_item("River skirmish", 0)
	menu_map.add_item("Crossroads (4 starts, 1v1)", 1)
	menu_map.focus_mode = Control.FOCUS_NONE
	box.add_child(menu_map)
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


func _menu_label(text: String) -> Label:
	var lab = Label.new()
	lab.text = text
	return lab


func _faction_choice(which: int) -> String:
	if which == 1:
		return "orc"
	if which == 2:
		return "elf"
	if which == 3:
		return "dwarf"
	if which == 4:
		return "goblin"
	return "human"


func _begin_from_menu() -> void:
	p1_faction = _faction_choice(menu_race.selected)
	p2_faction = _faction_choice(menu_enemy.selected)
	match_map = "res://data/map_crossroads.json" if menu_map.selected == 1 else "res://data/map_skirmish.json"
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
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	var img = get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("/tmp/shardhold-shots")
	img.save_png("/tmp/shardhold-shots/menu.png")
	img.save_png("/opt/cursor/artifacts/shardhold-menu.png")
	print("SHOT menu")
	both_ai = false
	demo_quit = 1500
	ai_profile = "easy"
	sandbox_mode = false
	p1_faction = "dwarf"
	p2_faction = "goblin"
	match_map = "res://data/map_skirmish.json"
	if menu_layer != null:
		menu_layer.hide()
	_start_match(12345, false)
	_seed_showcase()


func _seed_showcase() -> void:
	var ids: Array = []
	var n = 0
	for y in range(24, 36):
		for x in range(18, 26):
			if n >= 40:
				break
			if not sim.is_walkable(x, y):
				continue
			var u = sim.debug_spawn(0, "dwarf_ironshield", x, y)
			if u != null:
				ids.append(u.id)
				n += 1
		if n >= 40:
			break
	for i in 12:
		var foe = sim.debug_spawn(1, "goblin_cutter", 36 + (i % 4), 28 + i / 4)
		if foe != null:
			foe.hp = 400
			foe.hp_max = 400
	if not ids.is_empty():
		sim.issue(0, SimCommand.Type.ATTACK_MOVE, ids, 0, 40, 30, "", 1)


func _order_upgrade(type_id: String) -> void:
	var building = _single_building()
	if building == null:
		return
	sim.issue(PLAYER, SimCommand.Type.UPGRADE, [building.id], 0, 0, 0, type_id)


func _sandbox_action(action: String) -> void:
	if sim == null or playing_replay:
		return
	if action == "attack":
		var hall = sim.town_hall(PLAYER)
		if hall == null:
			_say("No hall to attack.")
			return
		sim.issue(PLAYER, SimCommand.Type.DEBUG, [], 0, hall.tile_x + 1, hall.tile_y + 1, "ai_attack")
		_say("AI attack wave ordered on your base.")
	elif action == "attack_point":
		arming = "ai_attack"
		_say("Click the map. The AI army will attack that point.")
	elif action == "hold":
		sim.issue(PLAYER, SimCommand.Type.DEBUG, [], 0, 0, 0, "ai_hold")
		_say("AI released." if sim.ai_hold else "AI retreating to its hall.")
	elif action == "spawn_ally":
		arming = "spawn_ally"
		_say("Click to spawn one of your soldiers. Dev only.")
	elif action == "spawn_enemy":
		arming = "spawn_enemy"
		_say("Click to spawn an AI soldier. Dev only.")
	elif action == "uproot":
		arming = "walk"
		_say("Right-click where this building should walk.")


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
	sim.issue(PLAYER, SimCommand.Type.DEBUG, [], owner, tile.x, tile.y, "spawn:" + faction.melee)
	_say("Spawn ordered.")


func _order_ability(ability_id: String) -> void:
	if sim == null or selected.is_empty():
		return
	var tile = hover_tile
	sim.issue(PLAYER, SimCommand.Type.ABILITY, selected, 0, tile.x, tile.y, ability_id)


func _order_research(tech_id: String) -> void:
	var building = _single_building()
	if building == null:
		return
	sim.issue(PLAYER, SimCommand.Type.RESEARCH, [building.id], 0, 0, 0, tech_id)
