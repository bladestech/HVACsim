extends Node3D
## The street around the job site: road, curbs, sidewalks, neighbor houses, yards, trees,
## fences, mailboxes, streetlights, utility poles and parked cars.
## Coordinates are sculta/house coordinates (X east, Y north, Z up), converted with Sc.v.
## The job house occupies X 0..12, Y 0..9 and faces the street to the south.

const HOUSE := preload("res://assets/models/house_ranch.glb")
const CONDENSER := preload("res://assets/models/condenser_basic.glb")
const PROPS := preload("res://assets/models/street_props.glb")

const ROAD_N := -16.6        ## North edge of the asphalt (curb line).
const ROAD_S := -25.4
const WALK_N := Vector2(-14.5, -13.0)
const WALK_S := Vector2(-28.9, -27.4)
const SOUTH_FRONT := -41.9   ## Front wall line of the houses across the street.

## North-side neighbors: [x offset, siding, roof]
const NORTH := [[-44.0, "siding_gray", "shingles"], [-22.0, "siding_blue", "shingles_brown"],
	[22.0, "siding_sage", "shingles"], [44.0, "siding_yellow", "shingles_brown"]]
## South side (rotated 180°, so the house spans ox-12..ox): [x origin, siding, roof]
const SOUTH := [[-12.0, "siding_yellow", "shingles"], [10.0, "siding_gray", "shingles_brown"],
	[32.0, "siding_blue", "shingles"], [54.0, "siding_sage", "shingles"]]

var rng := RandomNumberGenerator.new()
var _props: Node3D
var _grass_exclude: Array[Rect2] = []


func _ready() -> void:
	rng.seed = 2026
	_props = PROPS.instantiate()
	_build_ground()
	_build_houses()
	_build_street_furniture()
	_build_fences()
	_build_trees()
	_build_grass()
	_props.free()


# ------------------------------------------------------------------ helpers

