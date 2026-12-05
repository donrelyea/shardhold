class_name OrcAI
extends RefCounted

## Scripted opponent. It only reads the sim and submits the same commands a player would.

func on_tick(sim) -> void:
	var player = 1
	if sim.players.size() < 2:
		return
	var reserved = 0
	if sim.tick % 40 == 1:
		reserved = _ensure_barracks(sim, player)
		_assign_idle(sim, player, reserved)
	if sim.tick % 40 == 15:
		_train(sim, player)
	if sim.tick >= 500 and sim.tick % 250 == 20:
		_attack(sim, player)


func _assign_idle(sim, player: int, reserved: int) -> void:
	var idle: Array = []
	var gold_n = 0
	for id in sim.units_with_role(player, "worker"):
		if id == reserved:
			continue
		var e = sim.entity_by_id(id)
		if e.order == SimEntity.Order.GATHER or e.order == SimEntity.Order.RETURN:
			var node = sim.entity_by_id(e.resume_id if e.resume_id != 0 else e.target_id)
			if node != null and node.resource_type == SimConst.RES_GOLD:
				gold_n += 1
		elif e.order == SimEntity.Order.IDLE:
			idle.append(id)
	if idle.is_empty():
		return
	var hall = sim.town_hall(player)
	if hall == null:
		return
	var hx = hall.tile_x * SimConst.FP + hall.fw * SimConst.FP / 2
	var hy = hall.tile_y * SimConst.FP + hall.fh * SimConst.FP / 2
	var mine = sim.nearest_resource_id(hx, hy, SimConst.RES_GOLD)
	var tree = sim.nearest_resource_id(hx, hy, SimConst.RES_TIMBER)
	var need_gold = 2 - gold_n
	if need_gold < 0:
		need_gold = 0
	var assigned_gold = 0
	for id in idle:
		if assigned_gold < need_gold and mine != 0:
			sim.issue(player, SimCommand.Type.GATHER, [id], mine, 0, 0, "")
			assigned_gold += 1
		elif tree != 0:
			sim.issue(player, SimCommand.Type.GATHER, [id], tree, 0, 0, "")


func _ensure_barracks(sim, player: int) -> int:
	if sim.pending_command_count(player, SimCommand.Type.BUILD) > 0:
		return 0
	var halls = sim.buildings_with_role(player, "barracks")
	var faction = sim.lib.faction(sim.players[player].faction)
	if faction == null:
		return 0
	if halls.is_empty():
		var hall = sim.town_hall(player)
		if hall == null:
			return 0
		var worker = _pick_worker(sim, player)
		if worker == 0:
			return 0
		if not sim.can_afford_building(player, faction.barracks):
			return 0
		for spot in _spots(hall.tile_x, hall.tile_y):
			if sim.can_place(player, faction.barracks, spot.x, spot.y):
				sim.issue(player, SimCommand.Type.BUILD, [worker], 0, spot.x, spot.y, faction.barracks)
				return worker
		return 0
	for id in halls:
		var b = sim.entity_by_id(id)
		if b.complete:
			continue
		if sim.count_order_target(player, SimEntity.Order.BUILD, id) > 0:
			continue
		var worker = _pick_worker(sim, player)
		if worker == 0:
			return 0
		sim.issue(player, SimCommand.Type.BUILD, [worker], id, 0, 0, "")
		return worker
	return 0


func _train(sim, player: int) -> void:
	if sim.pending_command_count(player, SimCommand.Type.TRAIN) > 0:
		return
	var faction = sim.lib.faction(sim.players[player].faction)
	if faction == null:
		return
	var yards = sim.completed_ids_with_role(player, "barracks")
	if yards.is_empty():
		return
	var yard = int(yards[0])
	if sim.queue_len(yard) >= 2:
		return
	var melee = sim.count_role(player, "melee") + sim.queued_role(player, "melee")
	var ranged = sim.count_role(player, "ranged") + sim.queued_role(player, "ranged")
	if melee + ranged < 5:
		var want: String = faction.melee if melee <= ranged else faction.ranged
		if _can_queue(sim, player, yard, want):
			sim.issue(player, SimCommand.Type.TRAIN, [yard], 0, 0, 0, want)
			return
	var workers = sim.count_role(player, "worker") + sim.queued_role(player, "worker")
	if workers < 4:
		var halls = sim.completed_ids_with_role(player, "town_hall")
		if halls.is_empty():
			return
		var hall = int(halls[0])
		if sim.queue_len(hall) >= 1:
			return
		if _can_queue(sim, player, hall, faction.worker):
			sim.issue(player, SimCommand.Type.TRAIN, [hall], 0, 0, 0, faction.worker)


func _attack(sim, player: int) -> void:
	var ids: Array = []
	ids.append_array(sim.units_with_role(player, "melee"))
	ids.append_array(sim.units_with_role(player, "ranged"))
	if ids.size() < 3:
		return
	var enemy = 0 if player == 1 else 1
	var hall = sim.town_hall(enemy)
	if hall == null:
		return
	var tx = hall.tile_x + hall.fw / 2
	var ty = hall.tile_y + hall.fh / 2
	sim.issue(player, SimCommand.Type.ATTACK_MOVE, ids, 0, tx, ty, "")


func _can_queue(sim, player: int, building_id: int, unit_id: String) -> bool:
	return sim.train_block_reason(building_id, unit_id) == ""


func _pick_worker(sim, player: int) -> int:
	var idle = 0
	var gather = 0
	for id in sim.units_with_role(player, "worker"):
		var e = sim.entity_by_id(id)
		if e.order == SimEntity.Order.IDLE:
			idle = id
		elif e.order == SimEntity.Order.GATHER or e.order == SimEntity.Order.RETURN:
			gather = id
	if idle != 0:
		return idle
	return gather


func _spots(hx: int, hy: int) -> Array:
	return [
		Vector2i(hx - 5, hy),
		Vector2i(hx + 5, hy),
		Vector2i(hx, hy + 5),
		Vector2i(hx - 5, hy + 4),
		Vector2i(hx + 4, hy + 4),
	]
