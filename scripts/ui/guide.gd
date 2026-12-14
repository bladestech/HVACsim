extends CanvasLayer
## Job guidance on top of the HUD: a current-step card (top left), a waypoint to the step's
## hotspot, and a hint for the tool to switch to. The first call (01_dirty_filter) runs as a
## scripted tutorial with Ray on the radio until it is finished or skipped with F1. Other calls
## get the same card built from their own objectives. Read-only: this never changes job state.

const TUTORIAL_JOB := "01_dirty_filter"
const AMBER := Color(0.949, 0.663, 0.0)          ## #F2A900 safety amber: current step, waypoint, badges
const GRAPHITE := Color(0.086, 0.094, 0.106, 0.92)  ## #16181B
const OFFWHITE := Color(0.925, 0.906, 0.875)     ## #ECE7DF
const WAYPOINT_HIDE_M := 1.5
const AIM_REACH := 2.6
const EDGE := 56.0                               ## Screen margin for off-screen waypoints.

## Set when the player presses F1 during the tutorial. Lasts for the session.
static var tutorial_skipped := false

## Generic calls: where each required fix is done (hotspot id, what to say).
const FIX_HELP := {
	"filter": {"target": "air.return", "how": "Take a 16x25x1 filter from the van [E], then aim at the return grille and press [E]."},
	"capacitor": {"target": "cap.body", "how": "Kill power at the disconnect, then aim at the capacitor and press [E]. Get the right rating from the van first."},
	"contactor": {"target": "cont.body", "how": "Kill power at the disconnect, then aim at the contactor and press [E]."},
	"flame_sensor": {"target": "flame.body", "how": "Aim at the flame sensor and press [E] to pull it, then clean it."},
	"igniter": {"target": "ign.body", "how": "Aim at the hot surface igniter and press [E]. Hold it by the base."},
	"condensate": {"target": "furn.trap", "how": "Aim at the condensate trap and press [E] to clear it."},
	"defrost_sensor": {"target": "dfs.body", "how": "Aim at the defrost sensor plug and press [E] to swap the sensor."},
	"defrost": {"target": "dfb.test", "how": "Put the unit in heat and use the defrost TEST pins: aim and press [E]."},
	"ob_setting": {"target": "tstat", "how": "Press [E] on the thermostat and set the reversing valve, O or B."},
	"ms_filters": {"target": "msi.filters", "how": "Open the indoor front panel, then aim at the filters and press [E]."},
	"ms_coil": {"target": "msi.coil", "how": "Aim at the indoor coil and press [E] to clean the coil and blower wheel."},
	"thermistor": {"target": "msi.th_body", "how": "Aim at the coil thermistor and press [E]. Test it in ohms, unplugged."},
	"s3": {"target": "msi.S3", "how": "Check the S3 terminal at the indoor unit: aim and press [E]."},
	"recharge": {"target": "", "how": "Restore the charge from the tablet [J]: refrigerant workflow, or call Ray."},
	"leak": {"target": "", "how": "Find the leak: hold the leak detector [6] and sweep the lines and joints."},
	"brazed_joint": {"target": "", "how": "Recover the charge first, then braze the joint with nitrogen flowing."},
}

## Generic calls: where each verification reading is taken.
const VERIFY_HELP := {
	"delta_t": {"target": "air.return", "how": "Hold the air thermometer [5]. Left-click a probe on the return grille, then one on a supply register."},
	"ms_dt": {"target": "air.return", "how": "Hold the air thermometer [5]. Probe the indoor intake, then the discharge louver."},
	"temp_rise": {"target": "air.return", "how": "Hold the air thermometer [5]. Probe the return grille, then a supply register."},
	"hp_rise": {"target": "air.return", "how": "Hold the air thermometer [5]. Probe the return grille, then a supply register."},
	"fan_amps": {"target": "wire.fan", "how": "Hold the clamp meter [3] and left-click the fan lead with the system running."},
	"comp_amps": {"target": "wire.comp_common", "how": "Hold the clamp meter [3] and left-click the compressor common wire while it runs."},
	"cap_test": {"target": "cap.C", "how": "Kill power and discharge the capacitor. Multimeter [2] on µF: left-click one terminal, right-click the other."},
	"superheat": {"target": "port.suction", "how": "Hold the gauges [4]. Left-click the suction port, then the liquid port, with the system running."},
	"subcooling": {"target": "port.suction", "how": "Hold the gauges [4]. Left-click the suction port, then the liquid port, with the system running."},
	"flame_ua": {"target": "flame.rod", "how": "Multimeter [2], press [R] for µA. Left-click the flame rod, right-click the board's FS terminal."},
	"comm_dc": {"target": "msi.S2", "how": "Multimeter [2] on DC volts. Left-click S2, right-click S3 at the indoor unit."},
	"box_temp": {"target": "", "how": "Let the box pull down and watch the controller. It has to hold under 38 °F."},
	"sight_glass": {"target": "", "how": "Run the system and look through the sight glass on the liquid line."},
}

