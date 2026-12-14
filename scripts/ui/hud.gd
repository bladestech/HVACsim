extends CanvasLayer
## In-job HUD and overlays. Everything is built in code from UIKit pieces.

const DISPATCH_SCENE := "res://scenes/ui/dispatch.tscn"

var player: Node
var runner: JobRunner
var sys: HvacSystem

var _root: Control
var _prompt: RichTextLabel
var _readout: RichTextLabel
var _readout_panel: PanelContainer
var _toolbar: HBoxContainer
var _icons: ItemIcons
var _objectives: RichTextLabel
var _mentor_panel: PanelContainer
var _mentor_text: RichTextLabel
var _mentor_queue: Array[String] = []
var _mentor_timer := 0.0
var _toast: Label
var _toast_timer := 0.0
var _flash: ColorRect
var _overlay: Control
var _overlay_kind := ""
var _live_label: Label  ## Updated every frame by some overlays (thermostat).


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
	Events.shocked.connect(func(_s: String) -> void: _flash.color.a = 0.85)
	Events.open_overlay.connect(_toggle_overlay)
	player.tool_changed.connect(func(_i: int) -> void: _refresh_toolbar())
	runner.checklist_changed.connect(_refresh_objectives)
	runner.finished.connect(func(_r: Dictionary) -> void: _open("debrief"))
	_refresh_toolbar()
	_refresh_objectives()


# ------------------------------------------------------------------ HUD

func _build_hud() -> void:
	var cross := ColorRect.new()
	cross.color = Color(1, 1, 1, 0.85)
	cross.size = Vector2(4, 4)
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.position = Vector2(-2, -2)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(cross)

	_prompt = UIKit.rich("", 17)
	_prompt.set_anchors_preset(Control.PRESET_CENTER)
	_prompt.position = Vector2(-300, 22)
	_prompt.size = Vector2(600, 80)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_prompt.add_theme_constant_override("outline_size", 6)
	_root.add_child(_prompt)

	_readout_panel = PanelContainer.new()
	_readout_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_readout_panel.position = Vector2(-440, 24)
	_readout_panel.custom_minimum_size = Vector2(410, 0)
	_readout_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_readout = UIKit.rich("", 17)
	_readout.add_theme_font_override("normal_font", UIKit.mono())
	_readout.add_theme_font_override("bold_font", UIKit.mono())
	_readout_panel.add_child(_readout)
	_root.add_child(_readout_panel)

	var obj_panel := PanelContainer.new()
	obj_panel.position = Vector2(24, 24)
	obj_panel.custom_minimum_size = Vector2(430, 0)
	obj_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_objectives = UIKit.rich("", 16)
	obj_panel.add_child(_objectives)
	_root.add_child(obj_panel)

	_toolbar = HBoxContainer.new()
	_toolbar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toolbar.position = Vector2(-468, -118)
	_toolbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toolbar.add_theme_constant_override("separation", 6)
	_root.add_child(_toolbar)
	_icons = ItemIcons.new()
	add_child(_icons)

	_mentor_panel = PanelContainer.new()
	_mentor_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_mentor_panel.position = Vector2(24, -260)
	_mentor_panel.custom_minimum_size = Vector2(520, 0)
	_mentor_panel.size = Vector2(520, 10)
	_mentor_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mentor_panel.add_theme_stylebox_override("panel", UIKit.panel_style(Color(0.02, 0.12, 0.13, 0.9)))
	_mentor_text = UIKit.rich("", 17)
	_mentor_text.custom_minimum_size = Vector2(490, 0)
	_mentor_panel.add_child(_mentor_text)
	_mentor_panel.visible = false
	_root.add_child(_mentor_panel)

	_toast = UIKit.label("", 18)
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.position = Vector2(-350, 90)
	_toast.size = Vector2(700, 40)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_toast.add_theme_constant_override("outline_size", 6)
	_root.add_child(_toast)

	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color(1, 1, 1, 0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_flash)


