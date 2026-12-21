extends Control

var player
var voxel_world

const HOTBAR_COUNT := 9
const SLOT_SIZE := 54.0
const SLOT_GAP := 5.0
const PAD_BUTTON_SIZE := Vector2(58.0, 58.0)
const PAD_SPACING := 68.0
const MINE_DELAY := 0.18
const LOOK_START_X := 0.39

var held_directions: Dictionary = {}
var touch_gestures: Dictionary = {}
var last_forward_tap_msec := -1000
var mouse_look_active := false
var mouse_mining := false
var inventory_open := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	set_process_input(true)

func _process(delta: float) -> void:
	for touch_id in touch_gestures.keys():
		var gesture: Dictionary = touch_gestures[touch_id]
		gesture["elapsed"] = float(gesture.get("elapsed", 0.0)) + delta
		touch_gestures[touch_id] = gesture
		if str(gesture.get("kind", "")) == "world" and float(gesture.get("distance", 0.0)) < 20.0 and float(gesture.get("elapsed", 0.0)) >= MINE_DELAY:
			if is_instance_valid(player):
				player.begin_or_update_mining(delta)
	_update_player_movement()
	queue_redraw()

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_handle_screen_touch(event)
	elif event is InputEventScreenDrag:
		_handle_screen_drag(event)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			mouse_look_active = event.pressed
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				mouse_mining = true
			else:
				mouse_mining = false
				if is_instance_valid(player):
					player.cancel_mining()
		elif event.button_index == MOUSE_BUTTON_MIDDLE and event.pressed:
				if is_instance_valid(player):
					player.place_target()
	elif event is InputEventMouseMotion:
		if mouse_look_active and is_instance_valid(player):
			player.look_by(event.relative)
		if mouse_mining and is_instance_valid(player):
			player.begin_or_update_mining(get_process_delta_time())

func _handle_screen_touch(event: InputEventScreenTouch) -> void:
	var touch_id: int = event.index
	var point: Vector2 = event.position
	if event.pressed:
		if inventory_open:
			if _inventory_close_rect().has_point(point):
				inventory_open = false
				return
			var item_index := _inventory_item_at(point)
			if item_index >= 0:
				var block_id := item_index + 1
				if is_instance_valid(player) and int(player.inventory.get(block_id, 0)) > 0:
					player.assign_hotbar_slot(player.selected_hotbar_slot, block_id)
					inventory_open = false
				return
			if not _inventory_panel_rect().has_point(point):
				inventory_open = false
				return
			return
		if _backpack_button_rect().has_point(point):
			inventory_open = true
			queue_redraw()
			return
		if _jump_button_rect().has_point(point):
			if is_instance_valid(player):
				player.request_jump()
			return
		var slot: int = _hotbar_index_at(point)
		if slot >= 0:
			if is_instance_valid(player):
				player.select_hotbar_slot(slot)
			queue_redraw()
			return
		var direction: String = _direction_at(point)
		if direction != "":
			held_directions[touch_id] = direction
			if direction == "forward":
				var now: int = Time.get_ticks_msec()
				if now - last_forward_tap_msec < 360 and is_instance_valid(player):
					player.set_sprinting(true)
				else:
					player.set_sprinting(false)
				last_forward_tap_msec = now
			_update_player_movement()
			return
		if point.x >= size.x * LOOK_START_X:
			touch_gestures[touch_id] = {"kind": "world", "start": point, "last": point, "distance": 0.0, "elapsed": 0.0}
	else:
		if held_directions.has(touch_id):
			var old_direction: String = str(held_directions[touch_id])
			held_directions.erase(touch_id)
			if old_direction == "forward" and not held_directions.values().has("forward") and is_instance_valid(player):
				player.set_sprinting(false)
			_update_player_movement()
		if touch_gestures.has(touch_id):
			var gesture: Dictionary = touch_gestures[touch_id]
			var distance: float = float(gesture.get("distance", 0.0))
			var elapsed: float = float(gesture.get("elapsed", 0.0))
			if is_instance_valid(player):
				if distance < 18.0 and elapsed < MINE_DELAY:
					player.cancel_mining()
					player.place_target()
				else:
					player.cancel_mining()
			touch_gestures.erase(touch_id)

