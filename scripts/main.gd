extends Node
## Entry point: lobby, result screen, tuning panel, round lifecycle.
## Command-line (after "--"): --debug --autohost --autojoin=IP:PORT --name=X --win=N
##   --port=N --room=X (own private list of games) --autofind=any|lan|direct|relay (join the first game found)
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
var leave_btn: Button
var addr_label: Label
var browse: Control
var games_box: VBoxContainer
var net_label: Label
var busy := false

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
	# Debug windows stay private: only with --room do they look for games or announce one.
	if not debug or args.has("room"):
		Net.start_finder(args.get("room", "main"), args.get("autofind", "any") in ["any", "lan"],
				args.get("autofind", "any") != "lan")
	_build_lobby()
	_build_result()
	tuning = TuningPanel.new()
	add_child(tuning)
	Net.client_msg.connect(_on_client_msg)
	Net.players_changed.connect(_refresh_players)
	Net.progress.connect(func(t: String) -> void: status.text = t)
	Net.join_failed.connect(func(r: String) -> void:
		busy = false
		_to_lobby(r)
		if args.has("autojoin"):
			get_tree().create_timer(1.0).timeout.connect(_autojoin))
	Net.joined.connect(func() -> void:
		busy = false
		status.text = "Connected (%s). Waiting for the host to start." % Net.route
		if debug:
			print("JOINED via ", Net.route)
		_refresh_players())
	if Net.finder:
		Net.finder.changed.connect(_refresh_games)
	Net.peer_left.connect(_on_peer_left)
	Net.server_gone.connect(func() -> void: _to_lobby("The host left."))
	if args.has("name"):
		name_edit.text = args.name
	if args.has("autohost"):
		_on_host()
	elif args.has("autojoin"):
		_autojoin()
	elif args.has("autofind"):
		Net.finder.changed.connect(func() -> void:
			if not Net.active and not busy and not Net.finder.games.is_empty():
				_join_game(Net.finder.games.keys()[0]))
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
		"use": KEY_E, "give": KEY_G, "gadget": KEY_Q, "kill": KEY_F, "tune": KEY_F1, "controls": KEY_I,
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
	name_edit = _field(v, "Your name", cfg.get_value("net", "name", "Player %d" % randi_range(10, 99)))
	browse = VBoxContainer.new()
	browse.add_theme_constant_override("separation", 10)
	v.add_child(browse)
	var hb := Button.new()
	hb.text = "   Host a game   "
	hb.add_theme_font_size_override("font_size", 24)
	hb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hb.pressed.connect(_on_host)
	browse.add_child(hb)
	var gl := Label.new()
	gl.text = "Open games"
	gl.add_theme_font_size_override("font_size", 24)
	browse.add_child(gl)
	games_box = VBoxContainer.new()
	browse.add_child(games_box)
	net_label = Label.new()
	net_label.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	browse.add_child(net_label)
	var adv := CheckButton.new()
	adv.text = "Join by address"
	adv.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	browse.add_child(adv)
	var jh := HBoxContainer.new()
	jh.visible = false
	adv.toggled.connect(func(on: bool) -> void: jh.visible = on)
	browse.add_child(jh)
	ip_edit = _inline(jh, "Address", cfg.get_value("net", "ip", "127.0.0.1"), 220)
	port_edit = _inline(jh, "port", str(cfg.get_value("net", "port", Net.DEFAULT_PORT)), 80)
	var jb := Button.new()
	jb.text = "  Join  "
	jb.pressed.connect(_on_join)
	jh.add_child(jb)
	host_port_edit = _inline(jh, "      My port when I host", str(cfg.get_value("net", "host_port", Net.DEFAULT_PORT)), 80)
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
	leave_btn = Button.new()
	leave_btn.text = "  Leave  "
	leave_btn.pressed.connect(func() -> void:
		Net.leave()
		busy = false
		status.text = ""
		_to_lobby(""))
	bh.add_child(leave_btn)
	var help := Label.new()
	help.text = "Voice: everyone joins one Discord call. The monster mutes their mic.\n" \
			+ "Controls: WASD move, mouse look, LMB shoot/catch, RMB flashlight/morph, E use/eat,\n" \
			+ "G hand over, Q gadget, F kill (impostor), Esc free the mouse, F1 tuning (host)." \
			+ ("\nDEBUG: F5 force catch, F6 skip recharge, F7 lights on" if debug else "")
	help.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	v.add_child(help)
	var tick := Timer.new()
	tick.wait_time = 1.0
	tick.autostart = true
	tick.timeout.connect(_refresh_net_label)
	add_child(tick)
	_refresh_games()
	_refresh_players()


