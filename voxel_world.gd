extends Node3D

const CHUNK_SIZE := 16
const MAX_HEIGHT := 32
const LOAD_RADIUS := 2
const WORLD_SEED := 628042

const BLOCK_NAMES := {
	1: "Grass", 2: "Dirt", 3: "Stone", 4: "Sand",
	5: "Oak Log", 6: "Leaves", 7: "Planks", 8: "Bricks",
	9: "Glass", 10: "Snow", 11: "Coal Ore", 12: "Bedrock"
}
const BLOCK_COLORS := {
	1: Color(0.30, 0.56, 0.20),
	2: Color(0.43, 0.27, 0.16),
	3: Color(0.43, 0.45, 0.47),
	4: Color(0.78, 0.70, 0.48),
	5: Color(0.39, 0.24, 0.12),
	6: Color(0.14, 0.39, 0.12),
	7: Color(0.62, 0.39, 0.20),
	8: Color(0.57, 0.25, 0.20),
	9: Color(0.55, 0.78, 0.84),
	10: Color(0.87, 0.91, 0.94),
	11: Color(0.37, 0.38, 0.39),
	12: Color(0.19, 0.20, 0.21)
}
const FACE_DIRS := [
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1)
]
const FACE_CORNERS := [
	[Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 1, 0)],
	[Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(0, 0, 1)],
	[Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(1, 1, 1), Vector3(1, 0, 1)],
	[Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 1), Vector3(0, 1, 0)],
	[Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 1, 1), Vector3(0, 1, 1)],
	[Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, 0, 0)]
]
const QUAD_ORDER := [0, 1, 2, 0, 2, 3]
const QUAD_UVS := [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]

var blocks: Dictionary = {}
var edit_overrides: Dictionary = {}
var loaded_chunks: Dictionary = {}
var block_materials: Dictionary = {}
var height_noise := FastNoiseLite.new()
var cave_noise := FastNoiseLite.new()
var player_ref: CharacterBody3D
var current_center_chunk := Vector2i(999999, 999999)
var selected_block := 0

func _ready() -> void:
	_build_materials()
	height_noise.seed = WORLD_SEED
	height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	height_noise.frequency = 0.012
	height_noise.fractal_octaves = 3
	height_noise.fractal_lacunarity = 2.0
	height_noise.fractal_gain = 0.48
	cave_noise.seed = WORLD_SEED + 9137
	cave_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	cave_noise.frequency = 0.055
	cave_noise.fractal_octaves = 2

func generate_world() -> void:
	_load_saved_edits()
	_refresh_chunks(Vector2i(0, 0))

func _process(_delta: float) -> void:
	if not is_instance_valid(player_ref):
		return
	var player_chunk := _chunk_for_position(player_ref.global_position)
	if player_chunk != current_center_chunk:
		_refresh_chunks(player_chunk)

func _chunk_for_position(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / float(CHUNK_SIZE)), floori(position.z / float(CHUNK_SIZE)))

func _chunk_for_block(position: Vector3i) -> Vector2i:
	return Vector2i(floori(float(position.x) / CHUNK_SIZE), floori(float(position.z) / CHUNK_SIZE))

func _refresh_chunks(center: Vector2i) -> void:
	current_center_chunk = center
	var wanted: Dictionary = {}
	var newly_generated: Array[Vector2i] = []
	for cx in range(center.x - LOAD_RADIUS, center.x + LOAD_RADIUS + 1):
		for cz in range(center.y - LOAD_RADIUS, center.y + LOAD_RADIUS + 1):
			var coord := Vector2i(cx, cz)
			wanted[coord] = true
			if not loaded_chunks.has(coord):
				_generate_chunk_data(coord)
				newly_generated.append(coord)
	for coord in newly_generated:
		_build_chunk_node(coord)
	for coord in newly_generated:
		for offset in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var neighbour: Vector2i = coord + offset
			if loaded_chunks.has(neighbour) and not newly_generated.has(neighbour):
				_rebuild_chunk(neighbour)
	var removed: Array[Vector2i] = []
	for key in loaded_chunks.keys():
		var old_coord: Vector2i = key
		if not wanted.has(old_coord):
			removed.append(old_coord)
	for coord in removed:
		var old_node: Node3D = loaded_chunks[coord]
		if is_instance_valid(old_node):
			old_node.queue_free()
		loaded_chunks.erase(coord)
		_remove_chunk_blocks(coord)
	for coord in removed:
		for offset in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var neighbour: Vector2i = coord + offset
			if loaded_chunks.has(neighbour):
				_rebuild_chunk(neighbour)

