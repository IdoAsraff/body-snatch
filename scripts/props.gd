class_name Props
## Primitive-mesh builders for the copyable objects and fixed furniture.
## The monster's disguise uses exactly the same builder, so it is identical.

const TYPES := ["chair", "crate", "bin", "lamp", "plant", "barrel", "box", "stool"]

# Collision layers
const L_WORLD := 1
const L_FURN := 2
const L_PROP := 4
const L_BODY := 8
const VIS_SELF := 2  # render layer for a body's own skin (hidden from its own camera)

static var _mats := {}


static func mat(c: Color, unshaded := false) -> StandardMaterial3D:
	var key := c.to_html() + ("u" if unshaded else "")
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.9
		if unshaded:
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mats[key] = m
	return _mats[key]


static func mi(parent: Node3D, mesh: Mesh, color: Color, pos: Vector3, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat(color)
	m.position = pos
	m.rotation_degrees = rot_deg
	parent.add_child(m)
	return m


static func box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b


static func cyl(top: float, bottom: float, h: float, segs := 16) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	return c


static func sph(r: float, h := -1.0) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0 if h < 0 else h
	s.radial_segments = 16
	s.rings = 8
	return s


static func capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	return c


## Visual for a copyable object. Origin at floor level, centred.
static func build(type: String) -> Node3D:
	var n := Node3D.new()
	n.name = type
	match type:
		"chair":
			var wood := Color("#8B5E3C")
			mi(n, box(0.5, 0.08, 0.5), wood, Vector3(0, 0.46, 0))
			for x in [-0.2, 0.2]:
				for z in [-0.2, 0.2]:
					mi(n, cyl(0.035, 0.035, 0.46, 8), wood.darkened(0.2), Vector3(x, 0.23, z))
			mi(n, box(0.5, 0.48, 0.08), wood, Vector3(0, 0.74, 0.21))
			mi(n, box(0.5, 0.1, 0.1), wood.darkened(0.15), Vector3(0, 1.0, 0.21))
		"crate":
			var c := Color("#9C7A4D")
			var d := Color("#6E5235")
			mi(n, box(0.72, 0.72, 0.72), c, Vector3(0, 0.36, 0))
			for x in [-0.35, 0.35]:
				for z in [-0.35, 0.35]:
					mi(n, box(0.1, 0.76, 0.1), d, Vector3(x, 0.38, z))
			mi(n, box(0.06, 0.95, 0.12), d, Vector3(0, 0.36, -0.37), Vector3(0, 0, 45))
			mi(n, box(0.06, 0.95, 0.12), d, Vector3(0, 0.36, 0.37), Vector3(0, 0, -45))
		"bin":
			var c := Color("#7D6B5D")
			mi(n, cyl(0.28, 0.21, 0.7), c, Vector3(0, 0.35, 0))
			mi(n, cyl(0.31, 0.31, 0.06), c.darkened(0.25), Vector3(0, 0.71, 0))
			mi(n, cyl(0.25, 0.25, 0.02), Color("#2B2420"), Vector3(0, 0.735, 0))
		"lamp":
			var base := Color("#5A4636")
			mi(n, cyl(0.2, 0.22, 0.06), base, Vector3(0, 0.03, 0))
			mi(n, cyl(0.025, 0.025, 1.4, 8), base, Vector3(0, 0.75, 0))
			mi(n, cyl(0.12, 0.28, 0.32), Color("#C9A77E"), Vector3(0, 1.55, 0))
			mi(n, sph(0.06), Color("#E2D6B8"), Vector3(0, 1.44, 0))
		"plant":
			var pot := Color("#B5603A")
			var leaf := Color("#6B7F45")
			mi(n, cyl(0.24, 0.17, 0.4), pot, Vector3(0, 0.2, 0))
			mi(n, cyl(0.26, 0.26, 0.05), pot.darkened(0.2), Vector3(0, 0.4, 0))
			mi(n, sph(0.3), leaf, Vector3(0, 0.68, 0))
			mi(n, sph(0.22), leaf.lightened(0.08), Vector3(0.14, 0.9, 0.05))
			mi(n, sph(0.2), leaf.darkened(0.1), Vector3(-0.12, 0.86, -0.1))
		"barrel":
			var c := Color("#8A5A3B")
			var hoop := Color("#4A3B30")
			mi(n, cyl(0.29, 0.29, 0.9), c, Vector3(0, 0.45, 0))
			mi(n, cyl(0.33, 0.33, 0.42), c.lightened(0.05), Vector3(0, 0.45, 0))
			for y in [0.12, 0.78]:
				mi(n, cyl(0.31, 0.31, 0.06), hoop, Vector3(0, y, 0))
			for y in [0.26, 0.64]:
				mi(n, cyl(0.345, 0.345, 0.05), hoop, Vector3(0, y, 0))
		"box":
			var c := Color("#C49A6C")
			mi(n, box(0.62, 0.45, 0.5), c, Vector3(0, 0.225, 0))
			mi(n, box(0.64, 0.01, 0.1), Color("#D8C29A"), Vector3(0, 0.455, 0))
			mi(n, box(0.62, 0.02, 0.24), c.darkened(0.1), Vector3(0, 0.5, -0.3), Vector3(-40, 0, 0))
			mi(n, box(0.62, 0.02, 0.24), c.darkened(0.1), Vector3(0, 0.5, 0.3), Vector3(40, 0, 0))
		"stool":
			var c := Color("#A0703F")
			mi(n, cyl(0.21, 0.21, 0.07), c, Vector3(0, 0.6, 0))
			for k in 3:
				var a := TAU * k / 3.0
				mi(n, cyl(0.03, 0.035, 0.62, 8), c.darkened(0.25),
						Vector3(cos(a) * 0.14, 0.3, sin(a) * 0.14),
						Vector3(sin(a) * 8.0, 0, -cos(a) * 8.0))
			mi(n, cyl(0.15, 0.15, 0.03, 12), c.darkened(0.25), Vector3(0, 0.22, 0))
	return n


## Collision shape for a copyable object, and its centre offset.
static func shape(type: String) -> Array:
	match type:
		"chair":
			return [_bs(0.52, 1.05, 0.52), Vector3(0, 0.525, 0)]
		"crate":
			return [_bs(0.8, 0.76, 0.8), Vector3(0, 0.38, 0)]
		"bin":
			return [_cs(0.31, 0.74), Vector3(0, 0.37, 0)]
		"lamp":
			return [_cs(0.24, 1.72), Vector3(0, 0.86, 0)]
		"plant":
			return [_cs(0.3, 1.1), Vector3(0, 0.55, 0)]
		"barrel":
			return [_cs(0.34, 0.9), Vector3(0, 0.45, 0)]
		"box":
			return [_bs(0.62, 0.55, 0.62), Vector3(0, 0.275, 0)]
		"stool":
			return [_cs(0.22, 0.64), Vector3(0, 0.32, 0)]
	return [_bs(0.5, 0.5, 0.5), Vector3(0, 0.25, 0)]


static func _bs(x: float, y: float, z: float) -> BoxShape3D:
	var s := BoxShape3D.new()
	s.size = Vector3(x, y, z)
	return s


static func _cs(r: float, h: float) -> CylinderShape3D:
	var s := CylinderShape3D.new()
	s.radius = r
	s.height = h
	return s


## A static, copyable object placed in the world.
static func spawn_prop(parent: Node3D, type: String, pos: Vector3, yaw: float) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.collision_layer = L_PROP
	sb.collision_mask = 0
	sb.position = pos
	sb.rotation.y = yaw
	sb.set_meta("prop_type", type)
	sb.add_to_group("prop")
	var sh: Array = shape(type)
	var cs := CollisionShape3D.new()
	cs.shape = sh[0]
	cs.position = sh[1]
	sb.add_child(cs)
	sb.add_child(build(type))
	parent.add_child(sb)
	return sb


## Fixed furniture: "table", "shelf", "cupboard", "stack". Returns the body; footprint size in meta.
static func spawn_furniture(parent: Node3D, type: String, pos: Vector3, yaw_deg: float) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.collision_layer = L_FURN
	sb.collision_mask = 0
	sb.position = pos
	sb.rotation_degrees.y = yaw_deg
	var n := Node3D.new()
	sb.add_child(n)
	var size := Vector3.ONE
	match type:
		"table":
			size = Vector3(1.8, 0.85, 0.9)
			var c := Color("#6E4B33")
			mi(n, box(1.8, 0.1, 0.9), c, Vector3(0, 0.8, 0))
			for x in [-0.8, 0.8]:
				for z in [-0.35, 0.35]:
					mi(n, box(0.1, 0.78, 0.1), c.darkened(0.2), Vector3(x, 0.39, z))
		"shelf":
			size = Vector3(2.0, 2.2, 0.5)
			var c := Color("#5C4430")
			for x in [-0.97, 0.97]:
				mi(n, box(0.07, 2.2, 0.5), c, Vector3(x, 1.1, 0))
			mi(n, box(2.0, 2.2, 0.04), c.darkened(0.2), Vector3(0, 1.1, 0.23))
			for y in [0.05, 0.6, 1.15, 1.7, 2.17]:
				mi(n, box(2.0, 0.06, 0.5), c.lightened(0.05), Vector3(0, y, 0))
			# clutter on the shelves (not copyable: part of the furniture)
			var jar := Color("#7A6A58")
			for k in 6:
				mi(n, box(0.25, 0.3, 0.3), jar.lightened(0.05 * (k % 3)), Vector3(-0.7 + k * 0.28, 0.78 + (k % 2) * 0.55, -0.02))
		"cupboard":
			size = Vector3(1.3, 2.1, 0.65)
			var c := Color("#6B4A3A")
			mi(n, box(1.3, 2.1, 0.65), c, Vector3(0, 1.05, 0))
			mi(n, box(0.02, 1.9, 0.01), c.darkened(0.4), Vector3(0, 1.05, -0.33))
			for x in [-0.1, 0.1]:
				mi(n, sph(0.04), Color("#B89A5A"), Vector3(x, 1.1, -0.35))
		"stack":
			# big stacked crates: tall cover, not copyable
			size = Vector3(1.6, 2.2, 1.6)
			var c := Color("#7E6443")
			mi(n, box(1.6, 1.1, 1.6), c, Vector3(0, 0.55, 0))
			mi(n, box(1.1, 1.1, 1.1), c.lightened(0.06), Vector3(0.2, 1.65, -0.15), Vector3(0, 12, 0))
			for x in [-0.78, 0.78]:
				for z in [-0.78, 0.78]:
					mi(n, box(0.1, 1.12, 0.1), c.darkened(0.3), Vector3(x, 0.56, z))
	var cs := CollisionShape3D.new()
	cs.shape = _bs(size.x, size.y, size.z)
	cs.position = Vector3(0, size.y * 0.5, 0)
	sb.add_child(cs)
	sb.set_meta("size", size)
	parent.add_child(sb)
	return sb
