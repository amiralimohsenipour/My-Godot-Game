extends CharacterBody3D

@export var walk_speed: float = 5.2
@export var sprint_speed: float = 7.4
@export var jump_speed: float = 6.3
@export var look_sensitivity: float = 0.0032
@export var reach_distance: float = 5.5

var head: Node3D
var camera: Camera3D
var voxel_world: Node
var move_input := Vector2.ZERO
var jump_requested := false
var sprinting := false
var stamina: float = 100.0
var health: float = 100.0
var inventory: Dictionary = {}
var hotbar_slots: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0, 0]
var selected_hotbar_slot: int = 0
var mining_position := Vector3i.ZERO
var mining_block_id: int = 0
var mining_elapsed: float = 0.0
var fall_start_y: float = 0.0
var was_on_floor: bool = false
var gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity"))

func _ready() -> void:
	for block_id in range(1, 13):
		inventory[block_id] = 0
	fall_start_y = global_position.y
	was_on_floor = is_on_floor()

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	elif jump_requested:
		velocity.y = jump_speed
	jump_requested = false
	var local_direction := Vector3(move_input.x, 0.0, move_input.y)
	var world_direction := (global_transform.basis * local_direction).normalized()
	var moving := move_input.length() > 0.05
	# Sprint is intentionally unlimited: running never consumes stamina.
	stamina = 100.0
	if sprinting and moving:
		velocity.x = world_direction.x * sprint_speed
		velocity.z = world_direction.z * sprint_speed
	else:
		velocity.x = world_direction.x * walk_speed
		velocity.z = world_direction.z * walk_speed
	move_and_slide()
	if is_on_floor():
		if not was_on_floor:
			var fall_distance := fall_start_y - global_position.y
			if fall_distance > 4.0:
				health = maxf(0.0, health - (fall_distance - 4.0) * 9.0)
				if health <= 0.0:
					_respawn()
		fall_start_y = global_position.y
	else:
		if was_on_floor:
			fall_start_y = global_position.y
	was_on_floor = is_on_floor()

func set_move_input(value: Vector2) -> void:
	move_input = value.limit_length(1.0)

func request_jump() -> void:
	jump_requested = true

func set_sprinting(value: bool) -> void:
	sprinting = value

func look_by(relative_motion: Vector2) -> void:
	rotate_y(-relative_motion.x * look_sensitivity)
	if is_instance_valid(head):
		head.rotation.x = clampf(head.rotation.x - relative_motion.y * look_sensitivity, deg_to_rad(-88.0), deg_to_rad(88.0))

func add_block_to_inventory(block_id: int) -> void:
	if block_id <= 0 or block_id > 12:
		return
	inventory[block_id] = int(inventory.get(block_id, 0)) + 1
	if not hotbar_slots.has(block_id):
		for slot_index in range(hotbar_slots.size()):
			if hotbar_slots[slot_index] == 0:
				hotbar_slots[slot_index] = block_id
				if is_instance_valid(voxel_world) and int(voxel_world.get("selected_block")) == 0:
					selected_hotbar_slot = slot_index
					voxel_world.set("selected_block", block_id)
				break

func assign_hotbar_slot(slot_index: int, block_id: int) -> void:
	if slot_index < 0 or slot_index >= hotbar_slots.size():
		return
	if int(inventory.get(block_id, 0)) <= 0:
		return
	hotbar_slots[slot_index] = block_id
	selected_hotbar_slot = slot_index
	if is_instance_valid(voxel_world):
		voxel_world.set("selected_block", block_id)

func select_hotbar_slot(slot_index: int) -> void:
	if slot_index < 0 or slot_index >= hotbar_slots.size():
		return
	selected_hotbar_slot = slot_index
	if is_instance_valid(voxel_world):
		voxel_world.set("selected_block", hotbar_slots[slot_index])

func _get_target() -> Dictionary:
	if not is_instance_valid(camera):
		return {}
	var ray_from := camera.global_position
	var ray_to := ray_from + (-camera.global_transform.basis.z * reach_distance)
	var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to)
	query.exclude = [get_rid()]
	query.collide_with_areas = false
	query.collide_with_bodies = true
	return get_world_3d().direct_space_state.intersect_ray(query)

func get_target_block() -> Dictionary:
	var hit := _get_target()
	if hit.is_empty() or not is_instance_valid(voxel_world):
		return {}
	var hit_position: Vector3 = hit.get("position", Vector3.ZERO)
	var hit_normal: Vector3 = hit.get("normal", Vector3.UP)
	var block_position := Vector3i(floori(hit_position.x - hit_normal.x * 0.01), floori(hit_position.y - hit_normal.y * 0.01), floori(hit_position.z - hit_normal.z * 0.01))
	var block_id: int = int(voxel_world.call("get_block_id", block_position))
	if block_id <= 0:
		return {}
	return {"position": block_position, "block_id": block_id}

func begin_or_update_mining(delta: float) -> void:
	var target := get_target_block()
	if target.is_empty():
		cancel_mining()
		return
	var target_position: Vector3i = target["position"]
	var target_id: int = int(target["block_id"])
	if target_position != mining_position or target_id != mining_block_id:
		mining_position = target_position
		mining_block_id = target_id
		mining_elapsed = 0.0
	mining_elapsed += delta
	var required_time: float = float(voxel_world.call("get_mining_time", mining_block_id))
	if mining_elapsed >= required_time:
		if voxel_world.call("break_block", mining_position):
			add_block_to_inventory(mining_block_id)
		cancel_mining()

func cancel_mining() -> void:
	mining_block_id = 0
	mining_elapsed = 0.0

func get_mining_progress() -> float:
	if mining_block_id <= 0 or not is_instance_valid(voxel_world):
		return 0.0
	var required_time: float = float(voxel_world.call("get_mining_time", mining_block_id))
	return clampf(mining_elapsed / maxf(required_time, 0.01), 0.0, 1.0)

func place_target() -> void:
	if not is_instance_valid(voxel_world):
		return
	var hit := _get_target()
	if hit.is_empty():
		return
	var hit_position: Vector3 = hit.get("position", Vector3.ZERO)
	var hit_normal: Vector3 = hit.get("normal", Vector3.UP)
	var place_position := Vector3i(floori(hit_position.x + hit_normal.x * 0.01), floori(hit_position.y + hit_normal.y * 0.01), floori(hit_position.z + hit_normal.z * 0.01))
	var selected_id: int = int(voxel_world.get("selected_block"))
	if selected_id <= 0 or int(inventory.get(selected_id, 0)) <= 0:
		return
	if bool(voxel_world.call("place_block", place_position, self)):
		inventory[selected_id] = int(inventory.get(selected_id, 0)) - 1
		if int(inventory[selected_id]) <= 0:
			for slot_index in range(hotbar_slots.size()):
				if hotbar_slots[slot_index] == selected_id:
					hotbar_slots[slot_index] = 0
			if is_instance_valid(voxel_world):
				voxel_world.set("selected_block", 0)

func _respawn() -> void:
	var safe_y := 14.0
	if is_instance_valid(voxel_world):
		safe_y = float(voxel_world.call("get_surface_height", 8, 8)) + 1.05
	global_position = Vector3(8.5, safe_y, 8.5)
	velocity = Vector3.ZERO
	health = 100.0
	stamina = 100.0
	cancel_mining()
