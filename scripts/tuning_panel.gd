class_name TuningPanel
extends CanvasLayer
## Host-only F1 panel. Built entirely from Config.DEFS: one row per value.
## It only shows tuning values, never round state, so it reveals no secrets.

var panel: PanelContainer
var rows := {}  # key -> {"range": Range or null, "check": CheckBox or null}
var preset_list: OptionButton
var preset_name: LineEdit
var status: Label
var _syncing := false


func _ready() -> void:
	layer = 50
	panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.07, 0.1, 0.96)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -640
	add_child(panel)
	var outer := VBoxContainer.new()
	panel.add_child(outer)
	var title := Label.new()
	title.text = "TUNING (F1 to close)  -  changes sync to all players"
	title.add_theme_font_size_override("font_size", 20)
	outer.add_child(title)
	# presets
	var ph := HBoxContainer.new()
	outer.add_child(ph)
	preset_list = OptionButton.new()
	preset_list.custom_minimum_size.x = 160
	ph.add_child(preset_list)
	var load_b := Button.new()
	load_b.text = "Load"
	load_b.pressed.connect(_on_load)
	ph.add_child(load_b)
	preset_name = LineEdit.new()
	preset_name.placeholder_text = "preset name"
	preset_name.custom_minimum_size.x = 160
	ph.add_child(preset_name)
	var save_b := Button.new()
	save_b.text = "Save"
	save_b.pressed.connect(_on_save)
	ph.add_child(save_b)
	status = Label.new()
	status.add_theme_font_size_override("font_size", 14)
	outer.add_child(status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var group := ""
	for d in Config.DEFS:
		if d[5] != group:
			group = d[5]
			var g := Label.new()
			g.text = "— " + group + " —"
			g.add_theme_font_size_override("font_size", 18)
			g.add_theme_color_override("font_color", Color("#FFB36B"))
			list.add_child(g)
		list.add_child(_row(d))
	Config.changed.connect(_on_config_changed)
	panel.visible = false
	_refresh_presets()


func _row(d: Array) -> Control:
	var key: String = d[0]
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	var h := HBoxContainer.new()
	v.add_child(h)
	var name_l := Label.new()
	name_l.text = key + ("  (next round)" if not d[7] else "")
	name_l.custom_minimum_size.x = 230
	name_l.add_theme_font_size_override("font_size", 14)
	h.add_child(name_l)
	var entry := {"range": null, "check": null}
	if typeof(d[1]) == TYPE_BOOL:
		var c := CheckBox.new()
		c.button_pressed = Config.values[key]
		c.toggled.connect(func(on: bool) -> void:
			if not _syncing:
				Config.set_value(key, on))
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(c)
		entry.check = c
	else:
		var s := HSlider.new()
		s.min_value = d[2]
		s.max_value = d[3]
		s.step = d[4]
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(s)
		var n := SpinBox.new()
		n.min_value = d[2]
		n.max_value = d[3]
		n.step = d[4]
		n.custom_minimum_size.x = 110
		h.add_child(n)
		n.share(s)
		s.value = Config.values[key]
		s.value_changed.connect(func(val: float) -> void:
			if not _syncing:
				Config.set_value(key, val))
		entry.range = s
	var r := Button.new()
	r.text = "reset"
	r.pressed.connect(func() -> void: Config.set_value(key, Config.default_of(key)))
	h.add_child(r)
	var desc := Label.new()
	desc.text = "    " + d[6] + "   (default %s)" % str(d[1])
	desc.add_theme_font_size_override("font_size", 12)
	desc.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	v.add_child(desc)
	rows[key] = entry
	return v


func _on_config_changed(key: String) -> void:
	if not rows.has(key):
		return
	_syncing = true
	var e: Dictionary = rows[key]
	if e.check:
		e.check.button_pressed = Config.values[key]
	else:
		e.range.value = Config.values[key]
	_syncing = false


func _refresh_presets() -> void:
	preset_list.clear()
	preset_list.add_item("Default")
	for p in Config.list_presets():
		preset_list.add_item(p)


func _on_load() -> void:
	var n := preset_list.get_item_text(preset_list.selected)
	status.text = ("Loaded " + n) if Config.load_preset(n) else ("Could not load " + n)


func _on_save() -> void:
	var n := preset_name.text.strip_edges()
	if Config.save_preset(n):
		status.text = "Saved %s in %s" % [n, Config.presets_dir()]
		_refresh_presets()
	else:
		status.text = "Pick a name (not 'Default')."


func toggle() -> void:
	panel.visible = not panel.visible
	if panel.visible:
		_refresh_presets()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func is_open() -> bool:
	return panel.visible
