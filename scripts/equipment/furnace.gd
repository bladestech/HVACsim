extends Node3D
## Upflow furnace with coil, plenum, and the hallway return grille + filter.
## Positions are sculta coordinates (see art_src/models/furnace_upflow.sculta).

const MODEL := preload("res://assets/models/furnace_upflow.glb")
const NO_COLLISION := ["blower", "control_board", "terminal_strip", "terminal_screws", "transformer",
	"service_switch", "coil_lines", "brand_plate", "filter", "flue"]
const DOOR_OFFSET := Vector3(-0.52, -0.1, -0.37)

var sys: SplitSystem
var _model: Node3D
var _bodies: Dictionary
var _door: Node3D
var _door_hs: Hotspot
var _filter_mat: StandardMaterial3D
var _blower: Node3D
var _hum: AudioStreamPlayer3D
var _playback: AudioStreamGeneratorPlayback
var _noise := 0.0
var _blow := 0.0


func _ready() -> void:
	sys = SystemHost.find(self).system
	_model = MODEL.instantiate()
	add_child(_model)
	Materials.apply(_model)
	_bodies = Sc.add_collision(_model, NO_COLLISION)
	_door = _model.get_node("door_lower")
	_blower = _model.get_node("blower")
	var f: MeshInstance3D = _model.get_node("filter")
	_filter_mat = StandardMaterial3D.new()
	_filter_mat.roughness = 0.95
	f.material_override = _filter_mat
	_build_hotspots()
	_build_audio()


func _build_hotspots() -> void:
	var e := PackedStringArray(["electric"])
	var names := ["R", "C", "W", "Y", "G"]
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
				Events.notify("Furnace power " + ("OFF. The 24 V control circuit is dead too." if on else "ON."))}

	var grille := Hotspot.make(self, "air.return", "Return air grille (filter behind it)",
		PackedStringArray(["air", "action"]), Sc.v(0.575, -1.075, 0.6), Vector3(0.7, 0.5, 0.03))
	grille.action = _filter_action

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


func _process(_delta: float) -> void:
	var dirt := clampf(sys.filter_restriction, 0.0, 1.0)
	_filter_mat.albedo_color = Color(0.92, 0.9, 0.86).lerp(Color(0.33, 0.3, 0.26), dirt)
	_blow = move_toward(_blow, 1.0 if sys.blower_running else 0.0, _delta * 0.8)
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
	for i in _playback.get_frames_available():
		_noise = lerpf(_noise, randf_range(-1.0, 1.0), 0.05)
		var s := amp * _noise * 2.5
		_playback.push_frame(Vector2(s, s))
