class_name RangedFireTest
extends RefCounted

## Ranged shots must hit the enemy they were ordered onto, and must not hurt
## the shooter's own town hall even when the flight passes over that hall.


func run() -> int:
	var failed = 0
	failed += _across_hall("orc_axe_thrower", 1, "human_shieldman", 0, false)
	failed += _across_hall("orc_axe_thrower", 1, "human_shieldman", 0, true)
	failed += _across_hall("human_longbowman", 0, "orc_ravager", 1, false)
	failed += _across_hall("human_longbowman", 0, "orc_ravager", 1, true)
	failed += _splash_spares_friends()
	failed += _aimed_at_own_hall_does_nothing()
	if failed == 0:
		print("RANGED FIRE PASS")
		return 0
	print("RANGED FIRE FAIL %d" % failed)
	return 1


func _across_hall(shooter_id: String, shooter_owner: int, target_id: String, target_owner: int, attack_move: bool) -> int:
	var sim = _world()
	var hall = _hall(sim, shooter_owner)
	if hall == null:
		print("FAIL no hall for ", shooter_id)
		return 1
	var sx = hall.tile_x + 1
	var shoot_y = hall.tile_y + hall.fh
	var tgt_y = hall.tile_y - 1
	var shooters: Array = []
	for i in 3:
		var u = sim.debug_spawn(shooter_owner, shooter_id, sx + i, shoot_y)
		if u != null:
			shooters.append(u.id)
	var targets: Array = []
	for i in 2:
		var foe = sim.debug_spawn(target_owner, target_id, sx + i, tgt_y)
		if foe != null:
			foe.damage = 0
			targets.append(foe.id)
	if shooters.is_empty() or targets.is_empty():
		print("FAIL spawn ", shooter_id, " move=", attack_move)
		return 1
	var foe = sim.entity_by_id(targets[0])
	if attack_move:
		sim.issue(shooter_owner, SimCommand.Type.ATTACK_MOVE, shooters, 0, foe.x / SimConst.FP, foe.y / SimConst.FP, "", 1)
	else:
		sim.issue(shooter_owner, SimCommand.Type.ATTACK, shooters, foe.id, 0, 0, "", 1)
	var hall_hp = hall.hp
	var foe_hp = foe.hp
	var bad_target = 0
	var shots = 0
	for _n in 50:
		sim.step()
		for e in sim.entities:
			if e.kind != SimEntity.Kind.PROJECTILE or not e.alive or e.owner != shooter_owner:
				continue
			if e.proj_life < 39:
				continue
			shots += 1
			var tgt = sim.entity_by_id(e.target_id)
			if tgt == null or tgt.owner == shooter_owner or tgt.kind == SimEntity.Kind.BUILDING:
				bad_target += 1
				print("BAD SHOT ", shooter_id, " -> ", tgt.type_id if tgt != null else "none")
	foe = sim.entity_by_id(targets[0])
	var foe_now = 0 if foe == null else foe.hp
	var label = "%s %s" % [shooter_id, "attack-move" if attack_move else "attack"]
	if hall.hp != hall_hp:
		print("FAIL %s own hall %d -> %d" % [label, hall_hp, hall.hp])
		return 1
	if foe_now >= foe_hp:
		print("FAIL %s enemy not hurt %d -> %d shots=%d" % [label, foe_hp, foe_now, shots])
		return 1
	if bad_target > 0 or shots == 0:
		print("FAIL %s shots=%d bad=%d" % [label, shots, bad_target])
		return 1
	print("OK %s shots=%d enemy %d->%d hall %d" % [label, shots, foe_hp, foe_now, hall.hp])
	return 0


func _splash_spares_friends() -> int:
	var sim = _world()
	var hall = _hall(sim, 1)
	var hurler = sim.debug_spawn(1, "orc_rock_hurler", hall.tile_x + 1, hall.tile_y + hall.fh)
	var human = sim.debug_spawn(0, "human_shieldman", hall.tile_x + 1, hall.tile_y - 1)
	var friend = sim.debug_spawn(1, "orc_ravager", hall.tile_x + 2, hall.tile_y - 1)
	if hurler == null or human == null or friend == null:
		print("FAIL splash spawn")
		return 1
	human.damage = 0
	var hall_hp = hall.hp
	var friend_hp = friend.hp
	var human_hp = human.hp
	sim.issue(1, SimCommand.Type.ATTACK, [hurler.id], human.id, 0, 0, "", 1)
	for _n in 40:
		sim.step()
	if hall.hp != hall_hp or friend.hp != friend_hp:
		print("FAIL splash friend hall %d->%d friend %d->%d" % [hall_hp, hall.hp, friend_hp, friend.hp])
		return 1
	if human.hp >= human_hp:
		print("FAIL splash did not hit the human")
		return 1
	print("OK splash human %d->%d friend and hall untouched" % [human_hp, human.hp])
	return 0


func _aimed_at_own_hall_does_nothing() -> int:
	var sim = _world()
	var hall = _hall(sim, 1)
	var thrower = sim.debug_spawn(1, "orc_axe_thrower", hall.tile_x + 1, hall.tile_y + hall.fh)
	if thrower == null:
		print("FAIL own-hall spawn")
		return 1
	var hall_hp = hall.hp
	sim._spawn_projectile(thrower, hall.x, hall.y, hall.id)
	for _n in 30:
		sim.step()
	if hall.hp != hall_hp:
		print("FAIL shot aimed at own hall did %d" % (hall_hp - hall.hp))
		return 1
	print("OK own-hall shot ignored")
	return 0


func _world() -> SimWorld:
	var sim = SimWorld.new(DataLibrary.load_default(), 12345)
	sim.ai_enabled = false
	sim.faction_override[0] = "human"
	sim.faction_override[1] = "orc"
	sim.setup("res://data/map_skirmish.json")
	return sim


func _hall(sim: SimWorld, owner: int):
	for e in sim.entities:
		if e.alive and e.owner == owner and e.role == "town_hall":
			return e
	return null
