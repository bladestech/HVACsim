class_name UIKit
extends RefCounted
## Shared look for all UI: a field-service technician's kit. Warm off-white on near-black,
## one safety-amber accent, hairline borders, flat fills, 4 px corners, a condensed industrial face.
## Every builder for panels, buttons, tabs, chips and labels lives here so screens match.

# Palette. Status colors (GOOD, WARN, DANGER) only mark state; amber marks what you can act on.
const BG := Color(15.0 / 255, 17.0 / 255, 19.0 / 255)            ## screen background
const SURFACE := Color(22.0 / 255, 24.0 / 255, 27.0 / 255)       ## cards, sidebars, panels
const RAISED := Color(30.0 / 255, 33.0 / 255, 37.0 / 255)        ## inputs, device strips, tiles
const LINE := Color(42.0 / 255, 46.0 / 255, 51.0 / 255)          ## hairline borders
const LINE_HOT := Color(65.0 / 255, 71.0 / 255, 79.0 / 255)      ## hovered borders
const TEXT := Color(236.0 / 255, 231.0 / 255, 223.0 / 255)       ## warm off-white
const MUTED := Color(154.0 / 255, 150.0 / 255, 143.0 / 255)      ## secondary text
const AMBER := Color(242.0 / 255, 169.0 / 255, 0.0)              ## safety amber: the one accent
const AMBER_HOT := Color(1.0, 184.0 / 255, 31.0 / 255)
const AMBER_PRESS := Color(216.0 / 255, 149.0 / 255, 0.0)
const GOOD := Color(93.0 / 255, 187.0 / 255, 99.0 / 255)         ## ok green
const WARN := Color(232.0 / 255, 163.0 / 255, 61.0 / 255)        ## warning amber-orange
const DANGER := Color(229.0 / 255, 72.0 / 255, 77.0 / 255)       ## danger red

# Kept for existing callers: the accent is amber now.
const ACCENT := AMBER
const ACCENT_LIGHT := AMBER
const BG_SOLID := SURFACE

# Type scale.
const FS_XS := 12
const FS_S := 14
const FS_M := 16
const FS_L := 20
const FS_XL := 28
const RADIUS := 4

static var _theme: Theme
static var _sans: SystemFont
static var _display: SystemFont
static var _figures: FontVariation
static var _mono: SystemFont


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = sans()
	t.default_font_size = FS_M
	t.set_stylebox("panel", "PanelContainer", panel_style(SURFACE))
	t.set_stylebox("normal", "Button", _btn(SURFACE, LINE))
	t.set_stylebox("hover", "Button", _btn(RAISED, LINE_HOT))
	t.set_stylebox("pressed", "Button", _btn(RAISED, AMBER))
	t.set_stylebox("disabled", "Button", _btn(Color(0, 0, 0, 0), Color(0, 0, 0, 0)))
	t.set_stylebox("focus", "Button", _ring(AMBER))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", TEXT)
	t.set_color("font_pressed_color", "Button", TEXT)
	t.set_color("font_focus_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", MUTED)
	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_constant("separation", "VBoxContainer", 8)
	t.set_constant("separation", "HBoxContainer", 8)
	t.set_constant("separation", "HSeparator", 12)
	var line := StyleBoxLine.new()
	line.color = LINE
	line.thickness = 1
	t.set_stylebox("separator", "HSeparator", line)
	var bar_bg := _flat(RAISED, 0, 2)
	var bar_fg := _flat(AMBER, 0, 2)
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fg)
	t.set_stylebox("normal", "LineEdit", _field(RAISED, LINE))
	t.set_stylebox("focus", "LineEdit", _field(RAISED, AMBER))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", MUTED)
	t.set_color("caret_color", "LineEdit", AMBER)
	t.set_color("selection_color", "LineEdit", Color(AMBER, 0.35))
	t.set_stylebox("panel", "PopupPanel", modal_style())
	_theme = t
	return t


# ------------------------------------------------------------------ fonts

## Condensed industrial face for body text (Bahnschrift on Windows).
static func sans() -> SystemFont:
	if _sans == null:
		_sans = SystemFont.new()
		_sans.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "DejaVu Sans"])
	return _sans


## Same face at semibold, for headings and card titles.
static func display() -> SystemFont:
	if _display == null:
		_display = SystemFont.new()
		_display.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "DejaVu Sans"])
		_display.font_weight = 600
	return _display


