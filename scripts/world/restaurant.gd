extends Node3D
## A restaurant's back room and the alley behind it: the commercial job site for walk-in calls.
## Uses assets/models/restaurant_backroom.glb when it exists; otherwise builds a plain stand-in
## room so the site always works. Coordinates are sculta (Sc.v): room interior x 0..10,
## y 0..8, front wall (back door) at y 0 facing the alley at y < 0.

const MODEL_PATH := "res://assets/models/restaurant_backroom.glb"
const NO_COLLISION := ["rb_lights", "rb_ceiling", "rb_wallpack", "rb_alley", "rb_floor",
	"rb_platform_ladder", "rb_mats", "rb_drains"]
const ROOM_W := 10.0
const ROOM_D := 8.0
const ROOM_H := 3.2

var _mats := {}


func _ready() -> void:
	if ResourceLoader.exists(MODEL_PATH):
		var model: Node3D = (load(MODEL_PATH) as PackedScene).instantiate()
		add_child(model)
		Materials.apply(model)
		Sc.add_collision(model, NO_COLLISION)
		_floor_collision()
		var door := model.get_node_or_null("rb_back_door") as Node3D
		if door:
			door.rotation_degrees.y = -100.0  # Swing out into the alley on the left hinge.
	else:
		_build_stand_in()
	_platform_collision()
	_lights()


