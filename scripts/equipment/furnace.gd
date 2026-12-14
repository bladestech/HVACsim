extends Node3D
## Upflow furnace with coil, plenum, and the hallway return grille + filter.
## Positions are sculta coordinates (see art_src/models/furnace_upflow.sculta).

const MODEL := preload("res://assets/models/furnace_upflow.glb")
const NO_COLLISION := ["blower", "control_board", "terminal_strip", "terminal_screws", "transformer",
	"service_switch", "coil_lines", "brand_plate", "filter", "flue", "burners", "burner_manifold", "burner_throats",
	"igniter", "igniter_element", "flame_sensor", "flame_sensor_lead", "pressure_switch", "pressure_switch_hose",
	"condensate_trap", "condensate_drain", "board_led", "inducer", "loom_red", "loom_white", "relays", "wheel"]
const DOOR_OFFSET := Vector3(-0.52, -0.1, -0.37)
const BURNER_DOOR_OFFSET := Vector3(-0.56, -0.16, -0.86)
## Pieces modelled on the burner door that come off with it.
const BURNER_DOOR_PARTS := ["upper_handle", "upper_lips", "vent_shadow", "brand_plate", "maker"]

var sys: SplitSystem
var _model: Node3D
var _bodies: Dictionary
var _door: Node3D
var _door_hs: Hotspot
var _burner_door: Node3D
var _burner_door_hs: Hotspot
var _igniter_mat: StandardMaterial3D
var _led_mat: StandardMaterial3D
var _flames: Array[MeshInstance3D] = []
var _flame_light: OmniLight3D
var _induce := 0.0
var _phase := 0.0
var _filter_mat: StandardMaterial3D
var _blower: Node3D
var _hum: AudioStreamPlayer3D
var _playback: AudioStreamGeneratorPlayback
var _noise := 0.0
var _blow := 0.0


func _ready() -> void:
	sys = SystemHost.find(self).system as SplitSystem
	_model = MODEL.instantiate()
	add_child(_model)
	Materials.apply(_model)
	_bodies = Sc.add_collision(_model, NO_COLLISION)
	if sys == null:
		# Today's job is on another system: this unit is just part of the scenery.
		set_process(false)
		return
	_door = _model.get_node("door_lower")
	_burner_door = _model.get_node_or_null("door_upper")
	_blower = _model.get_node("blower")
	_build_heat_visuals()
	var f: MeshInstance3D = _model.get_node("filter")
	_filter_mat = StandardMaterial3D.new()
	_filter_mat.roughness = 0.95
	f.material_override = _filter_mat
	_build_hotspots()
	_build_audio()


func _build_hotspots() -> void:
	var e := PackedStringArray(["electric"])
	var names := ["R", "C", "W", "Y", "G", "O"]
	for i in names.size():
		var t: String = names[i]
		Hotspot.make(self, "furn." + t, "Control board terminal %s" % t, e, Sc.v(0.09 + 0.02 * i, -0.14, 0.72), 0.008)
	Hotspot.make(self, "wire.blower", "Blower motor lead", PackedStringArray(["wire"]), Sc.v(-0.04, -0.33, 0.66), 0.025)

	_door_hs = Hotspot.make(self, "furn.door", "Blower compartment door", PackedStringArray(["action"]),
		Sc.v(0, -0.3675, 0.62), Vector3(0.5, 0.5, 0.03))
	_door_hs.action = func() -> Dictionary:
		var on := sys.furnace_door_on
		return {"text": "Remove blower door" if on else "Reinstall blower door", "tool": "",
			"do": func() -> void: _set_door(not on)}

	var sw := Hotspot.make(self, "furn.switch", "Furnace service switch", PackedStringArray(["action"]),
		Sc.v(0.29, -0.2, 1.2), 0.04)
	sw.action = func() -> Dictionary:
		var on := sys.furnace_switch_on
		return {"text": "Switch furnace OFF" if on else "Switch furnace ON", "tool": "",
			"do": func() -> void:
				sys.furnace_switch_on = not on
				if on:
					sys.furnace.power_cycle()  # losing power resets the board, lockout included
				Events.notify("Furnace power " + ("OFF. The 24 V control circuit is dead too." if on else "ON."))}

	var grille := Hotspot.make(self, "air.return", "Return air grille (filter behind it)",
		PackedStringArray(["air", "action"]), Sc.v(0.575, -1.075, 0.6), Vector3(0.7, 0.5, 0.03))
	grille.action = _filter_action

	_build_gas_hotspots()

	var m := Marker3D.new()
	m.position = Sc.v(0, -0.37, 1.6)
	m.set_meta("leak_id", "coil.indoor")
	m.add_to_group("leak_points")
	add_child(m)


