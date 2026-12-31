extends Node
## All game traffic goes through two RPCs and is dispatched as named messages.
## kind 0 = message for the host's authority (server), kind 1 = message for a client.
## The host is also a client: its own messages are delivered locally without RPC.
## sim_lag_ms delays every incoming remote message (one way) to simulate ping.
##
## How players reach each other (join_lobby tries these in order):
##  1. same network: straight to the address the finder heard
##  2. internet, direct: both sides learn their public address and open their routers
##     by sending to each other at the same moment. No router setup needed.
##  3. internet, relay: encrypted messages through a public message broker (RelayLink)

signal server_msg(sender: int, msg: String, args: Array)
signal client_msg(msg: String, args: Array)
signal players_changed
signal join_failed(reason: String)
signal joined
signal peer_left(id: int)
signal server_gone
signal progress(text: String)

const DEFAULT_PORT := 7777
const MAX_PLAYERS := 3
const PROTOCOL := 2  # raise it when old and new versions can no longer play together
const JUNK := [1, 1, 0xB5]  # start of a door-opening packet; ENet ignores these

var active := false
var sim_lag_ms := 0
var my_name := "Player"
var players := {}  # peer id -> {"name": String, "score": int}
var route := ""  # how a client is connected, for the lobby screen
var finder: Finder
var _queue: Array = []  # [release_msec, kind, sender, msg, args]

var _hosting := false
var _attempt := 0       # goes up on every host/join/leave, so older attempts stop
var _connecting := false
var _links := {}        # host: session id -> RelayLink
var _link: RelayLink    # client: my connection to the host, when relayed
var _answer = null      # client: the host's reply to my join request
var _answer_topic := ""
var _answer_key := PackedByteArray()
var _lobby_id := ""
var _rsa: CryptoKey
var _cands: Array = []  # host: addresses friends can try, [[ip, port], ...]
var _punches: Array = []
var _keep_open_at := 0


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	Config.changed.connect(func(k: String) -> void:
		if is_host():
			to_all("cfg", [k, Config.values[k]]))


## Starts looking for games. `room` separates groups that must not see each other.
func start_finder(room: String, use_lan := true, use_net := true) -> void:
	finder = Finder.new()
	add_child(finder)
	finder.start(room, use_lan, use_net)
	for m in finder.brokers:
		m.message.connect(_on_broker.bind(m))


func is_host() -> bool:
	return active and _hosting


func my_id() -> int:
	if _link:
		return _link.peer
	return multiplayer.get_unique_id() if active else 1


# --- hosting ---

func host(port: int, public := true) -> Error:
	leave()
	var my := _attempt
	var mine: Array = []
	if public and finder:
		var udp: PacketPeerUDP
		for i in 10:  # another copy may already use the first port
			udp = PacketPeerUDP.new()
			if udp.bind(port + i) == OK:
				port += i
				break
		await Stun.resolve(get_tree())
		# Must be asked from the game's own port, so before ENet takes it over.
		var ep: Array = await Stun.ask(get_tree(), udp)
		udp.close()
		if _rsa == null:
			var job := WorkerThreadPool.add_task(func() -> void: _rsa = Crypto.new().generate_rsa(2048))
			while not WorkerThreadPool.is_task_completed(job):
				await get_tree().process_frame
			WorkerThreadPool.wait_for_task_completion(job)
		if my != _attempt:
			return ERR_SKIP
		mine = _local_candidates(port)
		if not ep.is_empty():
			mine.push_front(ep)
	var p := ENetMultiplayerPeer.new()
	# More seats than players, so that a 4th player can be told that the game is full.
	var err := p.create_server(port, MAX_PLAYERS + 5)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = p
	active = true
	_hosting = true
	_cands = mine
	players = {1: {"name": my_name, "score": 0}}
	if public and finder:
		_lobby_id = Crypto.new().generate_random_bytes(8).hex_encode()
		for m in finder.brokers:
			m.subscribe(finder.base + "/j/" + _lobby_id)
		finder.announce({"id": _lobby_id, "v": PROTOCOL, "name": my_name, "count": 1,
				"max": MAX_PLAYERS, "port": port, "pub": _rsa.save_to_string(true)})
	players_changed.emit()
	return OK


# --- joining ---

## Join by address (Advanced, and the debug scripts).
func join(ip: String, port: int) -> void:
	leave()
	var my := _attempt
	route = "direct"
	if not await _try_enet(ip, port, 0, 6000, my) and my == _attempt:
		_on_failed()


