class_name EasyAI
extends RefCounted

## Reactive skirmish opponent. It only reads the sim and submits commands.
## Numbers come from data/ai.json so difficulty is a data knob.

var _build_marks: Dictionary = {}


func on_tick(sim) -> void:
	var profile = sim.lib.ai_profiles.get(sim.ai_profile, {})
	if profile.is_empty():
		return
	var every = int(profile.get("think_every", 40))
	if sim.tick % every != 1:
		return
	for p in sim.players:
		if not p.is_ai or p.defeated:
			continue
		_economy(sim, p.id, profile)
		_build(sim, p.id, profile)
		_train(sim, p.id, profile)
		_scout(sim, p.id, profile)
		_fight(sim, p.id, profile)


func _economy(sim, pid: int, profile: Dictionary) -> void:
	var pause = int(profile.get("gather_pause", 0))
	if pause > 0 and (sim.tick / pause) % 2 == 1:
		return
	var idle: Array = []
	var gold_n = 0
	var wood_n = 0
	var stone_n = 0
	for id in sim.units_with_role(pid, "worker"):
		var e = sim.entity_by_id(id)
		if e.order == SimEntity.Order.BUILD:
			continue
		if e.order == SimEntity.Order.GATHER or e.order == SimEntity.Order.RETURN:
			var node = sim.entity_by_id(e.resume_id if e.resume_id != 0 else e.target_id)
			if node == null:
				idle.append(id)
			elif node.resource_type == SimConst.RES_GOLD:
				gold_n += 1
			elif node.resource_type == SimConst.RES_STONE:
				stone_n += 1
			else:
				wood_n += 1
		elif e.order == SimEntity.Order.IDLE:
			idle.append(id)
	var hall = _hall(sim, pid)
	if hall == null:
		return
	var hx = hall.x
	var hy = hall.y
	var mine = sim.nearest_resource_id(hx, hy, SimConst.RES_GOLD)
	var tree = sim.nearest_resource_id(hx, hy, SimConst.RES_TIMBER)
	var rock = sim.nearest_resource_id(hx, hy, SimConst.RES_STONE)
	var need_g = int(profile.get("gold_workers", 2)) - gold_n
	var need_s = int(profile.get("stone_workers", 1)) - stone_n
	var need_w = int(profile.get("timber_workers", 2)) - wood_n
	var reserve = 2
	var used = 0
	for id in idle:
		if idle.size() - used <= reserve:
			break
		used += 1
		if need_g > 0 and mine != 0:
			sim.issue(pid, SimCommand.Type.GATHER, [id], mine, 0, 0, "")
			need_g -= 1
		elif need_s > 0 and rock != 0:
			sim.issue(pid, SimCommand.Type.GATHER, [id], rock, 0, 0, "")
			need_s -= 1
		elif need_w > 0 and tree != 0:
			sim.issue(pid, SimCommand.Type.GATHER, [id], tree, 0, 0, "")
			need_w -= 1


func _build(sim, pid: int, profile: Dictionary) -> void:
	if sim.pending_command_count(pid, SimCommand.Type.BUILD) + sim.pending_command_count(pid, SimCommand.Type.UPGRADE) >= int(profile.get("max_parallel", 2)):
		return
	_resume_unfinished(sim, pid)
	var faction = sim.lib.faction(sim.players[pid].faction)
	if faction == null:
		return
	var hall = _hall(sim, pid)
	if hall == null:
		var hid = str(faction.buildings_by_role.get("town_hall", ""))
		if hid != "" and sim.can_afford_building(pid, hid):
			_try_place(sim, pid, hid, 8, 8)
		return
	var steps = ["farm", "barracks", "storehouse", "keep", "blacksmith", "siege", "palisade", "watchtower", "archery", "arrow_tower", "stable"]
	if bool(profile.get("t1_only", false)):
		steps = ["farm", "barracks", "palisade", "watchtower", "archery"]
	for role in steps:
		var bid = str(faction.buildings_by_role.get(role, ""))
		if bid == "":
			continue
		var data = sim.lib.building(bid)
		if data == null:
			continue
		if bool(profile.get("no_siege", false)) and role == "siege":
			continue
		if role == "keep":
			if bool(profile.get("t1_only", false)):
				continue
			if _try_upgrade(sim, pid, data):
				return
			if sim.player_tier(pid) < 2 and not _upgrade_started(sim, pid, "town_hall"):
				return
			continue
		if data.upgrade_of != "":
			if _try_upgrade(sim, pid, data):
				return
			continue
		var have = sim.count_buildings_role(pid, role)
		var want = 1
		if role == "farm":
			want = 2 if sim.supply_of(pid) + 2 >= sim.supply_cap_of(pid) else 1
		if role == "palisade":
			want = 4
		var mark = str(pid) + ":" + role
		if bool(profile.get("no_rebuild", false)) and int(_build_marks.get(mark, 0)) >= want:
			continue
		if have >= want:
			continue
		if not sim._requirements_met(pid, data) or not sim.can_afford_building(pid, bid):
			return
		if _hold_timber_for_siege(sim, pid, faction, data.timber):
			return
		if not bool(profile.get("no_siege", false)) and sim.completed_ids_with_role(pid, "siege").size() > 0 and sim.count_role(pid, "siege") + sim.queued_role(pid, "siege") < 1 and sim.players[pid].gold - data.gold < 120:
			return
		var toward_enemy = role == "palisade" or role == "watchtower"
		if _try_place(sim, pid, bid, 7 if role != "palisade" else 4, 4 if role == "palisade" else 6, toward_enemy):
			return


