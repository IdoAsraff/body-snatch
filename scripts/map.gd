class_name MapBuilder
## Builds the level (walls, furniture, stations, lights) and the copyable-object layout.
## Coordinates: x east, z south, y up. Metres.

const H := 3.0  # ceiling height
const WALL_T := 0.2
const COL_WALL := Color("#2E3350")
const COL_FLOOR := Color("#4A3F55")
const COL_CEIL := Color("#23263B")

const AREAS := {
	"kitchen": Rect2(0, 0, 10, 10),
	"storage": Rect2(18, 0, 10, 10),
	"front": Rect2(10, 0.5, 8, 3),
	"back": Rect2(10, 6.5, 8, 3),
	"pantry": Rect2(12, 9.5, 4, 4),
}

# Axis-aligned wall segments [x1, z1, x2, z2]
const WALLS := [
	# kitchen
	[0, 0, 10, 0], [0, 10, 10, 10], [0, 0, 0, 10],
	[10, 0, 10, 1.25], [10, 2.75, 10, 7.25], [10, 8.75, 10, 10],
	# storage
	[18, 0, 28, 0], [18, 10, 28, 10], [28, 0, 28, 10],
	[18, 0, 18, 1.25], [18, 2.75, 18, 7.25], [18, 8.75, 18, 10],
	# front hall
	[10, 0.5, 18, 0.5], [10, 3.5, 18, 3.5],
	# back hall
	[10, 6.5, 18, 6.5], [10, 9.5, 13.25, 9.5], [14.75, 9.5, 18, 9.5],
	# pantry
	[12, 9.5, 12, 13.5], [16, 9.5, 16, 13.5], [12, 13.5, 16, 13.5],
	# interior walls, 5 m, full height
	[3, 2.5, 3, 7.5], [25, 2.5, 25, 7.5],
]

const DOORS := [Vector2(10, 2), Vector2(10, 8), Vector2(18, 2), Vector2(18, 8), Vector2(14, 9.5)]

# [type, x, z, yaw_deg]
const FURNITURE := [
	["table", 6.3, 5.0, 0], ["shelf", 0.35, 5.0, 90], ["cupboard", 9.6, 5.0, 90], ["shelf", 1.8, 0.35, 0],
	["cupboard", 18.4, 5.0, 90], ["shelf", 21.6, 5.0, 90], ["shelf", 27.65, 5.0, 90], ["table", 26.2, 8.6, 0],
]

# Stations: id -> [x, z, facing x, facing z, room]
const STATIONS := {
	"lever_k": [6.5, 0.15, 0, 1, "kitchen"],
	"keypad": [6.5, 9.85, 0, -1, "kitchen"],
	"screen": [21.5, 0.12, 0, 1, "storage"],
	"lever_s": [21.5, 9.85, 0, -1, "storage"],
	"generator": [15.9, 6.95, 0, 1, "back"],
}

const SURVIVOR_SPAWNS := [Vector3(8.3, 0, 3.6), Vector3(8.3, 0, 6.4)]
const MONSTER_SPAWN := Vector3(14, 0, 11.5)

const HALL_SPOTS := {
	"front": [Vector2(11.4, 0.95), Vector2(13.2, 0.95), Vector2(15.0, 0.95), Vector2(16.6, 0.95),
			Vector2(12.2, 3.05), Vector2(13.7, 3.05), Vector2(15.2, 3.05), Vector2(16.9, 3.05)],
	"back": [Vector2(11.4, 6.95), Vector2(12.7, 6.95), Vector2(14.0, 6.95), Vector2(17.2, 6.95),
			Vector2(11.2, 9.05), Vector2(12.3, 9.05), Vector2(15.7, 9.05), Vector2(16.9, 9.05)],
	"pantry": [Vector2(12.45, 10.6), Vector2(12.45, 12.0), Vector2(13.3, 13.05),
			Vector2(14.7, 13.05), Vector2(15.55, 12.0), Vector2(15.55, 10.6)],
}

