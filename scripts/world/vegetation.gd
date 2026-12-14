class_name Vegetation
extends RefCounted
## Procedural trees, shrubs and grass. Positions passed in are Godot world coordinates.

const LEAVES := preload("res://assets/shaders/leaves.gdshader")
const GRASS := preload("res://assets/shaders/grass.gdshader")

const KINDS := {
	"maple": {"light": Color(0.36, 0.48, 0.16), "dark": Color(0.13, 0.24, 0.07), "lobes": 6, "cards": 90, "card": 1.1},
	"oak": {"light": Color(0.33, 0.42, 0.15), "dark": Color(0.12, 0.2, 0.07), "lobes": 8, "cards": 85, "card": 1.2},
	"spruce": {"light": Color(0.2, 0.32, 0.2), "dark": Color(0.06, 0.13, 0.08), "lobes": 7, "cards": 70, "card": 1.0},
	"ornamental": {"light": Color(0.45, 0.5, 0.2), "dark": Color(0.2, 0.28, 0.1), "lobes": 4, "cards": 60, "card": 0.8},
	"shrub": {"light": Color(0.27, 0.4, 0.15), "dark": Color(0.08, 0.17, 0.06), "lobes": 2, "cards": 55, "card": 0.45},
	"boxwood": {"light": Color(0.22, 0.34, 0.12), "dark": Color(0.06, 0.14, 0.05), "lobes": 1, "cards": 60, "card": 0.4},
}

static var _leaf_mats := {}
static var _grass_mesh: ArrayMesh
static var _grass_mat: ShaderMaterial


static func _leaf_material(kind: String, tint: float) -> ShaderMaterial:
	var key := "%s_%d" % [kind, int(tint * 4.0)]
	if _leaf_mats.has(key):
		return _leaf_mats[key]
	var k: Dictionary = KINDS[kind]
	var m := ShaderMaterial.new()
	m.shader = LEAVES
	var shift := (tint - 0.5) * 0.12
	m.set_shader_parameter("color_light", (k.light as Color) + Color(shift, shift * 0.5, -shift * 0.5))
	m.set_shader_parameter("color_dark", k.dark)
	m.set_shader_parameter("wind_strength", 0.02 if kind in ["shrub", "boxwood"] else 0.06)
	_leaf_mats[key] = m
	return m


## A tree with trunk, branches and a foliage canopy. Returns the tree root node.
static func tree(parent: Node3D, pos: Vector3, height: float, kind: String, rng: RandomNumberGenerator) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = rng.randf() * TAU
	parent.add_child(root)
	var k: Dictionary = KINDS[kind]
	var conifer := kind == "spruce"
	var trunk_h := height * (0.25 if conifer else 0.42)
	var trunk_r := height * 0.028
	var bark := Materials.get_material("bark")

	var trunk := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = trunk_r * (0.35 if conifer else 0.6)
	cm.bottom_radius = trunk_r * 1.15
	cm.height = height * (0.9 if conifer else 0.6)
	cm.radial_segments = 10
	trunk.mesh = cm
	trunk.position.y = cm.height * 0.5
	trunk.material_override = bark
	root.add_child(trunk)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = trunk_r
	cyl.height = trunk_h
	shape.shape = cyl
	shape.position.y = trunk_h * 0.5
	body.add_child(shape)
	root.add_child(body)

	# Canopy lobes.
	var lobes: Array = []
	var crown_c := Vector3(0, trunk_h + (height - trunk_h) * 0.5, 0)
	var n_lobes: int = k.lobes
	for i in n_lobes:
		var c: Vector3
		var r: float
		if conifer:
			var t := float(i) / float(n_lobes - 1)
			c = Vector3(rng.randf_range(-0.2, 0.2), lerpf(trunk_h * 0.8, height - 0.6, t), rng.randf_range(-0.2, 0.2))
			r = lerpf(height * 0.2, height * 0.05, t)
		else:
			var spread := (height - trunk_h) * 0.32
			c = crown_c + Vector3(rng.randf_range(-1, 1) * spread, rng.randf_range(-0.5, 0.8) * spread, rng.randf_range(-1, 1) * spread)
			r = (height - trunk_h) * rng.randf_range(0.26, 0.38) * (1.25 if kind == "oak" else 1.0)
		lobes.append([c, r])
		# A branch from the trunk top toward each broadleaf lobe.
		if not conifer:
			var br := MeshInstance3D.new()
			var bm := CylinderMesh.new()
			var start := Vector3(0, trunk_h * 0.85, 0)
			var dir := c - start
			bm.height = dir.length() * 0.8
			bm.top_radius = trunk_r * 0.15
			bm.bottom_radius = trunk_r * 0.45
			bm.radial_segments = 6
			br.mesh = bm
			br.material_override = bark
			br.transform = Transform3D(_basis_y_to(dir.normalized()), start + dir * 0.4)
			root.add_child(br)

	_foliage(root, lobes, crown_c, k.cards, k.card, _leaf_material(kind, rng.randf()), rng)
	return root


