class_name LanDiscoverTest
extends Node

## Two sessions in one process: the joiner must both receive the beacon and show it.


func _ready() -> void:
	_run()


func _run() -> void:
	var join = LanSession.new()
	join.listen_for_games()
	var host = LanSession.new()
	host.player_name = "Host"
	if not host.host_lobby("Discover Me", "River skirmish", "res://data/map_skirmish.json", 1, 2):
		_fail("host lobby")
		return
	var heard = false
	for _i in 40:
		host._send_beacon()
		host.poll(0.05)
		join.poll(0.05)
		if not join.games.is_empty():
			heard = true
			break
		await get_tree().process_frame
	if not heard:
		_fail("beacon note=%s ips=%s" % [host.beacon_note, host.lan_ips])
		return
	print("DISCOVER PROTOCOL ", join.games)
	join.close()
	var session = GameSession.new()
	session.name = "Session"
	add_child(session)
	await get_tree().process_frame
	session._open_lan_join()
	var shown = false
	var label = ""
	for _i in 20:
		host._send_beacon()
		await get_tree().process_frame
		var list = null
		if session.menu_layer != null:
			list = session.menu_layer.find_child("Games", true, false)
		if list != null and list.get_child_count() > 0:
			shown = true
			label = str(list.get_child(0).text)
			break
	print("DISCOVER UI ", label)
	host.close()
	if session.lan != null:
		session.lan.close()
	if not shown or label.find("Discover Me") < 0:
		_fail("join list did not show the host")
		return
	print("DISCOVER PASS")
	get_tree().quit(0)


func _fail(msg: String) -> void:
	print("DISCOVER FAIL ", msg)
	get_tree().quit(1)
