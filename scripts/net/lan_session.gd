class_name LanSession
extends RefCounted

## ENet transport and lockstep barrier for a LAN match.
## Commands are the same records the single-player queue already uses.

const DEFAULT_PORT := 24766
const BEACON_PORT := 24765

var listen_port: int = DEFAULT_PORT

var peer: ENetMultiplayerPeer
var udp: PacketPeerUDP
var is_host: bool = false
var my_id: int = 0
var state: String = "idle"
var games: Dictionary = {}
var slots: Array = []
var slot: int = 0
var input_delay: int = 4
var old_delay: int = 4
var bump_until: int = -1
var pending_delay: int = 0
var pending_at: int = -1
var sim: SimWorld
var acks: Dictionary = {}
var remote_hash: Dictionary = {}
var local_hash: Dictionary = {}
var remote_digest: String = ""
var ping_ms: int = 0
var status: String = ""
var desync: bool = false
var desync_tick: int = -1
var opponent_left: bool = false
var left_msec: int = 0
var stall_time: float = 0.0
var stall_count: int = 0
var game_name: String = "Shardhold"
var map_label: String = "River"
var map_path: String = "res://data/map_skirmish.json"
## Painted map JSON. Empty for the built-in res:// maps, so those packets stay the same.
var map_body: String = ""
var seed_value: int = 12345
var max_players: int = 2
var beacon_time: float = 0.0
var pick_faction: String = "human"
var pick_color: int = 0
var pick_ready: bool = false
var player_name: String = "Player"
var known_peers: Dictionary = {}
var lan_ip: String = ""
var lan_ips: PackedStringArray = PackedStringArray()
var broadcasting: bool = false
var beacon_note: String = ""
var discover_bound: bool = false
var discover_started_msec: int = 0
var _beacon_socks: Dictionary = {}
var _lan_rows: Array = []
var _lan_refresh_at: float = 0.0


func host_lobby(display_name: String, label: String, path: String, seed_no: int, players: int, body: String = "") -> bool:
	close()
	player_name = display_name
	game_name = display_name
	map_label = label
	map_path = path
	map_body = body
	seed_value = seed_no
	max_players = clampi(players, 2, 4)
	is_host = true
	slot = 0
	pick_color = 0
	peer = ENetMultiplayerPeer.new()
	var err = peer.create_server(listen_port, max_players - 1)
	if err != OK:
		status = "Could not open port %d." % DEFAULT_PORT
		peer = null
		return false
	peer.peer_disconnected.connect(_on_peer_gone)
	my_id = peer.get_unique_id()
	_bind_beacon(true)
	state = "lobby"
	_rebuild_slots()
	refresh_lan_info()
	_send_beacon()
	var where = lan_ip if lan_ip != "" else "this computer"
	if broadcasting:
		status = "Hosting on %s port %d. Broadcasting." % [where, listen_port]
	else:
		status = "Hosting on %s port %d. %s" % [where, listen_port, beacon_note]
	return true


func join_game(ip: String, port: int) -> bool:
	close()
	is_host = false
	peer = ENetMultiplayerPeer.new()
	var err = peer.create_client(ip, port)
	if err != OK:
		status = "Could not reach %s." % ip
		peer = null
		return false
	peer.peer_disconnected.connect(_on_peer_gone)
	state = "joining"
	status = "Joining %s…" % ip
	return true


func listen_for_games() -> void:
	if state == "browsing" and udp != null:
		return
	if udp != null:
		udp.close()
		udp = null
	_bind_beacon(false)
	state = "browsing"
	if discover_started_msec == 0:
		discover_started_msec = Time.get_ticks_msec()
	refresh_lan_info()
	if discover_bound:
		status = "Searching for games on your network."
	else:
		status = beacon_note


func close() -> void:
	if peer != null:
		peer.close()
		peer = null
	if udp != null:
		udp.close()
		udp = null
	_close_beacon_socks()
	state = "idle"
	is_host = false
	slots.clear()
	known_peers.clear()
	games.clear()
	sim = null
	broadcasting = false
	discover_bound = false
	discover_started_msec = 0


