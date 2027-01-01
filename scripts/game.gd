class_name Game
extends Node3D
## Client side of one round: world, bodies, input, vision, HUD. Every player runs this;
## the host additionally runs a Server. This client only knows its own secrets.

const MOVE_ACTIONS := ["move_forward", "move_back", "move_left", "move_right"]

var debug := false
var input_blocked := false  # tuning panel open
var hud: Hud
var env: Environment
var bodies := {}
var stations := {}
var props_root: Node3D
var my_body: Body
var my_id := -1
var mode := ""  # survivor | monster | impostor | victim
var phase := "memorise"
var over := false
var pub: Array = []
var hudrow: Array = []
var lights_debug := false
var ui := ""  # "" | keypad | gen
var holding_lever := ""
var slip_t := 0.0
var slip_window := -1.0
var gadget_choosing := false
var taken_t := -1.0
var _eat_held := false
var nearby := {}  # monster: type index -> [prop position, distance] of the nearest object of that type in range
var _nearby_t := 0.0
var catch_cd_t := 0.0
var ring: MeshInstance3D  # monster: catch range on the floor, only on the monster's screen
var _swirl := 0.0


func _ready() -> void:
	Sfx.world = self
	Net.client_msg.connect(_on_msg)
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	add_child(we)
	hud = Hud.new()
	add_child(hud)
	hud.code_entered.connect(func(e: Array) -> void: Net.to_server("code", [e]))
	hud.gen_attempt.connect(func(h: bool) -> void: Net.to_server("gen", [h]))


func _exit_tree() -> void:
	Sfx.stop_ambience()
	if Net.client_msg.is_connected(_on_msg):
		Net.client_msg.disconnect(_on_msg)


func start(a: Array) -> void:
	var layout: Array = a[0]
	var spawn_pos: Dictionary = a[1]
	var spawn_yaw: Dictionary = a[2]
	phase = a[4]
	stations = MapBuilder.build(self)
	props_root = Node3D.new()
	props_root.name = "Props"
	add_child(props_root)
	for o in layout:
		Props.spawn_prop(props_root, o[0], Vector3(o[1], 0, o[2]), o[3])
	var colors := {0: Color("#8A4DFF"), 1: Color("#FF8A3D"), 2: Color("#3DB8FF")}
	for id in [0, 1, 2]:
		var b := Body.new()
		b.name = "Body%d" % id
		add_child(b)
		b.setup(id, id == 0, colors[id])
		b.snap_to(spawn_pos[id], spawn_yaw[id], 0.0)
		b.has_flashlight = id == a[3]
		b.state_out.connect(_send_state)
		bodies[id] = b
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _send_state(b: Body) -> void:
	Net.to_server("st", [b.body_id, b.global_position, b.yaw, b.pitch], true)


# ------------------------------------------------------------------ messages

func _on_msg(msg: String, a: Array) -> void:
	match msg:
		"you":
			my_id = a[0]
			mode = a[1]
			my_body = bodies[my_id]
			my_body.local = true
			if mode == "monster":
				my_body.attach_camera("tp")
				my_body.frozen = phase == "memorise"
				_make_ring()
			else:
				my_body.attach_camera("fp")
				my_body.set_glow(true)
			if phase == "play":
				_on_play()
		"phase":
			phase = a[0]
			if phase == "play":
				_on_play()
		"st":
			var id: int = a[0]
			if bodies.has(id) and not (bodies[id] == my_body and my_body.local):
				bodies[id].push_state(a[1], a[2], a[3])
		"pub":
			pub = a
			_apply_pub()
		"hud":
			hudrow = a
		"form":
			bodies[a[0]].set_form(a[1])
			if bodies[a[0]] == my_body:
				my_body.frozen = false
		"morphing":
			bodies[a[0]].morph_squash()
			if bodies[a[0]] == my_body:
				my_body.frozen = true
		"wobble":
			bodies[a[0]].wobble()
		"snd":
			Sfx.play_at(a[0], a[1], a[2])
		"hide_body":
			bodies[a[0]].hide_body()
		"takeover":
			_takeover(a)
		"taken":
			_taken(a)
		"hit":
			hud.show_big("HIT!  %d %s left" % [a[0], "life" if a[0] == 1 else "lives"], 2.0)
		"catch_fail":
			hud.show_big("missed", 0.8)
			catch_cd_t = a[0]
		"gadget_reading":
			hud.show_big(a[0], Config.f("gadget_text_time"))
		"gadget_choose":
			gadget_choosing = true
		"code_result":
			hud.keypad_result(a[0])
			if a[0]:
				get_tree().create_timer(0.6).timeout.connect(func() -> void:
					if ui == "keypad":
						close_ui())
		"lever_release":
			holding_lever = ""
			slip_window = -1.0
		"tp":
			if bodies.has(a[0]) and bodies[a[0]] == my_body:
				my_body.snap_to(a[1], a[2], 0.0)
		"round_end", "abort":
			over = true
			close_ui()
			holding_lever = ""
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_play() -> void:
	Sfx.start_ambience()
	if my_body:
		my_body.frozen = false
	if mode == "monster" and Config.b("sw_xray"):
		for id in [1, 2]:
			bodies[id].set_xray(true)


