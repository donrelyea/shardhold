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
	var supply_cap: int = 0
	var tier: int = 1
	var techs: Array = []
	var fury: int = 0
	var warcry_until: int = 0
	var is_ai: bool = false
	var omniscient: bool = false
	var fog = PackedByteArray()
	var team_r: int = -1
	var team_g: int = -1
	var team_b: int = -1


var lib: DataLibrary
var rng: SimRng
var pathfinder = Pathfinder.new()
var seed: int = 1
var map_id: String = ""
var map_path: String = ""
var map_w: int = 0
var map_h: int = 0
var terrain = PackedByteArray()
var road = PackedByteArray()
var occupancy = PackedInt32Array()
var terrain_rev: int = 0

var entities: Array = []
var players: Array = []
var tick: int = 0
var next_id: int = 1
var next_seq: int = 1
var damage_events: int = 0
var last_hash: int = 0
## Shown by the HUD when a command is rejected. Not part of the state hash.
var reject_note: String = ""
var reject_player: int = -1
var reject_tick: int = -1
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
var _walk_owner: int = -999
## Connected-component ids for the current walk grid. 0 is blocked.
## Rebuilt with the walk grid so an unreachable goal can fail before A*.
var _region = PackedInt32Array()
## Path query counters. Not hashed. Tests read these.
var path_queries: int = 0
var path_searches: int = 0
var path_skips: int = 0
var _claim = PackedInt32Array()
var ai_profile: String = "easy"
var sandbox: bool = false
## Extra ticks of construction, training, upgrades, and gathering.
## Skirmish, replays, and LAN leave this at 1. It is not part of the state hash.
var work_pace: int = 1
var ai_hold: bool = false
## Version 2 replays were recorded before automatic tunnel routing.
## Playback of those files keeps the old land-only move so their checksums still match.
var auto_tunnel_route: bool = true
var faction_override: Dictionary = {}
var open_starts: int = 0
var net_sink = null
var easy_ai: EasyAI = EasyAI.new()
var _repath_budget: int = 0
var _form_tick: int = -1
var _form_leads: Dictionary = {}


func _init(library: DataLibrary, seed_value: int) -> void:
	lib = library
	seed = seed_value
	rng = SimRng.new(seed_value)


func setup(map_file: String) -> void:
	map_path = map_file
	var text = FileAccess.get_file_as_string(map_file)
	var def = JSON.parse_string(text)
	if typeof(def) != TYPE_DICTIONARY:
		push_error("Bad map: " + map_file)
		return
	var built: Dictionary = MapBuilder.build(def)
	map_w = int(built["width"])
	map_h = int(built["height"])
	map_id = str(built["id"])
	terrain = built["terrain"]
	road = built.get("road", PackedByteArray())
	occupancy = PackedInt32Array()
	occupancy.resize(map_w * map_h)
	occupancy.fill(0)
	for mine in built["mines"]:
		_spawn_resource(SimConst.RES_GOLD, SimConst.TILE_GOLD, int(mine.x), int(mine.y), int(mine.w), int(mine.h), int(mine.amount))
	for mine in built.get("stones", []):
		_spawn_resource(SimConst.RES_STONE, SimConst.TILE_STONE, int(mine.x), int(mine.y), int(mine.w), int(mine.h), int(mine.amount))
	for y in map_h:
		for x in map_w:
			if terrain[y * map_w + x] == SimConst.TILE_TREE:
				_spawn_tree(x, y, int(built["timber_per_tree"]))
	var starts: Array = built["starts"].duplicate()
	starts.sort_custom(func(a, b):
		return int(a["player"]) < int(b["player"])
	)
	for start in starts:
		var start_pid = int(start["player"])
		var enabled = bool(start.get("enabled", true))
		if open_starts > 0:
			enabled = start_pid < open_starts
		if not enabled:
			continue
		_spawn_player(start)
	_init_fog()
	_recalc_supply()
	_update_defeat()
	last_hash = hash_state()
	if recorder != null:
		recorder.map_id = map_id
		recorder.seed = seed
		recorder.capture_setup(self)
		recorder.add_checksum(0, last_hash)


func note_replay_setup() -> void:
	if recorder != null:
		recorder.capture_setup(self)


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
	_update_tunnels()
	_update_projectiles()
	_apply_damage()
	_remove_dead()
	_flush_spawns()
	_separate_units()
	_clamp_units()
	_recalc_supply()
	_update_defeat()
	_update_fog()
	_tick_buffs()
	tick = exec
	_in_tick = false
	rng.next_u32()
	last_hash = hash_state()
	if recorder != null and tick % SimConst.CHECKSUM_EVERY == 0:
		recorder.add_checksum(tick, last_hash)
	_check_expected()
	if ai_enabled:
		easy_ai.on_tick(self)


func issue(player: int, type: int, entity_ids: Array, target_id: int, x: int, y: int, type_name: String, delay: int = -1, goal_pairs: Array = []) -> void:
	var cmd = SimCommand.new()
	var d = SimConst.INPUT_DELAY if delay < 0 else delay
	if delay < 0 and net_sink != null:
		d = int(net_sink.input_delay)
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
	var goal_of = {}
	for row in goal_pairs:
		goal_of[int(row[0])] = Vector2i(int(row[1]), int(row[2]))
	for v in entity_ids:
		cmd.entity_ids.append(int(v))
	cmd.entity_ids.sort()
	for id in cmd.entity_ids:
		if not goal_of.has(int(id)):
			continue
		var goal: Vector2i = goal_of[int(id)]
		cmd.goal_ids.append(int(id))
		cmd.goal_xs.append(goal.x)
		cmd.goal_ys.append(goal.y)
	_enqueue(cmd)
	if recorder != null:
		recorder.add_command(cmd)
	if net_sink != null:
		net_sink.on_local_command(cmd)


func install_replay(log: ReplayLog) -> void:
	ai_enabled = false
	auto_tunnel_route = log.version >= 3
	for row in log.commands:
		_enqueue(SimCommand.from_dict(row))
	_expected.clear()
	for row in log.checksums:
		_expected[int(row["tick"])] = int(row["hash"]) & 0xFFFFFFFF
	_check_expected()


func hash_state() -> int:
	var h = StateHash.OFFSET
	h = StateHash.mix(h, 7)
	h = StateHash.mix(h, tick)
	h = StateHash.mix(h, 1 if sandbox else 0)
	h = StateHash.mix(h, 1 if ai_hold else 0)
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
		h = StateHash.mix(h, p.supply_cap)
		h = StateHash.mix(h, p.tier)
		h = StateHash.mix(h, p.fury)
		h = StateHash.mix(h, p.warcry_until)
		h = StateHash.mix(h, 1 if p.omniscient else 0)
		h = StateHash.mix(h, p.techs.size())
		for tech_name in p.techs:
			h = StateHash.text(h, str(tech_name))
		for cell in p.fog:
			h = StateHash.mix(h, int(cell))
	h = StateHash.mix(h, entities.size())
	for e in entities:
		h = _hash_entity(h, e)
	return h


func entity_by_id(id: int):
	return _by_id.get(id, null)


func state_digest() -> String:
	var lines = PackedStringArray()
	lines.append("tick=%d hash=%s" % [tick, StateHash.hex(last_hash)])
	for e in entities:
		lines.append("%d %s hp=%d x=%d y=%d order=%d alive=%d" % [e.id, e.type_id, e.hp, e.x, e.y, e.order, 1 if e.alive else 0])
	return "\n".join(lines)


func is_walkable(tx: int, ty: int) -> bool:
	return is_walkable_for(tx, ty, -1)


func is_walkable_for(tx: int, ty: int, owner: int) -> bool:
	if tx < 0 or ty < 0 or tx >= map_w or ty >= map_h:
		return false
	var i = ty * map_w + tx
	if terrain[i] != SimConst.TILE_GRASS:
		return false
	var occ = int(occupancy[i])
	if occ == 0:
		return true
	var b = entity_by_id(occ)
	if b != null and b.role == "gate" and b.complete and b.gate_open and b.owner == owner:
		return true
	return false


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
	return player >= 0 and _open_edge(tx, ty, b.fw, b.fh)


func _open_edge(tx: int, ty: int, fw: int, fh: int) -> bool:
	for y in range(ty - 1, ty + fh + 1):
		for x in range(tx - 1, tx + fw + 1):
			if x >= tx and x < tx + fw and y >= ty and y < ty + fh:
				continue
			if not _tile_inside(x, y) or not is_walkable(x, y):
				continue
			if _steps_off_footprint(x, y, tx, ty, fw, fh):
				return true
	return false


func _tile_inside(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < map_w and y < map_h


func _on_footprint(x: int, y: int, tx: int, ty: int, fw: int, fh: int) -> bool:
	return x >= tx and x < tx + fw and y >= ty and y < ty + fh


func _steps_off_footprint(x: int, y: int, tx: int, ty: int, fw: int, fh: int) -> bool:
	var dirs = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for d in dirs:
		var nx = x + d.x
		var ny = y + d.y
		if _on_footprint(nx, ny, tx, ty, fw, fh):
			continue
		if _tile_inside(nx, ny) and is_walkable(nx, ny):
			return true
	return false


func can_afford_building(player: int, building_id: String) -> bool:
	var b = lib.building(building_id)
	if b == null or player < 0 or player >= players.size():
		return false
	var p = players[player]
	return p.gold >= b.gold and p.timber >= timber_price(player, b.timber) and p.stone >= b.stone


func can_afford_unit(player: int, unit_id: String) -> bool:
	var u = lib.unit(unit_id)
	if u == null or player < 0 or player >= players.size():
		return false
	var p = players[player]
	return p.gold >= gold_price(player, unit_id) and p.timber >= timber_price(player, u.timber) and p.stone >= u.stone


func has_lumber_mill(player: int) -> bool:
	return not completed_ids_with_role(player, "lumber_mill").is_empty()


func timber_price(player: int, base: int) -> int:
	if base <= 0:
		return 0
	if not has_lumber_mill(player):
		return base
	var cut = base * 90 / 100
	if cut < 1:
		cut = 1
	return cut


func gold_price(player: int, unit_id: String) -> int:
	var u = lib.unit(unit_id)
	if u == null:
		return 0
	var g = u.gold
	if _smith_foot(u) and _weapon_level(player) >= 1:
		g = g * 90 / 100
	return g


func train_ticks(player: int, unit_id: String) -> int:
	var u = lib.unit(unit_id)
	if u == null:
		return 1
	var t = u.train_time
	if u.role == "ranged" and has_lumber_mill(player):
		t = maxi(1, t * 80 / 100)
	if _smith_foot(u) and _weapon_level(player) >= 1:
		t = maxi(1, t * 80 / 100)
	return t


func _smith_foot(u) -> bool:
	return u != null and (u.role == "infantry" or u.role == "pike")


func _weapon_level(player: int) -> int:
	if player < 0 or player >= players.size():
		return 0
	return lib.tech_level(players[player].techs, "melee_weapons")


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
	if u.tier > player_tier(b.owner):
		return "Requires a higher hall tier."
	if supply_of(b.owner) + u.supply > supply_cap_of(b.owner):
		return "Need more farms."
	var p = players[b.owner]
	if p.gold < gold_price(b.owner, unit_id) or p.timber < timber_price(b.owner, u.timber) or p.stone < u.stone:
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
	var faction_id = str(faction_override[pid]) if faction_override.has(pid) else str(start["faction"])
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


func _spawn_resource(res_type: int, _tile: int, tx: int, ty: int, fw: int, fh: int, amount: int) -> void:
	var e = SimEntity.new()
	e.id = _alloc_id()
	e.kind = SimEntity.Kind.RESOURCE
	e.type_id = "stone" if res_type == SimConst.RES_STONE else "gold"
	e.owner = -1
	e.resource_type = res_type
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
	e.sight = data.sight
	e.tier = data.tier
	e.min_range = data.min_range
	e.splash = data.splash
	e.line_attack = data.line_attack
	e.ability = data.ability
	e.domain = data.domain
	if e.ability == "hurl_boulder":
		e.armor += 2
	if player >= 0 and player < players.size() and lib.has_tech(players[player].techs, "order_of_the_lantern") and e.type_id.ends_with("knight"):
		e.hp_max += 60
		e.hp += 60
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
	e.drop_gold = data.drop_gold
	e.drop_timber = data.drop_timber
	e.drop_stone = data.drop_stone
	e.supply_provided = data.supply_provided
	e.sight = data.sight
	e.tier = data.tier
	e.damage = data.attack_damage
	e.attack_type = data.attack_type
	e.attack_range = data.attack_range
	e.min_range = data.min_range
	e.splash = data.splash
	e.line_attack = data.line_attack
	e.attack_cooldown = data.attack_cooldown
	e.target_domain = data.target_domain
	e.x = tx * SimConst.FP + data.fw * SimConst.FP / 2
	e.y = ty * SimConst.FP + data.fh * SimConst.FP / 2
	e.prev_x = e.x
	e.prev_y = e.y
	if player >= 0 and player < players.size() and lib.has_tech(players[player].techs, "bastion_doctrine"):
		if e.role == "palisade" or e.role == "stone_wall" or e.role == "gate":
			e.hp_max = e.hp_max * 3 / 2
			e.hp = e.hp_max
		elif e.role.ends_with("tower"):
			e.attack_range += 1024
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
		SimCommand.Type.RALLY:
			_cmd_rally(cmd)
		SimCommand.Type.RESEARCH:
			_cmd_research(cmd)
		SimCommand.Type.UPGRADE:
			_cmd_upgrade(cmd)
		SimCommand.Type.REPAIR:
			_cmd_repair(cmd)
		SimCommand.Type.ABILITY:
			_cmd_ability(cmd)
		SimCommand.Type.ATTACK_GROUND:
			_cmd_attack_ground(cmd)
		SimCommand.Type.TRADE:
			_cmd_trade(cmd)
		SimCommand.Type.GATE:
			_cmd_gate(cmd)
		SimCommand.Type.DEBUG:
			_cmd_debug(cmd)
		SimCommand.Type.WALK:
			_cmd_walk(cmd)
		SimCommand.Type.TUNNEL:
			_cmd_tunnel(cmd)


func _owned_units(cmd: SimCommand) -> Array:
	var out: Array = []
	for id in cmd.entity_ids:
		var e = entity_by_id(int(id))
		if e == null or not e.alive or e.owner != cmd.player or e.kind != SimEntity.Kind.UNIT:
			continue
		if e.in_tunnel:
			continue
		out.append(e)
	return out


func _cmd_move(cmd: SimCommand, attack_move: bool) -> void:
	var units = _owned_units(cmd)
	if units.is_empty():
		return
	units.sort_custom(func(a, b):
		return a.id < b.id
	)
	var explicit = {}
	for i in cmd.goal_ids.size():
		explicit[int(cmd.goal_ids[i])] = Vector2i(int(cmd.goal_xs[i]), int(cmd.goal_ys[i]))
	var planned = plan_group_goals(_ids_of(units), Vector2i(cmd.x, cmd.y), cmd.player)
	var dest_of = {}
	for row in planned:
		dest_of[int(row[0])] = Vector2i(int(row[1]), int(row[2]))
	for id in explicit.keys():
		var want: Vector2i = explicit[id]
		if not is_walkable_for(want.x, want.y, cmd.player):
			want = _nearest_walkable(want.x, want.y)
		dest_of[int(id)] = want
	var front: Array = []
	var back: Array = []
	for e in units:
		var dest: Vector2i = dest_of[e.id]
		var here = tile_of_pos(e.x, e.y)
		var row = {"e": e, "dest": dest, "dist": MathU.octile(here.x, here.y, dest.x, dest.y)}
		if formation_rank(e) == 0:
			front.append(row)
		else:
			back.append(row)
	front.sort_custom(func(a, b):
		if int(a["dist"]) != int(b["dist"]):
			return int(a["dist"]) < int(b["dist"])
		return a["e"].id < b["e"].id
	)
	back.sort_custom(func(a, b):
		var ra = formation_rank(a["e"])
		var rb = formation_rank(b["e"])
		if ra != rb:
			return ra < rb
		if int(a["dist"]) != int(b["dist"]):
			return int(a["dist"]) < int(b["dist"])
		return a["e"].id < b["e"].id
	)
	# Infantry take their paths and start marching before any ranged unit
	# is allowed to leave. A later order overwrites depart_tick, so a waiting
	# archer never keeps a stale deploy.
	var stamp = 0
	for row in front:
		_issue_group_step(row["e"], row["dest"], attack_move, cmd.tick + stamp * SimConst.MOVE_STAGGER)
		stamp += 1
	var back_start = cmd.tick
	if not front.is_empty() and not back.is_empty():
		var last_front = cmd.tick + (front.size() - 1) * SimConst.MOVE_STAGGER
		back_start = last_front + SimConst.INFANTRY_LEAD
	stamp = 0
	for row in back:
		_issue_group_step(row["e"], row["dest"], attack_move, back_start + stamp * SimConst.MOVE_STAGGER)
		stamp += 1


func _issue_group_step(e: SimEntity, dest: Vector2i, attack_move: bool, depart: int) -> void:
	var here = tile_of_pos(e.x, e.y)
	e.order = SimEntity.Order.ATTACK_MOVE if attack_move else SimEntity.Order.MOVE
	e.tunnel_enter_id = 0
	_clear_tunnel_resume(e)
	e.dest_tx = dest.x
	e.dest_ty = dest.y
	e.target_id = 0
	e.resume_attack_move = false
	e.resume_move = false
	e.form_index = -1
	e.form_lanes = 0
	e.path_i = 0
	e.repath_cd = 0
	e.arrive_r = 0
	e.repath_tries = 0
	e.block_wait = 0
	e.stuck_for = 0
	e.best_dist = 1 << 20
	e.depart_tick = depart
	if _begin_tunnel_route(e, dest, e.order, 0):
		e.depart_tick = depart
		return
	e.path = _path(here, dest, e.owner)


func _ids_of(units: Array) -> Array:
	var ids: Array = []
	for e in units:
		ids.append(e.id)
	return ids


func plan_group_goals(unit_ids: Array, click: Vector2i, owner: int, facing_override: Vector2i = Vector2i.ZERO) -> Array:
	var units: Array = []
	for id in unit_ids:
		var e = entity_by_id(int(id))
		if e == null or not e.alive or e.kind != SimEntity.Kind.UNIT or e.owner != owner or e.in_tunnel:
			continue
		units.append(e)
	if units.is_empty():
		return []
	units.sort_custom(func(a, b):
		return _formation_before(a, b)
	)
	var origin = _nearest_walkable(click.x, click.y)
	var facing = facing_override
	if facing == Vector2i.ZERO:
		facing = _travel_facing(units, origin)
	var tiles = _formation_slots(origin, units.size(), facing, owner)
	return _assign_front(units, tiles, facing)


func preview_facing(unit_ids: Array, click: Vector2i, owner: int, steps: int) -> Vector2i:
	var units: Array = []
	for id in unit_ids:
		var e = entity_by_id(int(id))
		if e == null or not e.alive or e.kind != SimEntity.Kind.UNIT or e.owner != owner:
			continue
		units.append(e)
	if units.is_empty():
		return Vector2i(0, 1)
	var origin = _nearest_walkable(click.x, click.y)
	var facing = _travel_facing(units, origin)
	if facing == Vector2i.ZERO:
		facing = Vector2i(0, 1)
	return rotate_facing(facing, steps)


func rotate_facing(facing: Vector2i, steps: int) -> Vector2i:
	var dirs: Array = [
		Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1),
		Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1),
	]
	var idx = 0
	for i in dirs.size():
		if dirs[i] == facing:
			idx = i
			break
	var n = steps % 8
	if n < 0:
		n += 8
	return dirs[(idx + n) % 8]