## Semibold with tabular figures, so money columns line up.
static func figures() -> FontVariation:
	if _figures == null:
		_figures = FontVariation.new()
		_figures.base_font = display()
		_figures.opentype_features = {"tnum": 1}
	return _figures


## Monospace for meter readouts.
static func mono() -> SystemFont:
	if _mono == null:
		_mono = SystemFont.new()
		_mono.font_names = PackedStringArray(["Cascadia Mono", "Consolas", "DejaVu Sans Mono", "monospace"])
	return _mono


# ------------------------------------------------------------------ styleboxes

## Panel / card surface: flat fill, hairline border, 16 px padding.
static func panel_style(color: Color, radius := RADIUS) -> StyleBoxFlat:
	var s := _flat(color, 1, radius, LINE)
	s.set_content_margin_all(16)
	return s


## Raised device surface (tablet, notebook strips): a step lighter than panels.
static func device_style(radius := RADIUS) -> StyleBoxFlat:
	var s := _flat(RAISED, 1, radius, LINE)
	s.set_content_margin_all(16)
	return s


## Modal popups get the only shadow in the kit.
static func modal_style(radius := RADIUS) -> StyleBoxFlat:
	var s := panel_style(SURFACE, radius)
	s.shadow_color = Color(0, 0, 0, 0.55)
	s.shadow_size = 14
	s.shadow_offset = Vector2(0, 6)
	return s


## Panel with a colored left edge (radio, notices).
static func edge_style(edge: Color, fill := SURFACE) -> StyleBoxFlat:
	# StyleBoxFlat has one border color, so only the left edge is drawn (no hairlines).
	var s := panel_style(fill)
	s.set_border_width_all(0)
	s.border_width_left = 3
	s.border_color = edge
	return s


static func _flat(fill: Color, border_w: int, radius: int, border := LINE) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.set_corner_radius_all(radius)
	s.set_border_width_all(border_w)
	s.border_color = border
	return s


static func _btn(fill: Color, border: Color) -> StyleBoxFlat:
	var s := _flat(fill, 1, RADIUS, border)
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 9
	s.content_margin_bottom = 9
	return s


static func _ring(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.set_border_width_all(1)
	s.border_color = color
	s.set_corner_radius_all(RADIUS)
	return s


static func _field(fill: Color, border: Color) -> StyleBoxFlat:
	var s := _flat(fill, 1, RADIUS, border)
	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


static func _clear() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0, 0, 0, 0)
	s.content_margin_left = 4
	s.content_margin_right = 4
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s


# ------------------------------------------------------------------ text

## Body label. Same signature as before.
static func label(text: String, size := FS_M, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## Card title and section heading in the semibold face.
static func heading(text: String, size := FS_L, color := TEXT) -> Label:
	var l := label(text, size, color)
	l.add_theme_font_override("font", display())
	return l


## Small uppercase section label (eyebrow). Muted by default.
static func section(text: String, color := MUTED) -> Label:
	var l := label(text.to_upper(), FS_XS, color)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	return l


## A number (money, XP, time) in semibold with tabular figures.
static func figure(text: String, size := FS_L, color := TEXT) -> Label:
	var l := label(text, size, color)
	l.add_theme_font_override("font", figures())
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	return l


## Small status line that says why something is unavailable ("Needs EPA card").
static func reason(text: String, color := MUTED) -> Label:
	return label(text, FS_S, color)


static func rich(bbcode: String, size := FS_M) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.text = bbcode
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size)
	return r


## Label-and-figure pair for stat rows: SECTION over a big number.
static func stat(caption: String, value: String, color := TEXT) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.add_child(section(caption))
	v.add_child(figure(value, FS_XL, color))
	return v


# ------------------------------------------------------------------ buttons

## Secondary button: hairline outline on surface. Same signature as before.
static func button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	return b


## Primary action: amber fill with dark text. One per screen, ideally.
static func primary(text: String, cb: Callable) -> Button:
	var b := button(text, cb)
	b.add_theme_stylebox_override("normal", _btn(AMBER, AMBER))
	b.add_theme_stylebox_override("hover", _btn(AMBER_HOT, AMBER_HOT))
	b.add_theme_stylebox_override("pressed", _btn(AMBER_PRESS, AMBER_PRESS))
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, BG)
	return b


## Text-only button, no box. For tertiary and destructive actions.
static func ghost(text: String, cb: Callable, color := MUTED) -> Button:
	var b := button(text, cb)
	for k in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(k, _clear() if k != "focus" else _ring(AMBER))
	b.add_theme_color_override("font_color", color)
	b.add_theme_color_override("font_hover_color", TEXT)
	b.add_theme_color_override("font_pressed_color", TEXT)
	return b


