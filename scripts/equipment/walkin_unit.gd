extends Node3D
## Restaurant walk-in cooler: the box, the unit cooler on its ceiling, the condensing unit on
## its roof (reached from the rolling platform), the controller and the defrost time clock.
## Positions are in walkin_cooler.glb's own space (Godot axes): box x 0..2.44, y 0..2.4,
## z -3.05..0 with the door at z 0.

const MODEL := preload("res://assets/models/walkin_cooler.glb")
const NO_COLLISION := ["wic_strip_curtain", "wic_evap_fan_1", "wic_evap_fan_2", "wic_evap_fans", "wic_cond_fan",
	"wic_tstat_screen", "wic_cu_cap", "wic_cu_contactor", "wic_sight_glass", "wic_service_valves",
	"wic_lineset", "wic_drain_line", "wic_thermometer", "wic_stock", "wic_defrost_timer_dial",
	"wic_disconnect_handle", "wic_door"]

var sys: WalkInCooler
var _model: Node3D
var _fan1: Node3D
var _fan2: Node3D
var _cond_fan: Node3D
var _dial: Node3D
var _disconnect_handle: Node3D
var _panel: Node3D
var _panel_home: Vector3
var _coil_mat: StandardMaterial3D
var _cond_mat: StandardMaterial3D
var _screen: Label3D
var _panel_hs: Array[Hotspot] = []
var _cond_speed := 0.0
var _evap_speed := 0.0


func _ready() -> void:
	sys = SystemHost.find(self).system as WalkInCooler
	_model = MODEL.instantiate()
	add_child(_model)
	Materials.apply(_model)
	Sc.add_collision(_model, NO_COLLISION)
	_prop_door_open()
	if sys == null:
		set_process(false)
		return
	_fan1 = _model.get_node_or_null("wic_evap_fan_1")
	_fan2 = _model.get_node_or_null("wic_evap_fan_2")
	_cond_fan = _model.get_node_or_null("wic_cond_fan")
	_dial = _model.get_node_or_null("wic_defrost_timer_dial")
	_disconnect_handle = _model.get_node_or_null("wic_disconnect_handle")
	_panel = _model.get_node_or_null("wic_cu_panel")
	if _panel:
		_panel_home = _panel.position
	var coil := _model.get_node_or_null("wic_evap_coil") as MeshInstance3D
	if coil:
		_coil_mat = StandardMaterial3D.new()
		_coil_mat.roughness = 0.5
		_coil_mat.metallic = 0.4
		coil.material_override = _coil_mat
	var cc := _model.get_node_or_null("wic_cond_coil") as MeshInstance3D
	if cc:
		_cond_mat = StandardMaterial3D.new()
		_cond_mat.roughness = 0.8
		_cond_mat.metallic = 0.3
		cc.material_override = _cond_mat
	_screen = Label3D.new()
	_screen.position = Vector3(1.905, 1.48, 0.065)
	_screen.pixel_size = 0.0005
	_screen.font_size = 64
	_screen.modulate = Color(1.0, 0.35, 0.25)
	add_child(_screen)
	if _dial == null:
		# Older model without a time clock: a small stand-in box with a dial.
		_dial = _stand_in_timer()
	_build_hotspots()


## The box door is propped open for the call; it swings on its left edge.
func _prop_door_open() -> void:
	var door := _model.get_node_or_null("wic_door") as Node3D
	if door == null:
		return
	var hinge := Node3D.new()
	hinge.position = Vector3(0.63, 0, 0.0)
	_model.add_child(hinge)
	door.reparent(hinge, false)
	door.position -= hinge.position
	hinge.rotation_degrees.y = -100.0


func _stand_in_timer() -> Node3D:
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, 0.15, 0.08)
	box.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.55, 0.57, 0.58)
	m.metallic = 0.4
	box.material_override = m
	box.position = Vector3(2.32, 1.48, 0.04)
	add_child(box)
	var dial := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.045
	cm.bottom_radius = 0.045
	cm.height = 0.008
	dial.mesh = cm
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.9, 0.88, 0.8)
	dial.material_override = dm
	dial.rotation_degrees.x = 90.0
	var pivot := Node3D.new()
	pivot.position = Vector3(2.32, 1.48, 0.085)
	pivot.add_child(dial)
	add_child(pivot)
	var mark := MeshInstance3D.new()
	var mm := BoxMesh.new()
	mm.size = Vector3(0.006, 0.04, 0.004)
	mark.mesh = mm
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.8, 0.1, 0.1)
	mark.material_override = red
	mark.position = Vector3(0, 0.02, 0.006)
	pivot.add_child(mark)
	return pivot