func _refresh_toolbar() -> void:
	for c in _toolbar.get_children():
		c.queue_free()
	for i in player.tools.size():
		var t: Tool = player.tools[i]
		var p := PanelContainer.new()
		var active: bool = i == player.current
		p.add_theme_stylebox_override("panel", UIKit.panel_style(
			Color(0.0, 0.42, 0.42, 0.92) if active else Color(0.06, 0.08, 0.09, 0.75), 8))
		p.custom_minimum_size = Vector2(128, 0)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(col)
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(0, 64)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = _icons.tool_icon(t.tool_id())
		icon.modulate = Color.WHITE if active else Color(1, 1, 1, 0.7)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if icon.texture == null:
			# No model (bare hands): a large glyph keeps the slots even.
			var g := UIKit.label("✋" if t.tool_id() == "hands" else "", 34, UIKit.TEXT if active else UIKit.MUTED)
			g.custom_minimum_size = Vector2(0, 64)
			g.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			g.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			col.add_child(g)
		else:
			col.add_child(icon)
		var l := UIKit.label("%d  %s" % [i + 1, t.display_name()], 12, UIKit.TEXT if active else UIKit.MUTED)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.clip_text = true
		col.add_child(l)
		_toolbar.add_child(p)


func _refresh_objectives() -> void:
	var j := runner.job
	var s := "[color=#7fe0d8][b]%s[/b][/color]\n[color=#9aa5a6]%s: \"%s\"[/color]\n" % [j.title, j.customer, j.complaint]
	for item in runner.checklist():
		var mark := "[color=#70d080]✔[/color]" if item.done else "[color=#9aa5a6]○[/color]"
		s += "%s %s\n" % [mark, item.text]
	s += "[color=#9aa5a6][J] tablet  ·  [Tab] notebook[/color]"
	_objectives.text = s


func _process(delta: float) -> void:
	var tool: Tool = player.current_tool()
	var ro := tool.readout()
	_readout_panel.visible = ro != ""
	_readout.text = ro

	var t: Hotspot = player.target
	if t and not player.ui_open:
		var s := "[b]%s[/b]" % t.label
		var a := t.get_action() if t.has_kind("action") else {}
		var h := tool.hint(t) if tool.accepts(t) and not (tool is HandTool) else ""
		if h != "":
			s += "\n[color=#cfd8d8]%s[/color]" % h
		if not a.is_empty():
			var need: String = a.get("tool", "")
			if need != "" and tool.tool_id() != need:
				s += "\n[color=#ffb070][E] %s (needs screwdriver: 7)[/color]" % a.text
			else:
				s += "\n[color=#7fe0d8][E] %s[/color]" % a.text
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
		return
	var text: String = _mentor_queue.pop_front()
	_mentor_text.text = "[color=#7fe0d8][b]RAY[/b] (radio)[/color]\n" + text
	_mentor_panel.visible = true
	_mentor_panel.reset_size()
	_place_mentor.call_deferred()
	_mentor_timer = clampf(text.length() * 0.06, 5.0, 16.0)


## Keeps the radio box sitting just above the toolbar whatever its height.
func _place_mentor() -> void:
	_mentor_panel.reset_size()
	_mentor_panel.position = Vector2(24, _root.size.y - _mentor_panel.size.y - 110)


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
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	_overlay = dim
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIKit.panel_style(UIKit.BG_SOLID, 12))
	center.add_child(panel)
	var box := VBoxContainer.new()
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
	box.add_child(UIKit.label(title, 26, UIKit.ACCENT_LIGHT))
	if sub != "":
		box.add_child(UIKit.label(sub, 15, UIKit.MUTED))
	box.add_child(HSeparator.new())


func _close_button(box: VBoxContainer, text := "Close") -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UIKit.button(text, _close))
	box.add_child(row)


