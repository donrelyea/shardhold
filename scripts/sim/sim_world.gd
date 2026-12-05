class_name SimWorld
extends RefCounted

## Lockstep world. `step()` is the only way time moves.
## Order inside a tick:
##   1. Apply commands whose tick equals the new tick (player id, then seq).
##   2. Snapshot previous positions for the renderer.
##   3. Recalculate supply.
##   4. Advance buildings (training).
##   5. Advance units in ascending id order. Damage is buffered.
##   6. Apply buffered damage.
##   7. Remove the dead and flush units spawned this tick.
##   8. Separate living units from the pre-separation snapshot.
##   9. Recalculate supply and defeat flags.
##  10. Advance the RNG once, then hash.

class Player:
	var id: int = 0
	var faction: String = ""
	var gold: int = 0
	var timber: int = 0
	var stone: int = 0
	var supply: int = 0
	var gold_deposited: int = 0
	var timber_deposited: int = 0
	var stone_deposited: int = 0
	var units_trained: int = 0
	var defeated: bool = false


var lib: DataLibrary
var rng: SimRng
var pathfinder = Pathfinder.new()
var seed: int = 1
var map_id: String = ""
var map_w: int = 0
var map_h: int = 0
var terrain = PackedByteArray()
var occupancy = PackedInt32Array()
var terrain_rev: int = 0

var entities: Array = []
var players: Array = []
var tick: int = 0
var next_id: int = 1
var next_seq: int = 1
var damage_events: int = 0
var last_hash: int = 0
var ai_enabled: bool = true
var desync: bool = false
var desync_reason: String = ""
var recorder: ReplayLog = null

var _by_id: Dictionary = {}
var _pending: Dictionary = {}
var _incoming: Array = []
var _damage: Dictionary = {}
var _in_tick: bool = false
var _expected: Dictionary = {}
var _walk = PackedByteArray()
var _nav_dirty: bool = true
var orc_ai: OrcAI = OrcAI.new()


func _init(library: DataLibrary, seed_value: int) -> void:
	lib = library
	seed = seed_value
	rng = SimRng.new(seed_value)


func setup(map_path: String) -> void:
	var text = FileAccess.get_file_as_string(map_path)
	var def = JSON.parse_string(text)
	if typeof(def) != TYPE_DICTIONARY:
		push_error("Bad map: " + map_path)
		return
	var built: Dictionary = MapBuilder.build(def)
	map_w = int(built["width"])
	map_h = int(built["height"])
	map_id = str(built["id"])
	terrain = built["terrain"]
	occupancy = PackedInt32Array()
	occupancy.resize(map_w * map_h)
	occupancy.fill(0)
	for mine in built["mines"]:
		_spawn_mine(int(mine.x), int(mine.y), int(mine.w), int(mine.h), int(mine.amount))
	for y in map_h:
		for x in map_w:
			if terrain[y * map_w + x] == SimConst.TILE_TREE:
				_spawn_tree(x, y, int(built["timber_per_tree"]))
	var starts: Array = built["starts"].duplicate()
	starts.sort_custom(func(a, b):
		return int(a["player"]) < int(b["player"])
	)
	for start in starts:
		_spawn_player(start)
	_recalc_supply()
	_update_defeat()
	last_hash = hash_state()
	if recorder != null:
		recorder.map_id = map_id
		recorder.seed = seed
		recorder.add_checksum(0, last_hash)


func step() -> void:
	var exec = tick + 1
	_in_tick = true
	_apply_commands(exec)
	for e in entities:
		e.prev_x = e.x
		e.prev_y = e.y
	_recalc_supply()
	_update_buildings()
	_update_units()
	_apply_damage()
	_remove_dead()
	_flush_spawns()
	_separate_units()
	_recalc_supply()
	_update_defeat()
	tick = exec
	_in_tick = false
	rng.next_u32()
	last_hash = hash_state()
	if recorder != null and tick % SimConst.CHECKSUM_EVERY == 0:
		recorder.add_checksum(tick, last_hash)
	_check_expected()
	if ai_enabled:
		orc_ai.on_tick(self)


func issue(player: int, type: int, entity_ids: Array, target_id: int, x: int, y: int, type_name: String, delay: int = -1) -> void:
	var cmd = SimCommand.new()
	var d = SimConst.INPUT_DELAY if delay < 0 else delay
	if d < 1:
		d = 1
	cmd.tick = tick + d
	cmd.seq = next_seq
	next_seq += 1
	cmd.player = player
	cmd.type = type
	cmd.target_id = target_id
	cmd.x = x
	cmd.y = y
	cmd.type_name = type_name
	for v in entity_ids:
		cmd.entity_ids.append(int(v))
	cmd.entity_ids.sort()
	_enqueue(cmd)
	if recorder != null:
		recorder.add_command(cmd)


func install_replay(log: ReplayLog) -> void:
	ai_enabled = false
	for row in log.commands:
		_enqueue(SimCommand.from_dict(row))
	_expected.clear()
	for row in log.checksums:
		_expected[int(row["tick"])] = int(row["hash"]) & 0xFFFFFFFF
	_check_expected()


func hash_state() -> int:
	var h = StateHash.OFFSET
	h = StateHash.mix(h, 1)
	h = StateHash.mix(h, tick)
	h = StateHash.mix(h, rng.state)
	h = StateHash.mix(h, next_id)
	h = StateHash.mix(h, damage_events)
	h = StateHash.mix(h, players.size())
	for p in players:
		h = StateHash.mix(h, p.id)
		h = StateHash.text(h, p.faction)
		h = StateHash.mix(h, p.gold)
		h = StateHash.mix(h, p.timber)
		h = StateHash.mix(h, p.stone)
		h = StateHash.mix(h, p.supply)
		h = StateHash.mix(h, p.gold_deposited)
		h = StateHash.mix(h, p.timber_deposited)
		h = StateHash.mix(h, p.stone_deposited)
		h = StateHash.mix(h, p.units_trained)
		h = StateHash.mix(h, 1 if p.defeated else 0)
	h = StateHash.mix(h, entities.size())
	for e in entities:
		h = _hash_entity(h, e)
	return h