func _takeover(a: Array) -> void:
	# Monster's client: control moves into the caught survivor's existing body.
	var b: Body = bodies[a[0]]
	mode = "impostor"
	my_id = a[0]
	my_body = b
	b.local = true
	b.watching = false
	b.input_enabled = true
	b.snap_to(a[1], a[2], a[3])
	b.attach_camera("fp")
	hud.side.text = ""
	hud.alert.text = ""
	for id in [1, 2]:
		bodies[id].set_xray(false)
		bodies[id].xray_hot = false
	if a[4] != "":
		holding_lever = a[4]
		slip_window = Config.f("imp_slip_window")
		slip_t = Config.f("imp_slip_interval")


func _taken(a: Array) -> void:
	# Victim's client: lose control, keep watching the same body.
	mode = "victim"
	close_ui()
	holding_lever = ""
	gadget_choosing = false
	my_body.local = false
	my_body.watching = true
	my_body.input_enabled = false
	my_body.set_glow(false)
	taken_t = Config.f("taken_black_time")
	hud.black.visible = true


func _apply_pub() -> void:
	# [phase, time, done, total, fl_holder, fl_on, flicker, lever_held, lever_frac, gen_prog, code, locks]
	if pub[0] != phase and pub[0] == "play":
		phase = "play"
		_on_play()
	for id in [1, 2]:
		var b: Body = bodies[id]
		b.has_flashlight = pub[4] == id
		b.flashlight_on = pub[5] and pub[4] == id
		b.flicker = pub[6]
	var locks: Dictionary = pub[11]
	var lever: Dictionary = stations["lever"]
	lever.pivot.rotation_degrees.x = -35.0 if pub[7] else 35.0
	lever.label.text = _lock_text(locks["lever"], Hud.bar(pub[8]) if pub[7] else "LEVER")
	var code_txt := " ".join((pub[10] as Array).map(func(k: int) -> String: return Hud.SYMBOLS[k]))
	stations["screen"].label.text = _lock_text(locks["code"], code_txt)
	stations["keypad"].label.text = _lock_text(locks["code"], "KEYPAD")
	stations["generator"].label.text = _lock_text(locks["gen"], "%d / %d" % [pub[9], Config.i("gen_hits")])
	hud.set_gen_progress(pub[9])


func _lock_text(lock: float, normal: String) -> String:
	if lock == -2.0:
		return "OFF"
	if lock == -1.0:
		return "DONE"
	if lock > 0.0:
		return "LOCKED %d" % ceili(lock)
	return normal


func _task_open(task: String) -> bool:
	return not pub.is_empty() and pub[11][task] == 0.0


# ------------------------------------------------------------------ frame