func _player() -> Node:
	return get_tree().get_first_node_in_group("player")


func _build_hotspots() -> void:
	var e := PackedStringArray(["electric"])
	# --- Outside the box: controller, defrost clock, display ---
	var ctl := Hotspot.make(self, "wic.tstat", "Temperature controller (setpoint 36 °F)", PackedStringArray(["action"]),
		Vector3(1.93, 1.48, 0.08), Vector3(0.24, 0.13, 0.03))
	ctl.action = func() -> Dictionary:
		var on := sys.tstat_mode == "cool"
		return {"text": "Switch the controller off" if on else "Switch the controller back on", "tool": "",
			"do": func() -> void:
				sys.tstat_mode = "off" if on else "cool"
				Events.notify("Controller off. The condensing unit won't run." if on else "Controller on, setpoint 36 °F.")}
	var dtc := Hotspot.make(self, "wic.timer", "Defrost time clock", PackedStringArray(["action"]),
		Vector3(2.32, 1.48, 0.09), 0.07)
	dtc.action = _timer_action

	# --- Inside the box: unit cooler ---
	var sw := Hotspot.make(self, "wic.evap_switch", "Unit cooler service switch (fans)", PackedStringArray(["action"]),
		Vector3(0.72, 2.0, -2.5), 0.04)
	sw.action = func() -> Dictionary:
		var on := sys.evap_switch_on
		return {"text": "Switch the evaporator fans OFF" if on else "Switch the evaporator fans ON", "tool": "",
			"do": func() -> void:
				sys.evap_switch_on = not on
				Events.notify("Fans off. 120 V is off at the motors." if on else "Fans back on.")}
	for i in [1, 2]:
		var x: float = 1.0 if i == 1 else 1.46
		Hotspot.make(self, "efm%d.1" % i, "Fan motor %d lead (hot)" % i, e, Vector3(x - 0.05, 2.12, -2.42), 0.009)
		Hotspot.make(self, "efm%d.2" % i, "Fan motor %d lead (neutral)" % i, e, Vector3(x + 0.05, 2.12, -2.42), 0.009)
		Hotspot.make(self, "wire.evap_fan_%d" % i, "Fan motor %d lead wire" % i, PackedStringArray(["wire"]),
			Vector3(x, 2.2, -2.42), 0.012)
		var mh := Hotspot.make(self, "wic.fan%d" % i, "Evaporator fan motor %d" % i, PackedStringArray(["action"]),
			Vector3(x, 2.07, -2.44), 0.05)
		mh.action = _fan_action.bind(i)
	Hotspot.make(self, "air.return", "Air entering the evaporator coil", PackedStringArray(["air"]),
		Vector3(1.22, 2.07, -2.8), Vector3(0.8, 0.25, 0.04))
	Hotspot.make(self, "air.supply", "Air leaving the evaporator fans", PackedStringArray(["air"]),
		Vector3(1.22, 2.07, -2.33), Vector3(0.8, 0.25, 0.04))

	# --- On the roof: condensing unit ---
	var ph := Hotspot.make(self, "wic.cu_panel", "Condensing unit electrical cover", PackedStringArray(["action"]),
		Vector3(1.455, 2.66, -1.955), Vector3(0.47, 0.43, 0.03))
	ph.action = func() -> Dictionary:
		var on := sys.cu_panel_on
		return {"text": "Remove the electrical cover" if on else "Reinstall the electrical cover", "tool": "screwdriver",
			"do": func() -> void: _set_panel(not on)}
	for p in [["cu.L1", "Contactor L1 (line)", Vector3(1.35, 2.745, -2.03)], ["cu.L2", "Contactor L2 (line)", Vector3(1.40, 2.745, -2.03)],
			["cu.T1", "Contactor T1 (load)", Vector3(1.35, 2.635, -2.03)], ["cu.T2", "Contactor T2 (load)", Vector3(1.40, 2.635, -2.03)],
			["cu.coil_1", "Contactor coil", Vector3(1.325, 2.69, -2.03)], ["cu.coil_2", "Contactor coil (common)", Vector3(1.425, 2.69, -2.03)],
			["cap.HERM", "Run capacitor HERM", Vector3(1.55, 2.76, -2.06)], ["cap.C", "Run capacitor C", Vector3(1.58, 2.76, -2.06)],
			["hps.1", "High-pressure control terminal 1", Vector3(1.27, 2.8, -2.0)], ["hps.2", "High-pressure control terminal 2", Vector3(1.30, 2.8, -2.0)],
			["cu.cabinet", "Ground (cabinet)", Vector3(1.25, 2.52, -2.0)]]:
		_panel_hs.append(Hotspot.make(self, p[0], p[1], e, p[2], 0.009))
	var w := PackedStringArray(["wire"])
	_panel_hs.append(Hotspot.make(self, "wire.comp_common", "Compressor common wire", w, Vector3(1.35, 2.58, -2.03), 0.012))
	_panel_hs.append(Hotspot.make(self, "wire.cond_fan", "Condenser fan motor lead", w, Vector3(1.47, 2.58, -2.03), 0.012))
	_panel_hs.append(Hotspot.make(self, "wire.cu_L1", "Line wire L1", w, Vector3(1.35, 2.82, -2.03), 0.012))
	var cap := Hotspot.make(self, "wic.cap", "Run capacitor (35 µF 440 V)", PackedStringArray(["action"]),
		Vector3(1.565, 2.66, -2.07), 0.03)
	cap.action = func() -> Dictionary:
		if sys.cap_stored_v > 50.0 and not sys.line_power():
			return {"text": "Discharge the capacitor (insulated screwdriver)", "tool": "screwdriver",
				"do": func() -> void:
					sys.discharge_capacitor()
					Events.notify("Capacitor discharged.")}
		return {"text": "Inspect the capacitor", "tool": "",
			"do": func() -> void: Events.notify("No bulging, no oil. Test it in µF with the power off.")}
	_panel_hs.append(cap)

	var disc := Hotspot.make(self, "wic.disc", "Condensing unit disconnect", PackedStringArray(["action"]),
		Vector3(1.86, 2.62, -2.08), 0.06)
	disc.action = func() -> Dictionary:
		var on := sys.disconnect_on
		return {"text": "Pull the disconnect handle down (power OFF)" if on else "Push the disconnect handle up (power ON)", "tool": "",
			"do": func() -> void:
				sys.disconnect_on = not on
				Events.notify("Disconnect off. The unit and its controls are dead." if on else "Disconnect on.")}
	var coil := Hotspot.make(self, "wic.cond_coil", "Condenser coil", PackedStringArray(["action"]),
		Vector3(1.22, 2.66, -2.62), Vector3(0.9, 0.4, 0.03))
	coil.action = func() -> Dictionary:
		var player := _player()
		if player == null or not player.has_part("coil_cleaner"):
			return {"text": "Inspect the condenser coil", "tool": "",
				"do": func() -> void:
					Events.notify("Matted with grey grease and lint. You can't see light through the fins." if sys.cond_coil_dirt > 0.3 else "Fins are clean. You can see light through the coil.")}
		return {"text": "Clean the condenser coil (degreaser + brush)", "tool": "",
			"do": func() -> void:
				var r := sys.clean_condenser()
				if r == "power_on":
					Events.notify("Kill the disconnect first. That fan starts without warning.")
				else:
					player.use_part("coil_cleaner")
					Events.notify("Degreaser foamed into the fins, brushed and rinsed. Light comes through the coil again.")}
	var sg := Hotspot.make(self, "wic.sight", "Liquid line sight glass", PackedStringArray(["action"]),
		Vector3(1.665, 2.695, -2.295), 0.03)
	sg.action = func() -> Dictionary:
		return {"text": "Look into the sight glass", "tool": "",
			"do": func() -> void:
				Events.notify(sys.sight_glass())
				if sys.compressor_running:
					Events.reading_taken.emit("sight_glass", {"value": sys.cycle.sight_glass_bubbles})}
	Hotspot.make(self, "port.suction", "Suction service valve port", PackedStringArray(["port"]), Vector3(1.69, 2.56, -2.2), 0.016)
	Hotspot.make(self, "port.liquid", "Receiver king valve port", PackedStringArray(["port"]), Vector3(1.69, 2.6, -2.3), 0.016)
	Hotspot.make(self, "pipe.suction", "Suction line", PackedStringArray(["pipe"]), Vector3(1.8, 2.55, -2.22), 0.02)
	Hotspot.make(self, "pipe.liquid", "Liquid line", PackedStringArray(["pipe"]), Vector3(1.8, 2.7, -2.3), 0.016)
	_set_panel(sys.cu_panel_on)