func _refresh_net_label() -> void:
	if Net.finder == null:
		net_label.text = "Debug mode: open games are not shown."
	elif Net.finder.online():
		net_label.text = "Looking for games on your network and on the internet."
	else:
		net_label.text = "Connecting to the internet... games on your own network still show up."


func _refresh_games() -> void:
	_refresh_net_label()
	for c in games_box.get_children():
		c.queue_free()
	var games: Dictionary = Net.finder.games if Net.finder else {}
	if games.is_empty():
		var l := Label.new()
		l.text = "  None right now. Host one, your friends will see it here."
		games_box.add_child(l)
	for id in games:
		var g: Dictionary = games[id]
		var row := HBoxContainer.new()
		games_box.add_child(row)
		var b := Button.new()
		b.text = "  Join  "
		b.pressed.connect(_join_game.bind(id))
		row.add_child(b)
		var l := Label.new()
		l.text = "  %s's game    %d / %d players    %s" % [g.name, g.count, g.max,
				"internet" if g.lan.is_empty() else "same network"]
		if g.v != Net.PROTOCOL:
			b.disabled = true
			l.text += "    (different version: both of you get the newest one)"
		elif g.count >= g.max:
			b.disabled = true
			l.text += "    (full)"
		row.add_child(l)


func _join_game(id: String) -> void:
	busy = true
	Net.my_name = _my_name()
	_save_settings()
	_refresh_players()
	var only: String = args.get("autofind", "any")
	Net.join_lobby(id, "" if only == "any" else only)


func _my_name() -> String:
	var n := name_edit.text.strip_edges()
	return n if n != "" else "Player"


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
	cfg.set_value("net", "name", _my_name())
	cfg.set_value("net", "ip", ip_edit.text.strip_edges())
	cfg.set_value("net", "port", int(port_edit.text))
	cfg.set_value("net", "host_port", int(host_port_edit.text))
	cfg.save(SETTINGS)


func _on_host() -> void:
	Net.my_name = _my_name()
	var port := int(host_port_edit.text) if host_port_edit.text.is_valid_int() else Net.DEFAULT_PORT
	port = int(args.get("port", port))
	busy = true
	status.text = "Opening your game..."
	_refresh_players()
	var err: Error = await Net.host(port)
	if err == ERR_SKIP:
		return  # left before it was ready
	busy = false
	_refresh_players()
	if err != OK:
		status.text = "Could not host on UDP port %d (error %d). Is another copy already hosting?" % [port, err]
		return
	_save_settings()
	status.text = "Your game is open. Friends see it in their list and click Join."
	var addrs: Array = []
	for a in IP.get_local_addresses():
		if a.begins_with("100.") or a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			addrs.append(a + (" (Tailscale)" if a.begins_with("100.") else ""))
	addr_label.text = "(Join by address: %s)" % ", ".join(addrs)


func _on_join() -> void:
	Net.my_name = _my_name()
	var ip := ip_edit.text.strip_edges()
	var port := int(port_edit.text) if port_edit.text.is_valid_int() else Net.DEFAULT_PORT
	if ip.contains(":"):  # allow "100.1.2.3:7777"
		var parts := ip.rsplit(":", true, 1)
		ip = parts[0]
		port = int(parts[1])
	_save_settings()
	busy = true
	status.text = "Connecting to %s:%d ..." % [ip, port]
	_refresh_players()
	Net.join(ip, port)


func _autojoin() -> void:
	var s: String = args.autojoin
	ip_edit.text = s
	_on_join()


func _refresh_players() -> void:
	var lines: Array = []
	for id in Net.all_ids():
		var p: Dictionary = Net.players[id]
		lines.append("%s%s   score %d" % [p.name, "  (host)" if id == 1 else "", p.score])
	var idle := not Net.active and not busy
	browse.visible = idle
	leave_btn.visible = not idle
	players_label.visible = not idle
	addr_label.visible = Net.is_host()
	name_edit.editable = idle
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