func _handle_screen_drag(event: InputEventScreenDrag) -> void:
	if inventory_open or not touch_gestures.has(event.index):
		return
	var gesture: Dictionary = touch_gestures[event.index]
	var last_position: Vector2 = gesture.get("last", event.position)
	var movement: Vector2 = event.position - last_position
	gesture["last"] = event.position
	gesture["distance"] = float(gesture.get("distance", 0.0)) + movement.length()
	if float(gesture["distance"]) >= 20.0:
		gesture["kind"] = "look"
		if is_instance_valid(player):
			player.cancel_mining()
	touch_gestures[event.index] = gesture
	if is_instance_valid(player):
		player.look_by(event.relative)

func _update_player_movement() -> void:
	if not is_instance_valid(player):
		return
	var movement := Vector2.ZERO
	for direction in held_directions.values():
		match str(direction):
			"forward": movement.y -= 1.0
			"back": movement.y += 1.0
			"left": movement.x -= 1.0
			"right": movement.x += 1.0
	player.set_move_input(movement.limit_length(1.0))

func _pad_center() -> Vector2:
	return Vector2(100.0, size.y - 145.0)

func _direction_centers() -> Dictionary:
	var center := _pad_center()
	return {
		"forward": center + Vector2(0, -PAD_SPACING),
		"back": center + Vector2(0, PAD_SPACING),
		"left": center + Vector2(-PAD_SPACING, 0),
		"right": center + Vector2(PAD_SPACING, 0)
	}

func _direction_at(point: Vector2) -> String:
	var positions := _direction_centers()
	for direction in positions.keys():
		var rect := Rect2(positions[direction] - PAD_BUTTON_SIZE * 0.5, PAD_BUTTON_SIZE)
		if rect.grow(7.0).has_point(point):
			return str(direction)
	return ""

func _jump_button_rect() -> Rect2:
	return Rect2(Vector2(size.x - 112.0, size.y - 143.0), Vector2(68.0, 68.0))

func _backpack_button_rect() -> Rect2:
	return Rect2(Vector2(size.x - 76.0, 16.0), Vector2(58.0, 54.0))

func _hotbar_rect() -> Rect2:
	var total_width := HOTBAR_COUNT * SLOT_SIZE + (HOTBAR_COUNT - 1) * SLOT_GAP
	return Rect2(Vector2((size.x - total_width) * 0.5, size.y - 68.0), Vector2(total_width, SLOT_SIZE))

func _hotbar_index_at(point: Vector2) -> int:
	var rect := _hotbar_rect()
	if not rect.grow(4.0).has_point(point):
		return -1
	for index in range(HOTBAR_COUNT):
		var slot_rect := Rect2(rect.position.x + float(index) * (SLOT_SIZE + SLOT_GAP), rect.position.y, SLOT_SIZE, SLOT_SIZE)
		if slot_rect.has_point(point):
			return index
	return -1

func _inventory_panel_rect() -> Rect2:
	var panel_size := Vector2(minf(570.0, size.x - 48.0), minf(420.0, size.y - 52.0))
	return Rect2((size - panel_size) * 0.5, panel_size)

func _inventory_close_rect() -> Rect2:
	var panel := _inventory_panel_rect()
	return Rect2(panel.position + Vector2(panel.size.x - 54.0, 10.0), Vector2(42.0, 42.0))

func _inventory_item_rect(index: int) -> Rect2:
	var panel := _inventory_panel_rect()
	var cell_size := Vector2(76.0, 68.0)
	var gap := Vector2(16.0, 12.0)
	var columns := 4
	var total_width := columns * cell_size.x + (columns - 1) * gap.x
	var start := Vector2(panel.position.x + (panel.size.x - total_width) * 0.5, panel.position.y + 92.0)
	var col := index % columns
	var row := int(index / columns)
	return Rect2(start + Vector2(float(col) * (cell_size.x + gap.x), float(row) * (cell_size.y + gap.y)), cell_size)

func _inventory_item_at(point: Vector2) -> int:
	for index in range(12):
		if _inventory_item_rect(index).has_point(point):
			return index
	return -1

