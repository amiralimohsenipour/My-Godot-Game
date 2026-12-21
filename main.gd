extends Node3D

const WorldScript = preload("res://scripts/voxel_world.gd")
const PlayerScript = preload("res://scripts/player.gd")
const HudScript = preload("res://scripts/touch_hud.gd")

var voxel_world
var player
var sun: DirectionalLight3D
var day_clock := 0.0

func _ready() -> void:
	_setup_environment()
	_setup_sun()
	voxel_world = WorldScript.new()
	voxel_world.name = "VoxelWorld"
	add_child(voxel_world)
	voxel_world.generate_world()
	_create_player()
	voxel_world.player_ref = player
	var canvas := CanvasLayer.new()
	canvas.name = "TouchInterface"
	add_child(canvas)
	var hud = HudScript.new()
	hud.name = "TouchHUD"
	hud.player = player
	hud.voxel_world = voxel_world
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(hud)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN

func _process(delta: float) -> void:
	day_clock += delta
	if is_instance_valid(sun):
		var phase := sin(day_clock * 0.025)
		sun.rotation_degrees.x = -48.0 + phase * 14.0
		sun.light_energy = 0.84 + (phase + 1.0) * 0.10

func _setup_environment() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.12, 0.29, 0.53)
	sky_material.sky_horizon_color = Color(0.62, 0.76, 0.86)
	sky_material.ground_bottom_color = Color(0.12, 0.13, 0.12)
	sky_material.ground_horizon_color = Color(0.42, 0.48, 0.43)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.58
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.62, 0.72, 0.79)
	environment.fog_density = 0.0007
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)

func _setup_sun() -> void:
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 0.95
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	add_child(sun)

func _create_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Player"
	player.set_script(PlayerScript)
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.34
	capsule.height = 1.82
	collision.shape = capsule
	collision.position.y = 0.91
	player.add_child(collision)
	var head := Node3D.new()
	head.name = "Head"
	head.position.y = 1.62
	player.add_child(head)
	var camera := Camera3D.new()
	camera.name = "Camera3D"
	camera.current = true
	camera.fov = 76.0
	camera.near = 0.06
	head.add_child(camera)
	# Simple blocky first-person sleeve and hand, attached to the camera.
	var sleeve := MeshInstance3D.new()
	var sleeve_mesh := BoxMesh.new()
	sleeve_mesh.size = Vector3(0.19, 0.29, 0.23)
	sleeve.mesh = sleeve_mesh
	var sleeve_material := StandardMaterial3D.new()
	sleeve_material.albedo_color = Color(0.28, 0.42, 0.25)
	sleeve_material.roughness = 1.0
	sleeve.material_override = sleeve_material
	sleeve.position = Vector3(0.43, -0.48, -0.72)
	camera.add_child(sleeve)
	var hand := MeshInstance3D.new()
	var hand_mesh := BoxMesh.new()
	hand_mesh.size = Vector3(0.18, 0.15, 0.19)
	hand.mesh = hand_mesh
	var hand_material := StandardMaterial3D.new()
	hand_material.albedo_color = Color(0.75, 0.49, 0.34)
	hand_material.roughness = 1.0
	hand.material_override = hand_material
	hand.position = Vector3(0.43, -0.31, -0.78)
	camera.add_child(hand)
	player.set("head", head)
	player.set("camera", camera)
	player.set("voxel_world", voxel_world)
	var spawn_x := 8
	var spawn_z := 8
	var ground_y: int = voxel_world.get_surface_height(spawn_x, spawn_z)
	player.global_position = Vector3(spawn_x + 0.5, ground_y + 1.05, spawn_z + 0.5)
	add_child(player)
