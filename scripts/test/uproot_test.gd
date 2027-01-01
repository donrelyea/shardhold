class_name UprootTest
extends Node

## Player-path check for elf groves: select, Uproot on the command card,
## right-click the ground, walk, arrive, and root. Also covers rally on a
## rooted building, Ctrl+right-click, and every complete elf building.

const SEED := 12345
const MAP := "res://data/map_skirmish.json"

var failures: Array = []


func _ready() -> void:
	var code = await run()
	get_tree().quit(code)


func run() -> int:
	failures = []
	print("Shardhold uproot test")
	await _check_player_path()
	_check_every_elf_building()
	_check_path_around_block()
	if failures.is_empty():
		print("UPROOT PASS")
		return 0
	for item in failures:
		print("UPROOT FAIL ", item)
	print("UPROOT FAIL %d" % failures.size())
	return 1


func _check(ok: bool, note: String) -> void:
	if not ok:
		failures.append(note)
		print("  FAIL ", note)


func _check_player_path() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	var session = GameSession.new()
	session.name = "UprootSession"
	add_child(session)
	await get_tree().process_frame
	await get_tree().process_frame
	session.p1_faction = "elf"
	session.p2_faction = "orc"
	session._close_menu()
	session._start_match(SEED, false)
	session.paused = true
	await get_tree().process_frame
	await get_tree().process_frame
	print("  player path match started")
	var hall = session.sim.town_hall(0)
	_check(hall != null, "elf hall exists")
	if hall == null:
		session.queue_free()
		return
	session.selected = [hall.id]
	session.hud.sync(session)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_press_card(session, "uproot"), "Uproot button is on the command card")
	print("  pressed uproot, stepping")
	_step(session, SimConst.INPUT_DELAY + 1)
	_check(hall.uprooted, "Uproot leaves the hall uprooted")
	_check(hall.tile_x == session.sim.town_hall(0).tile_x, "uproot does not teleport")
	session.hud.sync(session)
	await get_tree().process_frame
	_check(_card_has(session, "root"), "Root button appears after uproot")
	var start_tx = hall.tile_x
	var start_ty = hall.tile_y
	var dest = _open_dest(session.sim, hall, 6, 0)
	_check(dest.x >= 0, "open destination near the hall")
	if dest.x < 0:
		session.queue_free()
		return
	var screen = _tile_screen(session, dest.x, dest.y)
	session._right_down(screen, false)
	_check(not session.flash_tiles.is_empty(), "right-click shows the destination marker")
	var mid_shot = false
	var arrived = false
	for _i in 800:
		session.sim.step()
		if not mid_shot and (hall.tile_x != start_tx or hall.tile_y != start_ty or hall.walk_acc > 0):
			mid_shot = true
			print("  mid-walk tile=", hall.tile_x, ",", hall.tile_y, " acc=", hall.walk_acc, " pos=", hall.x, ",", hall.y)
		if hall.tile_x == dest.x and hall.tile_y == dest.y and not hall.uprooted:
			arrived = true
			break
	_check(hall.tile_x != start_tx or hall.tile_y != start_ty, "uprooted hall leaves its start tile")
	_check(arrived, "hall arrives and roots at %d,%d (now %d,%d uprooted=%s)" % [dest.x, dest.y, hall.tile_x, hall.tile_y, str(hall.uprooted)])
	_check(not hall.uprooted, "original design auto-roots on arrival")
	# Rooted right-click still sets a rally, and does not walk the hall.
	session.selected = [hall.id]
	var rally_tile = Vector2i(hall.tile_x + hall.fw + 1, hall.tile_y)
	var rooted_tx = hall.tile_x
	var rooted_ty = hall.tile_y
	session._right_down(_tile_screen(session, rally_tile.x, rally_tile.y), false)
	_step(session, SimConst.INPUT_DELAY + 1)
	_check(hall.rally_set and hall.rally_tx == rally_tile.x and hall.rally_ty == rally_tile.y, "rooted right-click sets rally")
	_check(hall.tile_x == rooted_tx and hall.tile_y == rooted_ty, "rooted right-click does not walk")
	# Ctrl+right-click uproots and walks.
	var dest2 = _open_dest(session.sim, hall, 0, 5)
	_check(dest2.x >= 0, "second open destination")
	if dest2.x >= 0:
		session._right_down(_tile_screen(session, dest2.x, dest2.y), true)
		var walked = false
		for _j in 800:
			session.sim.step()
			if hall.tile_x == dest2.x and hall.tile_y == dest2.y and not hall.uprooted:
				walked = true
				break
		_check(walked, "Ctrl+right-click walks and roots at the destination")
	# Root button plants an uprooted grove that has not been ordered to walk.
	session.selected = [hall.id]
	session._sandbox_action("uproot")
	_step(session, SimConst.INPUT_DELAY + 1)
	_check(hall.uprooted, "second uproot")
	session.hud.sync(session)
	await get_tree().process_frame
	_check(_press_card(session, "root"), "Root button can be pressed")
	_step(session, SimConst.INPUT_DELAY + 1)
	_check(not hall.uprooted, "Root button plants the grove")
	session.queue_free()
	await get_tree().process_frame


