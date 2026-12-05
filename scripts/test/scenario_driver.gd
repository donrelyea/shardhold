class_name ScenarioDriver
extends RefCounted

## Scripted human orders for the determinism match and the demo camera run.
## Decisions are a pure function of tick plus sim state, so two live runs match.

var _build_worker: int = 0


func before(sim) -> void:
	var player = 0
	if sim.players.is_empty():
		return
	if sim.tick == 0:
		_gather(sim, player)
	if sim.tick % 40 == 0:
		var reserved = _ensure_barracks(sim, player)
		_gather_idle(sim, player, reserved)
	if sim.tick % 40 == 20:
		_train(sim, player)
	if sim.tick >= 700 and sim.tick % 300 == 10:
		_attack(sim, player)


func _gather(sim, player: int) -> void:
	var workers: Array = sim.units_with_role(player, "worker")
	if workers.is_empty():
		return
	var hall = sim.town_hall(player)
	if hall == null:
		return
	var hx = hall.tile_x * SimConst.FP + hall.fw * SimConst.FP / 2
	var hy = hall.tile_y * SimConst.FP + hall.fh * SimConst.FP / 2
	var mine = sim.nearest_resource_id(hx, hy, SimConst.RES_GOLD)
	var tree = sim.nearest_resource_id(hx, hy, SimConst.RES_TIMBER)
	if workers.size() >= 2 and mine != 0:
		sim.issue(player, SimCommand.Type.GATHER, [workers[0], workers[1]], mine, 0, 0, "")
	elif mine != 0:
		sim.issue(player, SimCommand.Type.GATHER, [workers[0]], mine, 0, 0, "")
	if workers.size() >= 3 and tree != 0:
		sim.issue(player, SimCommand.Type.GATHER, [workers[2]], tree, 0, 0, "")


func _gather_idle(sim, player: int, reserved: int) -> void:
	var mine = 0
	var tree = 0
	var hall = sim.town_hall(player)
	if hall != null:
		var hx = hall.tile_x * SimConst.FP + hall.fw * SimConst.FP / 2
		var hy = hall.tile_y * SimConst.FP + hall.fh * SimConst.FP / 2
		mine = sim.nearest_resource_id(hx, hy, SimConst.RES_GOLD)
		tree = sim.nearest_resource_id(hx, hy, SimConst.RES_TIMBER)
	var gold_n = 0
	var idle: Array = []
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
	var need = 2 - gold_n
	if need < 0:
		need = 0
	var n = 0
	for id in idle:
		if n < need and mine != 0:
			sim.issue(player, SimCommand.Type.GATHER, [id], mine, 0, 0, "")
			n += 1
		elif tree != 0:
			sim.issue(player, SimCommand.Type.GATHER, [id], tree, 0, 0, "")


func _ensure_barracks(sim, player: int) -> int:
	if sim.pending_command_count(player, SimCommand.Type.BUILD) > 0:
		return _build_worker
	var faction = sim.lib.faction(sim.players[player].faction)
	var yards: Array = sim.buildings_with_role(player, "barracks")
	if yards.is_empty():
		var hall = sim.town_hall(player)
		if hall == null or faction == null:
			return 0
		var worker = _pick_worker(sim, player)
		if worker == 0 or not sim.can_afford_building(player, faction.barracks):
			return 0
		for spot in [Vector2i(hall.tile_x + 5, hall.tile_y), Vector2i(hall.tile_x + 5, hall.tile_y + 4), Vector2i(hall.tile_x - 4, hall.tile_y)]:
			if sim.can_place(player, faction.barracks, spot.x, spot.y):
				sim.issue(player, SimCommand.Type.BUILD, [worker], 0, spot.x, spot.y, faction.barracks)
				_build_worker = worker
				return worker
		return 0
	for id in yards:
		var b = sim.entity_by_id(id)
		if b.complete:
			continue
		if sim.count_order_target(player, SimEntity.Order.BUILD, id) > 0:
			return 0
		var worker = _pick_worker(sim, player)
		if worker == 0:
			return 0
		sim.issue(player, SimCommand.Type.BUILD, [worker], id, 0, 0, "")
		_build_worker = worker
		return worker
	_build_worker = 0
	return 0


func _train(sim, player: int) -> void:
	if sim.pending_command_count(player, SimCommand.Type.TRAIN) > 0:
		return
	var faction = sim.lib.faction(sim.players[player].faction)
	var yards: Array = sim.completed_ids_with_role(player, "barracks")
	if yards.is_empty() or faction == null:
		return
	var yard = int(yards[0])
	if sim.queue_len(yard) >= 2:
		return
	var melee = sim.count_role(player, "melee") + sim.queued_role(player, "melee")
	var ranged = sim.count_role(player, "ranged") + sim.queued_role(player, "ranged")
	var want = ""
	if melee < 3:
		want = faction.melee
	elif ranged < 2:
		want = faction.ranged
	else:
		return
	if sim.train_block_reason(yard, want) == "":
		sim.issue(player, SimCommand.Type.TRAIN, [yard], 0, 0, 0, want)


func _attack(sim, player: int) -> void:
	var ids: Array = []
	ids.append_array(sim.units_with_role(player, "melee"))
	ids.append_array(sim.units_with_role(player, "ranged"))
	if ids.is_empty():
		return
	var hall = sim.town_hall(1)
	if hall == null:
		return
	sim.issue(player, SimCommand.Type.ATTACK_MOVE, ids, 0, hall.tile_x + 1, hall.tile_y + 1, "")


func _pick_worker(sim, player: int) -> int:
	var idle = 0
	var any = 0
	for id in sim.units_with_role(player, "worker"):
		any = id
		var e = sim.entity_by_id(id)
		if e.order == SimEntity.Order.IDLE:
			idle = id
	if idle != 0:
		return idle
	return any
