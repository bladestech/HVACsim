extends CanvasLayer
## In-job HUD and overlays. Everything is built in code from UIKit pieces.

const DISPATCH_SCENE := "res://scenes/ui/dispatch.tscn"
const SLOT := 72          ## Hotbar slot size in px.
const HOTBAR_BOTTOM := 16 ## Gap between the hotbar and the bottom edge.
const HOTBAR_HEIGHT := 128 ## Room for slot plus caption above the bottom edge.
const RADIO_WIDTH := 380

var player: Node
var runner: JobRunner
var sys: HvacSystem

var _root: Control
var _prompt: RichTextLabel
var _readout: RichTextLabel
var _readout_panel: PanelContainer
var _meter_title: Label
var _meter_mode_row: HBoxContainer
var _meter_mode: Label
var _meter_subtitle: Label
var _toolbar: HBoxContainer
var _icons: ItemIcons
var _mentor_panel: PanelContainer
var _mentor_box: VBoxContainer
var _mentor_current := ""              ## The line Ray is saying now.
var _mentor_hist: Array[String] = []   ## Up to two earlier lines, shown faded.
var _mentor_queue: Array[String] = []
var _mentor_timer := 0.0
var _toast: Label
var _toast_timer := 0.0
var _flash: ColorRect
var _overlay: Control
var _overlay_kind := ""
var _live_label: Label  ## Updated every frame by some overlays (thermostat).
var _note_id := ""      ## Notebook page currently open.


func _ready() -> void:
	player = get_tree().get_first_node_in_group("player")
	runner = get_tree().get_first_node_in_group("job_runner")
	sys = SystemHost.find(self).system
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UIKit.theme()
	add_child(_root)
	_build_hud()
	Events.mentor_said.connect(_on_mentor)
	Events.toast.connect(_on_toast)
	Events.shocked.connect(func(_s: String) -> void: _flash.color.a = 0.6)
	Events.open_overlay.connect(_toggle_overlay)
	player.tool_changed.connect(func(_i: int) -> void: _refresh_toolbar())
	runner.finished.connect(func(_r: Dictionary) -> void: _open("debrief"))
	_refresh_toolbar()


# ------------------------------------------------------------------ HUD

func _build_hud() -> void:
	var cross := ColorRect.new()
	cross.color = Color(UIKit.TEXT, 0.85)
	cross.size = Vector2(4, 4)
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.position = Vector2(-2, -2)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(cross)

	_prompt = UIKit.rich("", UIKit.FS_M)
	_prompt.set_anchors_preset(Control.PRESET_CENTER)
	_prompt.position = Vector2(-300, 22)
	_prompt.size = Vector2(600, 80)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_prompt.add_theme_constant_override("outline_size", 6)
	_root.add_child(_prompt)

	# Meter card, top right. Compact: tool name, mode hint, reading. Only shown when the tool has something to read.
	_readout_panel = PanelContainer.new()
	_readout_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_readout_panel.position = Vector2(-324, 24)
	_readout_panel.custom_minimum_size = Vector2(300, 0)
	_readout_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var meter_style := UIKit.panel_style(UIKit.SURFACE)
	meter_style.set_content_margin_all(12)
	_readout_panel.add_theme_stylebox_override("panel", meter_style)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	rv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_readout_panel.add_child(rv)
	rv.add_child(UIKit.section("Meter"))
	_meter_title = UIKit.heading("", UIKit.FS_M)
	_meter_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rv.add_child(_meter_title)
	_meter_mode_row = HBoxContainer.new()
	_meter_mode_row.add_theme_constant_override("separation", 8)
	_meter_mode_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meter_mode_row.add_child(UIKit.key_badge("R"))
	_meter_mode = UIKit.label("", UIKit.FS_S, UIKit.AMBER)
	_meter_mode.autowrap_mode = TextServer.AUTOWRAP_OFF
	_meter_mode_row.add_child(_meter_mode)
	rv.add_child(_meter_mode_row)
	_meter_subtitle = UIKit.label("", UIKit.FS_XS, UIKit.MUTED)
	_meter_subtitle.autowrap_mode = TextServer.AUTOWRAP_OFF
	rv.add_child(_meter_subtitle)
	_readout = UIKit.rich("", UIKit.FS_S)
	_readout.add_theme_font_override("normal_font", UIKit.mono())
	_readout.add_theme_font_override("bold_font", UIKit.mono())
	rv.add_child(_readout)
	_root.add_child(_readout_panel)

	# Hotbar: centered at the bottom. The wrapper spans the full width so it stays centered.
	var wrap := CenterContainer.new()
	wrap.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	wrap.offset_top = -HOTBAR_HEIGHT
	wrap.offset_bottom = -HOTBAR_BOTTOM
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(wrap)
	_toolbar = HBoxContainer.new()
	_toolbar.add_theme_constant_override("separation", 8)
	_toolbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(_toolbar)
	_icons = ItemIcons.new()
	add_child(_icons)

	# Ray on the radio, bottom left, above the hotbar line.
	_mentor_panel = PanelContainer.new()
	_mentor_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_mentor_panel.custom_minimum_size = Vector2(RADIO_WIDTH, 0)
	_mentor_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mentor_panel.add_theme_stylebox_override("panel", UIKit.edge_style(UIKit.AMBER, UIKit.SURFACE))
	var mv := VBoxContainer.new()
	mv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mentor_panel.add_child(mv)
	_mentor_box = VBoxContainer.new()
	_mentor_box.add_theme_constant_override("separation", 6)
	_mentor_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mv.add_child(_mentor_box)
	_mentor_panel.visible = false
	_root.add_child(_mentor_panel)

	_toast = UIKit.label("", UIKit.FS_M)
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.position = Vector2(-350, 90)
	_toast.size = Vector2(700, 40)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_toast.add_theme_constant_override("outline_size", 6)
	_root.add_child(_toast)

	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color(UIKit.DANGER, 0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_flash)