func _build_thermostat(box: VBoxContainer) -> void:
	box.custom_minimum_size = Vector2(460, 0)
	var split := sys as SplitSystem
	var hp := split != null and split.is_heat_pump()
	_header(box, "Thermostat", "Digital, non-programmable. Wired R, C, Y, G, " + ("O/B (heat pump)." if hp else "W (gas furnace)."))
	_live_label = UIKit.label("", 20)
	box.add_child(_live_label)
	var rebuild := func() -> void: _open("thermostat")
	var mode_row := HBoxContainer.new()
	mode_row.add_child(UIKit.label("Mode", 17, UIKit.MUTED))
	for m in ["off", "cool", "heat"]:
		var b := UIKit.button(m.to_upper(), func() -> void:
			sys.tstat_mode = m
			rebuild.call())
		b.disabled = sys.tstat_mode == m
		mode_row.add_child(b)
	box.add_child(mode_row)
	var fan_row := HBoxContainer.new()
	fan_row.add_child(UIKit.label("Fan ", 17, UIKit.MUTED))
	for f in ["auto", "on"]:
		var b := UIKit.button(f.to_upper(), func() -> void:
			sys.tstat_fan = f
			rebuild.call())
		b.disabled = sys.tstat_fan == f
		fan_row.add_child(b)
	box.add_child(fan_row)
	var sp_row := HBoxContainer.new()
	sp_row.add_child(UIKit.label("Heat to" if sys.tstat_mode == "heat" else "Cool to", 17, UIKit.MUTED))
	sp_row.add_child(UIKit.button("−", func() -> void:
		sys.tstat_setpoint -= 1
		rebuild.call()))
	sp_row.add_child(UIKit.label("%d°F" % int(sys.tstat_setpoint), 22))
	sp_row.add_child(UIKit.button("+", func() -> void:
		sys.tstat_setpoint += 1
		rebuild.call()))
	box.add_child(sp_row)
	if hp:
		box.add_child(HSeparator.new())
		box.add_child(UIKit.label("Installer setup (hold MENU 5 s)", 15, UIKit.MUTED))
		var ob_row := HBoxContainer.new()
		ob_row.add_child(UIKit.label("Reversing valve energized in", 16, UIKit.MUTED))
		for v in ["O", "B"]:
			var b := UIKit.button(("O  (cooling)" if v == "O" else "B  (heating)"), func() -> void:
				split.set_ob(v)
				rebuild.call())
			b.disabled = split.tstat_ob == v
			ob_row.add_child(b)
		box.add_child(ob_row)
	_close_button(box)


func _build_van(box: VBoxContainer) -> void:
	box.custom_minimum_size = Vector2(620, 0)
	_header(box, "Van stock", "Take what you need. Parts you install are billed to the customer; wrong parts are wasted.")
	for id in GameState.PARTS:
		var info: Dictionary = GameState.PARTS[id]
		var row := HBoxContainer.new()
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(48, 48)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = _icons.part_icon(id)
		row.add_child(icon)
		row.add_theme_constant_override("separation", 10)
		var l := UIKit.label("%s   ($%d)" % [info.name, info.cost], 16)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var pouch := UIKit.label("in pouch: %d" % int(player.inventory.get(id, 0)), 15, UIKit.MUTED)
		pouch.autowrap_mode = TextServer.AUTOWRAP_OFF
		pouch.custom_minimum_size = Vector2(90, 0)
		row.add_child(pouch)
		row.add_child(UIKit.button("Take", func() -> void:
			player.take_part(id)
			_open("van")))
		var r := UIKit.button("Put back", func() -> void:
			player.return_part(id)
			_open("van"))
		r.disabled = not player.has_part(id)
		row.add_child(r)
		box.add_child(row)
	_close_button(box)


func _build_tablet(box: VBoxContainer) -> void:
	box.custom_minimum_size = Vector2(760, 0)
	var j := runner.job
	var where := String(j.get_meta("address", ""))
	_header(box, "Work order: " + j.title, "%s%s  ·  Outdoor %d°F  ·  Pay $%d  ·  %d XP" % [j.customer, ("  ·  " + where) if where != "" else "", int(j.outdoor_f), j.pay, j.xp])
	box.add_child(UIKit.rich("[color=#9aa5a6]Customer says:[/color] \"%s\"" % j.complaint, 17))
	box.add_child(HSeparator.new())
	box.add_child(UIKit.label(j.diagnosis_question, 19, UIKit.ACCENT_LIGHT))
	var grid := GridContainer.new()
	grid.columns = 2
	for i in j.diagnosis_options.size():
		var txt := j.diagnosis_options[i]
		if runner.diagnosis_choice == i:
			txt = "▶ " + txt
		var b := UIKit.button(txt, func() -> void:
			runner.choose_diagnosis(i)
			_open("tablet"))
		b.custom_minimum_size = Vector2(360, 0)
		b.disabled = runner.diagnosis_choice >= 0
		grid.add_child(b)
	box.add_child(grid)
	if runner.diagnosis_choice < 0:
		box.add_child(UIKit.label("You get one answer. Take readings first.", 14, UIKit.MUTED))
	box.add_child(HSeparator.new())
	if runner.hints_shown > 0:
		var hs := ""
		for i in runner.hints_shown:
			hs += "• %s\n" % j.hints[i]
		box.add_child(UIKit.rich("[color=#9aa5a6]Ray's hints so far:[/color]\n" + hs, 15))
	var row := HBoxContainer.new()
	var hint := UIKit.button("Ask Ray for a hint (−10% XP)", func() -> void:
		runner.next_hint()
		_open("tablet"))
	hint.disabled = runner.hints_shown >= j.hints.size()
	row.add_child(hint)
	if runner.job.required_fixes.has("recharge") and not GameState.can_do_refrigerant_work():
		var rc := UIKit.button("Call Ray: recover & recharge (−$%d)" % JobRunner.RAY_RECHARGE_FEE, func() -> void:
			runner.request_recharge()
			_close())
		rc.disabled = not runner.can_request_recharge()
		row.add_child(rc)
	elif GameState.can_do_refrigerant_work():
		row.add_child(UIKit.button("Refrigerant workflow", func() -> void: _open("refrigerant")))
	if sys.kind() == "walkin":
		# A walk-in takes game hours to pull down or defrost: let the player skip ahead.
		row.add_child(UIKit.button("Wait 15 min", func() -> void:
			runner.wait_minutes(15.0)
			_open("tablet")))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	row.add_child(UIKit.button("Wrap up the job", func() -> void:
		var r := runner.finish()
		if r.is_empty():
			_close()))
	row.add_child(UIKit.button("Close", _close))
	box.add_child(row)


