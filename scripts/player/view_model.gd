class_name ViewModel
extends Node3D
## The tool in the technician's hand: model, live screen, bob/sway, switch animation, and the
## leads/hoses running from the tool to whatever its probes are attached to.
## Lives under the player's camera. Tool models come from tools_handheld.glb (part names
## tool_<id> and tool_<id>_screen); a plain box stands in when a model is missing.

const MODELS := "res://assets/models/tools_handheld.glb"

## tool_id -> [model part, hold position (camera space), hold rotation (deg), screen?, stand-in size]
const HOLD := {
	"multimeter": ["tool_multimeter", Vector3(0.17, -0.12, -0.42), Vector3(-28, -14, 0), true, Vector3(0.09, 0.18, 0.045)],
	"clamp": ["tool_clamp", Vector3(0.18, -0.13, -0.44), Vector3(-24, -12, 0), true, Vector3(0.07, 0.24, 0.04)],
	"gauges": ["tool_gauges", Vector3(0.14, -0.13, -0.48), Vector3(-30, -10, 0), true, Vector3(0.22, 0.16, 0.07)],
	"thermometer": ["tool_thermometer", Vector3(0.17, -0.11, -0.40), Vector3(-26, -14, 0), true, Vector3(0.06, 0.14, 0.03)],
	"leak": ["tool_leak", Vector3(0.16, -0.2, -0.36), Vector3(-62, -8, 0), true, Vector3(0.06, 0.3, 0.04)],
	"screwdriver": ["tool_screwdriver", Vector3(0.17, -0.17, -0.34), Vector3(-75, -10, 0), false, Vector3(0.03, 0.22, 0.03)],
}

## Marker key -> [owning tool id, lead color, radius]
const LEADS := {
	"red": ["multimeter", Color(0.75, 0.06, 0.05), 0.0028],
	"black": ["multimeter", Color(0.05, 0.05, 0.05), 0.0028],
	"hose_low": ["gauges", Color(0.12, 0.25, 0.7), 0.0055],
	"hose_high": ["gauges", Color(0.7, 0.1, 0.08), 0.0055],
	"clamp_suction": ["gauges", Color(0.08, 0.08, 0.08), 0.002],
	"clamp_liquid": ["gauges", Color(0.08, 0.08, 0.08), 0.002],
	"probe_air.return": ["thermometer", Color(0.2, 0.2, 0.22), 0.002],
	"probe_air.supply": ["thermometer", Color(0.2, 0.2, 0.22), 0.002],
}

static var _bbcode := RegEx.create_from_string("\\[[^\\]]*\\]")

var player: Node   ## player.gd
var _parts: Node3D
var _pivot: Node3D
var _model: Node3D
var _screen: Label3D
var _tool_id := ""
var _switch := 1.0          ## 0 = lowered, 1 = in hand
var _pending := -1
var _bob := 0.0
var _sway := Vector2.ZERO
var _last_rot := Vector2.ZERO
var _leads: MeshInstance3D
var _lead_mats := {}
var _screen_timer := 0.0


func _ready() -> void:
	if ResourceLoader.exists(MODELS):
		_parts = (load(MODELS) as PackedScene).instantiate()
	_pivot = Node3D.new()
	add_child(_pivot)
	_leads = MeshInstance3D.new()
	_leads.top_level = true
	_leads.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_leads)


func _exit_tree() -> void:
	if _parts:
		_parts.free()


## Lower the current tool, then raise `index`.
func switch_to(index: int) -> void:
	_pending = index


func _process(delta: float) -> void:
	if player == null:
		return
	# Switching: lower, swap, raise.
	if _pending >= 0:
		_switch = move_toward(_switch, 0.0, delta * 7.0)
		if _switch <= 0.0:
			_equip(player.tools[_pending].tool_id())
			_pending = -1
	else:
		_switch = move_toward(_switch, 1.0, delta * 5.0)

	# Bob while walking, sway against mouse movement.
	var hv := Vector2(player.velocity.x, player.velocity.z).length()
	if player.is_on_floor() and hv > 0.3:
		_bob += delta * hv * 3.2
	var rot := Vector2(player.rotation.y, (player.get_node("Head") as Node3D).rotation.x if player.has_node("Head") else 0.0)
	var d := rot - _last_rot
	_last_rot = rot
	_sway = _sway.lerp(Vector2(clampf(d.x * 1.5, -0.05, 0.05), clampf(d.y * 1.5, -0.05, 0.05)), clampf(delta * 10.0, 0, 1))
	var amp := clampf(hv / 4.0, 0.0, 1.0)
	var bob := Vector3(sin(_bob) * 0.006, -absf(cos(_bob)) * 0.008, 0) * amp

	if _model:
		var h: Array = HOLD[_tool_id]
		var pos: Vector3 = h[1] + bob + Vector3(_sway.x, -_sway.y, 0) * 0.6
		pos.y -= (1.0 - _switch) * 0.3
		# Pull back if a wall is right in front, so the tool doesn't sink into it.
		pos.z += _wall_push()
		_pivot.position = pos
		_pivot.rotation_degrees = (h[2] as Vector3) + Vector3(-(1.0 - _switch) * 30.0, 0, 0)

	_screen_timer -= delta
	if _screen and _screen_timer <= 0.0:
		_screen_timer = 0.15
		_screen.text = screen_text(player.current_tool())
	_draw_leads()