func _process(dt: float) -> void:
	_update_vision()
	for id in stations:
		var l: OmniLight3D = stations[id].light
		l.omni_range = Config.f("station_light_radius")
		l.light_energy = Config.f("station_light_energy")
	if taken_t >= 0.0:
		taken_t -= dt
		if taken_t < 0.0:
			hud.black.visible = false
			hud.victim_msg.visible = true
	if my_body == null:
		return
	my_body.input_enabled = not input_blocked and not over and mode != "victim"
	_update_swirl(dt)
	_update_hud()
	if mode == "monster":
		_update_monster(dt)
	if ui != "" and my_body.input_enabled:
		for m in MOVE_ACTIONS:
			if Input.is_action_pressed(m):
				close_ui()
				break
	if my_body.has_flashlight and Config.b("sw_light_no_tasks") and mode in ["survivor", "impostor"]:
		if ui != "":
			close_ui()
		if holding_lever != "":
			_release_lever()
	if holding_lever != "":
		if MapBuilder.station_dist(holding_lever, my_body.global_position) > Config.f("use_range") + 0.3:
			_release_lever()
		elif mode == "impostor":
			if slip_window >= 0.0:
				slip_window -= dt
				if slip_window < 0.0:
					_release_lever()
			else:
				slip_t -= dt
				if slip_t <= 0.0:
					slip_window = Config.f("imp_slip_window")


func _update_vision() -> void:
	var a := Config.f("dark_ambient")
	var c := Color.WHITE
	var tint := 0.0
	var blackout := false
	match mode:
		"survivor":
			if phase == "memorise":
				a = Config.f("memorise_ambient")
		"monster":
			if phase == "memorise":
				blackout = true
			else:
				a = Config.f("monster_ambient")
				c = Color(0.55, 0.65, 1.0)
				tint = Config.f("monster_tint")
		"impostor", "victim":
			a = Config.f("monster_ambient")
			c = Color(0.55, 0.65, 1.0)
			tint = Config.f("monster_tint")
	if lights_debug:
		a = Config.f("memorise_ambient")
		blackout = false
	env.ambient_light_color = c
	env.ambient_light_energy = a
	hud.tint.color.a = tint
	if taken_t < 0.0:
		hud.black.visible = blackout


func _update_hud() -> void:
	var lines: Array = []
	var t_text := ""
	if not pub.is_empty():
		if pub[0] == "memorise":
			t_text = "Lights out in %d" % ceili(pub[1])
		else:
			t_text = Hud.clock(pub[1])
		t_text += "      Tasks %d / %d" % [pub[2], pub[3]]
	hud.top.text = t_text
	hud.seen.text = ""
	hud.hint.text = ""
	hud.cross.visible = mode != "victim"
	if hud.help.visible:
		hud.help_text.text = _controls_text()
	if mode != "monster":
		hud.alert.text = ""
		hud.cross.modulate = Color.WHITE
	if mode == "monster" and phase == "memorise":
		hud.top.text = "Locked in the pantry...  " + t_text
		return
	if hudrow.is_empty():
		return
	match hudrow[0]:
		"mon":
			lines.append("Lives: %d" % hudrow[1])
			if Config.b("sw_hunger"):
				lines.append("Hunger " + Hud.bar(hudrow[2]) + ("  STARVING - eat in the pantry (hold E)" if hudrow[2] <= 0.0 else ""))
			if hudrow[6] >= 0.0:
				lines.append("Eating " + Hud.bar(hudrow[6]))
			if hudrow[4] > 0.0:
				lines.append("Catch blocked %d" % ceili(hudrow[4]))
			if hudrow[5] > 0.0:
				lines.append("Morph blocked %d" % ceili(hudrow[5]))
			if hudrow[7]:
				lines.append("morphing...")
			var who: Array = (hudrow[3] as Array).map(func(b: int) -> String: return Hud.SURV_NAMES[b])
			if not who.is_empty():
				hud.seen.text = "SEEN by " + ", ".join(who)
		"surv", "imp", "vic":
			# [kind, ammo, jam, has_fl, battery, has_gadget, (recharge)]
			if hudrow[3]:
				lines.append("ON WATCH: you hold the flashlight. Spot the monster.")
			else:
				lines.append("ON TASKS: work the stations (E). Your partner keeps watch.")
			var gun := "Bullets: %d" % hudrow[1]
			if hudrow[2] > 0.0:
				gun += "   JAMMED %d" % ceili(hudrow[2])
			lines.append(gun)
			var holder: String = "yours" if hudrow[3] else "partner's"
			lines.append("Flashlight (%s) " % holder + Hud.bar(hudrow[4]) + " %d%%" % roundi(hudrow[4] * 100.0))
			if hudrow[5]:
				lines.append("Gadget (Q)")
			if hudrow[0] != "surv":
				lines.append("KILL READY (F)" if hudrow[6] <= 0.0 else "Kill in %d" % ceili(hudrow[6]))
	hud.info.text = "\n".join(lines)
	if mode == "impostor":
		if slip_window >= 0.0:
			hud.hint.text = "GRIP SLIPPING - press E!"
		elif gadget_choosing:
			hud.hint.text = "Gadget: pick what your screen shows   1 NEAR   2 MEDIUM   3 FAR"