const ROOM_SPOTS := 32
const PROP_R := 0.45  # footprint radius used for clearance
const AGENT_R := 0.6  # half of the 1.2 m minimum path width
const CELL := 0.2
const COVER := 2.2  # target: an object within this distance of every point in a room

static var _room_spots := {}  # cached fixed "marked spots" per room


static func area_of(p: Vector3) -> String:
	for k in AREAS:
		if AREAS[k].has_point(Vector2(p.x, p.z)):
			return k
	return ""


static func in_pantry(p: Vector3) -> bool:
	return AREAS["pantry"].grow(-0.05).has_point(Vector2(p.x, p.z))


# ------------------------------------------------------------------ geometry

static func build(world: Node3D) -> Dictionary:
	var geo := Node3D.new()
	geo.name = "Geometry"
	world.add_child(geo)
	var sb := StaticBody3D.new()
	sb.collision_layer = Props.L_WORLD
	sb.collision_mask = 0
	geo.add_child(sb)
	# floor & ceiling
	_slab(sb, Vector3(14, -0.1, 7), Vector3(30, 0.2, 16), COL_FLOOR)
	_slab(sb, Vector3(14, H + 0.1, 7), Vector3(30, 0.2, 16), COL_CEIL)
	for w in WALLS:
		var a := Vector2(w[0], w[1])
		var b := Vector2(w[2], w[3])
		var c := (a + b) * 0.5
		var size: Vector3
		if is_equal_approx(a.x, b.x):
			size = Vector3(WALL_T, H, absf(b.y - a.y) + WALL_T)
		else:
			size = Vector3(absf(b.x - a.x) + WALL_T, H, WALL_T)
		_slab(sb, Vector3(c.x, H * 0.5, c.y), size, COL_WALL)
	var furn := Node3D.new()
	furn.name = "Furniture"
	world.add_child(furn)
	for f in FURNITURE:
		Props.spawn_furniture(furn, f[0], Vector3(f[1], 0, f[2]), f[3])
	var stations := {}
	for id in STATIONS:
		stations[id] = _build_station(world, id)
	return stations


static func _slab(sb: StaticBody3D, center: Vector3, size: Vector3, color: Color) -> void:
	var m := MeshInstance3D.new()
	m.mesh = Props.box(size.x, size.y, size.z)
	m.material_override = Props.mat(color)
	m.position = center
	sb.add_child(m)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = center
	sb.add_child(cs)


static func _label(parent: Node3D, text: String, pos: Vector3, size := 48) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.004
	l.shaded = true
	l.double_sided = false
	l.modulate = Color("#E8E0C8")
	l.outline_size = 0
	l.position = pos
	parent.add_child(l)
	return l


