class_name CombatFxShots
extends Node2D

## Stages a tiny fight and saves the four view effects. The match is throwaway.
## It never runs as part of the hashed tests.

var sim: SimWorld
var world: WorldView
var camera: Camera2D
var phase: String = "seed"
var hold: float = 0.0
var busy: bool = false
var origin: Vector2i = Vector2i.ZERO
var melee_a: SimEntity
var melee_b: SimEntity
var patient: SimEntity
var cleric: SimEntity
var farm: SimEntity
var archer: SimEntity
var barracks: SimEntity
var mage: SimEntity
var dummy: SimEntity
var mage_b: SimEntity
var farm_hp: int = 0
var dummy_hp: int = 0
var barracks_hp: int = 0
var took := {}
var stepped: int = 0
var flight_only: bool = false
var impact_only: bool = false
var impact_marks: int = 0
var known_farm_shots: Dictionary = {}
var counted_hits: Dictionary = {}
var flight_phase: String = "seed"


func _ready() -> void:
	if flight_only:
		_boot_flight()
	elif impact_only:
		_boot_impacts()
	else:
		_boot()


func _boot() -> void:
	var lib = DataLibrary.load_default()
	sim = SimWorld.new(lib, 12345)
	sim.ai_enabled = false
	sim.setup("res://data/map_skirmish.json")
	if sim.players.is_empty():
		print("FX SHOT FAIL no players")
		get_tree().quit(1)
		return
	sim.players[0].omniscient = true
	origin = _find_clear(18, 14)
	if origin.x < 0:
		origin = _find_clear(16, 12)
	if origin.x < 0:
		print("FX SHOT FAIL no clear ground ", _largest_clear())
		get_tree().quit(1)
		return
	var ox = origin.x
	var oy = origin.y
	melee_a = _unit(0, "human_shieldman", ox + 6, oy + 8)
	melee_b = _unit(1, "orc_ravager", ox + 7, oy + 8)
	patient = _unit(0, "human_shieldman", ox + 2, oy + 10)
	cleric = _unit(0, "human_cleric", ox + 3, oy + 10)
	farm = sim.debug_spawn_building(1, "orc_farm", ox + 1, oy + 1)
	archer = _unit(0, "human_longbowman", ox + 2, oy + 6)
	barracks = sim.debug_spawn_building(1, "orc_barracks", ox + 12, oy + 1)
	mage = _unit(0, "human_battlemage", ox + 8, oy + 10)
	dummy = _unit(1, "orc_ravager", ox + 13, oy + 10)
	mage_b = _unit(0, "human_battlemage", ox + 9, oy + 6)
	if melee_a == null or melee_b == null or patient == null or cleric == null:
		print("FX SHOT FAIL unit spawn")
		get_tree().quit(1)
		return
	if farm == null or archer == null or barracks == null or mage == null or dummy == null or mage_b == null:
		print("FX SHOT FAIL ranged spawn")
		get_tree().quit(1)
		return
	patient.hp = 36
	_fight(melee_a, melee_b)
	_fight(melee_b, melee_a)
	_fight(archer, farm)
	_fight(mage, dummy)
	_fight(mage_b, barracks)
	for e in [patient, cleric, dummy]:
		e.order = SimEntity.Order.IDLE
		e.auto_acquire = false
		e.target_id = 0
	farm_hp = farm.hp
	dummy_hp = dummy.hp
	barracks_hp = barracks.hp
	world = WorldView.new()
	world.sim = sim
	world.name = "World"
	add_child(world)
	camera = Camera2D.new()
	camera.name = "Camera"
	camera.enabled = true
	camera.position_smoothing_enabled = false
	camera.zoom = Vector2(1.8, 1.8)
	world.add_child(camera)
	camera.make_current()
	_look(_world_of(melee_a), 2.2)
	print("FX STAGE origin %s farm %s mage %s" % [origin, _tile_of(farm), _tile_of(mage)])