func entity_by_id(id: int):
	return _by_id.get(id, null)


func is_walkable(tx: int, ty: int) -> bool:
	if tx < 0 or ty < 0 or tx >= map_w or ty >= map_h:
		return false
	var i = ty * map_w + tx
	return terrain[i] == SimConst.TILE_GRASS and occupancy[i] == 0


func can_place(player: int, building_id: String, tx: int, ty: int) -> bool:
	var b = lib.building(building_id)
	if b == null:
		return false
	if tx < 0 or ty < 0 or tx + b.fw > map_w or ty + b.fh > map_h:
		return false
	for y in b.fh:
		for x in b.fw:
			var cx = tx + x
			var cy = ty + y
			if not is_walkable(cx, cy):
				return false
			if _unit_on_tile(cx, cy) != 0:
				return false
	return player >= 0


func can_afford_building(player: int, building_id: String) -> bool:
	var b = lib.building(building_id)
	if b == null or player < 0 or player >= players.size():
		return false
	var p = players[player]
	return p.gold >= b.gold and p.timber >= b.timber and p.stone >= b.stone


func can_afford_unit(player: int, unit_id: String) -> bool:
	var u = lib.unit(unit_id)
	if u == null or player < 0 or player >= players.size():
		return false
	var p = players[player]
	return p.gold >= u.gold and p.timber >= u.timber and p.stone >= u.stone


func train_block_reason(building_id: int, unit_id: String) -> String:
	var b = entity_by_id(building_id)
	if b == null or not b.alive or b.kind != SimEntity.Kind.BUILDING:
		return "No building."
	if not b.complete:
		return "Still constructing."
	var bd = lib.building(b.type_id)
	if bd == null or not bd.trains.has(unit_id):
		return "This building cannot train that."
	if b.queue.size() >= 5:
		return "Queue is full."
	var u = lib.unit(unit_id)
	if u == null:
		return "Unknown unit."
	if supply_of(b.owner) + u.supply > lib.supply_cap:
		return "Supply cap reached."
	var p = players[b.owner]
	if p.gold < u.gold or p.timber < u.timber or p.stone < u.stone:
		return "Not enough resources."
	return ""


func supply_of(player: int) -> int:
	if player < 0 or player >= players.size():
		return 0
	return players[player].supply


func units_with_role(player: int, role: String) -> Array:
	var ids: Array = []
	for e in entities:
		if e.alive and e.kind == SimEntity.Kind.UNIT and e.owner == player and e.role == role:
			ids.append(e.id)
	return ids


func count_role(player: int, role: String) -> int:
	return units_with_role(player, role).size()


func queued_role(player: int, role: String) -> int:
	var n = 0
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.BUILDING or e.owner != player:
			continue
		for uname in e.queue:
			var u = lib.unit(str(uname))
			if u != null and u.role == role:
				n += 1
	return n


func buildings_with_role(player: int, role: String) -> Array:
	var ids: Array = []
	for e in entities:
		if e.alive and e.kind == SimEntity.Kind.BUILDING and e.owner == player:
			var b = lib.building(e.type_id)
			if b != null and b.role == role:
				ids.append(e.id)
	return ids


func count_buildings_role(player: int, role: String) -> int:
	return buildings_with_role(player, role).size()


func completed_ids_with_role(player: int, role: String) -> Array:
	var ids: Array = []
	for id in buildings_with_role(player, role):
		var e = entity_by_id(id)
		if e != null and e.complete:
			ids.append(id)
	return ids


func town_hall(player: int):
	var ids = buildings_with_role(player, "town_hall")
	if ids.is_empty():
		return null
	return entity_by_id(ids[0])


func nearest_resource_id(x: int, y: int, res_type: int) -> int:
	var best = 0
	var best_d = 1 << 62
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.RESOURCE:
			continue
		if e.resource_type != res_type or e.resource_left <= 0:
			continue
		var dx = x - e.x
		var dy = y - e.y
		var d = dx * dx + dy * dy
		if best == 0 or d < best_d or (d == best_d and e.id < best):
			best = e.id
			best_d = d
	return best


func pending_command_count(player: int, type: int) -> int:
	var n = 0
	for key in _pending.keys():
		for cmd in _pending[key]:
			if cmd.player == player and cmd.type == type:
				n += 1
	return n


func queue_len(building_id: int) -> int:
	var b = entity_by_id(building_id)
	if b == null:
		return 0
	return b.queue.size()


func count_order_target(player: int, order: int, target: int) -> int:
	var n = 0
	for e in entities:
		if e.alive and e.owner == player and e.order == order and e.target_id == target:
			n += 1
	return n


func debug_spawn(player: int, unit_id: String, tx: int, ty: int):
	var e = _spawn_unit(player, unit_id, tx, ty)
	_recalc_supply()
	return e


func debug_remove(id: int) -> void:
	var e = entity_by_id(id)
	if e == null:
		return
	e.alive = false
	e.hp = 0
	_remove_dead()
	_recalc_supply()


func debug_path(start: Vector2i, goal: Vector2i) -> Array:
	return _path(start, goal)


func debug_ascii(x0: int, y0: int, x1: int, y1: int) -> String:
	var s = ""
	for y in range(y0, y1):
		for x in range(x0, x1):
			s += _tile_char(x, y)
		s += "\n"
	return s


func _tile_char(x: int, y: int) -> String:
	if x < 0 or y < 0 or x >= map_w or y >= map_h:
		return "?"
	var t: int = terrain[y * map_w + x]
	if occupancy[y * map_w + x] != 0:
		var occ = entity_by_id(occupancy[y * map_w + x])
		if occ != null and occ.kind == SimEntity.Kind.BUILDING:
			return "B"
		if t == SimConst.TILE_GOLD:
			return "G"
		if t == SimConst.TILE_TREE:
			return "T"
	match t:
		SimConst.TILE_WATER:
			return "~"
		SimConst.TILE_ROCK:
			return "#"
		SimConst.TILE_TREE:
			return "T"
		SimConst.TILE_GOLD:
			return "G"
		_:
			return "."


