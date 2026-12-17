class_name TutorialLesson
extends RefCounted

## One short lesson. Orders go through SimWorld.issue, the same door ScenarioDriver
## uses for the demo. The live game only runs coach() (the battle's scripted
## enemy). drill() is the headless run that proves the objective can complete.
## Maps use the existing map schema. Extra soldiers are spawned after setup,
## so the map format did not change. work_pace is a match setting and is not hashed.

const PROGRESS_PATH := "user://tutorial.json"
const PACE := 10

static var _cache: Array = []

var id: String = ""
var index: int = 0
var title: String = ""
var teaches: String = ""
var kind: String = ""
var map_path: String = ""
var map_id: String = ""
var seed: int = 12345
var player_count: int = 1
var zoom: float = 1.0
var camera_tile: Vector2i = Vector2i.ZERO
var marker: Rect2i = Rect2i()
var tick_limit: int = 1200
var rally: Vector2i = Vector2i.ZERO
var spots: Dictionary = {}

var _player_sent: bool = false
var _enemy_sent: bool = false
var _enemy_spawned: int = 0
var _keep_sent: bool = false
var _used_workers: Dictionary = {}
var _issued: Dictionary = {}


static func all() -> Array:
	if _cache.is_empty():
		_cache = [_march(), _stockpile(), _foundations(), _muster(), _line(), _battle()]
		for i in _cache.size():
			_cache[i].index = i
	return _cache


static func count() -> int:
	return all().size()


static func is_open(index: int, path: String = PROGRESS_PATH) -> bool:
	if index <= 0:
		return true
	var rows = all()
	if index >= rows.size():
		return false
	var have = cleared_ids(path)
	if have.has(rows[index].id):
		return true
	return have.has(rows[index - 1].id)


static func cleared_ids(path: String = PROGRESS_PATH) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var out: Array = []
	for item in parsed.get("cleared", []):
		var name = str(item)
		if name != "":
			out.append(name)
	return out


static func mark_cleared(id: String, path: String = PROGRESS_PATH) -> void:
	var have = cleared_ids(path)
	if have.has(id):
		return
	have.append(id)
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Could not save tutorial progress to " + path)
		return
	file.store_string(JSON.stringify({"cleared": have}))
	file.close()


func prepare(sim: SimWorld) -> void:
	_player_sent = false
	_enemy_sent = false
	_enemy_spawned = 0
	_keep_sent = false
	_used_workers = {}
	_issued = {}
	sim.ai_enabled = false
	sim.work_pace = PACE
	if sim.players.is_empty():
		return
	sim.players[0].omniscient = true
	if kind == "foundations":
		sim.players[0].gold = 4000
		sim.players[0].timber = 3000
		sim.players[0].stone = 1200
	_spawn_roster(sim)
	_enemy_spawned = sim.count_role(1, "infantry") if sim.players.size() > 1 else 0
	sim._update_fog()


func coach(sim: SimWorld) -> void:
	if kind != "battle" or _enemy_sent or sim.players.size() < 2:
		return
	var foes = _army(sim, 1)
	if foes.is_empty():
		return
	var quarry: Vector2i = Vector2i(-1, -1)
	for e in sim.entities:
		if not e.alive or e.owner != 0 or e.kind != SimEntity.Kind.UNIT:
			continue
		if not _military(e):
			continue
		var here = sim.tile_of_pos(e.x, e.y)
		for id in foes:
			var foe = sim.entity_by_id(id)
			if foe == null:
				continue
			var there = sim.tile_of_pos(foe.x, foe.y)
			if maxi(absi(here.x - there.x), absi(here.y - there.y)) <= 8:
				quarry = here
				break
		if quarry.x >= 0:
			break
	if quarry.x < 0:
		return
	_send(sim, 1, foes, quarry, true)
	_enemy_sent = true


func drill(sim: SimWorld) -> void:
	match kind:
		"march":
			_drill_move(sim, false)
		"stockpile":
			_drill_gather(sim)
		"foundations":
			_drill_build(sim)
		"muster":
			_drill_train(sim)
		"line":
			_drill_move(sim, false)
		"battle":
			_drill_move(sim, true)


