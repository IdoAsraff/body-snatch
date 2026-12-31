extends Node
## All game traffic goes through two RPCs and is dispatched as named messages.
## kind 0 = message for the host's authority (server), kind 1 = message for a client.
## The host is also a client: its own messages are delivered locally without RPC.
## sim_lag_ms delays every incoming remote message (one way) to simulate ping.

signal server_msg(sender: int, msg: String, args: Array)
signal client_msg(msg: String, args: Array)
signal players_changed
signal join_failed(reason: String)
signal joined
signal peer_left(id: int)
signal server_gone

const DEFAULT_PORT := 7777
const MAX_PLAYERS := 3

var active := false
var sim_lag_ms := 0
var my_name := "Player"
var players := {}  # peer id -> {"name": String, "score": int}
var _queue: Array = []  # [release_msec, kind, sender, msg, args]


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	Config.changed.connect(func(k: String) -> void:
		if is_host():
			to_all("cfg", [k, Config.values[k]]))


func is_host() -> bool:
	return active and multiplayer.is_server()


func my_id() -> int:
	return multiplayer.get_unique_id() if active else 1


func host(port: int) -> Error:
	leave()
	var p := ENetMultiplayerPeer.new()
	var err := p.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = p
	active = true
	players = {1: {"name": my_name, "score": 0}}
	players_changed.emit()
	return OK


func join(ip: String, port: int) -> Error:
	leave()
	var p := ENetMultiplayerPeer.new()
	var err := p.create_client(ip, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = p
	active = true
	return OK


func leave() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	active = false
	players = {}
	_queue.clear()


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


func to_all(msg: String, args: Array = [], unreliable := false) -> void:
	to_client(1, msg, args, unreliable)
	for p in multiplayer.get_peers():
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
				return
			players[sender] = {"name": String(args[0]).substr(0, 20), "score": 0}
			_broadcast_lobby()
			# Send the current tuning values to the newcomer.
			to_client(sender, "cfg_all", [Config.values])
		_:
			server_msg.emit(sender, msg, args)


func _broadcast_lobby() -> void:
	to_all("lobby", [players])
	players_changed.emit()


func broadcast_lobby() -> void:
	if is_host():
		_broadcast_lobby()


# --- connection events ---

func _on_peer_connected(id: int) -> void:
	pass  # wait for "hello"


func _on_peer_disconnected(id: int) -> void:
	if not is_host():
		return
	players.erase(id)
	_broadcast_lobby()
	peer_left.emit(id)


func _on_connected() -> void:
	to_server("hello", [my_name])
	joined.emit()


func _on_failed() -> void:
	leave()
	join_failed.emit("Could not connect.")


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
		"cfg_all":
			if not is_host():
				Config.apply_dict(args[0])
			return true
		"cfg":
			if not is_host():
				Config.set_value(args[0], args[1])
			return true
	return false