var runner: JobRunner
var player                      ## The Player node (untyped: it has the tool belt and target).
var _root: Control
var _way: Control              ## Full-screen layer that draws the waypoint.
var _card: PanelContainer
var _tool_box: PanelContainer
var _font: SystemFont
var _steps: Array = []
var _index := 0
var _tutorial := false
var _flags := {}               ## Latched facts from the event bus, e.g. "thermostat" once opened.
var _ui_open := false
var _said := -1                ## Step index whose radio line was last sent.
var _sig := ""
var _target_hs: Hotspot
var _wp := {}                  ## Waypoint state for _draw_waypoint.
var _tool_index := -2          ## Tool shown in the switch hint (-1 = none).
var _revealed := false         ## Generic calls: the fix steps show only after a correct diagnosis or a hint.
var _reads := 0                ## Readings taken so far this call (any meter).


func _ready() -> void:
	runner = get_tree().get_first_node_in_group("job_runner") as JobRunner
	player = get_tree().get_first_node_in_group("player")
	if runner == null or player == null:
		set_process(false)
		return
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "DejaVu Sans"])
	var theme := Theme.new()
	theme.default_font = _font
	theme.default_font_size = 15
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = theme
	add_child(_root)
	_way = Control.new()
	_way.set_anchors_preset(Control.PRESET_FULL_RECT)
	_way.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_way.draw.connect(_draw_waypoint)
	_root.add_child(_way)
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", _panel_style())
	_card.position = Vector2(24, 24)
	_card.custom_minimum_size = Vector2(380, 0)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_card)
	_tool_box = PanelContainer.new()
	_tool_box.add_theme_stylebox_override("panel", _panel_style())
	_tool_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tool_box.visible = false
	_root.add_child(_tool_box)

	var job: JobDef = runner.job
	_tutorial = job.id == TUTORIAL_JOB and not GameState.completed.has(job.id) and not tutorial_skipped
	_revealed = _is_revealed()
	_steps = _tutorial_steps() if _tutorial else _generic_steps()
	_advance()
	Events.open_overlay.connect(_on_overlay)
	Events.overlay_changed.connect(func(open: bool) -> void: _ui_open = open)
	Events.toast.connect(_on_toast)
	Events.reading_taken.connect(_on_reading)
	if _tutorial:
		get_tree().create_timer(5.0).timeout.connect(_announce_current)


func _process(_delta: float) -> void:
	if runner.done:
		_card.visible = false
		_tool_box.visible = false
		_way.visible = false
		set_process(false)
		return
	_check_phase()
	_advance()
	_card.visible = not _ui_open
	_way.visible = not _ui_open
	_refresh_card()
	_update_waypoint()
	_update_tool_hint()
	_way.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if _tutorial and event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_F1:
		_skip_tutorial()
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ progress

## Steps are sequential: the current step is the first one not yet done. Done steps
## stay done, so the card never moves backwards.
func _advance() -> void:
	var moved := false
	while _index < _steps.size():
		var s: Dictionary = _steps[_index]
		if not (s.done as Callable).call():
			break
		_index += 1
		moved = true
	if moved:
		_announce_current()


## Ray's radio line for the current step, sent once per step.
func _announce_current() -> void:
	if _index >= _steps.size() or _index == _said:
		return
	_said = _index
	var ray: String = _steps[_index].ray
	if ray != "":
		Events.say(ray)


