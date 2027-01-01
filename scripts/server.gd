class_name Server
extends Node
## Host-only authority: roles, hits, catches, kills, tasks, battery, timers, scoring.
## Secret state (stage, who controls which body, recharge, fake readings) is only ever
## sent to the monster's and the victim's peers. Nothing here prints to the console.

const MONSTER := 0
const SURV := [1, 2]
const TASKS := ["code", "lever", "gen"]

var game: Node  # the host's Game (for physics queries)
var rng := RandomNumberGenerator.new()
var round_index := 0
var debug := false

var phase := "memorise"
var phase_t := 0.0
var time_left := 0.0
var now := 0.0
var rc := {}  # config snapshot taken at round start (the "next round" values)

var monster_peer := 0
var survivor_peer := {}  # body id -> original peer
var ctrl := {}  # body id -> peer currently controlling it
var stage := 1
var victim_body := -1
var victim_peer := 0

var pos := {}
var yaw := {}
var pitch := {}

var ammo := {}
var jam_until := {}
var fl_holder := 1
var fl_on := false
var battery := 45.0
var imp_battery_off := 0.0  # the impostor's flashlight reading is off by this fraction of full
var gadget_holder := 2
var gadget_used := false

var lives := 2
var form := -1
var morph_until := -1.0
var morph_target := -1
var morph_block_until := 0.0
var catch_block_until := 0.0
var catch_cd_until := 0.0
var hunger := 60.0
var growl_t := 0.0
var eating := false
var eat_t := 0.0
var crunch_t := 0.0
var wobble_t := 10.0
var seen_by: Array = []
var _seen_t := 0.0

var recharge := 75.0

var done := {}
var lock_until := {}
var code: Array = []
var code_prev: Array = []
var code_changed_at := -100.0
var code_t := 0.0
var lever_by := 0  # body holding the lever, 0 = nobody
var lever_prog := 0.0
var gen_prog := 0

var _bcast_t := 0.0


func _ready() -> void:
	rng.randomize()
	Net.server_msg.connect(_on_msg)


func start_round(index: int, monster_offset: int) -> void:
	round_index = index
	rc = {}
	for k in ["round_time", "sw_memorise", "memorise_time", "bullets", "monster_lives", "sw_gadget",
			"sw_task_code", "sw_task_lever", "sw_task_gen", "task_completions"]:
		rc[k] = Config.values[k]
	var ids := Net.all_ids()
	monster_peer = ids[(index + monster_offset) % ids.size()]
	var others: Array = ids.filter(func(p: int) -> bool: return p != monster_peer)
	survivor_peer = {1: others[0], 2: others[1 % others.size()]}
	ctrl = {MONSTER: monster_peer, 1: survivor_peer[1], 2: survivor_peer[2]}
	stage = 1
	victim_body = -1
	victim_peer = 0
	fl_holder = 1 + rng.randi() % 2
	# the flashlight holder starts on watch, the other at the stations
	pos = {MONSTER: MapBuilder.MONSTER_SPAWN, fl_holder: MapBuilder.WATCH_SPOT, 3 - fl_holder: MapBuilder.WORK_SPOT}
	yaw = {MONSTER: PI * 0.25, fl_holder: PI, 3 - fl_holder: 0.0}
	pitch = {MONSTER: 0.0, 1: 0.0, 2: 0.0}
	ammo = {1: int(rc.bullets), 2: int(rc.bullets)}
	jam_until = {1: 0.0, 2: 0.0}
	fl_on = false
	battery = Config.f("battery_time")
	imp_battery_off = 0.0
	gadget_holder = (3 - fl_holder) if rc.sw_gadget else -1
	gadget_used = not rc.sw_gadget
	lives = int(rc.monster_lives)
	form = -1
	morph_until = -1.0
	morph_block_until = 0.0
	catch_block_until = 0.0
	catch_cd_until = 0.0
	hunger = Config.f("hunger_time")
	growl_t = 0.0
	eating = false
	wobble_t = _next_wobble()
	seen_by = []
	recharge = Config.f("kill_recharge")
	done = {"code": 0, "lever": 0, "gen": 0}
	lock_until = {"code": 0.0, "lever": 0.0, "gen": 0.0}
	_new_code()
	lever_by = 0
	lever_prog = 0.0
	gen_prog = 0
	now = 0.0
	var layout := MapBuilder.generate_layout(rng)
	var memorise := bool(rc.sw_memorise)
	phase = "memorise" if memorise else "play"
	phase_t = float(rc.memorise_time)
	time_left = float(rc.round_time)
	Net.to_all("round_start", [layout, pos, yaw, fl_holder, phase])
	for b in ctrl:
		Net.to_client(ctrl[b], "you", [b, "monster" if b == MONSTER else "survivor"])
	if phase == "play":
		Net.to_all("phase", ["play"])


