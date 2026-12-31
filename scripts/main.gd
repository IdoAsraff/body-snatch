extends Node
## Entry point: lobby, result screen, tuning panel, round lifecycle.
## Command-line (after "--"): --debug --autohost --autojoin=IP:PORT --name=X --win=N
##   --lag=MS (simulated one-way delay) --monster=N (who is monster first) --autotest=NAME

const SETTINGS := "user://settings.cfg"

var debug := false
var args := {}
var game: Game
var server: Server
var tuning: TuningPanel
var round_index := 0
var monster_offset := 0

var lobby: Control
var name_edit: LineEdit
var ip_edit: LineEdit
var port_edit: LineEdit
var host_port_edit: LineEdit
var status: Label
var players_label: Label
var start_btn: Button
var addr_label: Label

var result: Control
var result_label: Label
var next_btn: Button


func _ready() -> void:
	_parse_args()
	debug = args.has("debug") and not OS.has_feature("template")
	_setup_inputs()
	if args.has("lag"):
		Net.sim_lag_ms = int(args.lag)
	if args.has("monster"):
		monster_offset = int(args.monster)
	if args.has("win"):
		_tile_window(int(args.win))
	_build_lobby()
	_build_result()
	tuning = TuningPanel.new()
	add_child(tuning)
	Net.client_msg.connect(_on_client_msg)
	Net.players_changed.connect(_refresh_players)
	Net.join_failed.connect(func(r: String) -> void:
		status.text = r
		if args.has("autojoin"):
			get_tree().create_timer(1.0).timeout.connect(_autojoin))
	Net.joined.connect(func() -> void: status.text = "Connected. Waiting for the host to start.")
	Net.peer_left.connect(_on_peer_left)
	Net.server_gone.connect(func() -> void: _to_lobby("The host left."))
	if args.has("name"):
		name_edit.text = args.name
	if args.has("autohost"):
		_on_host()
	elif args.has("autojoin"):
		_autojoin()
	if args.has("autotest"):
		var t: Node = load("res://tests/autotest.gd").new()
		t.set("main", self)
		add_child(t)


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a).trim_prefix("--")
		var kv := s.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"


func _tile_window(i: int) -> void:
	var r := DisplayServer.screen_get_usable_rect()
	var w := r.size.x / 3
	var h := int(w * 9.0 / 16.0)
	DisplayServer.window_set_size(Vector2i(w, h))
	DisplayServer.window_set_position(r.position + Vector2i(i * w, 40 + (i % 2) * 60))


func _setup_inputs() -> void:
	var keys := {
		"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D,
		"use": KEY_E, "give": KEY_G, "gadget": KEY_Q, "kill": KEY_F, "tune": KEY_F1,
		"dbg_catch": KEY_F5, "dbg_recharge": KEY_F6, "dbg_lights": KEY_F7,
	}
	for action in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var ev := InputEventKey.new()
		ev.physical_keycode = keys[action]
		InputMap.action_add_event(action, ev)
	for pair in [["shoot", MOUSE_BUTTON_LEFT], ["alt", MOUSE_BUTTON_RIGHT]]:
		if not InputMap.has_action(pair[0]):
			InputMap.add_action(pair[0])
		var mb := InputEventMouseButton.new()
		mb.button_index = pair[1]
		InputMap.action_add_event(pair[0], mb)


func _input(e: InputEvent) -> void:
	if e.is_action_pressed("tune") and (Net.is_host() or not Net.active):
		tuning.toggle()
		if game:
			game.input_blocked = tuning.is_open()
			if not tuning.is_open() and not game.over and game.ui == "" and game.mode != "victim":
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ lobby UI

