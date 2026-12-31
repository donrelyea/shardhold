class_name FormationTest
extends RefCounted

## Group-move slots run front to back: melee, archers, casters and ranged
## siege, healers, then workers. Ties break on unit id.

const SEED := 12345

var failures: Array = []


func run() -> int:
	failures = []
	print("Shardhold formation test")
	_check_ranks()
	_check_human_line()
	_check_orc_line()
	_check_id_tie_break()
	_check_repeatable()
	_check_infantry_first_deploy()
	_check_ranged_only_deploys_now()
	_check_reorder_cancels_wait()
	_check_dead_infantry_does_not_deadlock()
	_check_back_row_keeps_marching()
	if failures.is_empty():
		print("FORMATION PASS")
		return 0
	for item in failures:
		print("FAIL ", item)
	print("FORMATION FAIL %d" % failures.size())
	return 1


func _check_ranks() -> void:
	var sim = _fresh()
	var cases = [
		["human_shieldman", 0],
		["human_halberdier", 0],
		["human_knight", 0],
		["human_bannerguard", 0],
		["human_battering_ram", 0],
		["human_longbowman", 1],
		["human_battlemage", 2],
		["human_mangonel", 2],
		["human_ballista", 2],
		["human_cleric", 3],
		["human_peasant", 4],
		["orc_ravager", 0],
		["orc_spearbiter", 0],
		["orc_boar_rider", 0],
		["orc_ogre_brute", 0],
		["orc_skullram", 0],
		["orc_axe_thrower", 1],
		["orc_bone_shaman", 2],
		["orc_rock_hurler", 2],
		["orc_spike_launcher", 2],
		["orc_war_drummer", 3],
		["orc_drudge", 4],
	]
	var y = 8
	for row in cases:
		var unit = sim.debug_spawn(0, str(row[0]), 8, y)
		_check(unit != null, "spawn " + str(row[0]))
		if unit != null:
			_check(sim.formation_rank(unit) == int(row[1]), "%s rank %d expected %d" % [row[0], sim.formation_rank(unit), int(row[1])])
			_check(sim.is_back_rank(unit) == (int(row[1]) > 0), str(row[0]) + " back-rank flag")
		y += 1
		if y > 40:
			y = 8


func _check_human_line() -> void:
	var sim = _fresh()
	var ids: Array = []
	ids.append(sim.debug_spawn(0, "human_peasant", 6, 18).id)
	ids.append(sim.debug_spawn(0, "human_cleric", 6, 19).id)
	ids.append(sim.debug_spawn(0, "human_battlemage", 6, 20).id)
	ids.append(sim.debug_spawn(0, "human_ballista", 6, 21).id)
	ids.append(sim.debug_spawn(0, "human_longbowman", 7, 19).id)
	ids.append(sim.debug_spawn(0, "human_knight", 8, 20).id)
	ids.append(sim.debug_spawn(0, "human_shieldman", 8, 21).id)
	ids.append(sim.debug_spawn(0, "human_halberdier", 8, 22).id)
	_check_front_to_back(sim, ids, Vector2i(24, 20), "human")


func _check_orc_line() -> void:
	var sim = _fresh()
	var ids: Array = []
	ids.append(sim.debug_spawn(0, "orc_drudge", 6, 18).id)
	ids.append(sim.debug_spawn(0, "orc_war_drummer", 6, 19).id)
	ids.append(sim.debug_spawn(0, "orc_bone_shaman", 6, 20).id)
	ids.append(sim.debug_spawn(0, "orc_rock_hurler", 6, 21).id)
	ids.append(sim.debug_spawn(0, "orc_axe_thrower", 7, 19).id)
	ids.append(sim.debug_spawn(0, "orc_boar_rider", 8, 20).id)
	ids.append(sim.debug_spawn(0, "orc_ravager", 8, 21).id)
	ids.append(sim.debug_spawn(0, "orc_spearbiter", 8, 22).id)
	_check_front_to_back(sim, ids, Vector2i(24, 20), "orc")