func _process(delta: float) -> void:
	if impact_only:
		_process_impacts(delta)
		return
	if flight_only:
		_process_flight(delta)
		return
	if busy or sim == null:
		return
	if phase == "seed":
		phase = "open"
		return
	if phase == "open":
		_step_once()
		phase = "watch"
		hold = 0.0
		return
	if phase.begins_with("hold"):
		hold += delta
		if hold >= _hold_for(phase):
			_capture(phase.trim_prefix("hold-"), _after_hold(phase))
		return
	hold += delta
	if not took.has("blood") and world.combat_count("blood") > 0:
		_begin_hold("blood", _world_of(melee_a), 2.3)
		return
	if not took.has("heal") and world.combat_count("plus") > 0:
		_begin_hold("heal", _head(patient), 2.4)
		return
	if not took.has("fireball") and _flight_ready(dummy.id):
		_begin_hold("fireball", _mid(mage, dummy), 1.55)
		return
	if not took.has("building") and farm.hp < farm_hp and world.combat_count("chip") > 0:
		_begin_hold("building", _strike_cam(farm, archer), 2.4)
		return
	if not took.has("fireball-hit") and dummy.hp < dummy_hp and world.combat_count("flash") > 0:
		_begin_hold("fireball-hit", _world_of(dummy), 2.15)
		return
	if not took.has("fireball-building") and barracks.hp < barracks_hp and world.combat_count("flash") > 0:
		_begin_hold("fireball-building", _strike_cam(barracks, mage_b), 2.15)
		return
	if took.size() >= 6:
		print("FX SHOTS done")
		get_tree().quit(0)
		return
	if hold > 12.0 or stepped > 240:
		print("FX SHOT FAIL stuck took=", took, " tick=", sim.tick, " blood=", world.combat_count("blood"), " plus=", world.combat_count("plus"), " chip=", world.combat_count("chip"), " flash=", world.combat_count("flash"), " farm=", farm.hp, "/", farm_hp, " dummy=", dummy.hp, "/", dummy_hp, " pit=", barracks.hp, "/", barracks_hp)
		get_tree().quit(1)
		return
	_step_once()


func _begin_hold(which: String, at: Vector2, zoom: float) -> void:
	_look(at, zoom)
	phase = "hold-" + which
	hold = 0.0


func _hold_for(which: String) -> float:
	if which.ends_with("blood"):
		return 0.05
	if which.ends_with("heal"):
		return 0.18
	if which.ends_with("fireball"):
		return 0.02
	if which.ends_with("building"):
		return 0.09
	return 0.06


func _after_hold(which: String) -> String:
	took[which.trim_prefix("hold-")] = true
	if took.size() >= 6:
		return "done"
	return "watch"


func _step_once() -> void:
	sim.step()
	stepped += 1
	for e in sim.entities:
		e.prev_x = e.x
		e.prev_y = e.y


func _flight_ready(target_id: int) -> bool:
	for e in sim.entities:
		if not e.alive or e.kind != SimEntity.Kind.PROJECTILE or e.attack_type != "magic":
			continue
		if e.target_id != target_id:
			continue
		var dx = float(e.proj_x - e.proj_sx)
		var dy = float(e.proj_y - e.proj_sy)
		var total = sqrt(dx * dx + dy * dy)
		if total < 1.0:
			continue
		var done = sqrt(float(e.x - e.proj_sx) * float(e.x - e.proj_sx) + float(e.y - e.proj_sy) * float(e.y - e.proj_sy))
		if done / total >= 0.32 and done / total <= 0.72 and world.combat_count("flame") > 0:
			return true
	return false


func _capture(stem: String, next_phase: String) -> void:
	busy = true
	phase = next_phase
	await RenderingServer.frame_post_draw
	var img = get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("/opt/cursor/artifacts")
	var path = "/opt/cursor/artifacts/combat-fx-%s.png" % stem
	var err = img.save_png(path)
	print("FX SHOT ", path, " err=", err, " tick=", sim.tick)
	busy = false
	hold = 0.0
	if next_phase == "done":
		print("FX SHOTS done")
		get_tree().quit(0)


func _fight(att: SimEntity, tgt: SimEntity) -> void:
	att.order = SimEntity.Order.ATTACK
	att.target_id = tgt.id
	att.auto_acquire = false
	att.path.clear()


func _unit(owner: int, type_id: String, tx: int, ty: int) -> SimEntity:
	if not sim.is_walkable(tx, ty):
		print("FX SHOT blocked ", type_id, " ", tx, ",", ty)
		return null
	return sim.debug_spawn(owner, type_id, tx, ty)