## One hotbar slot: a 72 px tile, key number top-left, amber outline when selected.
## The selected tool's name and mode show under it.
func _refresh_toolbar() -> void:
	for c in _toolbar.get_children():
		c.queue_free()
	for i in player.tools.size():
		var t: Tool = player.tools[i]
		var active: bool = i == player.current
		var col := VBoxContainer.new()
		col.custom_minimum_size = Vector2(SLOT, 0)
		col.add_theme_constant_override("separation", 6)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var slot := Control.new()
		slot.custom_minimum_size = Vector2(SLOT, SLOT)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var tile := PanelContainer.new()
		tile.set_anchors_preset(Control.PRESET_FULL_RECT)
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_theme_stylebox_override("panel", _slot_style(active))
		slot.add_child(tile)
		var icon := _icons.tool_icon(t.tool_id())
		if icon:
			var tr := TextureRect.new()
			tr.texture = icon
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.set_anchors_preset(Control.PRESET_FULL_RECT)
			tr.offset_left = 8
			tr.offset_top = 10
			tr.offset_right = -8
			tr.offset_bottom = -6
			tr.modulate = Color.WHITE if active else Color(1, 1, 1, 0.65)
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot.add_child(tr)
		else:
			# No model (bare hands): a glyph keeps the slots even.
			var g := UIKit.label("✋" if t.tool_id() == "hands" else "", 30, UIKit.TEXT if active else UIKit.MUTED)
			g.set_anchors_preset(Control.PRESET_FULL_RECT)
			g.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			g.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			g.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot.add_child(g)
		var key := UIKit.key_badge(str(i + 1))
		key.position = Vector2(4, 4)
		key.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(key)
		col.add_child(slot)

		var caption := ""
		if active:
			caption = t.display_name()
			if t is Multimeter:
				caption += "\n" + Multimeter.MODES[(t as Multimeter).mode]
		var cap := UIKit.label(caption, UIKit.FS_XS, UIKit.AMBER)
		cap.custom_minimum_size = Vector2(SLOT, 0)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(cap)
		_toolbar.add_child(col)


