extends Node3D
## Ductless mini-split on the ranch house: indoor head on the back bedroom's east wall,
## outdoor unit outside that wall on a pad, line hide, disconnect and a remote in a holder.
## The same model (minisplit.glb) is instanced twice: once showing the head, once the outdoor
## unit. Hotspot positions are in each instance's own model space (Godot axes, meters).

const MODEL := preload("res://assets/models/minisplit.glb")
const HEAD_PARTS := ["ms_head", "ms_coil", "ms_display", "ms_filters", "ms_front_panel", "ms_louver", "ms_blower"]
const OUT_PARTS := ["ms_outdoor", "ms_outdoor_board", "ms_outdoor_grille", "ms_outdoor_panel",
	"ms_service_valves", "ms_outdoor_fan"]
const OUT_CENTER := Vector3(2.0, 0.0, 0.0)  ## Outdoor unit's center in model space.

var sys: MiniSplit
var _head: Node3D
var _out: Node3D
var _front_pivot: Node3D
var _louver: Node3D
var _blower: Node3D
var _fan: Node3D
var _out_panel: Node3D
var _panel_home: Vector3
var _display: Label3D
var _filters_mat: StandardMaterial3D
var _inside_hs: Array[Hotspot] = []   ## Under the front panel: filters, coil, terminals, sensor.
var _block_hs: Array[Hotspot] = []    ## Outdoor terminal block, behind the service cover.
var _fan_speed := 0.0
var _blink := 0.0


func _ready() -> void:
	sys = SystemHost.find(self).system as MiniSplit
	if sys == null:
		return
	# Head: on the bedroom's east wall (inner face x 11.794), facing west into the room.
	_head = Node3D.new()
	_head.name = "Head"
	_head.position = Sc.v(11.79, 7.6, 2.05)
	_head.rotation_degrees.y = -90.0
	add_child(_head)
	_head.add_child(_instance(HEAD_PARTS, Vector3.ZERO))
	# Outdoor unit: outside the same wall on a small pad, fan facing east.
	_out = Node3D.new()
	_out.name = "Outdoor"
	_out.position = Sc.v(12.33, 7.6, 0.1)
	_out.rotation_degrees.y = 90.0
	add_child(_out)
	_out.add_child(_instance(OUT_PARTS, -OUT_CENTER))
	_build_site_bits()
	_build_head_hotspots()
	_build_outdoor_hotspots()


func _instance(keep: Array, offset: Vector3) -> Node3D:
	var m: Node3D = MODEL.instantiate()
	m.position = offset
	for c in m.get_children():
		if not keep.has(String(c.name)):
			c.queue_free()
	Materials.apply(m)
	Sc.add_collision(m, ["ms_louver", "ms_blower", "ms_outdoor_fan", "ms_display", "ms_service_valves"])
	return m


func _part(root: Node3D, n: String) -> Node3D:
	return root.get_child(0).get_node_or_null(n)


## Pad, line hide, disconnect and the remote holder: simple shapes around the two units.
func _build_site_bits() -> void:
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.9, 0.9, 0.88)
	white.roughness = 0.6
	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.55, 0.57, 0.58)
	grey.metallic = 0.4
	grey.roughness = 0.5
	var concrete := StandardMaterial3D.new()
	concrete.albedo_color = Color(0.62, 0.61, 0.58)
	concrete.roughness = 0.9
	_box(Sc.v(12.33, 7.6, 0.05), Vector3(0.45, 0.1, 0.95), concrete)            # pad
	_box(Sc.v(12.06, 7.93, 1.2), Vector3(0.09, 2.0, 0.09), white)               # line hide up the wall
	_box(Sc.v(12.17, 7.93, 0.25), Vector3(0.2, 0.09, 0.09), white)              # elbow to the valves
	var disc := _box(Sc.v(12.05, 7.05, 1.25), Vector3(0.1, 0.26, 0.18), grey)   # disconnect
	disc.name = "Disconnect"
	_box(Sc.v(12.05, 7.05, 0.65), Vector3(0.03, 1.05, 0.03), grey)              # whip conduit
	var holder := _box(Sc.v(11.78, 7.0, 1.35), Vector3(0.03, 0.17, 0.07), white) # remote holder
	holder.name = "RemoteHolder"

	var dhs := Hotspot.make(self, "msd.pullout", "Mini-split disconnect pull-out", PackedStringArray(["action"]),
		Sc.v(12.11, 7.05, 1.25), 0.06)
	dhs.action = func() -> Dictionary:
		var on := sys.disconnect_on
		return {"text": "Pull the disconnect (power OFF)" if on else "Insert the disconnect (power ON)", "tool": "",
			"do": func() -> void:
				sys.disconnect_on = not on
				Events.notify("Disconnect pulled. Outdoor and indoor units are both dead now." if on else "Disconnect in. The head beeps as it powers up.")}
	var rhs := Hotspot.make(self, "msi.remote", "Remote control (in its wall holder)", PackedStringArray(["action"]),
		Sc.v(11.75, 7.0, 1.35), 0.06)
	rhs.action = func() -> Dictionary:
		return {"text": "Use the remote", "tool": "",
			"do": func() -> void: Events.open_overlay.emit("thermostat")}