func _filter_action() -> Dictionary:
	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_part("filter_16x25") and sys.filter_restriction > 0.05:
		return {"text": "Replace the filter (16x25x1)", "tool": "",
			"do": func() -> void:
				player.use_part("filter_16x25")
				sys.replace_filter()
				Events.notify("Fresh filter in. The old one was gray and matted.")}
	return {"text": "Inspect the filter", "tool": "",
		"do": func() -> void:
			var r := sys.filter_restriction
			if r > 0.6:
				Events.notify("The filter is caked solid with dust. You can barely see light through it.")
			elif r > 0.25:
				Events.notify("The filter is dirty, but still passing air.")
			else:
				Events.notify("The filter is clean.")}


func _set_door(on: bool) -> void:
	sys.furnace_door_on = on
	Sc.set_body_enabled(_bodies.get("door_lower"), on)
	var off := Vector3.ZERO if on else Sc.v(DOOR_OFFSET.x, DOOR_OFFSET.y, DOOR_OFFSET.z)
	_door.position = off
	_door_hs.position = Sc.v(0, -0.3675, 0.62) + off
	Events.notify("Blower door " + ("reinstalled." if on else "removed. Control board is exposed."))


# ------------------------------------------------------------------ gas section

func _build_gas_hotspots() -> void:
	var e := PackedStringArray(["electric"])
	if _burner_door:
		_burner_door_hs = Hotspot.make(self, "furn.burner_door", "Burner compartment door", PackedStringArray(["action"]),
			Sc.v(0, -0.375, 1.11), Vector3(0.5, 0.46, 0.03))
		_burner_door_hs.action = func() -> Dictionary:
			var on := sys.burner_door_on
			return {"text": "Remove burner door" if on else "Reinstall burner door", "tool": "",
				"do": func() -> void: _set_burner_door(not on)}

	# Hot surface igniter: two leads at its plug, and the element itself.
	Hotspot.make(self, "ign.1", "Igniter lead 1", e, Sc.v(-0.118, -0.17, 1.045), 0.008)
	Hotspot.make(self, "ign.2", "Igniter lead 2", e, Sc.v(-0.096, -0.17, 1.045), 0.008)
	Hotspot.make(self, "wire.igniter", "Igniter lead (clamp)", PackedStringArray(["wire"]), Sc.v(-0.107, -0.19, 1.06), 0.014)
	var ign := Hotspot.make(self, "ign.body", "Hot surface igniter", PackedStringArray(["action"]),
		Sc.v(-0.075, -0.255, 1.03), 0.022)
	ign.action = _igniter_action

	# Flame sensor: meter in series between the rod and its lead at the board (µA).
	Hotspot.make(self, "flame.rod", "Flame sensor rod terminal", e, Sc.v(0.1, -0.18, 1.035), 0.008)
	Hotspot.make(self, "furn.FS", "Control board FS terminal", e, Sc.v(0.205, -0.125, 0.775), 0.008)
	var fs := Hotspot.make(self, "flame.body", "Flame sensor", PackedStringArray(["action"]),
		Sc.v(0.09, -0.245, 1.03), 0.02)
	fs.action = _flame_sensor_action

	# Draft: inducer, pressure switch, condensate trap.
	Hotspot.make(self, "ps.1", "Pressure switch terminal 1", e, Sc.v(-0.218, -0.225, 1.25), 0.007)
	Hotspot.make(self, "ps.2", "Pressure switch terminal 2", e, Sc.v(-0.194, -0.225, 1.25), 0.007)
	Hotspot.make(self, "wire.inducer", "Inducer motor lead", PackedStringArray(["wire"]), Sc.v(0.05, -0.24, 1.2), 0.016)
	var trap := Hotspot.make(self, "furn.trap", "Condensate trap", PackedStringArray(["action"]),
		Sc.v(-0.29, -0.145, 0.76), 0.05)
	trap.action = func() -> Dictionary:
		return {"text": "Pull the trap and clear the drain", "tool": "",
			"do": func() -> void:
				var was := sys.furnace.condensate_blocked
				sys.clear_condensate()
				Events.notify("A gush of murky water and slime. The trap was packed." if was else "The trap is clear. Water runs right through.")}

	Hotspot.make(self, "gv.MV", "Gas valve terminal (MV)", e, Sc.v(0.3, -0.285, 1.12), 0.008)
	var led := Hotspot.make(self, "furn.led", "Control board status LED", PackedStringArray(["action"]),
		Sc.v(0.19, -0.13, 0.81), 0.012)
	led.action = func() -> Dictionary:
		return {"text": "Watch the LED for a while", "tool": "",
			"do": func() -> void: Events.notify(_led_description())}