func _check_every_elf_building() -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.faction_override[0] = "elf"
	sim.faction_override[1] = "orc"
	sim.setup(MAP)
	var ids: Array = []
	for bid in sim.lib.buildings.keys():
		var data = sim.lib.building(str(bid))
		if data != null and data.faction == "elf":
			ids.append(data.id)
	ids.sort()
	_check(ids.size() >= 20, "elf building list is complete")
	for bid in ids:
		var data = sim.lib.building(str(bid))
		var spot = _open_build_tile(sim, data.fw, data.fh)
		_check(spot.x >= 0, "tile for " + str(bid))
		if spot.x < 0:
			continue
		var built = sim.debug_spawn_building(0, str(bid), spot.x, spot.y)
		_check(built != null, "spawn " + str(bid))
		if built == null:
			continue
		var dest = _open_dest(sim, built, 4, 0)
		if dest.x < 0:
			dest = _open_dest(sim, built, 0, 4)
		_check(dest.x >= 0, "dest for " + str(bid))
		if dest.x < 0:
			continue
		var sx = built.tile_x
		var sy = built.tile_y
		sim.issue(0, SimCommand.Type.WALK, [built.id], 0, 0, 0, "uproot", 1)
		sim.step()
		_check(built.uprooted, str(bid) + " uproots")
		sim.issue(0, SimCommand.Type.WALK, [built.id], 0, dest.x, dest.y, "", 1)
		var ok = false
		for _i in 900:
			sim.step()
			if built.tile_x == dest.x and built.tile_y == dest.y and not built.uprooted:
				ok = true
				break
		_check(ok, "%s walked from %d,%d to %d,%d (now %d,%d)" % [bid, sx, sy, dest.x, dest.y, built.tile_x, built.tile_y])
		built.alive = false
		sim._clear_occupancy(built)


func _check_path_around_block() -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.faction_override[0] = "elf"
	sim.faction_override[1] = "orc"
	sim.setup(MAP)
	var farm = sim.debug_spawn_building(0, "elf_farm", 20, 20)
	_check(farm != null, "path farm spawned")
	if farm == null:
		return
	# A 3x3 farm at 20,20. Park a second farm so a straight +x walk is blocked.
	var wall = sim.debug_spawn_building(0, "elf_watchtower", 24, 21)
	_check(wall != null, "blocking tower spawned")
	var dest = Vector2i(28, 20)
	if not sim._footprint_clear(farm, dest.x, dest.y):
		dest = sim._nearest_walk_origin(farm, dest.x, dest.y)
	sim.issue(0, SimCommand.Type.WALK, [farm.id], 0, 28, 20, "", 1)
	var arrived = false
	var left_row = false
	for _i in 900:
		sim.step()
		if farm.tile_y != 20:
			left_row = true
		if farm.tile_x == dest.x and farm.tile_y == dest.y and not farm.uprooted:
			arrived = true
			break
	_check(arrived, "farm paths around the blocked footprint to %d,%d" % [dest.x, dest.y])
	_check(left_row, "farm left the blocked row instead of waiting on the tower")


func _press_card(session: GameSession, id: String) -> bool:
	if session.hud == null:
		return false
	for entry in session.hud._buttons:
		if str(entry["spec"].get("id", "")) == id:
			var btn: Button = entry["button"]
			if is_instance_valid(btn):
				btn.pressed.emit()
				return true
	return false


func _card_has(session: GameSession, id: String) -> bool:
	if session.hud == null:
		return false
	for entry in session.hud._buttons:
		if str(entry["spec"].get("id", "")) == id:
			return true
	return false


func _step(session: GameSession, n: int) -> void:
	for _i in n:
		session.sim.step()


func _tile_screen(session: GameSession, tx: int, ty: int) -> Vector2:
	var world = Vector2((float(tx) + 0.5) * float(SimConst.TILE_PX), (float(ty) + 0.5) * float(SimConst.TILE_PX))
	var vp = session.get_viewport().get_visible_rect().size
	return (world - session.camera.position) * session.camera.zoom.x + vp * 0.5


func _open_dest(sim: SimWorld, b, dx: int, dy: int) -> Vector2i:
	var tx = b.tile_x + dx
	var ty = b.tile_y + dy
	if sim._footprint_clear(b, tx, ty):
		return Vector2i(tx, ty)
	for r in range(1, 12):
		for oy in range(-r, r + 1):
			for ox in range(-r, r + 1):
				if sim._footprint_clear(b, tx + ox, ty + oy):
					return Vector2i(tx + ox, ty + oy)
	return Vector2i(-1, -1)


func _open_build_tile(sim: SimWorld, fw: int, fh: int) -> Vector2i:
	for y in range(8, sim.map_h - fh - 2):
		for x in range(8, sim.map_w - fw - 2):
			var clear = true
			for yy in fh:
				for xx in fw:
					if not sim.is_walkable(x + xx, y + yy):
						clear = false
			if clear:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _save_mid_walk(session: GameSession, hall) -> void:
	if session.world != null:
		session.world.sim = session.sim
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img = session.get_viewport().get_texture().get_image()
	if img == null:
		print("  mid-walk shot skipped: no viewport image")
		return
	var art_dir = "/opt/cursor/artifacts"
	if DirAccess.dir_exists_absolute(art_dir):
		img.save_png(art_dir + "/elf-uproot-mid-walk.png")
		print("  shot ", art_dir, "/elf-uproot-mid-walk.png tile=", hall.tile_x, ",", hall.tile_y, " acc=", hall.walk_acc)
	else:
		img.save_png("/tmp/elf-uproot-mid-walk.png")
		print("  shot /tmp/elf-uproot-mid-walk.png")
