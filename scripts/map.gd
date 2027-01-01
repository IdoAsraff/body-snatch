class_name MapBuilder
## Builds the level (walls, terrain, furniture, stations, lights) and the copyable-object layout.
## One large room. The survivors and every task station sit on a small island in the middle;
## the clutter and terrain the monster hides behind fill the ring around it.
## Coordinates: x east, z south, y up. Metres.

const H := 3.5  # ceiling height
const WALL_T := 0.2
const COL_WALL := Color("#2E3350")
const COL_FLOOR := Color("#4A3F55")
const COL_CEIL := Color("#23263B")
const COL_ISLAND := Color("#574B63")

const SIZE := 28.0
const CENTER := Vector2(14, 14)
const CLEAR_R := 3.6  # no clutter within this distance of the centre

const AREAS := {
	"hall": Rect2(0, 0, SIZE, SIZE),
	"pantry": Rect2(24, 24, 4, 4),
}

# Axis-aligned wall segments [x1, z1, x2, z2], full height
const WALLS := [
	# outer walls
	[0, 0, 28, 0], [0, 28, 28, 28], [0, 0, 0, 28], [28, 0, 28, 28],
	# pantry (south-east corner, door on its north side)
	[24, 24, 25.25, 24], [26.75, 24, 28, 24], [24, 24, 24, 28],
	# terrain: corner L-walls and short segments around the island
	[4.5, 5, 8.5, 5], [4.5, 5, 4.5, 8],
	[19.5, 5, 23.5, 5], [23.5, 5, 23.5, 8],
	[4.5, 23, 8.5, 23], [4.5, 20, 4.5, 23],
	[18, 21, 21, 21],
	[8, 12.5, 8, 15.5], [20, 12.5, 20, 15.5],
	[12.5, 7, 15.5, 7], [12.5, 21, 15.5, 21],
]

# Square pillars [x, z, side], full height
const PILLARS := [[9, 9, 0.8], [19, 9, 0.8], [9, 19, 0.8], [19, 19, 0.8]]

const DOORS := [Vector2(26, 24)]

# [type, x, z, yaw_deg]
const FURNITURE := [
	["shelf", 0.35, 11, 90], ["shelf", 27.65, 14, 90], ["shelf", 11, 0.35, 0], ["shelf", 17, 27.65, 0],
	["cupboard", 0.4, 18, 90], ["cupboard", 20, 0.4, 0],
	["table", 10.5, 23.5, 0], ["table", 24.5, 17, 90], ["table", 3.5, 14, 90],
	["stack", 16.5, 4.5, 0], ["stack", 24, 11, 0], ["stack", 11.5, 25.5, 0], ["stack", 2.8, 2.8, 0],
	["stack", 6.5, 17.5, 0], ["stack", 21.5, 17.5, 0],
]

const FURN_SIZE := {
	"table": Vector3(1.8, 0.85, 0.9), "shelf": Vector3(2.0, 2.2, 0.5),
	"cupboard": Vector3(1.3, 2.1, 0.65), "stack": Vector3(1.6, 2.2, 1.6),
}

# Stations: id -> [x, z, facing x, facing z]. All within reach of WORK_SPOT.
const STATIONS := {
	"screen": [14.0, 12.8, 0, 1],
	"keypad": [15.1, 12.9, 0, 1],
	"lever": [12.7, 14.3, 1, 0],
	"generator": [15.4, 14.3, -1, 0],
}

const WORK_SPOT := Vector3(14.0, 0, 14.3)  # where the survivor doing the tasks stands
const WATCH_SPOT := Vector3(14.0, 0, 15.6)  # where the flashlight holder starts
const SURVIVOR_SPAWNS := [WORK_SPOT, WATCH_SPOT]
const MONSTER_SPAWN := Vector3(26, 0, 26)

const SPOTS := 160
const PROP_R := 0.45  # footprint radius used for clearance
const AGENT_R := 0.6  # half of the 1.2 m minimum path width
const CELL := 0.4
const COVER := 2.2  # target: an object within this distance of every point in the ring