func _mat(n: String, c: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	if not _mats.has(n):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metal
		_mats[n] = m
	return _mats[n]


## A box from sculta min/max corners, with collision.
func _box(a: Vector3, b: Vector3, mat: Material, collide := true) -> MeshInstance3D:
	var lo := Vector3(minf(a.x, b.x), minf(a.y, b.y), minf(a.z, b.z))
	var hi := Vector3(maxf(a.x, b.x), maxf(a.y, b.y), maxf(a.z, b.z))
	var size_s := hi - lo
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(size_s.x, size_s.z, size_s.y)
	mi.mesh = bm
	mi.material_override = mat
	mi.position = Sc.v((lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, (lo.z + hi.z) * 0.5)
	add_child(mi)
	if collide:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = bm.size
		cs.shape = sh
		body.add_child(cs)
		mi.add_child(body)
	return mi


func _floor_collision() -> void:
	# Ground under the room and the alley, so nothing falls through gaps in the model.
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(40, 0.2, 40)
	cs.shape = sh
	cs.position = Vector3(5, -0.1, 0)
	body.add_child(cs)
	add_child(body)


func _build_stand_in() -> void:
	var block := _mat("block_paint", Color(0.82, 0.8, 0.74), 0.85)
	var brick := _mat("brick", Color(0.55, 0.35, 0.27), 0.9)
	var conc := _mat("concrete", Color(0.6, 0.6, 0.58), 0.6)
	var asphalt := _mat("asphalt", Color(0.16, 0.16, 0.17), 0.95)
	var tile := _mat("ceiling_tile", Color(0.93, 0.93, 0.9), 0.95)
	var steel := _mat("stainless", Color(0.78, 0.79, 0.8), 0.35, 0.8)
	var green := _mat("dumpster", Color(0.12, 0.28, 0.16), 0.6, 0.3)
	var door := _mat("door_steel", Color(0.35, 0.37, 0.4), 0.5, 0.5)
	_floor_collision()
	_box(Vector3(-0.2, -0.2, -0.04), Vector3(ROOM_W + 0.2, ROOM_D + 0.2, 0.0), conc, false)
	_box(Vector3(-15, -7, -0.06), Vector3(25, -0.2, -0.01), asphalt, false)
	# Walls: front (with back door gap x 1.0..2.0 and roll-up x 3.75..6.25), sides, back.
	_box(Vector3(-0.2, -0.2, 0), Vector3(1.0, 0.0, ROOM_H), brick)
	_box(Vector3(2.0, -0.2, 0), Vector3(3.75, 0.0, ROOM_H), brick)
	_box(Vector3(6.25, -0.2, 0), Vector3(ROOM_W + 0.2, 0.0, ROOM_H), brick)
	_box(Vector3(1.0, -0.2, 2.1), Vector3(2.0, 0.0, ROOM_H), brick)
	_box(Vector3(3.75, -0.12, 0), Vector3(6.25, -0.06, 2.7), door)   # roll-up door, closed
	_box(Vector3(3.75, -0.2, 2.7), Vector3(6.25, 0.0, ROOM_H), brick)
	_box(Vector3(-0.2, 0, 0), Vector3(0.0, ROOM_D, ROOM_H), block)
	_box(Vector3(ROOM_W, 0, 0), Vector3(ROOM_W + 0.2, ROOM_D, ROOM_H), block)
	_box(Vector3(-0.2, ROOM_D, 0), Vector3(ROOM_W + 0.2, ROOM_D + 0.2, ROOM_H), block)
	_box(Vector3(-0.2, -0.2, ROOM_H), Vector3(ROOM_W + 0.2, ROOM_D + 0.2, ROOM_H + 0.25), tile)
	# A few props so the room reads as a kitchen back room.
	_box(Vector3(0.2, 1.0, 0), Vector3(0.9, 3.4, 0.9), steel)       # prep table
	_box(Vector3(0.2, 4.0, 0), Vector3(0.9, 6.2, 0.95), steel)      # 3-compartment sink
	_box(Vector3(2.5, 7.2, 0), Vector3(5.0, 7.8, 1.9), _mat("wire_shelf", Color(0.7, 0.7, 0.68), 0.5, 0.6))
	_box(Vector3(6.5, -3.4, 0), Vector3(8.3, -1.6, 1.4), green)      # dumpster
	_box(Vector3(0.6, -1.2, 0), Vector3(1.0, -0.8, 0.8), _mat("crate", Color(0.15, 0.35, 0.7), 0.7))


## Walkable stairs up to the rolling platform beside the walk-in (sculta x 8.55..9.35).
func _platform_collision() -> void:
	var yellow := _mat("safety_yellow", Color(0.85, 0.7, 0.12), 0.6, 0.3)
	var has_model := ResourceLoader.exists(MODEL_PATH)
	# Platform deck at 1.3 m.
	var deck := _box(Vector3(8.55, 6.1, 1.24), Vector3(9.35, 7.1, 1.3), yellow)
	deck.visible = not has_model
	# Six treads climbing toward +y, each 0.217 m up and 0.233 m deep.
	for i in 6:
		var y0 := 4.7 + i * 0.233
		var top := 0.217 * (i + 1)
		var tread := _box(Vector3(8.55, y0, top - 0.04), Vector3(9.35, y0 + 0.233, top), yellow)
		tread.visible = not has_model
	# An invisible ramp under the treads so the player walks up smoothly.
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	var run := 6.1 - 4.7
	var rise := 1.3
	var length := sqrt(run * run + rise * rise)
	sh.size = Vector3(0.8, 0.04, length)
	cs.shape = sh
	body.add_child(cs)
	body.position = Sc.v(8.95, 4.7 + run * 0.5, rise * 0.5)
	body.rotation.x = atan2(rise, run)
	add_child(body)
	# Handrails on the open sides of the deck (keep the player from walking off).
	for r in [[Vector3(9.33, 6.1, 1.3), Vector3(9.37, 7.1, 2.3)], [Vector3(8.55, 7.08, 1.3), Vector3(9.35, 7.12, 2.3)]]:
		var rail := _box(r[0], r[1], yellow)
		rail.visible = not has_model


func _lights() -> void:
	for p in [[2.075, 2.355], [7.075, 2.355], [2.075, 6.045], [4.575, 4.2]]:
		var l := OmniLight3D.new()
		l.position = Sc.v(p[0], p[1], 3.0)
		l.light_color = Color(0.95, 0.97, 1.0)
		l.light_energy = 1.1
		l.omni_range = 7.0
		l.shadow_enabled = true
		add_child(l)
	var wp := SpotLight3D.new()
	wp.position = Sc.v(1.5, -0.3, 2.6)
	wp.rotation_degrees.x = -70.0
	wp.light_energy = 2.0
	wp.spot_range = 8.0
	add_child(wp)
