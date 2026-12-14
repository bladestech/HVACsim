extends Node3D
## Assembles the job site: environment, lot, house, equipment, van, player, job and HUD.
## Positions are given in sculta (house model) coordinates and converted with Sc.v.

const PLAYER := preload("res://scripts/player/player.gd")
const HUD := preload("res://scripts/ui/hud.gd")

## Dev shortcuts (after "--"): "--cam=x,y,z,yaw,pitch" places the player, "--tool=N" picks a tool,
## "--overlay=name" opens an overlay. "--shot=<png>" (handled by GameState) saves a screenshot.

func _ready() -> void:
	_build_environment()
	# The simulation and job must exist before equipment looks them up.
	add_child(SystemHost.new())
	add_child(JobRunner.new())

	_spawn("res://scripts/equipment/house.gd", Sc.v(0, 0, 0), 0.0)
	_spawn("res://scripts/equipment/furnace.gd", Sc.v(1.0, 7.2, 0.0), 0.0)
	_spawn("res://scripts/equipment/condenser.gd", Sc.v(-1.0, 7.6, 0.06), 0.0)
	_spawn("res://scripts/equipment/van.gd", Sc.v(9.6, -6.6, 0.0), -90.0)

	var player := CharacterBody3D.new()
	player.set_script(PLAYER)
	player.name = "Player"
	player.position = Sc.v(7.4, -6.0, 0.05)
	player.rotation_degrees.y = 28.0
	add_child(player)

	var hud := CanvasLayer.new()
	hud.set_script(HUD)
	add_child(hud)

	_dev_camera_args(player)


func _spawn(script_path: String, pos: Vector3, yaw_deg: float) -> Node3D:
	var n := Node3D.new()
	n.set_script(load(script_path))
	n.name = script_path.get_file().get_basename().capitalize().replace(" ", "")
	n.position = pos
	n.rotation_degrees.y = yaw_deg
	add_child(n)
	return n


func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.3, 0.5, 0.8)
	sky_mat.sky_horizon_color = Color(0.72, 0.78, 0.85)
	sky_mat.ground_horizon_color = Color(0.5, 0.52, 0.5)
	sky_mat.ground_bottom_color = Color(0.2, 0.22, 0.2)
	sky_mat.sun_angle_max = 20.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssil_enabled = true
	env.sdfgi_enabled = true
	env.sdfgi_use_occlusion = true
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.fog_enabled = true
	env.fog_density = 0.0015
	env.fog_light_color = Color(0.7, 0.76, 0.84)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 35, 0)
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)

	# Lawn: a big plane with a little roughness variation from noise.
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color(0.25, 0.36, 0.16)
	grass.roughness = 0.95
	var noise := NoiseTexture2D.new()
	noise.noise = FastNoiseLite.new()
	noise.noise.frequency = 0.08
	noise.seamless = true
	grass.albedo_texture = noise
	grass.uv1_scale = Vector3(40, 40, 1)
	var plane := PlaneMesh.new()
	plane.size = Vector2(160, 160)
	var lawn := MeshInstance3D.new()
	lawn.mesh = plane
	lawn.material_override = grass
	lawn.position = Sc.v(6, 4.5, -0.02)
	add_child(lawn)
	var ground := StaticBody3D.new()
	var gs := CollisionShape3D.new()
	gs.shape = WorldBoundaryShape3D.new()
	ground.add_child(gs)
	ground.position.y = -0.02
	add_child(ground)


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