func _try_upgrade(sim, pid: int, data) -> bool:
	var bases = sim.buildings_with_role(pid, data.upgrade_of)
	for id in bases:
		var b = sim.entity_by_id(id)
		if b == null or not b.complete or b.upgrade_to != "":
			continue
		if not sim._requirements_met(pid, data):
			return false
		if not sim.can_afford_building(pid, data.id):
			return false
		sim.issue(pid, SimCommand.Type.UPGRADE, [id], 0, 0, 0, data.id)
		return true
	return false


func _try_place(sim, pid: int, building_id: String, rings: int, gap: int, toward_enemy: bool = false) -> bool:
	var data = sim.lib.building(building_id)
	if data == null or not sim._requirements_met(pid, data) or not sim.can_afford_building(pid, building_id):
		return false
	var hall = _hall(sim, pid)
	var ox = 8
	var oy = 8
	if hall != null:
		ox = hall.tile_x + hall.fw / 2
		oy = hall.tile_y + hall.fh / 2
	var worker = _builder(sim, pid)
	if worker == 0:
		return false
	var home_x = 12 if pid == 0 else sim.map_w - 12
	var home_y = sim.map_h - 12 if pid == 0 else 12
	var best_x = -1
	var best_y = -1
	var best_s = 1 << 30
	for r in range(gap, gap + rings):
		for y in range(oy - r, oy + r + 1):
			for x in range(ox - r, ox + r + 1):
				if absi(x - ox) != r and absi(y - oy) != r:
					continue
				if x < 2 or y < 2 or x + data.fw > sim.map_w - 2 or y + data.fh > sim.map_h - 2:
					continue
				if not sim.can_place(pid, building_id, x, y):
					continue
				if not _reachable(sim, worker, x, y, data.fw, data.fh, pid):
					continue
				var score = absi(x - home_x) + absi(y - home_y)
				if toward_enemy:
					score = -score
				if score < best_s or (score == best_s and (y < best_y or (y == best_y and x < best_x))):
					best_s = score
					best_x = x
					best_y = y
	if best_x < 0:
		return false
	sim.issue(pid, SimCommand.Type.BUILD, [worker], 0, best_x, best_y, building_id)
	var placed = str(pid) + ":" + str(data.role)
	_build_marks[placed] = int(_build_marks.get(placed, 0)) + 1
	return true


func _resume_unfinished(sim, pid: int) -> void:
	for id in sim.units_with_role(pid, "worker"):
		var w = sim.entity_by_id(id)
		if w != null and w.order == SimEntity.Order.BUILD:
			return
	for e in sim.entities:
		if not e.alive or e.owner != pid or e.kind != SimEntity.Kind.BUILDING or e.complete:
			continue
		var worker = _builder(sim, pid)
		if worker == 0:
			return
		sim.issue(pid, SimCommand.Type.BUILD, [worker], e.id, 0, 0, "")
		return


func _reachable(sim, worker_id: int, tx: int, ty: int, fw: int, fh: int, pid: int) -> bool:
	var worker = sim.entity_by_id(worker_id)
	if worker == null:
		return false
	var here = sim.tile_of_pos(worker.x, worker.y)
	var tiles = sim._adjacent_walkable(tx, ty, fw, fh)
	for t in tiles:
		if t == here:
			return true
		if not sim._path(here, t, pid).is_empty():
			return true
	return false


func _hold_timber_for_siege(sim, pid: int, faction, cost: int) -> bool:
	if sim.completed_ids_with_role(pid, "siege").is_empty():
		return false
	if sim.count_role(pid, "siege") + sim.queued_role(pid, "siege") > 0:
		return false
	return sim.players[pid].timber - cost < 80


func _upgrade_started(sim, pid: int, role: String) -> bool:
	for id in sim.buildings_with_role(pid, role):
		var b = sim.entity_by_id(id)
		if b != null and b.upgrade_to != "":
			return true
	return false