func _build_lobby() -> void:
	lobby = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#1B1D2B")
	sb.set_content_margin_all(40)
	lobby.add_theme_stylebox_override("panel", sb)
	lobby.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(lobby)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	lobby.add_child(v)
	var t := Label.new()
	t.text = "BODY SNATCH  -  3-player prototype"
	t.add_theme_font_size_override("font_size", 34)
	t.add_theme_color_override("font_color", Color("#8A4DFF"))
	v.add_child(t)
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	name_edit = _field(v, "Your name", cfg.get_value("net", "name", "Player"))
	var hh := HBoxContainer.new()
	v.add_child(hh)
	host_port_edit = _inline(hh, "Host on port", str(cfg.get_value("net", "host_port", Net.DEFAULT_PORT)), 100)
	var hb := Button.new()
	hb.text = "  Host game  "
	hb.pressed.connect(_on_host)
	hh.add_child(hb)
	var jh := HBoxContainer.new()
	v.add_child(jh)
	ip_edit = _inline(jh, "Join address", cfg.get_value("net", "ip", "127.0.0.1"), 260)
	port_edit = _inline(jh, "port", str(cfg.get_value("net", "port", Net.DEFAULT_PORT)), 100)
	var jb := Button.new()
	jb.text = "  Join game  "
	jb.pressed.connect(_on_join)
	jh.add_child(jb)
	addr_label = Label.new()
	addr_label.add_theme_color_override("font_color", Color(0.7, 0.75, 0.8))
	v.add_child(addr_label)
	status = Label.new()
	status.add_theme_color_override("font_color", Color("#FFD36B"))
	v.add_child(status)
	players_label = Label.new()
	players_label.add_theme_font_size_override("font_size", 22)
	v.add_child(players_label)
	var bh := HBoxContainer.new()
	v.add_child(bh)
	start_btn = Button.new()
	start_btn.text = "  Start round  "
	start_btn.disabled = true
	start_btn.pressed.connect(_on_start)
	bh.add_child(start_btn)
	var lb := Button.new()
	lb.text = "  Leave  "
	lb.pressed.connect(func() -> void:
		Net.leave()
		_to_lobby(""))
	bh.add_child(lb)
	var help := Label.new()
	help.text = "Voice: everyone joins one Discord call. The monster mutes their mic.\n" \
			+ "Controls: WASD move, mouse look, LMB shoot/catch, RMB flashlight/morph, E use/eat,\n" \
			+ "G hand over, Q gadget, F kill (impostor), Esc free the mouse, F1 tuning (host)." \
			+ ("\nDEBUG: F5 force catch, F6 skip recharge, F7 lights on" if debug else "")
	help.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	v.add_child(help)


func _field(parent: Control, label: String, value: String) -> LineEdit:
	var h := HBoxContainer.new()
	parent.add_child(h)
	return _inline(h, label, value, 260)


func _inline(h: HBoxContainer, label: String, value: String, width: int) -> LineEdit:
	var l := Label.new()
	l.text = label
	h.add_child(l)
	var e := LineEdit.new()
	e.text = value
	e.custom_minimum_size.x = width
	h.add_child(e)
	return e


func _save_settings() -> void:
	if debug:
		return  # the 3 debug windows would overwrite each other
	var cfg := ConfigFile.new()
	cfg.set_value("net", "name", name_edit.text)
	cfg.set_value("net", "ip", ip_edit.text.strip_edges())
	cfg.set_value("net", "port", int(port_edit.text))
	cfg.set_value("net", "host_port", int(host_port_edit.text))
	cfg.save(SETTINGS)


func _on_host() -> void:
	Net.my_name = name_edit.text.strip_edges()
	var port := int(host_port_edit.text) if host_port_edit.text.is_valid_int() else Net.DEFAULT_PORT
	var err := Net.host(port)
	if err != OK:
		status.text = "Could not host on UDP port %d (error %d). Is another copy already hosting?" % [port, err]
		return
	_save_settings()
	status.text = "Hosting on UDP port %d. Friends join with one of the addresses below." % port
	var addrs: Array = []
	for a in IP.get_local_addresses():
		if a.begins_with("100.") or a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			addrs.append(a + (" (Tailscale)" if a.begins_with("100.") else ""))
	addr_label.text = "Your addresses: " + ", ".join(addrs) + "   (internet: see README)"