static var _spots: Array = []  # cached fixed "marked spots"


static func area_of(p: Vector3) -> String:
	if in_pantry(p):
		return "pantry"
	return "hall" if AREAS["hall"].has_point(Vector2(p.x, p.z)) else ""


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
	var c := SIZE * 0.5
	_slab(sb, Vector3(c, -0.1, c), Vector3(SIZE + 1, 0.2, SIZE + 1), COL_FLOOR)
	_slab(sb, Vector3(c, H + 0.1, c), Vector3(SIZE + 1, 0.2, SIZE + 1), COL_CEIL)
	for w in WALLS:
		var r := _wall_rect(w)
		_slab(sb, Vector3(r.get_center().x, H * 0.5, r.get_center().y), Vector3(r.size.x, H, r.size.y), COL_WALL)
	for p in PILLARS:
		_slab(sb, Vector3(p[0], H * 0.5, p[1]), Vector3(p[2], H, p[2]), COL_WALL)
	# a faint disc marks the task island
	var island := MeshInstance3D.new()
	island.mesh = Props.cyl(2.2, 2.2, 0.01, 32)
	island.material_override = Props.mat(COL_ISLAND)
	island.position = Vector3(CENTER.x, 0.005, CENTER.y)
	geo.add_child(island)
	var furn := Node3D.new()
	furn.name = "Furniture"
	world.add_child(furn)
	for f in FURNITURE:
		Props.spawn_furniture(furn, f[0], Vector3(f[1], 0, f[2]), f[3])
	var stations := {}
	for id in STATIONS:
		stations[id] = _build_station(world, id)
	return stations


static func _wall_rect(w: Array) -> Rect2:
	return Rect2(Vector2(w[0], w[1]), Vector2.ZERO).expand(Vector2(w[2], w[3])).grow(WALL_T * 0.5)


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
	root.look_at(pos - face, Vector3.UP)  # local -Z points away from the worker, +Z towards them
	var n := Node3D.new()
	root.add_child(n)
	var info := {"id": id, "pos": pos, "face": face, "node": root}
	var box_size := Vector3(0.6, 1.4, 0.3)
	var metal := Color("#6C6A73")
	match id:
		"lever":
			Props.mi(n, Props.box(0.6, 0.9, 0.25), metal, Vector3(0, 0.95, 0.1))
			Props.mi(n, Props.box(0.1, 0.5, 0.1), metal.darkened(0.3), Vector3(0, 0.25, 0.05))
			var pivot := Node3D.new()
			pivot.position = Vector3(0, 1.0, 0.25)
			n.add_child(pivot)
			Props.mi(pivot, Props.cyl(0.03, 0.03, 0.5, 8), Color("#3A3A40"), Vector3(0, 0.25, 0))
			Props.mi(pivot, Props.sph(0.07), Color("#C0392B"), Vector3(0, 0.5, 0))
			pivot.rotation_degrees.x = 35
			info["pivot"] = pivot
			info["label"] = _label(n, "", Vector3(0, 1.75, 0.2))
		"keypad":
			Props.mi(n, Props.box(0.08, 1.0, 0.08), metal.darkened(0.3), Vector3(0, 0.5, 0))
			Props.mi(n, Props.box(0.5, 0.65, 0.08), metal, Vector3(0, 1.3, 0.05))
			for r in 4:
				for c in 2:
					Props.mi(n, Props.box(0.12, 0.09, 0.04), Color("#B8B4A8"), Vector3(-0.08 + c * 0.16, 1.48 - r * 0.12, 0.1))
			info["label"] = _label(n, "KEYPAD", Vector3(0, 1.75, 0.1))
			box_size = Vector3(0.5, 1.6, 0.2)
		"screen":
			for x in [-0.6, 0.6]:
				Props.mi(n, Props.box(0.08, 1.2, 0.08), metal.darkened(0.3), Vector3(x, 0.6, 0))
			Props.mi(n, Props.box(1.5, 0.8, 0.08), Color("#2A2D33"), Vector3(0, 1.6, 0.05))
			Props.mi(n, Props.box(1.38, 0.66, 0.02), Color("#123A2A"), Vector3(0, 1.6, 0.1))
			var l := _label(n, "", Vector3(0, 1.6, 0.12), 90)
			l.modulate = Color("#7CFFB0")
			info["label"] = l
			box_size = Vector3(1.5, 2.0, 0.2)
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
	return info