func tasks_total() -> int:
	var n := 0
	for t in TASKS:
		if _task_on(t):
			n += int(rc.task_completions)
	return n


func tasks_done() -> int:
	var n := 0
	for t in TASKS:
		n += done[t]
	return n


func _task_on(t: String) -> bool:
	return bool(rc.get({"code": "sw_task_code", "lever": "sw_task_lever", "gen": "sw_task_gen"}[t], false))


func _task_open(t: String) -> bool:
	return _task_on(t) and done[t] < int(rc.task_completions) and now >= lock_until[t]


func _next_wobble() -> float:
	return rng.randf_range(Config.f("wobble_min"), maxf(Config.f("wobble_min"), Config.f("wobble_max")))


func _new_code() -> void:
	code_prev = code
	code_changed_at = now
	code = []
	for k in Config.i("code_length"):
		code.append(rng.randi() % 8)
	code_t = Config.f("code_change_time")


func is_impostor_body(b: int) -> bool:
	return stage == 2 and b == victim_body


## Can survivor body b work at station id right now? The flashlight holder keeps watch instead.
func _can_work(b: int, id: String) -> bool:
	if b < 1 or (Config.b("sw_light_no_tasks") and fl_holder == b):
		return false
	return MapBuilder.station_dist(id, pos[b]) <= Config.f("use_range") + Config.f("lag_tolerance")


## Battery fraction shown on body b's screen: the impostor's reading is off.
func _battery_shown(b: int) -> float:
	var frac := battery / maxf(0.1, Config.f("battery_time"))
	if is_impostor_body(b):
		frac = clampf(frac + imp_battery_off, 0.02, 1.0)
	return frac


func _body_of(peer: int) -> int:
	for b in ctrl:
		if ctrl[b] == peer:
			return b
	return -1


# ------------------------------------------------------------------ tick

func _process(dt: float) -> void:
	if phase == "over":
		return
	now += dt
	if phase == "memorise":
		phase_t -= dt
		if phase_t <= 0.0:
			phase = "play"
			Net.to_all("phase", ["play"])
	elif phase == "play":
		time_left -= dt
		if time_left <= 0.0:
			time_left = 0.0
			end_round("time1" if stage == 1 else "time2")
			return
		_tick_battery(dt)
		if stage == 1:
			_tick_monster(dt)
		else:
			recharge = maxf(0.0, recharge - dt)
		_tick_tasks(dt)
		if phase != "play":
			return
	_bcast_t -= dt
	if _bcast_t <= 0.0:
		_bcast_t = 0.1
		_broadcast()


func _tick_battery(dt: float) -> void:
	var full := Config.f("battery_time")
	var rate := full / maxf(0.1, Config.f("battery_recharge_time"))
	if fl_on:
		if Config.b("sw_battery"):
			battery -= dt
			if battery <= 0.0:
				battery = 0.0
				fl_on = false
	else:
		battery = minf(full, battery + rate * dt)
	battery = minf(battery, full)