func _remove_chunk_blocks(coord: Vector2i) -> void:
	var to_remove: Array[Vector3i] = []
	for position in blocks.keys():
		var block_position: Vector3i = position
		if _chunk_for_block(block_position) == coord:
			to_remove.append(block_position)
	for position in to_remove:
		blocks.erase(position)

func _generate_chunk_data(coord: Vector2i) -> void:
	var start_x := coord.x * CHUNK_SIZE
	var start_z := coord.y * CHUNK_SIZE
	var rng := RandomNumberGenerator.new()
	rng.seed = WORLD_SEED + coord.x * 73856093 + coord.y * 19349663
	for x in range(start_x, start_x + CHUNK_SIZE):
		for z in range(start_z, start_z + CHUNK_SIZE):
			var surface_y := _surface_height(x, z)
			for y in range(0, surface_y + 1):
				var position := Vector3i(x, y, z)
				var block_id := 3
				if y == 0:
					block_id = 12
				elif y == surface_y:
					if surface_y <= 10:
						block_id = 4
					elif surface_y >= 17:
						block_id = 10
					else:
						block_id = 1
				elif y >= surface_y - 3:
					block_id = 4 if surface_y <= 10 else 2
				elif y > 5 and y < surface_y - 4 and cave_noise.get_noise_3d(float(x), float(y), float(z)) > 0.52:
					continue
				elif rng.randf() < 0.012:
					block_id = 11
				blocks[position] = block_id
	# Create a clear, mostly level starting meadow rather than spawning inside trees or uneven terrain.
	for x in range(maxi(start_x, 1), mini(start_x + CHUNK_SIZE, 15)):
		for z in range(maxi(start_z, 1), mini(start_z + CHUNK_SIZE, 15)):
			if Vector2(float(x) - 8.0, float(z) - 8.0).length() <= 6.0:
				for y in range(0, 13):
					var clear_position := Vector3i(x, y, z)
					if y == 0:
						blocks[clear_position] = 12
					elif y == 12:
						blocks[clear_position] = 1
					elif y >= 9:
						blocks[clear_position] = 2
					else:
						blocks[clear_position] = 3
	# Trees are deterministic, smaller, and spaced away from the spawn clearing.
	for x in range(start_x + 2, start_x + CHUNK_SIZE - 2):
		for z in range(start_z + 2, start_z + CHUNK_SIZE - 2):
			if Vector2(float(x) - 8.0, float(z) - 8.0).length() < 9.0:
				continue
			if rng.randf() > 0.045:
				continue
			var ground_y := _surface_height(x, z)
			if blocks.get(Vector3i(x, ground_y, z), 0) != 1:
				continue
			var trunk_height := rng.randi_range(3, 4)
			for ty in range(1, trunk_height + 1):
				blocks[Vector3i(x, ground_y + ty, z)] = 5
			for ly in range(ground_y + trunk_height - 1, ground_y + trunk_height + 2):
				var radius := 2 if ly < ground_y + trunk_height + 1 else 2
				for lx in range(x - radius, x + radius + 1):
					for lz in range(z - radius, z + radius + 1):
						if lx == x and lz == z and ly < ground_y + trunk_height + 1:
							continue
						if Vector2(float(lx - x), float(lz - z)).length() <= float(radius) + 0.25:
							var leaf_position := Vector3i(lx, ly, lz)
							if not blocks.has(leaf_position) and ly < MAX_HEIGHT:
								blocks[leaf_position] = 6
	if coord == Vector2i(1, 0):
		_generate_ruined_shelter()
	for edit_position in edit_overrides.keys():
		var pos: Vector3i = edit_position
		if _chunk_for_block(pos) == coord:
			var override_id := int(edit_overrides[pos])
			if override_id == 0:
				blocks.erase(pos)
			else:
				blocks[pos] = override_id