static func _build_station(world: Node3D, id: String) -> Dictionary:
	var s: Array = STATIONS[id]
	var pos := Vector3(s[0], 0, s[1])
	var face := Vector3(s[2], 0, s[3])
	var root := StaticBody3D.new()
	root.name = id
	root.collision_layer = Props.L_FURN
	root.position = pos
	world.add_child(root)
	root.look_at(pos - face, Vector3.UP)  # local -Z points away from the room, +Z into it
	var n := Node3D.new()
	root.add_child(n)
	var info := {"id": id, "pos": pos, "face": face, "front": pos + face * 0.9, "room": s[4], "node": root}
	var box_size := Vector3(0.6, 1.4, 0.3)
	var metal := Color("#6C6A73")
	match id:
		"lever_k", "lever_s":
			Props.mi(n, Props.box(0.6, 0.9, 0.25), metal, Vector3(0, 0.95, 0.1))
			var pivot := Node3D.new()
			pivot.position = Vector3(0, 1.0, 0.25)
			n.add_child(pivot)
			Props.mi(pivot, Props.cyl(0.03, 0.03, 0.5, 8), Color("#3A3A40"), Vector3(0, 0.25, 0))
			Props.mi(pivot, Props.sph(0.07), Color("#C0392B"), Vector3(0, 0.5, 0))
			pivot.rotation_degrees.x = 35
			info["pivot"] = pivot
			info["label"] = _label(n, "", Vector3(0, 1.75, 0.2))
		"keypad":
			Props.mi(n, Props.box(0.5, 0.65, 0.08), metal, Vector3(0, 1.3, 0.05))
			for r in 4:
				for c in 2:
					Props.mi(n, Props.box(0.12, 0.09, 0.04), Color("#B8B4A8"), Vector3(-0.08 + c * 0.16, 1.48 - r * 0.12, 0.1))
			info["label"] = _label(n, "KEYPAD", Vector3(0, 1.75, 0.1))
			box_size = Vector3(0.6, 1.0, 0.2)
		"screen":
			Props.mi(n, Props.box(1.5, 0.8, 0.08), Color("#2A2D33"), Vector3(0, 1.6, 0.05))
			Props.mi(n, Props.box(1.38, 0.66, 0.02), Color("#123A2A"), Vector3(0, 1.6, 0.1))
			var l := _label(n, "", Vector3(0, 1.6, 0.12), 150)
			l.modulate = Color("#7CFFB0")
			info["label"] = l
			box_size = Vector3(1.5, 1.0, 0.2)
		"generator":
			Props.mi(n, Props.box(1.0, 1.0, 0.7), Color("#5E6B57"), Vector3(0, 0.5, 0.0))
			Props.mi(n, Props.cyl(0.12, 0.12, 0.3), Color("#3A3A40"), Vector3(0.3, 1.15, -0.1))
			Props.mi(n, Props.box(0.5, 0.25, 0.04), Color("#1E2420"), Vector3(-0.1, 0.75, 0.36))
			var l := _label(n, "", Vector3(-0.1, 0.75, 0.39), 40)
			l.modulate = Color("#9CFF6A")
			info["label"] = l
			box_size = Vector3(1.0, 1.0, 0.7)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = box_size
	cs.shape = bs
	cs.position = Vector3(0, box_size.y * 0.5, 0)
	root.add_child(cs)
	var light := OmniLight3D.new()
	light.light_color = Color("#FFD9A0")
	light.position = Vector3(0, 1.9, 0.7)
	light.shadow_enabled = false
	n.add_child(light)
	info["light"] = light
	info["half"] = Vector2(box_size.x, box_size.z) * 0.5
	return info


# ------------------------------------------------------------------ object spots

## Obstacles of a room as rects (world xz): interior walls, furniture, stations.
static func _obstacles(rect: Rect2) -> Array:
	var out: Array = []
	for w in WALLS:
		var a := Vector2(w[0], w[1])
		var b := Vector2(w[2], w[3])
		var r := Rect2(a, Vector2.ZERO).expand(b).grow(WALL_T * 0.5)
		if rect.grow(-0.3).intersects(r):
			out.append(r)
	for f in FURNITURE:
		var size: Vector3 = {"table": Vector3(1.8, 0.85, 0.9), "shelf": Vector3(2.0, 2.2, 0.5), "cupboard": Vector3(1.3, 2.1, 0.65)}[f[0]]
		var ext := Vector2(size.x, size.z) if int(f[3]) % 180 == 0 else Vector2(size.z, size.x)
		var r := Rect2(Vector2(f[1], f[2]) - ext * 0.5, ext)
		if rect.intersects(r):
			out.append(r)
	for id in STATIONS:
		var s: Array = STATIONS[id]
		var r := Rect2(Vector2(s[0], s[1]) - Vector2(0.75, 0.4), Vector2(1.5, 0.8))
		if rect.intersects(r):
			out.append(r)
	return out


static func _rect_dist(r: Rect2, p: Vector2) -> float:
	var dx := maxf(maxf(r.position.x - p.x, 0.0), p.x - r.end.x)
	var dz := maxf(maxf(r.position.y - p.y, 0.0), p.y - r.end.y)
	return sqrt(dx * dx + dz * dz)


## Points that must stay clear: door approaches, station fronts, spawns.
static func _keep_clear() -> Array:
	var out: Array = []
	for d in DOORS:
		out.append([d, 1.6])
	for id in STATIONS:
		var s: Array = STATIONS[id]
		out.append([Vector2(s[0] + s[2] * 0.9, s[1] + s[3] * 0.9), 1.2])
	for sp in SURVIVOR_SPAWNS:
		out.append([Vector2(sp.x, sp.z), 1.0])
	return out


