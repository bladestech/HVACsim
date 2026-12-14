extends Node3D
## Assembles the job site: environment, lot, house, equipment, van, player, job and HUD.
## Positions are given in sculta (house model) coordinates and converted with Sc.v.

const PLAYER := preload("res://scripts/player/player.gd")
const HUD := preload("res://scripts/ui/hud.gd")
const GUIDE := preload("res://scripts/ui/guide.gd")

## Dev shortcuts (after "--"): "--cam=x,y,z,yaw,pitch" places the player, "--tool=N" picks a tool,
## "--overlay=name" opens an overlay. "--shot=<png>" (handled by GameState) saves a screenshot.

func _ready() -> void:
	# The simulation and job must exist before equipment looks them up.
	add_child(SystemHost.new())
	var runner := JobRunner.new()
	add_child(runner)
	var site := runner.job.site
	_build_environment(site)

	var player := CharacterBody3D.new()
	player.set_script(PLAYER)
	player.name = "Player"
	if site == "restaurant":
		# Restaurant back room (sculta x 0..10, y 0..8), van in the alley behind it.
		_spawn("res://scripts/world/restaurant.gd", Vector3.ZERO, 0.0)
		_spawn("res://scripts/equipment/walkin_unit.gd", Sc.v(6.0, 4.4, 0.0), 0.0)
		_spawn("res://scripts/equipment/van.gd", Sc.v(8.0, -3.6, 0.0), 0.0)
		player.position = Sc.v(3.2, -2.6, 0.05)
		player.rotation_degrees.y = 20.0
	else:
		_spawn("res://scripts/equipment/house.gd", Sc.v(0, 0, 0), 0.0)
		_spawn("res://scripts/equipment/furnace.gd", Sc.v(1.0, 7.2, 0.0), 0.0)
		_spawn("res://scripts/equipment/condenser.gd", Sc.v(-1.0, 7.6, 0.06), 0.0)
		_spawn("res://scripts/equipment/mini_split_unit.gd", Vector3.ZERO, 0.0)
		_spawn("res://scripts/equipment/van.gd", Sc.v(9.6, -6.6, 0.0), -90.0)
		player.position = Sc.v(7.4, -6.0, 0.05)
		player.rotation_degrees.y = 28.0
	add_child(player)

	var hud := CanvasLayer.new()
	hud.set_script(HUD)
	add_child(hud)

	var guide := CanvasLayer.new()
	guide.set_script(GUIDE)
	add_child(guide)

	_dev_camera_args(player)


func _spawn(script_path: String, pos: Vector3, yaw_deg: float) -> Node3D:
	var n := Node3D.new()
	n.set_script(load(script_path))
	n.name = script_path.get_file().get_basename().capitalize().replace(" ", "")
	n.position = pos
	n.rotation_degrees.y = yaw_deg
	add_child(n)
	return n


func _build_environment(site: String) -> void:
	# Physically based sky: the sun disk, horizon haze and sky color all follow the sun.
	var sky_mat := PhysicalSkyMaterial.new()
	sky_mat.rayleigh_coefficient = 2.0
	sky_mat.mie_coefficient = 0.004
	sky_mat.turbidity = 4.0
	sky_mat.sun_disk_scale = 1.0
	sky_mat.ground_color = Color(0.25, 0.27, 0.22)
	sky_mat.energy_multiplier = 1.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.05
	env.ssr_enabled = true
	env.ssr_max_steps = 48
	env.ssao_enabled = true
	env.ssao_radius = 1.0
	env.ssao_intensity = 1.6
	env.ssil_enabled = true
	env.ssil_intensity = 0.8
	env.sdfgi_enabled = true
	env.sdfgi_use_occlusion = true
	env.sdfgi_bounce_feedback = 0.6
	env.sdfgi_cascades = 5
	env.sdfgi_min_cell_size = 0.1
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.05
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 70.0
	env.fog_depth_end = 400.0
	env.fog_light_color = Color(0.72, 0.8, 0.9)
	env.fog_sky_affect = 0.0
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.0012
	env.volumetric_fog_albedo = Color(0.9, 0.92, 0.95)
	env.volumetric_fog_anisotropy = 0.6
	env.volumetric_fog_length = 48.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# Late-morning sun from the south-east.
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 145, 0)
	sun.light_energy = 1.6
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_angular_distance = 0.5
	sun.shadow_enabled = true
	sun.shadow_blur = 1.0
	sun.directional_shadow_max_distance = 90.0
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.light_volumetric_fog_energy = 0.6
	add_child(sun)

	# Interior reflections (floors, glass, appliances).
	var probe := ReflectionProbe.new()
	probe.position = Sc.v(5, 4, 1.6) if site == "restaurant" else Sc.v(6, 4.5, 1.4)
	probe.size = Vector3(10, 3.2, 8) if site == "restaurant" else Vector3(11.6, 2.7, 8.6)
	probe.interior = true
	probe.box_projection = true
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
	add_child(probe)

	if site == "restaurant":
		return
	# The street, neighbor houses, yards, trees and grass (and the ground itself).
	var hood := Node3D.new()
	hood.name = "Neighborhood"
	hood.set_script(load("res://scripts/world/neighborhood.gd"))
	add_child(hood)


func _dev_camera_args(player: Node3D) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--overlay="):
			var which := a.substr(10)
			get_tree().create_timer(1.2).timeout.connect(func() -> void: Events.open_overlay.emit(which))
		elif a.begins_with("--cam="):
			var p := a.substr(6).split(",")
			player.position = Sc.v(float(p[0]), float(p[1]), float(p[2]))
			player.rotation_degrees.y = float(p[3])
			player.get_child(1).rotation_degrees.x = float(p[4])
		elif a.begins_with("--tool="):
			player.call_deferred("select_tool", int(a.substr(7)))