func _check_id_tie_break() -> void:
	var sim = _fresh()
	var a = sim.debug_spawn(0, "human_shieldman", 10, 20)
	var b = sim.debug_spawn(0, "human_shieldman", 10, 21)
	var c = sim.debug_spawn(0, "human_knight", 10, 22)
	_check(a.id < b.id and b.id < c.id, "spawn ids increase")
	_check(sim._formation_before(a, b), "same rank sorts by id")
	_check(not sim._formation_before(b, a), "same rank does not reverse id")
	var mage = sim.debug_spawn(0, "human_battlemage", 9, 20)
	_check(sim._formation_before(a, mage), "melee sorts ahead of a caster")
	var peasant = sim.debug_spawn(0, "human_peasant", 9, 21)
	var cleric = sim.debug_spawn(0, "human_cleric", 9, 22)
	_check(sim._formation_before(cleric, peasant), "clerics sort ahead of peasants")


func _check_repeatable() -> void:
	var sim = _fresh()
	var ids: Array = []
	ids.append(sim.debug_spawn(0, "human_peasant", 8, 18).id)
	ids.append(sim.debug_spawn(0, "human_cleric", 8, 19).id)
	ids.append(sim.debug_spawn(0, "human_longbowman", 8, 20).id)
	ids.append(sim.debug_spawn(0, "human_shieldman", 8, 21).id)
	var click = Vector2i(22, 20)
	var first = sim.plan_group_goals(ids, click, 0)
	var second = sim.plan_group_goals(ids, click, 0)
	_check(str(first) == str(second) and first.size() == ids.size(), "formation assignment is deterministic")
	var reversed: Array = ids.duplicate()
	reversed.reverse()
	var flipped = sim.plan_group_goals(reversed, click, 0)
	_check(_goal_map(first) == _goal_map(flipped), "input order does not change assigned tiles")


func _check_front_to_back(sim: SimWorld, ids: Array, click: Vector2i, tag: String) -> void:
	var goals = sim.plan_group_goals(ids, click, 0)
	_check(goals.size() == ids.size(), tag + " assigned every unit")
	var sx = 0
	var sy = 0
	for id in ids:
		var at = sim.entity_by_id(int(id))
		sx += at.x / SimConst.FP
		sy += at.y / SimConst.FP
	var cx = sx / ids.size()
	var cy = sy / ids.size()
	var facing = sim._travel_facing(_entities(sim, ids), click)
	var sum: Dictionary = {}
	var count: Dictionary = {}
	for row in goals:
		var e = sim.entity_by_id(int(row[0]))
		var rank = sim.formation_rank(e)
		var score = (int(row[1]) - cx) * facing.x + (int(row[2]) - cy) * facing.y
		sum[rank] = int(sum.get(rank, 0)) + score
		count[rank] = int(count.get(rank, 0)) + 1
	var avg: Dictionary = {}
	for rank in count.keys():
		avg[rank] = float(sum[rank]) / float(count[rank])
	for rank in range(0, 4):
		if not avg.has(rank) or not avg.has(rank + 1):
			continue
		_check(float(avg[rank]) >= float(avg[rank + 1]), "%s rank %d is not in front of rank %d (%s vs %s)" % [tag, rank, rank + 1, str(avg[rank]), str(avg[rank + 1])])
	print("LINE ", tag, " avg=", avg)