func _generate_ruined_shelter() -> void:
	var base_y := 12
	for x in range(18, 24):
		for z in range(3, 10):
			base_y = maxi(base_y, _surface_height(x, z))
	# Level a compact pad and remove vegetation in the small ruined building footprint.
	for x in range(18, 24):
		for z in range(3, 10):
			for y in range(0, MAX_HEIGHT):
				var position := Vector3i(x, y, z)
				if y <= base_y:
					if y == 0:
						blocks[position] = 12
					elif y >= base_y - 3:
						blocks[position] = 2
					else:
						blocks[position] = 3
				else:
					blocks.erase(position)
			blocks[Vector3i(x, base_y + 1, z)] = 7
	# Brick walls, log corners, glass windows and a simple plank roof.
	for y in range(base_y + 2, base_y + 4):
		for x in range(18, 24):
			for z in range(3, 10):
				var on_edge := x == 18 or x == 23 or z == 3 or z == 9
				if not on_edge:
					continue
				if (x == 18 or x == 23) and (z == 3 or z == 9):
					blocks[Vector3i(x, y, z)] = 5
				elif z == 3 and x == 20:
					continue
				elif y == base_y + 2 and ((x == 18 and z in [5, 6, 7]) or (x == 23 and z in [5, 6, 7])):
					blocks[Vector3i(x, y, z)] = 9
				else:
					blocks[Vector3i(x, y, z)] = 8
	for x in range(18, 24):
		for z in range(3, 10):
			blocks[Vector3i(x, base_y + 4, z)] = 7

func _surface_height(x: int, z: int) -> int:
	var n := height_noise.get_noise_2d(float(x), float(z))
	var natural_height := 12 + roundi(n * 2.7)
	var distance_from_spawn := Vector2(float(x) - 8.0, float(z) - 8.0).length()
	var blend := smoothstep(5.5, 11.0, distance_from_spawn)
	return clampi(roundi(lerpf(12.0, float(natural_height), blend)), 9, 17)

func get_surface_height(x: int, z: int) -> int:
	return _surface_height(x, z)

func _vary_color(base: Color, amount: float) -> Color:
	return base.lightened(maxf(amount, 0.0)).darkened(maxf(-amount, 0.0))

func _make_face_image(block_id: int, face_index: int) -> Image:
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = block_id * 7919 + face_index * 104729 + 31
	var base: Color = BLOCK_COLORS[block_id]
	for y in range(16):
		for x in range(16):
			var variation := rng.randf_range(-0.09, 0.09)
			var pixel := _vary_color(base, variation)
			match block_id:
				1: # Grass: green top, dirt sides with a grass cap.
					if face_index == 0:
						pixel = _vary_color(Color(0.27, 0.52, 0.17), rng.randf_range(-0.05, 0.08))
					elif face_index == 1:
						pixel = _vary_color(Color(0.40, 0.25, 0.14), rng.randf_range(-0.07, 0.06))
					elif y < 3 or (y == 3 and x % 5 == 0):
						pixel = _vary_color(Color(0.25, 0.51, 0.16), rng.randf_range(-0.05, 0.08))
					else:
						pixel = _vary_color(Color(0.40, 0.25, 0.14), rng.randf_range(-0.07, 0.06))
				2:
					pixel = _vary_color(Color(0.42, 0.27, 0.16), rng.randf_range(-0.10, 0.07))
				3:
					pixel = _vary_color(Color(0.43, 0.45, 0.47), rng.randf_range(-0.12, 0.08))
					if rng.randf() < 0.06:
						pixel = pixel.darkened(0.18)
				4:
					pixel = _vary_color(Color(0.79, 0.71, 0.49), rng.randf_range(-0.05, 0.06))
					if rng.randf() < 0.07:
						pixel = pixel.darkened(0.12)
				5:
					if face_index >= 2:
						pixel = _vary_color(Color(0.43, 0.27, 0.13), rng.randf_range(-0.06, 0.06))
						if x % 5 == 0 or x % 7 == 0:
							pixel = pixel.darkened(0.22)
					else:
						var ring_distance := Vector2(float(x) - 7.5, float(y) - 7.5).length()
						pixel = Color(0.62, 0.43, 0.23) if int(ring_distance) % 3 == 0 else Color(0.48, 0.31, 0.16)
				6:
					pixel = _vary_color(Color(0.14, 0.39, 0.12), rng.randf_range(-0.08, 0.09))
					if rng.randf() < 0.12:
						pixel = pixel.darkened(0.22)
				7:
					pixel = _vary_color(Color(0.64, 0.41, 0.22), rng.randf_range(-0.05, 0.05))
					if y % 5 == 0:
						pixel = pixel.darkened(0.22)
				8:
					var brick_offset := 8 if floori(float(y) / 6.0) % 2 == 1 else 0
					var mortar := y % 6 == 0 or (x + brick_offset) % 8 == 0
					pixel = Color(0.29, 0.25, 0.23) if mortar else _vary_color(Color(0.60, 0.28, 0.22), rng.randf_range(-0.05, 0.04))
				9:
					var frame := x <= 1 or x >= 14 or y <= 1 or y >= 14
					pixel = Color(0.70, 0.88, 0.92, 0.82) if frame else Color(0.62, 0.82, 0.87, 0.24)
				10:
					pixel = _vary_color(Color(0.88, 0.93, 0.96), rng.randf_range(-0.04, 0.04))
					if rng.randf() < 0.035:
						pixel = Color(0.72, 0.82, 0.89)
				11:
					pixel = _vary_color(Color(0.43, 0.44, 0.45), rng.randf_range(-0.09, 0.07))
					if (x % 5 == 1 or x % 5 == 2) and (y % 6 == 2 or y % 6 == 3) and rng.randf() > 0.24:
						pixel = Color(0.10, 0.11, 0.12)
				12:
					pixel = _vary_color(Color(0.17, 0.18, 0.19), rng.randf_range(-0.13, 0.08))
			image.set_pixel(x, y, pixel)
	return image

