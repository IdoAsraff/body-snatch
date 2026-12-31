class_name Mqtt
extends RefCounted
## Tiny MQTT 3.1.1 client (QoS 0 only) for the free public message brokers.
## Call poll() every frame. Reconnects and subscribes again by itself.

signal message(topic: String, data: PackedByteArray)

const PORT := 1883
const PING_EVERY := 5000
const DEAD_AFTER := 13000

var host := ""
var ready := false
var freeze_until := 0  # tests only: pretend that this service has stopped
var _tcp: StreamPeerTCP
var _resolve := -1
var _retry_at := 0
var _started := 0
var _heard := 0
var _pinged := 0
var _hello_sent := false
var _in := PackedByteArray()
var _out := PackedByteArray()
var _subs := {}


func _init(broker: String) -> void:
	host = broker


func subscribe(topic: String) -> void:
	_subs[topic] = true
	if ready:
		_send_sub(topic)


func unsubscribe(topic: String) -> void:
	if _subs.erase(topic) and ready:
		_packet(0xA2, PackedByteArray([0, 1]) + _str(topic))


func publish(topic: String, data: PackedByteArray) -> void:
	if ready:
		_packet(0x30, _str(topic) + data)


func close() -> void:
	if ready:
		_packet(0xE0, PackedByteArray())
		_flush()
	_drop()


func poll() -> void:
	var now := Time.get_ticks_msec()
	if now < freeze_until:
		return
	if _tcp == null:
		_connect_step(now)
		return
	_tcp.poll()
	var st := _tcp.get_status()
	if st == StreamPeerTCP.STATUS_CONNECTING:
		if now - _started > 8000:
			_drop()
		return
	if st != StreamPeerTCP.STATUS_CONNECTED:
		_drop()
		return
	if not _hello_sent:
		_hello_sent = true
		_heard = now
		_tcp.set_no_delay(true)
		var id := "bs" + Crypto.new().generate_random_bytes(8).hex_encode()
		_packet(0x10, _str("MQTT") + PackedByteArray([4, 2, 0, 30]) + _str(id))
	var n := _tcp.get_available_bytes()
	if n > 0:
		var r := _tcp.get_partial_data(n)
		if r[0] != OK:
			_drop()
			return
		_in.append_array(r[1])
		_heard = now
		_parse()
	if _tcp == null:
		return
	if ready and now - _pinged > PING_EVERY:
		_pinged = now
		_packet(0xC0, PackedByteArray())
	if now - _heard > DEAD_AFTER:
		_drop()
		return
	_flush()


## Looks the name up in the background, so a missing internet connection never freezes the game.
func _connect_step(now: int) -> void:
	if now < _retry_at:
		return
	if _resolve < 0:
		_resolve = IP.resolve_hostname_queue_item(host, IP.TYPE_IPV4)
		if _resolve < 0:
			_retry_at = now + 3000
		return
	var st := IP.get_resolve_item_status(_resolve)
	if st == IP.RESOLVER_STATUS_WAITING:
		return
	var ip := IP.get_resolve_item_address(_resolve) if st == IP.RESOLVER_STATUS_DONE else ""
	IP.erase_resolve_item(_resolve)
	_resolve = -1
	if ip == "":
		_retry_at = now + 3000
		return
	_tcp = StreamPeerTCP.new()
	_started = now
	if _tcp.connect_to_host(ip, PORT) != OK:
		_drop()


func _drop() -> void:
	if _tcp:
		_tcp.disconnect_from_host()
	_tcp = null
	ready = false
	_hello_sent = false
	_in.clear()
	_out.clear()
	_retry_at = Time.get_ticks_msec() + 2000


func _parse() -> void:
	while _in.size() >= 2:
		var length := 0
		var shift := 0
		var i := 1
		while true:
			if i >= _in.size():
				return
			var b := _in[i]
			length |= (b & 127) << shift
			shift += 7
			i += 1
			if b & 128 == 0:
				break
			if i > 4:
				_drop()
				return
		if _in.size() < i + length:
			return
		var type := _in[0] >> 4
		var body := _in.slice(i, i + length)
		_in = _in.slice(i + length)
		if type == 2:
			if body.size() < 2 or body[1] != 0:
				_drop()
				return
			ready = true
			for t in _subs:
				_send_sub(t)
		elif type == 3 and body.size() >= 2:
			var tl := (body[0] << 8) | body[1]
			if body.size() >= 2 + tl:
				message.emit(body.slice(2, 2 + tl).get_string_from_utf8(), body.slice(2 + tl))


func _send_sub(topic: String) -> void:
	_packet(0x82, PackedByteArray([0, 1]) + _str(topic) + PackedByteArray([0]))


func _str(s: String) -> PackedByteArray:
	var b := s.to_utf8_buffer()
	return PackedByteArray([b.size() >> 8, b.size() & 255]) + b


func _packet(head: int, body: PackedByteArray) -> void:
	_out.append(head)
	var n := body.size()
	while true:
		var d := n & 127
		n >>= 7
		_out.append(d | (128 if n > 0 else 0))
		if n == 0:
			break
	_out.append_array(body)


func _flush() -> void:
	if _tcp == null or _out.is_empty():
		return
	var r := _tcp.put_partial_data(_out)
	if r[0] != OK:
		_drop()
	elif r[1] > 0:
		_out = _out.slice(r[1])