func _largest_clear() -> String:
	var best_w = 0
	var best_h = 0
	var best_at = Vector2i.ZERO
	for y in range(2, sim.map_h - 2):
		var run = 0
		for x in range(2, sim.map_w - 2):
			if sim.is_walkable(x, y):
				run += 1
				if run > best_w:
					best_w = run
					best_at = Vector2i(x - run + 1, y)
			else:
				run = 0
	for x in range(2, sim.map_w - 2):
		var run = 0
		for y in range(2, sim.map_h - 2):
			if sim.is_walkable(x, y):
				run += 1
				best_h = maxi(best_h, run)
			else:
				run = 0
	return "row %d col %d at %s" % [best_w, best_h, best_at]


func _find_clear(w: int, h: int) -> Vector2i:
	for y in range(3, sim.map_h - h - 1):
		for x in range(3, sim.map_w - w - 1):
			var ok = true
			for yy in h:
				if not ok:
					break
				for xx in w:
					if not sim.is_walkable(x + xx, y + yy):
						ok = false
						break
			if ok:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _look(at: Vector2, zoom: float) -> void:
	camera.position = at
	camera.zoom = Vector2(zoom, zoom)


func _world_of(e: SimEntity) -> Vector2:
	return Vector2(float(e.x) / float(SimConst.FP) * SimConst.TILE_PX, float(e.y) / float(SimConst.FP) * SimConst.TILE_PX - 20.0)


func _head(e: SimEntity) -> Vector2:
	return _world_of(e) + Vector2(0, -30)


func _mid(a: SimEntity, b: SimEntity) -> Vector2:
	return (_world_of(a) + _world_of(b)) * 0.5


func _strike_cam(building: SimEntity, shooter: SimEntity) -> Vector2:
	var center = Vector2((float(building.tile_x) + float(building.fw) * 0.5) * SimConst.TILE_PX, (float(building.tile_y) + float(building.fh) * 0.5) * SimConst.TILE_PX)
	var from = _world_of(shooter)
	return center.lerp(from, 0.28)


func _tile_of(e: SimEntity) -> String:
	return "%d,%d" % [e.tile_x, e.tile_y]


func _boot_impacts() -> void:
	var lib = DataLibrary.load_default()
	sim = SimWorld.new(lib, 11)
	sim.ai_enabled = false
	sim.setup("res://data/map_skirmish.json")
	sim.players[0].omniscient = true
	origin = _find_clear(16, 12)
	if origin.x < 0:
		print("FX IMPACT FAIL ground")
		get_tree().quit(1)
		return
	var ox = origin.x
	var oy = origin.y
	var farm = sim.debug_spawn_building(1, "orc_farm", ox + 6, oy + 2)
	var archers = [
		_unit(0, "human_longbowman", ox + 1, oy + 6),
		_unit(0, "human_longbowman", ox + 2, oy + 8),
		_unit(0, "human_longbowman", ox + 1, oy + 10),
	]
	var bruiser = _unit(0, "human_shieldman", ox + 10, oy + 8)
	var foe = _unit(1, "orc_ravager", ox + 11, oy + 8)
	if farm == null or bruiser == null or foe == null:
		print("FX IMPACT FAIL spawn")
		get_tree().quit(1)
		return
	var delay = 0
	for a in archers:
		if a == null:
			print("FX IMPACT FAIL archer")
			get_tree().quit(1)
			return
		_fight(a, farm)
		a.attack_cd = delay
		delay += 16
	_fight(bruiser, foe)
	_fight(foe, bruiser)
	world = WorldView.new()
	world.sim = sim
	world.name = "World"
	add_child(world)
	camera = Camera2D.new()
	camera.enabled = true
	world.add_child(camera)
	camera.make_current()
	_look(_strike_cam(farm, archers[0]), 2.1)
	print("FX IMPACT stage ", origin)