func _build_materials() -> void:
	for id_value in BLOCK_COLORS.keys():
		var block_id := int(id_value)
		var atlas := Image.create(96, 16, false, Image.FORMAT_RGBA8)
		for face_index in range(6):
			var face_image := _make_face_image(block_id, face_index)
			atlas.blit_rect(face_image, Rect2i(0, 0, 16, 16), Vector2i(face_index * 16, 0))
		var texture := ImageTexture.create_from_image(atlas)
		var material := StandardMaterial3D.new()
		material.albedo_texture = texture
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		material.roughness = 0.94
		material.metallic = 0.0
		if block_id == 9:
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
		block_materials[block_id] = material

func _new_mesh_data() -> Dictionary:
	var result: Dictionary = {}
	for id_value in BLOCK_COLORS.keys():
		var block_id := int(id_value)
		result[block_id] = {
			"vertices": PackedVector3Array(),
			"normals": PackedVector3Array(),
			"uvs": PackedVector2Array()
		}
	return result

func _append_face(mesh_data: Dictionary, block_id: int, local_position: Vector3, face_index: int) -> void:
	var group: Dictionary = mesh_data[block_id]
	var corners: Array = FACE_CORNERS[face_index]
	var normal: Vector3 = Vector3(FACE_DIRS[face_index])
	for corner_index in QUAD_ORDER:
		var corner: Vector3 = corners[corner_index]
		var face_uv: Vector2 = QUAD_UVS[corner_index]
		group["vertices"].append(local_position + corner)
		group["normals"].append(normal)
		group["uvs"].append(Vector2((float(face_index) * 16.0 + 0.5 + face_uv.x * 15.0) / 96.0, face_uv.y))

func _build_chunk_node(coord: Vector2i) -> void:
	var chunk_root := Node3D.new()
	chunk_root.name = "Chunk_%d_%d" % [coord.x, coord.y]
	chunk_root.position = Vector3(coord.x * CHUNK_SIZE, 0.0, coord.y * CHUNK_SIZE)
	add_child(chunk_root)
	loaded_chunks[coord] = chunk_root
	var mesh_data := _new_mesh_data()
	var start_x := coord.x * CHUNK_SIZE
	var start_z := coord.y * CHUNK_SIZE
	for x in range(start_x, start_x + CHUNK_SIZE):
		for z in range(start_z, start_z + CHUNK_SIZE):
			for y in range(MAX_HEIGHT):
				var position := Vector3i(x, y, z)
				if not blocks.has(position):
					continue
				var block_id := int(blocks[position])
				for face_index in range(6):
					if not blocks.has(position + FACE_DIRS[face_index]):
						_append_face(mesh_data, block_id, Vector3(x - start_x, y, z - start_z), face_index)
	var mesh := _create_mesh(mesh_data)
	if mesh.get_surface_count() == 0:
		return
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "ChunkMesh"
	mesh_instance.mesh = mesh
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	chunk_root.add_child(mesh_instance)
	var body := StaticBody3D.new()
	body.name = "ChunkCollision"
	body.collision_layer = 1
	body.collision_mask = 1
	chunk_root.add_child(body)
	var collision := CollisionShape3D.new()
	collision.shape = mesh.create_trimesh_shape()
	body.add_child(collision)