func _spawn_player(start: Dictionary) -> void:
	var pid = int(start["player"])
	var faction_id = str(start["faction"])
	var faction = lib.faction(faction_id)
	if faction == null:
		push_error("Unknown faction " + faction_id)
		return
	while players.size() <= pid:
		var blank = Player.new()
		blank.id = players.size()
		players.append(blank)
	var p: Player = players[pid]
	p.id = pid
	p.faction = faction_id
	p.gold = int(start["gold"])
	p.timber = int(start["timber"])
	p.stone = int(start["stone"])
	var hx = int(start["hall_x"])
	var hy = int(start["hall_y"])
	var hall_def = lib.building(faction.town_hall)
	_create_building(pid, hall_def, hx, hy, true)
	var slots = _sorted_slots(hx, hy, hall_def.fw, hall_def.fh)
	var want = int(start.get("workers", 0))
	var spawned = 0
	for slot in slots:
		if spawned >= want:
			break
		_spawn_unit(pid, faction.worker, slot.x, slot.y)
		spawned += 1


func _spawn_mine(tx: int, ty: int, fw: int, fh: int, amount: int) -> void:
	var e = SimEntity.new()
	e.id = _alloc_id()
	e.kind = SimEntity.Kind.RESOURCE
	e.type_id = "gold"
	e.owner = -1
	e.resource_type = SimConst.RES_GOLD
	e.resource_left = amount
	e.tile_x = tx
	e.tile_y = ty
	e.fw = fw
	e.fh = fh
	e.x = tx * SimConst.FP + fw * SimConst.FP / 2
	e.y = ty * SimConst.FP + fh * SimConst.FP / 2
	e.prev_x = e.x
	e.prev_y = e.y
	e.hp = 1
	e.hp_max = 1
	e.complete = true
	_register(e)


func _spawn_tree(tx: int, ty: int, amount: int) -> void:
	var e = SimEntity.new()
	e.id = _alloc_id()
	e.kind = SimEntity.Kind.RESOURCE
	e.type_id = "timber"
	e.owner = -1
	e.resource_type = SimConst.RES_TIMBER
	e.resource_left = amount
	e.tile_x = tx
	e.tile_y = ty
	e.fw = 1
	e.fh = 1
	e.x = tx * SimConst.FP + SimConst.FP / 2
	e.y = ty * SimConst.FP + SimConst.FP / 2
	e.prev_x = e.x
	e.prev_y = e.y
	e.hp = 1
	e.hp_max = 1
	e.complete = true
	_register(e)


func _spawn_unit(player: int, unit_id: String, tx: int, ty: int):
	var data = lib.unit(unit_id)
	if data == null:
		return null
	var e = SimEntity.new()
	e.id = _alloc_id()
	e.kind = SimEntity.Kind.UNIT
	e.type_id = data.id
	e.owner = player
	e.role = data.role
	e.hp = data.hp
	e.hp_max = data.hp
	e.armor = data.armor
	e.armor_type = data.armor_type
	e.speed = data.speed
	e.damage = data.damage
	e.attack_type = data.attack_type
	e.attack_range = data.attack_range
	e.attack_cooldown = maxi(1, data.attack_cooldown)
	e.acquire_range = data.acquire_range
	e.auto_acquire = data.auto_acquire
	e.supply = data.supply
	e.carry_gold = data.carry_gold
	e.carry_timber = data.carry_timber
	e.carry_stone = data.carry_stone
	e.x = tx * SimConst.FP + SimConst.FP / 2
	e.y = ty * SimConst.FP + SimConst.FP / 2
	e.prev_x = e.x
	e.prev_y = e.y
	e.fw = 1
	e.fh = 1
	e.complete = true
	if _in_tick:
		_incoming.append(e)
		_by_id[e.id] = e
	else:
		_register(e)
	return e


func _create_building(player: int, data, tx: int, ty: int, finished: bool):
	var e = SimEntity.new()
	e.id = _alloc_id()
	e.kind = SimEntity.Kind.BUILDING
	e.type_id = data.id
	e.owner = player
	e.role = data.role
	e.hp = data.hp
	e.hp_max = data.hp
	e.armor = data.armor
	e.armor_type = data.armor_type
	e.tile_x = tx
	e.tile_y = ty
	e.fw = data.fw
	e.fh = data.fh
	e.build_time = data.build_time
	e.dropoff = data.dropoff
	e.x = tx * SimConst.FP + data.fw * SimConst.FP / 2
	e.y = ty * SimConst.FP + data.fh * SimConst.FP / 2
	e.prev_x = e.x
	e.prev_y = e.y
	if finished:
		e.complete = true
		e.progress = data.build_time
	else:
		e.complete = false
		e.progress = 0
	_register(e)
	terrain_rev += 1
	return e


func _register(e: SimEntity) -> void:
	entities.append(e)
	_by_id[e.id] = e
	_occupy(e)


func _occupy(e: SimEntity) -> void:
	if e.kind == SimEntity.Kind.UNIT:
		return
	for y in e.fh:
		for x in e.fw:
			var tx = e.tile_x + x
			var ty = e.tile_y + y
			if tx < 0 or ty < 0 or tx >= map_w or ty >= map_h:
				continue
			occupancy[ty * map_w + tx] = e.id
	_nav_dirty = true


func _alloc_id() -> int:
	var id = next_id
	next_id += 1
	return id


func _enqueue(cmd: SimCommand) -> void:
	if not _pending.has(cmd.tick):
		_pending[cmd.tick] = []
	_pending[cmd.tick].append(cmd)


func _apply_commands(exec: int) -> void:
	if not _pending.has(exec):
		return
	var list: Array = _pending[exec]
	list.sort_custom(func(a, b):
		if a.player != b.player:
			return a.player < b.player
		return a.seq < b.seq
	)
	for cmd in list:
		_apply_command(cmd)
	_pending.erase(exec)