# ------------------------------------------------------------------ input

func _unhandled_input(e: InputEvent) -> void:
	if my_body == null or over or input_blocked:
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		my_body.look(e.relative)
		return
	if e.is_action_pressed("ui_cancel"):
		if ui != "":
			close_ui()
		else:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if e.is_action_pressed("controls"):
		hud.help.visible = not hud.help.visible
		hud.help_text.text = _controls_text()
		return
	if debug:
		if e.is_action_pressed("dbg_catch"):
			Net.to_server("dbg", ["catch"])
		elif e.is_action_pressed("dbg_recharge"):
			Net.to_server("dbg", ["recharge"])
		elif e.is_action_pressed("dbg_lights"):
			lights_debug = not lights_debug
	if mode == "victim":
		return
	if e is InputEventMouseButton and e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and ui == "":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if ui == "keypad":
		if e is InputEventKey and e.pressed and not e.echo and e.keycode >= KEY_1 and e.keycode <= KEY_8:
			hud.press_key(e.keycode - KEY_1)
		elif e.is_action_pressed("use"):
			close_ui()
		return
	if ui == "gen":
		if e.is_action_pressed("shoot") or (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_SPACE):
			hud.gen_try()
		elif e.is_action_pressed("use"):
			close_ui()
		return
	if mode == "monster":
		_monster_input(e)
	else:
		_survivor_input(e)


func _monster_input(e: InputEvent) -> void:
	if phase != "play":
		return
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode >= KEY_1 and e.keycode < KEY_1 + Props.TYPES.size():
			_morph_to_type(e.keycode - KEY_1)
			return
		if e.keycode == KEY_0:
			if my_body.form >= 0:
				Net.to_server("morph", [-1, Vector3.ZERO])
			return
	if e.is_action_pressed("shoot"):
		_try_catch()
	elif e.is_action_pressed("alt"):
		_try_morph()
	elif e.is_action_pressed("use"):
		_eat_held = true
		Net.to_server("eat", [true])
	elif e.is_action_released("use") and _eat_held:
		_eat_held = false
		Net.to_server("eat", [false])


func _survivor_input(e: InputEvent) -> void:
	if gadget_choosing and e is InputEventKey and e.pressed and not e.echo and e.keycode >= KEY_1 and e.keycode <= KEY_3:
		gadget_choosing = false
		Net.to_server("gadget_fake", [["NEAR", "MEDIUM", "FAR"][e.keycode - KEY_1]])
		return
	if e.is_action_pressed("shoot"):
		_shoot()
	elif e.is_action_pressed("alt"):
		Net.to_server("fl")
	elif e.is_action_pressed("use"):
		if holding_lever != "" and slip_window >= 0.0:
			slip_window = -1.0
			slip_t = Config.f("imp_slip_interval")
		else:
			_use_station()
	elif e.is_action_released("use"):
		if holding_lever != "" and mode != "impostor":
			_release_lever()
		elif holding_lever != "" and slip_window < 0.0:
			_release_lever()
	elif e.is_action_pressed("give"):
		Net.to_server("give")
	elif e.is_action_pressed("gadget"):
		Net.to_server("gadget")
	elif e.is_action_pressed("kill"):
		if mode == "impostor" and not hudrow.is_empty() and hudrow.size() > 6 and hudrow[6] <= 0.0:
			Net.to_server("kill")


func _camera() -> Camera3D:
	return get_viewport().get_camera_3d()