## Join a game from finder.games. `only` limits the ways to try (tests): lan, direct, relay.
func join_lobby(id: String, only := "") -> void:
	leave()
	var my := _attempt
	var g: Dictionary = finder.games.get(id, {})
	if g.is_empty():
		join_failed.emit("That game is gone.")
		return
	if not g.lan.is_empty() and only in ["", "lan"]:
		progress.emit("Joining %s..." % g.name)
		route = "same network"
		if await _try_enet(g.lan[0], g.lan[1], 0, 2500, my) or my != _attempt:
			return
	if only != "lan" and finder.online():
		if await _join_online(g, only, my) or my != _attempt:
			return
	_on_failed()


func _join_online(g: Dictionary, only: String, my: int) -> bool:
	progress.emit("Joining %s over the internet..." % g.name)
	var udp := PacketPeerUDP.new()
	udp.bind(0)
	var local_port := udp.get_local_port()
	await Stun.resolve(get_tree())
	var ep: Array = await Stun.ask(get_tree(), udp)
	if my != _attempt:
		return false
	var cands := _local_candidates(local_port)
	if not ep.is_empty():
		cands.push_front(ep)
	var pub := CryptoKey.new()
	if pub.load_from_string(g.pub, true) != OK:
		return false
	var token := Crypto.new().generate_random_bytes(8)
	for i in finder.brokers.size():
		var m := finder.brokers[i]
		if not m.ready or not g.nets.has(i):
			continue
		# Every broker gets a new session, so half-finished ones cannot mix.
		var sid := Crypto.new().generate_random_bytes(12).hex_encode()
		_answer_key = Seal.new_key()
		_answer_topic = finder.base + "/s/" + sid + "/c"
		_answer = null
		m.subscribe(_answer_topic)
		var ask := Crypto.new().encrypt(pub, _answer_key) \
				+ Seal.pack(_answer_key, "ask", {"sid": sid, "cands": cands, "token": token})
		var again := 0
		var end := Time.get_ticks_msec() + 4000
		while _answer == null and Time.get_ticks_msec() < end:
			if Time.get_ticks_msec() >= again:
				again = Time.get_ticks_msec() + 1000
				m.publish(finder.base + "/j/" + g.id, ask)
			await get_tree().process_frame
			if my != _attempt:
				m.unsubscribe(finder.base + "/s/" + sid + "/c")
				return false
		if _answer == null:
			m.unsubscribe(_answer_topic)
			continue
		var peer: int = _answer.peer
		if only != "relay":
			route = "internet, direct"
			var way: Array = await _find_way(udp, _answer.cands, token, my)
			udp.close()
			if my != _attempt:
				m.unsubscribe(finder.base + "/s/" + sid + "/c")
				return false
			if not way.is_empty() and await _try_enet(way[0], way[1], local_port, 3500, my):
				m.unsubscribe(finder.base + "/s/" + sid + "/c")
				return true
			if my != _attempt or only == "direct":
				m.unsubscribe(finder.base + "/s/" + sid + "/c")
				return false
		udp.close()
		route = "internet, relay"
		_link = RelayLink.new()
		_link.setup(finder.brokers, Finder.PACE, finder.base, sid, _answer_key, false)
		_link.peer = peer
		active = true
		_on_connected()
		return true
	return false


## Knock on all of the host's addresses while the host knocks on mine. The first knock
## that arrives here shows an address that works.
func _find_way(udp: PacketPeerUDP, cands: Array, token: PackedByteArray, my: int) -> Array:
	var end := Time.get_ticks_msec() + 3000
	var again := 0
	while Time.get_ticks_msec() < end and my == _attempt:
		if Time.get_ticks_msec() >= again:
			again = Time.get_ticks_msec() + 150
			for c in cands:
				if _valid_candidate(c) and udp.set_dest_address(c[0], c[1]) == OK:
					udp.put_packet(PackedByteArray(JUNK))
		while udp.get_available_packet_count() > 0:
			var d := udp.get_packet()
			if d == PackedByteArray(JUNK) + token:
				return [udp.get_packet_ip(), udp.get_packet_port()]
		await get_tree().process_frame
	return []


func _try_enet(ip: String, port: int, local_port: int, ms: int, my: int) -> bool:
	var p := ENetMultiplayerPeer.new()
	if p.create_client(ip, port, 0, 0, 0, local_port) != OK:
		return false
	multiplayer.multiplayer_peer = p
	active = true
	_connecting = true
	var end := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < end and my == _attempt:
		var st := p.get_connection_status()
		if st == MultiplayerPeer.CONNECTION_CONNECTED:
			_connecting = false
			return true
		if st == MultiplayerPeer.CONNECTION_DISCONNECTED:
			break
		await get_tree().process_frame
	if my == _attempt:
		_connecting = false
		_close_peer()
		active = false
	return false