func _skip_tutorial() -> void:
	tutorial_skipped = true
	_tutorial = false
	_steps = _generic_steps()
	_index = 0
	_said = -1
	_sig = ""
	_advance()
	Events.notify("Tutorial skipped. The job steps are on the card.")


func _on_overlay(which: String) -> void:
	if which == "thermostat":
		_flags["thermostat"] = true


func _on_reading(_kind: String, _data: Dictionary) -> void:
	_reads += 1
	_flags["reading"] = true


func _on_toast(text: String) -> void:
	if text.begins_with("The filter is"):
		_flags["filter_inspected"] = true


# ------------------------------------------------------------------ steps

func _step(title: String, how: String, target: String, done: Callable, ray := "", where := "",
		dyn := Callable()) -> Dictionary:
	return {"title": title, "how": how, "target": target, "done": done, "ray": ray, "where": where, "dyn": dyn}


func _want_mode() -> String:
	return "heat" if runner.job.season == "heating" else "cool"


func _done_fix(id: String) -> Callable:
	return func() -> bool: return runner.fixes.has(id)


func _done_verify(id: String) -> Callable:
	return func() -> bool: return runner.verified.has(id)


func _done_diagnosis() -> Callable:
	return func() -> bool: return runner.diagnosis_choice >= 0


func _done_wrap() -> Callable:
	return func() -> bool: return runner.done


func _wrap_how() -> String:
	var probs := runner.closeout_problems()
	if probs.is_empty():
		return "Press [J] for the tablet, then choose Wrap up the job."
	return "Still open: %s." % probs[0]


## The fix is only named once the player has the cause right (or bought a hint).
func _is_revealed() -> bool:
	return runner.diagnosis_choice == runner.job.diagnosis_correct or runner.hints_shown > 0


## Rebuilds the steps when the reveal state changes.
func _check_phase() -> void:
	if _tutorial:
		return
	var rev := _is_revealed()
	if rev != _revealed:
		_revealed = rev
		_steps = _generic_steps()
		_index = 0
		_said = -1
		_sig = ""


## The main equipment for this call, where the investigation waypoints point (never the fault).
func _main_target() -> Array:
	var job: JobDef = runner.job
	if job.system == "walkin":
		return ["air.return", "Evaporator"]
	if job.system == "minisplit":
		return ["air.return", "Indoor unit"]
	if job.heat_source == "heat_pump" or job.season == "cooling":
		return ["cond.panel", "Outdoor unit"]
	return ["air.return", "Furnace"]


func _investigation_steps() -> Array:
	var job: JobDef = runner.job
	var main := _main_target()
	var what := "evaporator and condensing unit" if job.system == "walkin" else (
		"indoor and outdoor units" if job.system == "minisplit" else (
		"furnace" if job.heat_source != "heat_pump" and job.season != "cooling" else "outdoor unit and indoor coil"))
	var out: Array = []
	out.append(_step("Find out what's wrong",
		"Start at the %s. Take readings with your tools, and [E] opens panels." % what,
		main[0], _flag("reading"), "", main[1]))
	out.append(_step("Confirm it with readings",
		"Keep a meter on the %s while the system runs. Take a few more readings." % what,
		main[0], _reads_at_least(12), "", main[1]))
	out.append(_step("Choose the cause on the tablet",
		"", "", _done_diagnosis_correct(), "", "", Callable(self, "_diagnosis_how")))
	return out


func _reads_at_least(n: int) -> Callable:
	return func() -> bool: return _reads >= n


func _done_diagnosis_correct() -> Callable:
	return func() -> bool: return runner.diagnosis_choice == runner.job.diagnosis_correct


func _diagnosis_how() -> String:
	if runner.diagnosis_choice >= 0:
		return "That's not the cause. Ask Ray for a hint on the tablet [J] to get back on track."
	return "Open the tablet [J] and choose what's wrong."