func is_back_rank(e: SimEntity) -> bool:
	return formation_rank(e) > 0


## Front to back: melee, archers, casters and ranged siege, healers, workers.
## Melee siege stays with the front line. Ties break on unit id.
func formation_rank(e: SimEntity) -> int:
	var r = e.role
	if r == "worker":
		return 4
	if r == "healer" or r == "support":
		return 3
	if r == "caster":
		return 2
	if r == "siege":
		return 2 if e.attack_range > 1500 else 0
	if r == "ranged":
		return 1
	if r == "elite" and e.attack_range > 1500:
		return 1
	return 0


func _formation_before(a: SimEntity, b: SimEntity) -> bool:
	var ra = formation_rank(a)
	var rb = formation_rank(b)
	if ra != rb:
		return ra < rb
	return a.id < b.id


func _assign_front(units: Array, tiles: Array, facing: Vector2i) -> Array:
	var sx = 0
	var sy = 0
	for e in units:
		var t = tile_of_pos(e.x, e.y)
		sx += t.x
		sy += t.y
	var centroid = Vector2i(sx / units.size(), sy / units.size())
	var ordered = tiles.duplicate()
	ordered.sort_custom(func(a, b):
		var sa = _front_score(a, centroid, facing)
		var sb = _front_score(b, centroid, facing)
		if sa != sb:
			return sa > sb
		if a.y != b.y:
			return a.y < b.y
		return a.x < b.x
	)
	var groups: Array = [[], [], [], [], []]
	for e in units:
		var rank = clampi(formation_rank(e), 0, 4)
		groups[rank].append(e)
	var out: Array = []
	var cursor = 0
	for rank in 5:
		var group: Array = groups[rank]
		if group.is_empty():
			continue
		group.sort_custom(func(a, b):
			return a.id < b.id
		)
		var slice: Array = []
		var take = mini(group.size(), ordered.size() - cursor)
		for i in take:
			slice.append(ordered[cursor])
			cursor += 1
		out.append_array(_assign_nearest(group, slice))
	if out.size() < units.size():
		var taken = {}
		for row in out:
			taken[int(row[0])] = true
		var left: Array = []
		for e in units:
			if not taken.has(e.id):
				left.append(e)
		var used = {}
		for row in out:
			used[int(row[2]) * map_w + int(row[1])] = true
		var spare: Array = []
		for tile in ordered:
			var key = tile.y * map_w + tile.x
			if not used.has(key):
				spare.append(tile)
		out.append_array(_assign_nearest(left, spare))
	return out


func _front_score(tile: Vector2i, centroid: Vector2i, facing: Vector2i) -> int:
	var dx = tile.x - centroid.x
	var dy = tile.y - centroid.y
	if facing != Vector2i.ZERO:
		return dx * facing.x + dy * facing.y
	return dx * dx + dy * dy


func _cmd_attack(cmd: SimCommand) -> void:
	var tgt = entity_by_id(cmd.target_id)
	if tgt == null or not tgt.alive or tgt.owner < 0 or tgt.owner == cmd.player:
		return
	if tgt.kind == SimEntity.Kind.RESOURCE:
		return
	if tgt.kind == SimEntity.Kind.UNIT and tgt.in_tunnel:
		return
	for e in _owned_units(cmd):
		e.order = SimEntity.Order.ATTACK
		e.tunnel_enter_id = 0
		_clear_tunnel_resume(e)
		e.target_id = tgt.id
		e.resume_attack_move = false
		e.resume_move = false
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
		e.tunnel_enter_id = 0
		_clear_tunnel_resume(e)
		e.order = SimEntity.Order.RETURN if e.cargo > 0 else SimEntity.Order.GATHER


func _cmd_stop(cmd: SimCommand) -> void:
	for e in _owned_units(cmd):
		e.order = SimEntity.Order.IDLE
		e.target_id = 0
		e.resume_attack_move = false
		e.resume_move = false
		e.path = []
		e.path_i = 0
		e.depart_tick = 0
		e.tunnel_enter_id = 0
		_clear_tunnel_resume(e)


func _cmd_train(cmd: SimCommand) -> void:
	if cmd.entity_ids.is_empty():
		return
	var blocked = train_block_reason(int(cmd.entity_ids[0]), cmd.type_name)
	if blocked != "":
		_reject(cmd.player, blocked)
		return
	var b = entity_by_id(int(cmd.entity_ids[0]))
	var u = lib.unit(cmd.type_name)
	var p: Player = players[b.owner]
	p.gold -= gold_price(b.owner, cmd.type_name)
	p.timber -= timber_price(b.owner, u.timber)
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
		_reject(cmd.player, "Cannot build that.")
		return
	var blocked = build_gate(cmd.player, cmd.type_name)
	if blocked != "":
		_reject(cmd.player, blocked)
		return
	if not can_place(cmd.player, cmd.type_name, cmd.x, cmd.y):
		_reject(cmd.player, "No valid spot.")
		return
	if not can_afford_building(cmd.player, cmd.type_name):
		_reject(cmd.player, resource_gap(cmd.player, data.gold, data.timber, data.stone))
		return
	var p: Player = players[cmd.player]
	p.gold -= data.gold
	p.timber -= timber_price(cmd.player, data.timber)
	p.stone -= data.stone
	var built = _create_building(cmd.player, data, cmd.x, cmd.y, false)
	w.order = SimEntity.Order.BUILD
	w.target_id = built.id
	w.path = []
	w.path_i = 0


func _update_buildings() -> void:
	for e in entities:
		if e.kind != SimEntity.Kind.BUILDING or not e.alive:
			continue
		if e.complete:
			_advance_upgrade(e)
			_advance_research(e)
			_regen_building(e)
			_step_walking_building(e)
			if e.attack_range > 0:
				_tower_attack(e)
		if not e.complete:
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
		e.train_progress += work_pace
		if e.train_progress >= train_ticks(e.owner, uname):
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
	var spawned = _spawn_unit(b.owner, unit_id, s.x, s.y)
	if spawned == null:
		return false
	if b.rally_set:
		spawned.order = SimEntity.Order.MOVE
		spawned.dest_tx = b.rally_tx
		spawned.dest_ty = b.rally_ty
		spawned.path = _path(Vector2i(s.x, s.y), Vector2i(b.rally_tx, b.rally_ty), b.owner)
		spawned.path_i = 0
	if spawned.ability == "gang" and slots.size() > 1:
		var s2: Vector2i = slots[1]
		var twin = _spawn_unit(b.owner, unit_id, s2.x, s2.y)
		if twin != null and b.rally_set:
			twin.order = SimEntity.Order.MOVE
			twin.dest_tx = b.rally_tx
			twin.dest_ty = b.rally_ty
			twin.path = _path(Vector2i(s2.x, s2.y), Vector2i(b.rally_tx, b.rally_ty), b.owner)
			twin.path_i = 0
	return true


func _update_units() -> void:
	_repath_budget = 16
	_begin_claims()
	for e in entities:
		if e.kind != SimEntity.Kind.UNIT or not e.alive or e.hp <= 0:
			continue
		if e.in_tunnel:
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
			SimEntity.Order.REPAIR:
				_do_repair(e)
		_unit_extras(e)
		_tick_tunnel_walk(e)


func _update_idle(e: SimEntity) -> void:
	if not e.auto_acquire:
		return
	var reach = e.attack_range
	if e.acquire_range > reach:
		reach = e.acquire_range
	var foe = _nearest_enemy(e, reach)
	if foe == null:
		return
	e.order = SimEntity.Order.ATTACK
	e.target_id = foe.id
	e.resume_attack_move = false
	e.resume_move = false
	_update_attack(e)


func _update_move_order(e: SimEntity) -> void:
	# Waiting units hold still. Ranged units in a mixed group keep a later
	# depart_tick until every infantry unit has started and the lead-out ends.
	if tick < e.depart_tick:
		return
	# Stop to fight only when an enemy is already inside this unit's weapon
	# range. A distant acquire must not drop the march or the formation slot.
	if e.order == SimEntity.Order.ATTACK_MOVE or (e.order == SimEntity.Order.MOVE and e.auto_acquire):
		var close = _enemy_in_weapon_range(e)
		if close != null:
			_engage_from_march(e, close)
			return
	if e.order == SimEntity.Order.ATTACK_MOVE and _close_enough(e):
		var foe = _nearest_enemy(e, e.acquire_range)
		if foe != null:
			e.order = SimEntity.Order.ATTACK
			e.target_id = foe.id
			e.resume_attack_move = true
			e.resume_move = false
			e.form_lanes = 0
			e.depart_tick = 0
			_update_attack(e)
			return
	if e.form_lanes > 0:
		_update_formation(e)
		return
	if _close_enough(e):
		_arrive(e)
		return
	_note_stuck(e)
	if e.path_i >= e.path.size():
		_try_repath(e, Vector2i(e.dest_tx, e.dest_ty))
	else:
		_follow_path(e)
	if _close_enough(e):
		_arrive(e)


func _engage_from_march(e: SimEntity, foe: SimEntity) -> void:
	e.resume_attack_move = e.order == SimEntity.Order.ATTACK_MOVE
	e.resume_move = e.order == SimEntity.Order.MOVE
	e.order = SimEntity.Order.ATTACK
	e.target_id = foe.id
	e.form_lanes = 0
	e.depart_tick = 0
	_update_attack(e)


func _enemy_in_weapon_range(e: SimEntity):
	var reach = _attack_reach(e)
	if e.acquire_range > reach:
		reach = e.acquire_range
	var foe = _nearest_enemy(e, reach)
	if foe != null and _in_range(e, foe):
		return foe
	# Nearest in acquire range may be out of weapon range while a closer
	# enemy is already inside it. Scan weapon range directly.
	return _nearest_enemy_in_weapon_range(e)


func _nearest_enemy_in_weapon_range(e: SimEntity):
	var best = null
	var best_d = 1 << 62
	for o in entities:
		if not o.alive or o.id == e.id or o.owner < 0 or o.owner == e.owner:
			continue
		if o.kind == SimEntity.Kind.RESOURCE:
			continue
		if o.kind == SimEntity.Kind.UNIT and o.in_tunnel:
			continue
		if not _in_range(e, o):
			continue
		var d = _range_dist2(e, o)
		if o.ability == "stealth" and d > 4 * 1024 * 1024:
			continue
		if best == null or d < best_d or (d == best_d and o.id < best.id):
			best = o
			best_d = d
	return best


func _update_attack(e: SimEntity) -> void:
	var tgt = entity_by_id(e.target_id)
	var marching = e.resume_attack_move or e.resume_move
	if tgt == null or not tgt.alive or tgt.kind == SimEntity.Kind.RESOURCE or tgt.owner < 0 or tgt.owner == e.owner or (tgt.kind == SimEntity.Kind.UNIT and tgt.in_tunnel):
		var alt = _enemy_in_weapon_range(e) if marching else _nearest_enemy(e, e.acquire_range)
		if alt != null:
			e.target_id = alt.id
			tgt = alt
		else:
			_finish_attack(e)
			return
	if not _in_range(e, tgt):
		var nearer = _enemy_in_weapon_range(e) if marching else _nearest_enemy(e, e.acquire_range)
		if nearer != null and _in_range(e, nearer):
			e.target_id = nearer.id
			tgt = nearer
		elif marching:
			# The fight around this unit ended or the target stepped out of
			# weapon range. Resume the unfinished march instead of chasing.
			_finish_attack(e)
			return
	if _in_range(e, tgt):
		e.path = []
		e.path_i = 0
		e.stuck_for = 0
		_try_strike(e, tgt)
		return
	# Out of weapon range: keep closing on the target, or keep the unfinished
	# march if the chase cannot step this tick. Never stand and swing early.
	var before_x = e.x
	var before_y = e.y
	_note_stuck(e)
	var approach = _approach_tile(e, tgt)
	if approach.x >= 0:
		var here = tile_of_pos(e.x, e.y)
		if here == approach:
			_step_toward(e, tgt.x, tgt.y)
		else:
			if e.path_i >= e.path.size():
				_repath_close(e, approach)
			else:
				_follow_path(e)
			if e.x == before_x and e.y == before_y:
				_steer_to(e, approach)
	if e.x == before_x and e.y == before_y and (e.resume_attack_move or e.resume_move) and not _close_enough(e):
		_continue_march(e)
	if _in_range(e, tgt):
		_try_strike(e, tgt)


func _repath_close(e: SimEntity, goal: Vector2i) -> void:
	var here = tile_of_pos(e.x, e.y)
	if here == goal:
		return
	if _repath_budget <= 0:
		return
	_repath_budget -= 1
	e.repath_tries += 1
	if e.repath_tries > 24:
		_fallback_move(e)
		return
	e.path = _path(here, goal, e.owner)
	e.path_i = 0
	if e.path.is_empty():
		_fallback_move(e)


func _continue_march(e: SimEntity) -> void:
	if e.form_lanes > 0:
		_update_formation(e)
		return
	if _close_enough(e):
		return
	if e.path_i >= e.path.size():
		var here = tile_of_pos(e.x, e.y)
		var dest = Vector2i(e.dest_tx, e.dest_ty)
		if here != dest:
			e.path = _path(here, dest, e.owner)
			e.path_i = 0
	_follow_path(e)


func _finish_attack(e: SimEntity) -> void:
	e.target_id = 0
	e.path = []
	e.path_i = 0
	if e.resume_attack_move or e.resume_move:
		var back = SimEntity.Order.ATTACK_MOVE if e.resume_attack_move else SimEntity.Order.MOVE
		e.resume_attack_move = false
		e.resume_move = false
		e.order = back
		var here = tile_of_pos(e.x, e.y)
		var dest = Vector2i(e.dest_tx, e.dest_ty)
		if here != dest:
			e.path = _path(here, dest, e.owner)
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
		e.gather_timer += work_pace
		var res = lib.resource(node.resource_type)
		var need = 30 if res == null else res.gather_ticks
		if e.gather_timer >= need:
			var cap = _carry_cap(e, node.resource_type)
			var take = mini(cap, node.resource_left)
			if take <= 0:
				e.order = SimEntity.Order.IDLE
				return
			var tend = node.resource_type == SimConst.RES_TIMBER and _tends_timber(e.owner)
			if not tend:
				node.resource_left -= take
			e.cargo_type = node.resource_type
			e.cargo = take
			e.gather_timer = 0
			e.last_res = node.resource_type
			if not tend and node.resource_left <= 0:
				_deplete(node)
			e.order = SimEntity.Order.RETURN
			e.path = []
			e.path_i = 0
		return
	_move_adjacent(e, node)


func _do_return(e: SimEntity) -> void:
	var drop = _nearest_dropoff(e.owner, e.x, e.y, e.cargo_type)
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
		b.progress += work_pace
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
		var gross = e.cargo
		if lib.has_tech(p.techs, "charter_of_guilds"):
			gross = gross * 110 / 100
		p.gold_deposited += gross
		p.gold += lib.keep_gold(gross, p.supply)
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
	if not _range_ok(e, tgt):
		return
	e.attack_cd = _strike_cooldown(e)
	if e.ability == "twin_axes" and _owner_tier(e) >= 2:
		e.gather_timer += 1
	if e.ability == "boom" and tgt.kind == SimEntity.Kind.BUILDING:
		_add_damage(tgt.id, 250, e.id)
		e.hp = 0
		return
	if _attack_reach(e) > 2000:
		_spawn_projectile(e, tgt.x, tgt.y, tgt.id)
		if e.ability == "twin_axes" and _owner_tier(e) >= 2 and e.gather_timer % 3 == 0:
			_spawn_projectile(e, tgt.x, tgt.y, tgt.id)
		return
	_queue_hit(e, tgt, _outgoing_damage(e, tgt))
	if e.ability == "lance_charge" or e.ability == "momentum":
		e.tiles_moved = 0
	if e.ability == "trample":
		_knock_back(e, tgt)
	if e.ability == "lightning_hex" or e.ability == "bramble" or e.ability == "barbed_bolt":
		tgt.buff = "slow"
		tgt.buff_until = tick + 80
	if e.ability == "lightning_hex":
		var ally = _wounded_ally(e)
		if ally != null:
			ally.buff = "bloodlust"
			ally.buff_until = tick + 80
	damage_events += 1


func _apply_damage() -> void:
	var ids: Array = _damage.keys()
	ids.sort()
	for id in ids:
		var e = entity_by_id(int(id))
		if e == null or not e.alive or e.kind == SimEntity.Kind.RESOURCE:
			continue
		if e.kind == SimEntity.Kind.UNIT and e.in_tunnel:
			continue
		var dealt = int(_damage[id])
		if e.kind == SimEntity.Kind.UNIT:
			e.was_hit = true
		e.hp -= dealt
		if e.hp <= 0:
			e.hp = 0
			e.alive = false
			_note_kill(e)
	_damage.clear()


func _remove_dead() -> void:
	var kept: Array = []
	for e in entities:
		if e.hp <= 0 and e.kind != SimEntity.Kind.RESOURCE:
			e.alive = false
		if not e.alive:
			_clear_occupancy(e)
			if e.kind == SimEntity.Kind.BUILDING and e.role == "tunnel":
				_on_tunnel_destroyed(e)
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
		if e.alive and e.kind == SimEntity.Kind.UNIT and not e.in_tunnel:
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
		if _anchored(units[i]) or _planted(units[i]):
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


func _planted(e: SimEntity) -> bool:
	if e.role == "worker" or e.order != SimEntity.Order.IDLE:
		return false
	var t = tile_of_pos(e.x, e.y)
	return t.x == e.dest_tx and t.y == e.dest_ty


func _anchored(e: SimEntity) -> bool:
	if e.order == SimEntity.Order.GATHER or e.order == SimEntity.Order.BUILD:
		var t = entity_by_id(e.target_id)
		return t != null and t.alive and _adjacent_to_entity(e, t)
	if e.order == SimEntity.Order.RETURN:
		var drop = _nearest_dropoff(e.owner, e.x, e.y, e.cargo_type)
		return drop != null and _adjacent_to_entity(e, drop)
	return false