## Fixed marked spots for a room (deterministic). Cached.
static func room_spots(room: String) -> Array:
	if _room_spots.has(room):
		return _room_spots[room]
	var rect: Rect2 = AREAS[room]
	var obstacles := _obstacles(rect)
	var clear := _keep_clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(room) + 4242
	var nx := int(rect.size.x / CELL)
	var nz := int(rect.size.y / CELL)
	# blocked grid for an agent of radius AGENT_R
	var blocked := PackedByteArray()
	blocked.resize(nx * nz)
	for ix in nx:
		for iz in nz:
			var p := rect.position + Vector2((ix + 0.5) * CELL, (iz + 0.5) * CELL)
			var b := p.x - rect.position.x < AGENT_R or rect.end.x - p.x < AGENT_R \
					or p.y - rect.position.y < AGENT_R or rect.end.y - p.y < AGENT_R
			for o in obstacles:
				if _rect_dist(o, p) < AGENT_R:
					b = true
			blocked[ix * nz + iz] = 1 if b else 0
	var base_components := _components(blocked, nx, nz)
	var spots: Array = []
	var tries := 0
	while spots.size() < ROOM_SPOTS and tries < 6000:
		tries += 1
		var p: Vector2
		var r := rng.randf()
		if not spots.is_empty() and r < 0.45:
			var anchor: Vector2 = spots[rng.randi() % spots.size()]
			p = anchor + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.85, 1.25)
		elif r < 0.75:
			var t := rng.randf()
			match rng.randi() % 4:
				0: p = Vector2(lerpf(rect.position.x, rect.end.x, t), rect.position.y + PROP_R)
				1: p = Vector2(lerpf(rect.position.x, rect.end.x, t), rect.end.y - PROP_R)
				2: p = Vector2(rect.position.x + PROP_R, lerpf(rect.position.y, rect.end.y, t))
				_: p = Vector2(rect.end.x - PROP_R, lerpf(rect.position.y, rect.end.y, t))
		else:
			p = Vector2(rng.randf_range(rect.position.x, rect.end.x), rng.randf_range(rect.position.y, rect.end.y))
		if not rect.grow(-PROP_R + 0.01).has_point(p):
			continue
		var ok := true
		for s in spots:
			if p.distance_to(s) < 0.85:
				ok = false
				break
		if not ok:
			continue
		for o in obstacles:
			if _rect_dist(o, p) < PROP_R:
				ok = false
				break
		for c in clear:
			if p.distance_to(c[0]) < c[1]:
				ok = false
				break
		if not ok:
			continue
		# walkability: occupying this spot must not split the free space into more parts
		var trial := blocked.duplicate()
		var rr := PROP_R + AGENT_R
		for ix in range(maxi(0, int((p.x - rr - rect.position.x) / CELL)), mini(nx, int((p.x + rr - rect.position.x) / CELL) + 1)):
			for iz in range(maxi(0, int((p.y - rr - rect.position.y) / CELL)), mini(nz, int((p.y + rr - rect.position.y) / CELL) + 1)):
				var cp := rect.position + Vector2((ix + 0.5) * CELL, (iz + 0.5) * CELL)
				if cp.distance_to(p) < rr:
					trial[ix * nz + iz] = 1
		if _components(trial, nx, nz) > base_components:
			continue
		blocked = trial
		spots.append(p)
	_room_spots[room] = spots
	return spots


