class_name Hud
extends CanvasLayer
## On-screen info, overlays, and the keypad / generator station screens.

signal code_entered(entry: Array)
signal gen_attempt(hit: bool)

const SYMBOLS := ["+", "#", "@", "%", "&", "$", "=", "?"]
const SURV_NAMES := {1: "ORANGE", 2: "BLUE"}

var tint: ColorRect
var black: ColorRect
var top: Label
var cross: Label
var info: Label
var big: Label
var seen: Label
var hint: Label
var victim_msg: Label
var alert: Label  # monster: catch range banner under the crosshair
var side: RichTextLabel  # monster: objects it can become
var help: PanelContainer  # controls, toggled with I
var help_text: RichTextLabel
var swirl: ColorRect  # impostor's warped view of the stations
var _big_t := 0.0

const SWIRL_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float strength = 0.0;
void fragment() {
	vec2 aspect = vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	vec2 d = (SCREEN_UV - 0.5) * aspect;
	float a = strength * 0.3 * (0.6 + 0.4 * sin(TIME * 0.8)) * smoothstep(0.7, 0.0, length(d));
	d = vec2(cos(a) * d.x - sin(a) * d.y, sin(a) * d.x + cos(a) * d.y);
	vec2 uv = d / aspect + 0.5;
	uv += strength * 0.006 * vec2(sin(uv.y * 38.0 + TIME * 3.1), cos(uv.x * 31.0 + TIME * 2.7));
	COLOR = texture(screen_tex, clamp(uv, 0.0, 1.0));
}
"""

# keypad
var keypad: PanelContainer
var kp_entry: Label
var kp_status: Label
var _kp_delay := 0.2
var _kp_pending := -1
var _kp_t := 0.0
var _kp_entered: Array = []
var _kp_wait := false

# generator
var gen: PanelContainer
var gen_bar: ColorRect
var gen_zone: ColorRect
var gen_needle: ColorRect
var gen_label: Label
var _gen_mult := 1.0
var _gen_x := 0.0
var _gen_dir := 1.0
const GEN_W := 480.0


func _ready() -> void:
	layer = 10
	tint = _rect(Color(0.15, 0.3, 1.0, 0.0))
	black = _rect(Color.BLACK)
	black.visible = false
	top = _label(26, Control.PRESET_CENTER_TOP, HORIZONTAL_ALIGNMENT_CENTER)
	top.position.y = 12
	cross = _label(28, Control.PRESET_CENTER, HORIZONTAL_ALIGNMENT_CENTER)
	cross.text = "+"
	info = _label(20, Control.PRESET_BOTTOM_LEFT, HORIZONTAL_ALIGNMENT_LEFT)
	info.grow_vertical = Control.GROW_DIRECTION_BEGIN
	info.position += Vector2(18, -18)
	big = _label(64, Control.PRESET_CENTER, HORIZONTAL_ALIGNMENT_CENTER)
	big.position.y -= 120
	seen = _label(26, Control.PRESET_TOP_RIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
	seen.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	seen.position += Vector2(-18, 12)
	seen.modulate = Color("#FF6B6B")
	hint = _label(24, Control.PRESET_CENTER_BOTTOM, HORIZONTAL_ALIGNMENT_CENTER)
	hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint.position.y -= 90
	hint.modulate = Color("#FFD36B")
	victim_msg = _label(34, Control.PRESET_CENTER, HORIZONTAL_ALIGNMENT_CENTER)
	victim_msg.text = "You've been taken. Don't react.\nHelp the monster fool your friend."
	victim_msg.modulate = Color("#C9A8FF")
	victim_msg.visible = false
	alert = _label(22, Control.PRESET_CENTER, HORIZONTAL_ALIGNMENT_CENTER)
	alert.position.y += 60
	side = RichTextLabel.new()
	side.bbcode_enabled = true
	side.fit_content = true
	side.scroll_active = false
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side.custom_minimum_size = Vector2(260, 0)
	side.add_theme_font_size_override("normal_font_size", 20)
	side.add_theme_font_size_override("bold_font_size", 20)
	side.add_theme_color_override("font_outline_color", Color.BLACK)
	side.add_theme_constant_override("outline_size", 6)
	add_child(side)
	side.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT, Control.PRESET_MODE_MINSIZE)
	side.grow_vertical = Control.GROW_DIRECTION_BOTH
	side.position.x += 18
	_build_keypad()
	_build_gen()
	swirl = _rect(Color.WHITE)
	var sm := ShaderMaterial.new()
	sm.shader = Shader.new()
	sm.shader.code = SWIRL_SHADER
	swirl.material = sm
	swirl.visible = false
	var keys := _label(18, Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_LEFT)
	keys.position += Vector2(18, 14)
	keys.text = "I  controls"
	keys.modulate = Color(1, 1, 1, 0.6)
	_build_help()


func _rect(c: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	return r


func _label(size: int, preset: int, align: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	l.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE)
	if preset == Control.PRESET_CENTER or preset == Control.PRESET_CENTER_TOP or preset == Control.PRESET_CENTER_BOTTOM:
		l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	if preset == Control.PRESET_CENTER:
		l.grow_vertical = Control.GROW_DIRECTION_BOTH
	return l


func set_swirl(strength: float) -> void:
	swirl.visible = strength > 0.001
	(swirl.material as ShaderMaterial).set_shader_parameter("strength", strength)


func _build_help() -> void:
	help = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.09, 0.9)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(22)
	help.add_theme_stylebox_override("panel", sb)
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(help)
	help_text = RichTextLabel.new()
	help_text.bbcode_enabled = true
	help_text.fit_content = true
	help_text.scroll_active = false
	help_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	help_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	help_text.add_theme_font_size_override("normal_font_size", 19)
	help_text.add_theme_font_size_override("bold_font_size", 24)
	help.add_child(help_text)
	help.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	help.grow_horizontal = Control.GROW_DIRECTION_BOTH
	help.grow_vertical = Control.GROW_DIRECTION_BOTH
	help.visible = false


func show_big(text: String, secs: float) -> void:
	big.text = text
	_big_t = secs


func _process(dt: float) -> void:
	if _big_t > 0.0:
		_big_t -= dt
		if _big_t <= 0.0:
			big.text = ""
	_process_keypad(dt)
	_process_gen(dt)


static func bar(frac: float, width := 10) -> String:
	var n := clampi(roundi(frac * width), 0, width)
	return "[" + "|".repeat(n) + " ".repeat(width - n) + "]"


static func clock(t: float) -> String:
	var s := maxi(0, ceili(t))
	return "%d:%02d" % [s / 60, s % 60]


# ------------------------------------------------------------------ keypad

func _panel(title: String) -> Array:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.12, 0.93)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(18)
	p.add_theme_stylebox_override("panel", sb)
	add_child(p)
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	var t := Label.new()
	t.text = title
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 22)
	v.add_child(t)
	p.visible = false
	return [p, v]


func _build_keypad() -> void:
	var pv := _panel("KEYPAD  (WASD / E / Esc to leave)")
	keypad = pv[0]
	var v: VBoxContainer = pv[1]
	kp_entry = Label.new()
	kp_entry.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kp_entry.add_theme_font_size_override("font_size", 44)
	v.add_child(kp_entry)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	for k in SYMBOLS.size():
		var b := Button.new()
		b.text = "%s\n%d" % [SYMBOLS[k], k + 1]
		b.custom_minimum_size = Vector2(72, 64)
		b.add_theme_font_size_override("font_size", 24)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(press_key.bind(k))
		grid.add_child(b)
	kp_status = Label.new()
	kp_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kp_status.add_theme_font_size_override("font_size", 22)
	v.add_child(kp_status)
	# at the bottom, so the code screen above stays in view
	keypad.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	keypad.grow_vertical = Control.GROW_DIRECTION_BEGIN
	keypad.position.y -= 16


func open_keypad(delay: float) -> void:
	_kp_delay = delay
	_kp_entered = []
	_kp_pending = -1
	_kp_wait = false
	kp_status.text = "Enter the code shown on the screen (keys 1-8 or click)"
	_kp_refresh()
	keypad.visible = true


func close_panels() -> void:
	keypad.visible = false
	gen.visible = false


func press_key(k: int) -> void:
	if not keypad.visible or _kp_pending >= 0 or _kp_wait:
		return
	_kp_pending = k
	_kp_t = _kp_delay
	kp_status.text = "..."


func _process_keypad(dt: float) -> void:
	if not keypad.visible or _kp_pending < 0:
		return
	_kp_t -= dt
	if _kp_t > 0.0:
		return
	_kp_entered.append(_kp_pending)
	_kp_pending = -1
	Sfx.play_ui("key", -8.0)
	kp_status.text = ""
	_kp_refresh()
	if _kp_entered.size() >= Config.i("code_length"):
		_kp_wait = true
		code_entered.emit(_kp_entered.duplicate())


func keypad_result(ok: bool) -> void:
	_kp_wait = false
	if ok:
		kp_status.text = "ACCEPTED"
	else:
		kp_status.text = "WRONG - cleared"
		_kp_entered = []
		_kp_refresh()


func _kp_refresh() -> void:
	var parts: Array = []
	for j in Config.i("code_length"):
		parts.append(SYMBOLS[_kp_entered[j]] if j < _kp_entered.size() else "_")
	kp_entry.text = " ".join(parts)


# ------------------------------------------------------------------ generator

func _build_gen() -> void:
	var pv := _panel("GENERATOR  (Click / Space in the green.  WASD / E / Esc to leave)")
	gen = pv[0]
	var v: VBoxContainer = pv[1]
	gen_label = Label.new()
	gen_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gen_label.add_theme_font_size_override("font_size", 30)
	v.add_child(gen_label)
	gen_bar = ColorRect.new()
	gen_bar.color = Color("#2A2E38")
	gen_bar.custom_minimum_size = Vector2(GEN_W, 44)
	gen_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(gen_bar)
	gen_zone = ColorRect.new()
	gen_zone.color = Color("#3FBF5A")
	gen_zone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gen_bar.add_child(gen_zone)
	gen_needle = ColorRect.new()
	gen_needle.color = Color.WHITE
	gen_needle.size = Vector2(6, 56)
	gen_needle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gen_bar.add_child(gen_needle)
	gen.mouse_filter = Control.MOUSE_FILTER_IGNORE


func open_gen(mult: float) -> void:
	_gen_mult = mult
	_gen_x = 0.0
	_gen_dir = 1.0
	_new_zone()
	gen.visible = true


func _new_zone() -> void:
	var w := Config.f("gen_zone_width") * GEN_W
	gen_zone.size = Vector2(w, 44)
	gen_zone.position = Vector2(randf_range(0.15 * GEN_W, GEN_W - w), 0)


func set_gen_progress(hits: int) -> void:
	gen_label.text = "Hits %d / %d" % [hits, Config.i("gen_hits")]


func gen_try() -> void:
	if not gen.visible:
		return
	var hit := _gen_x >= gen_zone.position.x - 3.0 and _gen_x <= gen_zone.position.x + gen_zone.size.x + 3.0
	Sfx.play_ui("key" if hit else "click", -6.0)
	gen_attempt.emit(hit)
	_new_zone()


func _process_gen(dt: float) -> void:
	if not gen.visible:
		return
	_gen_x += _gen_dir * GEN_W * Config.f("gen_needle_speed") * _gen_mult * dt
	if _gen_x >= GEN_W:
		_gen_x = GEN_W
		_gen_dir = -1.0
	elif _gen_x <= 0.0:
		_gen_x = 0.0
		_gen_dir = 1.0
	gen_needle.position = Vector2(_gen_x - 3.0, -6)
