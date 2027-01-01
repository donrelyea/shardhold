class_name SimCommand
extends RefCounted

## Serializable player or AI action. Applied on `tick`, never as a side effect of rendering.

enum Type {
	MOVE = 1,
	ATTACK_MOVE = 2,
	ATTACK = 3,
	GATHER = 4,
	STOP = 5,
	TRAIN = 6,
	BUILD = 7,
	RALLY = 8,
	RESEARCH = 9,
	UPGRADE = 10,
	REPAIR = 11,
	ABILITY = 12,
	ATTACK_GROUND = 13,
	TRADE = 14,
	GATE = 15,
	DEBUG = 16,
	WALK = 17,
	TUNNEL = 18,
}

var tick: int = 0
var seq: int = 0
var player: int = 0
var type: int = 0
var entity_ids: Array = []
var target_id: int = 0
var x: int = 0
var y: int = 0
var type_name: String = ""
var goal_ids: Array = []
var goal_xs: Array = []
var goal_ys: Array = []


func to_dict() -> Dictionary:
	var ids: Array = []
	for v in entity_ids:
		ids.append(int(v))
	var packed = {
		"tick": tick,
		"seq": seq,
		"player": player,
		"type": type,
		"entities": ids,
		"target": target_id,
		"x": x,
		"y": y,
		"name": type_name,
	}
	if goal_ids.size() > 0:
		var goals: Array = []
		for i in goal_ids.size():
			goals.append([int(goal_ids[i]), int(goal_xs[i]), int(goal_ys[i])])
		packed["goals"] = goals
	return packed


static func from_dict(d: Dictionary) -> SimCommand:
	var cmd = SimCommand.new()
	cmd.tick = int(d.get("tick", 0))
	cmd.seq = int(d.get("seq", 0))
	cmd.player = int(d.get("player", 0))
	cmd.type = int(d.get("type", 0))
	cmd.target_id = int(d.get("target", 0))
	cmd.x = int(d.get("x", 0))
	cmd.y = int(d.get("y", 0))
	cmd.type_name = str(d.get("name", ""))
	var raw = d.get("entities", [])
	for v in raw:
		cmd.entity_ids.append(int(v))
	for row in d.get("goals", []):
		cmd.goal_ids.append(int(row[0]))
		cmd.goal_xs.append(int(row[1]))
		cmd.goal_ys.append(int(row[2]))
	return cmd