func _process_impacts(delta: float) -> void:
	if busy or sim == null:
		return
	if flight_phase == "seed":
		flight_phase = "open"
		return
	if flight_phase == "open":
		_step_once()
		flight_phase = "watch"
		return
	if flight_phase.begins_with("hold"):
		hold += delta
		if hold >= 0.07:
			var stem = flight_phase.trim_prefix("hold-")
			_capture_flight(stem)
		return
	if not took.has("blood-heavy") and world.combat_count("blood") > 0:
		var pair = _melee_pair()
		if pair != null:
			_look(_world_of(pair), 2.4)
		flight_phase = "hold-blood-heavy"
		hold = 0.0
		return
	if not took.has("aim") and _farm_arrow_along() >= 0.42 and _farm_arrow_along() <= 0.7:
		var farm = _farm()
		var arrow = _farm_arrow()
		if farm != null and arrow != null:
			var pose = world._projectile_pose(arrow)
			_look(pose["pos"], 2.15)
		flight_phase = "hold-aim"
		hold = 0.0
		return
	if _note_farm_hit() and impact_marks <= 3 and not took.has("hit-%d" % impact_marks):
		var farm = _farm()
		if farm != null:
			_look(Vector2((float(farm.tile_x) + float(farm.fw) * 0.5) * SimConst.TILE_PX, (float(farm.tile_y) + 0.35) * SimConst.TILE_PX), 2.35)
		flight_phase = "hold-hit-%d" % impact_marks
		hold = 0.0
		return
	if took.has("hit-3"):
		print("FX IMPACT done")
		get_tree().quit(0)
		return
	if stepped > 120:
		print("FX IMPACT FAIL took=", took, " tick=", sim.tick)
		get_tree().quit(1)
		return
	_step_once()


func _note_farm_hit() -> bool:
	var farm = _farm()
	if farm == null:
		return false
	var live := {}
	for e in sim.entities:
		if e.alive and e.kind == SimEntity.Kind.PROJECTILE and e.target_id == farm.id:
			live[e.id] = true
			known_farm_shots[e.id] = true
	for id in known_farm_shots.keys():
		if live.has(id) or counted_hits.has(id):
			continue
		counted_hits[id] = true
		impact_marks = counted_hits.size()
		return true
	return false


func _farm():
	for e in sim.entities:
		if e.alive and e.kind == SimEntity.Kind.BUILDING and e.type_id == "orc_farm":
			return e
	return null


func _farm_arrow():
	var farm = _farm()
	if farm == null:
		return null
	var best = null
	var best_along = -1.0
	for e in sim.entities:
		if not e.alive or e.kind != SimEntity.Kind.PROJECTILE or e.target_id != farm.id:
			continue
		var along = _along(e)
		if along > best_along:
			best = e
			best_along = along
	return best


func _farm_arrow_along() -> float:
	var arrow = _farm_arrow()
	if arrow == null:
		return -1.0
	return _along(arrow)


func _melee_pair():
	for e in sim.entities:
		if e.alive and e.kind == SimEntity.Kind.UNIT and e.type_id == "human_shieldman":
			return e
	return null


func _boot_flight() -> void:
	var lib = DataLibrary.load_default()
	sim = SimWorld.new(lib, 7)
	sim.ai_enabled = false
	sim.setup("res://data/map_skirmish.json")
	sim.players[0].omniscient = true
	origin = _find_clear(16, 12)
	if origin.x < 0:
		print("FX FLIGHT FAIL ground")
		get_tree().quit(1)
		return
	var ox = origin.x
	var oy = origin.y
	var archers = [
		_unit(0, "human_longbowman", ox + 1, oy + 6),
		_unit(0, "human_longbowman", ox + 1, oy + 7),
		_unit(0, "human_longbowman", ox + 1, oy + 8),
	]
	var volley = _unit(1, "orc_ravager", ox + 7, oy + 7)
	var mangonel = _unit(0, "human_mangonel", ox + 1, oy + 2)
	var stone_tgt = _unit(1, "orc_ravager", ox + 9, oy + 2)
	var tower = sim.debug_spawn_building(0, "human_arrow_tower", ox + 12, oy + 4)
	var tower_tgt = _unit(1, "orc_ravager", ox + 12, oy + 10)
	var mage = _unit(0, "human_battlemage", ox + 4, oy + 10)
	var mage_tgt = _unit(1, "orc_ravager", ox + 9, oy + 10)
	if volley == null or mangonel == null or stone_tgt == null or tower == null or tower_tgt == null or mage == null or mage_tgt == null:
		print("FX FLIGHT FAIL spawn")
		get_tree().quit(1)
		return
	for a in archers:
		if a == null:
			print("FX FLIGHT FAIL archer")
			get_tree().quit(1)
			return
		_fight(a, volley)
	_fight(mangonel, stone_tgt)
	_fight(mage, mage_tgt)
	for e in [volley, stone_tgt, tower_tgt, mage_tgt]:
		e.order = SimEntity.Order.IDLE
		e.auto_acquire = false
		e.hp = e.hp_max
	world = WorldView.new()
	world.sim = sim
	world.name = "World"
	add_child(world)
	camera = Camera2D.new()
	camera.enabled = true
	world.add_child(camera)
	camera.make_current()
	print("FX FLIGHT stage ", origin)