func _slot_style(active: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(UIKit.RAISED, 0.95) if active else Color(UIKit.SURFACE, 0.85)
	s.set_corner_radius_all(UIKit.RADIUS)
	s.set_border_width_all(2 if active else 1)
	s.border_color = UIKit.AMBER if active else UIKit.LINE
	return s


func _process(delta: float) -> void:
	var tool: Tool = player.current_tool()
	var ro := tool.readout()
	_readout_panel.visible = ro != ""
	if ro != "":
		_update_meter(tool, ro)

	var t: Hotspot = player.target
	if t and not player.ui_open:
		var s := "[b]%s[/b]" % t.label
		var a := t.get_action() if t.has_kind("action") else {}
		var h := tool.hint(t) if tool.accepts(t) and not (tool is HandTool) else ""
		if h != "":
			s += "\n[color=#CFC9C0]%s[/color]" % h
		if not a.is_empty():
			var need: String = a.get("tool", "")
			if need != "" and tool.tool_id() != need:
				s += "\n[color=#E8A33D][E] %s (needs screwdriver: 7)[/color]" % a.text
			else:
				s += "\n[color=#F2A900][E][/color] %s" % a.text
		_prompt.text = s
	else:
		_prompt.text = ""

	if _mentor_timer > 0.0:
		_mentor_timer -= delta
		if _mentor_timer <= 0.0:
			_next_mentor_line()
	if _toast_timer > 0.0:
		_toast_timer -= delta
		_toast.modulate.a = clampf(_toast_timer, 0.0, 1.0)
	_flash.color.a = move_toward(_flash.color.a, 0.0, delta * 1.5)

	if _live_label and is_instance_valid(_live_label):
		if _overlay_kind == "thermostat":
			var where := "Box" if sys.kind() == "walkin" else "Room"
			_live_label.text = "%s %.1f°F   ·   %s" % [where, sys.indoor_f, sys.control_status()]
		elif _overlay_kind == "refrigerant":
			_live_label.text = _refrigerant_text()


func _on_mentor(text: String) -> void:
	_mentor_queue.append(text)
	if _mentor_timer <= 0.0:
		_next_mentor_line()


func _next_mentor_line() -> void:
	if _mentor_queue.is_empty():
		_mentor_panel.visible = false
		_mentor_hist.clear()
		_mentor_current = ""
		return
	var text: String = _mentor_queue.pop_front()
	if _mentor_current != "":
		_mentor_hist.append(_mentor_current)
		while _mentor_hist.size() > 2:
			_mentor_hist.pop_front()
	_mentor_current = text
	_render_radio()
	_mentor_panel.visible = true
	_mentor_panel.reset_size()
	_place_mentor.call_deferred()
	_mentor_timer = clampf(text.length() * 0.06, 5.0, 16.0)


## Keeps the radio box above the hotbar line whatever its height, so it never overlaps the slots.
func _place_mentor() -> void:
	_mentor_panel.reset_size()
	_mentor_panel.position = Vector2(24, _root.size.y - _mentor_panel.size.y - HOTBAR_HEIGHT - 12)


## Rebuilds the radio box: section label, up to two faded earlier lines, then the current line.
func _render_radio() -> void:
	for c in _mentor_box.get_children():
		_mentor_box.remove_child(c)
		c.queue_free()
	_mentor_box.add_child(UIKit.section("Ray · radio"))
	for i in _mentor_hist.size():
		var old := _radio_line(_mentor_hist[i], UIKit.FS_S, UIKit.MUTED)
		old.modulate.a = 0.45 if i == _mentor_hist.size() - 1 else 0.25
		_mentor_box.add_child(old)
	_mentor_box.add_child(_radio_line(_mentor_current, UIKit.FS_M, UIKit.TEXT))


func _radio_line(text: String, size: int, color: Color) -> Label:
	var l := UIKit.label(text, size, color)
	l.custom_minimum_size = Vector2(RADIO_WIDTH - 40, 0)
	return l


## Restyles whatever a tool returns as bbcode: the first line becomes a subtitle, the rest the reading.
func _update_meter(tool: Tool, ro: String) -> void:
	var lines := ro.split("\n")
	var mm := tool is Multimeter
	_meter_title.text = tool.display_name()
	_meter_mode_row.visible = mm
	if mm:
		_meter_mode.text = "mode: %s" % Multimeter.MODES[(tool as Multimeter).mode]
	var plain := _tag_re.sub(String(lines[0]), "", true).strip_edges()
	_meter_subtitle.visible = not mm and plain != "" and plain.to_upper() != tool.display_name().to_upper()
	_meter_subtitle.text = plain
	var body := "\n".join(lines.slice(1))
	_readout.text = body.replace("[font_size=34]", "[font_size=26]").replace("[font_size=28]", "[font_size=26]")


var _tag_re := RegEx.create_from_string("\\[[^\\]]*\\]")


## Stand-in debrief data for screenshots (--overlay=debrief with no finished job).
func _demo_result() -> Dictionary:
	return {
		"job": runner.job, "stars": 4, "xp": 110, "pay": 115, "parts_cost": 36,
		"diagnosis_correct": true, "hints": 1, "shocks": 0, "wrong_parts": 0,
		"minutes": 27.4, "new_notes": [], "leveled": false,
		"ray_recharged": false, "no_nitrogen": false, "self_recharged": false,
	}


func _on_toast(text: String) -> void:
	_toast.text = text
	_toast_timer = 4.0
	_toast.modulate.a = 1.0


# ------------------------------------------------------------------ overlays

func _unhandled_input(event: InputEvent) -> void:
	if _overlay == null or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if _overlay_kind == "debrief":
		return
	var k: int = event.physical_keycode
	if k == KEY_ESCAPE or (k == KEY_TAB and _overlay_kind == "notebook") or (k == KEY_J and _overlay_kind == "tablet"):
		_close()
		get_viewport().set_input_as_handled()


func _toggle_overlay(which: String) -> void:
	if _overlay_kind == which:
		_close()
	else:
		_open(which)


func _close() -> void:
	if _overlay:
		_overlay.queue_free()
	_overlay = null
	_overlay_kind = ""
	_live_label = null
	Events.overlay_changed.emit(false)


func _open(which: String) -> void:
	if _overlay:
		_overlay.queue_free()
	_overlay_kind = which
	_live_label = null
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	_overlay = dim
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var panel := PanelContainer.new()
	# Modal surface with the kit's one shadow. The tablet is a raised device, the rest are sheets.
	var style := UIKit.modal_style()
	style.set_content_margin_all(24)
	style.bg_color = UIKit.RAISED if which == "tablet" else UIKit.SURFACE
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	panel.add_child(box)
	match which:
		"thermostat": _build_thermostat(box)
		"van": _build_van(box)
		"tablet": _build_tablet(box)
		"notebook": _build_notebook(box)
		"pause": _build_pause(box)
		"debrief": _build_debrief(box)
		"refrigerant": _build_refrigerant(box)
	Events.overlay_changed.emit(true)


func _header(box: VBoxContainer, title: String, sub := "") -> void:
	box.add_child(UIKit.heading(title, UIKit.FS_XL))
	if sub != "":
		box.add_child(UIKit.label(sub, UIKit.FS_S, UIKit.MUTED))
	box.add_child(UIKit.hairline())


func _close_button(box: VBoxContainer, text := "Close") -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UIKit.ghost(text, _close))
	box.add_child(row)


