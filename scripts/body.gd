class_name Body
extends CharacterBody3D
## One character: a survivor or the monster.
## local    = this client drives it (sends its state to the host).
## watching = this client's camera rides it without control (the victim in stage 2).
## Otherwise it is a puppet smoothed from host-relayed states.
## A body takeover never replaces this node: control simply moves to another client.

var body_id := 0
var is_monster := false
var color := Color.WHITE
var local := false
var watching := false
var input_enabled := true
var look_locked := false
var third_person := false

var yaw := 0.0
var pitch := 0.0
var cam_yaw := 0.0
var cam_pitch := -0.25
var form := -1  # monster: -1 = true form, otherwise index into Props.TYPES
var frozen := false  # e.g. while morphing / locked in pantry

var has_flashlight := false
var flashlight_on := false
var flicker := false
var _flick_t := 0.0
var _flick_level := 1.0

var skin: Node3D
var head: Node3D
var cam: Camera3D
var cam_pivot: Node3D
var spring: SpringArm3D
var flash: SpotLight3D
var flash_model: Node3D
var glow: OmniLight3D
var xray: MeshInstance3D
var xray_hot := false  # monster's screen: this survivor is in catch range
var blob: Node3D
var prop_holder: Node3D
var shape_node: CollisionShape3D
var scrape: AudioStreamPlayer3D

var _buffer: Array = []  # [time, pos, yaw, pitch]
var _send_t := 0.0
var _last_pos := Vector3.ZERO
var _speed := 0.0
var _step_t := 0.0
var _jiggle_t := 0.0
var _wobble_tween: Tween

signal state_out(body: Body)


func setup(id: int, monster: bool, col: Color) -> void:
	body_id = id
	is_monster = monster
	color = col
	collision_layer = Props.L_BODY
	collision_mask = Props.L_WORLD | Props.L_FURN | Props.L_PROP
	shape_node = CollisionShape3D.new()
	add_child(shape_node)
	skin = Node3D.new()
	skin.name = "Skin"
	add_child(skin)
	head = Node3D.new()
	head.name = "Head"
	add_child(head)
	if monster:
		_build_monster()
	else:
		_build_survivor()
	_apply_shape()


func _build_survivor() -> void:
	head.position.y = Config.f("eye_height")
	var bodym := Props.mi(skin, Props.capsule(0.35, 1.7), color, Vector3(0, 0.85, 0))
	bodym.name = "Capsule"
	for sx in [-1.0, 1.0]:
		Props.mi(skin, Props.sph(0.12), Color.WHITE, Vector3(0.13 * sx, 1.47, -0.27))
		Props.mi(skin, Props.sph(0.06), Color("#15151C"), Vector3(0.13 * sx, 1.47, -0.37))
	# Hands, gun and flashlight ride the head so they follow the view; visible to everyone.
	Props.mi(head, Props.sph(0.04), color, Vector3(0.2, -0.27, -0.42))
	Props.mi(head, Props.box(0.05, 0.08, 0.2), Color("#30323A"), Vector3(0.2, -0.23, -0.52))
	Props.mi(head, Props.cyl(0.018, 0.018, 0.1, 8), Color("#1C1D22"), Vector3(0.2, -0.21, -0.66), Vector3(90, 0, 0))
	Props.mi(head, Props.sph(0.04), color, Vector3(-0.2, -0.27, -0.42))
	flash_model = Node3D.new()
	head.add_child(flash_model)
	Props.mi(flash_model, Props.cyl(0.028, 0.024, 0.17, 10), Color("#D6B13A"), Vector3(-0.2, -0.23, -0.52), Vector3(90, 0, 0))
	Props.mi(flash_model, Props.cyl(0.04, 0.028, 0.04, 10), Color("#E8E2C8"), Vector3(-0.2, -0.23, -0.62), Vector3(90, 0, 0))
	flash = SpotLight3D.new()
	flash.position = Vector3(-0.2, -0.2, -0.66)
	flash.light_color = Color("#FFF1D0")
	head.add_child(flash)
	flash_model.visible = false
	flash.visible = false
	# Monster's through-wall outline of this survivor (only shown on the monster's screen).
	xray = MeshInstance3D.new()
	xray.mesh = Props.capsule(0.4, 1.8)
	xray.position.y = 0.9
	var xm := StandardMaterial3D.new()
	xm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	xm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	xm.no_depth_test = true
	xm.render_priority = 10
	xm.albedo_color = Color(color.r, color.g, color.b, 0.25)
	xray.material_override = xm
	xray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	xray.visible = false
	add_child(xray)