func _generic_steps() -> Array:
	if not _is_revealed():
		return _investigation_steps()
	var job: JobDef = runner.job
	var out: Array = []
	for f in job.required_fixes:
		var help: Dictionary = FIX_HELP.get(f, {})
		out.append(_step(JobRunner.FIX_LABELS.get(f, f),
			help.get("how", "Work on it, then check the job notes on the tablet [J]."),
			help.get("target", ""), _done_fix(f)))
	for v in job.verify:
		var vhelp: Dictionary = VERIFY_HELP.get(v, {})
		out.append(_step(JobRunner.VERIFY_LABELS.get(v, v),
			vhelp.get("how", "Check the reading on the tablet [J] notes, with the system running."),
			vhelp.get("target", ""), _done_verify(v)))
	out.append(_step("Diagnose the problem", "Open the tablet [J] and choose what's wrong.", "", _done_diagnosis()))
	out.append(_step("Wrap up the job", "", "", _done_wrap(), "", "", Callable(self, "_wrap_how")))
	return out


func _tutorial_steps() -> Array:
	var out: Array = []
	out.append(_step("Walk inside",
		"Move with [W][A][S][D] and look with the mouse. [Shift] sprints, [Ctrl] crouches.",
		"tstat", _near("tstat", 3.5),
		"Morning. Walk in and I'll keep you company on the radio. WASD moves you, the mouse looks around. Ctrl crouches if you need to get under something.",
		"Thermostat"))
	out.append(_step("Check the thermostat",
		"Aim at the thermostat and press [E]. Read the mode and setpoint, then [Esc] to close it.",
		"tstat", _flag("thermostat"),
		"Customer's been on cool all day and still can't get under eighty. Start at the thermostat: what mode is it in, and what's the fan doing?",
		"Thermostat"))
	out.append(_step("Find the furnace and return grille",
		"Walk to the furnace. The return grille is where the filter lives, behind the grille.",
		"air.return", _near("air.return", 3.0),
		"Ice on the big line outside means the indoor coil is running below freezing. The usual cause is not enough air moving across it, and a clogged filter is the cheapest thing to check.",
		"Return grille"))
	out.append(_step("Inspect the filter",
		"Hands are on [1]. Aim at the grille and press [E]. Mouse wheel or [1] to [7] switches tools.",
		"air.return", _filter_seen(),
		"Hands are on 1. The mouse wheel or the number keys switch tools. R changes a meter's mode, you'll need that on later calls. Take a look at that filter.",
		"Return grille"))
	out.append(_step("Get a filter from the van",
		"Walk out to the van and press [E] at its back doors. Take a 16x25x1 filter.",
		"van.rear", _has_filter(),
		"Van's out front. Grab a 16x25x1 from the stock. Once it's in your pouch, we'll swap it.",
		"Van"))
	out.append(_step("Swap the filter",
		"Back at the furnace, aim at the return grille and press [E]. The old filter comes out.",
		"air.return", _done_fix("filter"),
		"Now the swap. That old filter is gray and matted, and the coil's been starving for air.",
		"Return grille"))
	out.append(_step("Thaw the coil: thermostat OFF, fan ON",
		"Press [E] on the thermostat. Set the mode to OFF and the fan to ON.",
		"tstat", _thermostat_is("off", "on"),
		"The coil's still a block of ice, and a new filter won't melt it on its own. Thermostat to OFF and fan ON, so house air blows across the coil and the compressor stays off.",
		"Thermostat"))
	out.append(_step("Let the ice melt",
		"Go look at the big insulated line outside. Wait until the ice is gone, a minute or two.",
		"pipe.suction", _coil_clear(),
		"Give it a minute or two. When the big line's clear, the coil's thawed.",
		"Suction line"))
	out.append(_step("Back to %s, fan AUTO" % _want_mode().to_upper(),
		"Press [E] on the thermostat. Set the mode to %s and the fan to AUTO." % _want_mode().to_upper(),
		"tstat", _thermostat_is(_want_mode(), "auto"),
		"Thawed. Put it back in %s with the fan on AUTO, and we'll measure a system that's running." % _want_mode().to_upper(),
		"Thermostat"))
	out.append(_step("Probe the return air",
		"Hold the air thermometer [5]. Aim at the return grille and left-click to place a probe.",
		"air.return", _probe_placed("air.return"),
		"Now the split. The air thermometer is on 5. Left-click places a probe, right-click pulls it. First one goes on the return grille.",
		"Return grille"))
	out.append(_step("Probe a supply register",
		"Aim at a supply register in the living room and left-click.",
		"air.supply", _probe_placed("air.supply"),
		"Other probe on a supply register in the living room.",
		"Supply register"))
	out.append(_step("Read the split",
		"Keep the thermometer in hand while it runs. Look for an 18 to 22 degree split (ΔT) in the readout, top right.",
		"", _done_verify("delta_t"),
		"A healthy split is 18 to 22 degrees. A small one means the coil isn't pulling heat out of the air. Give it a minute to settle."))
	out.append(_step("Diagnose on the tablet",
		"Press [J] to open the tablet and choose what's causing the ice and the warm house.",
		"", _done_diagnosis(),
		"Tablet's on J. Pick the cause your readings support. You get one answer, so make it count."))
	out.append(_step("Wrap up",
		"", "", _done_wrap(),
		"Put everything back: panels and doors, and the thermostat in %s with the fan on AUTO. Tab opens your notebook, and this call just added a page. Then wrap it up on the tablet." % _want_mode().to_upper(),
		"", Callable(self, "_wrap_how")))
	return out