func poll(dt: float) -> void:
	_poll_enet()
	_poll_beacon(dt)
	_expire_games()
	_lan_refresh_at += dt
	if _lan_refresh_at >= 2.0:
		_lan_refresh_at = 0.0
		refresh_lan_info()
	if is_host and (state == "lobby" or state == "playing"):
		beacon_time += dt
		if beacon_time >= 1.0:
			beacon_time = 0.0
			_send_beacon()
	if state == "playing" and not opponent_left:
		_read_ping()
	if opponent_left and left_msec > 0 and Time.get_ticks_msec() - left_msec > 15000:
		state = "ended"
		status = "A player disconnected. The match has ended."


func set_pick(faction: String, color_index: int, ready: bool) -> void:
	pick_faction = faction
	pick_color = color_index
	pick_ready = ready
	if is_host:
		if slots.size() > 0:
			slots[0]["faction"] = faction
			slots[0]["color"] = color_index
			slots[0]["ready"] = ready
		_broadcast_lobby()
	else:
		_send({"k": "pick", "faction": faction, "color": color_index, "ready": ready})


func host_can_start() -> bool:
	if not is_host or state != "lobby":
		return false
	if slots.size() < max_players:
		return false
	for row in slots:
		if not bool(row.get("ready", false)) and int(row.get("slot", 0)) != 0:
			return false
		if str(row.get("name", "")) == "":
			return false
	return true


func host_start() -> void:
	if not host_can_start():
		status = "Wait until every player is in and has readied."
		return
	var rtt = maxi(ping_ms, 0)
	input_delay = clampi(4 + int(rtt / 50), 4, 12)
	var packet = {
		"k": "start",
		"seed": seed_value,
		"map": map_path,
		"delay": input_delay,
		"open_starts": max_players,
		"slots": slots.duplicate(true),
	}
	_attach_body(packet)
	_send(packet)
	_begin_from_start(packet)
	status = "Match started. Input delay %d." % input_delay


func attach(world: SimWorld) -> void:
	sim = world
	world.net_sink = self


func ready_to_step() -> bool:
	if state != "playing" or sim == null or desync:
		return false
	if opponent_left:
		return false
	var exec = sim.tick + 1
	# An ack for tick N goes out after commands issued while the sender was still on tick N - 1.
	# Those commands run on tick N - 1 + delay, so this tick is safe only once that ack has arrived.
	var need = exec - _barrier_delay() + 1
	for id in known_peers.keys():
		if int(acks.get(int(id), 0)) < need:
			return false
	return true


func note_wait(dt: float) -> void:
	stall_time += dt
	if stall_time < 0.3:
		return
	stall_time = 0.0
	stall_count += 1
	if is_host and stall_count >= 4 and input_delay < 12 and sim != null and pending_delay == 0:
		stall_count = 0
		var nxt = input_delay + 1
		var at = sim.tick + input_delay + 2
		_send({"k": "delay", "v": nxt, "at": at})
		_queue_delay(nxt, at)
		status = "Raising input delay to %d." % nxt


func after_step() -> void:
	if sim == null:
		return
	_apply_pending_delay()
	local_hash[sim.tick] = sim.last_hash
	_trim_hashes()
	_send({"k": "ack", "t": sim.tick, "h": sim.last_hash})
	if sim.tick % 20 == 0:
		_send({"k": "digest", "t": sim.tick, "body": sim.state_digest()})
	_compare(sim.tick, sim.last_hash)


func on_local_command(cmd: SimCommand) -> void:
	if state != "playing":
		return
	var data = cmd.to_dict()
	data["k"] = "cmd"
	_send(data)


