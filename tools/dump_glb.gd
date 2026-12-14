extends SceneTree
## Prints node names and world AABBs of an imported model.
## godot --headless --path . -s tools/dump_glb.gd -- res://assets/models/x.glb

func _init() -> void:
	var path := OS.get_cmdline_user_args()[0]
	var scene: Node3D = load(path).instantiate()
	root.add_child(scene)
	_dump(scene, 0)
	quit()


func _dump(n: Node, depth: int) -> void:
	var line := "  ".repeat(depth) + n.name + " (" + n.get_class() + ")"
	if n is MeshInstance3D:
		var aabb: AABB = n.transform * n.get_aabb()
		line += "  min=%s max=%s" % [aabb.position.snappedf(0.01), aabb.end.snappedf(0.01)]
	print(line)
	for c in n.get_children():
		_dump(c, depth + 1)
