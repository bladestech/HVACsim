extends Node3D
## Outdoor condenser, its wall disconnect and line set: hotspots, visuals and sound.
## All positions are in sculta coordinates (see art_src/models/condenser_basic.sculta).

const MODEL := preload("res://assets/models/condenser_basic.glb")
const MODEL_HP := preload("res://assets/models/condenser_heatpump.glb")
const NO_COLLISION := ["fan", "grille_bars", "capacitor_terminals", "contactor_screws", "cap_strap",
	"line_suction", "line_liquid", "whip", "rating_label", "valve_liquid", "valve_suction",
	"capacitor", "contactor", "control_plate", "disconnect_pullout", "reversing_valve", "reversing_valve_coil",
	"defrost_board", "defrost_sensor", "defrost_sensor_lead", "coil_frost", "accumulator"]
const PANEL_OFFSET := Vector3(-0.47, -0.23, -0.38)      # where the removed panel leans (sculta)
const PULLOUT_OFFSET := Vector3(-0.745, -0.12, -0.355)  # pulled disconnect sits on top of the unit

var sys: SplitSystem
var _model: Node3D
var _bodies: Dictionary
var _fan: Node3D
var _compressor: Node3D
var _panel: Node3D
var _pullout: Node3D
var _panel_hs: Hotspot
var _pullout_hs: Hotspot
var _suction_mat: StandardMaterial3D
var _fan_speed := 0.0
var _audio: AudioStreamPlayer3D
var _playback: AudioStreamGeneratorPlayback
var _phase := 0.0
var _noise := 0.0
var _click := 0.0
var _last_contactor := false
var _frost_mat: StandardMaterial3D
var _steam: CPUParticles3D


func _ready() -> void:
	sys = SystemHost.find(self).system as SplitSystem
	_model = (MODEL_HP if sys and sys.is_heat_pump() else MODEL).instantiate()
	add_child(_model)
	Materials.apply(_model)
	_bodies = Sc.add_collision(_model, NO_COLLISION)
	if sys == null:
		# Today's job is on another system: this unit is just part of the scenery.
		set_process(false)
		return
	_fan = _model.get_node("fan")
	_compressor = _model.get_node("compressor")
	_panel = _model.get_node("service_panel")
	_pullout = _model.get_node("disconnect_pullout")
	var line: MeshInstance3D = _model.get_node("line_suction")
	_suction_mat = StandardMaterial3D.new()
	_suction_mat.albedo_color = Color(0.05, 0.05, 0.05)
	_suction_mat.roughness = 0.85
	line.material_override = _suction_mat
	_build_hotspots()
	if sys.is_heat_pump():
		_build_heat_pump()
	_build_audio()