func _timer_action() -> Dictionary:
	var player := _player()
	if not sys.defrost_timer_ok and player and player.has_part("defrost_timer"):
		return {"text": "Replace the defrost time clock", "tool": "screwdriver",
			"do": func() -> void:
				if sys.replace_defrost_timer() == "":
					player.use_part("defrost_timer")
					Events.notify("New clock wired in, time of day set, four defrost pins at 2, 8, 2 and 8.")}
	return {"text": "Turn the dial to a defrost pin", "tool": "",
		"do": func() -> void:
			var r := sys.advance_to_defrost()
			if r == "dead":
				Events.notify("You turn the dial and the contacts click... but the dial doesn't move on its own. Is the clock motor running?")
			else:
				Events.notify("Click. Defrost: the condensing unit drops out and the fans keep blowing box air over the coil.")}


func _fan_action(i: int) -> Dictionary:
	var player := _player()
	var ok := sys.evap_fan_1_ok if i == 1 else sys.evap_fan_2_ok
	if player and player.has_part("evap_fan_motor"):
		return {"text": "Replace fan motor %d" % i, "tool": "screwdriver",
			"do": func() -> void:
				if sys.replace_evap_fan(i) == "":
					player.use_part("evap_fan_motor")
					Events.notify("Blade off, motor out of its bracket, new one in, blade back on the shaft.")}
	return {"text": "Inspect fan motor %d" % i, "tool": "",
		"do": func() -> void:
			if not sys.evap_switch_on:
				Events.notify("Switched off. The blade spins freely by hand.")
			elif ok:
				Events.notify("Running. You can feel the air.")
			else:
				Events.notify("Not turning. The motor is warm, and the blade turns freely by hand.")}