## A textured box in sculta coordinates: center (x, y, z), size (sx, sy, sz).
func _box(mat: String, center: Vector3, size: Vector3, collide := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(size.x, size.z, size.y)
	mi.mesh = bm
	mi.material_override = Materials.get_material(mat)
	mi.position = Sc.v(center.x, center.y, center.z)
	add_child(mi)
	if collide:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = bm.size
		cs.shape = shape
		body.add_child(cs)
		mi.add_child(body)
	return mi


## Copies a named part from street_props.glb.
func _prop(part: String, pos: Vector3, yaw_deg := 0.0, remap := {}) -> Node3D:
	var src: MeshInstance3D = _props.get_node(part)
	var mi := MeshInstance3D.new()
	mi.mesh = src.mesh
	mi.position = Sc.v(pos.x, pos.y, pos.z)
	mi.rotation_degrees.y = yaw_deg
	add_child(mi)
	Materials.apply(mi, remap)
	return mi


func _props_group(parts: Array, pos: Vector3, yaw_deg := 0.0, remap := {}, collide_part := "") -> void:
	for p in parts:
		var mi := _prop(p, pos, yaw_deg, remap)
		if p == collide_part:
			Sc.add_collision(mi)


# ------------------------------------------------------------------ ground, road

func _build_ground() -> void:
	# Lawns north and south of the road (the road sits 12 cm lower, behind curbs).
	_box("lawn", Vector3(5, (ROAD_N + 120.0) * 0.5, -0.07), Vector3(260, 120.0 - ROAD_N, 0.1))
	_box("lawn", Vector3(5, (ROAD_S - 120.0) * 0.5, -0.07), Vector3(260, 120.0 + ROAD_S, 0.1))
	_box("asphalt", Vector3(5, (ROAD_N + ROAD_S) * 0.5, -0.17), Vector3(260, ROAD_N - ROAD_S, 0.1))
	# Curbs.
	_box("concrete", Vector3(5, ROAD_N + 0.08, -0.05), Vector3(260, 0.16, 0.16))
	_box("concrete", Vector3(5, ROAD_S - 0.08, -0.05), Vector3(260, 0.16, 0.16))
	# Faded center line, dashed.
	var x := -120.0
	while x < 130.0:
		_box("road_paint", Vector3(x, (ROAD_N + ROAD_S) * 0.5, -0.118), Vector3(3.0, 0.1, 0.01), false)
		x += 9.0
	# Sidewalks.
	_box("concrete", Vector3(5, (WALK_N.x + WALK_N.y) * 0.5, -0.01), Vector3(260, 1.5, 0.06))
	_box("concrete", Vector3(5, (WALK_S.x + WALK_S.y) * 0.5, -0.01), Vector3(260, 1.5, 0.06))
	# Our driveway apron, through the parkway to the curb.
	_apron(9.6, -14.0, ROAD_N)
	_exclude_lot(0.0)

	_grass_exclude.append(Rect2(-200, WALK_N.x, 400, WALK_N.y - WALK_N.x))
	_grass_exclude.append(Rect2(-200, WALK_S.x, 400, WALK_S.y - WALK_S.x))


## Keeps grass off a north-side lot's house, driveway, walkway and condenser pad.
func _exclude_lot(ox: float) -> void:
	_grass_exclude.append(Rect2(ox + 7.6, -16.6, 4.0, 16.6))
	_grass_exclude.append(Rect2(ox + 3.9, -4.0, 1.2, 4.0))
	_grass_exclude.append(Rect2(ox + 4.4, -4.0, 4.2, 1.2))
	_grass_exclude.append(Rect2(ox - 0.3, -0.3, 12.6, 9.6))
	_grass_exclude.append(Rect2(ox - 1.6, 7.0, 1.2, 1.2))


func _apron(x: float, y_from: float, y_to: float) -> void:
	_box("concrete", Vector3(x, (y_from + y_to) * 0.5, -0.01), Vector3(4.0, absf(y_from - y_to), 0.06))


# ------------------------------------------------------------------ houses

func _build_houses() -> void:
	for h in NORTH:
		var ox: float = h[0]
		_house(Sc.v(ox, 0, 0), 0.0, {"siding": h[1], "shingles": h[2]})
		_apron(ox + 9.6, -14.0, ROAD_N)
		_exclude_lot(ox)

		_neighbor_condenser(Sc.v(ox - 1.0, 7.6, 0.06), 0.0)
		_foundation_shrubs(ox, 1.0)
		_props_group(["mailbox_post", "mailbox", "mailbox_flag"], Vector3(ox + 7.0, -16.0, 0), 90.0)
	_props_group(["mailbox_post", "mailbox", "mailbox_flag"], Vector3(7.0, -16.0, 0), 90.0)
	_foundation_shrubs(0.0, 1.0)

	for h in SOUTH:
		var ox: float = h[0]
		_house(Sc.v(ox, SOUTH_FRONT, 0), 180.0, {"siding": h[1], "shingles": h[2]})
		var dx := ox - 9.6
		_apron(dx, SOUTH_FRONT + 14.0, ROAD_S)
		_grass_exclude.append(Rect2(dx - 2.0, SOUTH_FRONT, 4.0, ROAD_S - SOUTH_FRONT))
		_grass_exclude.append(Rect2(ox - 5.1, SOUTH_FRONT, 1.2, 4.0))
		_grass_exclude.append(Rect2(ox - 8.4, SOUTH_FRONT + 2.8, 4.0, 1.2))
		_neighbor_condenser(Sc.v(ox + 1.0, SOUTH_FRONT - 7.6, 0.06), 180.0)
		_props_group(["mailbox_post", "mailbox", "mailbox_flag"], Vector3(ox - 7.0, -26.0, 0), -90.0)
		_foundation_shrubs_south(ox)


func _house(pos: Vector3, yaw: float, remap: Dictionary) -> void:
	var n: Node3D = HOUSE.instantiate()
	n.position = pos
	n.rotation_degrees.y = yaw
	add_child(n)
	Materials.apply(n, remap)
	Sc.add_collision(n, PackedStringArray(["registers", "register_living", "thermostat", "thermostat_screen",
		"baseboards", "floor_wood", "floor_carpet", "trim", "fascia", "front_door", "bedding", "sofa",
		"coffee_table", "tv_stand", "dining", "beds", "counters", "countertop", "fridge"]))


func _neighbor_condenser(pos: Vector3, yaw: float) -> void:
	var c: Node3D = CONDENSER.instantiate()
	c.position = pos
	c.rotation_degrees.y = yaw
	add_child(c)
	Materials.apply(c)

	Sc.add_collision(c, PackedStringArray(["fan", "grille_bars", "line_suction", "line_liquid", "whip"]))


## Mulch beds and shrubs along the front wall, either side of the walkway.
func _foundation_shrubs(ox: float, _side: float) -> void:
	_box("mulch", Vector3(ox + 2.0, -0.75, -0.005), Vector3(3.6, 1.3, 0.04), false)
	_box("mulch", Vector3(ox + 6.4, -0.75, -0.005), Vector3(2.6, 1.3, 0.04), false)
	_grass_exclude.append(Rect2(ox + 0.2, -1.4, 3.6, 1.4))
	_grass_exclude.append(Rect2(ox + 5.1, -1.4, 2.6, 1.4))
	for sx in [0.8, 2.0, 3.2, 5.7, 7.0]:
		var kind := "boxwood" if rng.randf() < 0.6 else "shrub"
		Vegetation.shrub(self, Sc.v(ox + sx + rng.randf_range(-0.1, 0.1), -0.75, -0.02), rng.randf_range(0.8, 1.15), kind, rng)


func _foundation_shrubs_south(ox: float) -> void:
	var y := SOUTH_FRONT + 0.75
	_box("mulch", Vector3(ox - 2.0, y, -0.005), Vector3(3.6, 1.3, 0.04), false)
	for sx in [0.8, 2.0, 3.2]:
		Vegetation.shrub(self, Sc.v(ox - sx, y, -0.02), rng.randf_range(0.8, 1.15), "boxwood", rng)


# ------------------------------------------------------------------ street furniture

func _build_street_furniture() -> void:
	for x in [-30.0, 5.0, 40.0, 75.0]:
		_props_group(["streetlight", "streetlight_lens"], Vector3(x, -15.6, 0), 90.0, {}, "streetlight")
	var poles := [-62.0, -27.0, 15.0, 50.0, 85.0]
	for x in poles:
		_props_group(["utility_pole", "pole_insulators"], Vector3(x, -26.4, 0), 0.0, {}, "utility_pole")
	_props_group(["pole_transformer"], Vector3(15.0, -26.4, 0))
	# Three conductors between poles, sagging.
	for i in poles.size() - 1:
		for k in 3:
			var off := -1.15 + 1.15 * k
			_wire(Sc.v(poles[i] + off, -26.4, 10.02), Sc.v(poles[i + 1] + off, -26.4, 10.02), 0.45, 0.012)
	# Service drop from the pole across the street to our house.
	_wire(Sc.v(15.0, -26.0, 8.6), Sc.v(11.5, -0.1, 3.0), 0.9, 0.014)
	_props_group(["hydrant"], Vector3(19.0, -15.4, 0), 0.0, {}, "hydrant")
	_props_group(["trash_bin"], Vector3(12.55, 2.2, 0), 90.0, {}, "trash_bin")
	_props_group(["trash_bin"], Vector3(12.55, 3.0, 0), 90.0, {}, "trash_bin")
	# Parked cars.
	var car := ["car_body", "car_glass", "car_wheels", "car_rims", "car_lights", "car_taillights"]
	_props_group(car, Vector3(-12.4, -6.0, 0), 90.0, {"car_red": "car_blue"}, "car_body")
	_props_group(car, Vector3(31.6, -5.0, 0), -90.0, {"car_red": "car_silver"}, "car_body")
	_props_group(car, Vector3(38.0, ROAD_N - 1.2, 0), 0.0, {}, "car_body")
	_props_group(car, Vector3(0.4, SOUTH_FRONT + 6.0, 0), 90.0, {"car_red": "car_silver"}, "car_body")


## A sagging cable between two world points.
func _wire(a: Vector3, b: Vector3, sag: float, radius: float) -> void:
	var pts: Array[Vector3] = []
	var segs := 16
	for i in segs + 1:
		var t := float(i) / segs
		var p := a.lerp(b, t)
		p.y -= sag * 4.0 * t * (1.0 - t)
		pts.append(p)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 5
	for i in segs:
		var d := (pts[i + 1] - pts[i]).normalized()
		var u := d.cross(Vector3.UP).normalized()
		var v := d.cross(u).normalized()
		for s in sides:
			var a0 := TAU * s / sides
			var a1 := TAU * (s + 1) / sides
			var o0 := (u * cos(a0) + v * sin(a0)) * radius
			var o1 := (u * cos(a1) + v * sin(a1)) * radius
			for q in [[pts[i] + o0, o0], [pts[i + 1] + o0, o0], [pts[i] + o1, o1],
					[pts[i] + o1, o1], [pts[i + 1] + o0, o0], [pts[i + 1] + o1, o1]]:
				st.set_normal((q[1] as Vector3).normalized())
				st.add_vertex(q[0])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Materials.get_material("trim_black")
	add_child(mi)


func _build_fences() -> void:
	# Back fence behind the north lots, and side fences between yards.
	_fence(Vector2(-55, 21.0), Vector2(67, 21.0))
	for x in [-27.0, -5.0, 17.0, 39.0]:
		_fence(Vector2(x, 10.0), Vector2(x, 21.0))


func _fence(a: Vector2, b: Vector2) -> void:
	var len := a.distance_to(b)
	var dir := (b - a) / len
	var n := int(ceil(len / 2.4))
	for i in n + 1:
		var p := a + dir * minf(i * 2.4, len)
		_box("wood_fence", Vector3(p.x, p.y, 0.9), Vector3(0.09, 0.09, 1.85))
	var mid := (a + b) * 0.5
	var size := Vector3(len, 0.025, 1.75) if absf(dir.x) > 0.5 else Vector3(0.025, len, 1.75)
	_box("wood_fence", Vector3(mid.x, mid.y, 0.95), size)



# ------------------------------------------------------------------ trees and grass

func _build_trees() -> void:
	# Street trees in the parkways.
	var x := -60.0
	while x < 80.0:
		if absf(x - 9.6) > 3.0:
			Vegetation.tree(self, Sc.v(x + rng.randf_range(-1, 1), -15.55, -0.02), rng.randf_range(7.5, 10.0), "maple", rng)
		x += 14.0
	x = -53.0
	while x < 80.0:
		Vegetation.tree(self, Sc.v(x + rng.randf_range(-1, 1), -26.4, -0.02), rng.randf_range(7.0, 9.5), "maple", rng)
		x += 16.0
	# Front-yard trees.
	for ox in [-44.0, -22.0, 0.0, 22.0, 44.0]:
		var kind: String = ["oak", "ornamental", "maple"][rng.randi() % 3]
		var tx: float = ox + 3.0 + rng.randf_range(-1.0, 1.0)
		Vegetation.tree(self, Sc.v(tx, -7.5, -0.02), rng.randf_range(5.0, 9.0) if kind != "ornamental" else 4.5, kind, rng)
	for ox in [-12.0, 10.0, 32.0, 54.0]:
		Vegetation.tree(self, Sc.v(ox - 3.0, SOUTH_FRONT + 7.0, -0.02), rng.randf_range(6.0, 9.0), "oak", rng)
	# Backyards and a wooded belt behind, to close off the horizon.
	for ox in [-44.0, -22.0, 0.0, 22.0, 44.0]:
		Vegetation.tree(self, Sc.v(ox + rng.randf_range(2, 10), rng.randf_range(14, 19), -0.02), rng.randf_range(8, 12), "maple" if rng.randf() < 0.5 else "spruce", rng)
	for i in 46:
		var p := Vector2(rng.randf_range(-70, 85), rng.randf_range(24, 48))
		Vegetation.tree(self, Sc.v(p.x, p.y, -0.02), rng.randf_range(10, 16), ["oak", "maple", "spruce"][rng.randi() % 3], rng)
	for i in 34:
		var p := Vector2(rng.randf_range(-70, 85), rng.randf_range(-75, -56))
		Vegetation.tree(self, Sc.v(p.x, p.y, -0.02), rng.randf_range(10, 16), ["oak", "maple", "spruce"][rng.randi() % 3], rng)


func _build_grass() -> void:
	Vegetation.grass(self, Rect2(-40, ROAD_N + 0.2, 95, 21.0 - ROAD_N), _grass_exclude, 9.0, rng)
	Vegetation.grass(self, Rect2(-30, SOUTH_FRONT, 90, ROAD_S - 0.2 - SOUTH_FRONT), _grass_exclude, 6.0, rng)