## Completion checks for the tutorial. Each reads the game state without changing it.

func _hs(id: String) -> Hotspot:
	if id == "":
		return null
	for n in get_tree().get_nodes_in_group("hotspots"):
		var h := n as Hotspot
		if h and h.id == id and h.enabled and h.is_inside_tree():
			return h
	return null


func _near(id: String, meters: float) -> Callable:
	return func() -> bool:
		var h := _hs(id)
		return h != null and player.global_position.distance_to(h.global_position) < meters


func _flag(key: String) -> Callable:
	return func() -> bool: return _flags.has(key)


func _filter_seen() -> Callable:
	return func() -> bool:
		return _flags.has("filter_inspected") or player.has_part("filter_16x25") or runner.fixes.has("filter")


func _has_filter() -> Callable:
	return func() -> bool:
		return player.has_part("filter_16x25") or runner.fixes.has("filter")


func _thermostat_is(mode: String, fan: String) -> Callable:
	return func() -> bool:
		var sys: HvacSystem = runner.sys
		return sys.tstat_mode == mode and sys.tstat_fan == fan


func _coil_clear() -> Callable:
	return func() -> bool:
		return runner.sys.cycle.ice < 0.02


func _thermometer() -> Variant:
	for t in player.tools:
		if t is Thermometer:
			return t
	return null


func _probe_placed(id: String) -> Callable:
	return func() -> bool:
		var t: Variant = _thermometer()
		return t != null and t.points.has(id)


# ------------------------------------------------------------------ card

func _refresh_card() -> void:
	var total := _steps.size()
	var how := ""
	if _index < total:
		how = _how_text(_steps[_index])
	var sig := "%d|%d|%s|%s" % [_index, total, how, str(_tutorial)]
	if sig != _sig:
		_sig = sig
		_rebuild_card()


func _how_text(s: Dictionary) -> String:
	var dyn: Callable = s.dyn
	if dyn.is_valid():
		return String(dyn.call())
	return s.how


func _rebuild_card() -> void:
	_clear(_card)
	var total := _steps.size()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_card.add_child(box)

	var head := HBoxContainer.new()
	var title := _text(String(runner.job.title), 13, Color(OFFWHITE, 0.6))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var counter := "Step %d of %d" % [mini(_index + 1, total), total] if total > 0 else ""
	head.add_child(_text(counter, 13, Color(OFFWHITE, 0.6)))
	box.add_child(head)

	if _index >= total:
		box.add_child(_line("All steps done. Press [J] for the tablet and wrap up the job.", 16, OFFWHITE))
	else:
		for i in range(maxi(0, _index - 2), _index):
			box.add_child(_text("✓  " + String(_steps[i].title), 13, Color(OFFWHITE, 0.38)))
		var s: Dictionary = _steps[_index]
		box.add_child(_text(String(s.title), 18, AMBER))
		var how := _how_text(s)
		if how != "":
			box.add_child(_line(how, 15, OFFWHITE))
		var shown := 0
		for i in range(_index + 1, total):
			if shown == 3:
				break
			box.add_child(_text("·  " + String(_steps[i].title), 13, Color(OFFWHITE, 0.42)))
			shown += 1
		var more := total - _index - 1 - shown
		if more > 0:
			box.add_child(_text("+ %d more" % more, 13, Color(OFFWHITE, 0.42)))

	if _tutorial:
		var foot := _line("Skip tutorial [F1]", 12, Color(OFFWHITE, 0.5))
		box.add_child(foot)