func _set_panel(on: bool) -> void:
	sys.cu_panel_on = on
	if _panel:
		_panel.position = _panel_home if on else _panel_home + Vector3(0.6, -0.3, 0.25)
	for h in _panel_hs:
		h.enabled = not on


func _process(delta: float) -> void:
	_cond_speed = move_toward(_cond_speed, 30.0 if sys.cond_fan_running else 0.0, delta * 15.0)
	if _cond_fan:
		_cond_fan.rotate_z(_cond_speed * delta)
	var fans := sys.evap_switch_on
	_evap_speed = move_toward(_evap_speed, 35.0 if fans else 0.0, delta * 20.0)
	if _fan1 and sys.evap_fan_1_ok:
		_fan1.rotate_z(_evap_speed * delta)
	if _fan2 and sys.evap_fan_2_ok:
		_fan2.rotate_z(_evap_speed * delta)
	if _dial:
		_dial.rotation.z = -sys.dial_s / (24.0 * 3600.0) * TAU
	if _disconnect_handle:
		_disconnect_handle.position.y = 2.656 if sys.disconnect_on else 2.584
	if _coil_mat:
		_coil_mat.albedo_color = Color(0.72, 0.74, 0.76).lerp(Color(0.95, 0.97, 1.0), clampf(sys.cycle.ice * 1.3, 0.0, 1.0))
		_coil_mat.roughness = lerpf(0.4, 0.9, sys.cycle.ice)
	if _cond_mat:
		_cond_mat.albedo_color = Color(0.6, 0.62, 0.6).lerp(Color(0.32, 0.29, 0.24), sys.cond_coil_dirt)
	if sys.tstat_mode == "off" or not sys.line_power():
		_screen.text = "OFF" if sys.line_power() else ""
	else:
		_screen.text = ("dEF" if sys.defrosting else "%.0f" % sys.indoor_f)
