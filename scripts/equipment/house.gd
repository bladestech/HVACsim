extends Node3D
## The ranch house: model, collision, interior lights, thermostat and supply register.

const MODEL := preload("res://assets/models/house_ranch.glb")
const NO_COLLISION := ["thermostat_screen", "register_living", "registers", "baseboards", "fascia",
	"trim", "front_door", "rug", "border"]

var sys: SplitSystem
var _screen_mat: StandardMaterial3D


func _ready() -> void:
	sys = SystemHost.find(self).system as SplitSystem
	var model: Node3D = MODEL.instantiate()
	add_child(model)
	Materials.apply(model)
	# Finished floors meet the stoop at +0.02 m. Keep the rug out of the walking surface.
	Sc.add_collision(model, NO_COLLISION)
	var screen: MeshInstance3D = model.get_node("thermostat_screen")
	_screen_mat = StandardMaterial3D.new()
	_screen_mat.emission_enabled = true
	screen.material_override = _screen_mat
	# The front door is modelled swung open; it's decoration only.

	_add_lights()
	if sys == null:
		_screen_mat.albedo_color = Color(0.15, 0.55, 0.7)
		set_process(false)
		return
	var t := Hotspot.make(self, "tstat", "Thermostat", PackedStringArray(["action"]), Sc.v(5.5, 5.08, 1.5), 0.07)
	t.action = func() -> Dictionary:
		return {"text": "Use the thermostat", "tool": "",
			"do": func() -> void: Events.open_overlay.emit("thermostat")}
	Hotspot.make(self, "air.supply", "Supply register (living room)", PackedStringArray(["air"]),
		Sc.v(3.0, 4.2, 2.68), Vector3(0.32, 0.06, 0.18))


func _add_lights() -> void:
	# Ceiling fixtures: [x, y] in sculta coordinates, at 2.55 m.
	for p in [[2.5, 2.5], [9.0, 2.5], [6.0, 5.6], [0.45, 6.75], [4.2, 7.6], [7.5, 7.6], [10.2, 7.6]]:
		var l := OmniLight3D.new()
		l.position = Sc.v(p[0], p[1], 2.5)
		l.light_color = Color(1.0, 0.9, 0.78)
		l.light_energy = 0.9
		l.omni_range = 6.0
		l.shadow_enabled = true
		add_child(l)


func _process(_delta: float) -> void:
	var c := Color(0.15, 0.55, 0.7) if sys.transformer_on() else Color(0.02, 0.03, 0.03)
	if sys.cooling_call:
		c = Color(0.2, 0.5, 0.95)
	_screen_mat.albedo_color = c
	_screen_mat.emission = c
	_screen_mat.emission_energy_multiplier = 1.5 if sys.transformer_on() else 0.0
