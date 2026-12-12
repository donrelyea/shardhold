class_name LanBeaconPeer
extends Node

## One side of a two-process discovery check. Writes what it heard, then quits.

var role: String = "host"
var outfile: String = "/tmp/shardhold-beacon.txt"
var lan: LanSession
var started: int = 0


func _ready() -> void:
	var args = OS.get_cmdline_user_args()
	var at = args.find("--lan-beacon")
	if at >= 0 and at + 2 < args.size():
		role = str(args[at + 1])
		outfile = str(args[at + 2])
	var game_name = "Shardhold Host"
	if at >= 0 and at + 3 < args.size():
		game_name = str(args[at + 3])
	started = Time.get_ticks_msec()
	lan = LanSession.new()
	if role == "host":
		lan.player_name = game_name
		if not lan.host_lobby(game_name, "River skirmish", "res://data/map_skirmish.json", 1, 2):
			_finish("ok=0\nreason=host\n")
	else:
		lan.listen_for_games()


func _process(delta: float) -> void:
	if lan == null:
		return
	lan.poll(delta)
	var limit = 8000 if role == "host" else 10000
	if role == "join" and not lan.games.is_empty() and Time.get_ticks_msec() - started > 500:
		_finish(_report())
		return
	if Time.get_ticks_msec() - started > limit:
		_finish(_report())


func _report() -> String:
	var lines = "role=%s\nok=%d\nip=%s\nbroadcasting=%d\nnote=%s\n" % [
		role,
		1 if (role == "host" and lan.broadcasting) or (role == "join" and not lan.games.is_empty()) else 0,
		lan.lan_ip,
		1 if lan.broadcasting else 0,
		lan.beacon_note,
	]
	lines += "games=%d\n" % lan.games.size()
	for key in lan.games.keys():
		var info = lan.games[key]
		lines += "game=%s|%s|%s|%s/%s\n" % [info.get("name", ""), info.get("ip", ""), info.get("map", ""), info.get("players", 0), info.get("max", 0)]
	return lines


func _finish(text: String) -> void:
	var file = FileAccess.open(outfile, FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.close()
	print(text)
	if lan != null:
		lan.close()
	var code = 0
	if text.find("ok=0") >= 0:
		code = 1
	get_tree().quit(code)
