class_name ItemIcons
extends Node
## Renders inventory icons from the same 3D models the game uses, so the hotbar and van
## always match what's in your hand. Each icon is a small SubViewport rendered once and kept
## alive; its texture can be shown in any TextureRect.

const TOOLS_GLB := "res://assets/models/tools_handheld.glb"
const ITEMS_GLB := "res://assets/models/items.glb"
const SIZE := 128
## Items in items.glb that aren't stocked yet (later phases sell or use them).
const EXTRA_ITEMS := ["valve_core_tool", "tape_foil", "nitrile_gloves", "contactor", "thermostat"]

var _cache := {}          ## "glb:part" -> Texture2D (or null when the part doesn't exist)
var _scenes := {}         ## glb path -> instantiated scene (source of meshes)


func _exit_tree() -> void:
	for s in _scenes.values():
		if s:
			s.free()


## Icon for a tool by tool_id (see ViewModel.HOLD), or null.
func tool_icon(tool_id: String) -> Texture2D:
	if not ViewModel.HOLD.has(tool_id):
		return null
	return icon(TOOLS_GLB, ViewModel.HOLD[tool_id][0])


## Icon for a part id from GameState.PARTS, or null.
func part_icon(part_id: String) -> Texture2D:
	return icon(ITEMS_GLB, "item_" + part_id)


## Renders every node named `part` or `part_<suffix>` (unless that is a part of its own).
func icon(glb: String, part: String) -> Texture2D:
	var key := glb + ":" + part
	if _cache.has(key):
		return _cache[key]
	var tex := _render(glb, part)
	_cache[key] = tex
	return tex


## Every model root that can be an icon: tools, stocked parts, and items modelled ahead of use.
static func _roots() -> Array[String]:
	var r: Array[String] = []
	for id in GameState.PARTS:
		r.append("item_" + id)
	for id in EXTRA_ITEMS:
		r.append("item_" + id)
	for id in ViewModel.HOLD:
		r.append(ViewModel.HOLD[id][0])
	return r


func _source(glb: String) -> Node:
	if not _scenes.has(glb):
		_scenes[glb] = (load(glb) as PackedScene).instantiate() if ResourceLoader.exists(glb) else null
	return _scenes[glb]


func _render(glb: String, part: String) -> Texture2D:
	var src := _source(glb)
	if src == null:
		return null
	# Other items whose names extend this one (item_valve_core_tool vs item_valve_core) own
	# their own sub-parts, so they're left out.
	var others: Array[String] = []
	for r in _roots():
		if r != part and r.begins_with(part + "_"):
			others.append(r)
	var meshes: Array[MeshInstance3D] = []
	for n in src.get_children():
		var nm := String(n.name)
		if not n is MeshInstance3D:
			continue
		if nm != part and not nm.begins_with(part + "_"):
			continue
		var theirs := false
		for o in others:
			if nm == o or nm.begins_with(o + "_"):
				theirs = true
				break
		if not theirs:
			meshes.append(n)
	if meshes.is_empty():
		return null

	var vp := SubViewport.new()
	vp.size = Vector2i(SIZE, SIZE)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)

	var aabb := AABB()
	var first := true
	for m in meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = m.mesh
		mi.transform = m.transform
		vp.add_child(mi)
		Materials.apply(mi)
		var box := mi.transform * mi.get_aabb()
		aabb = box if first else aabb.merge(box)
		first = false

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.66, 0.72)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-40, 35, 0)
	key.light_energy = 1.6
	vp.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, 200, 0)
	rim.light_energy = 0.6
	vp.add_child(rim)

	# Three-quarter view from the front (+Z in Godot is the model's front), orthographic.
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var c := aabb.get_center()
	var dir := Vector3(0.55, 0.5, 1.0).normalized()
	var radius := aabb.size.length() * 0.5
	cam.size = radius * 2.05
	cam.near = 0.001
	cam.far = radius * 8.0 + 1.0
	vp.add_child(cam)
	cam.look_at_from_position(c + dir * radius * 3.0, c, Vector3.UP)
	cam.current = true

	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	return vp.get_texture()