func _local_candidates(port: int) -> Array:
	var out: Array = []
	for a in IP.get_local_addresses():
		var v4: bool = a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254.")
		var v6: bool = a.contains(":") and (a.begins_with("2") or a.begins_with("3"))  # public IPv6
		if (v4 or v6) and out.size() < 7:
			out.append([a, port])
	return out


func _valid_candidate(c: Variant) -> bool:
	return c is Array and c.size() == 2 and c[0] is String and c[0].is_valid_ip_address() \
			and c[1] is int and c[1] > 0 and c[1] < 65536


func _close_peer() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func leave() -> void:
	_attempt += 1
	if finder:
		if _link:
			_link.close(true)
		for l: RelayLink in _links.values():
			l.close(l.peer in players)
		if _lobby_id != "":
			for m in finder.brokers:
				m.unsubscribe(finder.base + "/j/" + _lobby_id)
		finder.stop_announcing()
	_link = null
	_links.clear()
	_punches.clear()
	_cands = []
	_lobby_id = ""
	_hosting = false
	_connecting = false
	_close_peer()
	active = false
	players = {}
	_queue.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and finder:
		leave()  # tell the others now instead of letting them time out
		finder.close()


# --- broker traffic ---

func _on_broker(topic: String, data: PackedByteArray, m: Mqtt) -> void:
	if _link and topic == _link.in_topic:
		for x in _link.receive(data, m):
			_incoming(x[0], 1, x[1], x[2])
		return
	if topic == _answer_topic and _answer == null and not _hosting:
		var v: Variant = Seal.unpack(_answer_key, "answer", data)
		if v is Dictionary and v.get("peer") is int and v.get("cands") is Array:
			_answer = v
		return
	if not _hosting:
		return
	if topic == finder.base + "/j/" + _lobby_id:
		_on_ask(data, m)
		return
	for l: RelayLink in _links.values():
		if topic == l.in_topic:
			for x in l.receive(data, m):
				_incoming(x[0], l.peer, x[1], x[2])
			return


## Host: somebody on the internet wants to join.
func _on_ask(data: PackedByteArray, m: Mqtt) -> void:
	if data.size() < 300 or data.size() > 4000:
		return
	var k := Crypto.new().decrypt(_rsa, data.slice(0, 256))
	if k.size() != 48:
		return
	var v: Variant = Seal.unpack(k, "ask", data.slice(256))
	if not (v is Dictionary and v.get("sid") is String and v.get("cands") is Array
			and v.get("token") is PackedByteArray and v.sid.is_valid_hex_number()):
		return
	if not _links.has(v.sid):
		if _links.size() >= 12:
			return
		var l := RelayLink.new()
		l.setup(finder.brokers, Finder.PACE, finder.base, v.sid, k, true)
		l.peer = randi_range(1 << 20, 0x7FFFFFFF)
		_links[v.sid] = l
		var to: Array = v.cands.filter(_valid_candidate).slice(0, 8)
		_punches.append({"to": to, "data": PackedByteArray(JUNK) + v.token.slice(0, 8),
				"until": Time.get_ticks_msec() + 5000, "at": 0})
	m.publish(_links[v.sid].out_topic, Seal.pack(k, "answer", {"peer": _links[v.sid].peer, "cands": _cands}))


func _tick_links() -> void:
	if _link:
		_link.tick()
		if _link.got_bye or _link.timed_out():
			_on_server_gone()
		return
	if not _hosting:
		return
	var now := Time.get_ticks_msec()
	for sid in _links.keys():
		var l: RelayLink = _links[sid]
		if l.peer in players:
			l.tick()
		if l.got_bye or l.timed_out():
			_drop_link(sid)
	var socket: ENetConnection = multiplayer.multiplayer_peer.host
	for p in _punches.duplicate():
		if now > p.until:
			_punches.erase(p)
		elif now >= p.at:
			p.at = now + 150
			for c in p.to:
				socket.socket_send(c[0], c[1], p.data)
	# Routers forget an unused port quickly: use it now and then, so new friends can still get in.
	if now >= _keep_open_at and not Stun.addresses().is_empty() and not _cands.is_empty():
		_keep_open_at = now + 10000
		var a: Array = Stun.addresses()[0]
		socket.socket_send(a[0], a[1], Stun.request())


func _drop_link(sid: String) -> void:
	var l: RelayLink = _links[sid]
	_links.erase(sid)
	l.close(false)
	_on_peer_disconnected(l.peer)