func _build_hotspots() -> void:
	var e := PackedStringArray(["electric"])
	# Contactor: line terminals on top, load terminals below, coil terminals on the sides.
	Hotspot.make(self, "cont.L1", "Contactor L1 (line side)", e, Sc.v(0.275, -0.338, 0.67), 0.011)
	Hotspot.make(self, "cont.L2", "Contactor L2 (line side)", e, Sc.v(0.305, -0.338, 0.67), 0.011)
	Hotspot.make(self, "cont.T1", "Contactor T1 (load side)", e, Sc.v(0.275, -0.338, 0.61), 0.011)
	Hotspot.make(self, "cont.T2", "Contactor T2 (load side)", e, Sc.v(0.305, -0.338, 0.61), 0.011)
	Hotspot.make(self, "cont.coil_1", "Contactor coil (Y)", e, Sc.v(0.256, -0.322, 0.64), 0.01)
	Hotspot.make(self, "cont.coil_2", "Contactor coil (C)", e, Sc.v(0.324, -0.322, 0.64), 0.01)
	Hotspot.make(self, "cap.HERM", "Capacitor HERM terminal", e, Sc.v(0.144, -0.322, 0.632), 0.009)
	Hotspot.make(self, "cap.C", "Capacitor C (common) terminal", e, Sc.v(0.16, -0.322, 0.632), 0.009)
	Hotspot.make(self, "cap.FAN", "Capacitor FAN terminal", e, Sc.v(0.176, -0.322, 0.632), 0.009)
	Hotspot.make(self, "cond.cabinet", "Ground (cabinet)", e, Sc.v(0.115, -0.297, 0.70), 0.012)
	Hotspot.make(self, "disc.line_L1", "Disconnect line L1 (from house)", e, Sc.v(0.955, 0.28, 1.34), 0.012)
	Hotspot.make(self, "disc.line_L2", "Disconnect line L2 (from house)", e, Sc.v(0.955, 0.36, 1.34), 0.012)
	Hotspot.make(self, "disc.load_L1", "Disconnect load L1 (to unit)", e, Sc.v(0.955, 0.28, 1.17), 0.012)
	Hotspot.make(self, "disc.load_L2", "Disconnect load L2 (to unit)", e, Sc.v(0.955, 0.36, 1.17), 0.012)

	var w := PackedStringArray(["wire"])
	Hotspot.make(self, "wire.cond_L1", "Line wire to contactor L1", w, Sc.v(0.27, -0.33, 0.715), 0.016)
	Hotspot.make(self, "wire.comp_common", "Compressor common wire (T1)", w, Sc.v(0.275, -0.33, 0.572), 0.016)
	Hotspot.make(self, "wire.fan", "Fan motor lead (FAN)", w, Sc.v(0.19, -0.33, 0.665), 0.014)
	Hotspot.make(self, "wire.Y", "Low-voltage Y wire", w, Sc.v(0.335, -0.33, 0.705), 0.012)

	var port_action := func(port: String) -> Callable:
		return func() -> Dictionary:
			return {"text": "Tighten valve core", "tool": "screwdriver",
				"do": func() -> void: _tighten_core(port)}
	var ps := Hotspot.make(self, "port.suction", "Suction service port (large line)",
		PackedStringArray(["port", "action"]), Sc.v(0.425, -0.16, 0.155), 0.018)
	ps.action = port_action.call("port.suction_core")
	var pl := Hotspot.make(self, "port.liquid", "Liquid service port (small line)",
		PackedStringArray(["port", "action"]), Sc.v(0.42, -0.26, 0.225), 0.016)
	pl.action = port_action.call("port.liquid_core")

	Hotspot.make(self, "pipe.suction", "Suction line (insulated)", PackedStringArray(["pipe"]), Sc.v(0.62, -0.16, 0.12), 0.03)
	Hotspot.make(self, "pipe.liquid", "Liquid line (copper)", PackedStringArray(["pipe"]), Sc.v(0.62, -0.26, 0.20), 0.022)

	_panel_hs = Hotspot.make(self, "cond.panel", "Service panel", PackedStringArray(["action"]),
		Sc.v(0.22, -0.392, 0.56), Vector3(0.24, 0.36, 0.03))
	_panel_hs.action = func() -> Dictionary:
		var on := sys.condenser_panel_on
		return {"text": "Remove service panel" if on else "Reinstall service panel", "tool": "screwdriver",
			"do": func() -> void: _set_panel(not on)}

	_pullout_hs = Hotspot.make(self, "disc.pullout", "Disconnect pull-out", PackedStringArray(["action"]),
		Sc.v(0.94, 0.32, 1.28), 0.05)
	_pullout_hs.action = func() -> Dictionary:
		var on := sys.disconnect_on
		return {"text": "Pull the disconnect (power OFF)" if on else "Insert the disconnect (power ON)", "tool": "",
			"do": func() -> void: _set_disconnect(not on)}

	var cap_hs := Hotspot.make(self, "cap.body", "Dual run capacitor (label: 45/5 µF 440 V)",
		PackedStringArray(["action"]), Sc.v(0.16, -0.356, 0.55), 0.022)
	cap_hs.action = _capacitor_action

	var cont_hs := Hotspot.make(self, "cont.body", "Contactor (30 A, 24 V coil)", PackedStringArray(["action"]),
		Sc.v(0.29, -0.345, 0.64), 0.02)
	cont_hs.action = func() -> Dictionary:
		var player := get_tree().get_first_node_in_group("player")
		if player and player.has_part("contactor_30a"):
			return {"text": "Replace the contactor", "tool": "screwdriver",
				"do": func() -> void:
					if sys.replace_contactor() == "":
						player.use_part("contactor_30a")
						Events.notify("Wires labeled, old contactor out, new one in. Same terminals, same places.")}
		return {"text": "Inspect the contactor", "tool": "",
			"do": func() -> void:
				if sys.contactor_closed:
					Events.notify("The contactor is pulled in: the plunger is down.")
				elif sys.call_y and sys.transformer_on():
					Events.notify("The thermostat is calling, but the contactor plunger hasn't moved.")
				else:
					Events.notify("The contactor is open. Nothing is calling for it right now.")}

	for leak in [["port.suction_core", Sc.v(0.425, -0.16, 0.16)], ["port.liquid_core", Sc.v(0.42, -0.26, 0.23)],
			["joint.suction", Sc.v(0.70, -0.16, 0.12)], ["joint.liquid", Sc.v(0.68, -0.26, 0.20)]]:
		var m := Marker3D.new()
		m.position = leak[1]
		m.set_meta("leak_id", leak[0])
		m.add_to_group("leak_points")
		add_child(m)

	# Brazed joints where the line set meets the unit's stub tubes.
	for j in [["joint.suction", "Brazed joint, suction line", Sc.v(0.70, -0.16, 0.12)],
			["joint.liquid", "Brazed joint, liquid line", Sc.v(0.68, -0.26, 0.20)]]:
		var jh := Hotspot.make(self, j[0], j[1], PackedStringArray(["action"]), j[2], 0.02)
		jh.action = _braze_action.bind(String(j[0]))