func _build_thermostat(box: VBoxContainer) -> void:
	box.custom_minimum_size = Vector2(480, 0)
	var split := sys as SplitSystem
	var hp := split != null and split.is_heat_pump()
	_header(box, "Thermostat", "Digital, non-programmable. Wired R, C, Y, G, " + ("O/B (heat pump)." if hp else "W (gas furnace)."))
	_live_label = UIKit.figure("", UIKit.FS_L)
	box.add_child(_live_label)
	var rebuild := func() -> void: _open("thermostat")
	box.add_child(UIKit.section("Mode"))
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 8)
	for m in ["off", "cool", "heat"]:
		var pick_mode := func() -> void:
			sys.tstat_mode = m
			rebuild.call()
		var b := UIKit.choice(m.to_upper(), pick_mode, sys.tstat_mode == m, HORIZONTAL_ALIGNMENT_CENTER)
		b.custom_minimum_size = Vector2(120, 0)
		mode_row.add_child(b)
	box.add_child(mode_row)
	box.add_child(UIKit.section("Fan"))
	var fan_row := HBoxContainer.new()
	fan_row.add_theme_constant_override("separation", 8)
	for f in ["auto", "on"]:
		var pick_fan := func() -> void:
			sys.tstat_fan = f
			rebuild.call()
		var b := UIKit.choice(f.to_upper(), pick_fan, sys.tstat_fan == f, HORIZONTAL_ALIGNMENT_CENTER)
		b.custom_minimum_size = Vector2(120, 0)
		fan_row.add_child(b)
	box.add_child(fan_row)
	box.add_child(UIKit.section("Heat to" if sys.tstat_mode == "heat" else "Cool to"))
	var sp_row := HBoxContainer.new()
	sp_row.add_theme_constant_override("separation", 12)
	var minus := UIKit.button("−", func() -> void:
		sys.tstat_setpoint -= 1
		rebuild.call())
	minus.custom_minimum_size = Vector2(56, 0)
	sp_row.add_child(minus)
	sp_row.add_child(UIKit.figure("%d°F" % int(sys.tstat_setpoint), UIKit.FS_XL))
	var plus := UIKit.button("+", func() -> void:
		sys.tstat_setpoint += 1
		rebuild.call())
	plus.custom_minimum_size = Vector2(56, 0)
	sp_row.add_child(plus)
	box.add_child(sp_row)
	if hp:
		box.add_child(UIKit.hairline())
		box.add_child(UIKit.section("Installer setup (hold MENU 5 s)"))
		var ob_row := HBoxContainer.new()
		ob_row.add_theme_constant_override("separation", 8)
		var ob_label := UIKit.reason("Reversing valve energized in", UIKit.MUTED)
		ob_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		ob_row.add_child(ob_label)
		for v in ["O", "B"]:
			var pick_ob := func() -> void:
				split.set_ob(v)
				rebuild.call()
			var b := UIKit.choice("O  (cooling)" if v == "O" else "B  (heating)", pick_ob, split.tstat_ob == v, HORIZONTAL_ALIGNMENT_CENTER)
			ob_row.add_child(b)
		box.add_child(ob_row)
	_close_button(box)