func _recalc_supply() -> void:
	for p in players:
		p.supply = 0
		p.supply_cap = 0
	for e in entities:
		if e.alive and e.kind == SimEntity.Kind.UNIT and e.owner >= 0 and e.owner < players.size():
			players[e.owner].supply += e.supply
	for e in _incoming:
		if e.owner >= 0 and e.owner < players.size():
			players[e.owner].supply += e.supply
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.BUILDING or e.owner < 0 or not e.complete:
			continue
		players[e.owner].supply_cap += e.supply_provided
	for p2 in players:
		if p2.supply_cap > lib.supply_cap:
			p2.supply_cap = lib.supply_cap
		p2.tier = _tier_of(p2.id)
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.BUILDING or e.owner < 0:
			continue
		for uname in e.queue:
			var u = lib.unit(str(uname))
			if u != null:
				players[e.owner].supply += u.supply


func _update_defeat() -> void:
	for p in players:
		var any = false
		for e in entities:
			if e.alive and e.kind == SimEntity.Kind.BUILDING and e.owner == p.id:
				any = true
				break
		p.defeated = not any


func _check_expected() -> void:
	if not _expected.has(tick):
		return
	var want = int(_expected[tick]) & 0xFFFFFFFF
	if last_hash != want:
		desync = true
		desync_reason = "tick %d expected %s got %s" % [tick, StateHash.hex(want), StateHash.hex(last_hash)]


func _update_formation(e: SimEntity) -> void:
	if not _standing_ok(e):
		_snap_unit(e)
		_release_stuck(e)
		return
	if e.stuck_for >= 48 and not e.path.is_empty():
		e.path_i = 0
		e.stuck_for = 0
	if e.path.is_empty():
		_reform_formation(e)
		return
	if e.path_i < 0:
		e.path_i = 0
	if e.path_i >= e.path.size():
		e.path_i = e.path.size() - 1
	var along_now = _closest_path_index(e)
	if along_now > e.path_i:
		e.path_i = along_now
	var slow = _formation_slow(e)
	var count = _formation_count(e)
	var span = (count - 1) / maxi(1, e.form_lanes)
	var cap = slow + span + 3
	if cap >= e.path.size():
		cap = e.path.size() - 1
	var want = e.path_i
	if want > cap:
		want = cap
	if want < 0:
		want = 0
	if want >= e.path.size():
		want = e.path.size() - 1
	var perp = _path_perp(e.path, want)
	var width = _corridor_width(e.path[want], perp)
	var col = e.form_index % width
	var slot = _lane_slot(e.path[want], perp, col, width)
	var here = tile_of_pos(e.x, e.y)
	var band = e.path[want]
	var tile_d = maxi(absi(here.x - band.x), absi(here.y - band.y))
	var slot_d = maxi(absi(here.x - slot.x), absi(here.y - slot.y))
	var in_band = false
	if _line_clear(here, band, e.owner):
		in_band = tile_d <= maxi(1, width / 2) or slot_d <= 1
	if in_band and e.path_i < cap:
		e.path_i += 1
	if want >= e.path.size() - 1 and in_band and slow + span >= e.path.size() - 1:
		_reform_formation(e)
		return
	if not _line_clear(here, slot, e.owner):
		slot = band
	if here != slot and not _line_clear(here, slot, e.owner):
		if (tick + e.id) % 4 == 0:
			var rescue = _path(here, slot, e.owner)
			if rescue.size() > 0 and _can_enter(e, rescue[0]):
				_claim_next(e, rescue[0])
				_step_toward(e, rescue[0].x * SimConst.FP + SimConst.FP / 2, rescue[0].y * SimConst.FP + SimConst.FP / 2)
				e.stuck_for = 0
				return
		e.stuck_for += 1
		return
	if here != slot:
		var before_d = maxi(absi(here.x - slot.x), absi(here.y - slot.y))
		if not _steer_to(e, slot):
			e.stuck_for += 1
			if e.stuck_for >= 24 and (tick + e.id) % 5 == 0 and _repath_budget > 0:
				var rescue2 = _path(here, slot, e.owner)
				if rescue2.size() > 0:
					var step: Vector2i = rescue2[0]
					if _can_enter(e, step):
						_repath_budget -= 1
						_claim_next(e, step)
						_step_toward(e, step.x * SimConst.FP + SimConst.FP / 2, step.y * SimConst.FP + SimConst.FP / 2)
		else:
			var after = tile_of_pos(e.x, e.y)
			var after_d = maxi(absi(after.x - slot.x), absi(after.y - slot.y))
			if after_d < before_d or e.path_i > want:
				e.stuck_for = 0
			else:
				e.stuck_for += 1


func _formation_key(e: SimEntity) -> String:
	return "%d:%d:%d" % [e.owner, e.dest_tx, e.dest_ty]


func _formation_members(e: SimEntity) -> Array:
	var out: Array = []
	for o in entities:
		if not o.alive or o.form_lanes <= 0 or o.owner != e.owner:
			continue
		if o.dest_tx != e.dest_tx or o.dest_ty != e.dest_ty:
			continue
		if o.order != SimEntity.Order.MOVE and o.order != SimEntity.Order.ATTACK_MOVE:
			continue
		out.append(o)
	return out


func _closest_path_index(e: SimEntity) -> int:
	var here = tile_of_pos(e.x, e.y)
	var best_i = 0
	var best_d = 1 << 30
	for i in e.path.size():
		var p: Vector2i = e.path[i]
		var d = MathU.octile(here.x, here.y, p.x, p.y)
		if d < best_d or (d == best_d and i > best_i):
			best_d = d
			best_i = i
	return best_i


func _formation_slow(e: SimEntity) -> int:
	var key = _formation_key(e)
	if _form_tick != tick:
		_form_tick = tick
		_form_leads.clear()
	if _form_leads.has(key):
		return int(_form_leads[key])
	var slow = 1 << 30
	for o in _formation_members(e):
		if o.stuck_for >= 48 or not _standing_ok(o):
			continue
		var along = _closest_path_index(o)
		if along < slow:
			slow = along
	if slow == 1 << 30:
		slow = 0
	_form_leads[key] = slow
	return slow


func _formation_count(e: SimEntity) -> int:
	return maxi(1, _formation_members(e).size())


func _path_perp(path: Array, index: int) -> Vector2i:
	var prev_i = index - 1 if index > 0 else index
	var next_i = index + 1 if index + 1 < path.size() else index
	var a: Vector2i = path[prev_i]
	var b: Vector2i = path[next_i]
	if absi(b.x - a.x) >= absi(b.y - a.y):
		return Vector2i(0, 1)
	return Vector2i(1, 0)


func _corridor_width(tile: Vector2i, perp: Vector2i) -> int:
	var extra = 0
	var k = 1
	while k < 9:
		if not is_walkable(tile.x + perp.x * k, tile.y + perp.y * k):
			break
		extra += 1
		k += 1
	k = 1
	while k < 9:
		if not is_walkable(tile.x - perp.x * k, tile.y - perp.y * k):
			break
		extra += 1
		k += 1
	var width = 1 + extra
	if width > 8:
		width = 8
	return width


func _lane_slot(tile: Vector2i, perp: Vector2i, col: int, width: int) -> Vector2i:
	var offset = col - width / 2
	var step = 1 if offset >= 0 else -1
	var guard = 0
	while guard < 10:
		var sx = tile.x + perp.x * offset
		var sy = tile.y + perp.y * offset
		if is_walkable(sx, sy):
			return Vector2i(sx, sy)
		if offset == 0:
			break
		offset -= step
		guard += 1
	return tile


func _steer_to(e: SimEntity, slot: Vector2i) -> bool:
	var here = tile_of_pos(e.x, e.y)
	if here == slot:
		return true
	var best = here
	var best_d = MathU.octile(here.x, here.y, slot.x, slot.y)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var nx = here.x + dx
			var ny = here.y + dy
			if not is_walkable_for(nx, ny, e.owner):
				continue
			if dx != 0 and dy != 0:
				if not is_walkable_for(here.x + dx, here.y, e.owner) or not is_walkable_for(here.x, here.y + dy, e.owner):
					continue
			if not _can_enter(e, Vector2i(nx, ny)):
				continue
			var dist = MathU.octile(nx, ny, slot.x, slot.y)
			if dist < best_d or (dist == best_d and (ny < best.y or (ny == best.y and nx < best.x))):
				best = Vector2i(nx, ny)
				best_d = dist
	if best == here:
		return false
	_claim_next(e, best)
	return _step_toward(e, best.x * SimConst.FP + SimConst.FP / 2, best.y * SimConst.FP + SimConst.FP / 2)


func _can_enter(e: SimEntity, node: Vector2i) -> bool:
	if node.x < 0 or node.y < 0 or node.x >= map_w or node.y >= map_h:
		return false
	var here = tile_of_pos(e.x, e.y)
	if here == node:
		return true
	var i = node.y * map_w + node.x
	if i < 0 or i >= _claim.size():
		return false
	var holder = int(_claim[i])
	if holder == 0 or holder == e.id:
		return true
	var other = entity_by_id(holder)
	if other == null:
		return true
	if other.role == "worker":
		return true
	return false


func _reform_formation(e: SimEntity) -> void:
	var idx = e.form_index
	var gx = e.dest_tx
	var gy = e.dest_ty
	e.form_lanes = 0
	e.form_index = -1
	var goal = _formation_goal(maxi(0, idx), gx, gy)
	e.dest_tx = goal.x
	e.dest_ty = goal.y
	e.path = _path(tile_of_pos(e.x, e.y), goal, e.owner)
	e.path_i = 0
	e.repath_tries = 0
	e.stuck_for = 0
	e.best_dist = 1 << 20


func _close_enough(e: SimEntity) -> bool:
	var here = tile_of_pos(e.x, e.y)
	var dx = absi(here.x - e.dest_tx)
	var dy = absi(here.y - e.dest_ty)
	return maxi(dx, dy) <= e.arrive_r


func _arrive(e: SimEntity) -> void:
	e.order = SimEntity.Order.IDLE
	e.path = []
	e.path_i = 0
	e.block_wait = 0
	e.stuck_for = 0
	e.resume_attack_move = false
	e.resume_move = false


func _is_flowing(u: SimEntity) -> bool:
	if u.order == SimEntity.Order.ATTACK and u.path.is_empty():
		return false
	return u.order == SimEntity.Order.MOVE or u.order == SimEntity.Order.ATTACK_MOVE or u.order == SimEntity.Order.ATTACK or u.order == SimEntity.Order.RETURN


func _note_stuck(e: SimEntity) -> void:
	var here = tile_of_pos(e.x, e.y)
	var dist = MathU.octile(here.x, here.y, e.dest_tx, e.dest_ty)
	if e.order == SimEntity.Order.ATTACK:
		var tgt = entity_by_id(e.target_id)
		if tgt != null:
			dist = MathU.octile(here.x, here.y, tgt.x / SimConst.FP, tgt.y / SimConst.FP)
	if dist < e.best_dist:
		e.best_dist = dist
		e.stuck_for = 0
		return
	e.stuck_for += 1
	if e.stuck_for < 90:
		return
	e.stuck_for = 0
	e.path = []
	e.path_i = 0
	e.repath_tries += 1
	if e.repath_tries > 24:
		_fallback_move(e)


func _try_repath(e: SimEntity, goal: Vector2i) -> void:
	if _close_enough(e) and e.order != SimEntity.Order.ATTACK:
		_arrive(e)
		return
	var here = tile_of_pos(e.x, e.y)
	if here == goal:
		return
	if (tick + e.id) % 3 != 0:
		return
	if _repath_budget <= 0:
		return
	_repath_budget -= 1
	e.repath_tries += 1
	if e.repath_tries > 24:
		_fallback_move(e)
		return
	e.path = _path(here, goal, e.owner)
	e.path_i = 0
	if e.path.is_empty():
		_fallback_move(e)


func _fallback_move(e: SimEntity) -> void:
	if e.tunnel_resume_order != 0:
		return
	if e.order == SimEntity.Order.ATTACK:
		var alt = _nearest_enemy(e, e.acquire_range)
		if alt != null:
			e.target_id = alt.id
			e.repath_tries = 0
			e.best_dist = 1 << 20
			e.path = []
			e.path_i = 0
			return
	if _close_enough(e) or maxi(absi(tile_of_pos(e.x, e.y).x - e.dest_tx), absi(tile_of_pos(e.x, e.y).y - e.dest_ty)) <= e.arrive_r + 1:
		_arrive(e)
		return
	var spot = _nearest_walkable(e.dest_tx, e.dest_ty)
	var here = tile_of_pos(e.x, e.y)
	var path = _path(here, spot, e.owner)
	if path.is_empty():
		_arrive(e)
		return
	e.dest_tx = spot.x
	e.dest_ty = spot.y
	e.arrive_r = 0
	e.path = path
	e.path_i = 0
	e.repath_tries = 0
	e.best_dist = 1 << 20
	e.stuck_for = 0


func _claim_holder(node: Vector2i):
	if not _tile_inside(node.x, node.y):
		return null
	var i = node.y * map_w + node.x
	if i < 0 or i >= _claim.size():
		return null
	return entity_by_id(int(_claim[i]))