func _apply_command(cmd: SimCommand) -> void:
	match cmd.type:
		SimCommand.Type.MOVE:
			_cmd_move(cmd, false)
		SimCommand.Type.ATTACK_MOVE:
			_cmd_move(cmd, true)
		SimCommand.Type.ATTACK:
			_cmd_attack(cmd)
		SimCommand.Type.GATHER:
			_cmd_gather(cmd)
		SimCommand.Type.STOP:
			_cmd_stop(cmd)
		SimCommand.Type.TRAIN:
			_cmd_train(cmd)
		SimCommand.Type.BUILD:
			_cmd_build(cmd)


func _owned_units(cmd: SimCommand) -> Array:
	var out: Array = []
	for id in cmd.entity_ids:
		var e = entity_by_id(int(id))
		if e == null or not e.alive or e.owner != cmd.player or e.kind != SimEntity.Kind.UNIT:
			continue
		out.append(e)
	return out


func _cmd_move(cmd: SimCommand, attack_move: bool) -> void:
	var units = _owned_units(cmd)
	var index = 0
	for e in units:
		var goal = _formation_goal(index, cmd.x, cmd.y)
		index += 1
		e.order = SimEntity.Order.ATTACK_MOVE if attack_move else SimEntity.Order.MOVE
		e.dest_tx = goal.x
		e.dest_ty = goal.y
		e.target_id = 0
		e.resume_attack_move = false
		e.path = _path(tile_of_pos(e.x, e.y), goal)
		e.path_i = 0
		e.repath_cd = 20


func _cmd_attack(cmd: SimCommand) -> void:
	var tgt = entity_by_id(cmd.target_id)
	if tgt == null or not tgt.alive or tgt.owner < 0 or tgt.owner == cmd.player:
		return
	if tgt.kind == SimEntity.Kind.RESOURCE:
		return
	for e in _owned_units(cmd):
		e.order = SimEntity.Order.ATTACK
		e.target_id = tgt.id
		e.resume_attack_move = false
		e.path = []
		e.path_i = 0


func _cmd_gather(cmd: SimCommand) -> void:
	var node = entity_by_id(cmd.target_id)
	if node == null or not node.alive or node.kind != SimEntity.Kind.RESOURCE or node.resource_left <= 0:
		return
	var res = lib.resource(node.resource_type)
	if res == null or res.stub:
		return
	for e in _owned_units(cmd):
		if e.role != "worker":
			continue
		if _carry_cap(e, node.resource_type) <= 0:
			continue
		e.resume_id = node.id
		e.target_id = node.id
		e.last_res = node.resource_type
		e.path = []
		e.path_i = 0
		e.gather_timer = 0
		e.order = SimEntity.Order.RETURN if e.cargo > 0 else SimEntity.Order.GATHER


func _cmd_stop(cmd: SimCommand) -> void:
	for e in _owned_units(cmd):
		e.order = SimEntity.Order.IDLE
		e.target_id = 0
		e.resume_attack_move = false
		e.path = []
		e.path_i = 0


func _cmd_train(cmd: SimCommand) -> void:
	if cmd.entity_ids.is_empty():
		return
	if train_block_reason(int(cmd.entity_ids[0]), cmd.type_name) != "":
		return
	var b = entity_by_id(int(cmd.entity_ids[0]))
	var u = lib.unit(cmd.type_name)
	var p: Player = players[b.owner]
	p.gold -= u.gold
	p.timber -= u.timber
	p.stone -= u.stone
	b.queue.append(cmd.type_name)
	p.supply += u.supply


func _cmd_build(cmd: SimCommand) -> void:
	var workers: Array = []
	for e in _owned_units(cmd):
		if e.role == "worker":
			workers.append(e)
	if workers.is_empty():
		return
	var w = workers[0]
	if cmd.target_id != 0:
		var existing = entity_by_id(cmd.target_id)
		if existing == null or not existing.alive or existing.kind != SimEntity.Kind.BUILDING:
			return
		if existing.owner != cmd.player or existing.complete:
			return
		w.order = SimEntity.Order.BUILD
		w.target_id = existing.id
		w.path = []
		w.path_i = 0
		return
	var data = lib.building(cmd.type_name)
	if data == null or not data.buildable:
		return
	if not can_place(cmd.player, cmd.type_name, cmd.x, cmd.y):
		return
	if not can_afford_building(cmd.player, cmd.type_name):
		return
	var p: Player = players[cmd.player]
	p.gold -= data.gold
	p.timber -= data.timber
	p.stone -= data.stone
	var built = _create_building(cmd.player, data, cmd.x, cmd.y, false)
	w.order = SimEntity.Order.BUILD
	w.target_id = built.id
	w.path = []
	w.path_i = 0


func _update_buildings() -> void:
	for e in entities:
		if e.kind != SimEntity.Kind.BUILDING or not e.alive or not e.complete:
			continue
		if e.queue.is_empty():
			e.train_progress = 0
			continue
		var uname = str(e.queue[0])
		var data = lib.unit(uname)
		if data == null:
			e.queue.pop_front()
			e.train_progress = 0
			continue
		e.train_progress += 1
		if e.train_progress >= data.train_time:
			if _spawn_unit_near(e, uname):
				e.queue.pop_front()
				e.train_progress = 0
				players[e.owner].units_trained += 1
			else:
				e.train_progress = data.train_time


func _spawn_unit_near(b: SimEntity, unit_id: String) -> bool:
	var slots = _sorted_slots(b.tile_x, b.tile_y, b.fw, b.fh)
	if slots.is_empty():
		return false
	var s: Vector2i = slots[0]
	return _spawn_unit(b.owner, unit_id, s.x, s.y) != null