## A low shrub sitting on the ground.
static func shrub(parent: Node3D, pos: Vector3, size: float, kind: String, rng: RandomNumberGenerator) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	var k: Dictionary = KINDS[kind]
	var lobes: Array = []
	for i in int(k.lobes):
		lobes.append([Vector3(rng.randf_range(-0.3, 0.3) * size, size * 0.42, rng.randf_range(-0.3, 0.3) * size), size * rng.randf_range(0.45, 0.6)])
	_foliage(root, lobes, Vector3(0, size * 0.4, 0), k.cards, k.card * size, _leaf_material(kind, rng.randf()), rng)
	return root


static func _foliage(root: Node3D, lobes: Array, center: Vector3, cards_per_lobe: int, card: float,
		mat: ShaderMaterial, rng: RandomNumberGenerator) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(card, card)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = lobes.size() * cards_per_lobe
	var i := 0
	var outer := 0.0
	for l in lobes:
		outer = maxf(outer, ((l[0] as Vector3) - center).length() + float(l[1]))
	for l in lobes:
		var c: Vector3 = l[0]
		var r: float = l[1]
		for j in cards_per_lobe:
			var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
			var rf := 0.5 + 0.5 * sqrt(rng.randf())
			var p := c + d * r * rf * Vector3(1.0, 0.85, 1.0)
			var basis := Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU))
			mm.set_instance_transform(i, Transform3D(basis, p))
			var out := (p - center)
			var depth := clampf(1.0 - out.length() / maxf(outer, 0.01), 0.0, 0.9)
			var wdir := root.global_transform.basis * out.normalized() if root.is_inside_tree() else out.normalized()
			mm.set_instance_custom_data(i, Color(wdir.x, wdir.y, wdir.z, floorf(depth * 10.0) / 10.0 + rng.randf() * 0.09))
			i += 1
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mmi)


static func _basis_y_to(dir: Vector3) -> Basis:
	var up := Vector3.UP
	var axis := up.cross(dir)
	if axis.length() < 0.0001:
		return Basis()
	return Basis(axis.normalized(), up.angle_to(dir))


# ------------------------------------------------------------------ grass

static func _clump_mesh() -> ArrayMesh:
	if _grass_mesh:
		return _grass_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for b in 9:
		var base := Vector3(rng.randf_range(-0.09, 0.09), 0, rng.randf_range(-0.09, 0.09))
		var yaw := rng.randf() * TAU
		var side := Vector3(cos(yaw), 0, sin(yaw))
		var lean := Vector3(-sin(yaw), 0, cos(yaw)) * rng.randf_range(0.02, 0.07)
		var h := rng.randf_range(0.09, 0.17)
		var w := rng.randf_range(0.008, 0.013)
		var n := side.cross(Vector3.UP).normalized()
		var levels := [0.0, 0.4, 0.75]
		var pts := []
		for t: float in levels:
			var c := base + Vector3(0, h * t, 0) + lean * t * t
			var ww := w * (1.0 - t * 0.7)
			pts.append([c - side * ww, c + side * ww, t])
		var tip := base + Vector3(0, h, 0) + lean
		for s in 2:
			var a: Array = pts[s]
			var bb: Array = pts[s + 1]
			_tri(st, a[0], a[2], a[1], a[2], bb[0], bb[2], n)
			_tri(st, a[1], a[2], bb[1], bb[2], bb[0], bb[2], n)
		var top: Array = pts[2]
		_tri(st, top[0], top[2], top[1], top[2], tip, 1.0, n)
	_grass_mesh = st.commit()
	return _grass_mesh


static func _tri(st: SurfaceTool, a: Vector3, ta: float, b: Vector3, tb: float, c: Vector3, tc: float, n: Vector3) -> void:
	for v in [[a, ta], [b, tb], [c, tc]]:
		st.set_normal(n)
		st.set_uv(Vector2(0.5, v[1]))
		st.add_vertex(v[0])


## Fills `area` (sculta X/Y rect) with grass, skipping `exclude` rects. Built in 8 m chunks
## that stop drawing beyond ~45 m.
static func grass(parent: Node3D, area: Rect2, exclude: Array[Rect2], per_m2: float, rng: RandomNumberGenerator) -> void:
	if _grass_mat == null:
		_grass_mat = ShaderMaterial.new()
		_grass_mat.shader = GRASS
	var mesh := _clump_mesh()
	var chunk := 8.0
	var x := area.position.x
	while x < area.end.x:
		var y := area.position.y
		while y < area.end.y:
			var cr := Rect2(x, y, minf(chunk, area.end.x - x), minf(chunk, area.end.y - y))
			var xforms: Array[Transform3D] = []
			var n := int(cr.get_area() * per_m2)
			for i in n:
				var p := Vector2(cr.position.x + rng.randf() * cr.size.x, cr.position.y + rng.randf() * cr.size.y)
				var skip := false
				for e in exclude:
					if e.has_point(p):
						skip = true
						break
				if skip:
					continue
				var s := rng.randf_range(0.8, 1.25)
				var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
				xforms.append(Transform3D(b, Sc.v(p.x, p.y, -0.02)))
			if not xforms.is_empty():
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.use_custom_data = true
				mm.mesh = mesh
				mm.instance_count = xforms.size()
				for i in xforms.size():
					mm.set_instance_transform(i, xforms[i])
					mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), 0, 0))
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				mmi.material_override = _grass_mat
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mmi.visibility_range_end = 45.0
				mmi.visibility_range_end_margin = 8.0
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				parent.add_child(mmi)
			y += chunk
		x += chunk
