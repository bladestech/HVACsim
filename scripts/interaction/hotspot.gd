class_name Hotspot
extends Area3D
## Something the player can aim at: a test point, a service port, a wire, a pipe, an air grille,
## or an action (panel, switch, part). Tools decide what to do based on `kinds`.
##
## Kinds: "electric", "port", "pipe", "air", "wire", "action".

const LAYER := 2

var id := ""
var label := ""
var kinds: PackedStringArray = []
## Returns {} for no action, or {"text": String, "tool": "" or tool id, "do": Callable}.
var action: Callable = Callable()
var enabled := true:
	set(value):
		enabled = value
		collision_layer = LAYER if value else 0
		if not value:
			set_highlight(0)

var _marker: MeshInstance3D
var _mat: StandardMaterial3D


static func make(parent: Node3D, p_id: String, p_label: String, p_kinds: PackedStringArray,
		pos: Vector3, size: Variant = 0.015) -> Hotspot:
	var h := Hotspot.new()
	h.id = p_id
	h.label = p_label
	h.kinds = p_kinds
	h.name = "HS_" + p_id.replace(".", "_")
	h.position = pos
	parent.add_child(h)
	h._build(size)
	return h


func _build(size: Variant) -> void:
	collision_layer = LAYER
	collision_mask = 0
	monitoring = false
	add_to_group("hotspots")
	var shape := CollisionShape3D.new()
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_marker = MeshInstance3D.new()
	if size is Vector3:
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		var bm := BoxMesh.new()
		bm.size = size
		_marker.mesh = bm
	else:
		var sph := SphereShape3D.new()
		sph.radius = size
		shape.shape = sph
		var sm := SphereMesh.new()
		sm.radius = size * 0.6
		sm.height = size * 1.2
		sm.radial_segments = 12
		sm.rings = 6
		_marker.mesh = sm
	_marker.material_override = _mat
	_marker.visible = false
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shape)
	add_child(_marker)


func has_kind(k: String) -> bool:
	return kinds.has(k)


func get_action() -> Dictionary:
	if action.is_valid():
		return action.call()
	return {}


## 0 = hidden, 1 = faint (a held tool can use this), 2 = aimed at.
func set_highlight(level: int) -> void:
	if _marker == null:
		return
	_marker.visible = level > 0 and not (_marker.mesh is BoxMesh and level == 1)
	# Faint markers respect walls and panels; the aimed one always shows.
	_mat.no_depth_test = level == 2
	if level == 2:
		_mat.albedo_color = Color(0.3, 1.0, 0.9, 0.55)
	else:
		_mat.albedo_color = Color(1.0, 0.85, 0.3, 0.35)
