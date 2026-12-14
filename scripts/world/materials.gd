class_name Materials
extends RefCounted
## Replaces sculta's flat-color materials with realistic ones, matched by material name.
## Most use the procedural surface shader (assets/shaders/surface.gdshader).

const SHADER := preload("res://assets/shaders/surface.gdshader")

enum P { PLAIN, SIDING, PLANKS, SHINGLES, CARPET, CONCRETE, GALV, FINS, BRUSHED, FABRIC, PAINT, GRASS, FOAM, WOODGRAIN, SPECKLE }

## name -> [pattern, base, alt, roughness, metallic, scale, bump, extra{}]
const DEFS := {
	# House
	"siding": [P.SIDING, Color(0.76, 0.74, 0.68), Color(0.6, 0.58, 0.53), 0.75, 0.0, 1.0, 0.01, {"dirt": 0.35}],
	"siding_blue": [P.SIDING, Color(0.5, 0.6, 0.68), Color(0.38, 0.46, 0.53), 0.75, 0.0, 1.0, 0.01, {"dirt": 0.35}],
	"siding_sage": [P.SIDING, Color(0.6, 0.65, 0.52), Color(0.46, 0.5, 0.4), 0.75, 0.0, 1.0, 0.01, {"dirt": 0.35}],
	"siding_yellow": [P.SIDING, Color(0.86, 0.79, 0.58), Color(0.7, 0.63, 0.45), 0.75, 0.0, 1.0, 0.01, {"dirt": 0.35}],
	"siding_gray": [P.SIDING, Color(0.55, 0.56, 0.56), Color(0.42, 0.43, 0.43), 0.75, 0.0, 1.0, 0.01, {"dirt": 0.35}],
	"brick": [P.CONCRETE, Color(0.52, 0.27, 0.2), Color(0.38, 0.2, 0.15), 0.9, 0.0, 2.0, 0.01, {}],
	"trim_white": [P.PAINT, Color(0.93, 0.93, 0.91), Color(0.85, 0.85, 0.83), 0.45, 0.0, 1.0, 0.0006, {}],
	"wall_paint": [P.PAINT, Color(0.88, 0.85, 0.79), Color(0.82, 0.79, 0.73), 0.85, 0.0, 1.0, 0.0008, {}],
	"ceiling_white": [P.PAINT, Color(0.95, 0.95, 0.93), Color(0.9, 0.9, 0.88), 0.92, 0.0, 1.0, 0.0012, {}],
	"floor_oak": [P.PLANKS, Color(0.6, 0.42, 0.25), Color(0.38, 0.24, 0.13), 0.35, 0.0, 1.0, 0.0008, {"clearcoat": 0.4}],
	"carpet": [P.CARPET, Color(0.62, 0.6, 0.55), Color(0.48, 0.46, 0.42), 1.0, 0.0, 1.0, 0.0006, {}],
	"concrete": [P.CONCRETE, Color(0.66, 0.65, 0.62), Color(0.5, 0.49, 0.47), 0.88, 0.0, 1.0, 0.002, {}],
	"asphalt": [P.CONCRETE, Color(0.2, 0.2, 0.21), Color(0.33, 0.33, 0.34), 0.92, 0.0, 3.0, 0.002, {}],
	"shingles": [P.SHINGLES, Color(0.26, 0.25, 0.24), Color(0.13, 0.13, 0.13), 0.95, 0.0, 1.0, 0.006, {}],
	"shingles_brown": [P.SHINGLES, Color(0.33, 0.26, 0.21), Color(0.18, 0.14, 0.12), 0.95, 0.0, 1.0, 0.006, {}],
	"cabinet_wood": [P.WOODGRAIN, Color(0.42, 0.29, 0.19), Color(0.28, 0.18, 0.11), 0.45, 0.0, 1.0, 0.0005, {"clearcoat": 0.3}],
	"granite": [P.SPECKLE, Color(0.22, 0.22, 0.23), Color(0.62, 0.6, 0.58), 0.18, 0.0, 1.0, 0.0, {"clearcoat": 0.6}],
	"steel": [P.BRUSHED, Color(0.75, 0.76, 0.77), Color(0.6, 0.61, 0.62), 0.32, 0.9, 1.0, 0.0003, {}],
	"door_red": [P.PAINT, Color(0.46, 0.09, 0.07), Color(0.38, 0.07, 0.05), 0.35, 0.0, 1.0, 0.0006, {"clearcoat": 0.5}],
	"fabric_blue": [P.FABRIC, Color(0.21, 0.28, 0.4), Color(0.15, 0.2, 0.3), 0.95, 0.0, 1.0, 0.0004, {}],
	"bedding": [P.FABRIC, Color(0.88, 0.87, 0.83), Color(0.78, 0.77, 0.73), 0.95, 0.0, 1.0, 0.0004, {}],
	"grille_white": [P.PAINT, Color(0.94, 0.94, 0.92), Color(0.86, 0.86, 0.84), 0.4, 0.1, 1.0, 0.0004, {}],
	"tstat_body": [P.PAINT, Color(0.96, 0.96, 0.95), Color(0.9, 0.9, 0.9), 0.35, 0.0, 1.0, 0.0002, {}],
	"trim_black": [P.PLAIN, Color(0.06, 0.06, 0.06), Color(0.1, 0.1, 0.1), 0.6, 0.0, 1.0, 0.0006, {}],
	"lawn": [P.GRASS, Color(0.25, 0.37, 0.14), Color(0.45, 0.45, 0.22), 0.95, 0.0, 1.0, 0.002, {}],
	"mulch":[P.FOAM, Color(0.3, 0.19, 0.12), Color(0.18, 0.11, 0.07), 1.0, 0.0, 0.6, 0.004, {}],
	"wood_fence": [P.WOODGRAIN, Color(0.55, 0.43, 0.3), Color(0.4, 0.3, 0.2), 0.85, 0.0, 1.0, 0.002, {"dirt": 0.4}],
	"bark": [P.WOODGRAIN, Color(0.3, 0.24, 0.19), Color(0.16, 0.13, 0.1), 0.95, 0.0, 0.5, 0.01, {}],
	"pole_wood": [P.WOODGRAIN, Color(0.38, 0.3, 0.22), Color(0.24, 0.19, 0.14), 0.95, 0.0, 0.7, 0.006, {}],
	"metal_dark": [P.PAINT, Color(0.14, 0.15, 0.15), Color(0.1, 0.1, 0.1), 0.5, 0.6, 1.0, 0.0005, {}],
	"hydrant_red": [P.PAINT, Color(0.7, 0.1, 0.07), Color(0.55, 0.08, 0.05), 0.5, 0.2, 1.0, 0.001, {}],
	"bin_green": [P.PAINT, Color(0.12, 0.25, 0.16), Color(0.09, 0.2, 0.12), 0.55, 0.0, 1.0, 0.0008, {"dirt": 0.3}],
	"road_paint": [P.CONCRETE, Color(0.85, 0.7, 0.2), Color(0.6, 0.5, 0.2), 0.7, 0.0, 3.0, 0.001, {}],
	"mailbox": [P.PAINT, Color(0.12, 0.12, 0.13), Color(0.08, 0.08, 0.08), 0.4, 0.5, 1.0, 0.0006, {}],
	# Equipment
	"cabinet": [P.PAINT, Color(0.8, 0.8, 0.77), Color(0.72, 0.72, 0.69), 0.42, 0.35, 1.0, 0.0005, {"dirt": 0.25}],
	"top_cap": [P.PAINT, Color(0.16, 0.16, 0.17), Color(0.12, 0.12, 0.12), 0.55, 0.3, 1.0, 0.0006, {}],
	"base_pan": [P.PAINT, Color(0.15, 0.15, 0.16), Color(0.1, 0.1, 0.1), 0.7, 0.3, 1.0, 0.0008, {}],
	"coil_fins": [P.FINS, Color(0.6, 0.62, 0.63), Color(0.42, 0.44, 0.45), 0.4, 0.85, 1.0, 0.0012, {}],
	"plate": [P.GALV, Color(0.66, 0.68, 0.69), Color(0.5, 0.52, 0.53), 0.45, 0.8, 1.0, 0.0003, {}],
	"galv": [P.GALV, Color(0.66, 0.68, 0.69), Color(0.5, 0.52, 0.53), 0.42, 0.85, 1.0, 0.0003, {}],
	"cap_can": [P.BRUSHED, Color(0.75, 0.76, 0.78), Color(0.6, 0.61, 0.63), 0.3, 0.9, 1.0, 0.0002, {}],
	"brass": [P.BRUSHED, Color(0.8, 0.62, 0.3), Color(0.6, 0.45, 0.2), 0.3, 1.0, 1.0, 0.0002, {}],
	"copper": [P.BRUSHED, Color(0.86, 0.52, 0.34), Color(0.55, 0.32, 0.2), 0.3, 1.0, 1.0, 0.0002, {}],
	"chrome": [P.BRUSHED, Color(0.85, 0.86, 0.88), Color(0.75, 0.76, 0.78), 0.12, 1.0, 1.0, 0.0001, {}],
	"hub": [P.BRUSHED, Color(0.7, 0.71, 0.73), Color(0.55, 0.56, 0.58), 0.3, 1.0, 1.0, 0.0002, {}],
	"armaflex": [P.FOAM, Color(0.06, 0.06, 0.06), Color(0.1, 0.1, 0.1), 0.85, 0.0, 1.0, 0.0008, {}],
	"whip": [P.FOAM, Color(0.2, 0.2, 0.21), Color(0.28, 0.28, 0.29), 0.6, 0.0, 1.0, 0.0006, {}],
	"tire": [P.FOAM, Color(0.05, 0.05, 0.05), Color(0.09, 0.09, 0.09), 0.9, 0.0, 1.0, 0.0008, {}],
	"disc_box": [P.PAINT, Color(0.45, 0.47, 0.46), Color(0.38, 0.4, 0.39), 0.5, 0.4, 1.0, 0.0005, {"dirt": 0.3}],
	"furnace_paint": [P.PAINT, Color(0.87, 0.86, 0.83), Color(0.8, 0.79, 0.76), 0.4, 0.25, 1.0, 0.0004, {}],
	"coil_case": [P.PAINT, Color(0.3, 0.31, 0.33), Color(0.25, 0.26, 0.27), 0.45, 0.4, 1.0, 0.0004, {}],
	"compressor": [P.PAINT, Color(0.09, 0.11, 0.1), Color(0.06, 0.07, 0.06), 0.5, 0.3, 1.0, 0.0008, {}],
	"blower": [P.PAINT, Color(0.26, 0.28, 0.29), Color(0.2, 0.21, 0.22), 0.5, 0.5, 1.0, 0.0005, {}],
	"van_white": [P.PAINT, Color(0.94, 0.94, 0.93), Color(0.9, 0.9, 0.89), 0.25, 0.1, 1.0, 0.0002, {"clearcoat": 1.0, "dirt": 0.3}],
	"kestrel_teal": [P.PAINT, Color(0.0, 0.46, 0.48), Color(0.0, 0.4, 0.42), 0.3, 0.1, 1.0, 0.0002, {"clearcoat": 1.0}],
	"car_red": [P.PAINT, Color(0.5, 0.05, 0.05), Color(0.45, 0.04, 0.04), 0.25, 0.3, 1.0, 0.0002, {"clearcoat": 1.0}],
	"car_blue": [P.PAINT, Color(0.1, 0.18, 0.35), Color(0.08, 0.15, 0.3), 0.25, 0.4, 1.0, 0.0002, {"clearcoat": 1.0}],
	"car_silver": [P.PAINT, Color(0.62, 0.63, 0.65), Color(0.55, 0.56, 0.58), 0.25, 0.7, 1.0, 0.0002, {"clearcoat": 1.0}],
	"rack": [P.BRUSHED, Color(0.35, 0.35, 0.37), Color(0.25, 0.25, 0.27), 0.4, 0.8, 1.0, 0.0002, {}],
}