func _tick_monster(dt: float) -> void:
	if morph_until >= 0.0 and now >= morph_until:
		morph_until = -1.0
		form = morph_target
		wobble_t = _next_wobble()
		Net.to_all("form", [MONSTER, form])
	if form >= 0 and Config.b("sw_wobble"):
		wobble_t -= dt
		if wobble_t <= 0.0:
			wobble_t = _next_wobble()
			Net.to_all("wobble", [MONSTER])
	if Config.b("sw_hunger"):
		if eating:
			if not MapBuilder.in_pantry(pos[MONSTER]) or morph_until >= 0.0:
				eating = false
			else:
				eat_t += dt
				crunch_t -= dt
				if crunch_t <= 0.0:
					crunch_t = 0.4
					_sound("crunch", pos[MONSTER], Config.f("crunch_range"))
				if eat_t >= Config.f("eat_time"):
					eating = false
					hunger = Config.f("hunger_time")
		else:
			hunger = maxf(0.0, hunger - dt)
			if hunger <= 0.0:
				growl_t -= dt
				if growl_t <= 0.0:
					growl_t = Config.f("growl_interval")
					_sound("growl", pos[MONSTER] + Vector3(0, 1, 0), Config.f("growl_range"))
	_seen_t -= dt
	if _seen_t <= 0.0:
		_seen_t = 0.2
		seen_by = []
		for b in SURV:
			if _sees(b, pos[MONSTER] + Vector3(0, 0.6, 0)):
				seen_by.append(b)


## Can survivor body b see point p (inside its view and no wall/furniture between)?
func _sees(b: int, p: Vector3) -> bool:
	var eye: Vector3 = pos[b] + Vector3(0, Config.f("eye_height"), 0)
	var look := Vector3(0, 0, -1).rotated(Vector3.RIGHT, pitch[b]).rotated(Vector3.UP, yaw[b])
	var to := p - eye
	if to.length() < 0.01:
		return true
	var vfov := deg_to_rad(Config.f("survivor_fov"))
	var hfov := 2.0 * atan(tan(vfov * 0.5) * 16.0 / 9.0)
	if look.angle_to(to) > hfov * 0.5:
		return false
	return _clear(eye, p, Props.L_WORLD | Props.L_FURN)


func _clear(a: Vector3, b: Vector3, mask: int) -> bool:
	if game == null or not is_instance_valid(game):
		return true
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(a, b, mask)
	return space.intersect_ray(q).is_empty()


func _tick_tasks(dt: float) -> void:
	if _task_on("code"):
		code_t -= dt
		if code_t <= 0.0:
			_new_code()
	if _task_on("lever"):
		if lever_by != 0 and not _can_work(lever_by, "lever"):
			_release_lever()
		if lever_by != 0 and _task_open("lever"):
			lever_prog += dt
			if lever_prog >= Config.f("lever_hold_time"):
				_release_lever()
				_complete("lever")
		else:
			lever_prog = 0.0


func _release_lever() -> void:
	if lever_by != 0 and ctrl.has(lever_by):
		Net.to_client(ctrl[lever_by], "lever_release", [])
	lever_by = 0


func _complete(t: String) -> void:
	done[t] += 1
	lock_until[t] = now + Config.f("task_lock_time")
	if t == "gen":
		gen_prog = 0
	if t == "lever":
		lever_prog = 0.0
	if tasks_total() > 0 and tasks_done() >= tasks_total():
		end_round("tasks1" if stage == 1 else "s2win_tasks")


func _broadcast() -> void:
	var locks := {}
	for t in TASKS:
		if not _task_on(t):
			locks[t] = -2.0
		elif done[t] >= int(rc.task_completions):
			locks[t] = -1.0
		else:
			locks[t] = maxf(0.0, lock_until[t] - now)
	var full := Config.f("battery_time")
	var flick: bool = fl_on and Config.b("sw_battery") and battery / full < Config.f("flicker_below")
	var t_show := phase_t if phase == "memorise" else time_left
	Net.to_all("pub", [phase, t_show, tasks_done(), tasks_total(), fl_holder, fl_on, flick,
			lever_by != 0, lever_prog / maxf(0.1, Config.f("lever_hold_time")), gen_prog, code, locks], true)
	for b in ctrl:
		var peer: int = ctrl[b]
		if b == MONSTER:
			if stage == 1:
				Net.to_client(peer, "hud", ["mon", lives, hunger / maxf(1.0, Config.f("hunger_time")), seen_by,
						maxf(0.0, catch_block_until - now), maxf(0.0, morph_block_until - now),
						eat_t / Config.f("eat_time") if eating else -1.0, morph_until >= 0.0], true)
		else:
			var kind := "surv"
			if is_impostor_body(b):
				kind = "imp"
			var shown_ammo: int = 0 if kind == "imp" and Config.b("sw_imp_empty_gun") else ammo[b]
			var row := [kind, shown_ammo, maxf(0.0, jam_until[b] - now), fl_holder == b, _battery_shown(b),
					gadget_holder == b and not gadget_used]
			if kind == "imp":
				row.append(recharge)
				Net.to_client(peer, "hud", row, true)
				var vrow := row.duplicate()
				vrow[0] = "vic"
				Net.to_client(victim_peer, "hud", vrow, true)
			else:
				Net.to_client(peer, "hud", row, true)