func _build_van(box: VBoxContainer) -> void:
	box.custom_minimum_size = Vector2(640, 0)
	_header(box, "Van stock", "Take what you need. Parts you install are billed to the customer; wrong parts are wasted.")
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(640, 560)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 10)
	scroll.add_child(rows)
	for id in GameState.PARTS:
		var info: Dictionary = GameState.PARTS[id]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		row.add_child(UIKit.icon_slot(_icons.part_icon(id), 52, String(info.name)))
		var names := VBoxContainer.new()
		names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		names.add_theme_constant_override("separation", 2)
		names.add_child(UIKit.heading(String(info.name), UIKit.FS_M))
		names.add_child(UIKit.label("%s  ·  in pouch %d" % [UIKit.money(int(info.cost)), int(player.inventory.get(id, 0))], UIKit.FS_S, UIKit.MUTED))
		row.add_child(names)
		row.add_child(UIKit.button("Take", func() -> void:
			player.take_part(id)
			_open("van")))
		var r := UIKit.ghost("Put back", func() -> void:
			player.return_part(id)
			_open("van"))
		r.disabled = not player.has_part(id)
		row.add_child(r)
		rows.add_child(row)
		rows.add_child(UIKit.hairline())
	_close_button(box)


## The work order as a device: header strip with job, customer and pay; sections below.
func _build_tablet(box: VBoxContainer) -> void:
	box.custom_minimum_size = Vector2(760, 0)
	var j := runner.job
	var where := String(j.get_meta("address", ""))
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", UIKit.panel_style(UIKit.SURFACE))
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 24)
	strip.add_child(head)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_child(UIKit.section("Work order"))
	names.add_child(UIKit.heading(j.title, UIKit.FS_L))
	names.add_child(UIKit.label("%s%s  ·  Outdoor %d°F" % [j.customer, ("  ·  " + where) if where != "" else "", int(j.outdoor_f)], UIKit.FS_S, UIKit.MUTED))
	head.add_child(names)
	var pay := VBoxContainer.new()
	pay.alignment = BoxContainer.ALIGNMENT_CENTER
	var pay_label := UIKit.figure(UIKit.money(j.pay), UIKit.FS_XL, UIKit.AMBER)
	pay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pay.add_child(pay_label)
	var xp_label := UIKit.label("%d XP" % j.xp, UIKit.FS_S, UIKit.MUTED)
	xp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pay.add_child(xp_label)
	head.add_child(pay)
	box.add_child(strip)

	box.add_child(UIKit.section("Customer says"))
	box.add_child(UIKit.label("\"%s\"" % j.complaint, UIKit.FS_M))
	box.add_child(UIKit.hairline())
	box.add_child(UIKit.section("Diagnosis"))
	box.add_child(UIKit.heading(j.diagnosis_question, UIKit.FS_L))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	for i in j.diagnosis_options.size():
		var pick_dx := func() -> void:
			runner.choose_diagnosis(i)
			_open("tablet")
		var b := UIKit.choice(j.diagnosis_options[i], pick_dx, runner.diagnosis_choice == i)
		b.custom_minimum_size = Vector2(340, 44)
		b.disabled = runner.diagnosis_choice >= 0
		grid.add_child(b)
	box.add_child(grid)
	if runner.diagnosis_choice < 0:
		box.add_child(UIKit.reason("You get one answer. Take readings first.", UIKit.MUTED))
	box.add_child(UIKit.hairline())
	if runner.hints_shown > 0:
		box.add_child(UIKit.section("Ray's hints so far"))
		var hs := ""
		for i in runner.hints_shown:
			hs += "• %s\n" % j.hints[i]
		box.add_child(UIKit.rich(hs, UIKit.FS_S))
		box.add_child(UIKit.hairline())

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	var hint := UIKit.button("Ask Ray for a hint (−10% XP)", func() -> void:
		runner.next_hint()
		_open("tablet"))
	hint.disabled = runner.hints_shown >= j.hints.size()
	actions.add_child(hint)
	if runner.job.required_fixes.has("recharge") and not GameState.can_do_refrigerant_work():
		var rc := UIKit.button("Call Ray: recover & recharge (−%s)" % UIKit.money(JobRunner.RAY_RECHARGE_FEE), func() -> void:
			runner.request_recharge()
			_close())
		rc.disabled = not runner.can_request_recharge()
		actions.add_child(rc)
	elif GameState.can_do_refrigerant_work():
		actions.add_child(UIKit.button("Refrigerant workflow", func() -> void: _open("refrigerant")))
	if sys.kind() == "walkin":
		# A walk-in takes game hours to pull down or defrost: let the player skip ahead.
		actions.add_child(UIKit.button("Wait 15 min", func() -> void:
			runner.wait_minutes(15.0)
			_open("tablet")))
	box.add_child(actions)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	footer.add_child(UIKit.ghost("Close", _close))
	footer.add_child(UIKit.primary("Wrap up the job", func() -> void:
		var r := runner.finish()
		if r.is_empty():
			_close()))
	box.add_child(footer)