func _shoot() -> void:
	# an empty gun still "fires": the host plays the dry click
	if phase != "play" or hudrow.is_empty() or hudrow[2] > 0.0:
		return
	var cam := _camera()
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * Config.f("gun_range")
	var q := PhysicsRayQueryParameters3D.create(from, to, Props.L_WORLD | Props.L_FURN | Props.L_PROP | Props.L_BODY)
	q.exclude = [my_body.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var target := -1
	if not hit.is_empty() and hit.collider is Body:
		target = (hit.collider as Body).body_id
	Net.to_server("shoot", [target])


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))


## The survivor the monster would catch right now (in range, no wall between), or -1.
func _catch_target() -> int:
	var best := -1
	var best_d := Config.f("catch_range") + 0.25
	for id in [1, 2]:
		var b: Body = bodies[id]
		var d := _flat_dist(b.global_position, my_body.global_position)
		if d <= best_d:
			var q := PhysicsRayQueryParameters3D.create(my_body.global_position + Vector3(0, 1, 0),
					b.global_position + Vector3(0, 1, 0), Props.L_WORLD)
			if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				best = id
				best_d = d
	return best


func _try_catch() -> void:
	Net.to_server("catch", [_catch_target()])


## The copyable object under the monster's crosshair (any distance), or null.
func _aimed_prop() -> Node3D:
	var cam := _camera()
	if cam == null:
		return null
	var from := cam.global_position
	var reach := Config.f("monster_cam_dist") + Config.f("morph_range") + 1.0
	var q := PhysicsRayQueryParameters3D.create(from, from - cam.global_transform.basis.z * reach, Props.L_PROP | Props.L_WORLD | Props.L_FURN)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not (hit.collider as Node).is_in_group("prop"):
		return null
	return hit.collider as Node3D


func _try_morph() -> void:
	var prop := _aimed_prop()
	if prop and _flat_dist(prop.global_position, my_body.global_position) <= Config.f("morph_range"):
		var t := Props.TYPES.find(prop.get_meta("prop_type"))
		if t != my_body.form:
			Net.to_server("morph", [t, prop.global_position])
			return
	if my_body.form >= 0:
		Net.to_server("morph", [-1, Vector3.ZERO])
	elif prop:
		hud.show_big("too far", 0.8)
	else:
		hud.show_big("look at an object, or press 1-%d" % Props.TYPES.size(), 1.0)


func _morph_to_type(t: int) -> void:
	if t == my_body.form:
		return
	if not nearby.has(t):
		hud.show_big("no %s nearby" % Props.TYPES[t], 0.8)
		return
	Net.to_server("morph", [t, nearby[t][0]])


func _make_ring() -> void:
	ring = MeshInstance3D.new()
	ring.mesh = TorusMesh.new()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = m
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position.y = 0.03
	ring.scale = Vector3(1, 0.25, 1)
	my_body.add_child(ring)