func _sound(sound: String, p: Vector3, audible: float) -> void:
	Net.to_all("snd", [sound, p, audible])


# ------------------------------------------------------------------ messages

func _on_msg(sender: int, msg: String, a: Array) -> void:
	if phase == "over" and msg != "dbg":
		return
	var b := _body_of(sender)
	match msg:
		"st":
			var id: int = a[0]
			if ctrl.get(id, -1) != sender:
				return
			if id == MONSTER and (phase == "memorise" or stage == 2):
				return
			pos[id] = a[1]
			yaw[id] = a[2]
			pitch[id] = a[3]
			for p in Net.all_ids():
				if p != sender:
					Net.to_client(p, "st", [id, a[1], a[2], a[3]], true)
		"morph":
			if b != MONSTER or stage != 1 or phase != "play" or morph_until >= 0.0:
				return
			var target: int = a[0]
			if target >= 0:
				if now < morph_block_until or target >= Props.TYPES.size():
					return
				var pp: Vector3 = a[1]
				var d := Vector2(pp.x, pp.z).distance_to(Vector2(pos[MONSTER].x, pos[MONSTER].z))
				if d > Config.f("morph_range") + Config.f("lag_tolerance"):
					return
			elif form < 0:
				return
			morph_target = target
			morph_until = now + Config.f("morph_time")
			eating = false
			Net.to_all("morphing", [MONSTER])
			_sound("pop", pos[MONSTER] + Vector3(0, 0.6, 0), Config.f("pop_range"))
		"catch":
			if b != MONSTER or stage != 1 or phase != "play":
				return
			if now < catch_cd_until or now < catch_block_until or morph_until >= 0.0:
				return
			var t: int = a[0]
			if t in SURV and _in_reach(MONSTER, t, Config.f("catch_range")):
				do_catch(t)
			else:
				catch_cd_until = now + Config.f("catch_cooldown")
				Net.to_client(sender, "catch_fail", [Config.f("catch_cooldown")])
		"eat":
			if b != MONSTER or stage != 1 or phase != "play" or not Config.b("sw_hunger"):
				return
			if a[0] and MapBuilder.in_pantry(pos[MONSTER]) and morph_until < 0.0:
				if not eating:
					eating = true
					eat_t = 0.0
					crunch_t = 0.0
			else:
				eating = false
		"fl":
			if b < 1 or fl_holder != b or phase == "over":
				return
			if fl_on:
				fl_on = false
			elif not Config.b("sw_battery") or battery > 0.5:
				fl_on = true
			_sound("click", pos[b] + Vector3(0, 1.4, 0), 6.0)
		"give":
			if b < 1 or not Config.b("sw_handover"):
				return
			var partner := 3 - b
			if pos[b].distance_to(pos[partner]) > Config.f("handover_range") + Config.f("lag_tolerance"):
				return
			if fl_holder == b:
				fl_holder = partner
			elif gadget_holder == b and not gadget_used:
				gadget_holder = partner
		"gadget":
			if b < 1 or gadget_holder != b or gadget_used or phase != "play":
				return
			gadget_used = true
			_sound("beep", pos[b] + Vector3(0, 1.3, 0), Config.f("gadget_beep_range"))
			if is_impostor_body(b):
				if Config.b("sw_fake_gadget"):
					Net.to_client(sender, "gadget_choose", [])
				else:
					_send_reading_imp(_reading(0.0))
			else:
				var mpos: Vector3 = pos[MONSTER] if stage == 1 else pos[victim_body]
				Net.to_client(sender, "gadget_reading", [_reading(pos[b].distance_to(mpos))])
		"gadget_fake":
			if stage == 2 and sender == monster_peer and a[0] in ["NEAR", "MEDIUM", "FAR"]:
				_send_reading_imp(a[0])
		"shoot":
			_shoot(b, sender, a)
		"kill":
			if stage != 2 or sender != monster_peer or recharge > 0.0 or phase != "play":
				return
			var t := 3 - victim_body
			if _in_reach(victim_body, t, Config.f("kill_range")):
				end_round("kill")
		"code":
			if not _can_work(b, "keypad"):
				return
			if not _task_open("code"):
				Net.to_client(sender, "code_result", [false])
				return
			var entry: Array = a[0]
			var ok := entry == code or (entry == code_prev and now - code_changed_at < 1.5)
			Net.to_client(sender, "code_result", [ok])
			if ok:
				_complete("code")
		"lever":
			if a[0]:
				if _task_open("lever") and _can_work(b, "lever"):
					lever_by = b
			elif lever_by == b and b != 0:
				lever_by = 0
		"gen":
			if not _task_open("gen") or not _can_work(b, "generator"):
				return
			if a[0]:
				gen_prog += 1
				if gen_prog >= Config.i("gen_hits"):
					_complete("gen")
			else:
				gen_prog = maxi(0, gen_prog - 1)
		"dbg":
			if debug:
				_debug(a)