func _train(sim, pid: int, profile: Dictionary) -> void:
	if sim.pending_command_count(pid, SimCommand.Type.TRAIN) > 0:
		return
	var faction = sim.lib.faction(sim.players[pid].faction)
	if faction == null:
		return
	if sim.player_tier(pid) < 2 and not _upgrade_started(sim, pid, "town_hall"):
		var keep_id = str(faction.buildings_by_role.get("keep", ""))
		var keep = sim.lib.building(keep_id) if keep_id != "" else null
		if keep != null and sim.players[pid].gold < keep.gold:
			return
	var siege_id = str(faction.buildings_by_role.get("siege", ""))
	var siege_b = sim.lib.building(siege_id) if siege_id != "" else null
	if bool(profile.get("no_siege", false)):
		siege_b = null
	if siege_b != null and sim.completed_ids_with_role(pid, "siege").is_empty() and sim.players[pid].timber < siege_b.timber:
		return
	var enemy = _enemy_counts(sim, pid)
	var pike = sim.count_role(pid, "pike") + sim.queued_role(pid, "pike")
	var infantry = sim.count_role(pid, "infantry") + sim.queued_role(pid, "infantry")
	var ranged = sim.count_role(pid, "ranged") + sim.queued_role(pid, "ranged")
	var siege = sim.count_role(pid, "siege") + sim.queued_role(pid, "siege")
	var wants: Array = []
	if not bool(profile.get("no_siege", false)) and siege < 1 and sim.player_tier(pid) >= 2:
		wants.append("siege")
	if int(enemy.get("cavalry", 0)) > pike:
		wants.append("pike")
	if infantry < 2:
		wants.append("infantry")
	if ranged < infantry:
		wants.append("ranged")
	if pike < 1:
		wants.append("pike")
	wants.append("infantry")
	var role_of_building = {"infantry": "barracks", "pike": "barracks", "ranged": "archery", "siege": "siege", "cavalry": "stable"}
	for want in wants:
		if want != "siege" and siege < 1 and sim.player_tier(pid) >= 2 and sim.players[pid].gold < 200:
			continue
		var brole = str(role_of_building.get(want, "barracks"))
		var bids = sim.completed_ids_with_role(pid, brole)
		if bids.is_empty():
			continue
		var uid = str(faction.units_by_role.get(want, ""))
		if want == "siege":
			uid = _siege_choice(faction, enemy)
		if bool(profile.get("t1_only", false)):
			var udata = sim.lib.unit(uid)
			if udata != null and udata.tier > 1:
				continue
		if uid == "":
			continue
		var hall_id = int(bids[0])
		if sim.queue_len(hall_id) >= 2:
			continue
		if sim.train_block_reason(hall_id, uid) == "":
			sim.issue(pid, SimCommand.Type.TRAIN, [hall_id], 0, 0, 0, uid)
			return


func _siege_choice(faction, enemy: Dictionary) -> String:
	var hall = str(faction.town_hall)
	var race = "human"
	if hall.begins_with("orc"):
		race = "orc"
	elif hall.begins_with("elf"):
		race = "elf"
	elif hall.begins_with("dwarf"):
		race = "dwarf"
	elif hall.begins_with("goblin"):
		race = "goblin"
	var bomb = int(enemy.get("building", 0)) > 3
	if race == "orc":
		return "orc_rock_hurler" if bomb else "orc_spike_launcher"
	if race == "elf":
		return "elf_thornspitter" if bomb else "elf_glaive_thrower"
	if race == "dwarf":
		return "dwarf_trebuchet" if bomb else "dwarf_battery"
	if race == "goblin":
		return "goblin_junk_lobber" if bomb else "goblin_repeater"
	return "human_mangonel" if bomb else "human_ballista"


func _scout(sim, pid: int, profile: Dictionary) -> void:
	if sim.sandbox:
		return
	if sim.tick < int(profile.get("scout_at", 280)):
		return
	if sim.tick > int(profile.get("scout_at", 280)) + int(profile.get("think_every", 40)):
		return
	var ids = sim.units_with_role(pid, "infantry")
	if ids.is_empty():
		ids = sim.units_with_role(pid, "worker")
	if ids.is_empty():
		return
	sim.issue(pid, SimCommand.Type.ATTACK_MOVE, [ids[0]], 0, sim.map_w / 2, sim.map_h / 2, "")


