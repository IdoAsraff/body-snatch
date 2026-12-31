class_name Stun
extends RefCounted
## Asks a public STUN server which internet address and port a UDP socket has.

const SERVERS := [["stun.l.google.com", 19302], ["stun.cloudflare.com", 3478]]

static var _ips := {}


## Look the server names up in the background. Await once before ask().
static func resolve(tree: SceneTree) -> void:
	var jobs := {}
	for s in SERVERS:
		if not _ips.has(s[0]):
			jobs[s] = IP.resolve_hostname_queue_item(s[0], IP.TYPE_IPV4)
	var end := Time.get_ticks_msec() + 1500
	while not jobs.is_empty() and Time.get_ticks_msec() < end:
		for s in jobs.keys():
			var st := IP.get_resolve_item_status(jobs[s])
			if st == IP.RESOLVER_STATUS_WAITING:
				continue
			if st == IP.RESOLVER_STATUS_DONE:
				_ips[s[0]] = IP.get_resolve_item_address(jobs[s])
			IP.erase_resolve_item(jobs[s])
			jobs.erase(s)
		await tree.process_frame
	for s in jobs:
		IP.erase_resolve_item(jobs[s])


static func addresses() -> Array:
	var out: Array = []
	for s in SERVERS:
		if _ips.get(s[0], "") != "":
			out.append([_ips[s[0]], s[1]])
	return out


static func request() -> PackedByteArray:
	return PackedByteArray([0, 1, 0, 0, 0x21, 0x12, 0xA4, 0x42]) + Crypto.new().generate_random_bytes(12)


## Returns [ip, port] or [].
static func ask(tree: SceneTree, udp: PacketPeerUDP, timeout_ms := 1500) -> Array:
	var req := request()
	var start := Time.get_ticks_msec()
	var again := 0
	while Time.get_ticks_msec() - start < timeout_ms:
		if Time.get_ticks_msec() >= again:
			again = Time.get_ticks_msec() + 400
			for a in addresses():
				udp.set_dest_address(a[0], a[1])
				udp.put_packet(req)
		while udp.get_available_packet_count() > 0:
			var r := parse(udp.get_packet(), req)
			if not r.is_empty():
				return r
		await tree.process_frame
	return []


static func parse(d: PackedByteArray, req: PackedByteArray) -> Array:
	if d.size() < 20 or d[0] != 1 or d[1] != 1 or d.slice(4, 20) != req.slice(4, 20):
		return []
	var i := 20
	while i + 4 <= d.size():
		var type := (d[i] << 8) | d[i + 1]
		var length := (d[i + 2] << 8) | d[i + 3]
		if type == 0x20 and length >= 8 and i + 12 <= d.size() and d[i + 5] == 1:
			var port := ((d[i + 6] << 8) | d[i + 7]) ^ 0x2112
			return ["%d.%d.%d.%d" % [d[i + 8] ^ 0x21, d[i + 9] ^ 0x12, d[i + 10] ^ 0xA4, d[i + 11] ^ 0x42], port]
		i += 4 + length + (4 - length % 4) % 4
	return []