func _braze_action(point: String) -> Dictionary:
	if not sys.leaks.has(point):
		return {"text": "Inspect the joint", "tool": "",
			"do": func() -> void: Events.notify("Clean silver fillet all the way around. No oil stain, no green crust.")}
	if not GameState.owns("torch_kit"):
		return {"text": "Inspect the joint", "tool": "",
			"do": func() -> void: Events.notify("An oily, dirty ring around the joint. Oil travels with refrigerant, so oil stains mark leaks.")}
	var n2 := GameState.owns("nitrogen")
	return {"text": "Braze the joint" + (" (nitrogen flowing)" if n2 else " (no nitrogen)"), "tool": "",
		"do": func() -> void:
			var r := sys.braze_joint(point, n2)
			if r == "pressurized":
				Events.notify("Not with refrigerant in it. Heat on a charged line blows molten filler out of the joint and breaks the refrigerant down into toxic acid fumes. Recover first.")
			elif r == "":
				var player := get_tree().get_first_node_in_group("player")
				if player:
					player.use_part("brazing_rod")
				Events.notify("Joint cleaned with emery cloth and brazed: the 15% silver rod flowed in a full fillet." + (" Nitrogen sweeping through at 3 SCFH." if n2 else ""))}


## Heat pump extras: reversing valve coil, defrost board and its coil sensor, frost and steam.
func _build_heat_pump() -> void:
	var e := PackedStringArray(["electric"])
	Hotspot.make(self, "rv.1", "Reversing valve coil lead 1", e, Sc.v(0.145, -0.15, 0.405), 0.008)
	Hotspot.make(self, "rv.2", "Reversing valve coil lead 2", e, Sc.v(0.165, -0.15, 0.405), 0.008)
	Hotspot.make(self, "dfs.1", "Defrost sensor plug pin 1", e, Sc.v(0.27, -0.325, 0.49), 0.007)
	Hotspot.make(self, "dfs.2", "Defrost sensor plug pin 2", e, Sc.v(0.285, -0.325, 0.49), 0.007)
	var test := Hotspot.make(self, "dfb.test", "Defrost board TEST pins", PackedStringArray(["action"]),
		Sc.v(0.24, -0.325, 0.525), 0.012)
	test.action = func() -> Dictionary:
		return {"text": "Short the TEST pins (force defrost)", "tool": "screwdriver",
			"do": func() -> void: _force_defrost()}
	var plug := Hotspot.make(self, "dfs.body", "Defrost sensor plug (sensor is clipped to the coil)",
		PackedStringArray(["action"]), Sc.v(0.278, -0.33, 0.475), 0.014)
	plug.action = func() -> Dictionary:
		var player := get_tree().get_first_node_in_group("player")
		if player and player.has_part("defrost_sensor"):
			return {"text": "Replace the defrost sensor", "tool": "",
				"do": func() -> void:
					if sys.replace_defrost_sensor() == "":
						player.use_part("defrost_sensor")
						Events.notify("New sensor clipped to the same return bend, plugged into the board.")}
		return {"text": "Inspect the defrost sensor", "tool": "",
			"do": func() -> void: Events.notify("A small thermistor clipped to a coil return bend low on the coil. Test it in ohms, unplugged.")}

	var frost: MeshInstance3D = _model.get_node_or_null("coil_frost")
	if frost:
		_frost_mat = StandardMaterial3D.new()
		_frost_mat.albedo_color = Color(0.92, 0.95, 0.98, 0.0)
		_frost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_frost_mat.roughness = 0.6
		frost.material_override = _frost_mat
	_steam = CPUParticles3D.new()
	_steam.position = Sc.v(0, 0, 0.6)
	_steam.amount = 60
	_steam.lifetime = 2.5
	_steam.emitting = false
	_steam.direction = Vector3.UP
	_steam.spread = 25.0
	_steam.initial_velocity_min = 0.3
	_steam.initial_velocity_max = 0.7
	_steam.gravity = Vector3(0, 0.1, 0)
	_steam.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_steam.emission_box_extents = Vector3(0.35, 0.3, 0.35)
	_steam.scale_amount_min = 0.6
	_steam.scale_amount_max = 1.4
	var qm := QuadMesh.new()
	qm.size = Vector2(0.25, 0.25)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(1, 1, 1, 0.18)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qm.material = sm
	_steam.mesh = qm
	add_child(_steam)


