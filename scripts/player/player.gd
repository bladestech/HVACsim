extends CharacterBody3D
## First-person technician: movement, aiming at hotspots, the tool belt and the parts pouch.

signal tool_changed(index: int)
signal target_changed(h: Hotspot)

const WALK := 2.4
const SPRINT := 4.2
const CROUCH_WALK := 1.2
const EYE := 1.62
const CROUCH_EYE := 1.05
const REACH := 2.3
const GRAVITY := 9.8
const MARKER_COLORS := {
	"red": Color(0.9, 0.1, 0.1), "black": Color(0.08, 0.08, 0.08), "clamp": Color(0.95, 0.75, 0.1),
	"hose_low": Color(0.15, 0.35, 0.95), "hose_high": Color(0.9, 0.15, 0.15),
	"clamp_suction": Color(0.95, 0.55, 0.1), "clamp_liquid": Color(0.95, 0.55, 0.1),
}

var tools: Array[Tool] = []
var current := 0
var inventory := {}         ## part id -> count in the pouch
var parts_taken := {}       ## part id -> count taken from the van this job
var target: Hotspot
var ui_open := false
var sys: SplitSystem

var _head: Node3D
var _cam: Camera3D
var _markers := {}
var _eye := EYE
var _shake := 0.0
var _faint_timer := 0.0
var _faint: Array[Hotspot] = []
var _view: ViewModel


func _ready() -> void:
	add_to_group("player")
	sys = SystemHost.find(self).system
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	add_child(shape)
	_head = Node3D.new()
	_head.name = "Head"
	_head.position.y = EYE
	add_child(_head)
	_cam = Camera3D.new()
	_cam.fov = 75.0
	_cam.near = 0.03
	_cam.current = true
	_head.add_child(_cam)
	floor_snap_length = 0.3
	_view = ViewModel.new()
	_view.player = self
	_cam.add_child(_view)

	tools = [HandTool.new("hands", "Hands"), Multimeter.new(), ClampMeter.new(), Gauges.new(),
		Thermometer.new(), LeakDetector.new(), HandTool.new("screwdriver", "Screwdriver")]
	for t in tools:
		t.player = self
		t.sys = sys
	Events.overlay_changed.connect(_on_overlay_changed)
	Events.shocked.connect(func(_s: String) -> void: _shake = 0.6)
	if not GameState.dev_shot:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func current_tool() -> Tool:
	return tools[current]


func select_tool(i: int) -> void:
	if i == current or i < 0 or i >= tools.size():
		return
	tools[current].holster()
	current = i
	_view.switch_to(i)
	tool_changed.emit(i)


func _on_overlay_changed(open: bool) -> void:
	ui_open = open
	if not GameState.dev_shot:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if ui_open:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var s := GameState.mouse_sensitivity
		rotate_y(deg_to_rad(-event.relative.x * s))
		_head.rotation.x = clampf(_head.rotation.x - deg_to_rad(event.relative.y * s), deg_to_rad(-88), deg_to_rad(88))
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				else:
					current_tool().primary(target)
			MOUSE_BUTTON_RIGHT:
				current_tool().secondary(target)
			MOUSE_BUTTON_WHEEL_UP:
				select_tool((current - 1 + tools.size()) % tools.size())
			MOUSE_BUTTON_WHEEL_DOWN:
				select_tool((current + 1) % tools.size())
	elif event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.physical_keycode
		if k >= KEY_1 and k <= KEY_7:
			select_tool(k - KEY_1)
		match k:
			KEY_E:
				if target and target.has_kind("action"):
					do_action(target)
			KEY_R:
				current_tool().cycle_mode()
			KEY_TAB:
				Events.open_overlay.emit("notebook")
			KEY_J:
				Events.open_overlay.emit("tablet")
			KEY_ESCAPE:
				Events.open_overlay.emit("pause")