func _led_description() -> String:
	var c := sys.furnace.led_code()
	if not sys.furnace_switch_on:
		return "The LED is dark. No power to the board."
	match c:
		0:
			return "Slow, steady blink: on one second, off one second. That's the normal heartbeat."
		-1:
			return "The LED is on solid."
		_:
			return "It flashes %d time%s, pauses, and repeats. The code chart on the door says: %s" % [c, "" if c == 1 else "s",
				"1 = ignition lockout (no flame proven in 3 tries)" if c == 1 else "3 = pressure switch did not close"]


func _igniter_action() -> Dictionary:
	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_part("igniter"):
		return {"text": "Replace the hot surface igniter", "tool": "",
			"do": func() -> void:
				var r := sys.replace_igniter()
				if r == "":
					player.use_part("igniter")
					Events.notify("Unplugged, two screws, new igniter in. You hold it only by its ceramic base.")}
	return {"text": "Inspect the igniter", "tool": "",
		"do": func() -> void:
			if sys.furnace_switch_on and sys.furnace.igniter_glow > 0.1:
				Events.notify("It's glowing bright orange. Don't touch.")
			elif not sys.furnace.igniter_ok:
				Events.notify("Look close: there's a hairline crack across the element.")
			else:
				Events.notify("The element looks intact. No cracks you can see.")}


func _flame_sensor_action() -> Dictionary:
	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_part("emery_cloth"):
		return {"text": "Pull the flame sensor and clean it (emery cloth)", "tool": "screwdriver",
			"do": func() -> void:
				var r := sys.clean_flame_sensor()
				if r == "power_on":
					Events.notify("Turn the furnace off at its switch before you pull the sensor.")
				else:
					player.use_part("emery_cloth")
					Events.notify("A dull, chalky coating comes off. The rod shines again.")}
	return {"text": "Inspect the flame sensor", "tool": "",
		"do": func() -> void:
			if sys.furnace.flame_sensor_dirt > 0.4:
				Events.notify("The rod has a dull white-brown coating on it. (Emery cloth is in the van.)")
			else:
				Events.notify("The rod looks clean.")}


func _set_burner_door(on: bool) -> void:
	sys.burner_door_on = on
	Sc.set_body_enabled(_bodies.get("door_upper"), on)
	var off := Vector3.ZERO if on else Sc.v(BURNER_DOOR_OFFSET.x, BURNER_DOOR_OFFSET.y, BURNER_DOOR_OFFSET.z)
	_burner_door.position = off
	for n in BURNER_DOOR_PARTS:
		var p := _model.get_node_or_null(n)
		if p:
			p.position = off
	_burner_door_hs.position = Sc.v(0, -0.375, 1.11) + off
	Events.notify("Burner door " + ("reinstalled." if on else "removed. Look in through the sight glass area: burners, igniter, flame sensor."))