func _check_infantry_first_deploy() -> void:
	var sim = _fresh()
	var infantry: Array = []
	var ranged: Array = []
	var n = 0
	for y in range(16, 22):
		for x in range(16, 20):
			if n < 12:
				infantry.append(sim.debug_spawn(0, "human_shieldman", x, y).id)
			else:
				ranged.append(sim.debug_spawn(0, "human_longbowman", x, y).id)
			n += 1
	_check(infantry.size() == 12 and ranged.size() == 12, "spawned a large mixed group")
	var ids: Array = infantry.duplicate()
	ids.append_array(ranged)
	var goals = sim.plan_group_goals(ids, Vector2i(28, 20), 0)
	_check(goals.size() == ids.size(), "mixed group received formation tiles")
	var sx = 0
	var sy = 0
	for id in ids:
		var at = sim.entity_by_id(int(id))
		sx += at.x / SimConst.FP
		sy += at.y / SimConst.FP
	var cx = sx / ids.size()
	var cy = sy / ids.size()
	var facing = sim._travel_facing(_entities(sim, ids), Vector2i(28, 20))
	var worst_front = 1000000
	var best_back = -1000000
	for row in goals:
		var e = sim.entity_by_id(int(row[0]))
		var score = (int(row[1]) - cx) * facing.x + (int(row[2]) - cy) * facing.y
		if sim.formation_rank(e) == 0:
			if score < worst_front:
				worst_front = score
		elif score > best_back:
			best_back = score
	_check(worst_front >= best_back, "infantry tiles are not in front of the ranged tiles")
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 28, 20, "", 1)
	sim.step()
	var last_inf = 0
	var first_ranged = 1 << 20
	for id in infantry:
		var dep = sim.entity_by_id(int(id)).depart_tick
		if dep > last_inf:
			last_inf = dep
		_check(sim.entity_by_id(int(id)).path.size() > 0 or sim.entity_by_id(int(id)).dest_tx == sim.entity_by_id(int(id)).x / SimConst.FP, "infantry received a path")
	for id in ranged:
		var dep = sim.entity_by_id(int(id)).depart_tick
		if dep < first_ranged:
			first_ranged = dep
	_check(last_inf < first_ranged, "an infantry depart tick is not before every ranged depart tick")
	_check(first_ranged >= last_inf + SimConst.INFANTRY_LEAD, "ranged units did not wait out the infantry lead")
	var start_ranged = {}
	for id in ranged:
		var e = sim.entity_by_id(int(id))
		start_ranged[int(id)] = Vector2i(e.x, e.y)
	while sim.tick + 1 < first_ranged:
		sim.step()
		for id in ranged:
			var e = sim.entity_by_id(int(id))
			var was: Vector2i = start_ranged[int(id)]
			_check(e.x == was.x and e.y == was.y, "a ranged unit marched before the infantry screen")
			_check(sim.tick < e.depart_tick, "a ranged unit was released before its depart tick")
		if sim.tick >= last_inf:
			for id in infantry:
				var inf = sim.entity_by_id(int(id))
				_check(not inf.alive or sim.tick >= inf.depart_tick, "an infantry unit had not started before ranged deploy")
	var started = 0
	for id in infantry:
		var inf = sim.entity_by_id(int(id))
		if inf.alive and sim.tick >= inf.depart_tick:
			started += 1
	_check(started == infantry.size(), "not every infantry unit was marching before the first ranged deploy")
	print("DEPLOY last_inf=%d first_ranged=%d lead=%d" % [last_inf, first_ranged, SimConst.INFANTRY_LEAD])


func _check_ranged_only_deploys_now() -> void:
	var sim = _fresh()
	var ids: Array = []
	for y in range(18, 22):
		for x in range(16, 18):
			ids.append(sim.debug_spawn(0, "human_longbowman", x, y).id)
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 26, 20, "", 1)
	sim.step()
	var first = 1 << 20
	for id in ids:
		var dep = sim.entity_by_id(int(id)).depart_tick
		if dep < first:
			first = dep
	_check(first == sim.tick, "a ranged-only group waited even though no infantry were selected")
	var moved = false
	for _i in 8:
		sim.step()
		for id in ids:
			var e = sim.entity_by_id(int(id))
			if e.x / SimConst.FP != 16 and e.x / SimConst.FP != 17:
				moved = true
	_check(moved, "ranged-only units never started marching")
	print("RANGED ONLY first_depart=%d" % first)