func _update_units() -> void:
	for e in entities:
		if e.kind != SimEntity.Kind.UNIT or not e.alive or e.hp <= 0:
			continue
		if e.attack_cd > 0:
			e.attack_cd -= 1
		match e.order:
			SimEntity.Order.IDLE:
				_update_idle(e)
			SimEntity.Order.MOVE, SimEntity.Order.ATTACK_MOVE:
				_update_move_order(e)
			SimEntity.Order.ATTACK:
				_update_attack(e)
			SimEntity.Order.GATHER:
				_do_gather(e)
			SimEntity.Order.RETURN:
				_do_return(e)
			SimEntity.Order.BUILD:
				_do_build(e)


func _update_idle(e: SimEntity) -> void:
	if not e.auto_acquire:
		return
	var foe = _nearest_enemy(e, e.attack_range)
	if foe == null:
		return
	e.order = SimEntity.Order.ATTACK
	e.target_id = foe.id
	e.resume_attack_move = false
	_update_attack(e)


func _update_move_order(e: SimEntity) -> void:
	if e.order == SimEntity.Order.ATTACK_MOVE:
		var foe = _nearest_enemy(e, e.acquire_range)
		if foe != null:
			e.order = SimEntity.Order.ATTACK
			e.target_id = foe.id
			e.resume_attack_move = true
			e.path = []
			e.path_i = 0
			_update_attack(e)
			return
	var arrived = false
	if e.path_i >= e.path.size():
		if _near_tile(e, e.dest_tx, e.dest_ty):
			arrived = true
		else:
			e.repath_cd -= 1
			if e.repath_cd <= 0:
				var here = tile_of_pos(e.x, e.y)
				var dest = Vector2i(e.dest_tx, e.dest_ty)
				if here != dest:
					e.path = _path(here, dest)
					e.path_i = 0
				e.repath_cd = 25
	else:
		_follow_path(e)
		if e.path_i >= e.path.size() and _near_tile(e, e.dest_tx, e.dest_ty):
			arrived = true
	if arrived:
		e.order = SimEntity.Order.IDLE
		e.path = []
		e.path_i = 0


func _update_attack(e: SimEntity) -> void:
	var tgt = entity_by_id(e.target_id)
	if tgt == null or not tgt.alive or tgt.kind == SimEntity.Kind.RESOURCE or tgt.owner < 0 or tgt.owner == e.owner:
		_finish_attack(e)
		return
	if _in_range(e, tgt):
		e.path = []
		e.path_i = 0
		_try_strike(e, tgt)
		return
	e.repath_cd -= 1
	var approach = _approach_tile(e, tgt)
	if approach.x < 0:
		return
	var here = tile_of_pos(e.x, e.y)
	if e.path_i >= e.path.size() or e.repath_cd <= 0:
		if here != approach:
			e.path = _path(here, approach)
			e.path_i = 0
		e.repath_cd = 12
	_follow_path(e)
	if _in_range(e, tgt):
		_try_strike(e, tgt)


func _finish_attack(e: SimEntity) -> void:
	e.target_id = 0
	e.path = []
	e.path_i = 0
	if e.resume_attack_move:
		e.resume_attack_move = false
		e.order = SimEntity.Order.ATTACK_MOVE
		var here = tile_of_pos(e.x, e.y)
		var dest = Vector2i(e.dest_tx, e.dest_ty)
		if here != dest:
			e.path = _path(here, dest)
		e.repath_cd = 15
	else:
		e.order = SimEntity.Order.IDLE


func _do_gather(e: SimEntity) -> void:
	var node = entity_by_id(e.target_id)
	if node == null or not node.alive or node.resource_left <= 0:
		var alt = nearest_resource_id(e.x, e.y, e.last_res)
		if alt != 0:
			e.target_id = alt
			e.resume_id = alt
			node = entity_by_id(alt)
		else:
			e.order = SimEntity.Order.IDLE
			e.target_id = 0
			return
	if _adjacent_to_entity(e, node):
		e.gather_timer += 1
		var res = lib.resource(node.resource_type)
		var need = 30 if res == null else res.gather_ticks
		if e.gather_timer >= need:
			var cap = _carry_cap(e, node.resource_type)
			var take = mini(cap, node.resource_left)
			if take <= 0:
				e.order = SimEntity.Order.IDLE
				return
			node.resource_left -= take
			e.cargo_type = node.resource_type
			e.cargo = take
			e.gather_timer = 0
			e.last_res = node.resource_type
			if node.resource_left <= 0:
				_deplete(node)
			e.order = SimEntity.Order.RETURN
			e.path = []
			e.path_i = 0
		return
	_move_adjacent(e, node)


func _do_return(e: SimEntity) -> void:
	var drop = _nearest_dropoff(e.owner, e.x, e.y)
	if drop == null:
		return
	if _adjacent_to_entity(e, drop):
		_deposit(e)
		var node = entity_by_id(e.resume_id)
		if node == null or not node.alive or node.resource_left <= 0:
			var alt = nearest_resource_id(e.x, e.y, e.last_res)
			if alt != 0:
				e.resume_id = alt
				node = entity_by_id(alt)
			else:
				node = null
		if node != null and node.alive and node.resource_left > 0:
			e.target_id = node.id
			e.order = SimEntity.Order.GATHER
			e.path = []
			e.path_i = 0
		else:
			e.order = SimEntity.Order.IDLE
			e.target_id = 0
		return
	_move_adjacent(e, drop)


func _do_build(e: SimEntity) -> void:
	var b = entity_by_id(e.target_id)
	if b == null or not b.alive or b.kind != SimEntity.Kind.BUILDING or b.owner != e.owner:
		e.order = SimEntity.Order.IDLE
		e.target_id = 0
		return
	if b.complete:
		_after_build(e)
		return
	if _adjacent_to_entity(e, b):
		b.progress += 1
		if b.progress >= b.build_time:
			b.progress = b.build_time
			b.complete = true
			_after_build(e)
		return
	_move_adjacent(e, b)


func _after_build(e: SimEntity) -> void:
	if e.cargo > 0:
		e.order = SimEntity.Order.RETURN
		e.path = []
		e.path_i = 0
		return
	var node = entity_by_id(e.resume_id)
	if node != null and node.alive and node.resource_left > 0:
		e.target_id = node.id
		e.order = SimEntity.Order.GATHER
		e.path = []
		e.path_i = 0
		return
	e.order = SimEntity.Order.IDLE
	e.target_id = 0