func _draw() -> void:
	if inventory_open:
		_draw_inventory()
		return
	_draw_status()
	_draw_backpack_button()
	_draw_dpad()
	_draw_jump_button()
	_draw_hotbar()
	_draw_crosshair()
	_draw_mining_bar()

func _draw_dpad() -> void:
	var centers := _direction_centers()
	var symbols := {"forward": "▲", "back": "▼", "left": "◀", "right": "▶"}
	for direction in centers.keys():
		var center: Vector2 = centers[direction]
		var rect := Rect2(center - PAD_BUTTON_SIZE * 0.5, PAD_BUTTON_SIZE)
		var active: bool = held_directions.values().has(direction)
		draw_rect(rect, Color(0.10, 0.14, 0.15, 0.63 if active else 0.48), true)
		draw_rect(rect, Color(0.68, 0.78, 0.70, 0.52), false, 3.0)
		draw_rect(rect.grow(-6.0), Color(0.28, 0.35, 0.30, 0.20), false, 1.0)
		draw_string(ThemeDB.fallback_font, center + Vector2(-12.0, 10.0), str(symbols[direction]), HORIZONTAL_ALIGNMENT_CENTER, 24.0, 24, Color(0.93, 0.96, 0.91, 0.93))

func _draw_jump_button() -> void:
	var rect := _jump_button_rect()
	draw_rect(rect, Color(0.10, 0.14, 0.15, 0.52), true)
	draw_rect(rect, Color(0.72, 0.82, 0.73, 0.60), false, 3.0)
	var center := rect.get_center()
	draw_line(center + Vector2(0, 13), center + Vector2(0, -13), Color(0.94, 0.97, 0.92), 5.0, true)
	draw_line(center + Vector2(0, -13), center + Vector2(-11, -2), Color(0.94, 0.97, 0.92), 5.0, true)
	draw_line(center + Vector2(0, -13), center + Vector2(11, -2), Color(0.94, 0.97, 0.92), 5.0, true)

func _draw_backpack_button() -> void:
	var rect := _backpack_button_rect()
	draw_rect(rect, Color(0.08, 0.12, 0.13, 0.60), true)
	draw_rect(rect, Color(0.77, 0.84, 0.80, 0.62), false, 3.0)
	var center := rect.get_center()
	var body := Rect2(center + Vector2(-14, -5), Vector2(28, 25))
	draw_rect(body, Color(0.58, 0.47, 0.30), true)
	draw_rect(body, Color(0.15, 0.17, 0.15), false, 2.0)
	draw_rect(Rect2(center + Vector2(-9, -12), Vector2(18, 8)), Color(0.68, 0.57, 0.38), true)
	draw_rect(Rect2(center + Vector2(-5, 2), Vector2(10, 4)), Color(0.24, 0.22, 0.16), true)