func _force_defrost() -> void:
	var r := sys.force_defrost()
	if r == "":
		Events.notify("Click. The reversing valve shifts with a whoosh and the outdoor fan stops.")
	elif r == "not_heating":
		Events.notify("Nothing happens. The board only forces a defrost while it's running in heat.")
	else:
		Events.notify("Nothing happens.")


func _capacitor_action() -> Dictionary:
	if sys.cap_stored_v > 50.0 and not sys.line_power():
		return {"text": "Discharge capacitor (insulated screwdriver)", "tool": "screwdriver",
			"do": func() -> void:
				sys.discharge_capacitor()
				Events.notify("Capacitor discharged: a spark and a snap.")}
	var player := get_tree().get_first_node_in_group("player")
	var part := ""
	if player:
		for p in ["cap_45_5", "cap_40_5", "cap_35_5"]:
			if player.has_part(p):
				part = p
				break
	if part == "":
		return {"text": "Replace capacitor (no capacitor in your pouch: check the van)", "tool": "",
			"do": func() -> void: Events.notify("You need a replacement capacitor from the van.")}
	var info: Dictionary = GameState.PARTS[part]
	return {"text": "Replace capacitor with %s" % info.name, "tool": "",
		"do": func() -> void:
			var r := sys.replace_capacitor(info.herm, info.fan)
			if r == "":
				player.use_part(part)
				Events.notify("Installed %s." % info.name)}