func _create_mesh(mesh_data: Dictionary) -> ArrayMesh:
	var result := ArrayMesh.new()
	for id_value in BLOCK_COLORS.keys():
		var block_id := int(id_value)
		var group: Dictionary = mesh_data[block_id]
		if group["vertices"].is_empty():
			continue
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = group["vertices"]
		arrays[Mesh.ARRAY_NORMAL] = group["normals"]
		arrays[Mesh.ARRAY_TEX_UV] = group["uvs"]
		var surface_index := result.get_surface_count()
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		result.surface_set_material(surface_index, block_materials[block_id])
	return result

func _rebuild_chunk(coord: Vector2i) -> void:
	if not loaded_chunks.has(coord):
		return
	var old_node: Node3D = loaded_chunks[coord]
	if is_instance_valid(old_node):
		old_node.queue_free()
	loaded_chunks.erase(coord)
	_build_chunk_node(coord)

func _rebuild_block_and_neighbours(position: Vector3i) -> void:
	var coord := _chunk_for_block(position)
	_rebuild_chunk(coord)
	var local_x := posmod(position.x, CHUNK_SIZE)
	var local_z := posmod(position.z, CHUNK_SIZE)
	if local_x == 0:
		_rebuild_chunk(coord + Vector2i(-1, 0))
	elif local_x == CHUNK_SIZE - 1:
		_rebuild_chunk(coord + Vector2i(1, 0))
	if local_z == 0:
		_rebuild_chunk(coord + Vector2i(0, -1))
	elif local_z == CHUNK_SIZE - 1:
		_rebuild_chunk(coord + Vector2i(0, 1))

func get_block_id(position: Vector3i) -> int:
	return int(blocks.get(position, 0))

func get_mining_time(block_id: int) -> float:
	var times := {1: 0.65, 2: 0.55, 3: 1.45, 4: 0.45, 5: 1.0, 6: 0.30, 7: 0.85, 8: 1.65, 9: 0.35, 10: 0.75, 11: 1.8, 12: 9999.0}
	return float(times.get(block_id, 1.0))

func break_block(position: Vector3i) -> bool:
	var block_id := int(blocks.get(position, 0))
	if block_id == 0 or block_id == 12:
		return false
	blocks.erase(position)
	edit_overrides[position] = 0
	_rebuild_block_and_neighbours(position)
	_save_edits()
	return true

func place_block(position: Vector3i, player: CharacterBody3D) -> bool:
	if position.y < 1 or position.y >= MAX_HEIGHT:
		return false
	var coord := _chunk_for_block(position)
	if not loaded_chunks.has(coord):
		return false
	if blocks.has(position):
		return false
	if is_instance_valid(player):
		var p := player.global_position
		var overlaps_x := float(position.x) < p.x + 0.38 and float(position.x + 1) > p.x - 0.38
		var overlaps_z := float(position.z) < p.z + 0.38 and float(position.z + 1) > p.z - 0.38
		var overlaps_y := float(position.y) < p.y + 0.15 and float(position.y + 1) > p.y - 1.65
		if overlaps_x and overlaps_y and overlaps_z:
			return false
	if selected_block <= 0:
		return false
	blocks[position] = selected_block
	edit_overrides[position] = selected_block
	_rebuild_block_and_neighbours(position)
	_save_edits()
	return true

func get_block_name(block_id: int) -> String:
	return str(BLOCK_NAMES.get(block_id, "Block"))

func get_block_color(block_id: int) -> Color:
	return BLOCK_COLORS.get(block_id, Color.WHITE)

func _save_edits() -> void:
	var serialised_edits: Dictionary = {}
	for position in edit_overrides.keys():
		var p: Vector3i = position
		serialised_edits["%d,%d,%d" % [p.x, p.y, p.z]] = int(edit_overrides[position])
	var file := FileAccess.open("user://blockworld_save.json", FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({"seed": WORLD_SEED, "edits": serialised_edits}))

func _load_saved_edits() -> void:
	if not FileAccess.file_exists("user://blockworld_save.json"):
		return
	var file := FileAccess.open("user://blockworld_save.json", FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		return
	if int(parsed.get("seed", -1)) != WORLD_SEED:
		return
	var saved: Dictionary = parsed.get("edits", {})
	for key in saved.keys():
		var parts: PackedStringArray = str(key).split(",")
		if parts.size() != 3:
			continue
		var position := Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))
		edit_overrides[position] = int(saved[key])