func _begin_from_start(packet: Dictionary) -> void:
	seed_value = int(packet.get("seed", seed_value))
	map_path = str(packet.get("map", map_path))
	_take_body(packet)
	input_delay = int(packet.get("delay", 4))
	old_delay = input_delay
	slots = packet.get("slots", slots)
	for i in slots.size():
		var row = slots[i]
		if int(row.get("peer", -1)) == my_id or (is_host and int(row.get("slot", -1)) == 0 and my_id == 0):
			slot = int(row.get("slot", i))
		if is_host and int(row.get("slot", -1)) == 0:
			slot = 0
	for row in slots:
		if int(row.get("peer", -2)) == my_id:
			slot = int(row.get("slot", 0))
	state = "playing"
	desync = false
	opponent_left = false
	acks.clear()
	local_hash.clear()
	remote_hash.clear()


func config_factions() -> Dictionary:
	var out = {}
	for row in slots:
		out[int(row.get("slot", 0))] = str(row.get("faction", "human"))
	return out


func config_colors() -> Dictionary:
	var out = {}
	for row in slots:
		out[int(row.get("slot", 0))] = int(row.get("color", 0))
	return out


func _poll_enet() -> void:
	if peer == null:
		return
	peer.poll()
	if not is_host and state == "joining" and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		my_id = peer.get_unique_id()
		state = "lobby"
		_send({"k": "hello", "name": player_name, "faction": pick_faction, "color": pick_color, "ready": pick_ready})
		status = "Connected. Choose a faction and ready up."
	if not is_host and state != "idle" and peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED and my_id != 0:
		_on_peer_gone(1)
	while peer.get_available_packet_count() > 0:
		var from_id = peer.get_packet_peer()
		var bytes = peer.get_packet()
		var parsed = JSON.parse_string(bytes.get_string_from_utf8())
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		_on_message(from_id, parsed)


func _on_message(from_id: int, data: Dictionary) -> void:
	known_peers[from_id] = true
	var kind = str(data.get("k", ""))
	if kind == "hello" and is_host:
		_seat(from_id, str(data.get("name", "Player")), str(data.get("faction", "human")), int(data.get("color", 1)), bool(data.get("ready", false)))
		_broadcast_lobby()
	elif kind == "lobby":
		slots = data.get("slots", [])
		max_players = int(data.get("max", max_players))
		map_label = str(data.get("label", map_label))
		map_path = str(data.get("map", map_path))
		_take_body(data)
		seed_value = int(data.get("seed", seed_value))
		game_name = str(data.get("name", game_name))
		for row in slots:
			if int(row.get("peer", -1)) == my_id:
				slot = int(row.get("slot", slot))
	elif kind == "pick" and is_host:
		for row in slots:
			if int(row.get("peer", -1)) == from_id:
				row["faction"] = str(data.get("faction", row["faction"]))
				row["color"] = int(data.get("color", row["color"]))
				row["ready"] = bool(data.get("ready", false))
		_broadcast_lobby()
	elif kind == "start":
		_begin_from_start(data)
		status = "Match started. Input delay %d." % input_delay
	elif kind == "cmd" and sim != null:
		var cmd = SimCommand.from_dict(data)
		sim._enqueue(cmd)
		if sim.recorder != null:
			sim.recorder.add_command(cmd)
	elif kind == "ack":
		var t = int(data.get("t", 0))
		acks[from_id] = maxi(int(acks.get(from_id, 0)), t)
		remote_hash[t] = int(data.get("h", 0))
		if local_hash.has(t):
			_compare(t, int(local_hash[t]))
	elif kind == "digest":
		remote_digest = str(data.get("body", ""))
	elif kind == "delay":
		_queue_delay(int(data.get("v", input_delay)), int(data.get("at", 0)))
	elif kind == "bye":
		_on_peer_gone(from_id)


func _seat(peer_id: int, who: String, faction: String, color_index: int, ready: bool) -> void:
	for row in slots:
		if int(row.get("peer", -1)) == peer_id:
			row["name"] = who
			row["faction"] = faction
			row["color"] = color_index
			row["ready"] = ready
			return
	if slots.size() >= max_players:
		return
	slots.append({
		"slot": slots.size(),
		"peer": peer_id,
		"name": who,
		"faction": faction,
		"color": color_index,
		"ready": ready,
	})