## Certified refrigerant procedure: recover, evacuate, decay test, weigh in.
func _build_refrigerant(box: VBoxContainer) -> void:
	box.custom_minimum_size = Vector2(640, 0)
	var w := runner.refrigerant
	_header(box, "Refrigerant workflow", "Recovery machine, vacuum pump, micron gauge and scale. Nameplate: %s %s." % [RefrigerantWork.lb_oz(w.nameplate()), sys.refrigerant()])
	var steps := ["Recover", "Evacuate", "Decay test", "Weigh in charge"]
	var s := ""
	for i in steps.size():
		var idx := i + 1
		var mark := "[color=#70d080]✓[/color]" if w.step > idx else ("[color=#7fe0d8]▶[/color]" if w.step == idx or (w.step == 0 and idx == 1) else "·")
		s += "%s %s\n" % [mark, steps[i]]
	box.add_child(UIKit.rich(s, 18))
	_live_label = UIKit.label("", 18)
	box.add_child(_live_label)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 12)
	bar.show_percentage = false
	bar.max_value = 1.0
	box.add_child(bar)
	_ref_bar = bar
	var row := HBoxContainer.new()
	var blocked := w.blocker()
	match w.step:
		RefrigerantWork.Step.CONNECT, RefrigerantWork.Step.RECOVER:
			var b := UIKit.button("Start recovery", func() -> void:
				w.start_recovery()
				_open("refrigerant"))
			b.disabled = blocked != "" or not runner.can_start_recovery()
			row.add_child(b)
			if not runner.can_start_recovery():
				box.add_child(UIKit.label("Find and fix the leak first. No point charging a leaking system.", 15, UIKit.WARN))
		RefrigerantWork.Step.EVACUATE:
			var b := UIKit.button("Start the vacuum pump", func() -> void:
				w.start_evacuation()
				_open("refrigerant"))
			b.disabled = blocked != ""
			row.add_child(b)
		RefrigerantWork.Step.DECAY:
			var b := UIKit.button("Valve off the pump: decay test", func() -> void:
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
		box.add_child(UIKit.label(blocked, 15, UIKit.WARN))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	row.add_child(UIKit.button("Back to work order", func() -> void: _open("tablet")))
	row.add_child(UIKit.button("Close", _close))
	box.add_child(row)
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
	box.custom_minimum_size = Vector2(980, 600)
	_header(box, "Tech notebook", "Pages unlock as you learn on the job.")
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(split)
	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(280, 0)
	split.add_child(list)
	var body_scroll := ScrollContainer.new()
	body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_scroll.custom_minimum_size = Vector2(640, 500)
	split.add_child(body_scroll)
	var body := UIKit.rich("", 17)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_scroll.add_child(body)
	var show := func(n: NoteDef) -> void:
		body.text = "[color=#7fe0d8][font_size=24]%s[/font_size][/color]\n[color=#9aa5a6]%s[/color]\n\n%s" % [n.title, n.category, n.body]
	var first: NoteDef = null
	for n in GameState.notebook.notes:
		var unlocked := GameState.notes_unlocked.has(n.id)
		var b := UIKit.button(n.title if unlocked else "???", func() -> void: show.call(n))
		b.disabled = not unlocked
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		list.add_child(b)
		if unlocked and first == null:
			first = n
	if first:
		show.call(first)
	_close_button(box)


func _build_pause(box: VBoxContainer) -> void:
	box.custom_minimum_size = Vector2(420, 0)
	_header(box, "Paused")
	box.add_child(UIKit.button("Resume", _close))
	box.add_child(UIKit.button("Tech notebook", func() -> void: _open("notebook")))
	var sens_row := HBoxContainer.new()
	sens_row.add_child(UIKit.label("Mouse sensitivity", 16, UIKit.MUTED))
	var slider := HSlider.new()
	slider.min_value = 0.03
	slider.max_value = 0.4
	slider.step = 0.01
	slider.value = GameState.mouse_sensitivity
	slider.custom_minimum_size = Vector2(180, 0)
	slider.value_changed.connect(func(v: float) -> void:
		GameState.mouse_sensitivity = v
		GameState.save_game())
	sens_row.add_child(slider)
	box.add_child(sens_row)
	box.add_child(UIKit.button("Leave job (back to dispatch)", func() -> void:
		Events.overlay_changed.emit(true)
		get_tree().change_scene_to_file(DISPATCH_SCENE)))
	box.add_child(UIKit.button("Quit game", func() -> void: get_tree().quit()))


func _build_debrief(box: VBoxContainer) -> void:
	var r := GameState.last_result
	var j: JobDef = r.job
	box.custom_minimum_size = Vector2(860, 0)
	_header(box, "Job complete: " + j.title, j.customer)
	box.add_child(UIKit.label(UIKit.stars(r.stars), 34, Color(1.0, 0.8, 0.3)))
	var lines := "Pay  [b]$%d[/b]      XP  [b]+%d[/b]      Time on site  %.0f min\n" % [r.pay, r.xp, r.minutes]
	lines += "Diagnosis: %s\n" % ("[color=#70d080]correct[/color]" if r.diagnosis_correct else "[color=#ff7070]missed[/color]  (it was: %s)" % j.diagnosis_options[j.diagnosis_correct])
	if r.hints > 0:
		lines += "Hints used: %d\n" % r.hints
	if r.shocks > 0:
		lines += "[color=#ff7070]Safety incidents: %d[/color]\n" % r.shocks
	if r.wrong_parts > 0:
		lines += "[color=#ff7070]Wrong parts installed: %d[/color]\n" % r.wrong_parts
	if r.get("ray_recharged", false):
		lines += "Ray's recharge: [color=#ffb070]−$%d[/color] (get EPA certified and do it yourself)\n" % JobRunner.RAY_RECHARGE_FEE
	elif r.get("self_recharged", false):
		lines += "Refrigerant work by you: [color=#70d080]+$%d, +40 XP[/color]\n" % JobRunner.SELF_RECHARGE_BONUS
	if r.get("no_nitrogen", false):
		lines += "[color=#ff7070]Brazed without a nitrogen purge[/color]\n"
	lines += "Parts used: $%d" % r.parts_cost
	box.add_child(UIKit.rich(lines, 18))
	box.add_child(HSeparator.new())
	box.add_child(UIKit.label("Ray's debrief", 19, UIKit.ACCENT_LIGHT))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(820, 260)
	var deb := UIKit.rich(j.debrief, 17)
	deb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(deb)
	box.add_child(scroll)
	if not r.new_notes.is_empty():
		var titles := []
		for id in r.new_notes:
			var n := GameState.notebook.get_note(id)
			if n:
				titles.append(n.title)
		box.add_child(UIKit.rich("[color=#7fe0d8]New notebook pages:[/color] " + ", ".join(titles), 16))
	if r.leveled:
		box.add_child(UIKit.label("Promoted to %s!" % GameState.level_title(), 22, Color(1.0, 0.8, 0.3)))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UIKit.button("Back to dispatch", func() -> void: get_tree().change_scene_to_file(DISPATCH_SCENE)))
	box.add_child(row)