func _deposit(e: SimEntity) -> void:
	if e.cargo <= 0 or e.owner < 0 or e.owner >= players.size():
		e.cargo = 0
		e.cargo_type = SimConst.RES_NONE
		return
	var p: Player = players[e.owner]
	if e.cargo_type == SimConst.RES_GOLD:
		p.gold_deposited += e.cargo
		p.gold += lib.keep_gold(e.cargo, p.supply)
	elif e.cargo_type == SimConst.RES_TIMBER:
		p.timber_deposited += e.cargo
		p.timber += e.cargo
	elif e.cargo_type == SimConst.RES_STONE:
		p.stone_deposited += e.cargo
		p.stone += e.cargo
	e.cargo = 0
	e.cargo_type = SimConst.RES_NONE


func _try_strike(e: SimEntity, tgt: SimEntity) -> void:
	if e.attack_cd > 0:
		return
	var dmg = lib.compute_damage(e.damage, e.attack_type, tgt.armor_type, tgt.armor)
	if not _damage.has(tgt.id):
		_damage[tgt.id] = 0
	_damage[tgt.id] = int(_damage[tgt.id]) + dmg
	e.attack_cd = e.attack_cooldown
	damage_events += 1


func _apply_damage() -> void:
	var ids: Array = _damage.keys()
	ids.sort()
	for id in ids:
		var e = entity_by_id(int(id))
		if e == null or not e.alive or e.kind == SimEntity.Kind.RESOURCE:
			continue
		e.hp -= int(_damage[id])
		if e.hp <= 0:
			e.hp = 0
			e.alive = false
	_damage.clear()


func _remove_dead() -> void:
	var kept: Array = []
	for e in entities:
		if e.hp <= 0 and e.kind != SimEntity.Kind.RESOURCE:
			e.alive = false
		if not e.alive:
			_clear_occupancy(e)
			_by_id.erase(e.id)
		else:
			kept.append(e)
	entities = kept


func _flush_spawns() -> void:
	for e in _incoming:
		entities.append(e)
		_occupy(e)
	_incoming.clear()


func _deplete(node: SimEntity) -> void:
	node.resource_left = 0
	node.alive = false
	for y in node.fh:
		for x in node.fw:
			var tx = node.tile_x + x
			var ty = node.tile_y + y
			if tx < 0 or ty < 0 or tx >= map_w or ty >= map_h:
				continue
			terrain[ty * map_w + tx] = SimConst.TILE_GRASS
	terrain_rev += 1
	_nav_dirty = true


func _clear_occupancy(e: SimEntity) -> void:
	if e.kind == SimEntity.Kind.UNIT or e.fw <= 0:
		return
	for y in e.fh:
		for x in e.fw:
			var tx = e.tile_x + x
			var ty = e.tile_y + y
			if tx < 0 or ty < 0 or tx >= map_w or ty >= map_h:
				continue
			var i = ty * map_w + tx
			if occupancy[i] == e.id:
				occupancy[i] = 0
				_nav_dirty = true


func _separate_units() -> void:
	var units: Array = []
	for e in entities:
		if e.alive and e.kind == SimEntity.Kind.UNIT:
			units.append(e)
	var n = units.size()
	if n < 2:
		return
	var xs = PackedInt32Array()
	var ys = PackedInt32Array()
	xs.resize(n)
	ys.resize(n)
	for i in n:
		xs[i] = units[i].x
		ys[i] = units[i].y
	var space = 560
	for i in n:
		if _anchored(units[i]):
			continue
		var sx = 0
		var sy = 0
		for j in n:
			if i == j:
				continue
			var dx = int(xs[i]) - int(xs[j])
			var dy = int(ys[i]) - int(ys[j])
			if dx == 0 and dy == 0:
				dx = 8 if units[i].id > units[j].id else -8
				dy = 4 if ((units[i].id + units[j].id) & 1) == 0 else -4
			var dist2 = dx * dx + dy * dy
			if dist2 >= space * space:
				continue
			var dist = MathU.isqrt(dist2)
			if dist < 1:
				dist = 1
			var overlap = space - dist
			sx += dx * overlap / dist
			sy += dy * overlap / dist
		sx = clampi(sx / 2, -40, 40)
		sy = clampi(sy / 2, -40, 40)
		if sx != 0 or sy != 0:
			_move_by(units[i], sx, sy)


func _anchored(e: SimEntity) -> bool:
	if e.order == SimEntity.Order.GATHER or e.order == SimEntity.Order.BUILD:
		var t = entity_by_id(e.target_id)
		return t != null and t.alive and _adjacent_to_entity(e, t)
	if e.order == SimEntity.Order.RETURN:
		var drop = _nearest_dropoff(e.owner, e.x, e.y)
		return drop != null and _adjacent_to_entity(e, drop)
	return false


func _recalc_supply() -> void:
	for p in players:
		p.supply = 0
	for e in entities:
		if e.alive and e.kind == SimEntity.Kind.UNIT and e.owner >= 0 and e.owner < players.size():
			players[e.owner].supply += e.supply
	for e in _incoming:
		if e.owner >= 0 and e.owner < players.size():
			players[e.owner].supply += e.supply
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.BUILDING or e.owner < 0:
			continue
		for uname in e.queue:
			var u = lib.unit(str(uname))
			if u != null:
				players[e.owner].supply += u.supply


func _update_defeat() -> void:
	for p in players:
		p.defeated = buildings_with_role(p.id, "town_hall").is_empty()


func _check_expected() -> void:
	if not _expected.has(tick):
		return
	var want = int(_expected[tick]) & 0xFFFFFFFF
	if last_hash != want:
		desync = true
		desync_reason = "tick %d expected %s got %s" % [tick, StateHash.hex(want), StateHash.hex(last_hash)]