func _build_heat_visuals() -> void:
	var el: MeshInstance3D = _model.get_node_or_null("igniter_element")
	if el:
		_igniter_mat = StandardMaterial3D.new()
		_igniter_mat.albedo_color = Color(0.25, 0.24, 0.22)
		_igniter_mat.roughness = 0.8
		_igniter_mat.emission_enabled = true
		_igniter_mat.emission = Color(1.0, 0.45, 0.1)
		_igniter_mat.emission_energy_multiplier = 0.0
		el.material_override = _igniter_mat
	var led: MeshInstance3D = _model.get_node_or_null("board_led")
	if led:
		_led_mat = StandardMaterial3D.new()
		_led_mat.albedo_color = Color(0.2, 0.05, 0.05)
		_led_mat.emission_enabled = true
		_led_mat.emission = Color(1.0, 0.1, 0.08)
		led.material_override = _led_mat
	# Three blue burner flames reaching back into the heat exchanger.
	var flame_mat := StandardMaterial3D.new()
	flame_mat.albedo_color = Color(0.3, 0.5, 1.0, 0.55)
	flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.emission_enabled = true
	flame_mat.emission = Color(0.25, 0.45, 1.0)
	flame_mat.emission_energy_multiplier = 3.0
	flame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for x in [-0.09, 0.0, 0.09]:
		var f := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.004
		cm.bottom_radius = 0.016
		cm.height = 0.07
		f.mesh = cm
		f.material_override = flame_mat
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Burner faces are at sculta y ≈ -0.16; flames point back (+y in sculta).
		f.position = Sc.v(x, -0.165, 1.0)
		f.rotation_degrees.x = 90.0
		f.visible = false
		add_child(f)
		_flames.append(f)
	_flame_light = OmniLight3D.new()
	_flame_light.position = Sc.v(0, -0.2, 1.0)
	_flame_light.light_color = Color(0.3, 0.45, 1.0)
	_flame_light.omni_range = 0.6
	_flame_light.shadow_enabled = false
	_flame_light.light_energy = 0.0
	add_child(_flame_light)


func _process(_delta: float) -> void:
	var dirt := clampf(sys.filter_restriction, 0.0, 1.0)
	_filter_mat.albedo_color = Color(0.92, 0.9, 0.86).lerp(Color(0.33, 0.3, 0.26), dirt)
	_blow = move_toward(_blow, 1.0 if sys.blower_running else 0.0, _delta * 0.8)
	_induce = move_toward(_induce, 1.0 if sys.furnace.inducer_on else 0.0, _delta * 1.5)
	if _igniter_mat:
		_igniter_mat.emission_energy_multiplier = sys.furnace.igniter_glow * 6.0
		_igniter_mat.albedo_color = Color(0.25, 0.24, 0.22).lerp(Color(1.0, 0.55, 0.2), sys.furnace.igniter_glow)
	if _led_mat:
		var lit := sys.furnace_switch_on and sys.furnace.led_on()
		_led_mat.emission_energy_multiplier = 4.0 if lit else 0.0
	var burning := sys.furnace.flame
	for f in _flames:
		f.visible = burning
		if burning:
			f.scale = Vector3(1, randf_range(0.85, 1.1), 1)
	_flame_light.light_energy = randf_range(0.12, 0.18) if burning else 0.0
	_fill_audio()


func _build_audio() -> void:
	_hum = AudioStreamPlayer3D.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050
	gen.buffer_length = 0.15
	_hum.stream = gen
	_hum.unit_size = 3.0
	_hum.max_distance = 20.0
	_hum.position = Sc.v(0, -0.2, 0.6)
	add_child(_hum)
	_hum.play()
	_playback = _hum.get_stream_playback()


func _fill_audio() -> void:
	if _playback == null:
		return
	var amp := _blow * 0.12
	var ind := _induce * 0.07
	var gas := 0.06 if sys.furnace.flame else 0.0
	for i in _playback.get_frames_available():
		_phase += 1.0 / 22050.0
		_noise = lerpf(_noise, randf_range(-1.0, 1.0), 0.05)
		var s := amp * _noise * 2.5
		# Inducer: a small motor's whine. Burners: a soft roar.
		s += ind * (sin(TAU * 180.0 * _phase) * 0.5 + sin(TAU * 540.0 * _phase) * 0.3)
		s += gas * randf_range(-1.0, 1.0) * 0.8
		_playback.push_frame(Vector2(s, s))
