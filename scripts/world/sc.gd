class_name Sc
extends RefCounted
## Converts sculta coordinates (Z-up) to Godot coordinates (Y-up): (x, y, z) -> (x, z, -y).
## Lets positions be copied straight from the .sculta source files.

static func v(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, z, -y)


## Adds static trimesh collision for each MeshInstance3D under `root`, skipping names in `skip`.
## Returns {mesh_name: StaticBody3D} so callers can toggle bodies (e.g. a removable panel).
static func add_collision(root: Node, skip: PackedStringArray = []) -> Dictionary:
	var bodies := {}
	var meshes := root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		meshes.append(root)
	for n in meshes:
		var mi := n as MeshInstance3D
		if skip.has(mi.name) or mi.mesh == null:
			continue
		var body := StaticBody3D.new()
		body.name = String(mi.name) + "_col"
		var shape := CollisionShape3D.new()
		shape.shape = mi.mesh.create_trimesh_shape()
		body.add_child(shape)
		mi.add_child(body)
		bodies[String(mi.name)] = body
	return bodies


static func set_body_enabled(body: StaticBody3D, enabled: bool) -> void:
	if body:
		body.process_mode = Node.PROCESS_MODE_INHERIT if enabled else Node.PROCESS_MODE_DISABLED
		body.collision_layer = 1 if enabled else 0