func done(sim: SimWorld) -> bool:
	match kind:
		"march":
			return _arrived(sim, 0, 4, 1)
		"stockpile":
			if sim.players.is_empty():
				return false
			var p = sim.players[0]
			return p.gold_deposited >= 40 and p.timber_deposited >= 20
		"foundations":
			return _complete_role(sim, 0, "barracks") and _complete_role(sim, 0, "storehouse") and _complete_role(sim, 0, "blacksmith") and _complete_role(sim, 0, "keep") and _complete_role(sim, 0, "mage_tower")
		"muster":
			return sim.count_role(0, "infantry") >= 3 and _rally_ready(sim)
		"line":
			return _arrived(sim, 0, 6, 4)
		"battle":
			return _enemy_spawned >= 3 and sim.count_role(1, "infantry") == 0
		_:
			return false


func objective_text(sim: SimWorld) -> String:
	if done(sim):
		return "Lesson complete."
	match kind:
		"march":
			return "Select the four Shieldmen and right-click the gold banner.  %d/4 there." % _inside(sim, 0)
		"stockpile":
			var p = sim.players[0]
			return "Select the Peasants. Right-click the mine and the trees, and deliver 40 gold and 20 timber to the Town Hall.  %d gold, %d timber so far." % [p.gold_deposited, p.timber_deposited]
		"foundations":
			if not _complete_role(sim, 0, "barracks") or not _complete_role(sim, 0, "storehouse") or not _complete_role(sim, 0, "blacksmith"):
				return "Select a Peasant and build a Barracks, a Storehouse, and a Blacksmith."
			if not _complete_role(sim, 0, "keep"):
				return "Select the Town Hall and press Upgrade Keep."
			return "Select a Peasant and place the Mage Tower on open grass."
		"muster":
			var trained = mini(3, sim.count_role(0, "infantry"))
			if _rally_ready(sim):
				return "Train three Shieldmen (%d/3). The Barracks rally point is set." % trained
			return "Train three Shieldmen (%d/3). Select the Barracks, then right-click open grass to set its rally point." % trained
		"line":
			return "Select all six and right-click the gold banner, infantry in front and archers behind.  %d/6 there." % _inside(sim, 0)
		"battle":
			if _army(sim, 0).is_empty() and sim.tick > 30:
				return "Your company fell. Open the tutorial menu and try the lesson again."
			return "Select your soldiers, press A, then left-click the gold banner on the orc camp.  %d Ravagers left." % sim.count_role(1, "infantry")
		_:
			return ""


func hint_text(sim: SimWorld) -> String:
	if done(sim):
		return "This lesson stays unlocked on this computer."
	match kind:
		"march":
			return "Arrow keys, the screen edge, or W Q E D move the camera. Left-click one soldier, or drag a box around all four. Right-click inside the gold rectangle. A and S pan the camera only when nothing is selected."
		"stockpile":
			return "Right-click the gold mine for gold, and right-click the trees for timber. Each Peasant carries one load back to the Town Hall."
		"foundations":
			if not _complete_role(sim, 0, "barracks") or not _complete_role(sim, 0, "storehouse") or not _complete_role(sim, 0, "blacksmith"):
				return "Hover Mage Tower. The gold line under the portrait names the Keep and the Blacksmith, and the Keep names the Barracks and the Storehouse. Right-click Mage Tower for the whole tree, then left-click open grass to place each building."
			if not _complete_role(sim, 0, "keep"):
				return "Upgrade Keep stays dim until a Barracks and a Storehouse have been placed. The gold line names whichever one is still missing."
			return "Mage Tower stays dim until the Keep is finished and a Blacksmith is up. When the button is bright, click it and left-click open grass."
		"muster":
			return "Click the Barracks so only that building is selected, not the soldiers. Press T, or Train Shieldman. Then, still with only the Barracks selected, right-click open grass. New soldiers walk to that flag."
		"line":
			return "Drag a box around the Shieldmen and the Longbowmen. Ctrl or Cmd plus 1 stores the group; press 1 to select them again, and press 1 again to center the camera. Right-click the gold banner. Gold tiles are the infantry in front. Blue tiles are the archers behind. Comma turns that facing left, period turns it right."
		"battle":
			return "A then a left-click is attack-move: they fight anyone they meet on the way to that click. The Ravagers stay put until your line gets close, then they come on together."
		_:
			return ""