static var _cache := {}


static func get_material(name: String) -> Material:
	if _cache.has(name):
		return _cache[name]
	var m: Material = null
	if DEFS.has(name):
		var d: Array = DEFS[name]
		var sm := ShaderMaterial.new()
		sm.shader = SHADER
		sm.set_shader_parameter("pattern", d[0])
		sm.set_shader_parameter("base_color", d[1])
		sm.set_shader_parameter("alt_color", d[2])
		sm.set_shader_parameter("roughness_base", d[3])
		sm.set_shader_parameter("metallic_base", d[4])
		sm.set_shader_parameter("scale", d[5])
		sm.set_shader_parameter("bump", d[6])
		var extra: Dictionary = d[7]
		sm.set_shader_parameter("clearcoat_amount", extra.get("clearcoat", 0.0))
		sm.set_shader_parameter("dirt", extra.get("dirt", 0.0))
		m = sm
	else:
		m = _special(name)
	_cache[name] = m
	return m


## Materials that need StandardMaterial3D features (transparency, emission).
static func _special(name: String) -> Material:
	match name:
		"window_glass", "glass_dark":
			var g := StandardMaterial3D.new()
			g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			g.albedo_color = Color(0.55, 0.65, 0.7, 0.18) if name == "window_glass" else Color(0.04, 0.05, 0.06, 0.85)
			g.metallic = 0.0
			g.roughness = 0.03
			g.metallic_specular = 0.9
			g.cull_mode = BaseMaterial3D.CULL_DISABLED
			return g
		"lens":
			var l := StandardMaterial3D.new()
			l.albedo_color = Color(0.95, 0.95, 0.9)
			l.emission_enabled = true
			l.emission = Color(1, 0.97, 0.9)
			l.emission_energy_multiplier = 0.6
			l.roughness = 0.05
			return l
		"taillight":
			var t := StandardMaterial3D.new()
			t.albedo_color = Color(0.55, 0.02, 0.02)
			t.roughness = 0.1
			t.emission_enabled = true
			t.emission = Color(0.5, 0.0, 0.0)
			t.emission_energy_multiplier = 0.2
			return t
		"lamp_glow":
			var e := StandardMaterial3D.new()
			e.albedo_color = Color(1, 0.95, 0.85)
			e.emission_enabled = true
			e.emission = Color(1, 0.92, 0.8)
			e.emission_energy_multiplier = 2.0
			return e
	return null


## Swaps materials on every MeshInstance3D under `root` whose surface material has a known name.
## `remap` swaps names first, e.g. {"siding": "siding_blue"} to recolor a neighbor's house.
static func apply(root: Node, remap: Dictionary = {}) -> void:
	var meshes := root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		meshes.append(root)
	for n in meshes:
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			if src == null:
				continue
			var m := get_material(remap.get(src.resource_name, src.resource_name))
			if m:
				mi.set_surface_override_material(s, m)