func _tool_index_needed(h: Hotspot) -> int:
	var tools: Array = player.tools
	var cur: Tool = player.current_tool()
	var need := ""
	if h.has_kind("action"):
		need = String(h.get_action().get("tool", ""))
	if need != "" and cur.tool_id() != need:
		for i in tools.size():
			if tools[i].tool_id() == need:
				return i
		return -1
	if not (cur is HandTool) and cur.accepts(h):
		return -1
	if h.has_kind("action") and cur is HandTool:
		return -1  # E already works with hands
	for i in tools.size():
		if not (tools[i] is HandTool) and tools[i].accepts(h):
			return i
	return -1


# ------------------------------------------------------------------ tool hint

func _update_tool_hint() -> void:
	var idx := -1
	if not _ui_open:
		var h := _aimed_hotspot()
		if h:
			idx = _tool_index_needed(h)
	if idx < 0:
		_tool_box.visible = false
		_tool_index = -1
		return
	_tool_box.visible = true
	if idx != _tool_index:
		_tool_index = idx
		var tool_name: String = player.tools[idx].display_name()
		_clear(_tool_box)
		_tool_box.add_child(_line("Switch to %s [%d]" % [tool_name, idx + 1], 16, OFFWHITE))
	var c := get_viewport().get_visible_rect().size * 0.5
	_tool_box.position = Vector2(c.x - _tool_box.size.x * 0.5, c.y - 110.0)


## The hotspot under the crosshair, even one the held tool can't target (the player only
## targets things the held tool accepts).
func _aimed_hotspot() -> Hotspot:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return null
	var space := cam.get_world_3d().direct_space_state
	var from := cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from - cam.global_basis.z * AIM_REACH, 1 | Hotspot.LAYER)
	q.collide_with_areas = true
	q.exclude = [(player as CollisionObject3D).get_rid()]
	for i in 6:
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return null
		var h := hit.collider as Hotspot
		if h == null:
			return null  # a wall or a solid part is in the way
		if h.enabled:
			return h
		var ex := q.exclude
		ex.append(hit.rid)
		q.exclude = ex
	return null


# ------------------------------------------------------------------ waypoint

func _update_waypoint() -> void:
	var s: Dictionary = _steps[_index] if _index < _steps.size() else {}
	var hid: String = s.get("target", "")
	if hid == "":
		_wp = {}
		return
	if _target_hs == null or not is_instance_valid(_target_hs) or not _target_hs.enabled or _target_hs.id != hid:
		_target_hs = _hs(hid)
	_wp = _compute_waypoint(_target_hs, String(s.get("where", "")))


func _compute_waypoint(h: Hotspot, where: String) -> Dictionary:
	var cam := get_viewport().get_camera_3d()
	if cam == null or h == null:
		return {}
	var world := h.global_position
	var from := cam.global_position
	var dist := from.distance_to(world)
	var to_target := (world - from).normalized()
	var facing := -cam.global_basis.z
	if dist < WAYPOINT_HIDE_M and (facing.dot(to_target) > 0.85 or player.target == h):
		return {}
	var vp := get_viewport().get_visible_rect().size
	var c := vp * 0.5
	var local := cam.global_transform.affine_inverse() * world
	var off := false
	var sp: Vector2
	if local.z > 0.0:
		# Behind the camera: point toward it along the screen plane.
		off = true
		var d := Vector2(local.x, -local.y)
		if d.length() < 0.001:
			d = Vector2(0, 1)
		sp = c + d.normalized() * 2000.0
	else:
		sp = cam.unproject_position(world)
		off = sp.x < EDGE or sp.y < EDGE or sp.x > vp.x - EDGE or sp.y > vp.y - EDGE
	var dir := Vector2.DOWN
	if off:
		var v := sp - c
		if v.length() < 0.001:
			off = false
		else:
			dir = v.normalized()
			var half := c - Vector2(EDGE, EDGE)
			var k := INF
			if absf(dir.x) > 0.0001:
				k = minf(k, half.x / absf(dir.x))
			if absf(dir.y) > 0.0001:
				k = minf(k, half.y / absf(dir.y))
			sp = c + dir * k
	var label := where if where != "" else h.label
	return {"pos": sp, "off": off, "dir": dir, "dist": dist, "text": label}


