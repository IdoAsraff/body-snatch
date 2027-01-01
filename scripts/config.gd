extends Node
## Every gameplay number lives here. The F1 tuning panel builds itself from DEFS,
## so adding an entry here adds it to the panel.
## Entry: [key, default, min, max, step, group, description, live]
## live = true: applies immediately. false: applies from the next round.
## The default's type decides the control: bool -> checkbox, int/float -> slider + number box.

signal changed(key: String)

const DEFS := [
	# --- Round ---
	["round_time", 300.0, 30.0, 1800.0, 5.0, "Round", "Round length after lights out (s)", false],
	["sw_memorise", true, 0, 1, 1, "Round", "Switch: memorise phase with lights on", false],
	["memorise_time", 10.0, 1.0, 60.0, 1.0, "Round", "Memorise phase length (s)", false],

	# --- Survivor ---
	["walk_speed", 3.5, 0.5, 10.0, 0.1, "Survivor", "Survivor (and impostor) walk speed (m/s)", true],
	["survivor_fov", 75.0, 40.0, 120.0, 1.0, "Survivor", "Survivor first-person field of view (deg)", true],
	["eye_height", 1.6, 0.8, 2.2, 0.05, "Survivor", "Survivor eye height (m)", true],
	["mouse_sens", 0.15, 0.02, 1.0, 0.01, "Survivor", "Mouse sensitivity (all players)", true],

	# --- Light & vision ---
	["dark_ambient", 0.006, 0.0, 0.3, 0.002, "Vision", "Ambient light in the dark (0 = pitch black)", true],
	["glow_radius", 3.0, 0.5, 10.0, 0.1, "Vision", "Survivor personal glow radius (m), only that player sees it", true],
	["glow_energy", 0.5, 0.0, 4.0, 0.05, "Vision", "Survivor personal glow brightness", true],
	["station_light_radius", 2.0, 0.5, 8.0, 0.1, "Vision", "Task station light radius (m)", true],
	["station_light_energy", 1.2, 0.0, 6.0, 0.1, "Vision", "Task station light brightness", true],
	["memorise_ambient", 0.9, 0.0, 3.0, 0.05, "Vision", "Ambient brightness while lights are on", true],
	["monster_ambient", 0.55, 0.0, 3.0, 0.05, "Vision", "Monster's blue night-vision brightness", true],
	["monster_tint", 0.18, 0.0, 1.0, 0.01, "Vision", "Strength of the monster's blue screen tint", true],
	["sw_xray", true, 0, 1, 1, "Vision", "Switch: monster sees survivors through walls (stage 1)", true],
	["xray_alpha", 0.22, 0.0, 1.0, 0.01, "Vision", "Opacity of the survivor outlines the monster sees", true],

	# --- Flashlight ---
	["fl_angle", 22.0, 5.0, 80.0, 0.5, "Flashlight", "Flashlight spot_angle (half of cone width, deg)", true],
	["fl_range", 12.0, 2.0, 40.0, 0.5, "Flashlight", "Flashlight range (m)", true],
	["fl_energy", 5.0, 0.0, 30.0, 0.1, "Flashlight", "Flashlight brightness", true],
	["fl_softness", 0.6, 0.05, 5.0, 0.05, "Flashlight", "Flashlight edge falloff (spot_angle_attenuation)", true],
	["sw_fl_shadows", true, 0, 1, 1, "Flashlight", "Switch: flashlight casts shadows", true],
	["sw_battery", true, 0, 1, 1, "Flashlight", "Switch: flashlight battery drains", true],
	["battery_time", 45.0, 5.0, 300.0, 1.0, "Flashlight", "Battery life when full (s)", true],
	["battery_recharge_time", 15.0, 1.0, 120.0, 1.0, "Flashlight", "Time to recharge from empty to full while off (s)", true],
	["flicker_below", 0.2, 0.0, 1.0, 0.01, "Flashlight", "Flashlight flickers below this battery fraction", true],

	# --- Items ---
	["sw_handover", true, 0, 1, 1, "Items", "Switch: items can be handed to a partner", true],
	["handover_range", 2.0, 0.5, 10.0, 0.1, "Items", "Max distance to hand over an item (m)", true],
	["sw_gadget", true, 0, 1, 1, "Items", "Switch: survivors get the distance gadget", false],
	["gadget_near", 6.0, 1.0, 30.0, 0.5, "Items", "Gadget says NEAR up to this distance (m)", true],
	["gadget_medium", 12.0, 2.0, 60.0, 0.5, "Items", "Gadget says MEDIUM up to this distance, FAR beyond (m)", true],
	["gadget_beep_range", 10.0, 1.0, 100.0, 1.0, "Items", "Gadget beep heard within (m)", true],
	["gadget_text_time", 4.0, 0.5, 15.0, 0.5, "Items", "How long the gadget reading stays on screen (s)", true],
	["sw_fake_gadget", true, 0, 1, 1, "Items", "Switch: impostor can choose a fake gadget reading", true],

	# --- Gun ---
	["bullets", 3, 0, 20, 1, "Gun", "Bullets per survivor per round", false],
	["gun_range", 15.0, 1.0, 60.0, 0.5, "Gun", "Hitscan range (m)", true],
	["jam_time", 6.0, 0.0, 30.0, 0.5, "Gun", "A miss jams the gun for (s)", true],
	["sw_friendly_fire", true, 0, 1, 1, "Gun", "Switch: friendly fire", true],
	["bang_range", 200.0, 5.0, 500.0, 5.0, "Gun", "Gunshot heard within (m)", true],

	# --- Monster, Stage 1 ---
	["monster_speed", 5.5, 0.5, 15.0, 0.1, "Monster", "True-form speed (m/s)", true],
	["monster_fov", 80.0, 40.0, 120.0, 1.0, "Monster", "Monster third-person field of view (deg)", true],
	["monster_cam_dist", 3.0, 0.5, 10.0, 0.1, "Monster", "Third-person camera distance behind (m)", true],
	["monster_cam_height", 1.4, 0.2, 4.0, 0.1, "Monster", "Third-person camera pivot height (m)", true],
	["monster_height", 1.6, 0.6, 3.0, 0.05, "Monster", "True-form blob height (m)", false],
	["footstep_range", 8.0, 0.5, 40.0, 0.5, "Monster", "True-form footsteps heard within (m)", true],
	["morph_range", 4.0, 0.5, 15.0, 0.25, "Monster", "Max distance to an object to copy it (m)", true],
	["morph_time", 0.6, 0.0, 5.0, 0.05, "Monster", "Time to morph (s)", true],
	["pop_range", 5.0, 0.5, 40.0, 0.5, "Monster", "Morph 'pop' heard within (m)", true],
	["slide_speed", 1.2, 0.0, 6.0, 0.05, "Monster", "Disguised slide speed (m/s)", true],
	["disguise_turn_speed", 90.0, 0.0, 720.0, 5.0, "Monster", "Disguised turn speed while moving (deg/s)", true],
	["scrape_range", 4.0, 0.5, 40.0, 0.5, "Monster", "Disguised scrape heard within (m)", true],
	["sw_wobble", true, 0, 1, 1, "Monster", "Switch: disguise wobble tell", true],
	["wobble_min", 8.0, 0.5, 60.0, 0.5, "Monster", "Shortest time between wobbles (s)", true],
	["wobble_max", 12.0, 0.5, 60.0, 0.5, "Monster", "Longest time between wobbles (s)", true],
	["wobble_angle", 3.0, 0.0, 30.0, 0.5, "Monster", "Wobble tilt (deg)", true],
	["wobble_duration", 0.3, 0.05, 3.0, 0.05, "Monster", "Wobble duration (s)", true],
	["catch_range", 1.5, 0.3, 6.0, 0.1, "Monster", "Catch range (m)", true],
	["catch_cooldown", 2.0, 0.0, 20.0, 0.25, "Monster", "Cooldown after a failed catch (s)", true],
	["monster_lives", 2, 1, 10, 1, "Monster", "Hits the monster survives in stage 1 (last hit kills)", false],
	["shot_morph_block", 5.0, 0.0, 60.0, 0.5, "Monster", "After a non-lethal hit, morphing blocked for (s)", true],
	["shot_catch_block", 15.0, 0.0, 120.0, 0.5, "Monster", "After a non-lethal hit, catching blocked for (s)", true],

	# --- Hunger ---
	["sw_hunger", false, 0, 1, 1, "Hunger", "Switch: monster hunger (eat in the pantry corner)", true],
	["hunger_time", 60.0, 5.0, 600.0, 5.0, "Hunger", "A full hunger meter lasts (s)", true],
	["growl_interval", 5.0, 0.5, 60.0, 0.5, "Hunger", "When starving, growl every (s)", true],
	["growl_range", 15.0, 1.0, 100.0, 1.0, "Hunger", "Growl heard within (m)", true],
	["eat_time", 4.0, 0.5, 30.0, 0.5, "Hunger", "Hold E in the pantry this long to eat (s)", true],
	["crunch_range", 6.0, 0.5, 40.0, 0.5, "Hunger", "Eating crunch heard within (m)", true],

	# --- Stage 2 ---
	["kill_recharge", 75.0, 0.0, 600.0, 5.0, "Stage 2", "Kill recharge after the catch (s)", true],
	["kill_range", 1.5, 0.3, 6.0, 0.1, "Stage 2", "Impostor kill range (m)", true],
	["taken_black_time", 0.5, 0.0, 5.0, 0.1, "Stage 2", "Victim's screen stays black for (s)", true],

	# --- Tasks ---
	["sw_task_code", true, 0, 1, 1, "Tasks", "Switch: code task", false],
	["sw_task_lever", true, 0, 1, 1, "Tasks", "Switch: lever task (hold E)", false],
	["sw_task_gen", true, 0, 1, 1, "Tasks", "Switch: generator task", false],
	["task_completions", 2, 1, 10, 1, "Tasks", "Completions needed per task", false],
	["sw_light_no_tasks", true, 0, 1, 1, "Tasks", "Switch: whoever holds the flashlight can't use stations", true],
	["task_lock_time", 20.0, 0.0, 120.0, 1.0, "Tasks", "Task locks after a completion for (s)", true],
	["use_range", 1.8, 0.5, 5.0, 0.1, "Tasks", "Max distance to use a station (m)", true],
	["code_length", 4, 1, 8, 1, "Tasks", "Symbols in the code", true],
	["code_change_time", 20.0, 3.0, 120.0, 1.0, "Tasks", "Code changes every (s)", true],
	["key_delay", 0.2, 0.0, 3.0, 0.05, "Tasks", "Keypad press registers after (s)", true],
	["lever_hold_time", 6.0, 0.5, 60.0, 0.5, "Tasks", "Hold the lever for (s)", true],
	["gen_hits", 5, 1, 20, 1, "Tasks", "Generator hits needed", true],
	["gen_needle_speed", 0.9, 0.1, 5.0, 0.05, "Tasks", "Generator needle sweeps per second", true],
	["gen_zone_width", 0.16, 0.02, 0.8, 0.01, "Tasks", "Generator green zone width (fraction of bar)", true],

	# --- Impostor penalties ---
	["imp_key_delay", 0.8, 0.0, 5.0, 0.05, "Impostor", "Impostor keypad press registers after (s)", true],
	["imp_slip_interval", 3.0, 0.5, 30.0, 0.25, "Impostor", "Impostor lever grip slips every (s)", true],
	["imp_slip_window", 0.5, 0.1, 5.0, 0.05, "Impostor", "Impostor must re-press E within (s)", true],
	["imp_needle_mult", 1.5, 1.0, 5.0, 0.05, "Impostor", "Impostor generator needle speed multiplier", true],
	["imp_swirl", 1.0, 0.0, 3.0, 0.05, "Impostor", "Strength of the swirl the impostor sees at the task stations (0 = off)", true],
	["sw_imp_empty_gun", true, 0, 1, 1, "Impostor", "Switch: the impostor's gun is empty (it only clicks)", true],
	["imp_battery_off_min", 0.25, 0.0, 1.0, 0.01, "Impostor", "Impostor's flashlight reading is off by at least (fraction of full)", true],
	["imp_battery_off_max", 0.45, 0.0, 1.0, 0.01, "Impostor", "Impostor's flashlight reading is off by at most (fraction of full)", true],

	# --- Map ---
	["objects", 110, 0, 160, 1, "Map", "Copyable objects in the room (max 160 spots)", false],
	["min_per_type", 4, 0, 10, 1, "Map", "Minimum of each object type", false],

	# --- Sound ---
	["hum_db", -22.0, -60.0, 0.0, 1.0, "Sound", "Room hum volume (dB)", true],
	["creak_min", 15.0, 1.0, 120.0, 1.0, "Sound", "Shortest time between random creaks (s)", true],
	["creak_max", 30.0, 1.0, 240.0, 1.0, "Sound", "Longest time between random creaks (s)", true],

	# --- Network ---
	["send_rate", 20.0, 5.0, 60.0, 1.0, "Network", "Movement updates per second", true],
	["interp_delay", 0.12, 0.0, 0.5, 0.01, "Network", "Remote movement smoothing delay (s)", true],
	["lag_tolerance", 1.0, 0.0, 4.0, 0.1, "Network", "Extra range the host allows for lag on catches, kills, shots (m)", true],

	# --- Points ---
	["pts_tasks1_monster", 0, 0, 10, 1, "Points", "All tasks done, nobody caught: monster", true],
	["pts_tasks1_survivor", 3, 0, 10, 1, "Points", "All tasks done, nobody caught: each survivor", true],
	["pts_mkill_monster", 0, 0, 10, 1, "Points", "Monster killed in stage 1: monster", true],
	["pts_mkill_survivor", 3, 0, 10, 1, "Points", "Monster killed in stage 1: each survivor", true],
	["pts_s2win_monster", 2, 0, 10, 1, "Points", "Stage 2 tasks done or impostor shot: monster", true],
	["pts_s2win_survivor", 1, 0, 10, 1, "Points", "Stage 2 tasks done or impostor shot: survivor", true],
	["pts_s2win_victim", 0, 0, 10, 1, "Points", "Stage 2 tasks done or impostor shot: victim", true],
	["pts_kill_monster", 3, 0, 10, 1, "Points", "Last survivor killed: monster", true],
	["pts_kill_survivor", 0, 0, 10, 1, "Points", "Last survivor killed: survivor", true],
	["pts_kill_victim", 1, 0, 10, 1, "Points", "Last survivor killed: victim", true],
	["pts_ff_monster", 3, 0, 10, 1, "Points", "Survivor shot their real friend: monster", true],
	["pts_ff_survivor", 0, 0, 10, 1, "Points", "Survivor shot their real friend: each survivor", true],
	["pts_time1_monster", 1, 0, 10, 1, "Points", "Time out in stage 1: monster", true],
	["pts_time1_survivor", 0, 0, 10, 1, "Points", "Time out in stage 1: each survivor", true],
	["pts_time2_monster", 3, 0, 10, 1, "Points", "Time out in stage 2: monster", true],
	["pts_time2_survivor", 0, 0, 10, 1, "Points", "Time out in stage 2: survivor", true],
	["pts_time2_victim", 1, 0, 10, 1, "Points", "Time out in stage 2: victim", true],
]