## Certified refrigerant procedure: recover, evacuate, decay test, weigh in.
func _build_refrigerant(box: VBoxContainer) -> void:
	box.custom_minimum_size = Vector2(640, 0)
	var w := runner.refrigerant
	_header(box, "Refrigerant workflow", "Recovery machine, vacuum pump, micron gauge and scale. Nameplate: %s %s." % [RefrigerantWork.lb_oz(w.nameplate()), sys.refrigerant()])
	var steps := ["Recover", "Evacuate", "Decay test", "Weigh in charge"]
	var s := ""
	for i in steps.size():
		var idx := i + 1
		var mark := "[color=#5DBB63]✓[/color]" if w.step > idx else ("[color=#F2A900]▶[/color]" if w.step == idx or (w.step == 0 and idx == 1) else "[color=#9A968F]·[/color]")
		s += "%s  %s\n" % [mark, steps[i]]
	box.add_child(UIKit.rich(s, UIKit.FS_M))
	_live_label = UIKit.figure("", UIKit.FS_M)
	box.add_child(_live_label)
	var bar := UIKit.bar(0.0, 1.0, 8)
	box.add_child(bar)
	_ref_bar = bar
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var blocked := w.blocker()
	match w.step:
		RefrigerantWork.Step.CONNECT, RefrigerantWork.Step.RECOVER:
			var b := UIKit.primary("Start recovery", func() -> void:
				w.start_recovery()
				_open("refrigerant"))
			b.disabled = blocked != "" or not runner.can_start_recovery()
			row.add_child(b)
			if not runner.can_start_recovery():
				box.add_child(UIKit.reason("Find and fix the leak first. No point charging a leaking system.", UIKit.WARN))
		RefrigerantWork.Step.EVACUATE:
			var b := UIKit.primary("Start the vacuum pump", func() -> void:
				w.start_evacuation()
				_open("refrigerant"))
			b.disabled = blocked != ""
			row.add_child(b)
		RefrigerantWork.Step.DECAY:
			var b := UIKit.primary("Valve off the pump: decay test", func() -> void:
				w.start_decay_test()
				_open("refrigerant"))
			b.disabled = w.busy
			row.add_child(b)
		RefrigerantWork.Step.CHARGE:
			var np := w.nameplate()
			for lb in [snappedf(np * 0.9, 0.0625), np, snappedf(np * 1.1, 0.0625)]:
				var b := UIKit.button("Weigh in " + RefrigerantWork.lb_oz(lb), func() -> void:
					w.weigh_in(lb)
					_open("refrigerant"))
				b.disabled = blocked != ""
				row.add_child(b)
	if blocked != "" and not w.busy and w.step != RefrigerantWork.Step.DONE:
		box.add_child(UIKit.reason(blocked, UIKit.WARN))
	box.add_child(row)
	box.add_child(UIKit.hairline())
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	footer.add_child(UIKit.button("Back to work order", func() -> void: _open("tablet")))
	footer.add_child(UIKit.ghost("Close", _close))
	box.add_child(footer)
	if not w.changed.is_connected(_on_refrigerant_changed):
		w.changed.connect(_on_refrigerant_changed)