func _build_monster() -> void:
	head.position.y = 1.2
	blob = Node3D.new()
	blob.name = "Blob"
	skin.add_child(blob)
	var h := Config.f("monster_height")
	var s := h / 1.6
	var purple := Color("#8A4DFF")
	Props.mi(blob, Props.sph(0.55, 1.6), purple, Vector3(0, 0.8, 0))
	Props.mi(blob, Props.sph(0.42, 0.5), purple.lightened(0.08), Vector3(0, 0.25, 0))
	for sx in [-1.0, 1.0]:
		Props.mi(blob, Props.sph(0.17), Color.WHITE, Vector3(0.19 * sx, 1.22, -0.4))
		Props.mi(blob, Props.sph(0.08), Color("#15151C"), Vector3(0.19 * sx, 1.22, -0.55))
	var mouth := Color("#2A1040")
	Props.mi(blob, Props.box(0.5, 0.09, 0.12), mouth, Vector3(0, 0.92, -0.49))
	Props.mi(blob, Props.box(0.16, 0.08, 0.1), mouth, Vector3(-0.29, 0.97, -0.45), Vector3(0, 20, 30))
	Props.mi(blob, Props.box(0.16, 0.08, 0.1), mouth, Vector3(0.29, 0.97, -0.45), Vector3(0, -20, -30))
	for k in 4:
		Props.mi(blob, Props.box(0.07, 0.05, 0.04), Color.WHITE, Vector3(-0.15 + k * 0.1, 0.95, -0.54))
	blob.scale = Vector3(s, s, s)
	prop_holder = Node3D.new()
	prop_holder.name = "Disguise"
	add_child(prop_holder)
	scrape = Sfx.make_player("scrape", Config.f("scrape_range"), -4.0)
	add_child(scrape)


func _set_layers(n: Node, layers: int) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = layers
	for c in n.get_children():
		_set_layers(c, layers)


func _apply_shape() -> void:
	if not is_monster:
		var c := CapsuleShape3D.new()
		c.radius = 0.35
		c.height = 1.7
		shape_node.shape = c
		shape_node.position = Vector3(0, 0.85, 0)
	elif form < 0:
		var c := CapsuleShape3D.new()
		var h := Config.f("monster_height")
		c.radius = minf(0.5, h * 0.33)
		c.height = h
		shape_node.shape = c
		shape_node.position = Vector3(0, h * 0.5, 0)
	else:
		var sh: Array = Props.shape(Props.TYPES[form])
		shape_node.shape = sh[0]
		shape_node.position = sh[1]


# ------------------------------------------------------------------ cameras

func attach_camera(mode: String) -> void:
	detach_camera()
	cam = Camera3D.new()
	cam.near = 0.05
	cam.far = 80.0
	if mode == "tp":
		third_person = true
		cam_pivot = Node3D.new()
		cam_pivot.position.y = Config.f("monster_cam_height")
		add_child(cam_pivot)
		spring = SpringArm3D.new()
		spring.collision_mask = Props.L_WORLD
		spring.spring_length = Config.f("monster_cam_dist")
		spring.margin = 0.2
		cam_pivot.add_child(spring)
		spring.add_child(cam)
		cam_yaw = yaw
		cam_pivot.top_level = true
	else:
		third_person = false
		head.add_child(cam)
		cam.cull_mask = 0xFFFFF & ~Props.VIS_SELF
		_set_layers(skin, Props.VIS_SELF)  # hide only the skin of the body we look out of
	cam.current = true