func _draw_waypoint() -> void:
	if _wp.is_empty():
		return
	var p: Vector2 = _wp.pos
	var dir: Vector2 = _wp.dir
	var text := "%s  %.1f m" % [_wp.text, _wp.dist]
	var ts := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
	if not _wp.off:
		var r := 8.0
		var pts := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
		_way.draw_colored_polygon(pts, AMBER)
		_way.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0, 0, 0, 0.85), 1.5)
		_draw_tag(p + Vector2(0, -r - 14.0 - ts.y * 0.5), text, ts)
	else:
		# Arrow at the screen edge, label just inside it (centered along the edge direction).
		var perp := Vector2(-dir.y, dir.x)
		var base := p - dir * 6.0
		_way.draw_colored_polygon(PackedVector2Array([p + dir * 10.0, base + perp * 8.0, base - perp * 8.0]), AMBER)
		var reach := absf(dir.x) * ts.x * 0.5 + absf(dir.y) * ts.y * 0.5
		_draw_tag(p - dir * (26.0 + reach), text, ts)


## Draws a label box centered on `center`.
func _draw_tag(center: Vector2, text: String, ts: Vector2) -> void:
	var box := ts + Vector2(14, 8)
	_way.draw_rect(Rect2(center - box * 0.5, box), GRAPHITE)
	var origin := center - ts * 0.5 + Vector2(0, ts.y * 0.78)
	_way.draw_string(_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, OFFWHITE)


# ------------------------------------------------------------------ building blocks

func _panel_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = GRAPHITE
	s.set_corner_radius_all(4)
	s.set_content_margin_all(12)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.border_color = Color(1, 1, 1, 0.06)
	s.set_border_width_all(1)
	return s


func _badge_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.13, 0.11, 0.06, 0.95)
	s.set_corner_radius_all(4)
	s.set_border_width_all(1)
	s.border_color = AMBER
	s.content_margin_left = 6
	s.content_margin_right = 6
	s.content_margin_top = 0
	s.content_margin_bottom = 1
	return s


func _text(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _badge(key: String, size: int) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _badge_style())
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(_text(key, size - 1, AMBER))
	return p


## Wrapping line of words and boxed key badges. "[E]" in the text becomes a badge.
func _line(text: String, size: int, color: Color) -> Control:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 5)
	flow.add_theme_constant_override("v_separation", 4)
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Break into words and badges, then keep each badge glued to the word after it
	# (so "[J]." never wraps with the badge alone on a line).
	var tokens: Array = []
	for part in _split_badges(text):
		if part.key:
			tokens.append({"t": part.t, "key": true})
		else:
			for word in String(part.t).split(" ", false):
				tokens.append({"t": word, "key": false})
	var i := 0
	while i < tokens.size():
		var tok: Dictionary = tokens[i]
		if tok.key:
			var group := HBoxContainer.new()
			group.add_theme_constant_override("separation", 4)
			group.mouse_filter = Control.MOUSE_FILTER_IGNORE
			group.add_child(_badge(tok.t, size))
			if i + 1 < tokens.size() and not tokens[i + 1].key:
				i += 1
				group.add_child(_text(tokens[i].t, size, color))
			flow.add_child(group)
		else:
			flow.add_child(_text(tok.t, size, color))
		i += 1
	return flow


func _split_badges(text: String) -> Array:
	var out: Array = []
	var buf := ""
	var i := 0
	while i < text.length():
		var ch := text.substr(i, 1)
		if ch == "[":
			var j := text.find("]", i)
			if j > i:
				if buf != "":
					out.append({"t": buf, "key": false})
					buf = ""
				out.append({"t": text.substr(i + 1, j - i - 1), "key": true})
				i = j + 1
				continue
		buf += ch
		i += 1
	if buf != "":
		out.append({"t": buf, "key": false})
	return out


func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()