## Monster: catch-range feedback (ring, crosshair, banner, highlighted survivor) and the
## list of objects it can become.
func _update_monster(dt: float) -> void:
	catch_cd_t = maxf(0.0, catch_cd_t - dt)
	_nearby_t -= dt
	if _nearby_t <= 0.0:
		_nearby_t = 0.15
		_update_nearby()
	if phase != "play":
		return
	var target := _catch_target()
	var nearest := 1
	var nd := 999.0
	for id in [1, 2]:
		var d := _flat_dist(bodies[id].global_position, my_body.global_position)
		if d < nd:
			nd = d
			nearest = id
	var block := catch_cd_t
	var morphing := false
	if not hudrow.is_empty() and hudrow[0] == "mon":
		block = maxf(block, hudrow[4])
		morphing = hudrow[7]
	var cr := Config.f("catch_range")
	var col := Color(1, 1, 1, 0.35)
	var big := false
	if target >= 0 and block <= 0.0 and not morphing:
		col = Color(1.0, 0.12, 0.12, 0.9)
		big = true
		hud.alert.text = "%s IN RANGE - CLICK TO CATCH" % Hud.SURV_NAMES[target]
	elif target >= 0:
		col = Color(1.0, 0.6, 0.1, 0.8)
		hud.alert.text = "%s in range - %s" % [Hud.SURV_NAMES[target],
				"morphing..." if morphing else "catch ready in %d" % ceili(block)]
	else:
		if nd < cr * 2.5:
			col = Color(1.0, 0.85, 0.3, 0.6)
		hud.alert.text = "%s  %.1f m   (catch at %.1f m)" % [Hud.SURV_NAMES[nearest], nd, cr]
	hud.alert.add_theme_font_size_override("font_size", 40 if big else 22)
	hud.alert.modulate = Color(col.r, col.g, col.b, 1.0)
	hud.cross.modulate = Color(col.r, col.g, col.b, 1.0) if target >= 0 else Color.WHITE
	for id in [1, 2]:
		bodies[id].xray_hot = id == target
		bodies[id].set_xray(Config.b("sw_xray") or id == target)
	if ring:
		var tm := ring.mesh as TorusMesh
		tm.inner_radius = cr - 0.05
		tm.outer_radius = cr + 0.05
		(ring.material_override as StandardMaterial3D).albedo_color = col
	var prop := _aimed_prop()
	if prop:
		var t: String = prop.get_meta("prop_type")
		if _flat_dist(prop.global_position, my_body.global_position) <= Config.f("morph_range"):
			hud.hint.text = "Right click: become %s" % t.to_upper()
		else:
			hud.hint.text = "%s (too far to copy)" % t


func _update_nearby() -> void:
	nearby = {}
	var me := my_body.global_position
	for p in props_root.get_children():
		var d := _flat_dist((p as Node3D).global_position, me)
		if d > Config.f("morph_range"):
			continue
		var t := Props.TYPES.find(p.get_meta("prop_type"))
		if not nearby.has(t) or d < nearby[t][1]:
			nearby[t] = [(p as Node3D).global_position, d]
	var lines: Array = ["[b]BECOME[/b]  (number key)"]
	for t in Props.TYPES.size():
		var name_t: String = Props.TYPES[t]
		if t == my_body.form:
			lines.append("[color=#C9A8FF]%d  %s   (you)[/color]" % [t + 1, name_t])
		elif nearby.has(t):
			lines.append("%d  %s   %.1f m" % [t + 1, name_t, nearby[t][1]])
		else:
			lines.append("[color=#6A6A78]%d  %s[/color]" % [t + 1, name_t])
	if my_body.form >= 0:
		lines.append("0  true form")
	hud.side.text = "\n".join(lines)


## The impostor sees the task island through a swirl (and so does the victim watching it).
func _update_swirl(dt: float) -> void:
	var want := 0.0
	if mode in ["impostor", "victim"] and phase == "play" and not over:
		var p := my_body.global_position
		if Vector2(p.x, p.z).distance_to(MapBuilder.CENTER) < 2.8 or ui != "":
			want = Config.f("imp_swirl")
	_swirl = move_toward(_swirl, want, dt * 1.5)
	hud.set_swirl(_swirl)