func _draw_hotbar() -> void:
	if not is_instance_valid(player):
		return
	var bar := _hotbar_rect()
	draw_rect(bar.grow(7.0), Color(0.025, 0.035, 0.04, 0.66), true)
	for index in range(HOTBAR_COUNT):
		var rect := Rect2(bar.position.x + float(index) * (SLOT_SIZE + SLOT_GAP), bar.position.y, SLOT_SIZE, SLOT_SIZE)
		var selected: bool = player.selected_hotbar_slot == index
		draw_rect(rect, Color(0.08, 0.10, 0.10, 0.82), true)
		draw_rect(rect, Color(0.76, 0.79, 0.75, 0.76), false, 2.0)
		draw_rect(rect.grow(-4.0), Color(0.18, 0.21, 0.19, 0.60), false, 1.0)
		if selected:
			draw_rect(rect.grow(2.0), Color(0.98, 0.91, 0.56, 1.0), false, 3.0)
		var block_id: int = int(player.hotbar_slots[index])
		if block_id > 0 and int(player.inventory.get(block_id, 0)) > 0:
			_draw_block_icon(rect.get_center() + Vector2(0, -1), block_id, 0.92)
			var count := int(player.inventory.get(block_id, 0))
			draw_string(ThemeDB.fallback_font, rect.position + Vector2(34, 49), str(count), HORIZONTAL_ALIGNMENT_RIGHT, 22.0, 14, Color.WHITE)
	var stamina_rect := Rect2(bar.position.x, bar.position.y - 12.0, bar.size.x, 5.0)
	draw_rect(stamina_rect, Color(0.02, 0.03, 0.03, 0.62), true)
	draw_rect(Rect2(stamina_rect.position, Vector2(stamina_rect.size.x * player.stamina / 100.0, stamina_rect.size.y)), Color(0.40, 0.80, 0.25, 0.95), true)
	var selected_id := int(voxel_world.get("selected_block")) if is_instance_valid(voxel_world) else 0
	var selected_name := "Empty Hand"
	if selected_id > 0 and is_instance_valid(voxel_world):
		selected_name = str(voxel_world.call("get_block_name", selected_id))
	var label_rect := Rect2(bar.get_center() + Vector2(-78.0, -35.0), Vector2(156.0, 19.0))
	draw_rect(label_rect, Color(0.02, 0.03, 0.03, 0.48), true)
	draw_string(ThemeDB.fallback_font, label_rect.position + Vector2(0, 14), selected_name, HORIZONTAL_ALIGNMENT_CENTER, label_rect.size.x, 12, Color(0.96, 0.97, 0.92))

func _draw_block_icon(center: Vector2, block_id: int, scale: float) -> void:
	var base := Color(0.5, 0.5, 0.5)
	if is_instance_valid(voxel_world):
		base = voxel_world.call("get_block_color", block_id)
	var top := base.lightened(0.27)
	var left := base.darkened(0.08)
	var right := base.darkened(0.25)
	if block_id == 1:
		top = Color(0.30, 0.59, 0.19)
		left = Color(0.40, 0.25, 0.14)
		right = Color(0.32, 0.20, 0.12)
	elif block_id == 5:
		top = Color(0.62, 0.43, 0.23)
		left = Color(0.43, 0.27, 0.13)
		right = Color(0.31, 0.19, 0.10)
	elif block_id == 6:
		top = Color(0.22, 0.50, 0.18)
		left = Color(0.15, 0.39, 0.12)
		right = Color(0.10, 0.30, 0.10)
	elif block_id == 7:
		top = Color(0.76, 0.53, 0.30)
	elif block_id == 8:
		top = Color(0.72, 0.36, 0.29)
		left = Color(0.59, 0.28, 0.23)
		right = Color(0.45, 0.20, 0.18)
	elif block_id == 9:
		top = Color(0.72, 0.91, 0.95, 0.95)
		left = Color(0.49, 0.72, 0.77, 0.92)
		right = Color(0.35, 0.61, 0.67, 0.92)
	elif block_id == 10:
		top = Color(0.98, 0.99, 1.0)
		left = Color(0.83, 0.89, 0.94)
		right = Color(0.70, 0.79, 0.86)
	elif block_id == 11:
		top = Color(0.55, 0.56, 0.57)
		left = Color(0.37, 0.38, 0.39)
		right = Color(0.26, 0.27, 0.28)
	elif block_id == 12:
		top = Color(0.30, 0.31, 0.32)
		left = Color(0.19, 0.20, 0.21)
		right = Color(0.12, 0.13, 0.14)
	var top_points := PackedVector2Array([
		center + Vector2(0, -16) * scale,
		center + Vector2(17, -7) * scale,
		center + Vector2(0, 2) * scale,
		center + Vector2(-17, -7) * scale
	])
	var left_points := PackedVector2Array([
		center + Vector2(-17, -7) * scale,
		center + Vector2(0, 2) * scale,
		center + Vector2(0, 19) * scale,
		center + Vector2(-17, 10) * scale
	])
	var right_points := PackedVector2Array([
		center + Vector2(17, -7) * scale,
		center + Vector2(0, 2) * scale,
		center + Vector2(0, 19) * scale,
		center + Vector2(17, 10) * scale
	])
	draw_colored_polygon(top_points, top)
	draw_colored_polygon(left_points, left)
	draw_colored_polygon(right_points, right)
	var top_outline := top_points.duplicate()
	top_outline.append(top_points[0])
	var left_outline := left_points.duplicate()
	left_outline.append(left_points[0])
	var right_outline := right_points.duplicate()
	right_outline.append(right_points[0])
	draw_polyline(top_outline, Color(0.06, 0.07, 0.06, 0.95), 1.5)
	draw_polyline(left_outline, Color(0.06, 0.07, 0.06, 0.95), 1.5)
	draw_polyline(right_outline, Color(0.06, 0.07, 0.06, 0.95), 1.5)
	if block_id == 1:
		draw_line(left_points[0], left_points[1], Color(0.34, 0.62, 0.20), 3.0)
		draw_line(right_points[0], right_points[1], Color(0.27, 0.53, 0.16), 3.0)
	elif block_id == 5:
		draw_line(left_points[0] + Vector2(5, 2), left_points[3] + Vector2(5, -2), Color(0.22, 0.13, 0.07), 1.5)
		draw_line(right_points[0] + Vector2(-5, 2), right_points[3] + Vector2(-5, -2), Color(0.20, 0.12, 0.06), 1.5)
		draw_circle(center + Vector2(0, -7) * scale, 4.0 * scale, Color(0.42, 0.27, 0.14))
	elif block_id == 7:
		draw_line(left_points[0] + Vector2(0, 7) * scale, left_points[1] + Vector2(0, 7) * scale, Color(0.39, 0.24, 0.13), 1.2)
		draw_line(right_points[0] + Vector2(0, 7) * scale, right_points[1] + Vector2(0, 7) * scale, Color(0.35, 0.21, 0.11), 1.2)
	elif block_id == 8:
		draw_line(left_points[3] + Vector2(0, -5) * scale, left_points[2] + Vector2(0, -5) * scale, Color(0.28, 0.23, 0.21), 1.4)
		draw_line(right_points[3] + Vector2(0, -5) * scale, right_points[2] + Vector2(0, -5) * scale, Color(0.28, 0.23, 0.21), 1.4)
	elif block_id == 11:
		draw_rect(Rect2(center + Vector2(-7, -8) * scale, Vector2(4, 4) * scale), Color(0.08, 0.09, 0.10), true)
		draw_rect(Rect2(center + Vector2(3, -1) * scale, Vector2(4, 3) * scale), Color(0.08, 0.09, 0.10), true)
	elif block_id == 9:
		draw_line(top_points[0] + Vector2(4, 7) * scale, top_points[1] + Vector2(-7, 5) * scale, Color(0.93, 0.99, 1.0, 0.95), 2.0)

