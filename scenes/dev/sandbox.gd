extends Node3D
## Dev sandbox: shows generated models under realistic lighting.
## Orbit camera: right-drag to orbit, wheel to zoom.
## Run with `-- --screenshot=<path>` to save one frame and quit (used to check the pipeline).

@onready var _pivot: Node3D = $CameraPivot
@onready var _cam: Camera3D = $CameraPivot/Camera3D

var _yaw := -35.0
var _pitch := -20.0
var _dist := 3.0


func _ready() -> void:
	_apply_camera()
	var shot := _arg_value("--screenshot")
	if shot != "":
		_take_screenshot(shot)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_yaw -= event.relative.x * 0.3
		_pitch = clampf(_pitch - event.relative.y * 0.3, -85.0, 10.0)
		_apply_camera()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_dist = maxf(0.5, _dist * 0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_dist = minf(30.0, _dist * 1.1)
		_apply_camera()


func _apply_camera() -> void:
	_pivot.rotation_degrees = Vector3(_pitch, _yaw, 0.0)
	_cam.position = Vector3(0.0, 0.0, _dist)


func _take_screenshot(path: String) -> void:
	# Wait a few frames so lighting and shadows settle.
	for i in 30:
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("screenshot saved: ", path)
	get_tree().quit()


func _arg_value(key: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.substr(key.length() + 1)
	return ""
