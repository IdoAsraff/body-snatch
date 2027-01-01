extends Node
## Automated 3-instance test. Launch with tests/autotest.sh.
## The host plays one scripted round per scoring-table row (through the real server
## message handlers) and checks the points. Clients log every non-routine message so
## the survivor's log can be checked for any sign of a catch.

var main: Node
var role := ""
var fails := 0
var _last_hud := ""
var S: Server


func _ready() -> void:
	role = main.args.autotest
	_relay_stats()
	get_tree().create_timer(160).timeout.connect(func() -> void:
		print("AUTOTEST TIMEOUT")
		get_tree().quit(1))
	if role.begins_with("preview"):
		_preview(role.get_slice(":", 1))
	elif role == "watch":
		_watch()
	elif role.begins_with("lobbyshot"):
		await _sleep(5.0)
		get_viewport().get_texture().get_image().save_png(main.args.shot)
		get_tree().quit()
	elif role == "host":
		_run_host()
	else:
		Net.client_msg.connect(_client_log)
		Net.server_gone.connect(func() -> void: get_tree().quit())


func _client_log(msg: String, a: Array) -> void:
	if msg in ["st", "pub", "snd", "lobby", "cfg_all"]:
		return
	var who: String = Net.my_name
	var mode: String = main.game.mode if main.game else "-"
	if msg == "hud":
		if a[0] != _last_hud:
			_last_hud = a[0]
			print("[%s/%s] hud kind -> %s" % [who, mode, a[0]])
		return
	if msg == "cfg":
		print("[%s] cfg %s = %s" % [who, a[0], a[1]])
		return
	print("[%s/%s] msg %s %s" % [who, mode, msg, str(a).substr(0, 60) if msg in ["you", "round_end", "gadget_reading", "code_result"] else ""])


func _check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)
		if S:
			print("       positions: ", S.pos)


func _wait(cond: Callable, timeout := 20.0) -> bool:
	var t := 0.0
	while not cond.call():
		await get_tree().process_frame
		t += get_process_delta_time()
		if t > timeout:
			return false
	return true


func _sleep(t: float) -> void:
	await get_tree().create_timer(t).timeout


## Time for a teleport to reach the player and come back, also with simulated delay.
## The relay gets longer: its fast service really does pause now and then.
func _settle() -> void:
	await _sleep(1.8 if not Net._links.is_empty() else 0.4 + Net.sim_lag_ms * 0.006)


func send(body: int, msg: String, args: Array = []) -> void:
	S._on_msg(S.ctrl[body], msg, args)


func tp(body: int, p: Vector3) -> void:
	S._debug(["tp", body, p, 0.0])


func _run_host() -> void:
	Config.set_value("memorise_time", 1.0)
	Config.set_value("lever_hold_time", 1.0)
	Config.set_value("task_lock_time", 0.0)
	Config.set_value("jam_time", 0.5)
	await _wait(func() -> bool: return main.server != null, 30.0)
	S = main.server
	var scenarios := ["tasks1", "mkill", "s2win_tasks", "s2win_shot", "kill", "ff", "time1", "time2"]
	for sc in scenarios:
		var ok := await _wait(func() -> bool: return main.game != null and S.phase == "play" and S.ctrl.size() == 3, 20.0)
		print("\n=== ROUND %d: %s   monster=peer %d  survivors=%s" % [main.round_index, sc, S.monster_peer, S.survivor_peer])
		if not ok:
			_check(false, "round reached play phase")
			break
		await _sleep(0.5)
		var before := {}
		for p in Net.players:
			before[p] = Net.players[p].score
		var mp := S.monster_peer
		var sp: Dictionary = S.survivor_peer.duplicate()
		var expect_row: String = await call("_sc_" + sc)
		await _wait(func() -> bool: return S.phase == "over", 10.0)
		_check(S.phase == "over", "round ended")
		var pre: String = Server.OUTCOMES[expect_row][0]
		var vp := S.victim_peer
		for p in Net.players:
			var exp: int
			if p == mp:
				exp = Config.i(pre + "_monster")
			elif p == vp:
				exp = Config.i(pre + "_victim")
			else:
				exp = Config.i(pre + "_survivor")
			_check(Net.players[p].score - before[p] == exp, "%s: peer %d got %d (expected %d)" % [sc, p, Net.players[p].score - before[p], exp])
		await _sleep(0.6)
		main.round_index += 1
		main._on_start()
	print("\nAUTOTEST DONE  failures=%d" % fails)
	await _sleep(0.5)
	get_tree().quit()


# --- scenarios: each returns the outcome key it expects ---

