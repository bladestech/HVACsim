extends SceneTree
## Lists the distinct material names used by each imported model.
## godot --headless --path . -s tools/dump_materials.gd

func _init() -> void:
	for f in DirAccess.get_files_at("res://assets/models"):
		if not f.ends_with(".glb"):
			continue
		var scene: Node = load("res://assets/models/" + f).instantiate()
		var names := {}
		for mi in scene.find_children("*", "MeshInstance3D", true, false):
			var m: Mesh = mi.mesh
			for s in m.get_surface_count():
				var mat := m.surface_get_material(s)
				names[mat.resource_name if mat else "<none>"] = true
		print(f, ": ", ", ".join(PackedStringArray(names.keys())))
		scene.free()
	quit()