func _wall_push() -> float:
	var cam := get_parent() as Node3D
	var space := cam.get_world_3d().direct_space_state
	var from := cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from - cam.global_basis.z * 0.55, 1)
	q.exclude = [player.get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return 0.0
	return clampf(0.55 - from.distance_to(hit.position), 0.0, 0.22)


func _equip(id: String) -> void:
	if _model:
		_model.queue_free()
		_model = null
		_screen = null
	_tool_id = id
	if not HOLD.has(id):
		return
	var h: Array = HOLD[id]
	_model = Node3D.new()
	_pivot.add_child(_model)
	var mi := _copy_part(h[0])
	if mi == null:
		mi = MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = h[4]
		mi.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.85, 0.65, 0.1) if id != "screwdriver" else Color(0.8, 0.1, 0.1)
		mat.roughness = 0.5
		mi.material_override = mat
	_model.add_child(mi)
	var screen_mi := _copy_part(h[0] + "_screen")
	if screen_mi:
		_model.add_child(screen_mi)
		var lcd := StandardMaterial3D.new()
		lcd.albedo_color = Color(0.58, 0.64, 0.56)
		lcd.roughness = 0.35
		lcd.emission_enabled = true
		lcd.emission = Color(0.42, 0.48, 0.4)
		lcd.emission_energy_multiplier = 0.35
		screen_mi.material_override = lcd
	if h[3]:
		_screen = Label3D.new()
		_screen.font_size = 28
		_screen.pixel_size = 0.00042
		_screen.outline_size = 0
		_screen.modulate = Color(0.04, 0.05, 0.04)
		_screen.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_screen.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		_screen.double_sided = false
		_screen.shaded = false
		var box := (screen_mi.transform * screen_mi.get_aabb()) if screen_mi else AABB(Vector3(-0.035, 0.02, 0.0), Vector3(0.07, 0.05, 0.03))
		var at := Vector3(box.position.x + 0.004, box.end.y - 0.003, box.end.z + 0.0008)
		if screen_mi == null:
			at.z = (h[4] as Vector3).z * 0.5 + 0.001
		# Shrink the text to fit the screen's width (about 11 characters per line).
		_screen.pixel_size = clampf(box.size.x / 11.0 / 17.0, 0.00015, 0.00045)
		_screen.position = at
		_model.add_child(_screen)
	for n in _model.find_children("*", "GeometryInstance3D", true, false):
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _copy_part(part: String) -> MeshInstance3D:
	if _parts == null:
		return null
	var src := _parts.get_node_or_null(part) as MeshInstance3D
	if src == null:
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = src.mesh
	mi.transform = src.transform
	Materials.apply(mi)
	return mi


## The first lines of the tool's readout, as plain text for the tool's own screen.
static func screen_text(t: Tool) -> String:
	var txt := _bbcode.sub(t.readout(), "", true)
	var out: PackedStringArray = []
	var lines := txt.split("\n")
	# Line 0 is the panel title (tool name, mode); the device screen shows the readings.
	for i in range(1, lines.size()):
		var line := lines[i].strip_edges()
		if line == "" or out.size() >= 2:
			continue
		out.append(line.substr(0, 11))
	return "\n".join(out)


# ------------------------------------------------------------------ leads

## Where the leads leave the tool (bottom edge of the held model), in world space.
func _lead_origin() -> Vector3:
	var h: Array = HOLD.get(_tool_id, [])
	var size: Vector3 = h[4] if not h.is_empty() else Vector3(0.05, 0.1, 0.05)
	return _pivot.global_transform * Vector3(0, -size.y * 0.5, 0)


func _draw_leads() -> void:
	var st: SurfaceTool = null
	var mats: Array[String] = []
	var from := _lead_origin()
	var arrays := {}
	for key in LEADS:
		var l: Array = LEADS[key]
		if l[0] != _tool_id or _switch < 0.95:
			continue
		var to: Variant = player.marker_position(key)
		if to == null:
			continue
		var col: Color = l[1]
		var ck := col.to_html()
		if not arrays.has(ck):
			var s := SurfaceTool.new()
			s.begin(Mesh.PRIMITIVE_TRIANGLES)
			arrays[ck] = [s, col]
		_tube(arrays[ck][0], from, to, l[2])
	if arrays.is_empty():
		_leads.mesh = null
		return
	var mesh := ArrayMesh.new()
	for ck in arrays:
		var s: SurfaceTool = arrays[ck][0]
		s.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _lead_mat(arrays[ck][1]))
	_leads.mesh = mesh


func _lead_mat(c: Color) -> StandardMaterial3D:
	var k := c.to_html()
	if not _lead_mats.has(k):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.45
		_lead_mats[k] = m
	return _lead_mats[k]


## A hanging cable from a to b: a catenary-ish curve that droops more when slack.
func _tube(st: SurfaceTool, a: Vector3, b: Vector3, r: float) -> void:
	var dist := a.distance_to(b)
	var sag := clampf(0.35 - dist * 0.05, 0.05, 0.35) + 0.04 * dist
	var segs := 14
	var pts: Array[Vector3] = []
	for i in segs + 1:
		var t := float(i) / segs
		var p := a.lerp(b, t)
		p.y -= sag * 4.0 * t * (1.0 - t)
		pts.append(p)
	var sides := 6
	for i in segs:
		var d := (pts[i + 1] - pts[i]).normalized()
		var u := d.cross(Vector3.UP)
		if u.length() < 0.01:
			u = d.cross(Vector3.RIGHT)
		u = u.normalized()
		var v := d.cross(u).normalized()
		for s in sides:
			var a0 := TAU * s / sides
			var a1 := TAU * (s + 1) / sides
			var o0 := u * cos(a0) + v * sin(a0)
			var o1 := u * cos(a1) + v * sin(a1)
			for q in [[pts[i], o0], [pts[i + 1], o0], [pts[i], o1], [pts[i], o1], [pts[i + 1], o0], [pts[i + 1], o1]]:
				st.set_normal(q[1])
				st.add_vertex((q[0] as Vector3) + (q[1] as Vector3) * r)