## Distance in xz from p to the spot in front of a station where it is used.
static func station_dist(id: String, p: Vector3) -> float:
	var s: Array = STATIONS[id]
	return Vector2(p.x, p.z).distance_to(Vector2(s[0] + s[2] * 0.5, s[1] + s[3] * 0.5))


# ------------------------------------------------------------------ object spots

## Obstacles as rects (world xz): walls, pillars, furniture, stations.
static func obstacles() -> Array:
	var out: Array = []
	for w in WALLS:
		out.append(_wall_rect(w))
	for p in PILLARS:
		out.append(Rect2(Vector2(p[0], p[1]) - Vector2(p[2], p[2]) * 0.5, Vector2(p[2], p[2])))
	for f in FURNITURE:
		var size: Vector3 = FURN_SIZE[f[0]]
		var ext := Vector2(size.x, size.z) if int(f[3]) % 180 == 0 else Vector2(size.z, size.x)
		out.append(Rect2(Vector2(f[1], f[2]) - ext * 0.5, ext))
	for id in STATIONS:
		var s: Array = STATIONS[id]
		out.append(Rect2(Vector2(s[0], s[1]) - Vector2(0.6, 0.6), Vector2(1.2, 1.2)))
	return out


static func _rect_dist(r: Rect2, p: Vector2) -> float:
	var dx := maxf(maxf(r.position.x - p.x, 0.0), p.x - r.end.x)
	var dz := maxf(maxf(r.position.y - p.y, 0.0), p.y - r.end.y)
	return sqrt(dx * dx + dz * dz)


## Where clutter may go: inside the room, outside the island and the pantry, clear of the door.
static func _clutter_ok(p: Vector2) -> bool:
	if p.distance_to(CENTER) < CLEAR_R + PROP_R:
		return false
	if AREAS["pantry"].grow(0.6).has_point(p):
		return false
	for d in DOORS:
		if p.distance_to(d) < 1.6:
			return false
	return AREAS["hall"].grow(-PROP_R - WALL_T * 0.5).has_point(p)


## Fixed marked spots (deterministic). Cached.
static func spots() -> Array:
	if not _spots.is_empty():
		return _spots
	var rect: Rect2 = AREAS["hall"]
	var obs := obstacles()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var nx := int(rect.size.x / CELL)
	var nz := int(rect.size.y / CELL)
	# blocked grid for an agent of radius AGENT_R
	var blocked := PackedByteArray()
	blocked.resize(nx * nz)
	for ix in nx:
		for iz in nz:
			var p := rect.position + Vector2((ix + 0.5) * CELL, (iz + 0.5) * CELL)
			var b := false
			for o in obs:
				if _rect_dist(o, p) < AGENT_R:
					b = true
					break
			blocked[ix * nz + iz] = 1 if b else 0
	var base_components := _components(blocked, nx, nz)
	var out: Array = []
	var tries := 0
	while out.size() < SPOTS and tries < 12000:
		tries += 1
		var p: Vector2
		var r := rng.randf()
		if not out.is_empty() and r < 0.45:
			var anchor: Vector2 = out[rng.randi() % out.size()]
			p = anchor + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.85, 1.25)
		elif r < 0.65:
			# hug an obstacle
			var o: Rect2 = obs[rng.randi() % obs.size()]
			var e := o.grow(PROP_R + 0.02)
			var t := rng.randf()
			match rng.randi() % 4:
				0: p = Vector2(lerpf(e.position.x, e.end.x, t), e.position.y)
				1: p = Vector2(lerpf(e.position.x, e.end.x, t), e.end.y)
				2: p = Vector2(e.position.x, lerpf(e.position.y, e.end.y, t))
				_: p = Vector2(e.end.x, lerpf(e.position.y, e.end.y, t))
		else:
			p = Vector2(rng.randf_range(rect.position.x, rect.end.x), rng.randf_range(rect.position.y, rect.end.y))
		if not _clutter_ok(p):
			continue
		var ok := true
		for s in out:
			if p.distance_to(s) < 0.85:
				ok = false
				break
		if not ok:
			continue
		for o in obs:
			if _rect_dist(o, p) < PROP_R:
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
		out.append(p)
	_spots = out
	return out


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