func _reading(d: float) -> String:
	if d <= Config.f("gadget_near"):
		return "NEAR"
	if d <= Config.f("gadget_medium"):
		return "MEDIUM"
	return "FAR"


func _send_reading_imp(text: String) -> void:
	Net.to_client(monster_peer, "gadget_reading", [text])
	Net.to_client(victim_peer, "gadget_reading", [text])


func _in_reach(from_b: int, to_b: int, reach: float) -> bool:
	var a: Vector3 = pos[from_b]
	var c: Vector3 = pos[to_b]
	if Vector2(a.x, a.z).distance_to(Vector2(c.x, c.z)) > reach + Config.f("lag_tolerance"):
		return false
	return _clear(a + Vector3(0, 1.0, 0), c + Vector3(0, 1.0, 0), Props.L_WORLD)


func _shoot(b: int, sender: int, a: Array) -> void:
	if b < 1 or phase != "play":
		return
	if now < jam_until[b]:
		return
	if ammo[b] <= 0 or (is_impostor_body(b) and Config.b("sw_imp_empty_gun")):
		_sound("click", pos[b] + Vector3(0, 1.4, 0), 8.0)  # dry fire
		return
	ammo[b] -= 1
	_sound("bang", pos[b] + Vector3(0, 1.4, 0), Config.f("bang_range"))
	var t: int = a[0]
	var valid := t >= 0 and t != b and ctrl.has(t) and pos.has(t)
	if valid and t == MONSTER and stage != 1:
		valid = false
	if valid:
		var d := Vector2(pos[b].x, pos[b].z).distance_to(Vector2(pos[t].x, pos[t].z))
		valid = d <= Config.f("gun_range") + Config.f("lag_tolerance") * 2.0
	if not valid:
		jam_until[b] = now + Config.f("jam_time")
		return
	if t == MONSTER:
		lives -= 1
		if lives <= 0:
			end_round("mkill")
			return
		morph_until = -1.0
		eating = false
		if form >= 0:
			form = -1
			Net.to_all("form", [MONSTER, -1])
		morph_block_until = now + Config.f("shot_morph_block")
		catch_block_until = now + Config.f("shot_catch_block")
		Net.to_client(monster_peer, "hit", [lives])
		return
	# t is a survivor body
	if is_impostor_body(b):
		return  # the impostor's bullets do no damage to the survivor
	if is_impostor_body(t):
		end_round("s2win_shot")
	elif stage == 1 and Config.b("sw_friendly_fire"):
		end_round("ff")