func _drill_move(sim: SimWorld, attack: bool) -> void:
	if _player_sent:
		return
	var ids = _army(sim, 0)
	if ids.is_empty():
		return
	var tile = Vector2i(marker.position.x + marker.size.x / 2, marker.position.y + marker.size.y / 2)
	_send(sim, 0, ids, tile, attack)
	_player_sent = true


func _drill_gather(sim: SimWorld) -> void:
	if _player_sent:
		return
	var workers = sim.units_with_role(0, "worker")
	workers.sort()
	if workers.size() < 3:
		return
	var hall = sim.town_hall(0)
	if hall == null:
		return
	var hx = hall.tile_x * SimConst.FP
	var hy = hall.tile_y * SimConst.FP
	var mine = sim.nearest_resource_id(hx, hy, SimConst.RES_GOLD)
	var tree = sim.nearest_resource_id(hx, hy, SimConst.RES_TIMBER)
	if mine == 0 or tree == 0:
		return
	sim.issue(0, SimCommand.Type.GATHER, [workers[0], workers[1]], mine, 0, 0, "")
	sim.issue(0, SimCommand.Type.GATHER, [workers[2]], tree, 0, 0, "")
	_player_sent = true


func _drill_build(sim: SimWorld) -> void:
	_release_finished(sim)
	if not _complete_role(sim, 0, "barracks") or not _complete_role(sim, 0, "storehouse") or not _complete_role(sim, 0, "blacksmith"):
		_try_build(sim, "human_barracks")
		_try_build(sim, "human_storehouse")
		_try_build(sim, "human_blacksmith")
		return
	if not _complete_role(sim, 0, "keep"):
		var hall = sim.town_hall(0)
		if hall != null and hall.upgrade_to == "":
			if _keep_sent and sim.tick % 40 == 0:
				_keep_sent = false
			if not _keep_sent and sim.build_gate(0, "human_keep") == "":
				sim.issue(0, SimCommand.Type.UPGRADE, [hall.id], 0, 0, 0, "human_keep")
				_keep_sent = true
		return
	_try_build(sim, "human_mage_tower")


func _drill_train(sim: SimWorld) -> void:
	var yards = sim.completed_ids_with_role(0, "barracks")
	if yards.is_empty():
		return
	var yard = int(yards[0])
	var b = sim.entity_by_id(yard)
	if b != null and not b.rally_set:
		sim.issue(0, SimCommand.Type.RALLY, [yard], 0, rally.x, rally.y, "")
	var have = sim.count_role(0, "infantry") + sim.queued_role(0, "infantry")
	if have >= 3 or sim.pending_command_count(0, SimCommand.Type.TRAIN) > 0:
		return
	if sim.train_block_reason(yard, "human_shieldman") == "":
		sim.issue(0, SimCommand.Type.TRAIN, [yard], 0, 0, 0, "human_shieldman")


func _try_build(sim: SimWorld, building_id: String) -> void:
	var data = sim.lib.building(building_id)
	if data == null:
		return
	if sim.buildings_with_role(0, data.role).size() > 0:
		return
	if _issued.has(building_id):
		if sim.tick < int(_issued[building_id]) + 80:
			return
		_issued.erase(building_id)
		var keep := {}
		for wid in _used_workers.keys():
			if str(_used_workers[wid]) != building_id:
				keep[wid] = _used_workers[wid]
		_used_workers = keep
	if sim.build_gate(0, building_id) != "":
		return
	var worker = _idle_worker(sim)
	if worker == 0:
		return
	for spot in spots.get(building_id, []):
		var tile: Vector2i = spot
		if not sim.can_place(0, building_id, tile.x, tile.y):
			continue
		sim.issue(0, SimCommand.Type.BUILD, [worker], 0, tile.x, tile.y, building_id)
		_used_workers[worker] = building_id
		_issued[building_id] = sim.tick
		return