func _draw_status() -> void:
	if not is_instance_valid(player):
		return
	var origin := Vector2(18.0, 20.0)
	var full_hearts := int(ceil(player.health / 10.0))
	for index in range(10):
		var x := origin.x + float(index) * 19.0
		var color := Color(0.82, 0.12, 0.12, 0.96) if index < full_hearts else Color(0.13, 0.15, 0.16, 0.78)
		var heart := PackedVector2Array([
			Vector2(x + 2, origin.y + 5), Vector2(x + 2, origin.y + 1),
			Vector2(x + 7, origin.y + 1), Vector2(x + 9, origin.y + 4),
			Vector2(x + 12, origin.y + 1), Vector2(x + 17, origin.y + 1),
			Vector2(x + 17, origin.y + 5), Vector2(x + 10, origin.y + 13)
		])
		draw_colored_polygon(heart, color)
		var heart_outline := heart.duplicate()
		heart_outline.append(heart[0])
		draw_polyline(heart_outline, Color(0.04, 0.05, 0.05, 0.95), 1.3)

func _draw_crosshair() -> void:
	var center := size * 0.5
	var dark := Color(0.04, 0.05, 0.04, 0.9)
	var light := Color(0.94, 0.97, 0.91, 0.92)
	draw_line(center + Vector2(-9, 0), center + Vector2(-3, 0), dark, 4.0)
	draw_line(center + Vector2(3, 0), center + Vector2(9, 0), dark, 4.0)
	draw_line(center + Vector2(0, -9), center + Vector2(0, -3), dark, 4.0)
	draw_line(center + Vector2(0, 3), center + Vector2(0, 9), dark, 4.0)
	draw_line(center + Vector2(-8, 0), center + Vector2(-3, 0), light, 1.5)
	draw_line(center + Vector2(3, 0), center + Vector2(8, 0), light, 1.5)
	draw_line(center + Vector2(0, -8), center + Vector2(0, -3), light, 1.5)
	draw_line(center + Vector2(0, 3), center + Vector2(0, 8), light, 1.5)