# ------------------------------------------------------------------ the catch

func do_catch(target: int) -> void:
	stage = 2
	victim_body = target
	victim_peer = ctrl[target]
	ctrl[target] = monster_peer
	ctrl.erase(MONSTER)
	eating = false
	morph_until = -1.0
	recharge = Config.f("kill_recharge")
	# the stolen body's flashlight reading is off by a random amount, up or down
	var off := rng.randf_range(Config.f("imp_battery_off_min"), maxf(Config.f("imp_battery_off_min"), Config.f("imp_battery_off_max")))
	var frac := battery / maxf(0.1, Config.f("battery_time"))
	var sgn := -1.0 if rng.randf() < 0.5 else 1.0
	if frac + sgn * off > 1.0 or frac + sgn * off < 0.02:
		sgn = -sgn
	imp_battery_off = sgn * off
	var held_lever := "lever" if lever_by == target else ""
	Net.to_all("hide_body", [MONSTER])
	Net.to_client(monster_peer, "takeover", [target, pos[target], yaw[target], pitch[target], held_lever])
	Net.to_client(victim_peer, "taken", [target])


# ------------------------------------------------------------------ end of round

const OUTCOMES := {
	"tasks1": ["pts_tasks1", "All tasks done and nobody was caught. The survivors escape!"],
	"mkill": ["pts_mkill", "The monster was shot dead!"],
	"s2win_tasks": ["pts_s2win", "The tasks got done before the impostor could strike."],
	"s2win_shot": ["pts_s2win", "The survivor shot the impostor!"],
	"kill": ["pts_kill", "The impostor killed the last survivor."],
	"ff": ["pts_ff", "A survivor shot their real friend!"],
	"time1": ["pts_time1", "Time ran out. Nobody escaped."],
	"time2": ["pts_time2", "Time ran out with the impostor still hidden."],
}


func end_round(outcome: String) -> void:
	if phase == "over":
		return
	phase = "over"
	var o: Array = OUTCOMES[outcome]
	var pre: String = o[0]
	var pts := {}
	pts[monster_peer] = Config.i(pre + "_monster")
	for b in SURV:
		var p: int = survivor_peer[b]
		if p == victim_peer and Config.defs.has(pre + "_victim"):
			pts[p] = Config.i(pre + "_victim")
		else:
			pts[p] = Config.i(pre + "_survivor")
	for p in pts:
		if Net.players.has(p):
			Net.players[p]["score"] += pts[p]
	var lines: Array = [o[1]]
	lines.append("Monster: %s" % _name(monster_peer))
	if victim_peer != 0:
		lines.append("%s was caught and became the impostor's puppet." % _name(victim_peer))
	lines.append("Tasks: %d / %d" % [tasks_done(), tasks_total()])
	var totals := {}
	for p in Net.players:
		totals[p] = Net.players[p]["score"]
	Net.to_all("round_end", ["\n".join(lines), pts, outcome, totals])
	Net.broadcast_lobby()


func _name(p: int) -> String:
	return Net.players[p]["name"] if Net.players.has(p) else "?"


func abort(reason: String) -> void:
	phase = "over"
	Net.to_all("abort", [reason])


# ------------------------------------------------------------------ debug

func _debug(a: Array) -> void:
	match a[0]:
		"catch":
			if stage == 1 and phase == "play":
				var best := 1
				if pos[2].distance_to(pos[MONSTER]) < pos[1].distance_to(pos[MONSTER]):
					best = 2
				if a.size() > 1:
					best = a[1]
				do_catch(best)
		"recharge":
			recharge = 0.0
		"time":
			time_left = a[1]
		"phase_play":
			phase_t = 0.0
		"tp":
			var id: int = a[1]
			pos[id] = a[2]
			yaw[id] = a[3] if a.size() > 3 else yaw[id]
			if ctrl.has(id):
				Net.to_client(ctrl[id], "tp", [id, a[2], yaw[id]])
		"complete":
			_complete(a[1])
		"hunger":
			hunger = a[1]