func _release_finished(sim: SimWorld) -> void:
	var keep := {}
	for wid in _used_workers.keys():
		var building_id = str(_used_workers[wid])
		var data = sim.lib.building(building_id)
		if data != null and _complete_role(sim, 0, data.role):
			continue
		keep[wid] = building_id
	_used_workers = keep


func _idle_worker(sim: SimWorld) -> int:
	var ids = sim.units_with_role(0, "worker")
	ids.sort()
	for id in ids:
		if _used_workers.has(id):
			continue
		var e = sim.entity_by_id(id)
		if e != null and (e.order == SimEntity.Order.IDLE or e.order == SimEntity.Order.GATHER):
			return id
	return 0


func _send(sim: SimWorld, player: int, ids: Array, tile: Vector2i, attack: bool) -> void:
	var goals = sim.plan_group_goals(ids, tile, player)
	var type = SimCommand.Type.ATTACK_MOVE if attack else SimCommand.Type.MOVE
	sim.issue(player, type, ids, 0, tile.x, tile.y, "", -1, goals)


func _arrived(sim: SimWorld, player: int, need: int, spread: int) -> bool:
	var total = 0
	var settled = 0
	var tiles := {}
	for e in sim.entities:
		if not e.alive or e.owner != player or e.kind != SimEntity.Kind.UNIT or not _military(e):
			continue
		total += 1
		if not _settled(sim, e):
			continue
		settled += 1
		var t = sim.tile_of_pos(e.x, e.y)
		tiles["%d,%d" % [t.x, t.y]] = true
	return total >= need and settled >= need and tiles.size() >= spread


func _inside(sim: SimWorld, player: int) -> int:
	var n = 0
	for e in sim.entities:
		if not e.alive or e.owner != player or e.kind != SimEntity.Kind.UNIT or not _military(e):
			continue
		if marker.has_point(sim.tile_of_pos(e.x, e.y)):
			n += 1
	return n


func _settled(sim: SimWorld, e: SimEntity) -> bool:
	var t = sim.tile_of_pos(e.x, e.y)
	if not marker.has_point(t):
		return false
	if e.order == SimEntity.Order.IDLE:
		return true
	return t == Vector2i(e.dest_tx, e.dest_ty)


func _complete_role(sim: SimWorld, player: int, role: String) -> bool:
	for id in sim.buildings_with_role(player, role):
		var e = sim.entity_by_id(id)
		if e != null and e.complete:
			return true
	return false


func _rally_ready(sim: SimWorld) -> bool:
	for id in sim.buildings_with_role(0, "barracks"):
		var e = sim.entity_by_id(id)
		if e != null and e.rally_set:
			return true
	return false


func _army(sim: SimWorld, player: int) -> Array:
	var ids: Array = []
	for e in sim.entities:
		if e.alive and e.owner == player and e.kind == SimEntity.Kind.UNIT and _military(e):
			ids.append(e.id)
	ids.sort()
	return ids


func _military(e: SimEntity) -> bool:
	return e.role == "infantry" or e.role == "pike" or e.role == "ranged" or e.role == "cavalry" or e.role == "siege"