func _rebuild_slots() -> void:
	slots = [{
		"slot": 0,
		"peer": my_id,
		"name": player_name,
		"faction": pick_faction,
		"color": pick_color,
		"ready": true,
	}]


func _broadcast_lobby() -> void:
	var packet = {
		"k": "lobby",
		"name": game_name,
		"label": map_label,
		"map": map_path,
		"seed": seed_value,
		"max": max_players,
		"slots": slots,
	}
	_attach_body(packet)
	_send(packet)


func _attach_body(packet: Dictionary) -> void:
	if map_body != "":
		packet["body"] = map_body


func _take_body(packet: Dictionary) -> void:
	var body = str(packet.get("body", ""))
	if body == "":
		return
	map_body = body
	var path = MapCatalog.write_inbox(body)
	if path != "":
		map_path = path


func _on_peer_gone(peer_id: int) -> void:
	known_peers.erase(peer_id)
	if state == "lobby" and is_host:
		var kept: Array = []
		for row in slots:
			if int(row.get("peer", -1)) != peer_id:
				kept.append(row)
		slots = kept
		_broadcast_lobby()
		return
	if state == "playing":
		opponent_left = true
		left_msec = Time.get_ticks_msec()
		status = "Waiting for player…"


func _compare(tick_no: int, local: int) -> void:
	if not remote_hash.has(tick_no):
		return
	if int(remote_hash[tick_no]) == local:
		return
	desync = true
	desync_tick = tick_no
	state = "desync"
	status = "Desync detected at tick %d." % tick_no
	DirAccess.make_dir_recursive_absolute("user://desync")
	var local_file = FileAccess.open("user://desync/local.txt", FileAccess.WRITE)
	if local_file != null and sim != null:
		local_file.store_string(sim.state_digest())
		local_file.close()
	var remote_file = FileAccess.open("user://desync/remote.txt", FileAccess.WRITE)
	if remote_file != null:
		remote_file.store_string(remote_digest)
		remote_file.close()


func _queue_delay(value: int, at: int) -> void:
	pending_delay = clampi(value, 4, 12)
	pending_at = at


func _apply_pending_delay() -> void:
	if pending_delay == 0 or sim == null or sim.tick < pending_at:
		return
	old_delay = input_delay
	input_delay = pending_delay
	bump_until = sim.tick + old_delay
	pending_delay = 0
	pending_at = -1


func _barrier_delay() -> int:
	if sim != null and bump_until > sim.tick:
		return old_delay
	return input_delay


func _trim_hashes() -> void:
	if local_hash.size() < 240:
		return
	var drop = sim.tick - 120
	var gone: Array = []
	for key in local_hash.keys():
		if int(key) < drop:
			gone.append(key)
	for key in gone:
		local_hash.erase(key)
		remote_hash.erase(key)


func _read_ping() -> void:
	if peer == null:
		return
	var best = 0
	for id in known_peers.keys():
		var enet_peer = peer.get_peer(int(id))
		if enet_peer == null:
			continue
		var rtt = int(enet_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) * 1000.0)
		if rtt > best:
			best = rtt
	ping_ms = best


func _send(data: Dictionary) -> void:
	if peer == null:
		return
	peer.set_target_peer(0)
	peer.put_packet(JSON.stringify(data).to_utf8_buffer())


func seated_count() -> int:
	var n = 0
	for row in slots:
		if str(row.get("name", "")) != "":
			n += 1
	return n


func refresh_lan_info() -> void:
	_lan_rows = _read_ipv4_interfaces()
	var best_rank = 99
	for row in _lan_rows:
		best_rank = mini(best_rank, int(row.get("rank", 1)))
	var ips: PackedStringArray = PackedStringArray()
	var best_ip = ""
	for row in _lan_rows:
		var rank = int(row.get("rank", 1))
		# Hide docker and veth addresses when a real NIC is present. A namespace
		# test has only a veth, so that address stays.
		if best_rank < 2 and rank >= 2:
			continue
		var ip = str(row.get("ip", ""))
		if ip == "" or ips.has(ip):
			continue
		ips.append(ip)
		if best_ip == "":
			best_ip = ip
	lan_ips = ips
	lan_ip = best_ip