func _shove_worker(w: SimEntity, pusher: SimEntity) -> void:
	if w == null or not w.alive or w.role != "worker":
		return
	var here = tile_of_pos(w.x, w.y)
	var from = tile_of_pos(pusher.x, pusher.y)
	var ax = here.x - from.x
	var ay = here.y - from.y
	if ax == 0 and ay == 0:
		ax = 1
	var dirs = [Vector2i(ax, ay), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
	for d in dirs:
		var nx = here.x + d.x
		var ny = here.y + d.y
		if not _tile_inside(nx, ny) or not is_walkable_for(nx, ny, w.owner):
			continue
		if _unit_on_tile(nx, ny) != 0:
			continue
		var ci = ny * map_w + nx
		if ci >= 0 and ci < _claim.size() and int(_claim[ci]) != 0 and int(_claim[ci]) != w.id:
			continue
		w.x = nx * SimConst.FP + SimConst.FP / 2
		w.y = ny * SimConst.FP + SimConst.FP / 2
		if ci >= 0 and ci < _claim.size():
			_claim[ci] = w.id
		return


func _follow_path(e: SimEntity) -> void:
	if e.path_i >= e.path.size():
		return
	var node: Vector2i = e.path[e.path_i]
	if not is_walkable_for(node.x, node.y, e.owner):
		if e.ability == "bound" and _bound_past(e, node):
			return
		e.path = []
		e.path_i = 0
		return
	if not _claim_next(e, node):
		var other = _claim_holder(node)
		if other != null and other.owner == e.owner and other.role != "worker" and _is_flowing(other):
			e.block_wait += 1
			var need = 3 + (e.id % 5)
			if e.block_wait < need + 8:
				return
			e.block_wait = 0
			e.path = []
			e.path_i = 0
			return
		var side = _sidestep(e, node)
		if side.x >= 0:
			node = side
			e.block_wait = 0
		else:
			e.block_wait += 1
			if e.block_wait < 4 + (e.id % 4):
				return
			e.block_wait = 0
			e.path = []
			e.path_i = 0
			return
	else:
		e.block_wait = 0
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
			_begin_tunnel_to_entity(e, target)
			return
		var here = tile_of_pos(e.x, e.y)
		e.dest_tx = goal.x
		e.dest_ty = goal.y
		if here == goal:
			e.path = []
			e.path_i = 0
			return
		e.path = _path(here, goal, e.owner)
		e.path_i = 0
	_follow_path(e)


func _step_toward(e: SimEntity, tx: int, ty: int) -> bool:
	var dx = tx - e.x
	var dy = ty - e.y
	var dist2 = dx * dx + dy * dy
	var spd = _effective_speed(e)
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
	e.tiles_moved += 1
	return false


func _move_to(e: SimEntity, nx: int, ny: int) -> void:
	if _pos_ok(nx, ny, e.owner):
		e.x = nx
		e.y = ny
		return
	if _pos_ok(nx, e.y, e.owner):
		e.x = nx
		return
	if _pos_ok(e.x, ny, e.owner):
		e.y = ny


func _move_by(e: SimEntity, dx: int, dy: int) -> void:
	_move_to(e, e.x + dx, e.y + dy)


func _pos_ok(px: int, py: int, owner: int = -1) -> bool:
	if px < 0 or py < 0 or px >= map_w * SimConst.FP or py >= map_h * SimConst.FP:
		return false
	return is_walkable_for(px / SimConst.FP, py / SimConst.FP, owner)


func _ensure_regions(owner: int) -> void:
	if _nav_dirty or _walk_owner != owner or _walk.size() != map_w * map_h:
		_rebuild_walk(owner)


func region_at(tx: int, ty: int, owner: int = -1) -> int:
	if not _inside_tile(Vector2i(tx, ty)):
		return 0
	_ensure_regions(owner)
	return int(_region[ty * map_w + tx])


func _path(start: Vector2i, goal: Vector2i, owner: int = -1) -> Array:
	path_queries += 1
	_ensure_regions(owner)
	# Same landmass check as a failed A*, without flooding the map. A unit
	# standing on a blocked tile still searches, because A* can step off it.
	if start != goal and _inside_tile(start) and _inside_tile(goal):
		var si = start.y * map_w + start.x
		var gi = goal.y * map_w + goal.x
		if int(_walk[si]) == 0 and int(_walk[gi]) == 0 and int(_region[si]) != int(_region[gi]):
			path_skips += 1
			return []
	path_searches += 1
	return pathfinder.find(_walk, map_w, map_h, start, goal)


func _inside_tile(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < map_w and p.y < map_h


func _smooth_path(path: Array, owner: int) -> Array:
	var out: Array = [path[0]]
	var anchor = 0
	var i = 1
	while i < path.size() - 1:
		if _line_clear(path[anchor], path[i + 1], owner):
			i += 1
		else:
			out.append(path[i])
			anchor = i
			i += 1
	out.append(path[path.size() - 1])
	return out


func _line_clear(a: Vector2i, b: Vector2i, owner: int) -> bool:
	var x0 = a.x
	var y0 = a.y
	var dx = absi(b.x - a.x)
	var dy = absi(b.y - a.y)
	var sx = 1 if b.x >= a.x else -1
	var sy = 1 if b.y >= a.y else -1
	var err = dx - dy
	var guard = 0
	while guard < dx + dy + 2:
		if x0 == b.x and y0 == b.y:
			return true
		var e2 = err * 2
		var step_x = e2 > -dy
		var step_y = e2 < dx
		if step_x and step_y:
			if not is_walkable_for(x0 + sx, y0, owner) or not is_walkable_for(x0, y0 + sy, owner):
				return false
		if step_x:
			err -= dy
			x0 += sx
		if step_y:
			err += dx
			y0 += sy
		if not is_walkable_for(x0, y0, owner):
			return false
		guard += 1
	return false


func _standing_ok(e: SimEntity) -> bool:
	return _pos_ok(e.x, e.y, e.owner)


func _snap_unit(e: SimEntity) -> void:
	var t = tile_of_pos(e.x, e.y)
	var spot = _nearest_walkable_wide(t.x, t.y, e.owner)
	e.x = spot.x * SimConst.FP + SimConst.FP / 2
	e.y = spot.y * SimConst.FP + SimConst.FP / 2
	e.path = []
	e.path_i = 0


func _clamp_units() -> void:
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.UNIT or e.in_tunnel:
			continue
		if _standing_ok(e):
			continue
		_snap_unit(e)
		e.stuck_for = 0


func _release_stuck(e: SimEntity) -> void:
	if not _standing_ok(e):
		_snap_unit(e)
	var goal = _nearest_walkable(e.dest_tx, e.dest_ty)
	e.form_lanes = 0
	e.form_index = -1
	e.dest_tx = goal.x
	e.dest_ty = goal.y
	e.stuck_for = 0
	e.repath_tries = 0
	e.block_wait = 0
	e.best_dist = 1 << 20
	var here = tile_of_pos(e.x, e.y)
	e.path = _path(here, goal, e.owner)
	e.path_i = 0


func _nearest_walkable_wide(tx: int, ty: int, owner: int) -> Vector2i:
	tx = clampi(tx, 0, map_w - 1)
	ty = clampi(ty, 0, map_h - 1)
	if is_walkable_for(tx, ty, owner):
		return Vector2i(tx, ty)
	for r in range(1, 28):
		var best = Vector2i(-1, -1)
		var found = false
		for y in range(ty - r, ty + r + 1):
			for x in range(tx - r, tx + r + 1):
				if absi(x - tx) != r and absi(y - ty) != r:
					continue
				if not is_walkable_for(x, y, owner):
					continue
				if not found or y < best.y or (y == best.y and x < best.x):
					best = Vector2i(x, y)
					found = true
		if found:
			return best
	return Vector2i(clampi(tx, 0, map_w - 1), clampi(ty, 0, map_h - 1))


func _rebuild_walk(owner: int = -1) -> void:
	var n = map_w * map_h
	if _walk.size() != n:
		_walk.resize(n)
	for i in n:
		var x = i % map_w
		var y = i / map_w
		_walk[i] = 0 if is_walkable_for(x, y, owner) else 1
	_nav_dirty = false
	_walk_owner = owner
	_rebuild_regions()


## Label 8-connected walkable tiles. Diagonals match A*: both cardinals must be open.
func _rebuild_regions() -> void:
	var n = map_w * map_h
	if _region.size() != n:
		_region.resize(n)
	_region.fill(0)
	var next_id = 1
	var queue: Array = []
	var dirs = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	for start_i in n:
		if int(_walk[start_i]) != 0 or int(_region[start_i]) != 0:
			continue
		_region[start_i] = next_id
		queue.clear()
		queue.append(start_i)
		var head = 0
		while head < queue.size():
			var i: int = int(queue[head])
			head += 1
			var x = i % map_w
			var y = i / map_w
			for d in dirs:
				var step: Vector2i = d
				var nx = x + step.x
				var ny = y + step.y
				if nx < 0 or ny < 0 or nx >= map_w or ny >= map_h:
					continue
				var ni = ny * map_w + nx
				if int(_walk[ni]) != 0 or int(_region[ni]) != 0:
					continue
				if step.x != 0 and step.y != 0:
					if int(_walk[y * map_w + nx]) != 0 or int(_walk[ny * map_w + x]) != 0:
						continue
				_region[ni] = next_id
				queue.append(ni)
		next_id += 1


func _travel_facing(units: Array, origin: Vector2i) -> Vector2i:
	var sx = 0
	var sy = 0
	for e in units:
		var t = tile_of_pos(e.x, e.y)
		sx += t.x
		sy += t.y
	var cx = sx / units.size()
	var cy = sy / units.size()
	var fx = 0
	var fy = 0
	if origin.x > cx:
		fx = 1
	elif origin.x < cx:
		fx = -1
	if origin.y > cy:
		fy = 1
	elif origin.y < cy:
		fy = -1
	return Vector2i(fx, fy)


func _formation_slots(origin: Vector2i, n: int, facing: Vector2i, owner: int) -> Array:
	var reach = _reachable_from(origin, owner, maxi(n * 16, 64))
	var desired: Array = []
	if facing == Vector2i.ZERO or n == 1:
		desired = _spiral_points(origin, n)
	else:
		desired = _line_points(origin, n, facing)
	var used = {}
	var tiles: Array = []
	for want in desired:
		var tile = _nearest_reached(want, reach, used)
		if tile.x < 0:
			break
		used[tile.y * map_w + tile.x] = true
		tiles.append(tile)
	if tiles.size() < n:
		var keys = reach.keys()
		keys.sort()
		for key in keys:
			if used.has(key):
				continue
			var x = int(key) % map_w
			var y = int(key) / map_w
			used[key] = true
			tiles.append(Vector2i(x, y))
			if tiles.size() >= n:
				break
	return tiles


func _reachable_from(origin: Vector2i, owner: int, limit: int) -> Dictionary:
	var out = {}
	if not is_walkable_for(origin.x, origin.y, owner):
		return out
	var queue: Array = [origin]
	var head = 0
	out[origin.y * map_w + origin.x] = true
	var dirs = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	while head < queue.size() and out.size() < limit:
		var cur: Vector2i = queue[head]
		head += 1
		for d in dirs:
			var nx = cur.x + d.x
			var ny = cur.y + d.y
			if not is_walkable_for(nx, ny, owner):
				continue
			if d.x != 0 and d.y != 0:
				if not is_walkable_for(cur.x + d.x, cur.y, owner) or not is_walkable_for(cur.x, cur.y + d.y, owner):
					continue
			var key = ny * map_w + nx
			if out.has(key):
				continue
			out[key] = true
			queue.append(Vector2i(nx, ny))
			if out.size() >= limit:
				break
	return out


func _spiral_points(origin: Vector2i, n: int) -> Array:
	var out: Array = []
	var ring = 0
	while out.size() < n and ring < 24:
		if ring == 0:
			out.append(origin)
		else:
			for y in range(origin.y - ring, origin.y + ring + 1):
				for x in range(origin.x - ring, origin.x + ring + 1):
					if absi(x - origin.x) != ring and absi(y - origin.y) != ring:
						continue
					out.append(Vector2i(x, y))
					if out.size() >= n:
						return out
		ring += 1
	return out


func _line_points(origin: Vector2i, n: int, facing: Vector2i) -> Array:
	var frontage = mini(n, maxi(1, MathU.isqrt(n)))
	if n >= 3 and frontage < 3:
		frontage = mini(3, n)
	var fx = facing.x
	var fy = facing.y
	var px = -fy
	var py = fx
	var out: Array = []
	for i in n:
		var col = (i % frontage) - frontage / 2
		var row = i / frontage
		out.append(Vector2i(origin.x + px * col - fx * row, origin.y + py * col - fy * row))
	return out


func _nearest_reached(want: Vector2i, reach: Dictionary, used: Dictionary) -> Vector2i:
	for r in range(0, 12):
		var best = Vector2i(-1, -1)
		var found = false
		for y in range(want.y - r, want.y + r + 1):
			for x in range(want.x - r, want.x + r + 1):
				if r > 0 and absi(x - want.x) != r and absi(y - want.y) != r:
					continue
				if x < 0 or y < 0 or x >= map_w or y >= map_h:
					continue
				var key = y * map_w + x
				if not reach.has(key) or used.has(key):
					continue
				if not found or y < best.y or (y == best.y and x < best.x):
					best = Vector2i(x, y)
					found = true
		if found:
			return best
	return Vector2i(-1, -1)


func _assign_nearest(units: Array, tiles: Array) -> Array:
	var uleft: Array = units.duplicate()
	var tleft: Array = tiles.duplicate()
	var out: Array = []
	while uleft.size() > 0 and tleft.size() > 0:
		var be: SimEntity = uleft[0]
		var bt: Vector2i = tleft[0]
		var bd = 1 << 30
		for e in uleft:
			var here = tile_of_pos(e.x, e.y)
			for t in tleft:
				var d = MathU.octile(here.x, here.y, t.x, t.y)
				var better = d < bd
				if d == bd and e.id < be.id:
					better = true
				if d == bd and e.id == be.id and (t.y < bt.y or (t.y == bt.y and t.x < bt.x)):
					better = true
				if better:
					bd = d
					be = e
					bt = t
		out.append([be.id, bt.x, bt.y])
		uleft.erase(be)
		tleft.erase(bt)
	return out


func _formation_goal(index: int, tx: int, ty: int) -> Vector2i:
	var seen = 0
	for ring in range(0, 14):
		var cells: Array = []
		if ring == 0:
			cells.append(Vector2i(tx, ty))
		else:
			for y in range(ty - ring, ty + ring + 1):
				for x in range(tx - ring, tx + ring + 1):
					if absi(x - tx) != ring and absi(y - ty) != ring:
						continue
					cells.append(Vector2i(x, y))
		cells.sort_custom(func(a, b):
			if a.y != b.y:
				return a.y < b.y
			return a.x < b.x
		)
		for c in cells:
			if not is_walkable(c.x, c.y):
				continue
			if seen == index:
				return c
			seen += 1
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
		if not _path(here, t, e.owner).is_empty():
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


func _unit_tile_keys() -> Dictionary:
	var taken = {}
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.UNIT or e.in_tunnel:
			continue
		taken[(e.y / SimConst.FP) * map_w + (e.x / SimConst.FP)] = true
	for e in _incoming:
		taken[(e.y / SimConst.FP) * map_w + (e.x / SimConst.FP)] = true
	return taken


func _sorted_slots(tx: int, ty: int, fw: int, fh: int) -> Array:
	var slots: Array = []
	var cx = tx + fw / 2
	var cy = ty + fh / 2
	var taken = _unit_tile_keys()
	for ring in range(1, 9):
		var ring_slots: Array = []
		for y in range(ty - ring, ty + fh + ring):
			for x in range(tx - ring, tx + fw + ring):
				if _foot_chebyshev(x, y, tx, ty, fw, fh) != ring:
					continue
				if not _tile_inside(x, y) or not is_walkable(x, y):
					continue
				if taken.has(y * map_w + x):
					continue
				ring_slots.append(Vector2i(x, y))
		ring_slots.sort_custom(func(a, b):
			var da = MathU.octile(a.x, a.y, cx, cy)
			var db = MathU.octile(b.x, b.y, cx, cy)
			if da != db:
				return da < db
			if a.y != b.y:
				return a.y < b.y
			return a.x < b.x
		)
		slots.append_array(ring_slots)
	return slots


func _foot_chebyshev(x: int, y: int, tx: int, ty: int, fw: int, fh: int) -> int:
	var dx = 0
	var dy = 0
	if x < tx:
		dx = tx - x
	elif x >= tx + fw:
		dx = x - (tx + fw - 1)
	if y < ty:
		dy = ty - y
	elif y >= ty + fh:
		dy = y - (ty + fh - 1)
	return maxi(dx, dy)


func _nearest_dropoff(player: int, x: int, y: int, cargo_type: int = 0):
	var best = null
	var best_d = 1 << 62
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.BUILDING or e.owner != player:
			continue
		if not e.complete:
			continue
		if cargo_type != 0 and not _accepts_cargo(e, cargo_type):
			continue
		if cargo_type == 0 and not e.dropoff and not e.drop_gold and not e.drop_timber and not e.drop_stone:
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
		if o.kind == SimEntity.Kind.UNIT and o.in_tunnel:
			continue
		var d = _range_dist2(e, o)
		if o.ability == "stealth" and d > 4 * 1024 * 1024:
			continue
		if d > reach * reach:
			continue
		if best == null or d < best_d or (d == best_d and o.id < best.id):
			best = o
			best_d = d
	return best


func _in_range(att: SimEntity, tgt: SimEntity) -> bool:
	return _range_ok(att, tgt)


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
		var bonus = 0
		if e.owner >= 0 and e.owner < players.size():
			var fac = lib.faction(players[e.owner].faction)
			if fac != null:
				bonus = fac.stone_bonus
		return e.carry_stone * (100 + bonus) / 100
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
		if not e.alive or e.kind != SimEntity.Kind.UNIT or e.in_tunnel:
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
	h = StateHash.mix(h, 1 if e.resume_move else 0)
	h = StateHash.mix(h, e.dest_tx)
	h = StateHash.mix(h, e.dest_ty)
	h = StateHash.mix(h, e.cargo_type)
	h = StateHash.mix(h, e.cargo)
	h = StateHash.mix(h, e.gather_timer)
	h = StateHash.mix(h, e.attack_cd)
	h = StateHash.mix(h, e.resource_left)
	h = StateHash.mix(h, e.progress)
	h = StateHash.mix(h, e.buff_until)
	h = StateHash.text(h, e.buff)
	h = StateHash.text(h, e.upgrade_to)
	h = StateHash.mix(h, e.upgrade_progress)
	h = StateHash.text(h, e.research_id)
	h = StateHash.mix(h, e.research_progress)
	h = StateHash.mix(h, 1 if e.gate_open else 0)
	h = StateHash.mix(h, e.proj_life)
	h = StateHash.mix(h, e.tiles_moved)
	h = StateHash.mix(h, e.arrive_r)
	h = StateHash.mix(h, e.repath_tries)
	h = StateHash.mix(h, e.block_wait)
	h = StateHash.mix(h, e.stuck_for)
	h = StateHash.mix(h, e.form_index)
	h = StateHash.mix(h, e.form_lanes)
	h = StateHash.mix(h, e.depart_tick)
	h = StateHash.mix(h, 1 if e.complete else 0)
	if e.uprooted:
		h = StateHash.mix(h, 1)
		h = StateHash.mix(h, e.walk_acc)
		h = StateHash.mix(h, e.tile_x)
		h = StateHash.mix(h, e.tile_y)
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
	# Empty tunnel fields stay out of the mix so the locked skirmish hashes
	# do not move. Any unit in a mouth, or walking into one, is hashed.
	if e.in_tunnel or e.tunnel_home_id != 0 or e.tunnel_dest_id != 0 or e.tunnel_enter_id != 0 or e.tunnel_arrive_tick != 0:
		h = StateHash.mix(h, 1 if e.in_tunnel else 0)
		h = StateHash.mix(h, e.tunnel_home_id)
		h = StateHash.mix(h, e.tunnel_dest_id)
		h = StateHash.mix(h, e.tunnel_enter_id)
		h = StateHash.mix(h, e.tunnel_arrive_tick)
	if e.tunnel_resume_order != 0 or e.tunnel_resume_tx >= 0 or e.tunnel_resume_ty >= 0 or e.tunnel_resume_target != 0:
		h = StateHash.mix(h, e.tunnel_resume_order)
		h = StateHash.mix(h, e.tunnel_resume_tx)
		h = StateHash.mix(h, e.tunnel_resume_ty)
		h = StateHash.mix(h, e.tunnel_resume_target)
	return h


func set_ai_player(pid: int, enabled: bool) -> void:
	if pid >= 0 and pid < players.size():
		players[pid].is_ai = enabled
		note_replay_setup()


func set_ai_profile(profile: String) -> void:
	ai_profile = profile


func supply_cap_of(player: int) -> int:
	if player < 0 or player >= players.size():
		return 0
	return players[player].supply_cap


func player_tier(player: int) -> int:
	if player < 0 or player >= players.size():
		return 1
	return players[player].tier


func _tier_of(pid: int) -> int:
	if count_buildings_role(pid, "citadel") > 0:
		return 3
	if count_buildings_role(pid, "keep") > 0:
		return 2
	return 1


func _hall_count(pid: int) -> int:
	return count_buildings_role(pid, "town_hall") + count_buildings_role(pid, "keep") + count_buildings_role(pid, "citadel")


func _requirements_met(pid: int, data) -> bool:
	for req in data.requires:
		if not _has_role(pid, str(req)):
			return false
	if data.requires_any.size() > 0:
		var any = false
		for req2 in data.requires_any:
			if _has_role(pid, str(req2)):
				any = true
		if not any:
			return false
	if str(data.tech_req) != "":
		var parts = str(data.tech_req).split("=")
		if parts.size() == 2 and lib.tech_level(players[pid].techs, parts[0]) < int(parts[1]):
			return false
	if data.tier > player_tier(pid) and data.role != "town_hall" and data.upgrade_of == "":
		return false
	return true


func requirement_text(pid: int, data) -> String:
	var missing: Array = []
	for req in data.requires:
		if not _has_role(pid, str(req)):
			missing.append(str(req).replace("_", " "))
	if data.requires_any.size() > 0:
		var any = false
		for req2 in data.requires_any:
			if _has_role(pid, str(req2)):
				any = true
		if not any:
			var opts: Array = []
			for req3 in data.requires_any:
				opts.append(str(req3).replace("_", " "))
			var packed_opts = PackedStringArray()
			for item in opts:
				packed_opts.append(str(item))
			missing.append(" or ".join(packed_opts))
	if str(data.tech_req) != "":
		var parts = str(data.tech_req).split("=")
		if parts.size() == 2 and lib.tech_level(players[pid].techs, parts[0]) < int(parts[1]):
			missing.append(parts[0].replace("_", " ") + " " + parts[1])
	if data.tier > player_tier(pid) and data.role != "town_hall" and data.upgrade_of == "":
		missing.append("tier %d" % data.tier)
	if missing.is_empty():
		return ""
	var packed = PackedStringArray()
	for item in missing:
		packed.append(str(item))
	return "Requires " + ", ".join(packed)


func _reject(player: int, text: String) -> void:
	reject_note = text
	reject_player = player
	reject_tick = tick


## Requirements and resources only. Placement is checked separately so a bad
## tile does not cancel the whole build order.
func build_gate(player: int, building_id: String) -> String:
	var data = lib.building(building_id)
	if data == null:
		return "Cannot build that."
	var missing_role = _first_missing_role(player, data)
	if missing_role != "":
		var missing_name = _first_missing_name(player, data)
		return "Needs %s — %s" % [missing_name, _how_to_get(player, missing_role)]
	if data.buildable and data.upgrade_of == "" and data.role == "town_hall" and _hall_count(player) > 0:
		return "You already have a hall."
	return resource_gap(player, data.gold, data.timber, data.stone)


func resource_gap(player: int, gold: int, timber: int, stone: int) -> String:
	if player < 0 or player >= players.size():
		return "Not enough resources."
	var p = players[player]
	var parts: PackedStringArray = PackedStringArray()
	if p.gold < gold:
		parts.append("Need %d more gold" % (gold - p.gold))
	var timber_cost = timber_price(player, timber)
	if p.timber < timber_cost:
		parts.append("Need %d more lumber" % (timber_cost - p.timber))
	if p.stone < stone:
		parts.append("Need %d more stone" % (stone - p.stone))
	return ", ".join(parts)


func short_block(player: int, data) -> String:
	var missing = _first_missing_name(player, data)
	if missing != "":
		return "Needs " + missing
	var gap = resource_gap(player, data.gold, data.timber, data.stone)
	if gap == "":
		return ""
	if gap.find(",") >= 0:
		return gap.split(",")[0]
	return gap


func requirement_card(player: int, data) -> String:
	var lines: PackedStringArray = PackedStringArray()
	lines.append(data.display_name)
	var cost = "%d gold" % data.gold
	if data.timber > 0:
		cost += ", %d lumber" % timber_price(player, data.timber)
	if data.stone > 0:
		cost += ", %d stone" % data.stone
	lines.append("Cost: " + cost)
	var gap = resource_gap(player, data.gold, data.timber, data.stone)
	if gap != "":
		lines.append(gap)
	lines.append("Requires:")
	for row in _req_rows(player, data, 0):
		lines.append(row)
	var unlocks = _unlock_text(player, data)
	if unlocks != "":
		lines.append("Unlocks: " + unlocks)
	return "\n".join(lines)


## One line for the HUD row. Missing steps come first, then the building itself.
func requirement_line(player: int, data) -> String:
	var steps: PackedStringArray = PackedStringArray()
	for req in data.requires:
		if not _has_role(player, str(req)):
			steps.append(_need_phrase(player, str(req)))
	if data.requires_any.size() > 0:
		var any_met = false
		var opts: PackedStringArray = PackedStringArray()
		for req2 in data.requires_any:
			if _has_role(player, str(req2)):
				any_met = true
			var b2 = _role_building(player, str(req2))
			opts.append(b2.display_name if b2 != null else str(req2).replace("_", " "))
		if not any_met:
			steps.append("one of %s (build with a worker)" % ", ".join(opts))
	if data.tier > player_tier(player) and data.role != "town_hall" and data.upgrade_of == "":
		steps.append("hall tier %d (select Town Hall > Upgrade)" % data.tier)
	var gap = resource_gap(player, data.gold, data.timber, data.stone)
	if steps.is_empty():
		var cost = "%d gold" % data.gold
		if data.timber > 0:
			cost += ", %d lumber" % timber_price(player, data.timber)
		if data.stone > 0:
			cost += ", %d stone" % data.stone
		var line = "%s: %s" % [data.display_name, cost]
		var unlocks = _unlock_text(player, data)
		if unlocks != "":
			line += ". Unlocks: " + unlocks
		if gap != "":
			line += ". " + gap
		return line
	var chain = "%s needs: %s > then %s" % [data.display_name, " > ".join(steps), data.display_name]
	if gap != "":
		chain += ". " + gap
	return chain


func _need_phrase(player: int, role: String) -> String:
	var data = _role_building(player, role)
	var name = data.display_name if data != null else role.replace("_", " ")
	var how = "build with a worker"
	if data != null and data.upgrade_of != "":
		var from = _role_building(player, data.upgrade_of)
		var from_name = from.display_name if from != null else data.upgrade_of.replace("_", " ")
		how = "select %s > Upgrade" % from_name
	var nested: PackedStringArray = PackedStringArray()
	if data != null:
		for req in data.requires:
			if not _has_role(player, str(req)):
				var child = _role_building(player, str(req))
				nested.append(child.display_name if child != null else str(req).replace("_", " "))
	var phrase = "%s (%s" % [name, how]
	if not nested.is_empty():
		phrase += "; %s needs %s" % [name, ", ".join(nested)]
	return phrase + ")"


func train_line(building_id: int, unit_id: String) -> String:
	var u = lib.unit(unit_id)
	if u == null:
		return "Unknown unit."
	var b = entity_by_id(building_id)
	var owner = b.owner if b != null else 0
	var reason = train_block_reason(building_id, unit_id)
	var cost = "%d gold" % gold_price(owner, unit_id)
	if u.timber > 0:
		cost += ", %d lumber" % timber_price(owner, u.timber)
	if reason == "":
		return "Train %s: %s" % [u.display_name, cost]
	if reason == "Need more farms.":
		return "Train %s needs: food (build a Farm). %s" % [u.display_name, cost]
	if u.tier > player_tier(owner):
		return "Train %s needs: hall tier %d (select Town Hall > Upgrade). %s" % [u.display_name, u.tier, cost]
	return "Train %s: %s. %s" % [u.display_name, reason, cost]


func train_card(building_id: int, unit_id: String) -> String:
	var u = lib.unit(unit_id)
	if u == null:
		return "Unknown unit."
	var b = entity_by_id(building_id)
	var owner = b.owner if b != null else 0
	var lines: PackedStringArray = PackedStringArray()
	lines.append("Train " + u.display_name)
	var cost = "%d gold" % gold_price(owner, unit_id)
	if u.timber > 0:
		cost += ", %d lumber" % timber_price(owner, u.timber)
	if u.stone > 0:
		cost += ", %d stone" % u.stone
	lines.append("Cost: " + cost)
	lines.append("Food: %d (you have %d/%d)" % [u.supply, supply_of(owner), supply_cap_of(owner)])
	if u.tier > player_tier(owner):
		lines.append("[ ] Hall tier %d — upgrade your Town Hall (select it, then Upgrade to Keep)" % u.tier)
	else:
		lines.append("[x] Hall tier %d" % u.tier)
	var reason = train_block_reason(building_id, unit_id)
	if reason == "Need more farms.":
		var short = supply_cap_of(owner) - supply_of(owner)
		lines.append("[ ] Food — need %d more, build a Farm" % maxi(1, u.supply - short))
	elif reason != "" and reason != "Not enough resources.":
		lines.append(reason)
	elif reason == "":
		lines.append("[x] Ready to train")
	return "\n".join(lines)


func _role_building(pid: int, role: String):
	if pid < 0 or pid >= players.size():
		return null
	var fac = lib.faction(players[pid].faction)
	if fac == null:
		return null
	var bid = str(fac.buildings_by_role.get(role, ""))
	if bid == "":
		return null
	return lib.building(bid)


func _how_to_get(pid: int, role: String) -> String:
	var data = _role_building(pid, role)
	if data == null:
		return "build one with a worker"
	if data.upgrade_of != "":
		var from = _role_building(pid, data.upgrade_of)
		var from_name = from.display_name if from != null else data.upgrade_of.replace("_", " ")
		return "select your %s, then Upgrade to %s" % [from_name, data.display_name]
	return "build a %s with a worker" % data.display_name


func _first_missing_role(player: int, data) -> String:
	for req in data.requires:
		if not _has_role(player, str(req)):
			return str(req)
	if data.requires_any.size() > 0:
		for req2 in data.requires_any:
			if _has_role(player, str(req2)):
				return ""
		return str(data.requires_any[0])
	if data.tier > player_tier(player) and data.role != "town_hall" and data.upgrade_of == "":
		return "town_hall"
	return ""


func _first_missing_name(player: int, data) -> String:
	var role = _first_missing_role(player, data)
	if role == "":
		return ""
	if role == "town_hall" and data.tier > player_tier(player):
		return "a higher hall"
	var b = _role_building(player, role)
	return b.display_name if b != null else role.replace("_", " ")


func _req_rows(player: int, data, depth: int) -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	var pad = ""
	for _i in depth:
		pad += "    "
	for req in data.requires:
		var role = str(req)
		var met = _has_role(player, role)
		var b = _role_building(player, role)
		var name = b.display_name if b != null else role.replace("_", " ")
		var mark = "[x]" if met else "[ ]"
		var line = "%s%s %s" % [pad, mark, name]
		if not met:
			line += " — " + _how_to_get(player, role)
		lines.append(line)
		if not met and b != null and depth < 2:
			for sub in _req_rows(player, b, depth + 1):
				lines.append(sub)
	if data.requires_any.size() > 0:
		var any_met = false
		var names: PackedStringArray = PackedStringArray()
		for req2 in data.requires_any:
			if _has_role(player, str(req2)):
				any_met = true
			var b2 = _role_building(player, str(req2))
			names.append(b2.display_name if b2 != null else str(req2).replace("_", " "))
		var mark2 = "[x]" if any_met else "[ ]"
		var line2 = "%s%s one of: %s" % [pad, mark2, ", ".join(names)]
		if not any_met:
			line2 += " — build one with a worker"
		lines.append(line2)
	if str(data.tech_req) != "":
		var parts = str(data.tech_req).split("=")
		if parts.size() == 2:
			var met_tech = lib.tech_level(players[player].techs, parts[0]) >= int(parts[1])
			var mark3 = "[x]" if met_tech else "[ ]"
			lines.append("%s%s %s %s" % [pad, mark3, parts[0].replace("_", " "), parts[1]])
	if data.tier > 1 and data.upgrade_of == "" and data.role != "town_hall":
		var met_tier = player_tier(player) >= data.tier
		var mark4 = "[x]" if met_tier else "[ ]"
		var line4 = "%s%s Hall tier %d" % [pad, mark4, data.tier]
		if not met_tier:
			line4 += " — select your Town Hall, then Upgrade to Keep"
		lines.append(line4)
	return lines


func _unlock_text(player: int, data) -> String:
	var names: PackedStringArray = PackedStringArray()
	var fac = lib.faction(players[player].faction) if player >= 0 and player < players.size() else null
	if fac != null:
		for role in fac.buildings_by_role.keys():
			var other = lib.building(str(fac.buildings_by_role[role]))
			if other == null or other.id == data.id:
				continue
			var wants = false
			for req in other.requires:
				if str(req) == data.role:
					wants = true
			for req2 in other.requires_any:
				if str(req2) == data.role:
					wants = true
			if wants:
				names.append(other.display_name)
	for unit_id in data.trains:
		var u = lib.unit(str(unit_id))
		if u != null:
			names.append(u.display_name)
	return ", ".join(names)


func _has_role(pid: int, role: String) -> bool:
	if role == "town_hall":
		return _hall_count(pid) > 0
	if role == "keep":
		return count_buildings_role(pid, "keep") + count_buildings_role(pid, "citadel") > 0
	return count_buildings_role(pid, role) > 0


func _init_fog() -> void:
	for p in players:
		p.fog = PackedByteArray()
		p.fog.resize(map_w * map_h)
		p.fog.fill(0)
	_update_fog()


func _update_fog() -> void:
	var n = map_w * map_h
	for p in players:
		if p.fog.size() != n:
			p.fog = PackedByteArray()
			p.fog.resize(n)
			p.fog.fill(0)
		if p.omniscient:
			p.fog.fill(2)
			continue
		for i in n:
			if int(p.fog[i]) == 2:
				p.fog[i] = 1
		for e in entities:
			if not e.alive or e.owner != p.id:
				continue
			if e.kind != SimEntity.Kind.UNIT and e.kind != SimEntity.Kind.BUILDING:
				continue
			if e.kind == SimEntity.Kind.UNIT and e.in_tunnel:
				continue
			if e.kind == SimEntity.Kind.BUILDING and not e.complete:
				continue
			_reveal(p.fog, e.x, e.y, e.sight)


func _reveal(fog: PackedByteArray, x: int, y: int, radius: int) -> void:
	if radius < 1:
		radius = 1
	var cx = x / SimConst.FP
	var cy = y / SimConst.FP
	var r2 = radius * radius
	for ty in range(cy - radius, cy + radius + 1):
		for tx in range(cx - radius, cx + radius + 1):
			if tx < 0 or ty < 0 or tx >= map_w or ty >= map_h:
				continue
			var dx = tx - cx
			var dy = ty - cy
			if dx * dx + dy * dy <= r2:
				fog[ty * map_w + tx] = 2


func fog_at(player: int, tx: int, ty: int) -> int:
	if player < 0 or player >= players.size():
		return 2
	if tx < 0 or ty < 0 or tx >= map_w or ty >= map_h:
		return 0
	return int(players[player].fog[ty * map_w + tx])


func _begin_claims() -> void:
	var n = map_w * map_h
	if _claim.size() != n:
		_claim.resize(n)
	_claim.fill(0)
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.UNIT or e.in_tunnel:
			continue
		var t = tile_of_pos(e.x, e.y)
		if t.x < 0 or t.y < 0 or t.x >= map_w or t.y >= map_h:
			continue
		var i = t.y * map_w + t.x
		if int(_claim[i]) == 0:
			_claim[i] = e.id


func _claim_next(e: SimEntity, node: Vector2i) -> bool:
	if node.x < 0 or node.y < 0 or node.x >= map_w or node.y >= map_h:
		return false
	var here = tile_of_pos(e.x, e.y)
	if here == node:
		return true
	if e.role == "worker":
		return true
	var i = node.y * map_w + node.x
	var holder = int(_claim[i])
	if holder != 0 and holder != e.id:
		var other = entity_by_id(holder)
		if other != null and other.role == "worker":
			_shove_worker(other, e)
			_claim[i] = e.id
			return true
		if other != null and other.kind == SimEntity.Kind.UNIT and tick >= other.depart_tick and (other.order == SimEntity.Order.MOVE or other.order == SimEntity.Order.ATTACK_MOVE or other.order == SimEntity.Order.ATTACK):
			_claim[i] = e.id
			return true
		if other != null and other.owner == e.owner and other.kind == SimEntity.Kind.UNIT and other.order == SimEntity.Order.IDLE:
			_claim[i] = e.id
			return true
		return false
	_claim[i] = e.id
	return true


func _accepts_cargo(b: SimEntity, cargo_type: int) -> bool:
	if cargo_type == SimConst.RES_GOLD:
		return b.drop_gold
	if cargo_type == SimConst.RES_TIMBER:
		return b.drop_timber
	if cargo_type == SimConst.RES_STONE:
		return b.drop_stone
	return b.dropoff


func _effective_speed(e: SimEntity) -> int:
	var s = e.speed
	if e.buff == "shield_wall" and tick < e.buff_until:
		s = s * 70 / 100
	if e.buff == "slow" and tick < e.buff_until:
		s = s * 70 / 100
	if e.owner >= 0 and e.owner < players.size() and tick < players[e.owner].warcry_until:
		s = s * 5 / 4
	if s < 1:
		s = 1
	return s


func _range_ok(att: SimEntity, tgt: SimEntity) -> bool:
	var d2 = _range_dist2(att, tgt)
	if att.min_range > 0:
		var mn = att.min_range * SimConst.FP
		if d2 < mn * mn:
			return false
	var reach = _attack_reach(att)
	return d2 <= reach * reach


func _attack_reach(att: SimEntity) -> int:
	var reach = att.attack_range
	if att.ability == "fire_arrows" and _owner_tier(att) >= 3:
		reach += 1024
	return reach


func _owner_tier(e: SimEntity) -> int:
	if e.owner < 0 or e.owner >= players.size():
		return 1
	return players[e.owner].tier


func _strike_cooldown(e: SimEntity) -> int:
	var cd = e.attack_cooldown
	if _near_drummer(e):
		cd = maxi(1, cd * 10 / 11)
	return cd


func _near_drummer(e: SimEntity) -> bool:
	for o in entities:
		if not o.alive or o.owner != e.owner or o.ability != "drums":
			continue
		var dx = o.x - e.x
		var dy = o.y - e.y
		if dx * dx + dy * dy <= 3 * 1024 * 3 * 1024:
			return true
	return false


func _outgoing_damage(att: SimEntity, tgt: SimEntity) -> int:
	var base = att.damage
	if att.owner >= 0 and att.owner < players.size():
		base += lib.damage_bonus(players[att.owner].techs, att.role, att.attack_type)
		if tick < players[att.owner].warcry_until:
			base = base * 5 / 4
	if att.buff == "berserk" and tick < att.buff_until:
		base = base * 3 / 2
	if att.buff == "militia" and tick < att.buff_until:
		base = 10
	if att.ability == "lance_charge" and att.tiles_moved >= 4:
		base = base * 2
	if att.ability == "momentum" and att.tiles_moved >= 50:
		base = base * 5 / 4
	if att.ability == "fire_arrows" and _owner_tier(att) >= 2:
		base += 3
	if att.buff == "bloodlust" and tick < att.buff_until:
		base = base * 5 / 4
	if att.ability == "brace" and tgt.role == "cavalry":
		base = base * 2
	if att.ability == "fight_back" and att.was_hit:
		base += 3
	var armor = tgt.armor
	if tgt.owner >= 0 and tgt.owner < players.size():
		armor += lib.armor_bonus(players[tgt.owner].techs, tgt.role)
	armor += _banner_bonus(tgt)
	if tgt.ability == "phalanx":
		armor += _phalanx_bonus(tgt)
	if tgt.ability == "flying" and (att.attack_type == "normal" or att.attack_type == "spear"):
		return 0
	var dmg = lib.compute_damage(maxi(0, base), att.attack_type, tgt.armor_type, maxi(0, armor))
	if tgt.ability == "covered_roof" and att.attack_type == "pierce":
		dmg = dmg / 2
	if tgt.buff == "shield_wall" and tick < tgt.buff_until and att.attack_type == "pierce":
		dmg = dmg / 2
	if tgt.buff == "berserk" and tick < tgt.buff_until:
		dmg = dmg * 130 / 100
	if dmg < 1 and base > 0:
		dmg = 1
	return dmg


func _phalanx_bonus(tgt: SimEntity) -> int:
	for o in entities:
		if not o.alive or o.id == tgt.id or o.owner != tgt.owner or o.role != "infantry":
			continue
		var dx = o.x - tgt.x
		var dy = o.y - tgt.y
		if dx * dx + dy * dy <= 2 * 1024 * 2 * 1024:
			return 1
	return 0


func _banner_bonus(tgt: SimEntity) -> int:
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.UNIT or e.owner != tgt.owner:
			continue
		if e.ability != "banner_aura":
			continue
		var dx = e.x - tgt.x
		var dy = e.y - tgt.y
		if dx * dx + dy * dy <= 3 * 1024 * 3 * 1024:
			return 2
	return 0


func _queue_hit(att: SimEntity, tgt: SimEntity, dmg: int) -> void:
	if not _is_enemy(att.owner, tgt):
		return
	_add_damage(tgt.id, dmg, att.id)
	if tgt.kind == SimEntity.Kind.BUILDING and att.owner >= 0 and lib.has_tech(players[att.owner].techs, "pillage") and att.attack_range <= 2000:
		players[att.owner].gold += 1
	if tgt.ability == "spiked_hide" or (tgt.owner >= 0 and lib.has_tech(players[tgt.owner].techs, "spiked_hide") and tgt.type_id.ends_with("boar_rider")):
		_add_damage(att.id, maxi(1, dmg / 5), tgt.id)
	if att.splash <= 0:
		return
	for o in entities:
		if not o.alive or o.id == tgt.id or o.owner == att.owner or o.owner < 0:
			continue
		if o.kind == SimEntity.Kind.RESOURCE or o.kind == SimEntity.Kind.PROJECTILE:
			continue
		if not _domain_allows(att.target_domain, o.domain):
			continue
		var dx = o.x - tgt.x
		var dy = o.y - tgt.y
		if dx * dx + dy * dy <= att.splash * att.splash:
			_add_damage(o.id, maxi(1, dmg / 2))


func _add_damage(id: int, dmg: int, src_id: int = 0) -> void:
	if dmg <= 0:
		return
	var victim = entity_by_id(id)
	var src = entity_by_id(src_id)
	var sure = src != null and src.role == "arrow_tower"
	if victim != null and victim.ability == "evade" and not sure and (src_id * 13 + id * 7 + tick) % 5 == 0:
		return
	if not _damage.has(id):
		_damage[id] = 0
	_damage[id] = int(_damage[id]) + dmg


func _spawn_projectile(att: SimEntity, tx: int, ty: int, target_id: int) -> void:
	var shot = SimEntity.new()
	shot.id = _alloc_id()
	shot.kind = SimEntity.Kind.PROJECTILE
	shot.owner = att.owner
	shot.alive = true
	shot.x = att.x
	shot.y = att.y
	shot.prev_x = att.x
	shot.prev_y = att.y
	shot.proj_sx = att.x
	shot.proj_sy = att.y
	shot.proj_x = tx
	shot.proj_y = ty
	shot.target_id = target_id
	shot.damage = _outgoing_damage(att, _shot_target(target_id, tx, ty))
	shot.attack_type = att.attack_type
	shot.splash = att.splash
	shot.line_attack = att.line_attack
	shot.speed = 420
	shot.proj_life = 40
	shot.ability = att.ability
	shot.role = att.role
	shot.target_domain = att.target_domain
	if att.ability == "flaming_rock" and _owner_tier(att) >= 3:
		shot.splash = maxi(shot.splash, 1536)
		shot.damage = shot.damage * 5 / 4
	if att.ability == "bramble_shot":
		shot.splash = maxi(shot.splash, 1536)
	shot.tile_x = att.x / SimConst.FP
	shot.tile_y = att.y / SimConst.FP
	if _in_tick:
		_incoming.append(shot)
		_by_id[shot.id] = shot
	else:
		_register(shot)
	damage_events += 1


func _is_enemy(owner: int, tgt: SimEntity) -> bool:
	return tgt.owner >= 0 and tgt.owner != owner


func _shot_target(target_id: int, tx: int, ty: int) -> SimEntity:
	var tgt = entity_by_id(target_id)
	if tgt != null and tgt.alive:
		return tgt
	var dummy = SimEntity.new()
	dummy.x = tx
	dummy.y = ty
	dummy.armor = 0
	dummy.armor_type = "unarmored"
	dummy.role = "infantry"
	dummy.owner = -1
	return dummy


func _update_projectiles() -> void:
	for e in entities:
		if e.kind != SimEntity.Kind.PROJECTILE or not e.alive:
			continue
		e.proj_life -= 1
		var dest_x = e.proj_x
		var dest_y = e.proj_y
		if e.target_id != 0:
			var tgt = entity_by_id(e.target_id)
			if tgt != null and tgt.alive and _is_enemy(e.owner, tgt):
				dest_x = tgt.x
				dest_y = tgt.y
				e.proj_x = dest_x
				e.proj_y = dest_y
			elif tgt != null and tgt.alive:
				# A shot must not steer into its own town hall or any other friend.
				e.target_id = 0
		var dx = dest_x - e.x
		var dy = dest_y - e.y
		var dist2 = dx * dx + dy * dy
		if e.proj_life <= 0 or dist2 <= e.speed * e.speed:
			_impact(e)
			e.alive = false
			continue
		var dist = MathU.isqrt(dist2)
		if dist < 1:
			_impact(e)
			e.alive = false
			continue
		e.x += e.speed * dx / dist
		e.y += e.speed * dy / dist


func _impact(shot: SimEntity) -> void:
	if shot.line_attack:
		var tiles = _bresenham(shot.tile_x, shot.tile_y, shot.proj_x / SimConst.FP, shot.proj_y / SimConst.FP)
		for t in tiles:
			for o in entities:
				if not o.alive or o.owner == shot.owner or o.owner < 0:
					continue
				if o.kind == SimEntity.Kind.UNIT and o.in_tunnel:
					continue
				if o.kind != SimEntity.Kind.UNIT and o.kind != SimEntity.Kind.BUILDING:
					continue
				if o.kind == SimEntity.Kind.BUILDING:
					if t.x < o.tile_x or t.y < o.tile_y or t.x >= o.tile_x + o.fw or t.y >= o.tile_y + o.fh:
						continue
				elif tile_of_pos(o.x, o.y) != t:
					continue
				var line_dmg = shot.damage
				if shot.ability == "skewer" and o.role == "siege":
					line_dmg = line_dmg * 2
				_add_damage(o.id, line_dmg, shot.id)
		return
	var hit_id = 0
	if shot.target_id != 0:
		var tgt = entity_by_id(shot.target_id)
		if tgt != null and tgt.alive and _is_enemy(shot.owner, tgt) and not (tgt.kind == SimEntity.Kind.UNIT and tgt.in_tunnel):
			hit_id = tgt.id
			var hit_dmg = shot.damage
			if shot.ability == "skewer" and tgt.role == "siege":
				hit_dmg = hit_dmg * 2
			_add_damage(tgt.id, hit_dmg, shot.id)
			if shot.ability == "barbed_bolt" or shot.ability == "bramble_shot":
				tgt.buff = "slow"
				tgt.buff_until = tick + 80
			if shot.ability == "bounce":
				_bounce(shot, tgt.id)
	if shot.splash > 0:
		for o in entities:
			if not o.alive or o.id == hit_id or o.owner == shot.owner or o.owner < 0:
				continue
			if o.kind == SimEntity.Kind.UNIT and o.in_tunnel:
				continue
			if o.kind == SimEntity.Kind.RESOURCE or o.kind == SimEntity.Kind.PROJECTILE:
				continue
			if not _domain_allows(shot.target_domain, o.domain):
				continue
			var dx = o.x - shot.proj_x
			var dy = o.y - shot.proj_y
			if dx * dx + dy * dy <= shot.splash * shot.splash:
				_add_damage(o.id, maxi(1, shot.damage / 2), shot.id)


func _bresenham(x0: int, y0: int, x1: int, y1: int) -> Array:
	var out: Array = []
	var dx = absi(x1 - x0)
	var dy = -absi(y1 - y0)
	var sx = 1 if x0 < x1 else -1
	var sy = 1 if y0 < y1 else -1
	var err = dx + dy
	var guard = 0
	while guard < 80:
		out.append(Vector2i(x0, y0))
		if x0 == x1 and y0 == y1:
			break
		var e2 = 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy
		guard += 1
	return out


func _note_kill(victim: SimEntity) -> void:
	if victim.kind != SimEntity.Kind.UNIT:
		return
	for p in players:
		if p.id == victim.owner or not _faction_fury(p.id):
			continue
		p.fury += 1
		if p.fury >= 8:
			p.fury = 0
			var dur = 600 if lib.has_tech(p.techs, "war_drums") else 400
			p.warcry_until = tick + dur


func _faction_fury(pid: int) -> bool:
	if pid < 0 or pid >= players.size():
		return false
	var f = lib.faction(players[pid].faction)
	return f != null and f.fury


func _tick_buffs() -> void:
	for e in entities:
		if e.kind == SimEntity.Kind.UNIT:
			e.was_hit = false


func _unit_extras(e: SimEntity) -> void:
	if not e.alive:
		return
	if e.ability == "mend" and e.attack_cd == 0:
		var ally = _wounded_ally(e)
		if ally != null:
			ally.hp = mini(ally.hp_max, ally.hp + 8)
			e.attack_cd = e.attack_cooldown
	if e.ability == "hurl_spear" and e.attack_cd == 0:
		var foe = _nearest_enemy(e, 4 * 1024)
		if foe != null and not _in_range(e, foe):
			_spawn_projectile(e, foe.x, foe.y, foe.id)
			e.attack_cd = e.attack_cooldown * 3
	if e.type_id.ends_with("ravager") and e.owner >= 0:
		if lib.has_tech(players[e.owner].techs, "berserker_blood") and e.hp * 2 < e.hp_max and tick % 20 == 0:
			e.hp = mini(e.hp_max, e.hp + 3)
	if e.owner >= 0 and tick % 20 == 0:
		if e.role == "siege" and lib.has_tech(players[e.owner].techs, "royal_engineers") and e.order != SimEntity.Order.ATTACK:
			e.hp = mini(e.hp_max, e.hp + 2)
		if e.type_id.ends_with("knight") and lib.has_tech(players[e.owner].techs, "order_of_the_lantern") and e.hp < e.hp_max:
			e.hp = mini(e.hp_max, e.hp + 4)
	if e.ability == "drums" and tick % 40 == 0:
		var hurt = _wounded_ally(e)
		if hurt != null:
			hurt.hp = mini(hurt.hp_max, hurt.hp + 2)
	if e.ability == "regrowth" and tick % 20 == 0 and _near_tree(e):
		e.hp = mini(e.hp_max, e.hp + 2)
	if e.ability == "hurl_boulder" and e.attack_cd == 0:
		var boulder = _nearest_enemy(e, 5 * 1024)
		if boulder != null and not _in_range(e, boulder):
			_spawn_projectile(e, boulder.x, boulder.y, boulder.id)
			e.attack_cd = e.attack_cooldown * 4
	if e.ability == "hurl_boulder" and e.owner >= 0 and lib.has_tech(players[e.owner].techs, "ogre_warlords") and tick % 160 == 0:
		_war_stomp(e)
	if e.ability == "rejuvenate" and e.attack_cd == 0:
		var patient = _wounded_ally(e)
		if patient != null:
			patient.hp = mini(patient.hp_max, patient.hp + 8)
			e.attack_cd = e.attack_cooldown


func _wounded_ally(e: SimEntity):
	var best = null
	var best_missing = 0
	for o in entities:
		if not o.alive or o.owner != e.owner or o.kind != SimEntity.Kind.UNIT:
			continue
		var missing = o.hp_max - o.hp
		if missing <= 0:
			continue
		var dx = o.x - e.x
		var dy = o.y - e.y
		if dx * dx + dy * dy > e.attack_range * e.attack_range:
			continue
		if best == null or missing > best_missing or (missing == best_missing and o.id < best.id):
			best = o
			best_missing = missing
	return best


func _tower_attack(b: SimEntity) -> void:
	if b.attack_cd > 0:
		b.attack_cd -= 1
		return
	var foe = _tower_target(b)
	if foe == null:
		return
	b.target_id = foe.id
	_spawn_projectile(b, foe.x, foe.y, foe.id)
	b.attack_cd = maxi(1, b.attack_cooldown)


func _tower_target(b: SimEntity):
	var best = null
	var best_pri = 99
	var best_d = 1 << 62
	for o in entities:
		if not o.alive or o.id == b.id or o.owner < 0 or o.owner == b.owner:
			continue
		if o.kind == SimEntity.Kind.RESOURCE or o.kind == SimEntity.Kind.PROJECTILE:
			continue
		if not _domain_allows(b.target_domain, o.domain):
			continue
		if not _range_ok(b, o):
			continue
		var pri = 2
		if b.role == "arrow_tower":
			if o.role == "siege":
				pri = 0
			elif o.role == "caster" or o.role == "healer":
				pri = 1
		var d = _range_dist2(b, o)
		var better = best == null or pri < best_pri
		if not better and pri == best_pri and (d < best_d or (d == best_d and o.id < best.id)):
			better = true
		if better:
			best = o
			best_pri = pri
			best_d = d
	return best


func _domain_allows(filter: String, domain: String) -> bool:
	if filter == "" or filter == "all":
		return true
	if filter == "surface":
		return domain == "" or domain == "ground" or domain == "sea"
	return domain == filter


func _advance_upgrade(b: SimEntity) -> void:
	if b.upgrade_to == "":
		return
	b.upgrade_progress += work_pace
	if b.upgrade_progress < b.upgrade_time:
		return
	var data = lib.building(b.upgrade_to)
	b.upgrade_to = ""
	b.upgrade_progress = 0
	if data == null:
		return
	b.type_id = data.id
	b.role = data.role
	b.hp_max = data.hp
	b.hp = mini(data.hp, maxi(b.hp, data.hp / 2))
	b.supply_provided = data.supply_provided
	b.sight = data.sight
	b.tier = data.tier
	b.damage = data.attack_damage
	b.attack_type = data.attack_type
	b.attack_range = data.attack_range
	b.min_range = data.min_range
	b.splash = data.splash
	b.line_attack = data.line_attack
	b.attack_cooldown = data.attack_cooldown
	b.target_domain = data.target_domain
	terrain_rev += 1


func _advance_research(b: SimEntity) -> void:
	if b.research_id == "":
		return
	b.research_progress += 1
	if b.research_progress < b.research_time:
		return
	var rid = b.research_id
	var level = b.upgrade_time
	b.research_id = ""
	b.research_progress = 0
	if lib.upgrades.has(rid):
		_set_tech_level(b.owner, rid, maxi(1, level))
		var up = lib.upgrades[rid]
		if str(up.get("effect", "")) == "wall_hp":
			_boost_walls(b.owner, int(up.get("amount", 20)))
	elif lib.techs.has(rid):
		if not lib.has_tech(players[b.owner].techs, rid):
			players[b.owner].techs.append(rid)
			players[b.owner].techs.sort()
		if rid == "militia_call":
			_arm_workers(b.owner)
		elif rid == "order_of_the_lantern":
			_lantern_knights(b.owner)
		elif rid == "bastion_doctrine":
			_boost_walls(b.owner, 50)
			_extend_towers(b.owner)


func _set_tech_level(pid: int, id: String, level: int) -> void:
	var prefix = id + "="
	var next: Array = []
	for entry in players[pid].techs:
		if not str(entry).begins_with(prefix):
			next.append(entry)
	next.append(prefix + str(level))
	next.sort()
	players[pid].techs = next


func _boost_walls(pid: int, percent: int) -> void:
	for e in entities:
		if not e.alive or e.owner != pid:
			continue
		if e.role == "palisade" or e.role == "stone_wall" or e.role == "gate":
			var add = e.hp_max * percent / 100
			e.hp_max += add
			e.hp += add


func _tends_timber(pid: int) -> bool:
	if pid < 0 or pid >= players.size():
		return false
	var f = lib.faction(players[pid].faction)
	return f != null and f.tend_timber


func _regen_building(b: SimEntity) -> void:
	if b.owner < 0 or b.owner >= players.size() or not b.complete:
		return
	if b.hp >= b.hp_max or tick % 20 != 0:
		return
	var f = lib.faction(players[b.owner].faction)
	if f != null and f.building_regen > 0:
		b.hp = mini(b.hp_max, b.hp + f.building_regen)


const WALK_TICKS := 20


func _cmd_walk(cmd: SimCommand) -> void:
	if cmd.entity_ids.is_empty():
		return
	var fac = lib.faction(players[cmd.player].faction)
	if fac == null or not fac.mobile_buildings:
		return
	for raw_id in cmd.entity_ids:
		var b = entity_by_id(int(raw_id))
		if b == null or not b.alive or b.kind != SimEntity.Kind.BUILDING or b.owner != cmd.player or not b.complete:
			continue
		if cmd.type_name == "root":
			_root_building(b)
			continue
		if cmd.type_name == "uproot":
			_uproot_building(b)
			continue
		_order_building_walk(b, cmd.x, cmd.y)


func _uproot_building(b: SimEntity) -> void:
	b.uprooted = true
	b.order = SimEntity.Order.IDLE
	b.dest_tx = b.tile_x
	b.dest_ty = b.tile_y
	b.path = []
	b.path_i = 0
	b.walk_acc = 0
	_snap_building_pose(b)


func _root_building(b: SimEntity) -> void:
	if not b.uprooted:
		return
	_snap_building_pose(b)
	b.uprooted = false
	b.order = SimEntity.Order.IDLE
	b.dest_tx = b.tile_x
	b.dest_ty = b.tile_y
	b.path = []
	b.path_i = 0
	b.walk_acc = 0


func _order_building_walk(b: SimEntity, tx: int, ty: int) -> void:
	b.uprooted = true
	var goal = _nearest_walk_origin(b, tx, ty)
	b.dest_tx = goal.x
	b.dest_ty = goal.y
	b.walk_acc = 0
	_snap_building_pose(b)
	if b.tile_x == b.dest_tx and b.tile_y == b.dest_ty:
		b.order = SimEntity.Order.IDLE
		b.path = []
		b.path_i = 0
		_root_building(b)
		return
	b.path = _building_path(b, b.dest_tx, b.dest_ty)
	b.path_i = 0
	if b.path.is_empty():
		b.order = SimEntity.Order.IDLE
		return
	b.order = SimEntity.Order.MOVE


func _step_walking_building(b: SimEntity) -> void:
	if not b.uprooted or b.order != SimEntity.Order.MOVE:
		return
	if b.path_i >= b.path.size():
		if b.tile_x == b.dest_tx and b.tile_y == b.dest_ty:
			_root_building(b)
			return
		b.path = _building_path(b, b.dest_tx, b.dest_ty)
		b.path_i = 0
		if b.path.is_empty():
			b.order = SimEntity.Order.IDLE
			_snap_building_pose(b)
			return
	var nxt: Vector2i = b.path[b.path_i]
	if not _footprint_clear(b, nxt.x, nxt.y):
		_snap_building_pose(b)
		b.walk_acc = 0
		b.path = _building_path(b, b.dest_tx, b.dest_ty)
		b.path_i = 0
		if b.path.is_empty():
			b.order = SimEntity.Order.IDLE
		return
	b.walk_acc += 1
	var x0 = b.tile_x * SimConst.FP + b.fw * SimConst.FP / 2
	var y0 = b.tile_y * SimConst.FP + b.fh * SimConst.FP / 2
	var x1 = nxt.x * SimConst.FP + b.fw * SimConst.FP / 2
	var y1 = nxt.y * SimConst.FP + b.fh * SimConst.FP / 2
	b.x = x0 + (x1 - x0) * b.walk_acc / WALK_TICKS
	b.y = y0 + (y1 - y0) * b.walk_acc / WALK_TICKS
	if b.walk_acc < WALK_TICKS:
		return
	_clear_occupancy(b)
	b.tile_x = nxt.x
	b.tile_y = nxt.y
	_occupy(b)
	_snap_building_pose(b)
	b.walk_acc = 0
	b.path_i += 1
	if b.path_i >= b.path.size() and b.tile_x == b.dest_tx and b.tile_y == b.dest_ty:
		_root_building(b)


func _snap_building_pose(b: SimEntity) -> void:
	b.x = b.tile_x * SimConst.FP + b.fw * SimConst.FP / 2
	b.y = b.tile_y * SimConst.FP + b.fh * SimConst.FP / 2


func _footprint_clear(b: SimEntity, tx: int, ty: int) -> bool:
	if tx < 0 or ty < 0 or tx + b.fw > map_w or ty + b.fh > map_h:
		return false
	for y in b.fh:
		for x in b.fw:
			var cx = tx + x
			var cy = ty + y
			var i = cy * map_w + cx
			if terrain[i] != SimConst.TILE_GRASS:
				return false
			var occ = int(occupancy[i])
			if occ != 0 and occ != b.id:
				return false
	return true


func _nearest_walk_origin(b: SimEntity, tx: int, ty: int) -> Vector2i:
	if _footprint_clear(b, tx, ty):
		return Vector2i(tx, ty)
	var best = Vector2i(b.tile_x, b.tile_y)
	var best_d = 1 << 30
	var max_r = map_w + map_h
	for r in range(1, max_r):
		var found = false
		for oy in range(-r, r + 1):
			for ox in range(-r, r + 1):
				if absi(ox) != r and absi(oy) != r:
					continue
				var cx = tx + ox
				var cy = ty + oy
				if not _footprint_clear(b, cx, cy):
					continue
				var d = ox * ox + oy * oy
				if not found or d < best_d or (d == best_d and (cy < best.y or (cy == best.y and cx < best.x))):
					best = Vector2i(cx, cy)
					best_d = d
					found = true
		if found:
			return best
	return Vector2i(b.tile_x, b.tile_y)


func _building_path(b: SimEntity, gx: int, gy: int) -> Array:
	var start = Vector2i(b.tile_x, b.tile_y)
	var goal = Vector2i(gx, gy)
	if start == goal:
		return []
	if not _footprint_clear(b, gx, gy):
		return []
	var n = map_w * map_h
	var prev: PackedInt32Array = PackedInt32Array()
	prev.resize(n)
	prev.fill(-1)
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(n)
	seen.fill(0)
	var q: Array = [start]
	seen[start.y * map_w + start.x] = 1
	var head = 0
	var found = false
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while head < q.size():
		var cur: Vector2i = q[head]
		head += 1
		if cur == goal:
			found = true
			break
		for d in dirs:
			var step: Vector2i = d
			var nx = cur.x + step.x
			var ny = cur.y + step.y
			if nx < 0 or ny < 0 or nx >= map_w or ny >= map_h:
				continue
			var ni = ny * map_w + nx
			if seen[ni] != 0:
				continue
			if not _footprint_clear(b, nx, ny):
				continue
			seen[ni] = 1
			prev[ni] = cur.y * map_w + cur.x
			q.append(Vector2i(nx, ny))
	if not found:
		return []
	var out: Array = []
	var i = goal.y * map_w + goal.x
	var start_i = start.y * map_w + start.x
	var guard = 0
	while i != start_i and i >= 0 and guard < n:
		out.append(Vector2i(i % map_w, i / map_w))
		i = prev[i]
		guard += 1
	out.reverse()
	return out


func _cmd_debug(cmd: SimCommand) -> void:
	if cmd.player < 0 or cmd.player >= players.size():
		return
	if cmd.type_name == "ai_attack":
		ai_hold = false
		easy_ai.order_attack(self, _ai_player(), cmd.x, cmd.y)
		return
	if cmd.type_name == "ai_hold":
		if ai_hold:
			ai_hold = false
			return
		ai_hold = true
		easy_ai.order_hold(self, _ai_player())
		return
	if cmd.type_name.begins_with("spawn:"):
		var unit_id = cmd.type_name.substr(6)
		var owner = cmd.target_id
		if owner < 0 or owner >= players.size():
			return
		if not _tile_inside(cmd.x, cmd.y) or not is_walkable(cmd.x, cmd.y):
			return
		if _unit_on_tile(cmd.x, cmd.y) != 0:
			return
		_spawn_unit(owner, unit_id, cmd.x, cmd.y)
		return
	var p: Player = players[cmd.player]
	p.gold += 5000
	p.timber += 5000
	p.stone += 5000
	p.omniscient = true


func _ai_player() -> int:
	for p in players:
		if p.is_ai:
			return p.id
	if players.size() > 1:
		return 1
	return 0


func _knock_back(att: SimEntity, tgt: SimEntity) -> void:
	if tgt.kind != SimEntity.Kind.UNIT or tgt.supply > 1:
		return
	var dx = tgt.x - att.x
	var dy = tgt.y - att.y
	var tx = tgt.x / SimConst.FP
	var ty = tgt.y / SimConst.FP
	if absi(dx) >= absi(dy):
		tx += 1 if dx >= 0 else -1
	else:
		ty += 1 if dy >= 0 else -1
	if not _tile_inside(tx, ty) or not is_walkable_for(tx, ty, tgt.owner):
		return
	if _unit_on_tile(tx, ty) != 0:
		return
	tgt.x = tx * SimConst.FP + SimConst.FP / 2
	tgt.y = ty * SimConst.FP + SimConst.FP / 2
	tgt.prev_x = tgt.x
	tgt.prev_y = tgt.y


func _bounce(shot: SimEntity, first_id: int) -> void:
	var hits = 0
	var ids: Array = []
	for o in entities:
		if not o.alive or o.id == first_id or o.owner == shot.owner or o.owner < 0:
			continue
		if o.kind != SimEntity.Kind.UNIT or o.in_tunnel:
			continue
		var dx = o.x - shot.proj_x
		var dy = o.y - shot.proj_y
		if dx * dx + dy * dy <= 3 * 1024 * 3 * 1024:
			ids.append(o.id)
	ids.sort()
	for id in ids:
		if hits >= 2:
			break
		_add_damage(int(id), maxi(1, shot.damage / 2), shot.id)
		hits += 1


func _war_stomp(e: SimEntity) -> void:
	for o in entities:
		if not o.alive or o.owner == e.owner or o.owner < 0:
			continue
		if o.kind == SimEntity.Kind.UNIT and o.in_tunnel:
			continue
		if o.kind != SimEntity.Kind.UNIT and o.kind != SimEntity.Kind.BUILDING:
			continue
		var dx = o.x - e.x
		var dy = o.y - e.y
		if dx * dx + dy * dy <= 2 * 1024 * 2 * 1024:
			_add_damage(o.id, 8, e.id)
			if o.kind == SimEntity.Kind.UNIT:
				o.buff = "slow"
				o.buff_until = tick + 40


func _near_tree(e: SimEntity) -> bool:
	var tx = e.x / SimConst.FP
	var ty = e.y / SimConst.FP
	for y in range(ty - 2, ty + 3):
		for x in range(tx - 2, tx + 3):
			if not _tile_inside(x, y):
				continue
			if terrain[y * map_w + x] == SimConst.TILE_TREE:
				return true
	return false


func _lantern_knights(pid: int) -> void:
	for e in entities:
		if e.alive and e.owner == pid and e.type_id.ends_with("knight"):
			e.hp_max += 60
			e.hp += 60


func _extend_towers(pid: int) -> void:
	for e in entities:
		if e.alive and e.owner == pid and e.kind == SimEntity.Kind.BUILDING and e.role.ends_with("tower"):
			e.attack_range += 1024


func _bound_past(e: SimEntity, blocked: Vector2i) -> bool:
	if not _tile_inside(blocked.x, blocked.y):
		return false
	var occ = int(occupancy[blocked.y * map_w + blocked.x])
	var wall = entity_by_id(occ)
	if wall == null or (wall.role != "palisade" and wall.role != "stone_wall" and wall.role != "gate"):
		return false
	var ahead = e.path_i + 2
	if ahead >= e.path.size():
		return false
	var dest: Vector2i = e.path[ahead]
	if not is_walkable_for(dest.x, dest.y, e.owner):
		return false
	e.x = dest.x * SimConst.FP + SimConst.FP / 2
	e.y = dest.y * SimConst.FP + SimConst.FP / 2
	e.path_i = ahead + 1
	e.tiles_moved += 4
	return true


func _sidestep(e: SimEntity, goal: Vector2i) -> Vector2i:
	var here = tile_of_pos(e.x, e.y)
	var best = Vector2i(-1, -1)
	var best_d = 1 << 30
	var dirs = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for d in dirs:
		var nx = here.x + d.x
		var ny = here.y + d.y
		if not _tile_inside(nx, ny) or not is_walkable_for(nx, ny, e.owner):
			continue
		var i = ny * map_w + nx
		var holder = 0
		if i >= 0 and i < _claim.size():
			holder = int(_claim[i])
		if holder != 0 and holder != e.id:
			continue
		var dist = MathU.octile(nx, ny, goal.x, goal.y)
		if dist < best_d or (dist == best_d and (ny < best.y or (ny == best.y and nx < best.x))):
			best = Vector2i(nx, ny)
			best_d = dist
	if best.x >= 0:
		_claim_next(e, best)
	return best


func _arm_workers(pid: int) -> void:
	for e in entities:
		if e.alive and e.owner == pid and e.role == "worker":
			e.buff = "militia"
			e.buff_until = tick + 45 * SimConst.TICK_RATE
			e.damage = 10


func _do_repair(e: SimEntity) -> void:
	var b = entity_by_id(e.target_id)
	if b == null or not b.alive or b.kind != SimEntity.Kind.BUILDING or b.owner != e.owner:
		e.order = SimEntity.Order.IDLE
		return
	if b.hp >= b.hp_max:
		e.order = SimEntity.Order.IDLE
		return
	if not _adjacent_to_entity(e, b):
		_move_adjacent(e, b)
		return
	if tick % 10 != 0:
		return
	var p: Player = players[e.owner]
	if p.timber > 0:
		p.timber -= 1
	elif p.gold > 0:
		p.gold -= 1
	else:
		return
	b.hp = mini(b.hp_max, b.hp + 12)


func _cmd_rally(cmd: SimCommand) -> void:
	if cmd.entity_ids.is_empty():
		return
	var b = entity_by_id(int(cmd.entity_ids[0]))
	if b == null or b.kind != SimEntity.Kind.BUILDING or b.owner != cmd.player:
		return
	b.rally_set = true
	b.rally_tx = cmd.x
	b.rally_ty = cmd.y


func _cmd_repair(cmd: SimCommand) -> void:
	var tgt = entity_by_id(cmd.target_id)
	if tgt == null or tgt.kind != SimEntity.Kind.BUILDING or tgt.owner != cmd.player:
		return
	for e in _owned_units(cmd):
		if e.role != "worker":
			continue
		e.order = SimEntity.Order.REPAIR
		e.target_id = tgt.id
		e.path = []


func _cmd_gate(cmd: SimCommand) -> void:
	if cmd.entity_ids.is_empty():
		return
	var b = entity_by_id(int(cmd.entity_ids[0]))
	if b == null or b.role != "gate" or b.owner != cmd.player:
		return
	b.gate_open = not b.gate_open
	_nav_dirty = true


func _cmd_trade(cmd: SimCommand) -> void:
	if cmd.player < 0 or cmd.player >= players.size():
		return
	if count_buildings_role(cmd.player, "market") <= 0:
		return
	var p: Player = players[cmd.player]
	var f = lib.faction(p.faction)
	var back = 70 if f == null else f.trade_return
	if cmd.type_name == "buy_timber" and p.gold >= 100:
		p.gold -= 100
		p.timber += back
	elif cmd.type_name == "buy_gold" and p.timber >= 100:
		p.timber -= 100
		p.gold += back
	elif cmd.type_name == "buy_stone" and p.gold >= 100:
		p.gold -= 100
		p.stone += back


func _cmd_ability(cmd: SimCommand) -> void:
	for e in _owned_units(cmd):
		if cmd.type_name == "shield_wall" and e.ability == "shield_wall":
			e.buff = "shield_wall"
			e.buff_until = tick + 160
		elif cmd.type_name == "berserk" and e.ability == "berserk":
			e.buff = "berserk"
			e.buff_until = tick + 160
		elif (cmd.type_name == "flame_burst" and e.ability == "flame_burst") or (cmd.type_name == "starfall" and e.ability == "starfall"):
			_flame(e, cmd.x, cmd.y)
			e.attack_cd = e.attack_cooldown
		elif cmd.type_name == "militia_call" and lib.has_tech(players[cmd.player].techs, "militia_call"):
			_arm_workers(cmd.player)


func _flame(e: SimEntity, tx: int, ty: int) -> void:
	var cx = tx * SimConst.FP + SimConst.FP / 2
	var cy = ty * SimConst.FP + SimConst.FP / 2
	for o in entities:
		if not o.alive or o.owner == e.owner or o.owner < 0:
			continue
		if o.kind == SimEntity.Kind.RESOURCE or o.kind == SimEntity.Kind.PROJECTILE:
			continue
		var dx = o.x - cx
		var dy = o.y - cy
		if dx * dx + dy * dy <= 2 * 1024 * 2 * 1024:
			_add_damage(o.id, 12)


func _cmd_attack_ground(cmd: SimCommand) -> void:
	for e in _owned_units(cmd):
		if e.attack_range <= 2000:
			continue
		var cx = cmd.x * SimConst.FP + SimConst.FP / 2
		var cy = cmd.y * SimConst.FP + SimConst.FP / 2
		var dx = cx - e.x
		var dy = cy - e.y
		if e.min_range > 0:
			var mn = e.min_range * SimConst.FP
			if dx * dx + dy * dy < mn * mn:
				continue
		if dx * dx + dy * dy > e.attack_range * e.attack_range:
			e.order = SimEntity.Order.MOVE
			e.dest_tx = cmd.x
			e.dest_ty = cmd.y
			e.path = _path(tile_of_pos(e.x, e.y), Vector2i(cmd.x, cmd.y), e.owner)
			continue
		if e.attack_cd > 0:
			continue
		e.target_id = 0
		_spawn_projectile(e, cx, cy, 0)
		e.attack_cd = e.attack_cooldown


func _cmd_research(cmd: SimCommand) -> void:
	if cmd.entity_ids.is_empty():
		return
	var b = entity_by_id(int(cmd.entity_ids[0]))
	if b == null or not b.alive or not b.complete or b.owner != cmd.player or b.kind != SimEntity.Kind.BUILDING:
		return
	if b.research_id != "":
		return
	if lib.upgrades.has(cmd.type_name):
		_start_upgrade_research(b, lib.upgrades[cmd.type_name])
		return
	if not lib.techs.has(cmd.type_name):
		return
	var tech = lib.techs[cmd.type_name]
	if not bool(tech.get("implemented", false)):
		return
	if str(tech.get("faction", "")) != players[cmd.player].faction:
		return
	var brole = str(tech.get("building_role", ""))
	var hallish = b.role == "town_hall" or b.role == "keep" or b.role == "citadel"
	if brole != b.role and not (hallish and brole == "town_hall"):
		return
	if int(tech.get("tier", 1)) > player_tier(cmd.player):
		return
	if lib.has_tech(players[cmd.player].techs, cmd.type_name):
		return
	var p: Player = players[cmd.player]
	var g = int(tech.get("gold", 0))
	var t = timber_price(cmd.player, int(tech.get("timber", 0)))
	var s = int(tech.get("stone", 0))
	if p.gold < g or p.timber < t or p.stone < s:
		return
	p.gold -= g
	p.timber -= t
	p.stone -= s
	b.research_id = cmd.type_name
	b.research_time = int(tech.get("time", 100))
	b.research_progress = 0
	b.upgrade_time = 0


func _start_upgrade_research(b: SimEntity, up: Dictionary) -> void:
	var pid = b.owner
	var id = str(up["id"])
	if str(up.get("building_role", "")) != b.role:
		return
	var have = lib.tech_level(players[pid].techs, id)
	var levels = up.get("levels", [])
	if have >= levels.size():
		return
	var row = levels[have]
	if int(row.get("tier", 1)) > player_tier(pid):
		return
	var g = int(row.get("gold", 0))
	var t = int(row.get("timber", 0))
	var s = int(row.get("stone", 0))
	if players[pid].faction == "human" and str(up.get("faction_cost_cut", "")) == "human":
		g = g * 75 / 100
		t = t * 75 / 100
		s = s * 75 / 100
	t = timber_price(pid, t)
	var p: Player = players[pid]
	if p.gold < g or p.timber < t or p.stone < s:
		return
	p.gold -= g
	p.timber -= t
	p.stone -= s
	b.research_id = id
	b.research_time = int(row.get("time", 100))
	b.research_progress = 0
	b.upgrade_time = have + 1


func _cmd_upgrade(cmd: SimCommand) -> void:
	if cmd.entity_ids.is_empty():
		return
	var b = entity_by_id(int(cmd.entity_ids[0]))
	if b == null or not b.alive or not b.complete or b.owner != cmd.player:
		_reject(cmd.player, "That building is gone.")
		return
	if b.upgrade_to != "":
		_reject(cmd.player, "Already upgrading.")
		return
	var data = lib.building(cmd.type_name)
	if data == null or data.upgrade_of != b.role:
		_reject(cmd.player, "Cannot upgrade that.")
		return
	if data.fw != b.fw or data.fh != b.fh:
		_reject(cmd.player, "That upgrade does not fit this building.")
		return
	var blocked = build_gate(cmd.player, cmd.type_name)
	if blocked != "":
		_reject(cmd.player, blocked)
		return
	var p: Player = players[cmd.player]
	var timber_cost = timber_price(cmd.player, data.timber)
	if p.gold < data.gold or p.timber < timber_cost or p.stone < data.stone:
		_reject(cmd.player, resource_gap(cmd.player, data.gold, data.timber, data.stone))
		return
	p.gold -= data.gold
	p.timber -= timber_cost
	p.stone -= data.stone
	b.upgrade_to = data.id
	b.upgrade_time = data.build_time
	b.upgrade_progress = 0


func debug_spawn_building(player: int, building_id: String, tx: int, ty: int):
	var data = lib.building(building_id)
	if data == null:
		return null
	var built = _create_building(player, data, tx, ty, true)
	_recalc_supply()
	return built


func can_use_tunnel(e: SimEntity) -> bool:
	if e == null or not e.alive or e.kind != SimEntity.Kind.UNIT or e.in_tunnel:
		return false
	# Siege engines are too wide for the shaft. The Bombardier still fits.
	if e.role == "siege":
		return false
	return true


func tunnel_count(player: int) -> int:
	var n = 0
	for e in entities:
		if e.alive and e.kind == SimEntity.Kind.UNIT and e.owner == player and e.in_tunnel:
			n += 1
	return n


func tunnel_transit_count(player: int) -> int:
	var n = 0
	for e in entities:
		if e.alive and e.kind == SimEntity.Kind.UNIT and e.owner == player and e.in_tunnel and e.tunnel_dest_id != 0:
			n += 1
	return n


func tunnel_waiting_count(player: int) -> int:
	return tunnel_count(player) - tunnel_transit_count(player)


func tunnel_travel_ticks(from_b: SimEntity, to_b: SimEntity) -> int:
	if from_b == null or to_b == null:
		return SimConst.TUNNEL_TRAVEL_MIN
	var dist = MathU.octile(from_b.tile_x, from_b.tile_y, to_b.tile_x, to_b.tile_y)
	var tiles = dist / 10
	return clampi(SimConst.TUNNEL_TRAVEL_MIN + tiles, SimConst.TUNNEL_TRAVEL_MIN, SimConst.TUNNEL_TRAVEL_MAX)


func _is_tunnel(b: SimEntity) -> bool:
	return b != null and b.alive and b.kind == SimEntity.Kind.BUILDING and b.role == "tunnel" and b.complete


func _cmd_tunnel(cmd: SimCommand) -> void:
	if cmd.type_name == "emerge":
		_cmd_tunnel_emerge(cmd)
		return
	if cmd.type_name == "travel":
		_cmd_tunnel_send(cmd, cmd.target_id)
		return
	_cmd_tunnel_send(cmd, 0)


func _cmd_tunnel_send(cmd: SimCommand, dest_id: int) -> void:
	var mouth = entity_by_id(cmd.target_id)
	if dest_id != 0:
		var dest = entity_by_id(dest_id)
		if not _is_tunnel(dest) or dest.owner != cmd.player:
			_reject(cmd.player, "No tunnel there.")
			return
		# Direct travel enters the nearest mouth to the first selected unit,
		# then rides underground to the destination mouth.
		var lead = _owned_units(cmd)
		if lead.is_empty():
			return
		mouth = _nearest_tunnel(cmd.player, lead[0].x, lead[0].y)
		if mouth == null:
			_reject(cmd.player, "Build a Tunnel Mouth first.")
			return
	elif not _is_tunnel(mouth) or mouth.owner != cmd.player:
		_reject(cmd.player, "No tunnel there.")
		return
	var units = _owned_units(cmd)
	units.sort_custom(func(a, b):
		return a.id < b.id
	)
	var sent = 0
	var blocked_siege = false
	for e in units:
		if not can_use_tunnel(e):
			if e.role == "siege":
				blocked_siege = true
			continue
		_clear_tunnel_resume(e)
		_order_enter_tunnel(e, mouth, dest_id)
		sent += 1
	if sent == 0 and blocked_siege:
		_reject(cmd.player, "Siege cannot use tunnels.")
	elif sent == 0:
		_reject(cmd.player, "No unit can enter.")


func _cmd_tunnel_emerge(cmd: SimCommand) -> void:
	var mouth = entity_by_id(cmd.target_id)
	if mouth == null and not cmd.entity_ids.is_empty():
		mouth = entity_by_id(int(cmd.entity_ids[0]))
	if not _is_tunnel(mouth) or mouth.owner != cmd.player:
		_reject(cmd.player, "No tunnel there.")
		return
	var waiting: Array = []
	for e in entities:
		if e.alive and e.kind == SimEntity.Kind.UNIT and e.owner == cmd.player and e.in_tunnel and e.tunnel_dest_id == 0:
			waiting.append(e)
	waiting.sort_custom(func(a, b):
		return a.id < b.id
	)
	if waiting.is_empty():
		_reject(cmd.player, "Nobody is waiting below.")
		return
	for e in waiting:
		_place_from_tunnel(e, mouth)


func _order_enter_tunnel(e: SimEntity, mouth: SimEntity, dest_id: int) -> void:
	e.tunnel_enter_id = mouth.id
	e.tunnel_dest_id = dest_id
	e.tunnel_arrive_tick = 0
	e.order = SimEntity.Order.MOVE
	e.target_id = 0
	e.resume_attack_move = false
	e.resume_move = false
	e.depart_tick = 0
	var goal = _tunnel_approach(mouth, e)
	e.dest_tx = goal.x
	e.dest_ty = goal.y
	var here = tile_of_pos(e.x, e.y)
	e.path = _path(here, goal, e.owner)
	e.path_i = 0
	e.repath_cd = 0
	if _adjacent_to_entity(e, mouth):
		_try_enter_tunnel(e)


func _nearest_mouth_tile(mouth: SimEntity, e: SimEntity) -> Vector2i:
	var here = tile_of_pos(e.x, e.y)
	var best = Vector2i(mouth.tile_x, mouth.tile_y + mouth.fh)
	var best_d = 1 << 30
	var found = false
	for y in range(mouth.tile_y - 1, mouth.tile_y + mouth.fh + 1):
		for x in range(mouth.tile_x - 1, mouth.tile_x + mouth.fw + 1):
			if not _adjacent_to_rect(x, y, mouth.tile_x, mouth.tile_y, mouth.fw, mouth.fh):
				continue
			if not is_walkable_for(x, y, e.owner):
				continue
			var d = MathU.octile(here.x, here.y, x, y)
			if not found or d < best_d or (d == best_d and (y < best.y or (y == best.y and x < best.x))):
				best = Vector2i(x, y)
				best_d = d
				found = true
	return best


func _tunnel_approach(mouth: SimEntity, e: SimEntity) -> Vector2i:
	var slots = _sorted_slots(mouth.tile_x, mouth.tile_y, mouth.fw, mouth.fh)
	if slots.is_empty():
		return Vector2i(mouth.tile_x, mouth.tile_y + mouth.fh)
	var here = tile_of_pos(e.x, e.y)
	var best: Vector2i = slots[0]
	var best_d = MathU.octile(here.x, here.y, best.x, best.y)
	for slot in slots:
		var d = MathU.octile(here.x, here.y, slot.x, slot.y)
		if d < best_d:
			best = slot
			best_d = d
	return best


func _nearest_tunnel(player: int, x: int, y: int) -> SimEntity:
	var best = null
	var best_d = 1 << 30
	for e in entities:
		if not _is_tunnel(e) or e.owner != player:
			continue
		var d = MathU.octile(e.tile_x, e.tile_y, x / SimConst.FP, y / SimConst.FP)
		if best == null or d < best_d or (d == best_d and e.id < best.id):
			best = e
			best_d = d
	return best


func _tick_tunnel_walk(e: SimEntity) -> void:
	if e.tunnel_enter_id == 0 or e.in_tunnel:
		return
	if tick < e.depart_tick:
		return
	var mouth = entity_by_id(e.tunnel_enter_id)
	if not _is_tunnel(mouth) or mouth.owner != e.owner:
		e.tunnel_enter_id = 0
		e.tunnel_dest_id = 0
		_clear_tunnel_resume(e)
		return
	if _adjacent_to_entity(e, mouth):
		_try_enter_tunnel(e)
		return
	if e.order == SimEntity.Order.IDLE or e.path.is_empty():
		var goal = _tunnel_approach(mouth, e)
		if e.tunnel_resume_order != 0 and not _adjacent_to_rect(goal.x, goal.y, mouth.tile_x, mouth.tile_y, mouth.fw, mouth.fh):
			goal = _nearest_mouth_tile(mouth, e)
		e.order = SimEntity.Order.MOVE
		e.dest_tx = goal.x
		e.dest_ty = goal.y
		e.path = _path(tile_of_pos(e.x, e.y), goal, e.owner)
		e.path_i = 0


func _try_enter_tunnel(e: SimEntity) -> void:
	var mouth = entity_by_id(e.tunnel_enter_id)
	if not _is_tunnel(mouth) or mouth.owner != e.owner:
		e.tunnel_enter_id = 0
		return
	if tunnel_count(e.owner) >= SimConst.TUNNEL_CAPACITY:
		e.order = SimEntity.Order.IDLE
		e.path = []
		e.path_i = 0
		return
	e.in_tunnel = true
	e.tunnel_home_id = mouth.id
	e.tunnel_enter_id = 0
	e.order = SimEntity.Order.IDLE
	e.path = []
	e.path_i = 0
	e.target_id = 0
	e.x = mouth.x
	e.y = mouth.y
	e.prev_x = e.x
	e.prev_y = e.y
	if e.tunnel_dest_id != 0:
		var dest = entity_by_id(e.tunnel_dest_id)
		if _is_tunnel(dest) and dest.owner == e.owner:
			e.tunnel_arrive_tick = tick + 1 + tunnel_travel_ticks(mouth, dest)
		else:
			e.tunnel_dest_id = 0
			e.tunnel_arrive_tick = 0
	else:
		e.tunnel_arrive_tick = 0


func _update_tunnels() -> void:
	var travelers: Array = []
	for e in entities:
		if e.alive and e.kind == SimEntity.Kind.UNIT and e.in_tunnel and e.tunnel_dest_id != 0:
			travelers.append(e)
	travelers.sort_custom(func(a, b):
		return a.id < b.id
	)
	for e in travelers:
		var dest = entity_by_id(e.tunnel_dest_id)
		if not _is_tunnel(dest) or dest.owner != e.owner:
			_eject_unit(e, dest)
			continue
		if tick < e.tunnel_arrive_tick:
			continue
		_place_from_tunnel(e, dest)


func _place_from_tunnel(e: SimEntity, mouth: SimEntity) -> void:
	if mouth == null:
		_eject_unit(e, mouth)
		return
	var slots = _sorted_slots(mouth.tile_x, mouth.tile_y, mouth.fw, mouth.fh)
	if slots.is_empty():
		return
	var slot: Vector2i = slots[0]
	e.in_tunnel = false
	e.tunnel_home_id = 0
	e.tunnel_dest_id = 0
	e.tunnel_enter_id = 0
	e.tunnel_arrive_tick = 0
	e.order = SimEntity.Order.IDLE
	e.path = []
	e.path_i = 0
	e.x = slot.x * SimConst.FP + SimConst.FP / 2
	e.y = slot.y * SimConst.FP + SimConst.FP / 2
	e.prev_x = e.x
	e.prev_y = e.y
	e.dest_tx = slot.x
	e.dest_ty = slot.y
	_resume_after_tunnel(e)


func _eject_unit(e: SimEntity, near: SimEntity) -> void:
	var tx = e.x / SimConst.FP
	var ty = e.y / SimConst.FP
	var fw = 1
	var fh = 1
	if near != null:
		tx = near.tile_x
		ty = near.tile_y
		fw = maxi(near.fw, 1)
		fh = maxi(near.fh, 1)
	var slots = _sorted_slots(tx, ty, fw, fh)
	var slot = Vector2i(tx, ty)
	if not slots.is_empty():
		slot = slots[0]
	else:
		slot = _nearest_walkable(tx, ty)
	e.in_tunnel = false
	e.tunnel_home_id = 0
	e.tunnel_dest_id = 0
	e.tunnel_enter_id = 0
	e.tunnel_arrive_tick = 0
	e.order = SimEntity.Order.IDLE
	e.path = []
	e.path_i = 0
	e.x = slot.x * SimConst.FP + SimConst.FP / 2
	e.y = slot.y * SimConst.FP + SimConst.FP / 2
	e.prev_x = e.x
	e.prev_y = e.y
	e.dest_tx = slot.x
	e.dest_ty = slot.y
	_clear_tunnel_resume(e)


func _on_tunnel_destroyed(mouth: SimEntity) -> void:
	var last = true
	for e in entities:
		if e.id == mouth.id:
			continue
		if _is_tunnel(e) and e.owner == mouth.owner:
			last = false
			break
	var victims: Array = []
	for e in entities:
		if not e.alive or e.kind != SimEntity.Kind.UNIT or e.owner != mouth.owner:
			continue
		if e.in_tunnel:
			if last or e.tunnel_home_id == mouth.id or e.tunnel_dest_id == mouth.id:
				victims.append(e)
		elif e.tunnel_enter_id == mouth.id:
			e.tunnel_enter_id = 0
			e.tunnel_dest_id = 0
			_clear_tunnel_resume(e)
	victims.sort_custom(func(a, b):
		return a.id < b.id
	)
	for e in victims:
		_eject_unit(e, mouth)


func _clear_tunnel_resume(e: SimEntity) -> void:
	e.tunnel_resume_order = 0
	e.tunnel_resume_tx = -1
	e.tunnel_resume_ty = -1
	e.tunnel_resume_target = 0


func _tile_region(tx: int, ty: int, owner: int) -> int:
	if is_walkable_for(tx, ty, owner):
		return region_at(tx, ty, owner)
	var near = _nearest_walkable_wide(tx, ty, owner)
	if is_walkable_for(near.x, near.y, owner):
		return region_at(near.x, near.y, owner)
	return 0


func _mouth_region(mouth: SimEntity, owner: int) -> int:
	# One adjacent walkable tile is enough. Do not build the full emerge-slot
	# list here: that scan is what made a 24-unit order miss the tick budget.
	for y in range(mouth.tile_y - 1, mouth.tile_y + mouth.fh + 1):
		for x in range(mouth.tile_x - 1, mouth.tile_x + mouth.fw + 1):
			var inside = x >= mouth.tile_x and x < mouth.tile_x + mouth.fw and y >= mouth.tile_y and y < mouth.tile_y + mouth.fh
			if inside:
				continue
			if not is_walkable_for(x, y, owner):
				continue
			var region = region_at(x, y, owner)
			if region != 0:
				return region
	return 0


func _owned_mouths(player: int) -> Array:
	var out: Array = []
	for e in entities:
		if _is_tunnel(e) and e.owner == player:
			out.append(e)
	out.sort_custom(func(a, b):
		return a.id < b.id
	)
	return out


## Pick an entrance on the unit's landmass and an exit on the goal's landmass.
## Region ids make each mouth check O(1). No path flood is required.
func tunnel_route_for(e: SimEntity, dest: Vector2i) -> Dictionary:
	if not auto_tunnel_route:
		return {}
	if e == null or not can_use_tunnel(e):
		return {}
	var mouths = _owned_mouths(e.owner)
	if mouths.size() < 2:
		return {}
	var here = tile_of_pos(e.x, e.y)
	var start_region = _tile_region(here.x, here.y, e.owner)
	var goal_region = _tile_region(dest.x, dest.y, e.owner)
	if start_region == 0 or goal_region == 0 or start_region == goal_region:
		return {}
	var enter = null
	var enter_d = 1 << 30
	var exit_m = null
	var exit_d = 1 << 30
	for mouth in mouths:
		var region = _mouth_region(mouth, e.owner)
		if region == start_region:
			var d = MathU.octile(here.x, here.y, mouth.tile_x, mouth.tile_y)
			if enter == null or d < enter_d or (d == enter_d and mouth.id < enter.id):
				enter = mouth
				enter_d = d
		if region == goal_region:
			var d2 = MathU.octile(dest.x, dest.y, mouth.tile_x, mouth.tile_y)
			if exit_m == null or d2 < exit_d or (d2 == exit_d and mouth.id < exit_m.id):
				exit_m = mouth
				exit_d = d2
	if enter == null or exit_m == null or enter.id == exit_m.id:
		return {}
	return {"enter": enter, "exit": exit_m}


func preview_tunnel_entries(unit_ids: Array, click: Vector2i, owner: int) -> Array:
	var planned = plan_group_goals(unit_ids, click, owner)
	var seen = {}
	var out: Array = []
	for row in planned:
		var e = entity_by_id(int(row[0]))
		if e == null:
			continue
		var route = tunnel_route_for(e, Vector2i(int(row[1]), int(row[2])))
		if route.is_empty():
			continue
		var mouth: SimEntity = route["enter"]
		if seen.has(mouth.id):
			continue
		seen[mouth.id] = true
		out.append(mouth.id)
	return out


func _begin_tunnel_route(e: SimEntity, dest: Vector2i, resume_order: int, resume_target: int) -> bool:
	var route = tunnel_route_for(e, dest)
	if route.is_empty():
		return false
	var enter: SimEntity = route["enter"]
	var exit_m: SimEntity = route["exit"]
	e.tunnel_resume_order = resume_order
	e.tunnel_resume_tx = dest.x
	e.tunnel_resume_ty = dest.y
	e.tunnel_resume_target = resume_target
	_order_enter_tunnel(e, enter, exit_m.id)
	var approach = Vector2i(e.dest_tx, e.dest_ty)
	if not _adjacent_to_rect(approach.x, approach.y, enter.tile_x, enter.tile_y, enter.fw, enter.fh):
		var near = _nearest_mouth_tile(enter, e)
		e.dest_tx = near.x
		e.dest_ty = near.y
		e.path = _path(tile_of_pos(e.x, e.y), near, e.owner)
		e.path_i = 0
	return true


func _entity_goal_tile(target: SimEntity) -> Vector2i:
	if target == null:
		return Vector2i(-1, -1)
	if target.kind == SimEntity.Kind.UNIT:
		return tile_of_pos(target.x, target.y)
	var tiles = _adjacent_walkable(target.tile_x, target.tile_y, target.fw, target.fh)
	if not tiles.is_empty():
		return tiles[0]
	return Vector2i(target.tile_x, target.tile_y)


func _begin_tunnel_to_entity(e: SimEntity, target: SimEntity) -> bool:
	if e == null or target == null or not can_use_tunnel(e):
		return false
	if e.tunnel_enter_id != 0 or e.in_tunnel:
		return false
	var dest = _entity_goal_tile(target)
	if dest.x < 0:
		return false
	return _begin_tunnel_route(e, dest, e.order, target.id)


func _resume_after_tunnel(e: SimEntity) -> void:
	var order = e.tunnel_resume_order
	var tx = e.tunnel_resume_tx
	var ty = e.tunnel_resume_ty
	var target_id = e.tunnel_resume_target
	_clear_tunnel_resume(e)
	if order == 0:
		return
	if order == SimEntity.Order.GATHER or order == SimEntity.Order.RETURN or order == SimEntity.Order.BUILD or order == SimEntity.Order.REPAIR:
		e.order = order
		e.target_id = target_id
		e.path = []
		e.path_i = 0
		return
	if tx < 0 or ty < 0:
		return
	e.order = order
	e.dest_tx = tx
	e.dest_ty = ty
	e.target_id = 0
	e.arrive_r = 0
	e.repath_tries = 0
	e.stuck_for = 0
	e.best_dist = 1 << 20
	var here = tile_of_pos(e.x, e.y)
	var dest = Vector2i(tx, ty)
	if here == dest:
		e.path = []
		e.path_i = 0
		return
	if _begin_tunnel_route(e, dest, order, 0):
		return
	e.path = _path(here, dest, e.owner)
	e.path_i = 0