func _check_reorder_cancels_wait() -> void:
	var sim = _fresh()
	var infantry: Array = []
	var ranged: Array = []
	for y in range(18, 22):
		infantry.append(sim.debug_spawn(0, "human_shieldman", 16, y).id)
		ranged.append(sim.debug_spawn(0, "human_longbowman", 18, y).id)
	var ids: Array = infantry.duplicate()
	ids.append_array(ranged)
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 28, 20, "", 1)
	sim.step()
	var old_dest = {}
	for id in ranged:
		var e = sim.entity_by_id(int(id))
		old_dest[int(id)] = Vector2i(e.dest_tx, e.dest_ty)
		_check(sim.tick < e.depart_tick, "ranged unit was not waiting after the mixed order")
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 12, 20, "", 1)
	sim.step()
	for id in ranged:
		var e = sim.entity_by_id(int(id))
		var prev: Vector2i = old_dest[int(id)]
		_check(e.dest_tx != prev.x or e.dest_ty != prev.y, "a waiting ranged unit kept the cancelled destination")
		_check(e.order == SimEntity.Order.MOVE, "reordered ranged unit lost the new move")
	sim.issue(0, SimCommand.Type.STOP, ids, 0, 0, 0, "", 1)
	sim.step()
	for id in ids:
		var e = sim.entity_by_id(int(id))
		_check(e.order == SimEntity.Order.IDLE, "stop did not cancel a waiting deploy")
		_check(e.depart_tick == 0, "stop left a stale depart tick")
	var held = {}
	for id in ranged:
		var e = sim.entity_by_id(int(id))
		held[int(id)] = Vector2i(e.x, e.y)
	for _i in 20:
		sim.step()
	for id in ranged:
		var e = sim.entity_by_id(int(id))
		var was: Vector2i = held[int(id)]
		_check(e.x == was.x and e.y == was.y, "a stopped ranged unit still deployed on the old order")
	print("REORDER cancelled")


func _check_dead_infantry_does_not_deadlock() -> void:
	var sim = _fresh()
	var infantry: Array = []
	var ranged: Array = []
	for y in range(18, 22):
		infantry.append(sim.debug_spawn(0, "human_shieldman", 16, y).id)
		ranged.append(sim.debug_spawn(0, "human_longbowman", 18, y).id)
	var ids: Array = infantry.duplicate()
	ids.append_array(ranged)
	sim.issue(0, SimCommand.Type.ATTACK_MOVE, ids, 0, 28, 20, "", 1)
	sim.step()
	var last_ranged = 0
	for id in ranged:
		var dep = sim.entity_by_id(int(id)).depart_tick
		if dep > last_ranged:
			last_ranged = dep
	sim.debug_remove(int(infantry[0]))
	sim.debug_remove(int(infantry[1]))
	while sim.tick < last_ranged:
		sim.step()
	var released = 0
	for id in ranged:
		var e = sim.entity_by_id(int(id))
		if e.alive and sim.tick >= e.depart_tick and (e.order == SimEntity.Order.ATTACK_MOVE or e.order == SimEntity.Order.MOVE or e.order == SimEntity.Order.ATTACK):
			released += 1
	_check(released == ranged.size(), "ranged units stayed frozen after infantry died in the stagger window")
	print("DEADLOCK released=%d at tick %d" % [released, sim.tick])


func _check_back_row_keeps_marching() -> void:
	var races = [
		["human", "human_shieldman", "human_longbowman", "orc_ravager"],
		["orc", "orc_ravager", "orc_axe_thrower", "human_shieldman"],
		["elf", "elf_bladedancer", "elf_sylvan_archer", "orc_ravager"],
		["dwarf", "dwarf_ironshield", "dwarf_arbalester", "orc_ravager"],
		["goblin", "goblin_cutter", "goblin_slinger", "orc_ravager"],
	]
	for row in races:
		_march_into_line(str(row[0]), str(row[1]), str(row[2]), str(row[3]), SimCommand.Type.MOVE)
		_march_into_line(str(row[0]), str(row[1]), str(row[2]), str(row[3]), SimCommand.Type.ATTACK_MOVE)


