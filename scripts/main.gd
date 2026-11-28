class_name ColonyGame
extends Node3D

const SECONDS_PER_DAY := 4.0

var simulation := ColonySimulation.new()
var site: LunarSite
var camera_rig: IsometricCamera
var hud: ColonyHUD
var paused := false
var speed := 1
var accumulator := 0.0
var tool := ""
var manual_facing := -1
var last_preview_facing := 0
var dragging_line := false
var drag_start_cell := Vector2i(999, 999)
var drag_path: Array[Vector2i] = []
var selected := Vector2i(999, 999)


func _ready() -> void:
	site = LunarSite.new()
	add_child(site)
	camera_rig = IsometricCamera.new()
	add_child(camera_rig)
	hud = ColonyHUD.new()
	add_child(hud)
	hud.tool_selected.connect(select_tool)
	hud.selection_cleared.connect(clear_selection)
	hud.rotate_requested.connect(rotate_preview)
	hud.pause_requested.connect(toggle_pause)
	hud.speed_requested.connect(set_speed)
	hud.restart_requested.connect(restart)
	hud.camera_requested.connect(camera_command)
	hud.focus_cell_requested.connect(focus_cell)
	hud.world_pan_requested.connect(pan_camera_to_world)
	hud.demolish_cell_requested.connect(_demolish_specific_cell)
	simulation.changed.connect(refresh)
	simulation.notification.connect(func(message: String):
		hud.show_notification(message, simulation, paused)
	)
	refresh()


func _process(delta: float) -> void:
	advance(delta)
	_sync_camera_radar()
	var mouse_pos := get_viewport().get_mouse_position()
	var point: Variant = ground_point(mouse_pos)
	var over_ui := get_viewport().gui_get_hovered_control() != null
	if point == null or tool.is_empty() or (over_ui and not dragging_line):
		site.hide_previews()
		hud.hide_cursor_hint()
		return
	var cell := LunarSite.world_cell(point)
	if dragging_line and BuildingCatalog.has_kind(tool) and BuildingCatalog.is_line_tool(tool):
		drag_path = simulation.compute_line_path(tool, drag_start_cell, cell)
		site.show_line_preview(tool, drag_path, simulation)
		hud.hide_cursor_hint()
		return
	if not simulation.is_inside(cell):
		site.hide_previews()
		hud.hide_cursor_hint()
		return
	var err := tool_error(cell)
	var valid := err.is_empty()
	if BuildingCatalog.has_kind(tool):
		var effective_facing := effective_facing_for(tool, cell)
		last_preview_facing = effective_facing
		var masks := simulation.preview_connection_masks(tool, cell, effective_facing)
		site.show_module_preview(tool, cell, effective_facing, valid, true, masks)
		site.show_preview_links(cell, simulation, valid)
	else:
		site.show_preview(cell, valid, true)
	if not valid:
		hud.show_cursor_hint(mouse_pos, err)
	else:
		hud.hide_cursor_hint()


func effective_facing_for(kind: String, cell: Vector2i) -> int:
	if manual_facing >= 0:
		return BuildingCatalog.normalize_facing(manual_facing)
	return simulation.compute_auto_facing(kind, cell)


func _sync_camera_radar() -> void:
	if camera_rig == null or hud == null:
		return
	var vp := get_viewport()
	if vp == null:
		return
	hud.update_camera_quad(camera_rig.ground_view_quad(vp.get_visible_rect().size))


func advance(delta: float) -> void:
	if paused:
		return
	# Ignore long background/suspend gaps instead of fast-forwarding the colony.
	var elapsed_seconds := minf(delta, 0.25) * speed
	var elapsed_days := elapsed_seconds / SECONDS_PER_DAY
	simulation.advance(elapsed_days)
	accumulator = simulation.day_accumulator
	site.advance_modules(elapsed_seconds, simulation)
	hud.update_delivery_status(simulation, selected)


func tool_error(cell: Vector2i) -> String:
	match tool:
		"demolish":
			return "" if (simulation.buildings.has(cell) or simulation.power_lines.has(cell)) else "Select an occupied tile to demolish."
		"bulldoze":
			return simulation.bulldoze_error(cell)
	return simulation.placement_error(tool, cell)