func detach_camera() -> void:
	if cam:
		cam.queue_free()
		cam = null
	if cam_pivot:
		cam_pivot.queue_free()
		cam_pivot = null
		spring = null
	third_person = false
	_set_layers(skin, 1)


func set_glow(on: bool) -> void:
	if on and glow == null:
		glow = OmniLight3D.new()
		glow.shadow_enabled = false
		glow.light_color = Color("#FFE2B8")
		head.add_child(glow)
	elif not on and glow:
		glow.queue_free()
		glow = null


func set_xray(on: bool) -> void:
	if xray:
		xray.visible = on


# ------------------------------------------------------------------ control

func look(rel: Vector2) -> void:
	if look_locked or not input_enabled:
		return
	var k := deg_to_rad(Config.f("mouse_sens"))
	if third_person:
		cam_yaw -= rel.x * k
		cam_pitch = clampf(cam_pitch - rel.y * k, -1.2, 0.6)
		if form < 0:
			yaw = cam_yaw
	else:
		yaw -= rel.x * k
		pitch = clampf(pitch - rel.y * k, -1.45, 1.45)


func face_point(p: Vector3) -> void:
	var d := p - (global_position + Vector3(0, head.position.y, 0))
	yaw = atan2(-d.x, -d.z)
	pitch = atan2(d.y, Vector2(d.x, d.z).length())


func move_speed() -> float:
	if is_monster:
		return Config.f("monster_speed") if form < 0 else Config.f("slide_speed")
	return Config.f("walk_speed")


func _physics_process(dt: float) -> void:
	if local:
		var dir := Vector3.ZERO
		if input_enabled and not frozen and not look_locked:
			var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
			var basis_yaw := cam_yaw if third_person else yaw
			dir = Vector3(iv.x, 0, iv.y).rotated(Vector3.UP, basis_yaw)
		velocity = dir * move_speed()
		if is_monster and form >= 0 and dir.length() > 0.01:
			var turn := deg_to_rad(Config.f("disguise_turn_speed")) * dt
			yaw = rotate_toward(yaw, cam_yaw, turn)
		move_and_slide()
		position.y = 0.0
		_send_t -= dt
		if _send_t <= 0.0:
			_send_t = 1.0 / Config.f("send_rate")
			state_out.emit(self)


func _process(dt: float) -> void:
	if not local:
		_interpolate()
	rotation.y = yaw
	head.rotation.x = pitch
	if cam_pivot:
		cam_pivot.global_position = global_position + Vector3(0, Config.f("monster_cam_height"), 0)
		cam_pivot.rotation = Vector3(cam_pitch, cam_yaw, 0)
		spring.spring_length = Config.f("monster_cam_dist")
	if cam:
		cam.fov = Config.f("monster_fov") if third_person else Config.f("survivor_fov")
	if not is_monster:
		head.position.y = Config.f("eye_height")
	# movement speed (for sounds)
	var moved := (global_position - _last_pos)
	moved.y = 0
	_speed = lerpf(_speed, moved.length() / maxf(dt, 0.0001), 0.3)
	_last_pos = global_position
	if is_monster and visible:
		_monster_sounds(dt)
		_jiggle_t += dt
		if blob and blob.visible:
			var s := Config.f("monster_height") / 1.6
			blob.scale = Vector3(s * (1.0 - 0.03 * sin(_jiggle_t * 4.0)), s * (1.0 + 0.04 * sin(_jiggle_t * 4.0)), s * (1.0 - 0.03 * sin(_jiggle_t * 4.0)))
	if flash:
		_update_flashlight(dt)
	if glow:
		glow.omni_range = Config.f("glow_radius")
		glow.light_energy = Config.f("glow_energy")
	if xray and xray.visible:
		var c := Color(1.0, 0.1, 0.1, 0.6) if xray_hot else Color(color.r, color.g, color.b, Config.f("xray_alpha"))
		(xray.material_override as StandardMaterial3D).albedo_color = c