## Sample points of the clutter ring, used to check cover.
static func ring_points() -> Array:
	var out: Array = []
	var obs := obstacles()
	for ix in 28:
		for iz in 28:
			var q := Vector2(ix + 0.5, iz + 0.5)
			if q.distance_to(CENTER) < CLEAR_R or AREAS["pantry"].has_point(q):
				continue
			var inside := false
			for o in obs:
				if o.has_point(q):
					inside = true
					break
			if not inside:
				out.append(q)
	return out


## Cover that is always there: furniture, pillars, and points along the walls.
static func fixed_cover() -> Array:
	var out: Array = []
	for f in FURNITURE:
		out.append(Vector2(f[1], f[2]))
	for p in PILLARS:
		out.append(Vector2(p[0], p[1]))
	for w in WALLS:
		var a := Vector2(w[0], w[1])
		var b := Vector2(w[2], w[3])
		var n := maxi(1, int(a.distance_to(b) / 1.5))
		for k in n + 1:
			out.append(a.lerp(b, float(k) / n))
	return out


## Host: picks this round's objects. Returns [[type, x, z, yaw], ...].
static func generate_layout(rng: RandomNumberGenerator) -> Array:
	var sp := spots()
	var n := mini(Config.i("objects"), sp.size())
	var pool: Array = range(sp.size())
	_shuffle(rng, pool)
	var chosen: Array = []
	# cover the ring: while some point is > COVER m from any object or fixed cover, add the
	# free spot nearest to the worst point; then fill the rest at random
	var pts := ring_points()
	var best_d := PackedFloat32Array()
	best_d.resize(pts.size())
	best_d.fill(99.0)
	var cover := fixed_cover()
	for j in pts.size():
		for c in cover:
			best_d[j] = minf(best_d[j], pts[j].distance_to(c))
	while chosen.size() < n and not pool.is_empty():
		var worst := 0
		for j in pts.size():
			if best_d[j] > best_d[worst]:
				worst = j
		if best_d[worst] <= COVER:
			break
		var best_k: int = pool[0]
		for k in pool:
			if sp[k].distance_to(pts[worst]) < sp[best_k].distance_to(pts[worst]):
				best_k = k
		chosen.append(best_k)
		pool.erase(best_k)
		for j in pts.size():
			best_d[j] = minf(best_d[j], pts[j].distance_to(sp[best_k]))
	for k in pool:
		if chosen.size() >= n:
			break
		chosen.append(k)
	var types: Array = []
	for t in Props.TYPES:
		for j in Config.i("min_per_type"):
			types.append(t)
	while types.size() < chosen.size():
		types.append(Props.TYPES[rng.randi() % Props.TYPES.size()])
	_shuffle(rng, types)
	var out: Array = []
	for j in chosen.size():
		var p: Vector2 = sp[chosen[j]]
		out.append([types[j], p.x, p.y, rng.randf() * TAU])
	return out


static func _shuffle(rng: RandomNumberGenerator, a: Array) -> void:
	for j in range(a.size() - 1, 0, -1):
		var k := rng.randi() % (j + 1)
		var t: Variant = a[j]
		a[j] = a[k]
		a[k] = t