func _process_flight(delta: float) -> void:
	if busy or sim == null:
		return
	if flight_phase == "seed":
		flight_phase = "open"
		return
	if flight_phase == "open":
		_step_once()
		flight_phase = "watch"
		return
	if flight_phase.begins_with("hold"):
		hold += delta
		if hold >= 0.06:
			var stem = flight_phase.trim_prefix("hold-")
			_capture_flight(stem)
		return
	var order = ["arrow", "boulder", "tower", "fireball"]
	for style in order:
		if took.has(style):
			continue
		if _style_ready(style):
			_frame_flight(style)
			flight_phase = "hold-" + style
			hold = 0.0
			return
	if took.size() >= 4:
		print("FX FLIGHT done")
		get_tree().quit(0)
		return
	if stepped > 80:
		print("FX FLIGHT FAIL took=", took, " tick=", sim.tick)
		get_tree().quit(1)
		return
	_step_once()


func _style_ready(style: String) -> bool:
	for e in sim.entities:
		if not e.alive or e.kind != SimEntity.Kind.PROJECTILE:
			continue
		if world._shot_style(e) != style:
			continue
		var along = _along(e)
		if along >= 0.30 and along <= 0.62:
			return true
	return false


func _frame_flight(style: String) -> void:
	var spots: Array = []
	var focus: Vector2 = Vector2.ZERO
	var zoom = 1.8
	for e in sim.entities:
		if not e.alive or e.kind != SimEntity.Kind.PROJECTILE:
			continue
		if world._shot_style(e) != style:
			continue
		var pose = world._projectile_pose(e)
		var pos: Vector2 = pose["pos"]
		spots.append(pos)
		if style == "boulder":
			var ground: Vector2 = pose["ground"]
			focus = ground + Vector2(0, -float(pose["lift"]) * 0.42)
			zoom = 1.4
		elif style == "tower":
			focus = pos
			zoom = 2.35
		elif style == "fireball":
			focus = pos
			zoom = 1.65
	if style == "arrow" and not spots.is_empty():
		var acc = Vector2.ZERO
		for p in spots:
			acc += p
		focus = acc / float(spots.size())
		zoom = 1.85
	if spots.is_empty():
		return
	_look(focus, zoom)


func _along(e: SimEntity) -> float:
	var dx = float(e.proj_x - e.proj_sx)
	var dy = float(e.proj_y - e.proj_sy)
	var total = sqrt(dx * dx + dy * dy)
	if total < 1.0:
		return 1.0
	var done = sqrt(float(e.x - e.proj_sx) * float(e.x - e.proj_sx) + float(e.y - e.proj_sy) * float(e.y - e.proj_sy))
	return done / total


func _capture_flight(stem: String) -> void:
	busy = true
	took[stem] = true
	flight_phase = "watch"
	await RenderingServer.frame_post_draw
	var img = get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("/opt/cursor/artifacts")
	var folder = "impact" if impact_only else "projectile"
	var path = "/opt/cursor/artifacts/%s-%s.png" % [folder, stem]
	var err = img.save_png(path)
	print("FX FLIGHT ", path, " err=", err, " tick=", sim.tick)
	busy = false
	hold = 0.0
	if flight_only and took.size() >= 4:
		print("FX FLIGHT done")
		get_tree().quit(0)
	if impact_only and took.has("hit-3"):
		print("FX IMPACT done")
		get_tree().quit(0)