func _box(pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	mi.add_child(body)
	return mi


func _build_head_hotspots() -> void:
	var root := _head.get_child(0) as Node3D
	# Front panel hinges along its top edge.
	var front := _part(_head, "ms_front_panel")
	_front_pivot = Node3D.new()
	_front_pivot.position = Vector3(0, 0.29, 0.2)
	root.add_child(_front_pivot)
	if front:
		front.reparent(_front_pivot, true)
	_louver = _part(_head, "ms_louver")
	_blower = _part(_head, "ms_blower")
	var filters := _part(_head, "ms_filters") as MeshInstance3D
	if filters:
		_filters_mat = StandardMaterial3D.new()
		_filters_mat.roughness = 0.95
		filters.material_override = _filters_mat

	_display = Label3D.new()
	_display.position = Vector3(0.345, 0.13, 0.216)
	_display.pixel_size = 0.0006
	_display.font_size = 48
	_display.modulate = Color(0.55, 0.85, 1.0)
	_display.outline_size = 0
	_display.no_depth_test = false
	_head.add_child(_display)

	var front_hs := Hotspot.make(_head, "msi.front", "Indoor unit front panel", PackedStringArray(["action"]),
		Vector3(0, 0.2, 0.215), Vector3(0.8, 0.17, 0.03))
	front_hs.action = func() -> Dictionary:
		var open := sys.front_panel_open
		return {"text": "Close the front panel" if open else "Lift the front panel", "tool": "",
			"do": func() -> void: _set_front(not open)}

	var fhs := Hotspot.make(_head, "msi.filters", "Mesh filters (slide out from the top)", PackedStringArray(["action"]),
		Vector3(0, 0.22, 0.176), Vector3(0.7, 0.1, 0.02))
	fhs.action = func() -> Dictionary:
		return {"text": "Slide out and wash the filters", "tool": "",
			"do": func() -> void:
				if sys.clean_filters() == "":
					Events.notify("Filters rinsed in the bathroom sink, shaken dry and slid back in.")}
	_inside_hs.append(fhs)
	var chs := Hotspot.make(_head, "msi.coil", "Indoor coil and blower wheel", PackedStringArray(["action"]),
		Vector3(-0.1, 0.17, 0.13), Vector3(0.5, 0.1, 0.04))
	chs.action = func() -> Dictionary:
		var player := get_tree().get_first_node_in_group("player")
		if player == null or not player.has_part("coil_cleaner"):
			return {"text": "Inspect the coil and blower wheel", "tool": "",
				"do": func() -> void:
					if sys.filter_dirt > 0.3:
						Events.notify("Grey felt on the coil face and the blower wheel blades are caked. Coil cleaner and a rinse bag, from the van.")
					else:
						Events.notify("Coil fins and wheel look clean.")}
		return {"text": "Clean the coil and wheel (coil cleaner + rinse bag)", "tool": "",
			"do": func() -> void:
				var r := sys.clean_coil()
				if r == "power_on":
					Events.notify("Kill the power first. You're about to spray water into a live unit.")
				elif r == "":
					player.use_part("coil_cleaner")
					Events.notify("Rinse bag hung, foam sprayed, rinsed until the water ran clear out the drain.")}
	_inside_hs.append(chs)

	var e := PackedStringArray(["electric"])
	for p in [["msi.S1", "Indoor terminal S1", 0.05], ["msi.S2", "Indoor terminal S2", 0.085], ["msi.ground", "Indoor ground screw", 0.155]]:
		_inside_hs.append(Hotspot.make(_head, p[0], p[1], e, Vector3(0.41, 0.06, p[2]), 0.01))
	var s3 := Hotspot.make(_head, "msi.S3", "Indoor terminal S3 (communication)", PackedStringArray(["electric", "action"]),
		Vector3(0.41, 0.06, 0.12), 0.01)
	s3.action = func() -> Dictionary:
		return {"text": "Tighten the S3 screw", "tool": "screwdriver",
			"do": func() -> void:
				var was_loose := not sys.s3_tight
				if sys.tighten_s3() == "":
					Events.notify("The S3 screw turns almost a full turn before it bites. That wire was barely touching." if was_loose else "Snug already.")}
	_inside_hs.append(s3)
	for p in [["msi.th1", "Coil thermistor plug pin 1", -0.38], ["msi.th2", "Coil thermistor plug pin 2", -0.36]]:
		_inside_hs.append(Hotspot.make(_head, p[0], p[1], e, Vector3(p[2], 0.15, 0.17), 0.008))
	var th := Hotspot.make(_head, "msi.th_body", "Coil thermistor (clipped to the coil)", PackedStringArray(["action"]),
		Vector3(-0.37, 0.19, 0.15), 0.016)
	th.action = func() -> Dictionary:
		var player := get_tree().get_first_node_in_group("player")
		if player and player.has_part("thermistor"):
			return {"text": "Replace the coil thermistor", "tool": "",
				"do": func() -> void:
					var r := sys.replace_thermistor()
					if r == "":
						player.use_part("thermistor")
						Events.notify("Old sensor unclipped from the coil, new one in the same well, plugged into CN-TH2.")}
		return {"text": "Inspect the coil thermistor", "tool": "",
			"do": func() -> void: Events.notify("A small sensor in a copper well on the coil. Unplug it and read it in ohms: about 10 k at room temperature.")}
	_inside_hs.append(th)

	Hotspot.make(_head, "air.return", "Indoor unit intake (top grille)", PackedStringArray(["air"]),
		Vector3(0, 0.3, 0.1), Vector3(0.8, 0.03, 0.15))
	Hotspot.make(_head, "air.supply", "Indoor unit discharge (louver)", PackedStringArray(["air"]),
		Vector3(0, 0.04, 0.19), Vector3(0.8, 0.05, 0.05))
	_set_front(sys.front_panel_open)


func _build_outdoor_hotspots() -> void:
	_fan = _part(_out, "ms_outdoor_fan")
	_out_panel = _part(_out, "ms_outdoor_panel")
	if _out_panel:
		_panel_home = _out_panel.position
	var c := -OUT_CENTER
	var phs := Hotspot.make(_out, "ms.panel", "Outdoor unit service cover", PackedStringArray(["action"]),
		c + Vector3(2.415, 0.26, 0.0), Vector3(0.03, 0.4, 0.26))
	phs.action = func() -> Dictionary:
		var on := sys.outdoor_cover_on
		return {"text": "Remove the service cover" if on else "Reinstall the service cover", "tool": "screwdriver",
			"do": func() -> void: _set_cover(not on)}
	var e := PackedStringArray(["electric"])
	for p in [["ms.L1", "Outdoor terminal L1", 0.38, -0.06], ["ms.L2", "Outdoor terminal L2", 0.38, -0.02],
			["ms.ground", "Outdoor ground", 0.38, 0.02], ["ms.S1", "Outdoor terminal S1", 0.31, -0.06],
			["ms.S2", "Outdoor terminal S2", 0.31, -0.02], ["ms.S3", "Outdoor terminal S3 (communication)", 0.31, 0.02]]:
		_block_hs.append(Hotspot.make(_out, p[0], p[1], e, c + Vector3(2.37, p[2], p[3]), 0.01))
	_block_hs.append(Hotspot.make(_out, "wire.ms_L1", "Line wire L1 to the outdoor unit", PackedStringArray(["wire"]),
		c + Vector3(2.37, 0.42, -0.07), 0.014))
	Hotspot.make(_out, "port.suction", "Service port (vapor line valve)", PackedStringArray(["port"]),
		c + Vector3(2.37, 0.17, 0.03), 0.016)
	Hotspot.make(_out, "pipe.suction", "Vapor line (large, insulated)", PackedStringArray(["pipe"]),
		c + Vector3(2.45, 0.16, 0.06), 0.022)
	Hotspot.make(_out, "pipe.liquid", "Liquid line (small)", PackedStringArray(["pipe"]),
		c + Vector3(2.45, 0.11, -0.01), 0.016)
	Hotspot.make(_out, "air.outdoor", "Outdoor air", PackedStringArray(["air"]),
		c + Vector3(1.87, 0.3, 0.2), Vector3(0.4, 0.4, 0.05))
	_set_cover(sys.outdoor_cover_on)


func _set_front(open: bool) -> void:
	sys.front_panel_open = open
	if _front_pivot:
		_front_pivot.rotation_degrees.x = -75.0 if open else 0.0
	for h in _inside_hs:
		h.enabled = open


func _set_cover(on: bool) -> void:
	sys.outdoor_cover_on = on
	if _out_panel:
		_out_panel.position = _panel_home if on else _panel_home + Vector3(0.12, -0.05, 0.35)
		_out_panel.rotation_degrees.z = 0.0 if on else 12.0
	for h in _block_hs:
		h.enabled = not on


func _process(delta: float) -> void:
	if sys == null:
		return
	var target := 0.0
	if sys.compressor_running:
		target = 9.0 + 9.0 * sys.cycle.speed
	_fan_speed = move_toward(_fan_speed, target, delta * 4.0)
	if _fan:
		_fan.rotate_z(_fan_speed * delta)
	if _blower and sys.indoor_fan_running:
		_blower.rotate_x(-25.0 * delta)
	if _louver:
		_louver.rotation_degrees.x = move_toward(_louver.rotation_degrees.x, 35.0 if sys.indoor_fan_running else 0.0, delta * 30.0)
	if _filters_mat:
		_filters_mat.albedo_color = Color(0.85, 0.87, 0.86).lerp(Color(0.38, 0.36, 0.33), clampf(sys.filter_dirt, 0.0, 1.0))
	_blink += delta
	if not sys.disconnect_on:
		_display.text = ""
	elif sys.error_code != "":
		_display.text = sys.error_code if fmod(_blink, 1.0) < 0.6 else ""
		_display.modulate = Color(1.0, 0.35, 0.3)
	else:
		_display.text = "%d" % int(round(sys.tstat_setpoint)) if sys.tstat_mode != "off" else ""
		_display.modulate = Color(0.55, 0.85, 1.0)