func _sc_tasks1() -> String:
	# everything happens at the island: the flashlight holder may not work, the other does it all
	var w: int = 3 - S.fl_holder
	var l: int = S.fl_holder
	tp(w, MapBuilder.WORK_SPOT)
	tp(l, MapBuilder.WORK_SPOT + Vector3(0, 0, 0.8))
	await _settle()
	send(l, "code", [S.code.duplicate()])
	send(l, "lever", [true])
	send(l, "gen", [true])
	_check(S.done.code == 0 and S.lever_by == 0 and S.gen_prog == 0, "flashlight holder can't use stations")
	send(w, "code", [[9, 9, 9, 9]])
	_check(S.done.code == 0, "wrong code rejected")
	for k in 2:
		send(w, "code", [S.code.duplicate()])
	_check(S.done.code == 2, "code task completed twice")
	for k in 2:
		send(w, "lever", [true])
		await _sleep(0.4)
		_check(S.lever_by == w and S.lever_prog > 0.0, "holding the lever alone progresses")
		await _sleep(1.0)
	_check(S.done.lever == 2, "lever completed twice")
	# handing over the flashlight while holding the lever lets go of it
	send(w, "lever", [true])
	await _sleep(0.2)
	send(l, "give")
	await _sleep(0.2)
	_check(S.lever_by == 0, "receiving the flashlight releases the lever")
	send(w, "give")
	send(w, "gen", [true])
	send(w, "gen", [false])
	_check(S.gen_prog == 0, "generator miss removes a hit")
	for k in 10:
		send(w, "gen", [true])
	_check(S.done.gen == 2, "generator completed twice")
	return "tasks1"


func _sc_mkill() -> String:
	tp(1, Vector3(14, 0, 15.6))
	tp(0, Vector3(14, 0, 19.6))
	await _settle()
	send(1, "shoot", [-1])
	_check(S.jam_until[1] > S.now, "miss jams the gun")
	send(1, "shoot", [0])
	_check(S.lives == 2 and S.ammo[1] == 2, "jammed gun cannot fire")
	await _sleep(0.6)
	S.form = 3
	send(1, "shoot", [0])
	_check(S.lives == 1 and S.form == -1, "first hit: one life left, forced to true form")
	_check(S.morph_block_until > S.now and S.catch_block_until > S.now, "morph and catch blocked after hit")
	send(1, "shoot", [0])
	return "mkill"


func _catch_by_debug(target: int) -> void:
	var node_before: int = main.game.bodies[target].get_instance_id()
	S._debug(["catch", target])
	await _sleep(0.5)
	_check(S.stage == 2 and S.ctrl[target] == S.monster_peer, "after catch the monster controls body %d" % target)
	_check(main.game.bodies[target].get_instance_id() == node_before, "victim's body node unchanged (host view)")
	_check(not S.ctrl.has(0), "monster's own body no longer controlled")


func _sc_s2win_tasks() -> String:
	await _catch_by_debug(1)
	# the real survivor's gadget reads the true distance to the impostor
	S.gadget_holder = 2
	S.gadget_used = false
	tp(1, Vector3(14, 0, 15.6))
	tp(2, Vector3(14, 0, 17.6))
	await _settle()
	send(2, "gadget")
	_check(S.gadget_used, "gadget used up")
	for t in ["code", "code", "lever", "lever", "gen", "gen"]:
		S._complete(t)
	return "s2win_tasks"


func _sc_s2win_shot() -> String:
	# real catch path: monster next to survivor 1, presses catch
	tp(1, Vector3(14, 0, 15.6))
	tp(0, Vector3(14, 0, 16.6))
	tp(2, Vector3(14, 0, 20.0))
	await _sleep(0.5)
	send(0, "catch", [2])
	_check(S.stage == 1 and S.catch_cd_until > S.now, "catch on a far survivor fails and starts cooldown")
	await _sleep(Config.f("catch_cooldown") + 0.2)
	send(0, "catch", [1])
	_check(S.stage == 2 and S.victim_body == 1, "real catch within range works")
	await _sleep(0.5)
	# the impostor's flashlight reading is off; the real battery drains as usual
	S.fl_holder = 1
	S.fl_on = true
	var b := S.battery
	await _sleep(0.5)
	var real := S.battery / Config.f("battery_time")
	_check(S.battery < b, "impostor's flashlight drains")
	_check(absf(S._battery_shown(1) - real) >= Config.f("imp_battery_off_min") - 0.01 and S._battery_shown(2) == real,
			"impostor's battery reading is off, the survivor's is real")
	# the impostor's gun is empty: no bullet used, no jam, no damage
	var a: int = S.ammo[1]
	S._on_msg(S.monster_peer, "shoot", [2])
	_check(S.phase == "play" and S.ammo[1] == a and S.jam_until[1] <= S.now, "impostor's gun only clicks")
	tp(2, Vector3(14, 0, 19.0))
	await _settle()
	send(2, "shoot", [1])
	return "s2win_shot"