func _draw_mining_bar() -> void:
	if not is_instance_valid(player) or player.mining_block_id <= 0:
		return
	var bar := Rect2(size.x * 0.5 - 86.0, size.y * 0.5 + 28.0, 172.0, 12.0)
	draw_rect(bar, Color(0.02, 0.03, 0.04, 0.78), true)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * player.get_mining_progress(), bar.size.y)), Color(0.83, 0.70, 0.22, 0.98), true)
	draw_rect(bar, Color(0.85, 0.87, 0.80, 0.76), false, 1.0)

func _draw_inventory() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.015, 0.025, 0.025, 0.70), true)
	var panel := _inventory_panel_rect()
	draw_rect(panel, Color(0.13, 0.16, 0.15, 0.98), true)
	draw_rect(panel, Color(0.79, 0.82, 0.75, 0.95), false, 3.0)
	draw_string(ThemeDB.fallback_font, panel.position + Vector2(24, 40), "INVENTORY", HORIZONTAL_ALIGNMENT_LEFT, panel.size.x - 90.0, 23, Color(0.95, 0.95, 0.88))
	var close_rect := _inventory_close_rect()
	draw_rect(close_rect, Color(0.30, 0.20, 0.18, 0.95), true)
	draw_rect(close_rect, Color(0.85, 0.82, 0.73, 0.85), false, 2.0)
	var close_center := close_rect.get_center()
	draw_line(close_center + Vector2(-8, -8), close_center + Vector2(8, 8), Color.WHITE, 3.0)
	draw_line(close_center + Vector2(8, -8), close_center + Vector2(-8, 8), Color.WHITE, 3.0)
	for index in range(12):
		var rect := _inventory_item_rect(index)
		draw_rect(rect, Color(0.06, 0.08, 0.08, 0.90), true)
		draw_rect(rect, Color(0.63, 0.68, 0.62, 0.65), false, 2.0)
		var block_id := index + 1
		var count := int(player.inventory.get(block_id, 0)) if is_instance_valid(player) else 0
		if count > 0:
			_draw_block_icon(rect.position + Vector2(30, 27), block_id, 0.88)
			draw_string(ThemeDB.fallback_font, rect.position + Vector2(70, 56), str(count), HORIZONTAL_ALIGNMENT_RIGHT, 26.0, 13, Color.WHITE)
			var block_label := str(voxel_world.call("get_block_name", block_id)) if is_instance_valid(voxel_world) else "Block"
			draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, 64), block_label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 6.0, 9, Color(0.83, 0.86, 0.80))
	var footer := "Select an item to place it in the chosen hotbar slot"
	draw_string(ThemeDB.fallback_font, panel.position + Vector2(22, panel.size.y - 18.0), footer, HORIZONTAL_ALIGNMENT_LEFT, panel.size.x - 40.0, 13, Color(0.78, 0.82, 0.76))
	if is_instance_valid(player):
		var y := panel.position.y + panel.size.y - 82.0
		for index in range(HOTBAR_COUNT):
			var rect := Rect2(panel.position.x + 25.0 + float(index) * 55.0, y, 48.0, 48.0)
			draw_rect(rect, Color(0.05, 0.07, 0.07, 0.88), true)
			draw_rect(rect, Color(0.98, 0.90, 0.58, 0.95) if player.selected_hotbar_slot == index else Color(0.60, 0.65, 0.60, 0.75), false, 2.0)
			var block_id: int = int(player.hotbar_slots[index])
			if block_id > 0 and int(player.inventory.get(block_id, 0)) > 0:
				_draw_block_icon(rect.get_center(), block_id, 0.78)