func _physics_process(delta: float) -> void:
	var crouch := Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_C)
	_eye = move_toward(_eye, CROUCH_EYE if crouch else EYE, delta * 3.0)
	_head.position.y = _eye
	if _shake > 0.0:
		_shake -= delta
		_cam.h_offset = randf_range(-1, 1) * _shake * 0.05
		_cam.v_offset = randf_range(-1, 1) * _shake * 0.05
	else:
		_cam.h_offset = 0.0
		_cam.v_offset = 0.0

	var input := Vector2.ZERO
	if not ui_open:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var speed := CROUCH_WALK if crouch else (SPRINT if Input.is_key_pressed(KEY_SHIFT) else WALK)
	var dir := (transform.basis * Vector3(input.x, 0, input.y)).normalized()
	velocity.x = move_toward(velocity.x, dir.x * speed, delta * 20.0)
	velocity.z = move_toward(velocity.z, dir.z * speed, delta * 20.0)
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	move_and_slide()

	_update_target()
	current_tool().update(delta)


func _update_target() -> void:
	var space := get_world_3d().direct_space_state
	var from := _cam.global_position
	var to := from - _cam.global_basis.z * REACH
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | Hotspot.LAYER)
	q.collide_with_areas = true
	q.exclude = [get_rid()]
	var found: Hotspot = null
	for i in 6:
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		var h := hit.collider as Hotspot
		if h == null:
			break  # a wall or a solid part is in the way
		if h.enabled and (current_tool().accepts(h) or h.has_kind("action")):
			found = h
			break
		var ex := q.exclude
		ex.append(hit.rid)
		q.exclude = ex
	if found != target:
		if is_instance_valid(target):
			target.set_highlight(1 if _faint.has(target) else 0)
		target = found
		if target:
			target.set_highlight(2)
		target_changed.emit(target)

	_faint_timer -= get_physics_process_delta_time()
	if _faint_timer <= 0.0:
		_faint_timer = 0.25
		_update_faint()


## Dimly marks the points the held tool can use, so small terminals are findable.
func _update_faint() -> void:
	for h in _faint:
		if is_instance_valid(h) and h != target:
			h.set_highlight(0)
	_faint.clear()
	var t := current_tool()
	if t is HandTool:
		return
	for n in get_tree().get_nodes_in_group("hotspots"):
		var h := n as Hotspot
		if h.enabled and t.accepts(h) and h.global_position.distance_to(_cam.global_position) < 3.0:
			_faint.append(h)
			if h != target:
				h.set_highlight(1)


func do_action(h: Hotspot) -> void:
	var a := h.get_action()
	if a.is_empty():
		return
	var need: String = a.get("tool", "")
	if need != "" and current_tool().tool_id() != need:
		Events.notify("You need your screwdriver for that. Press 7.")
		return
	(a.do as Callable).call()


## Where a sniffing tool's tip is: on the aimed surface if close, else ~0.6 m ahead.
func tool_tip_position() -> Vector3:
	var space := get_world_3d().direct_space_state
	var from := _cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from - _cam.global_basis.z * 1.2, 1)
	q.exclude = [get_rid()]
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		return hit.position + _cam.global_basis.z * 0.03
	return from - _cam.global_basis.z * 0.6


## World position of a probe/hose marker, or null if it isn't attached.
func marker_position(key: String) -> Variant:
	var m: Node3D = _markers.get(key)
	return m.global_position if m else null


func set_marker(key: String, pos: Variant) -> void:
	if pos == null:
		if _markers.has(key):
			_markers[key].queue_free()
			_markers.erase(key)
		return
	var m: MeshInstance3D = _markers.get(key)
	if m == null:
		m = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.008
		sm.height = 0.016
		m.mesh = sm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = MARKER_COLORS.get(key, Color(0.95, 0.95, 0.95))
		mat.roughness = 0.4
		m.material_override = mat
		m.top_level = true
		add_child(m)
		_markers[key] = m
	m.global_position = pos


# --- Parts pouch -------------------------------------------------------------

func has_part(p: String) -> bool:
	return int(inventory.get(p, 0)) > 0


func take_part(p: String) -> void:
	inventory[p] = int(inventory.get(p, 0)) + 1
	parts_taken[p] = int(parts_taken.get(p, 0)) + 1


func return_part(p: String) -> void:
	if has_part(p):
		inventory[p] = int(inventory[p]) - 1
		parts_taken[p] = int(parts_taken.get(p, 0)) - 1


func use_part(p: String) -> void:
	if has_part(p):
		inventory[p] = int(inventory[p]) - 1