func _spawn_roster(sim: SimWorld) -> void:
	match kind:
		"march":
			_put(sim, 0, "human_shieldman", [Vector2i(11, 11), Vector2i(12, 11), Vector2i(13, 11), Vector2i(12, 12)])
		"muster":
			sim.debug_spawn_building(0, "human_barracks", 16, 11)
		"line":
			_put(sim, 0, "human_shieldman", [Vector2i(10, 12), Vector2i(11, 12), Vector2i(12, 12), Vector2i(11, 13)])
			_put(sim, 0, "human_longbowman", [Vector2i(10, 15), Vector2i(12, 15)])
		"battle":
			_put(sim, 0, "human_shieldman", [Vector2i(12, 12), Vector2i(13, 12), Vector2i(14, 12), Vector2i(12, 13), Vector2i(13, 13)])
			_put(sim, 0, "human_longbowman", [Vector2i(12, 16), Vector2i(13, 16), Vector2i(14, 16)])
			_put(sim, 1, "orc_ravager", [Vector2i(28, 12), Vector2i(29, 13), Vector2i(30, 12)])


func _put(sim: SimWorld, player: int, unit_id: String, tiles: Array) -> void:
	for tile in tiles:
		var t: Vector2i = tile
		if not sim.is_walkable(t.x, t.y) or sim._unit_on_tile(t.x, t.y) != 0:
			push_error("Tutorial spawn blocked %s at %s" % [unit_id, t])
			continue
		sim.debug_spawn(player, unit_id, t.x, t.y)


static func _blank(id: String, title: String, teaches: String, kind: String, map_id: String) -> TutorialLesson:
	var lesson = TutorialLesson.new()
	lesson.id = id
	lesson.title = title
	lesson.teaches = teaches
	lesson.kind = kind
	lesson.map_id = map_id
	lesson.map_path = "res://data/map_%s.json" % map_id
	return lesson


static func _march() -> TutorialLesson:
	var lesson = _blank("march", "Eyes and Orders", "camera, selecting, and moving", "march", "tutorial_march")
	lesson.camera_tile = Vector2i(18, 12)
	lesson.marker = Rect2i(22, 8, 8, 8)
	lesson.zoom = 0.85
	lesson.tick_limit = 900
	return lesson


static func _stockpile() -> TutorialLesson:
	var lesson = _blank("stockpile", "The Stockpile", "gathering gold and timber", "stockpile", "tutorial_stockpile")
	lesson.camera_tile = Vector2i(12, 12)
	lesson.zoom = 1.0
	lesson.tick_limit = 2000
	return lesson


static func _foundations() -> TutorialLesson:
	var lesson = _blank("foundations", "Foundations", "buildings, and why a Mage Tower needs a Keep", "foundations", "tutorial_foundations")
	lesson.camera_tile = Vector2i(18, 18)
	lesson.zoom = 0.85
	lesson.tick_limit = 3500
	lesson.spots = {
		"human_barracks": [Vector2i(16, 14), Vector2i(16, 22), Vector2i(28, 14)],
		"human_storehouse": [Vector2i(16, 22), Vector2i(22, 22), Vector2i(28, 18)],
		"human_blacksmith": [Vector2i(22, 14), Vector2i(22, 22), Vector2i(28, 22)],
		"human_mage_tower": [Vector2i(22, 20), Vector2i(28, 14), Vector2i(28, 20)],
	}
	return lesson


static func _muster() -> TutorialLesson:
	var lesson = _blank("muster", "The Muster", "training troops and rally points", "muster", "tutorial_muster")
	lesson.camera_tile = Vector2i(16, 14)
	lesson.rally = Vector2i(20, 18)
	lesson.zoom = 1.0
	lesson.tick_limit = 1200
	return lesson


static func _line() -> TutorialLesson:
	var lesson = _blank("line", "The Line", "formations, groups, and deployment", "line", "tutorial_line")
	lesson.camera_tile = Vector2i(20, 13)
	lesson.marker = Rect2i(26, 8, 10, 10)
	lesson.zoom = 0.75
	lesson.tick_limit = 1200
	return lesson


static func _battle() -> TutorialLesson:
	var lesson = _blank("battle", "First Blood", "a short guided battle", "battle", "tutorial_battle")
	lesson.player_count = 2
	lesson.camera_tile = Vector2i(21, 14)
	lesson.marker = Rect2i(26, 10, 8, 8)
	lesson.zoom = 0.65
	lesson.tick_limit = 4000
	return lesson
