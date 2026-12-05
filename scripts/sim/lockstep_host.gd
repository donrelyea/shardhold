class_name LockstepHost
extends RefCounted

## Local loopback. One world decides commands; the peer receives the same records
## and must hash-match every tick. A real socket later replaces deliver().

var authority: SimWorld
var peer: SimWorld
var desync: bool = false
var desync_tick: int = -1


func _init(library: DataLibrary, seed_value: int, map_path: String, profile: String = "easy") -> void:
	authority = SimWorld.new(library, seed_value)
	peer = SimWorld.new(library, seed_value)
	authority.ai_profile = profile
	peer.ai_profile = profile
	authority.setup(map_path)
	peer.setup(map_path)
	for i in authority.players.size():
		authority.set_ai_player(i, true)
		peer.set_ai_player(i, false)
	peer.ai_enabled = false


func step_pair() -> bool:
	var before = authority.recorder
	authority.recorder = null
	var queued_before = authority._pending.duplicate(true)
	authority.step()
	_mirror_new_commands(queued_before)
	peer.step()
	authority.recorder = before
	if authority.last_hash != peer.last_hash:
		desync = true
		desync_tick = authority.tick
		return false
	return true


func _mirror_new_commands(before: Dictionary) -> void:
	for key in authority._pending.keys():
		var tick_no = int(key)
		var now: Array = authority._pending[key]
		var old: Array = before.get(key, [])
		if now.size() <= old.size():
			continue
		for i in range(old.size(), now.size()):
			peer._enqueue(SimCommand.from_dict(now[i].to_dict()))