## The host used to bind 0.0.0.0:24765 and send only to 255.255.255.255.
## A wildcard socket has no interface, so that limited broadcast is dropped
## (ENETUNREACH when nothing routes it, and on macOS it often never leaves Wi-Fi).
## Joiners listen on 24765. The host must not bind that port, or a second
## game on the same computer cannot hear the beacon.
func _bind_beacon(enable_broadcast: bool) -> void:
	discover_bound = false
	if enable_broadcast:
		udp = null
		return
	udp = PacketPeerUDP.new()
	var err = udp.bind(BEACON_PORT, "0.0.0.0")
	if err != OK:
		udp = null
		beacon_note = "Discovery port %d is already in use on this computer. Join by IP still works." % BEACON_PORT
		return
	udp.set_broadcast_enabled(true)
	discover_bound = true


func _send_beacon() -> void:
	var rows = _beacon_rows()
	broadcasting = false
	var failures: PackedStringArray = PackedStringArray()
	for row in rows:
		var bind_ip = str(row.get("bind", ""))
		var dest = str(row.get("dest", ""))
		var advertise = str(row.get("ip", ""))
		var sock = _beacon_socket(bind_ip)
		if sock == null:
			failures.append(bind_ip)
			continue
		var packet = _beacon_packet(advertise)
		if dest != "" and _put_beacon(sock, dest, packet):
			broadcasting = true
		# Limited broadcast still helps on Windows. On macOS it may fail; the directed send above is the one that leaves Wi-Fi.
		if bind_ip != "" and _put_beacon(sock, "255.255.255.255", packet):
			broadcasting = true
	var loopback = _beacon_socket("127.0.0.1")
	if loopback != null and _put_beacon(loopback, "127.0.0.1", _beacon_packet(lan_ip if lan_ip != "" else "127.0.0.1")):
		broadcasting = true
	if broadcasting:
		beacon_note = "Broadcasting"
	elif failures.is_empty():
		beacon_note = "Not broadcasting. No LAN address to send from."
	else:
		beacon_note = "Not broadcasting. Could not send from %s." % ", ".join(failures)


func _beacon_rows() -> Array:
	if _lan_rows.is_empty():
		refresh_lan_info()
	var best = 99
	for row in _lan_rows:
		best = mini(best, int(row.get("rank", 1)))
	var out: Array = []
	for row in _lan_rows:
		var rank = int(row.get("rank", 1))
		if best < 2 and rank >= 2:
			continue
		out.append(row)
	return out


func _beacon_packet(advertise_ip: String) -> PackedByteArray:
	return JSON.stringify({
		"n": game_name,
		"m": map_label,
		"p": seated_count(),
		"x": max_players,
		"port": listen_port,
		"ip": advertise_ip,
	}).to_utf8_buffer()


func _put_beacon(sock: PacketPeerUDP, dest: String, packet: PackedByteArray) -> bool:
	if sock.set_dest_address(dest, BEACON_PORT) != OK:
		return false
	return sock.put_packet(packet) == OK


func _beacon_socket(bind_ip: String) -> PacketPeerUDP:
	if bind_ip == "":
		return null
	if _beacon_socks.has(bind_ip):
		var existing: PacketPeerUDP = _beacon_socks[bind_ip]
		if existing != null and existing.is_bound():
			return existing
	var sock = PacketPeerUDP.new()
	var err = sock.bind(0, bind_ip)
	if err != OK:
		return null
	sock.set_broadcast_enabled(true)
	_beacon_socks[bind_ip] = sock
	return sock


func _close_beacon_socks() -> void:
	for key in _beacon_socks.keys():
		var sock: PacketPeerUDP = _beacon_socks[key]
		if sock != null:
			sock.close()
	_beacon_socks.clear()