func _on_join() -> void:
	Net.my_name = name_edit.text.strip_edges()
	var ip := ip_edit.text.strip_edges()
	var port := int(port_edit.text) if port_edit.text.is_valid_int() else Net.DEFAULT_PORT
	if ip.contains(":"):  # allow "100.1.2.3:7777"
		var parts := ip.rsplit(":", true, 1)
		ip = parts[0]
		port = int(parts[1])
	var err := Net.join(ip, port)
	if err != OK:
		status.text = "Could not start connecting (error %d)." % err
		return
	_save_settings()
	status.text = "Connecting to %s:%d ..." % [ip, port]


func _autojoin() -> void:
	var s: String = args.autojoin
	ip_edit.text = s
	_on_join()


func _refresh_players() -> void:
	var lines: Array = []
	for id in Net.all_ids():
		var p: Dictionary = Net.players[id]
		lines.append("%s%s   score %d" % [p.name, "  (host)" if id == 1 else "", p.score])
	players_label.text = "Players %d / 3\n" % Net.players.size() + "\n".join(lines)
	start_btn.disabled = not (Net.is_host() and Net.players.size() == 3)
	start_btn.visible = Net.is_host()
	if debug and Net.is_host() and Net.players.size() == 3 and lobby.visible and args.has("autohost") and game == null:
		get_tree().create_timer(0.5).timeout.connect(_on_start)


func _on_start() -> void:
	if not Net.is_host() or Net.players.size() != 3:
		return
	if server == null:
		server = Server.new()
		server.debug = debug
		add_child(server)
	server.start_round(round_index, monster_offset)


# ------------------------------------------------------------------ rounds

func _on_client_msg(msg: String, a: Array) -> void:
	if Net.handle_common_client_msg(msg, a):
		return
	match msg:
		"round_start":
			_start_game(a)
		"round_end":
			_show_result(a)
		"abort":
			_to_lobby(a[0])


func _start_game(a: Array) -> void:
	_free_game()
	lobby.visible = false
	result.visible = false
	game = Game.new()
	game.debug = debug
	add_child(game)
	move_child(tuning, -1)
	game.start(a)
	if server:
		server.game = game


func _free_game() -> void:
	if game:
		game.queue_free()
		game = null
	Sfx.world = null


func _to_lobby(reason: String) -> void:
	_free_game()
	if server:
		server.queue_free()
		server = null
	result.visible = false
	lobby.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if reason != "":
		status.text = reason
	_refresh_players()


func _on_peer_left(_id: int) -> void:
	if server:
		server.abort("A player disconnected. Back to the lobby.")
	else:
		_to_lobby("A player disconnected.")


func _build_result() -> void:
	result = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.06, 0.1, 0.92)
	sb.set_content_margin_all(40)
	result.add_theme_stylebox_override("panel", sb)
	result.set_anchors_preset(Control.PRESET_FULL_RECT)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	result.add_child(v)
	result_label = Label.new()
	result_label.add_theme_font_size_override("font_size", 26)
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(result_label)
	next_btn = Button.new()
	next_btn.text = "  Next round  "
	next_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	next_btn.pressed.connect(func() -> void:
		round_index += 1
		_on_start())
	v.add_child(next_btn)
	result.visible = false
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	layer.add_child(result)


func _show_result(a: Array) -> void:
	# [summary text, {peer: points}, outcome, {peer: total}]
	var pts: Dictionary = a[1]
	var totals: Dictionary = a[3]
	var lines: Array = [a[0], "", "Points this round:"]
	for id in Net.all_ids():
		lines.append("  %s  +%d" % [Net.players[id].name, pts.get(id, 0)])
	lines.append("")
	lines.append("Totals:")
	for id in Net.all_ids():
		lines.append("  %s  %d" % [Net.players[id].name, totals.get(id, 0)])
	result_label.text = "\n".join(lines)
	next_btn.visible = Net.is_host()
	next_btn.disabled = Net.players.size() != 3
	result.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