func _tighten_core(core_id: String) -> void:
	if sys.repair_leak(core_id) == "":
		Events.notify("You snug the valve core a quarter turn. The hiss stops.")
	else:
		Events.notify("The valve core is already snug.")


func _set_panel(on: bool) -> void:
	sys.condenser_panel_on = on
	Sc.set_body_enabled(_bodies.get("service_panel"), on)
	var off := Vector3.ZERO if on else Sc.v(PANEL_OFFSET.x, PANEL_OFFSET.y, PANEL_OFFSET.z)
	_panel.position = off
	_panel_hs.position = Sc.v(0.22, -0.392, 0.56) + off
	Events.notify("Service panel " + ("reinstalled." if on else "removed. Mind the live terminals."))


func _set_disconnect(on: bool) -> void:
	sys.disconnect_on = on
	var off := Vector3.ZERO if on else Sc.v(PULLOUT_OFFSET.x, PULLOUT_OFFSET.y, PULLOUT_OFFSET.z)
	_pullout.position = off
	_pullout_hs.position = Sc.v(0.94, 0.32, 1.28) + off
	Events.notify("Disconnect " + ("inserted: unit has power." if on else "pulled: condenser power is off. Verify with your meter."))


func _process(delta: float) -> void:
	# Fan spins up and coasts down. A stalled fan just twitches.
	var target := 22.0 if sys.fan_running else 0.0
	_fan_speed = move_toward(_fan_speed, target, delta * (9.0 if target > _fan_speed else 4.0))
	_fan.rotate_y(-_fan_speed * delta)
	if sys.fan_stalled:
		_fan.rotation.y += randf_range(-0.01, 0.01)
	_compressor.position = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * 0.0015 if sys.compressor_stalled else Vector3.ZERO
	# Frost on the suction line.
	var ice := sys.cycle.ice
	_suction_mat.albedo_color = Color(0.05, 0.05, 0.05).lerp(Color(0.88, 0.92, 0.95), clampf(ice * 1.6, 0.0, 1.0))
	_suction_mat.roughness = lerpf(0.85, 0.45, ice)
	if _frost_mat:
		_frost_mat.albedo_color.a = clampf(sys.cycle.outdoor_frost * 1.1, 0.0, 0.95)
	if _steam:
		_steam.emitting = sys.defrosting and sys.cycle.outdoor_frost > 0.02
	if sys.contactor_closed != _last_contactor:
		_last_contactor = sys.contactor_closed
		_click = 0.05
	_fill_audio()


func _build_audio() -> void:
	_audio = AudioStreamPlayer3D.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050
	gen.buffer_length = 0.15
	_audio.stream = gen
	_audio.unit_size = 4.0
	_audio.max_distance = 30.0
	_audio.position = Sc.v(0, 0, 0.5)
	add_child(_audio)
	_audio.play()
	_playback = _audio.get_stream_playback()


func _fill_audio() -> void:
	if _playback == null:
		return
	var rate := 22050.0
	var comp := 0.22 if sys.compressor_running else 0.0
	var stall := 0.45 if (sys.compressor_stalled or sys.fan_stalled) else 0.0
	var fan := clampf(_fan_speed / 22.0, 0.0, 1.0) * 0.18
	var n := _playback.get_frames_available()
	for i in n:
		_phase += 1.0 / rate
		var s := comp * (sin(TAU * 120.0 * _phase) * 0.6 + sin(TAU * 240.0 * _phase) * 0.25 + sin(TAU * 360.0 * _phase) * 0.1)
		if stall > 0.0:
			s += stall * clampf(sin(TAU * 120.0 * _phase) * 3.0, -1.0, 1.0) * 0.4
		_noise = lerpf(_noise, randf_range(-1.0, 1.0), 0.08)
		s += fan * _noise * 2.0
		if _click > 0.0:
			s += randf_range(-0.8, 0.8)
			_click -= 1.0 / rate
		_playback.push_frame(Vector2(s, s))