func _follow_path(e: SimEntity) -> void:
	if e.path_i >= e.path.size():
		return
	var node: Vector2i = e.path[e.path_i]
	if not is_walkable(node.x, node.y):
		e.path = []
		e.path_i = 0
		e.repath_cd = 0
		return
	var cx = node.x * SimConst.FP + SimConst.FP / 2
	var cy = node.y * SimConst.FP + SimConst.FP / 2
	if _step_toward(e, cx, cy):
		e.path_i += 1


func _move_adjacent(e: SimEntity, target: SimEntity) -> void:
	if _adjacent_to_entity(e, target):
		e.path = []
		e.path_i = 0
		return
	e.repath_cd -= 1
	if e.path_i >= e.path.size() or e.repath_cd <= 0:
		var goal = _best_adjacent_tile(e, target)
		e.repath_cd = 24
		if goal.x < 0:
			return
		var here = tile_of_pos(e.x, e.y)
		e.dest_tx = goal.x
		e.dest_ty = goal.y
		if here == goal:
			e.path = []
			e.path_i = 0
			return
		e.path = _path(here, goal)
		e.path_i = 0
	_follow_path(e)


func _step_toward(e: SimEntity, tx: int, ty: int) -> bool:
	var dx = tx - e.x
	var dy = ty - e.y
	var dist2 = dx * dx + dy * dy
	var spd = e.speed
	if spd < 1:
		spd = 1
	if dist2 <= spd * spd:
		_move_to(e, tx, ty)
		return true
	var dist = MathU.isqrt(dist2)
	if dist <= 0:
		_move_to(e, tx, ty)
		return true
	var vx = spd * dx / dist
	var vy = spd * dy / dist
	if vx == 0 and dx != 0:
		vx = 1 if dx > 0 else -1
	if vy == 0 and dy != 0:
		vy = 1 if dy > 0 else -1
	_move_to(e, e.x + vx, e.y + vy)
	return false


func _move_to(e: SimEntity, nx: int, ny: int) -> void:
	if _pos_ok(nx, ny):
		e.x = nx
		e.y = ny
		return
	if _pos_ok(nx, e.y):
		e.x = nx
		return
	if _pos_ok(e.x, ny):
		e.y = ny


func _move_by(e: SimEntity, dx: int, dy: int) -> void:
	_move_to(e, e.x + dx, e.y + dy)


func _pos_ok(px: int, py: int) -> bool:
	if px < 0 or py < 0 or px >= map_w * SimConst.FP or py >= map_h * SimConst.FP:
		return false
	return is_walkable(px / SimConst.FP, py / SimConst.FP)


func _path(start: Vector2i, goal: Vector2i) -> Array:
	if _nav_dirty or _walk.size() != map_w * map_h:
		_rebuild_walk()
	return pathfinder.find(_walk, map_w, map_h, start, goal)


func _rebuild_walk() -> void:
	var n = map_w * map_h
	if _walk.size() != n:
		_walk.resize(n)
	for i in n:
		var x = i % map_w
		var y = i / map_w
		_walk[i] = 0 if is_walkable(x, y) else 1
	_nav_dirty = false


func _formation_goal(index: int, tx: int, ty: int) -> Vector2i:
	var off = MathU.formation_offset(index)
	var x = tx + off.x
	var y = ty + off.y
	if is_walkable(x, y):
		return Vector2i(x, y)
	return _nearest_walkable(tx, ty)


func _nearest_walkable(tx: int, ty: int) -> Vector2i:
	tx = clampi(tx, 0, map_w - 1)
	ty = clampi(ty, 0, map_h - 1)
	if is_walkable(tx, ty):
		return Vector2i(tx, ty)
	for r in range(1, 10):
		var best = Vector2i(-1, -1)
		var found = false
		for y in range(ty - r, ty + r + 1):
			for x in range(tx - r, tx + r + 1):
				if absi(x - tx) != r and absi(y - ty) != r:
					continue
				if not is_walkable(x, y):
					continue
				if not found or y < best.y or (y == best.y and x < best.x):
					best = Vector2i(x, y)
					found = true
		if found:
			return best
	return Vector2i(tx, ty)


func _best_adjacent_tile(e: SimEntity, target: SimEntity) -> Vector2i:
	var fp = _footprint(target)
	var tiles = _adjacent_walkable(fp[0], fp[1], fp[2], fp[3])
	var here = tile_of_pos(e.x, e.y)
	tiles.sort_custom(func(a, b):
		var da = MathU.octile(here.x, here.y, a.x, a.y)
		var db = MathU.octile(here.x, here.y, b.x, b.y)
		if da != db:
			return da < db
		if a.y != b.y:
			return a.y < b.y
		return a.x < b.x
	)
	for t in tiles:
		if t == here:
			return t
		if not _path(here, t).is_empty():
			return t
	return Vector2i(-1, -1)


func _approach_tile(e: SimEntity, tgt: SimEntity) -> Vector2i:
	var fp = _footprint(tgt)
	var tiles = _adjacent_walkable(fp[0], fp[1], fp[2], fp[3])
	if tiles.is_empty():
		return Vector2i(-1, -1)
	var here = tile_of_pos(e.x, e.y)
	var best: Vector2i = tiles[0]
	var best_d = 1 << 60
	for t in tiles:
		if t == here:
			return here
		var dx = t.x - here.x
		var dy = t.y - here.y
		var d = dx * dx + dy * dy
		if d < best_d or (d == best_d and (t.y < best.y or (t.y == best.y and t.x < best.x))):
			best = t
			best_d = d
	return best


func _adjacent_walkable(tx: int, ty: int, fw: int, fh: int) -> Array:
	var out: Array = []
	for y in range(ty - 1, ty + fh + 1):
		for x in range(tx - 1, tx + fw + 1):
			var inside = x >= tx and x < tx + fw and y >= ty and y < ty + fh
			if inside:
				continue
			if is_walkable(x, y):
				out.append(Vector2i(x, y))
	return out