func _fight(sim, pid: int, profile: Dictionary) -> void:
	if sim.sandbox:
		return
	var hall = _hall(sim, pid)
	var army = _army(sim, pid)
	if army.is_empty():
		return
	army.sort()
	if hall != null and sim.tick >= int(profile.get("first_attack", 0)):
		var threat = _nearest_threat(sim, pid, hall.x, hall.y, 12 * 1024, bool(profile.get("no_focus_workers", false)))
		if threat != null:
			_issue_line(sim, pid, army, threat.x / SimConst.FP, threat.y / SimConst.FP, profile)
			return
	if sim.tick < int(profile.get("first_attack", 0)):
		return
	var have = army.size()
	if have < int(profile.get("army_before_attack", 5)):
		return
	if sim.tick % int(profile.get("attack_every", 450)) > int(profile.get("think_every", 40)):
		return
	var enemy = _enemy_hall(sim, pid)
	if enemy == null:
		return
	var wave = int(profile.get("wave_size", 0))
	if wave > 0 and army.size() > wave:
		army = army.slice(0, wave)
	_issue_line(sim, pid, army, enemy.tile_x + 1, enemy.tile_y + 1, profile)


func order_attack(sim, pid: int, tx: int, ty: int) -> void:
	var army = _army(sim, pid)
	if army.is_empty():
		return
	army.sort()
	var profile = sim.lib.ai_profiles.get(sim.ai_profile, {})
	_issue_line(sim, pid, army, tx, ty, profile)


func order_hold(sim, pid: int) -> void:
	var hall = _hall(sim, pid)
	var army = _army(sim, pid)
	if hall == null or army.is_empty():
		return
	army.sort()
	var base_x = hall.tile_x + hall.fw + 1
	var base_y = hall.tile_y + hall.fh
	for i in army.size():
		var sx = clampi(base_x + i, 1, sim.map_w - 2)
		var sy = clampi(base_y, 1, sim.map_h - 2)
		sim.issue(pid, SimCommand.Type.MOVE, [army[i]], 0, sx, sy, "")


func _issue_line(sim, pid: int, army: Array, tx: int, ty: int, profile: Dictionary) -> void:
	var hall = _hall(sim, pid)
	var ox = tx
	var oy = ty
	if hall != null:
		ox = hall.tile_x + hall.fw / 2
		oy = hall.tile_y + hall.fh / 2
	var dx = tx - ox
	var dy = ty - oy
	var adx = absi(dx)
	var ady = absi(dy)
	var px = -1 if dy >= 0 else 1
	var py = 1 if dx >= 0 else -1
	if adx < ady:
		px = 1 if dy >= 0 else -1
		py = 0
	else:
		px = 0
		py = 1 if dx >= 0 else -1
	var gap = int(profile.get("line_spacing", 2))
	if gap < 1:
		gap = 1
	var n = army.size()
	var mid = n / 2
	for i in n:
		var slot_x = tx + px * (i - mid) * gap
		var slot_y = ty + py * (i - mid) * gap
		slot_x = clampi(slot_x, 1, sim.map_w - 2)
		slot_y = clampi(slot_y, 1, sim.map_h - 2)
		sim.issue(pid, SimCommand.Type.ATTACK_MOVE, [army[i]], 0, slot_x, slot_y, "")


func _army(sim, pid: int) -> Array:
	var ids: Array = []
	for role in ["infantry", "pike", "ranged", "cavalry", "siege", "elite", "caster"]:
		ids.append_array(sim.units_with_role(pid, role))
	return ids


func _builder(sim, pid: int) -> int:
	for id in sim.units_with_role(pid, "worker"):
		var e = sim.entity_by_id(id)
		if e.order == SimEntity.Order.IDLE:
			return id
	return 0


func _hall(sim, pid: int):
	for role in ["citadel", "keep", "town_hall"]:
		var ids = sim.buildings_with_role(pid, role)
		if not ids.is_empty():
			return sim.entity_by_id(ids[0])
	return null


func _enemy_hall(sim, pid: int):
	for p in sim.players:
		if p.id == pid or p.defeated:
			continue
		var hall = _hall(sim, p.id)
		if hall != null:
			return hall
	return null


func _nearest_threat(sim, pid: int, x: int, y: int, reach2: int, ignore_workers: bool = false):
	var best = null
	var best_d = reach2
	for e in sim.entities:
		if not e.alive or e.owner == pid or e.owner < 0 or e.kind != SimEntity.Kind.UNIT:
			continue
		if ignore_workers and e.role == "worker":
			continue
		var dx = e.x - x
		var dy = e.y - y
		var d = dx * dx + dy * dy
		if d < best_d or (best != null and d == best_d and e.id < best.id):
			best = e
			best_d = d
	return best


func _enemy_counts(sim, pid: int) -> Dictionary:
	var counts = {"cavalry": 0, "building": 0, "siege": 0}
	for e in sim.entities:
		if not e.alive or e.owner == pid or e.owner < 0:
			continue
		if e.kind == SimEntity.Kind.BUILDING:
			counts["building"] = int(counts["building"]) + 1
		elif e.role == "cavalry":
			counts["cavalry"] = int(counts["cavalry"]) + 1
		elif e.role == "siege":
			counts["siege"] = int(counts["siege"]) + 1
	return counts