func _poll_beacon(dt: float) -> void:
	if udp == null:
		return
	while udp.get_available_packet_count() > 0:
		var bytes = udp.get_packet()
		var from_ip = _normalize_ip(udp.get_packet_ip())
		var parsed = JSON.parse_string(bytes.get_string_from_utf8())
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		var advertised = _normalize_ip(str(parsed.get("ip", "")))
		if not _usable_ipv4(from_ip):
			from_ip = advertised
		if not _usable_ipv4(from_ip):
			continue
		var key = advertised if _usable_ipv4(advertised) else from_ip
		var connect = from_ip
		if games.has(key):
			var prev = str(games[key].get("ip", ""))
			if prev != "" and prev != "127.0.0.1" and from_ip == "127.0.0.1":
				connect = prev
		games[key] = {
			"ip": connect,
			"name": str(parsed.get("n", "Game")),
			"map": str(parsed.get("m", "")),
			"players": int(parsed.get("p", 1)),
			"max": int(parsed.get("x", 2)),
			"port": int(parsed.get("port", DEFAULT_PORT)),
			"seen": Time.get_ticks_msec(),
			"advertised": advertised,
		}
	if dt < 0.0:
		pass


func _read_ipv4_interfaces() -> Array:
	var os_name = OS.get_name()
	var parsed: Array = []
	if os_name == "macOS":
		var text = _exec_text("/sbin/ifconfig", PackedStringArray(["-a"]))
		if text == "":
			text = _exec_text("ifconfig", PackedStringArray(["-a"]))
		parsed = _parse_ifconfig(text)
	elif os_name == "Windows":
		parsed = _parse_ipconfig(_exec_text("ipconfig", PackedStringArray()))
	else:
		parsed = _parse_ip_addr(_exec_text("ip", PackedStringArray(["-4", "-o", "addr", "show"])))
	if parsed.is_empty():
		parsed = _guess_interfaces()
	parsed.sort_custom(func(a, b):
		var ra = int(a.get("rank", 1))
		var rb = int(b.get("rank", 1))
		if ra == rb:
			return str(a.get("ip", "")) < str(b.get("ip", ""))
		return ra < rb
	)
	return parsed


func _parse_ip_addr(text: String) -> Array:
	var out: Array = []
	for line in text.split("\n"):
		var tok: PackedStringArray = PackedStringArray()
		for part in line.split(" "):
			if part != "" and part != "\\":
				tok.append(part)
		if tok.size() < 4 or tok[2] != "inet":
			continue
		var name = tok[1]
		var cidr = tok[3]
		var ip = cidr.split("/")[0]
		if not _usable_ipv4(ip) or ip.begins_with("127."):
			continue
		var prefix = 24
		if cidr.find("/") >= 0:
			prefix = int(cidr.split("/")[1])
		var dest = ""
		var at = tok.find("brd")
		if at >= 0 and at + 1 < tok.size():
			dest = tok[at + 1]
		if dest == "" or dest == "0.0.0.0":
			dest = _broadcast(ip, prefix)
		out.append({"name": name, "ip": ip, "bind": ip, "dest": dest, "rank": _iface_rank(name, ip)})
	return out


func _parse_ifconfig(text: String) -> Array:
	var out: Array = []
	var name = ""
	for raw in text.split("\n"):
		if raw.length() > 0 and raw[0] != "\t" and raw[0] != " " and raw.find(":") >= 0:
			name = raw.split(":")[0]
			continue
		var line = raw.strip_edges()
		if not line.begins_with("inet "):
			continue
		var tok = line.split(" ")
		var ip = ""
		var mask = ""
		var dest = ""
		var i = 0
		while i < tok.size():
			if tok[i] == "inet" and i + 1 < tok.size():
				ip = tok[i + 1]
			elif tok[i] == "netmask" and i + 1 < tok.size():
				mask = tok[i + 1]
			elif tok[i] == "broadcast" and i + 1 < tok.size():
				dest = tok[i + 1]
			i += 1
		if not _usable_ipv4(ip) or ip.begins_with("127."):
			continue
		if dest == "":
			dest = _broadcast(ip, _mask_prefix(mask))
		out.append({"name": name, "ip": ip, "bind": ip, "dest": dest, "rank": _iface_rank(name, ip)})
	return out