func _sorted_slots(tx: int, ty: int, fw: int, fh: int) -> Array:
	var slots = _adjacent_walkable(tx, ty, fw, fh)
	slots.sort_custom(func(a, b):
		var asouth = 1 if a.y >= ty + fh else 0
		var bsouth = 1 if b.y >= ty + fh else 0
		if asouth != bsouth:
			return asouth > bsouth
		if a.y != b.y:
			return a.y < b.y
		return a.x < b.x
	)
	return slots


func _nearest_dropoff(player: int, x: int, y: int):
	var best = null
	var best_d = 1 << 62
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.BUILDING or e.owner != player:
			continue
		if not e.dropoff or not e.complete:
			continue
		var cx = e.tile_x * SimConst.FP + e.fw * SimConst.FP / 2
		var cy = e.tile_y * SimConst.FP + e.fh * SimConst.FP / 2
		var dx = x - cx
		var dy = y - cy
		var d = dx * dx + dy * dy
		if best == null or d < best_d or (d == best_d and e.id < best.id):
			best = e
			best_d = d
	return best


func _nearest_enemy(e: SimEntity, reach: int):
	if reach <= 0:
		return null
	var best = null
	var best_d = 1 << 62
	for o in entities:
		if not o.alive or o.id == e.id or o.owner < 0 or o.owner == e.owner:
			continue
		if o.kind == SimEntity.Kind.RESOURCE:
			continue
		var d = _range_dist2(e, o)
		if d > reach * reach:
			continue
		if best == null or d < best_d or (d == best_d and o.id < best.id):
			best = o
			best_d = d
	return best


func _in_range(att: SimEntity, tgt: SimEntity) -> bool:
	var reach = att.attack_range
	return _range_dist2(att, tgt) <= reach * reach


func _range_dist2(att: SimEntity, tgt: SimEntity) -> int:
	if tgt.kind == SimEntity.Kind.UNIT:
		var dx = att.x - tgt.x
		var dy = att.y - tgt.y
		return dx * dx + dy * dy
	var left = tgt.tile_x * SimConst.FP
	var top = tgt.tile_y * SimConst.FP
	var right = left + tgt.fw * SimConst.FP
	var bottom = top + tgt.fh * SimConst.FP
	var cx = clampi(att.x, left, right - 1)
	var cy = clampi(att.y, top, bottom - 1)
	var dx = att.x - cx
	var dy = att.y - cy
	return dx * dx + dy * dy


func _adjacent_to_entity(e: SimEntity, target: SimEntity) -> bool:
	var fp = _footprint(target)
	var tx = e.x / SimConst.FP
	var ty = e.y / SimConst.FP
	return _adjacent_to_rect(tx, ty, fp[0], fp[1], fp[2], fp[3])


func _adjacent_to_rect(tx: int, ty: int, ox: int, oy: int, fw: int, fh: int) -> bool:
	if tx >= ox and tx < ox + fw and ty >= oy and ty < oy + fh:
		return false
	return tx >= ox - 1 and tx <= ox + fw and ty >= oy - 1 and ty <= oy + fh


func _footprint(e: SimEntity) -> Array:
	if e.kind == SimEntity.Kind.UNIT:
		return [e.x / SimConst.FP, e.y / SimConst.FP, 1, 1]
	return [e.tile_x, e.tile_y, maxi(e.fw, 1), maxi(e.fh, 1)]


func _carry_cap(e: SimEntity, res_type: int) -> int:
	if res_type == SimConst.RES_GOLD:
		return e.carry_gold
	if res_type == SimConst.RES_TIMBER:
		return e.carry_timber
	if res_type == SimConst.RES_STONE:
		return e.carry_stone
	return 0


func _near_tile(e: SimEntity, tx: int, ty: int) -> bool:
	var cx = tx * SimConst.FP + SimConst.FP / 2
	var cy = ty * SimConst.FP + SimConst.FP / 2
	var dx = e.x - cx
	var dy = e.y - cy
	return dx * dx + dy * dy <= SimConst.FP * SimConst.FP


func tile_of_pos(x: int, y: int) -> Vector2i:
	return Vector2i(x / SimConst.FP, y / SimConst.FP)


func _unit_on_tile(tx: int, ty: int) -> int:
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.UNIT:
			continue
		if e.x / SimConst.FP == tx and e.y / SimConst.FP == ty:
			return e.id
	for e in _incoming:
		if e.x / SimConst.FP == tx and e.y / SimConst.FP == ty:
			return e.id
	return 0


func _hash_entity(h: int, e: SimEntity) -> int:
	h = StateHash.mix(h, e.id)
	h = StateHash.mix(h, e.kind)
	h = StateHash.mix(h, e.owner)
	h = StateHash.text(h, e.type_id)
	h = StateHash.mix(h, e.x)
	h = StateHash.mix(h, e.y)
	h = StateHash.mix(h, e.hp)
	h = StateHash.mix(h, e.order)
	h = StateHash.mix(h, e.target_id)
	h = StateHash.mix(h, e.resume_id)
	h = StateHash.mix(h, 1 if e.resume_attack_move else 0)
	h = StateHash.mix(h, e.dest_tx)
	h = StateHash.mix(h, e.dest_ty)
	h = StateHash.mix(h, e.cargo_type)
	h = StateHash.mix(h, e.cargo)
	h = StateHash.mix(h, e.gather_timer)
	h = StateHash.mix(h, e.attack_cd)
	h = StateHash.mix(h, e.resource_left)
	h = StateHash.mix(h, e.progress)
	h = StateHash.mix(h, 1 if e.complete else 0)
	h = StateHash.mix(h, e.train_progress)
	h = StateHash.mix(h, e.queue.size())
	for uname in e.queue:
		h = StateHash.text(h, str(uname))
	h = StateHash.mix(h, e.path.size())
	h = StateHash.mix(h, e.path_i)
	if e.path.size() > 0:
		var a: Vector2i = e.path[0]
		var b: Vector2i = e.path[e.path.size() - 1]
		h = StateHash.mix(h, a.x)
		h = StateHash.mix(h, a.y)
		h = StateHash.mix(h, b.x)
		h = StateHash.mix(h, b.y)
	return h