var _ref_bar: ProgressBar
var _ref_was_busy := false


func _on_refrigerant_changed() -> void:
	if _overlay_kind != "refrigerant":
		return
	var w := runner.refrigerant
	if _ref_was_busy and not w.busy:
		_ref_was_busy = false
		_open("refrigerant")
		return
	_ref_was_busy = w.busy
	if is_instance_valid(_ref_bar):
		_ref_bar.value = w.progress if w.busy else (1.0 if w.step > RefrigerantWork.Step.CONNECT else 0.0)


func _refrigerant_text() -> String:
	var w := runner.refrigerant
	var t := w.message
	if w.step in [RefrigerantWork.Step.EVACUATE, RefrigerantWork.Step.DECAY] or (w.step == RefrigerantWork.Step.CHARGE and w.microns < 760000.0):
		t += "\nMicron gauge: %s" % ("%d µ" % int(w.microns) if w.microns < 25000.0 else "ATM")
	if w.step == RefrigerantWork.Step.RECOVER:
		t += "\nRecovery cylinder: +%s" % RefrigerantWork.lb_oz(w.recovered_lb * w.progress)
	return t


func _build_notebook(box: VBoxContainer) -> void:
	box.custom_minimum_size = Vector2(980, 560)
	_header(box, "Tech notebook", "Pages unlock as you learn on the job.")
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 24)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(split)
	var list_scroll := ScrollContainer.new()
	list_scroll.custom_minimum_size = Vector2(260, 460)
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	split.add_child(list_scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	list_scroll.add_child(list)
	var body_scroll := ScrollContainer.new()
	body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_scroll.custom_minimum_size = Vector2(640, 460)
	split.add_child(body_scroll)
	var body := UIKit.rich("", UIKit.FS_M)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_scroll.add_child(body)
	var first: NoteDef = null
	var shown: NoteDef = null
	for n in GameState.notebook.notes:
		var unlocked := GameState.notes_unlocked.has(n.id)
		if unlocked and first == null:
			first = n
		if unlocked and n.id == _note_id:
			shown = n
	if shown == null:
		shown = first
	for n in GameState.notebook.notes:
		var unlocked := GameState.notes_unlocked.has(n.id)
		var pick_note := func() -> void:
			_note_id = n.id
			_open("notebook")
		var b := UIKit.choice(n.title if unlocked else "???", pick_note, shown != null and n == shown)
		b.disabled = not unlocked
		list.add_child(b)
	if shown:
		_note_id = shown.id
		body.text = "[color=#F2A900][font_size=24]%s[/font_size][/color]\n[color=#9A968F]%s[/color]\n\n%s" % [shown.title, shown.category, shown.body]
	_close_button(box)


func _build_pause(box: VBoxContainer) -> void:
	box.custom_minimum_size = Vector2(420, 0)
	_header(box, "Paused")
	box.add_child(UIKit.primary("Resume", _close))
	box.add_child(UIKit.button("Tech notebook", func() -> void: _open("notebook")))
	var sens_row := HBoxContainer.new()
	var sens_label := UIKit.label("Mouse sensitivity", UIKit.FS_S, UIKit.MUTED)
	sens_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	sens_row.add_child(sens_label)
	var slider := HSlider.new()
	slider.min_value = 0.03
	slider.max_value = 0.4
	slider.step = 0.01
	slider.value = GameState.mouse_sensitivity
	slider.custom_minimum_size = Vector2(200, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(func(v: float) -> void:
		GameState.mouse_sensitivity = v
		GameState.save_game())
	sens_row.add_child(slider)
	box.add_child(sens_row)
	box.add_child(UIKit.hairline())
	box.add_child(UIKit.button("Leave job (back to dispatch)", func() -> void:
		Events.overlay_changed.emit(true)
		get_tree().change_scene_to_file(DISPATCH_SCENE)))
	box.add_child(UIKit.ghost("Quit game", func() -> void: get_tree().quit()))


func _build_debrief(box: VBoxContainer) -> void:
	var r: Dictionary = GameState.last_result if not GameState.last_result.is_empty() else _demo_result()
	var j: JobDef = r.job
	box.custom_minimum_size = Vector2(860, 0)
	_header(box, "Job complete: " + j.title, j.customer)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 40)
	top.add_child(UIKit.stat("Pay", UIKit.money(r.pay), UIKit.AMBER))
	top.add_child(UIKit.stat("XP", "+%d" % r.xp))
	top.add_child(UIKit.stat("Time on site", "%.0f min" % r.minutes))
	var stars_col := UIKit.stat("Rating", UIKit.stars(r.stars), UIKit.AMBER)
	stars_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stars_col.alignment = BoxContainer.ALIGNMENT_END
	top.add_child(stars_col)
	box.add_child(top)

	var lines := "Diagnosis: %s\n" % ("[color=#5DBB63]correct[/color]" if r.diagnosis_correct else "[color=#E8A33D]missed[/color]  (it was: %s)" % j.diagnosis_options[j.diagnosis_correct])
	if r.hints > 0:
		lines += "Hints used: %d\n" % r.hints
	if r.shocks > 0:
		lines += "[color=#E5484D]Safety incidents: %d[/color]\n" % r.shocks
	if r.wrong_parts > 0:
		lines += "[color=#E8A33D]Wrong parts installed: %d[/color]\n" % r.wrong_parts
	if r.get("ray_recharged", false):
		lines += "Ray's recharge: [color=#E8A33D]−%s[/color] (get EPA certified and do it yourself)\n" % UIKit.money(JobRunner.RAY_RECHARGE_FEE)
	elif r.get("self_recharged", false):
		lines += "Refrigerant work by you: [color=#5DBB63]+%s, +40 XP[/color]\n" % UIKit.money(JobRunner.SELF_RECHARGE_BONUS)
	if r.get("no_nitrogen", false):
		lines += "[color=#E8A33D]Brazed without a nitrogen purge[/color]\n"
	lines += "Parts used: %s" % UIKit.money(r.parts_cost)
	box.add_child(UIKit.rich(lines, UIKit.FS_M))
	box.add_child(UIKit.hairline())
	box.add_child(UIKit.section("Ray's debrief"))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(820, 220)
	var deb := UIKit.rich(j.debrief, UIKit.FS_M)
	deb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(deb)
	box.add_child(scroll)
	if not r.new_notes.is_empty():
		var titles := []
		for id in r.new_notes:
			var n := GameState.notebook.get_note(id)
			if n:
				titles.append(n.title)
		box.add_child(UIKit.rich("[color=#F2A900]New notebook pages:[/color] " + ", ".join(titles), UIKit.FS_S))
	if r.leveled:
		box.add_child(UIKit.heading("Promoted to %s!" % GameState.level_title(), UIKit.FS_L, UIKit.AMBER))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UIKit.primary("Back to dispatch", func() -> void: get_tree().change_scene_to_file(DISPATCH_SCENE)))
	box.add_child(row)
