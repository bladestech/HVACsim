class_name UIKit
extends RefCounted
## Shared look for all UI: dark glass panels with the Kestrel teal accent.

const ACCENT := Color(0.0, 0.62, 0.62)
const ACCENT_LIGHT := Color(0.5, 0.88, 0.85)
const BG := Color(0.06, 0.08, 0.09, 0.86)
const BG_SOLID := Color(0.07, 0.09, 0.1, 0.97)
const TEXT := Color(0.9, 0.92, 0.92)
const MUTED := Color(0.6, 0.65, 0.66)
const GOOD := Color(0.45, 0.85, 0.5)
const WARN := Color(1.0, 0.45, 0.4)

static var _theme: Theme
static var _mono: SystemFont


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 17
	var sans := SystemFont.new()
	sans.font_names = PackedStringArray(["Segoe UI", "Inter", "Helvetica", "Arial", "sans-serif"])
	t.default_font = sans
	t.set_stylebox("panel", "PanelContainer", panel_style(BG))
	t.set_stylebox("normal", "Button", _btn(Color(0.13, 0.17, 0.18)))
	t.set_stylebox("hover", "Button", _btn(Color(0.0, 0.42, 0.42)))
	t.set_stylebox("pressed", "Button", _btn(ACCENT))
	t.set_stylebox("disabled", "Button", _btn(Color(0.1, 0.11, 0.12)))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", Color(0.4, 0.42, 0.43))
	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_constant("separation", "VBoxContainer", 8)
	t.set_constant("separation", "HBoxContainer", 8)
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.15, 0.17, 0.18)
	bar_bg.set_corner_radius_all(4)
	var bar_fg := StyleBoxFlat.new()
	bar_fg.bg_color = ACCENT
	bar_fg.set_corner_radius_all(4)
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fg)
	_theme = t
	return t


static func mono() -> SystemFont:
	if _mono == null:
		_mono = SystemFont.new()
		_mono.font_names = PackedStringArray(["Cascadia Mono", "Consolas", "DejaVu Sans Mono", "monospace"])
	return _mono


static func panel_style(color: Color, radius := 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(14)
	s.border_color = Color(1, 1, 1, 0.07)
	s.set_border_width_all(1)
	return s


static func _btn(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(6)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


static func label(text: String, size := 17, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func rich(bbcode: String, size := 17) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.text = bbcode
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size)
	return r


static func button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	return b


static func stars(n: int) -> String:
	return "★".repeat(n) + "☆".repeat(5 - n)