func _parse_ipconfig(text: String) -> Array:
	var out: Array = []
	var name = ""
	var ip = ""
	var mask = ""
	for raw in text.split("\n"):
		var line = raw.strip_edges()
		if line.ends_with(":") and not line.contains("."):
			if _usable_ipv4(ip):
				out.append({"name": name, "ip": ip, "bind": ip, "dest": _broadcast(ip, _mask_prefix(mask)), "rank": _iface_rank(name, ip)})
			name = line.trim_suffix(":")
			ip = ""
			mask = ""
			continue
		var lower = line.to_lower()
		if lower.begins_with("ipv4 address") or lower.begins_with("ip address"):
			ip = line.split(":")[-1].strip_edges()
		elif lower.begins_with("subnet mask"):
			mask = line.split(":")[-1].strip_edges()
	if _usable_ipv4(ip):
		out.append({"name": name, "ip": ip, "bind": ip, "dest": _broadcast(ip, _mask_prefix(mask)), "rank": _iface_rank(name, ip)})
	return out


func _guess_interfaces() -> Array:
	var out: Array = []
	for iface in IP.get_local_interfaces():
		var name = str(iface.get("name", ""))
		for addr in iface.get("addresses", []):
			var ip = _normalize_ip(str(addr))
			if not _usable_ipv4(ip) or ip.begins_with("127."):
				continue
			out.append({"name": name, "ip": ip, "bind": ip, "dest": _broadcast(ip, 24), "rank": _iface_rank(name, ip)})
	return out


func _iface_rank(name: String, ip: String) -> int:
	var n = name.to_lower()
	if ip.begins_with("169.254."):
		return 3
	if n.begins_with("docker") or n.begins_with("br-") or n.begins_with("veth") or n.begins_with("virbr") or n.begins_with("cni") or n.begins_with("flannel"):
		return 2
	if n.begins_with("en") or n.begins_with("eth") or n.begins_with("wlan") or n.begins_with("wl") or n.find("wi-fi") >= 0 or n.find("wifi") >= 0:
		return 0
	return 1


func _mask_prefix(mask: String) -> int:
	if mask == "":
		return 24
	var bits = 0
	if mask.begins_with("0x"):
		var n = mask.substr(2).hex_to_int()
		while n > 0:
			bits += int(n) & 1
			n = int(n) >> 1
		return bits if bits > 0 else 24
	if mask.find(".") >= 0:
		for part in mask.split("."):
			var v = int(part)
			while v > 0:
				bits += v & 1
				v = v >> 1
		return bits if bits > 0 else 24
	return 24


func _broadcast(ip: String, prefix: int) -> String:
	var parts = ip.split(".")
	if parts.size() != 4:
		return "255.255.255.255"
	var n = (int(parts[0]) << 24) | (int(parts[1]) << 16) | (int(parts[2]) << 8) | int(parts[3])
	var host = 0
	if prefix < 32 and prefix >= 0:
		host = (1 << (32 - prefix)) - 1
	var b = n | host
	return "%d.%d.%d.%d" % [(b >> 24) & 255, (b >> 16) & 255, (b >> 8) & 255, b & 255]


func _usable_ipv4(ip: String) -> bool:
	if ip == "" or ip.find(":") >= 0:
		return false
	var parts = ip.split(".")
	if parts.size() != 4:
		return false
	for part in parts:
		if not part.is_valid_int():
			return false
		var n = int(part)
		if n < 0 or n > 255:
			return false
	return true


func _normalize_ip(ip: String) -> String:
	if ip.begins_with("::ffff:"):
		return ip.substr(7)
	return ip


func _exec_text(path: String, args: PackedStringArray) -> String:
	var out: Array = []
	OS.execute(path, args, out, true)
	var text = ""
	for line in out:
		text += str(line)
	return text


func _expire_games() -> void:
	var now = Time.get_ticks_msec()
	var drop: Array = []
	for ip in games.keys():
		if now - int(games[ip].get("seen", 0)) > 4000:
			drop.append(ip)
	for ip in drop:
		games.erase(ip)