func _sc_kill() -> String:
	await _catch_by_debug(2)
	tp(2, Vector3(14, 0, 15.6))
	tp(1, Vector3(14, 0, 16.6))
	await _sleep(0.5)
	S._on_msg(S.monster_peer, "kill", [])
	_check(S.phase == "play", "kill refused before recharge")
	S._debug(["recharge"])
	S._on_msg(S.monster_peer, "kill", [])
	return "kill"


func _sc_ff() -> String:
	tp(1, Vector3(14, 0, 15.6))
	tp(2, Vector3(14, 0, 18.6))
	await _settle()
	send(1, "shoot", [2])
	return "ff"


func _sc_time1() -> String:
	S._debug(["time", 0.5])
	return "time1"


func _sc_time2() -> String:
	await _catch_by_debug(1)
	S._debug(["time", 0.5])
	return "time2"


# --- preview screenshots (needs a window): --autotest=preview:VIEW --shot=PATH ---

func _preview(view: String) -> void:
	Net.my_name = "Me"
	await Net.host(7791, false)
	Net.players[2] = {"name": "B", "score": 0}
	Net.players[3] = {"name": "C", "score": 0}
	main.monster_offset = 0 if view in ["monster", "impostor"] else 1
	main._on_start()
	S = main.server
	await _wait(func() -> bool: return main.game != null and main.game.my_body != null)
	var g: Game = main.game
	if view != "lit":
		S.phase_t = 0.0
	await _sleep(0.3)
	if view == "impostor":
		S._debug(["catch", 1])
		await _sleep(0.5)
	var me: Body = g.my_body
	match view:
		"monster":
			me.snap_to(Vector3(14, 0, 19.5), 0.0, 0.0)
			me.cam_yaw = 0.0
			me.cam_pitch = -0.3
		"disguise":
			g.lights_debug = true
			me.snap_to(Vector3(14, 0, 15.6), PI, -0.25)
			var m: Body = g.bodies[0]
			m.snap_to(Vector3(14.6, 0, 18.5), 0.4, 0.0)
			m.set_form(Props.TYPES.find(main.args.get("type", "barrel")))
		"impostor":
			me.snap_to(MapBuilder.WORK_SPOT, 0.0, 0.1)
		"top":
			g.lights_debug = true
			var c := Camera3D.new()
			g.add_child(c)
			c.position = Vector3(14, 30, 14)
			c.rotation_degrees.x = -90
			c.current = true
			for n in g.find_children("*", "MeshInstance3D", true, false):
				if n.global_position.y > MapBuilder.H:
					n.visible = false  # the ceiling
		_:
			me.snap_to(Vector3(14, 0, 15.6), PI, -0.12)
			if view == "flash":
				S.fl_holder = 1
				S.fl_on = true
	if main.args.has("help"):
		g.hud.help.visible = true
		g.hud.help_text.text = g._controls_text()
	await _sleep(1.5)
	var img := get_viewport().get_texture().get_image()
	img.save_png(main.args.shot)
	print("saved ", main.args.shot)
	get_tree().quit()


## Prints every change of the lobby state, for tests that kill or add players.
func _watch() -> void:
	var last := ""
	while true:
		var t := "%s | players %d | round %s" % [main.status.text, Net.players.size(), main.game != null]
		if t != last:
			last = t
			print("%.1f  %s" % [Time.get_ticks_msec() / 1000.0, t])
		await get_tree().process_frame


## Every 5 seconds: how the relay behaves (ms). With --stall, the fast service also stops
## for 2.5 seconds in every 8, on all computers at the same moment.
func _relay_stats() -> void:
	while true:
		await _sleep(1.0)
		var t := Time.get_unix_time_from_system()
		if main.args.has("stall") and int(t) % 8 == 0 and Net.finder and main.game:
			Net.finder.brokers[0].freeze_until = Time.get_ticks_msec() + 2500
		if int(t) % 5 != 0:
			continue
		var links: Array = Net._links.values()
		if Net._link:
			links.append(Net._link)
		for l: RelayLink in links:
			if l.rtts.is_empty():
				continue
			var r: Array = l.rtts
			r.sort()
			print("RELAY rtt median %d p95 %d max %d | longest silence %d | backup packets %d" % [
					r[r.size() / 2], r[int(r.size() * 0.95)], r[-1], l.gap, l.backups])
			l.rtts = []
			l.gap = 0
			l.backups = 0
