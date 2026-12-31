class_name Finder
extends Node
## Finds open games, and announces mine. Two ways at the same time:
##  - same Wi-Fi: a small broadcast every second
##  - internet: the same announcement through free public message brokers
## `games` merges both, so a game shows up once however it was found.

signal changed

const BROKERS := ["broker.hivemq.com", "broker.emqx.io"]
## Milliseconds between relay packets. The first is fast but sometimes pauses for a second
## or two; the second is steady but allows only about 10 messages a second.
const PACE := [40, 125]
const LAN_PORT := 7778
const LAN_PORTS := 5  # several copies on one computer each take the next port
const LAN_EXPIRE := 4500
const NET_EXPIRE := 9000

var base := ""
var key := PackedByteArray()
var brokers: Array[Mqtt] = []
var games := {}      # id -> {id, v, name, count, max, pub, lan: [ip, port], lan_t, nets: {broker index: time}}
var hosting := {}    # my own announcement, empty when not hosting
var _listen: PacketPeerUDP
var _shout: PacketPeerUDP
var _lan_at := 0
var _net_at := 0
var _sweep_at := 0


func start(room: String, use_lan := true, use_net := true) -> void:
	base = "bsnatch/" + ("topic/" + room).sha256_text().substr(0, 16)
	key = Seal.key_from("body-snatch lobby " + room)
	if use_lan:
		for i in LAN_PORTS:
			var u := PacketPeerUDP.new()
			if u.bind(LAN_PORT + i, "0.0.0.0") == OK:
				_listen = u
				break
		_shout = PacketPeerUDP.new()
		_shout.bind(0, "0.0.0.0")
		_shout.set_broadcast_enabled(true)
	if use_net:
		for i in BROKERS.size():
			var m := Mqtt.new(BROKERS[i])
			m.message.connect(_on_net.bind(i))
			m.subscribe(base + "/lobby")
			brokers.append(m)


func online() -> bool:
	return brokers.any(func(m: Mqtt) -> bool: return m.ready)


func announce(info: Dictionary) -> void:
	hosting = info
	_lan_at = 0
	_net_at = 0


func stop_announcing() -> void:
	if hosting.is_empty():
		return
	var gone := Seal.pack(key, "lobby", {"id": hosting.id, "gone": true})
	hosting = {}
	_send_lan(gone)
	for m in brokers:
		m.publish(base + "/lobby", gone)


func close() -> void:
	stop_announcing()
	for m in brokers:
		m.close()


func _process(_dt: float) -> void:
	var now := Time.get_ticks_msec()
	for m in brokers:
		m.poll()
	if _listen:
		while _listen.get_available_packet_count() > 0:
			var d := _listen.get_packet()
			_heard(d, _listen.get_packet_ip(), -1)
	if not hosting.is_empty():
		if now >= _lan_at:
			_lan_at = now + 1000
			_send_lan(Seal.pack(key, "lobby", hosting))
		if now >= _net_at and online():
			_net_at = now + 2000
			var d := Seal.pack(key, "lobby", hosting)
			for m in brokers:
				m.publish(base + "/lobby", d)
	if now >= _sweep_at:
		_sweep_at = now + 500
		_sweep(now)


func _send_lan(d: PackedByteArray) -> void:
	if _shout == null:
		return
	# 255.255.255.255 leaves through one network card only, so also use each card's own
	# broadcast address (assumes the usual home network size).
	var to := {"255.255.255.255": true, "127.0.0.1": true}
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			to[a.get_basename() + ".255"] = true
	for ip in to:
		for i in LAN_PORTS:
			_shout.set_dest_address(ip, LAN_PORT + i)
			_shout.put_packet(d)


func _on_net(topic: String, d: PackedByteArray, broker: int) -> void:
	if topic == base + "/lobby":
		_heard(d, "", broker)


func _heard(d: PackedByteArray, ip: String, broker: int) -> void:
	var v: Variant = Seal.unpack(key, "lobby", d)
	if not v is Dictionary or not v.get("id") is String:
		return
	if v.id == hosting.get("id", ""):
		return
	if v.has("gone"):
		if games.erase(v.id):
			changed.emit()
		return
	if not (v.get("v") is int and v.get("name") is String and v.get("count") is int
			and v.get("max") is int and v.get("port") is int and v.get("pub") is String):
		return
	var now := Time.get_ticks_msec()
	var g: Dictionary = games.get(v.id, {"lan": [], "lan_t": 0, "nets": {}})
	var before := [g.get("name"), g.get("count"), g.lan.is_empty()]
	for k in ["id", "v", "count", "max", "pub"]:
		g[k] = v[k]
	g.name = v.name.substr(0, 20)
	if broker >= 0:
		g.nets[broker] = now
	else:
		# Prefer a real network address over this computer's own loopback.
		if g.lan.is_empty() or ip != "127.0.0.1":
			g.lan = [ip, v.port]
		g.lan_t = now
	games[v.id] = g
	if before != [g.name, g.count, g.lan.is_empty()]:
		changed.emit()


func _sweep(now: int) -> void:
	var dirty := false
	for id in games.keys():
		var g: Dictionary = games[id]
		if not g.lan.is_empty() and now - g.lan_t > LAN_EXPIRE:
			g.lan = []
			dirty = true
		for b in g.nets.keys():
			if now - g.nets[b] > NET_EXPIRE:
				g.nets.erase(b)
		if g.lan.is_empty() and g.nets.is_empty():
			games.erase(id)
			dirty = true
	if dirty:
		changed.emit()