func _link_of(peer: int) -> RelayLink:
	for l: RelayLink in _links.values():
		if l.peer == peer:
			return l
	return null


func all_ids() -> Array:
	var ids: Array = players.keys()
	ids.sort()
	return ids


# --- sending ---

func to_server(msg: String, args: Array = [], unreliable := false) -> void:
	if not active:
		return
	if is_host():
		_queue.append([Time.get_ticks_msec(), 0, 1, msg, args])
	elif _link:
		_link.send(0, msg, args, unreliable)
	elif multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	elif unreliable:
		_rxu.rpc_id(1, 0, msg, args)
	else:
		_rx.rpc_id(1, 0, msg, args)


func to_client(peer: int, msg: String, args: Array = [], unreliable := false) -> void:
	if not is_host():
		return
	if peer == 1:
		_queue.append([Time.get_ticks_msec(), 1, 1, msg, args])
	elif multiplayer.get_peers().has(peer):
		if unreliable:
			_rxu.rpc_id(peer, 1, msg, args)
		else:
			_rx.rpc_id(peer, 1, msg, args)
	else:
		var l := _link_of(peer)
		if l:
			l.send(1, msg, args, unreliable)


func to_all(msg: String, args: Array = [], unreliable := false) -> void:
	for p in players:  # not every connection: somebody may just be hearing "full"
		to_client(p, msg, args, unreliable)


@rpc("any_peer", "call_remote", "reliable")
func _rx(kind: int, msg: String, args: Array) -> void:
	_incoming(kind, multiplayer.get_remote_sender_id(), msg, args)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rxu(kind: int, msg: String, args: Array) -> void:
	_incoming(kind, multiplayer.get_remote_sender_id(), msg, args)


func _incoming(kind: int, sender: int, msg: String, args: Array) -> void:
	# Clients only accept client messages from the host; the host only server messages.
	if kind == 1 and sender != 1:
		return
	if kind == 0 and not is_host():
		return
	_queue.append([Time.get_ticks_msec() + sim_lag_ms, kind, sender, msg, args])


func _process(_dt: float) -> void:
	_tick_links()
	if _queue.is_empty():
		return
	var now := Time.get_ticks_msec()
	var keep: Array = []
	var ready: Array = []
	for q in _queue:
		if q[0] <= now:
			ready.append(q)
		else:
			keep.append(q)
	_queue = keep
	for q in ready:
		if q[1] == 0:
			_server_dispatch(q[2], q[3], q[4])
		else:
			client_msg.emit(q[3], q[4])


func _server_dispatch(sender: int, msg: String, args: Array) -> void:
	match msg:
		"hello":
			if players.size() >= MAX_PLAYERS and not players.has(sender):
				to_client(sender, "full")
				var l := _link_of(sender)
				if l:
					l.tick()  # not a player, so nothing else would send it
				return
			players[sender] = {"name": String(args[0]).substr(0, 20), "score": 0}
			_broadcast_lobby()
			# Send the current tuning values to the newcomer.
			to_client(sender, "cfg_all", [Config.values])
		_:
			server_msg.emit(sender, msg, args)


func _broadcast_lobby() -> void:
	if finder and not finder.hosting.is_empty() and finder.hosting.count != players.size():
		finder.hosting.count = players.size()
		finder.announce(finder.hosting)
	to_all("lobby", [players])
	players_changed.emit()


func broadcast_lobby() -> void:
	if is_host():
		_broadcast_lobby()


# --- connection events ---

func _on_peer_connected(id: int) -> void:
	pass  # wait for "hello"


func _on_peer_disconnected(id: int) -> void:
	if not is_host() or not players.has(id):
		return
	players.erase(id)
	_broadcast_lobby()
	peer_left.emit(id)


func _on_connected() -> void:
	to_server("hello", [my_name])
	joined.emit()


func _on_failed() -> void:
	if _connecting:
		return  # join_lobby still has other ways to try
	leave()
	join_failed.emit("Could not connect. Try again, or let somebody else host.")


func _on_server_gone() -> void:
	leave()
	server_gone.emit()


## Client side: lobby roster and tuning values from the host.
func handle_common_client_msg(msg: String, args: Array) -> bool:
	match msg:
		"lobby":
			if not is_host():
				players = args[0]
				players_changed.emit()
			return true
		"full":
			leave()
			join_failed.emit("That game is full.")
			return true
		"cfg_all":
			if not is_host():
				Config.apply_dict(args[0])
			return true
		"cfg":
			if not is_host():
				Config.set_value(args[0], args[1])
			return true
	return false