func _march_into_line(faction: String, infantry_id: String, ranged_id: String, foe_id: String, order: int) -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.faction_override[0] = faction
	sim.faction_override[1] = "orc" if faction != "orc" else "human"
	sim.setup("res://data/map_skirmish.json")
	var ids: Array = []
	var n = 0
	for y in range(16, 22):
		for x in range(10, 16):
			var uid = infantry_id if n < 18 else ranged_id
			var u = sim.debug_spawn(0, uid, x, y)
			if u != null:
				u.hp = 4000
				u.hp_max = 4000
				ids.append(u.id)
			n += 1
	var foes: Array = []
	for y in range(17, 22):
		var foe = sim.debug_spawn(1, foe_id, 28, y)
		if foe != null:
			foe.hp = 20000
			foe.hp_max = 20000
			foe.damage = 0
			foes.append(foe.id)
	_check(ids.size() >= 24, "%s spawned a large mixed group" % faction)
	_check(foes.size() >= 4, "%s spawned an enemy line" % faction)
	if ids.is_empty() or foes.is_empty():
		return
	sim.issue(0, order, ids, 0, 27, 19, "", 1)
	while sim.tick < 2:
		sim.step()
	var engaged_at = -1
	var best_dist = {}
	var start_dist = {}
	var arrived = {}
	var reached_fight = {}
	var attack_out = {}
	for id in ids:
		var e = sim.entity_by_id(int(id))
		var dist0 = absi(e.x / SimConst.FP - e.dest_tx) + absi(e.y / SimConst.FP - e.dest_ty)
		start_dist[int(id)] = dist0
		best_dist[int(id)] = dist0
		arrived[int(id)] = false
		reached_fight[int(id)] = false
		attack_out[int(id)] = 0
	var order_name = "MOVE" if order == SimCommand.Type.MOVE else "ATTACK_MOVE"
	while sim.tick < 480:
		sim.step()
		var fighting = 0
		for id in ids:
			var e = sim.entity_by_id(int(id))
			if e == null or not e.alive:
				continue
			if _in_weapon_range_of_line(sim, e, foes):
				fighting += 1
				reached_fight[int(id)] = true
		if fighting >= 2 and engaged_at < 0:
			engaged_at = sim.tick
		for id in ids:
			var e = sim.entity_by_id(int(id))
			if e == null or not e.alive:
				continue
			var dist = absi(e.x / SimConst.FP - e.dest_tx) + absi(e.y / SimConst.FP - e.dest_ty)
			if dist < int(best_dist[int(id)]):
				best_dist[int(id)] = dist
			var at_slot = maxi(absi(e.x / SimConst.FP - e.dest_tx), absi(e.y / SimConst.FP - e.dest_ty)) <= e.arrive_r
			if at_slot:
				arrived[int(id)] = true
			if engaged_at < 0 or sim.tick < e.depart_tick:
				continue
			if bool(arrived[int(id)]) or bool(reached_fight[int(id)]):
				attack_out[int(id)] = 0
				continue
			# A marching unit that has not reached its slot or weapon range
			# must not sit in an attack order. One tick of slack covers a
			# separation nudge after the swing.
			if e.order == SimEntity.Order.ATTACK and not _in_weapon_range_of_line(sim, e, foes):
				attack_out[int(id)] = int(attack_out[int(id)]) + 1
			else:
				attack_out[int(id)] = 0
			_check(int(attack_out[int(id)]) < 4, "%s %s %s held an attack order out of range" % [faction, order_name, e.type_id])
		if engaged_at > 0 and sim.tick >= engaged_at + 160:
			break
	_check(engaged_at > 0, "%s %s front never engaged the enemy line" % [faction, order_name])
	var kept = 0
	var need = 0
	for id in ids:
		var e = sim.entity_by_id(int(id))
		if e == null or not e.alive:
			continue
		need += 1
		var progressed = int(best_dist[int(id)]) <= int(start_dist[int(id)]) - 2
		if bool(reached_fight[int(id)]) or bool(arrived[int(id)]) or progressed:
			kept += 1
		else:
			_check(false, "%s %s %s neither advanced, reached its slot, nor entered weapon range" % [faction, order_name, e.type_id])
	_check(kept == need, "%s %s back row kept advancing %d/%d" % [faction, order_name, kept, need])
	print("MARCH %s %s engaged_at=%d advanced=%d/%d" % [faction, order_name, engaged_at, kept, need])


func _in_weapon_range_of_line(sim: SimWorld, e: SimEntity, foes: Array) -> bool:
	for fid in foes:
		var foe = sim.entity_by_id(int(fid))
		if foe != null and foe.alive and sim._in_range(e, foe):
			return true
	return false


func _entities(sim: SimWorld, ids: Array) -> Array:
	var out: Array = []
	for id in ids:
		out.append(sim.entity_by_id(int(id)))
	return out


func _goal_map(rows: Array) -> Dictionary:
	var out = {}
	for row in rows:
		out[int(row[0])] = Vector2i(int(row[1]), int(row[2]))
	return out


func _fresh() -> SimWorld:
	var sim := SimWorld.new(DataLibrary.load_default(), SEED)
	sim.ai_enabled = false
	sim.setup("res://data/map_skirmish.json")
	return sim


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