var values := {}
var defs := {}  # key -> entry


func _ready() -> void:
	for d in DEFS:
		defs[d[0]] = d
		values[d[0]] = d[1]


func f(key: String) -> float:
	return float(values[key])


func i(key: String) -> int:
	return int(values[key])


func b(key: String) -> bool:
	return bool(values[key])


func default_of(key: String) -> Variant:
	return defs[key][1]


## Coerces to the default's type and clamps to range. Returns the stored value.
func set_value(key: String, v: Variant) -> Variant:
	if not defs.has(key):
		return null
	var d: Array = defs[key]
	var cur: Variant
	match typeof(d[1]):
		TYPE_BOOL:
			cur = bool(v)
		TYPE_INT:
			cur = clampi(int(round(float(v))), int(d[2]), int(d[3]))
		_:
			cur = clampf(float(v), float(d[2]), float(d[3]))
	if values[key] != cur:
		values[key] = cur
		changed.emit(key)
	return cur


func reset_all() -> void:
	for d in DEFS:
		set_value(d[0], d[1])


func apply_dict(dict: Dictionary) -> void:
	for k in dict:
		set_value(String(k), dict[k])


# --- Presets: JSON files next to the executable (or in the project's presets/ folder) ---

func presets_dir() -> String:
	var dir: String
	if OS.has_feature("template") and OS.has_feature("macos"):
		dir = ProjectSettings.globalize_path("user://presets")  # a Mac app cannot write next to itself
	elif OS.has_feature("template"):
		dir = OS.get_executable_path().get_base_dir().path_join("presets")
	else:
		dir = ProjectSettings.globalize_path("res://presets")
	DirAccess.make_dir_recursive_absolute(dir)
	return dir


func list_presets() -> PackedStringArray:
	var out := PackedStringArray()
	var da := DirAccess.open(presets_dir())
	if da:
		for fn in da.get_files():
			if fn.ends_with(".json"):
				out.append(fn.get_basename())
	out.sort()
	return out


func save_preset(preset_name: String) -> bool:
	var clean := preset_name.strip_edges().validate_filename()
	if clean == "" or clean.to_lower() == "default":
		return false
	var fa := FileAccess.open(presets_dir().path_join(clean + ".json"), FileAccess.WRITE)
	if fa == null:
		return false
	fa.store_string(JSON.stringify(values, "\t", false))
	return true


func load_preset(preset_name: String) -> bool:
	if preset_name.to_lower() == "default":
		reset_all()
		return true
	var fa := FileAccess.open(presets_dir().path_join(preset_name + ".json"), FileAccess.READ)
	if fa == null:
		return false
	var data: Variant = JSON.parse_string(fa.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return false
	reset_all()
	apply_dict(data)
	return true
