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
	if point == null or tool.is_empty() or over_ui:
		site.preview.visible = false
		site.hide_preview_links()
		hud.hide_cursor_hint()
		return
	var cell := LunarSite.world_cell(point)
	var inside := simulation.is_inside(cell)
	var err := tool_error(cell)
	var valid := err.is_empty()
	site.show_preview(cell, valid, inside)
	var is_building_tool := BuildingCatalog.DATA.has(tool)
	site.show_preview_links(cell, simulation, inside and valid and is_building_tool)
	if inside and not valid:
		hud.show_cursor_hint(mouse_pos, err)
	else:
		hud.hide_cursor_hint()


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
			return "" if simulation.buildings.has(cell) else "Select an occupied tile to demolish."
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
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_M:
		hud.toggle_overhead_map()
	elif event.is_action_pressed("ui_cancel"):
		if tool.is_empty():
			clear_selection()
		else:
			select_tool("")
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if tool.is_empty():
				clear_selection()
			else:
				select_tool("")
		elif event.button_index == MOUSE_BUTTON_LEFT:
			var point: Variant = ground_point(event.position)
			if point != null:
				activate_cell(LunarSite.world_cell(point))


func activate_cell(cell: Vector2i) -> void:
	if tool == "demolish":
		if simulation.demolish(cell) and selected == cell:
			clear_selection()
	elif tool == "bulldoze":
		simulation.bulldoze(cell)
	elif not tool.is_empty():
		simulation.place(tool, cell)
	else:
		selected = cell
		site.set_selection(selected, simulation.buildings.has(selected))
		hud.inspect(simulation, selected)
		hud.overhead_map.update_map(simulation, selected, paused)


func _demolish_specific_cell(cell: Vector2i) -> void:
	if simulation.demolish(cell) and selected == cell:
		clear_selection()


func focus_cell(cell: Vector2i) -> void:
	if not simulation.is_inside(cell):
		return
	var pos := LunarSite.cell_position(cell)
	camera_rig.focus_world(Vector2(pos.x, pos.z))
	selected = cell
	site.set_selection(selected, simulation.buildings.has(selected))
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
	tool = kind
	hud.set_tool(kind)
	site.preview.visible = false
	site.hide_preview_links()
	site.set_overlay(not kind.is_empty())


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
	site.set_selection(selected, simulation.buildings.has(selected))
	hud.update_state(simulation, paused, speed, selected)
	_sync_camera_radar()
