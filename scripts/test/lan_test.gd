class_name LanTest
extends RefCounted

## Launches two headless game instances on localhost and compares their hashes.

func run() -> int:
	var port = 24821
	var host_out = "/tmp/shardhold-lan-host.txt"
	var join_out = "/tmp/shardhold-lan-join.txt"
	DirAccess.remove_absolute(host_out)
	DirAccess.remove_absolute(join_out)
	var godot = OS.get_executable_path()
	var proj = ProjectSettings.globalize_path("res://")
	var host_args = ["--headless", "--path", proj, "--", "--lan-peer", "host", str(port), host_out]
	var join_args = ["--headless", "--path", proj, "--", "--lan-peer", "join", str(port), join_out]
	var host_pid = OS.create_process(godot, host_args)
	OS.delay_msec(800)
	var join_pid = OS.create_process(godot, join_args)
	var started = Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < 30000:
		OS.delay_msec(200)
		if FileAccess.file_exists(host_out) and FileAccess.file_exists(join_out):
			break
	if not FileAccess.file_exists(host_out) or not FileAccess.file_exists(join_out):
		print("LAN TEST FAIL processes did not finish host=", host_pid, " join=", join_pid)
		return 1
	var host_txt = FileAccess.get_file_as_string(host_out)
	var join_txt = FileAccess.get_file_as_string(join_out)
	print(host_txt)
	print(join_txt)
	var host_hash = _field(host_txt, "hash")
	var join_hash = _field(join_txt, "hash")
	if host_hash == "" or host_hash != join_hash:
		print("LAN TEST FAIL hash")
		return 1
	print("LAN TEST PASS ", host_hash)
	return 0


func _field(text: String, key: String) -> String:
	for line in text.split("\n"):
		if line.begins_with(key + "="):
			return line.substr(key.length() + 1)
	return ""
