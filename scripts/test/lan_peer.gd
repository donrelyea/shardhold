class_name LanPeer
extends Node

## One side of the headless localhost lockstep pair.

const LIMIT := 300

var lan: LanSession
var sim: SimWorld
var role: String = "host"
var port: int = 24821
var outfile: String = "/tmp/shardhold-lan-host.txt"
var started_msec: int = 0


func _ready() -> void:
	var args = OS.get_cmdline_user_args()
	var at = args.find("--lan-peer")
	if at >= 0 and at + 3 < args.size():
		role = str(args[at + 1])
		port = int(args[at + 2])
		outfile = str(args[at + 3])
	started_msec = Time.get_ticks_msec()
	lan = LanSession.new()
	lan.listen_port = port
	if role == "host":
		lan.player_name = "Host"
		lan.pick_faction = "human"
		lan.pick_ready = true
		if not lan.host_lobby("Lockstep", "River skirmish", "res://data/map_skirmish.json", 12345, 2):
			_finish(2, "host failed")
			return
		lan.set_pick("human", 0, true)
	else:
		lan.player_name = "Guest"
		lan.pick_faction = "orc"
		lan.pick_color = 1
		lan.pick_ready = true
		if not lan.join_game("127.0.0.1", port):
			_finish(2, "join failed")


func _process(delta: float) -> void:
	if lan == null:
		return
	if Time.get_ticks_msec() - started_msec > 25000:
		_finish(2, "timeout state=%s" % lan.state)
		return
	lan.poll(delta)
	if role == "host" and lan.state == "lobby" and lan.host_can_start():
		lan.host_start()
	if lan.state == "playing" and sim == null:
		_boot()
	if lan.state == "desync":
		_finish(3, lan.status)
		return
	if sim == null:
		return
	var guard = 0
	while lan.ready_to_step() and guard < 10 and sim.tick < LIMIT:
		_scripted()
		sim.step()
		lan.after_step()
		guard += 1
	if sim.tick >= LIMIT:
		_finish(0, "tick=%d\nhash=%s\n" % [sim.tick, StateHash.hex(sim.last_hash)])


func _boot() -> void:
	var lib = DataLibrary.load_default()
	sim = SimWorld.new(lib, lan.seed_value)
	sim.ai_enabled = false
	sim.open_starts = lan.max_players
	var factions = lan.config_factions()
	for key in factions.keys():
		sim.faction_override[int(key)] = str(factions[key])
	sim.setup(lan.map_path)
	lan.attach(sim)


func _scripted() -> void:
	if sim.tick == 40 and lan.slot == 0:
		var worker = _worker(0)
		if worker != null:
			sim.issue(0, SimCommand.Type.MOVE, [worker.id], 0, 12, 48, "")
	if sim.tick == 80 and lan.slot == 1:
		var worker = _worker(1)
		if worker != null:
			sim.issue(1, SimCommand.Type.MOVE, [worker.id], 0, 48, 14, "")


func _worker(owner: int):
	for e in sim.entities:
		if e.alive and e.owner == owner and e.role == "worker":
			return e
	return null


func _finish(code: int, text: String) -> void:
	var file = FileAccess.open(outfile, FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.close()
	print("LAN PEER ", role, " ", text)
	get_tree().quit(code)