## Intersects the cursor ray with the displaced terrain by refining against the
## local surface height a few times (the relief is gentle, so this converges fast).
func ground_point(screen_position: Vector2) -> Variant:
	var camera := camera_rig.camera
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	var height := 0.0
	var point: Variant = null
	for i in range(4):
		point = Plane(Vector3.UP, height).intersects_ray(origin, direction)
		if point == null:
			return null
		height = site.terrain.height_at(point.x, point.z)
	return point


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		toggle_pause()
	elif event.is_action_pressed("speed_one"):
		set_speed(1)
	elif event.is_action_pressed("speed_two"):
		set_speed(2)
	elif event.is_action_pressed("speed_four"):
		set_speed(4)
	elif event.is_action_pressed("rotate_cw"):
		rotate_preview()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_M:
		hud.toggle_overhead_map()
	elif event.is_action_pressed("ui_cancel"):
		if dragging_line:
			_cancel_line_drag()
		elif tool.is_empty():
			clear_selection()
		else:
			select_tool("")
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if dragging_line:
				_cancel_line_drag()
			elif tool.is_empty():
				clear_selection()
			else:
				select_tool("")
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var point: Variant = ground_point(event.position)
				if point != null:
					var cell := LunarSite.world_cell(point)
					if BuildingCatalog.has_kind(tool) and BuildingCatalog.is_line_tool(tool):
						dragging_line = true
						drag_start_cell = cell
						drag_path = [cell]
						site.show_line_preview(tool, drag_path, simulation)
					else:
						activate_cell(cell)
			elif dragging_line:
				var point: Variant = ground_point(event.position)
				var end_cell := LunarSite.world_cell(point) if point != null else drag_start_cell
				var path := simulation.compute_line_path(tool, drag_start_cell, end_cell)
				_cancel_line_drag()
				if path.size() == 1:
					simulation.place(tool, path[0])
				else:
					simulation.place_line_path(tool, path)


func _cancel_line_drag() -> void:
	dragging_line = false
	drag_start_cell = Vector2i(999, 999)
	drag_path.clear()
	site.path_preview_root.visible = false


func rotate_preview() -> void:
	if not BuildingCatalog.has_kind(tool):
		return
	var base := last_preview_facing if manual_facing < 0 else manual_facing
	manual_facing = BuildingCatalog.normalize_facing(base + 1)
	last_preview_facing = manual_facing
	hud.set_facing_mode(manual_facing)


func _has_selectable_structure(cell: Vector2i) -> bool:
	return simulation.buildings.has(cell) or simulation.power_lines.has(cell)


func activate_cell(cell: Vector2i) -> void:
	if tool == "demolish":
		if simulation.demolish(cell) and selected == cell and not _has_selectable_structure(cell):
			clear_selection()
	elif tool == "bulldoze":
		simulation.bulldoze(cell)
	elif not tool.is_empty():
		simulation.place(tool, cell, manual_facing)
	else:
		selected = cell
		site.set_selection(selected, _has_selectable_structure(selected))
		hud.inspect(simulation, selected)
		hud.overhead_map.update_map(simulation, selected, paused)


func _demolish_specific_cell(cell: Vector2i) -> void:
	if simulation.demolish(cell) and selected == cell and not _has_selectable_structure(cell):
		clear_selection()


func focus_cell(cell: Vector2i) -> void:
	if not simulation.is_inside(cell):
		return
	var pos := LunarSite.cell_position(cell)
	camera_rig.focus_world(Vector2(pos.x, pos.z))
	selected = cell
	site.set_selection(selected, _has_selectable_structure(selected))
	hud.inspect(simulation, selected)
	hud.overhead_map.update_map(simulation, selected, paused)
	_sync_camera_radar()


func pan_camera_to_world(world_xz: Vector2) -> void:
	camera_rig.focus_world(world_xz)
	_sync_camera_radar()


func clear_selection() -> void:
	selected = Vector2i(999, 999)
	site.set_selection(selected, false)
	hud.inspect(simulation, selected)
	hud.overhead_map.update_map(simulation, selected, paused)


func select_tool(kind: String) -> void:
	_cancel_line_drag()
	tool = BuildingCatalog.canonical_kind(kind) if BuildingCatalog.has_kind(kind) else kind
	manual_facing = -1
	hud.set_tool(tool)
	hud.set_facing_mode(manual_facing)
	site.hide_previews()
	site.set_overlay(not tool.is_empty())


func toggle_pause() -> void:
	paused = not paused
	refresh()


func set_speed(value: int) -> void:
	speed = value
	refresh()


func restart() -> void:
	selected = Vector2i(999, 999)
	paused = false
	speed = 1
	accumulator = 0.0
	select_tool("")
	simulation.reset()


func camera_command(command: String) -> void:
	match command:
		"Left":
			camera_rig.pan(Vector2.LEFT * 2)
		"Right":
			camera_rig.pan(Vector2.RIGHT * 2)
		"Up":
			camera_rig.pan(Vector2.UP * 2)
		"Down":
			camera_rig.pan(Vector2.DOWN * 2)
		"Orbit -":
			camera_rig.orbit(-1)
		"Orbit +":
			camera_rig.orbit(1)
		"Zoom +":
			camera_rig.zoom(-1)
		"Zoom -":
			camera_rig.zoom(1)
		"Home":
			camera_rig.reset_view()
	_sync_camera_radar()


func refresh() -> void:
	site.synchronize(simulation)
	site.set_selection(selected, _has_selectable_structure(selected))
	hud.update_state(simulation, paused, speed, selected)
	_sync_camera_radar()
