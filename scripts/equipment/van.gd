extends Node3D
## The company service van: parts and supplies come from the back.

const MODEL := preload("res://assets/models/van_service.glb")


func _ready() -> void:
	var model: Node3D = MODEL.instantiate()
	add_child(model)
	Materials.apply(model)
	Sc.add_collision(model, PackedStringArray(["logo", "tagline", "stripe", "headlights", "hubs", "ladder_rack"]))
	var h := Hotspot.make(self, "van.rear", "Van (parts and supplies)", PackedStringArray(["action"]),
		Sc.v(-2.62, 0, 1.3), Vector3(0.1, 1.6, 1.8))
	h.action = func() -> Dictionary:
		return {"text": "Open the van", "tool": "", "do": func() -> void: Events.open_overlay.emit("van")}