## Destructive text action: red text, no box.
static func danger(text: String, cb: Callable) -> Button:
	return ghost(text, cb, DANGER)


## Choice button (answers, diagnosis options, segmented controls). Selected = amber outline.
static func choice(text: String, cb: Callable, selected := false, align := HORIZONTAL_ALIGNMENT_LEFT) -> Button:
	var b := button(text, cb)
	b.alignment = align
	if selected:
		var s := _btn(RAISED, AMBER)
		s.set_border_width_all(2)
		b.add_theme_stylebox_override("normal", s)
		b.add_theme_stylebox_override("hover", s)
		b.add_theme_stylebox_override("pressed", s)
		b.add_theme_stylebox_override("disabled", s)
		b.add_theme_color_override("font_disabled_color", TEXT)
	return b


## Text tabs with a 2 px amber underline on the active one. on_pick receives the tab id.
static func tab_bar(items: Array, active: String, on_pick: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	for it in items:
		var id: String = it[0]
		var on := id == active
		var b := Button.new()
		b.text = it[1]
		b.add_theme_font_size_override("font_size", FS_L)
		var under := _clear()
		under.border_color = AMBER
		under.border_width_bottom = 2 if on else 0
		for k in ["normal", "hover", "pressed", "focus", "disabled"]:
			b.add_theme_stylebox_override(k, under if k != "focus" else _ring(AMBER))
		b.add_theme_color_override("font_color", TEXT if on else MUTED)
		b.add_theme_color_override("font_hover_color", TEXT)
		b.add_theme_color_override("font_pressed_color", TEXT)
		b.pressed.connect(on_pick.bind(id))
		row.add_child(b)
	return row


# ------------------------------------------------------------------ chips, badges, bars

## Small outlined tag, e.g. SPLIT AC, HEAT PUMP.
static func chip(text: String, color := MUTED) -> PanelContainer:
	var p := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0, 0, 0, 0)
	s.set_corner_radius_all(RADIUS)
	s.set_border_width_all(1)
	s.border_color = color
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", s)
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var l := label(text.to_upper(), FS_XS, color)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	p.add_child(l)
	return p


## Keyboard key cap, e.g. the "1" on a hotbar slot.
static func key_badge(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	var s := _flat(RAISED, 1, 3, LINE)
	s.content_margin_left = 6
	s.content_margin_right = 6
	s.content_margin_top = 1
	s.content_margin_bottom = 1
	p.add_theme_stylebox_override("panel", s)
	var l := label(text, FS_XS, TEXT)
	l.add_theme_font_override("font", mono())
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	p.add_child(l)
	return p


## Thin progress bar (6 px by default), amber fill.
static func bar(value: float, max_value: float, height := 6) -> ProgressBar:
	var b := ProgressBar.new()
	b.max_value = max_value
	b.value = value
	b.show_percentage = false
	b.custom_minimum_size = Vector2(0, height)
	b.add_theme_stylebox_override("background", _flat(RAISED, 0, 2))
	b.add_theme_stylebox_override("fill", _flat(AMBER, 0, 2))
	return b


## Square tile for an item picture. Falls back to the item's initial when there's no model.
static func icon_slot(tex: Texture2D, size := 56, fallback := "") -> PanelContainer:
	var p := PanelContainer.new()
	var s := _flat(RAISED, 1, RADIUS, LINE)
	s.set_content_margin_all(4)
	p.add_theme_stylebox_override("panel", s)
	p.custom_minimum_size = Vector2(size, size)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if tex:
		var r := TextureRect.new()
		r.texture = tex
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(r)
	else:
		var l := label(fallback.left(1).to_upper(), FS_L, MUTED)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(l)
	return p


static func card(fill := SURFACE, margin := 16) -> PanelContainer:
	var p := PanelContainer.new()
	var s := panel_style(fill)
	s.set_content_margin_all(margin)
	p.add_theme_stylebox_override("panel", s)
	return p


static func hairline() -> HSeparator:
	return HSeparator.new()


## Callout with a colored left edge. Use for warnings and confirmations, never big red text.
static func notice(text: String, color := WARN) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", edge_style(color))
	p.add_child(label(text, FS_M, TEXT))
	return p


# ------------------------------------------------------------------ values

static func stars(n: int) -> String:
	return "★".repeat(n) + "☆".repeat(5 - n)


## "$1,234"
static func money(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-$" if v < 0 else "$") + s + out