func _controls_text() -> String:
	var intro: Array = []
	var keys: Array = []  # [key, what it does]
	var outro: Array = []
	match mode:
		"monster":
			intro = ["[b]YOU ARE THE MONSTER[/b]",
				"Creep up on the survivors in the middle and catch one. Move while they look away,",
				"freeze as an object when they look your way."]
			keys = [["WASD / mouse", "move, look (third person)"],
				["Left click", "catch (only when a survivor is IN RANGE: the ring turns red)"],
				["Right click", "become the object you look at / back to true form"],
				["1 - %d" % Props.TYPES.size(), "become a nearby object (list on the left)"],
				["0", "back to true form"]]
			if Config.b("sw_hunger"):
				keys.append(["E (hold)", "eat, in the pantry corner. Starving makes you growl."])
			outro = ["As an object you slide slowly and scrape. Survivors can shoot you: %d hits kill." % Config.i("monster_lives"),
				"After a catch you take over that survivor's body. Then act like them!"]
		"impostor":
			intro = ["[b]YOU ARE THE IMPOSTOR[/b]  (in %s's body)" % Hud.SURV_NAMES.get(my_id, "?"),
				"Act like your victim so the other survivor doesn't notice. Kill them when ready."]
			keys = [["WASD / mouse", "move, look"],
				["F", "kill (stand next to them, once the recharge is done)"],
				["Left click", "shoot - " + ("your gun is EMPTY, it only clicks" if Config.b("sw_imp_empty_gun") else "your bullets do no damage")],
				["Right click", "flashlight on/off (if you hold it)"],
				["E", "use a station, like a real survivor"],
				["G", "hand over the flashlight / gadget"],
				["Q", "gadget: you pick what it shows (1 / 2 / 3)"]]
			outro = ["You're not quite human:",
				" - your flashlight battery reading is WRONG",
				" - the stations look warped to you; the keypad is slow, the lever slips, the needle is fast"]
		"victim":
			intro = ["[b]YOU'VE BEEN TAKEN[/b]",
				"The monster controls your body now. Watch, and don't give it away."]
		_:
			intro = ["[b]YOU ARE A SURVIVOR[/b]  (%s)" % Hud.SURV_NAMES.get(my_id, "?"),
				"Stay in the middle together. One works the stations, the one with the flashlight keeps watch.",
				"The monster hides as objects. If something is new or has moved, shoot it."]
			keys = [["WASD / mouse", "move, look"],
				["Right click", "flashlight on/off (holder only; the battery drains)"],
				["Left click", "shoot (%d bullets; a miss jams the gun)" % Config.i("bullets")],
				["G", "hand the flashlight (or gadget) to your partner"],
				["Q", "gadget: beeps and tells how far the monster is"],
				["E", "use a station" + (" (not while holding the flashlight)" if Config.b("sw_light_no_tasks") else "")],
				["   keypad", "type the symbols shown on the screen (keys 1-8 or click)"],
				["   lever", "hold E"],
				["   generator", "click or Space when the needle is in the green"],
				["Esc / WASD", "leave a station"]]
			outro = ["If the monster catches your partner, it takes over their body and pretends to be them.",
				"Tells: its gun only clicks, its flashlight battery reading is wrong,",
				"and it struggles with the stations."]
	var t := "\n".join(intro) + "\n\n"
	if not keys.is_empty():
		t += "[table=2]"
		for k in keys:
			t += "[cell padding=0,1,28,1][color=#FFD36B]%s[/color][/cell][cell padding=0,1,0,1]%s[/cell]" % k
		t += "[/table]\n\n"
	if not outro.is_empty():
		t += "\n".join(outro) + "\n"
	return t + "\n[color=#9A9AA8]I   close this[/color]"


func _use_station() -> void:
	if phase != "play":
		return
	var p := my_body.global_position
	var best := ""
	var best_d := Config.f("use_range")
	for id in stations:
		var d := MapBuilder.station_dist(id, p)
		if d <= best_d:
			best = id
			best_d = d
	if best == "":
		return
	if my_body.has_flashlight and Config.b("sw_light_no_tasks"):
		hud.show_big("You hold the flashlight: keep watch.\nHand it over (G) to work.", 1.6)
		return
	var st: Dictionary = stations[best]
	match best:
		"keypad", "screen":
			if _task_open("code"):
				ui = "keypad"
				_lock_view(stations["screen"].pos + Vector3(0, 1.5, 0))
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				hud.open_keypad(Config.f("imp_key_delay") if mode == "impostor" else Config.f("key_delay"))
		"generator":
			if _task_open("gen"):
				ui = "gen"
				_lock_view(st.pos + Vector3(0, 0.75, 0))
				hud.open_gen(Config.f("imp_needle_mult") if mode == "impostor" else 1.0)
		"lever":
			if _task_open("lever"):
				holding_lever = best
				slip_window = -1.0
				slip_t = Config.f("imp_slip_interval")
				Net.to_server("lever", [true])


func _release_lever() -> void:
	if holding_lever != "":
		Net.to_server("lever", [false])
	holding_lever = ""
	slip_window = -1.0


func _lock_view(p: Vector3) -> void:
	my_body.face_point(p)
	my_body.look_locked = true


func close_ui() -> void:
	ui = ""
	hud.close_panels()
	if my_body:
		my_body.look_locked = false
	if not over and mode != "victim":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
