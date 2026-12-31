class_name RelayLink
extends RefCounted
## One player connected through a message broker instead of directly.
## Messages are bundled (25 packets a second), encrypted, and the reliable ones are
## numbered, confirmed and sent again until they arrive.
## The first broker is the fast lane. When it goes quiet, the second one (slower but
## steady) carries the newest state and everything unconfirmed until it is back.

const QUIET := 300  # ms without a sign of life before the second broker helps
const RESEND_AFTER := 700
const KEEPALIVE := 1000
const TIMEOUT := 12000

var peer := 0
var sid := ""
var key := PackedByteArray()
var brokers: Array[Mqtt] = []
var pace: Array = []
var backups := 0       # packets sent through the second broker
var gap := 0           # longest time without hearing anything, for tests
var out_topic := ""
var in_topic := ""
var out_tag := ""
var in_tag := ""
var heard := 0
var got_bye := false
var rtt := 0           # newest round trip in ms, for the ping display and tests
var rtts: Array = []

var _pkt := 0          # number of my last packet
var _last_pkt := 0     # highest packet number received
var _last_main := 0    # the same, only counting the first broker
var _seq := 0          # number of my last reliable message
var _next := 1         # next reliable message expected
var _early := {}       # reliable messages that arrived too early
var _waiting: Array = []  # [seq, sent_at, kind, msg, args], not confirmed yet
var _loose: Array = []    # unreliable messages for the next packet
var _newest := {}      # newest unreliable message of each sort, for the second broker
var _sent_at := [0, 0]
var _heard_main := 0
var _must_ack := false
var _sent_times := {}


func setup(p_brokers: Array[Mqtt], p_pace: Array, base: String, p_sid: String, p_key: PackedByteArray, as_host: bool) -> void:
	brokers = p_brokers
	pace = p_pace.duplicate()
	if as_host:
		pace[1] *= 2  # two friends share the host's allowance
	sid = p_sid
	key = p_key
	out_tag = "toclient" if as_host else "tohost"
	in_tag = "tohost" if as_host else "toclient"
	out_topic = base + "/s/" + sid + ("/c" if as_host else "/h")
	in_topic = base + "/s/" + sid + ("/h" if as_host else "/c")
	heard = Time.get_ticks_msec()
	_heard_main = heard
	for b in brokers:
		b.subscribe(in_topic)


func close(say_bye: bool) -> void:
	for b in brokers:
		if say_bye:
			b.publish(out_topic, Seal.pack(key, out_tag, ["bye"]))
		b.unsubscribe(in_topic)


func send(kind: int, msg: String, args: Array, unreliable: bool) -> void:
	# deep copy: the caller may change the values before the packet leaves
	if unreliable:
		var m := [kind, msg, args.duplicate(true)]
		_loose.append(m)
		_newest[msg + (str(args[0]) if msg == "st" else "")] = m  # "st" is per body
	else:
		_seq += 1
		_waiting.append([_seq, -RESEND_AFTER, kind, msg, args.duplicate(true)])


func timed_out() -> bool:
	return Time.get_ticks_msec() - heard > TIMEOUT


func tick() -> void:
	var now := Time.get_ticks_msec()
	if brokers[0].ready:
		if now - _sent_at[0] >= pace[0]:
			var rel: Array = []
			for w in _waiting:
				if rel.size() >= 40:
					break
				if now - int(w[1]) >= RESEND_AFTER:
					w[1] = now
					rel.append([w[0], w[2], w[3], w[4]])
			if not rel.is_empty() or not _loose.is_empty() or _must_ack or now - _sent_at[0] >= KEEPALIVE:
				_transmit(0, rel, _loose, now)
				_loose = []
	else:
		_loose = []
	if brokers.size() > 1 and brokers[1].ready and now - _sent_at[1] >= pace[1] and _main_quiet(now):
		var rel: Array = []
		for w in _waiting.slice(0, 40):
			rel.append([w[0], w[2], w[3], w[4]])
		if not rel.is_empty() or not _newest.is_empty() or _must_ack or now - _sent_at[1] >= KEEPALIVE:
			backups += 1
			_transmit(1, rel, _newest.values(), now)
			_newest = {}


## Quiet = I hear nothing on the first broker, or my packets there are not being answered.
func _main_quiet(now: int) -> bool:
	if not brokers[0].ready or now - _heard_main > QUIET:
		return true
	return not _sent_times.is_empty() and now - _sent_times.values()[0] > QUIET + 100


func _transmit(lane: int, rel: Array, loose: Array, now: int) -> void:
	_pkt += 1
	_sent_at[lane] = now
	_must_ack = false
	if lane == 0:
		_sent_times[_pkt] = now
	brokers[lane].publish(out_topic, Seal.pack(key, out_tag, ["m", _pkt, _next - 1, rel, loose, _last_main]))


## Returns the game messages [kind, msg, args] that are ready, in order.
func receive(data: PackedByteArray, from: Mqtt) -> Array:
	var v: Variant = Seal.unpack(key, in_tag, data)
	if not v is Array or v.is_empty():
		return []
	if v[0] is String and v[0] == "bye":
		got_bye = true
		return []
	if v.size() != 6 or not v[1] is int or not v[2] is int or not v[3] is Array or not v[4] is Array or not v[5] is int:
		return []
	var now := Time.get_ticks_msec()
	gap = maxi(gap, now - heard)
	heard = now
	if from == brokers[0]:
		_heard_main = now
		_last_main = maxi(_last_main, v[1])
	if _sent_times.has(v[5]):
		rtt = heard - _sent_times[v[5]]
		rtts.append(rtt)
		for n in _sent_times.keys():
			if n <= v[5]:
				_sent_times.erase(n)
	var acked: int = v[2]
	_waiting = _waiting.filter(func(w: Array) -> bool: return w[0] > acked)
	var out: Array = []
	for r in v[3]:
		_must_ack = true
		if r[0] >= _next:
			_early[r[0]] = [r[1], r[2], r[3]]
	while _early.has(_next):
		out.append(_early[_next])
		_early.erase(_next)
		_next += 1
	if v[1] > _last_pkt:  # an old packet has old positions: skip those
		_last_pkt = v[1]
		out.append_array(v[4])
	return out