static func _components(blocked: PackedByteArray, nx: int, nz: int) -> int:
	var seen := PackedByteArray()
	seen.resize(nx * nz)
	var count := 0
	var stack := PackedInt32Array()
	for start in nx * nz:
		if blocked[start] == 1 or seen[start] == 1:
			continue
		count += 1
		var size := 0
		stack.append(start)
		seen[start] = 1
		while not stack.is_empty():
			var c := stack[stack.size() - 1]
			stack.remove_at(stack.size() - 1)
			size += 1
			var ix := c / nz
			var iz := c % nz
			for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
				var jx: int = ix + d[0]
				var jz: int = iz + d[1]
				if jx < 0 or jz < 0 or jx >= nx or jz >= nz:
					continue
				var j := jx * nz + jz
				if blocked[j] == 0 and seen[j] == 0:
					seen[j] = 1
					stack.append(j)
		if size < 3:
			count -= 1  # ignore specks of a few cells
	return count


## Host: picks this round's objects. Returns [[type, x, z, yaw], ...].
static func generate_layout(rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	for room in ["kitchen", "storage"]:
		out.append_array(_fill(rng, room_spots(room), Config.i("objects_room"), room, Config.i("min_per_type")))
	for hall in ["front", "back", "pantry"]:
		var n := Config.i("objects_pantry") if hall == "pantry" else Config.i("objects_hall")
		out.append_array(_fill(rng, HALL_SPOTS[hall], n, hall, 0))
	return out


static func _fill(rng: RandomNumberGenerator, spots: Array, n: int, area: String, min_per_type: int) -> Array:
	n = mini(n, spots.size())
	var pool: Array = range(spots.size())
	_shuffle(rng, pool)
	var chosen: Array = []
	# guarantee objects near each station in this area
	for id in STATIONS:
		var s: Array = STATIONS[id]
		if s[4] != area:
			continue
		var sp := Vector2(s[0], s[1])
		var have := 0
		for k in chosen:
			if spots[k].distance_to(sp) <= 4.0:
				have += 1
		for k in pool.duplicate():
			if have >= Config.i("station_objects") or chosen.size() >= n:
				break
			if spots[k].distance_to(sp) <= 4.0:
				chosen.append(k)
				pool.erase(k)
				have += 1
	# cover the room: while some point is > COVER m from any object/furniture, add the
	# free spot nearest to the worst point; then fill the rest at random
	if AREAS[area].size.x >= 10.0:
		var cover_pts: Array = []
		for f in FURNITURE:
			if AREAS[area].has_point(Vector2(f[1], f[2])):
				cover_pts.append(Vector2(f[1], f[2]))
		while chosen.size() < n and not pool.is_empty():
			var worst := _worst_point(area, spots, chosen, cover_pts)
			if worst[1] <= COVER:
				break
			var best_k: int = pool[0]
			for k in pool:
				if spots[k].distance_to(worst[0]) < spots[best_k].distance_to(worst[0]):
					best_k = k
			chosen.append(best_k)
			pool.erase(best_k)
	for k in pool:
		if chosen.size() >= n:
			break
		chosen.append(k)
	var types: Array = []
	for t in Props.TYPES:
		for j in min_per_type:
			types.append(t)
	while types.size() < chosen.size():
		types.append(Props.TYPES[rng.randi() % Props.TYPES.size()])
	_shuffle(rng, types)
	var out: Array = []
	for j in chosen.size():
		var p: Vector2 = spots[chosen[j]]
		out.append([types[j], p.x, p.y, rng.randf() * TAU])
	return out


## [point, distance] of the room point farthest from any chosen spot or furniture.
static func _worst_point(area: String, spots: Array, chosen: Array, extra: Array) -> Array:
	var rect: Rect2 = AREAS[area]
	var pts: Array = extra.duplicate()
	for k in chosen:
		pts.append(spots[k])
	var worst := [rect.get_center(), 0.0]
	for ix in 20:
		for iz in 20:
			var q := rect.position + Vector2((ix + 0.5) * rect.size.x / 20.0, (iz + 0.5) * rect.size.y / 20.0)
			var best := 99.0
			for p in pts:
				best = minf(best, q.distance_to(p))
			if best > worst[1]:
				worst = [q, best]
	return worst


static func _shuffle(rng: RandomNumberGenerator, a: Array) -> void:
	for j in range(a.size() - 1, 0, -1):
		var k := rng.randi() % (j + 1)
		var t: Variant = a[j]
		a[j] = a[k]
		a[k] = t