func _monster_sounds(dt: float) -> void:
	var moving := _speed > 0.3
	if form < 0 and moving:
		_step_t -= dt
		if _step_t <= 0.0:
			_step_t = 0.3
			Sfx.play_at("step", global_position, Config.f("footstep_range"), -2.0)
	if scrape:
		Sfx.set_range(scrape, Config.f("scrape_range"))
		var want := form >= 0 and moving
		if want and not scrape.playing:
			scrape.play()
		elif not want and scrape.playing:
			scrape.stop()


func _update_flashlight(dt: float) -> void:
	flash_model.visible = has_flashlight
	flash.visible = has_flashlight and flashlight_on
	if not flash.visible:
		return
	flash.spot_angle = Config.f("fl_angle")
	flash.spot_range = Config.f("fl_range")
	flash.spot_angle_attenuation = Config.f("fl_softness")
	flash.shadow_enabled = Config.b("sw_fl_shadows")
	var e := Config.f("fl_energy")
	if flicker:
		_flick_t -= dt
		if _flick_t <= 0.0:
			_flick_t = randf_range(0.03, 0.18)
			_flick_level = 1.0 if randf() < 0.55 else randf_range(0.0, 0.3)
		e *= _flick_level
	flash.light_energy = e


# ------------------------------------------------------------------ network smoothing

func push_state(pos: Vector3, y: float, p: float) -> void:
	_buffer.append([Time.get_ticks_msec() / 1000.0, pos, y, p])
	if _buffer.size() > 40:
		_buffer.pop_front()


func snap_to(pos: Vector3, y: float, p: float) -> void:
	_buffer.clear()
	global_position = pos
	_last_pos = pos
	yaw = y
	pitch = p
	cam_yaw = y


func _interpolate() -> void:
	if _buffer.is_empty():
		return
	var t := Time.get_ticks_msec() / 1000.0 - Config.f("interp_delay")
	while _buffer.size() >= 2 and _buffer[1][0] <= t:
		_buffer.pop_front()
	var a: Array = _buffer[0]
	if _buffer.size() == 1 or t <= a[0]:
		global_position = a[1]
		yaw = a[2]
		pitch = a[3]
		return
	var b: Array = _buffer[1]
	var k := clampf((t - a[0]) / maxf(0.001, b[0] - a[0]), 0.0, 1.0)
	global_position = (a[1] as Vector3).lerp(b[1], k)
	yaw = lerp_angle(a[2], b[2], k)
	pitch = lerpf(a[3], b[3], k)


# ------------------------------------------------------------------ monster forms

func set_form(idx: int) -> void:
	form = idx
	for c in prop_holder.get_children():
		c.queue_free()
	if idx < 0:
		blob.visible = true
		if local and third_person:
			cam_yaw = yaw
	else:
		blob.visible = false
		prop_holder.add_child(Props.build(Props.TYPES[idx]))
	prop_holder.rotation = Vector3.ZERO
	prop_holder.scale = Vector3.ONE
	_apply_shape()


func wobble() -> void:
	if form < 0:
		return
	if _wobble_tween:
		_wobble_tween.kill()
	var d := Config.f("wobble_duration")
	var a := deg_to_rad(Config.f("wobble_angle"))
	_wobble_tween = create_tween()
	_wobble_tween.tween_property(prop_holder, "rotation:z", a, d * 0.3)
	_wobble_tween.tween_property(prop_holder, "rotation:z", -a * 0.6, d * 0.35)
	_wobble_tween.tween_property(prop_holder, "rotation:z", 0.0, d * 0.35)


func morph_squash() -> void:
	var t := create_tween()
	var target: Node3D = blob if form < 0 else prop_holder
	t.tween_property(target, "scale", target.scale * Vector3(1.15, 0.8, 1.15), Config.f("morph_time") * 0.5)


func hide_body() -> void:
	visible = false
	collision_layer = 0
	local = false
	detach_camera()
	if scrape:
		scrape.stop()
	set_physics_process(false)
