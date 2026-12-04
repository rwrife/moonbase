class_name ColonyGame
extends Node3D

const AUTOSAVE_INTERVAL_DAYS := 5
const SECONDS_PER_DAY := 4.0

var simulation := ColonySimulation.new()
var save_store := ColonySaveStore.new()
var site: LunarSite
var camera_rig: IsometricCamera
var hud: ColonyHUD
var paused := false
var speed := 1
var accumulator := 0.0
var tool := ""
var flag_kind := SiteSurvey.FLAG_NOTE
var manual_facing := -1
var last_preview_facing := 0
var dragging_line := false
var drag_start_cell := Vector2i(999, 999)
var drag_path: Array[Vector2i] = []
var selected := Vector2i(999, 999)
var autosave_enabled := true
var last_autosave_day := 1
var autosave_charter_saved := false
var autosave_policy: ColonySaveStore.OverwritePolicy = ColonySaveStore.OverwritePolicy.SAME_COLONY_ONLY
var pending_overwrite_slot := ""
var pending_overwrite_policy: ColonySaveStore.OverwritePolicy = ColonySaveStore.OverwritePolicy.SAME_COLONY_ONLY
var pending_backup_slot := ""
var last_save_result: Dictionary = {}
var _web_visibility_cb: Variant = null
var _web_pagehide_cb: Variant = null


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
	hud.save_requested.connect(func(): save_game(ColonySaveStore.SLOT_MANUAL))
	hud.load_requested.connect(func(slot_id: String): load_game(slot_id))
	hud.confirm_overwrite_requested.connect(confirm_pending_overwrite)
	hud.restore_backup_requested.connect(restore_pending_backup)
	hud.focus_cell_requested.connect(focus_cell)
	hud.world_pan_requested.connect(pan_camera_to_world)
	hud.demolish_cell_requested.connect(_demolish_specific_cell)
	hud.flag_kind_selected.connect(set_flag_kind)
	hud.auto_flag_toggled.connect(set_auto_flag)
	hud.prospect_cell_requested.connect(func(cell: Vector2i): simulation.start_prospect(cell))
	hud.cancel_prospect_requested.connect(func(cell: Vector2i): simulation.cancel_prospect(cell))
	hud.place_flag_requested.connect(func(cell: Vector2i): simulation.place_flag(cell, flag_kind))
	hud.remove_flag_requested.connect(func(flag_id: int): simulation.remove_flag(flag_id))
	simulation.changed.connect(refresh)
	simulation.notification.connect(func(message: String):
		hud.show_notification(message, simulation, paused)
	)
	_install_web_lifecycle_hooks()
	refresh()
	refresh_save_banner()


func _exit_tree() -> void:
	_remove_web_lifecycle_hooks()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		on_lifecycle_suspend()


func configure_save_store(store: ColonySaveStore) -> void:
	save_store = store
	pending_overwrite_slot = ""
	pending_backup_slot = ""
	last_save_result = {}
	refresh_save_banner()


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
	var prev_charter := simulation.charter_complete
	simulation.advance(elapsed_days)
	accumulator = simulation.day_accumulator
	site.advance_modules(elapsed_seconds, simulation)
	hud.update_delivery_status(simulation, selected)
	if autosave_enabled:
		if simulation.charter_complete and not prev_charter and not autosave_charter_saved:
			autosave_charter_saved = true
			try_autosave("charter")
		elif simulation.day >= last_autosave_day + AUTOSAVE_INTERVAL_DAYS:
			try_autosave("interval")


func save_game(slot_id: String = ColonySaveStore.SLOT_MANUAL,
		policy: ColonySaveStore.OverwritePolicy = ColonySaveStore.OverwritePolicy.SAME_COLONY_ONLY) -> Dictionary:
	var result := save_store.save_simulation(slot_id, simulation, policy)
	last_save_result = result
	if result["ok"]:
		pending_overwrite_slot = ""
		pending_backup_slot = ""
		if slot_id == ColonySaveStore.SLOT_AUTOSAVE:
			last_autosave_day = simulation.day
		var label := "Autosaved" if slot_id == ColonySaveStore.SLOT_AUTOSAVE else "Saved"
		var msg := "%s colony (Day %d)." % [label, simulation.day]
		hud.update_save_status(msg, false, false, false)
		if slot_id == ColonySaveStore.SLOT_MANUAL:
			simulation.report(msg)
	else:
		var code := str(result.get("error_code", ""))
		var err := str(result.get("error", "Save failed."))
		var can_confirm := (
			code == "colony_conflict"
			or code == "unsupported_version_protected"
			or code == "corrupt_file_protected"
		)
		var can_backup := bool(result.get("backup_available", false))
		if can_confirm:
			pending_overwrite_slot = slot_id
			pending_overwrite_policy = result.get(
				"recommended_policy", ColonySaveStore.OverwritePolicy.ALLOW_DIFFERENT_COLONY
			)
		else:
			pending_overwrite_slot = ""
		if can_backup:
			pending_backup_slot = slot_id
		var prefix := "SAVE WARNING: " if can_confirm else "SAVE ERROR: "
		hud.update_save_status(
			prefix + err, true, can_confirm, can_backup,
			"Confirm Overwrite (%s)" % slot_id,
			"Restore %s Backup" % slot_id
		)
		simulation.report(prefix + err)
	return result


func load_game(slot_id: String = ColonySaveStore.SLOT_MANUAL,
		from_backup: bool = false) -> Dictionary:
	var result := save_store.load_into_simulation(slot_id, simulation, from_backup)
	last_save_result = result
	if result["ok"]:
		selected = Vector2i(999, 999)
		select_tool("")
		accumulator = simulation.day_accumulator
		last_autosave_day = simulation.day
		autosave_charter_saved = simulation.charter_complete
		autosave_policy = ColonySaveStore.OverwritePolicy.SAME_COLONY_ONLY
		pending_overwrite_slot = ""
		pending_backup_slot = ""
		refresh()
		var parts: PackedStringArray = [
			"Loaded %s%s (Day %d)." % [
				slot_id,
				" backup" if from_backup else " save",
				simulation.day
			]
		]
		var migrated_from := int(result.get("migrated_from", 0))
		if migrated_from > 0:
			parts.append("Migrated from v%d to v%d." % [migrated_from, SaveSchema.CURRENT_VERSION])
		var msg := " ".join(parts)
		hud.update_save_status(msg, false, false, false)
		simulation.report(msg)
	else:
		var err := str(result.get("error", "Load failed."))
		var can_backup := (not from_backup) and bool(result.get("backup_available", false))
		pending_backup_slot = slot_id if can_backup else ""
		pending_overwrite_slot = ""
		var msg := "LOAD ERROR: " + err
		hud.update_save_status(
			msg, true, false, can_backup,
			"Confirm Overwrite",
			"Restore %s Backup" % slot_id
		)
		simulation.report(msg)
	return result


func confirm_pending_overwrite() -> Dictionary:
	if pending_overwrite_slot.is_empty():
		return {"ok": false, "error_code": "no_pending_action", "error": "No pending overwrite to confirm."}
	var slot_id := pending_overwrite_slot
	var policy := pending_overwrite_policy
	return save_game(slot_id, policy)


func restore_pending_backup() -> Dictionary:
	if pending_backup_slot.is_empty():
		return {"ok": false, "error_code": "no_pending_action", "error": "No backup recovery pending."}
	var slot_id := pending_backup_slot
	return load_game(slot_id, true)


func try_autosave(reason: String = "interval") -> Dictionary:
	if not autosave_enabled:
		return {"ok": false, "error_code": "autosave_disabled", "error": "Autosave is disabled."}
	if reason == "lifecycle" and simulation.is_fresh_starter_state():
		return {"ok": false, "error_code": "skipped_fresh", "error": "Skipped lifecycle autosave on fresh starter colony."}
	last_autosave_day = simulation.day
	return save_game(ColonySaveStore.SLOT_AUTOSAVE, autosave_policy)


func on_lifecycle_suspend() -> Dictionary:
	return try_autosave("lifecycle")


func refresh_save_banner() -> void:
	if hud == null:
		return
	var summary := save_store.status_summary(simulation.blocked)
	if not bool(summary["available"]):
		hud.update_save_status(
			"SAVE ERROR: " + str(summary["storage_error"]), true, false, false
		)
		return
	var manual: Dictionary = summary["manual"]
	var auto_slot: Dictionary = summary["autosave"]
	var alerts: PackedStringArray = []
	var can_backup := false
	pending_backup_slot = ""
	for pair in [
		[ColonySaveStore.SLOT_MANUAL, manual, summary["manual_backup"]],
		[ColonySaveStore.SLOT_AUTOSAVE, auto_slot, summary["autosave_backup"]],
	]:
		var slot_name: String = pair[0]
		var info: Dictionary = pair[1]
		var bak_info: Dictionary = pair[2]
		if bool(info["exists"]) and not bool(info["ok"]):
			alerts.append("%s unreadable (%s; preserved)" % [slot_name, info["error_code"]])
			if bool(bak_info["ok"]) and pending_backup_slot.is_empty():
				can_backup = true
				pending_backup_slot = slot_name
	if not alerts.is_empty():
		hud.update_save_status(
			"SAVE WARNING: " + "; ".join(alerts),
			true, false, can_backup,
			"Confirm Overwrite",
			"Restore %s Backup" % pending_backup_slot if can_backup else "Restore Backup"
		)
		return
	var parts: PackedStringArray = []
	if bool(manual["ok"]):
		parts.append("Manual Day %d" % int((manual["summary"] as Dictionary).get("day", 1)))
	if bool(auto_slot["ok"]):
		parts.append("Auto Day %d" % int((auto_slot["summary"] as Dictionary).get("day", 1)))
	if parts.is_empty():
		hud.update_save_status("Saves: none yet (autosaves every %d days)" % AUTOSAVE_INTERVAL_DAYS)
	else:
		hud.update_save_status("Saved: " + "  |  ".join(parts))


func _install_web_lifecycle_hooks() -> void:
	if not OS.has_feature("web"):
		return
	_web_visibility_cb = JavaScriptBridge.create_callback(_on_web_visibility_change)
	_web_pagehide_cb = JavaScriptBridge.create_callback(_on_web_pagehide)
	var doc := JavaScriptBridge.get_interface("document")
	var win := JavaScriptBridge.get_interface("window")
	if doc != null:
		doc.addEventListener("visibilitychange", _web_visibility_cb)
	if win != null:
		win.addEventListener("pagehide", _web_pagehide_cb)


func _remove_web_lifecycle_hooks() -> void:
	if not OS.has_feature("web"):
		return
	var doc := JavaScriptBridge.get_interface("document")
	var win := JavaScriptBridge.get_interface("window")
	if doc != null and _web_visibility_cb != null:
		doc.removeEventListener("visibilitychange", _web_visibility_cb)
	if win != null and _web_pagehide_cb != null:
		win.removeEventListener("pagehide", _web_pagehide_cb)
	_web_visibility_cb = null
	_web_pagehide_cb = null


func _on_web_visibility_change(_args: Array) -> void:
	var doc := JavaScriptBridge.get_interface("document")
	if doc != null and str(doc.visibilityState) == "hidden":
		on_lifecycle_suspend()


func _on_web_pagehide(_args: Array) -> void:
	on_lifecycle_suspend()


func tool_error(cell: Vector2i) -> String:
	match tool:
		"demolish":
			return "" if (simulation.buildings.has(cell) or simulation.power_lines.has(cell)) else "Select an occupied tile to demolish."
		"bulldoze":
			return simulation.bulldoze_error(cell)
		"prospect":
			return simulation.prospect_error(cell)
		"flag":
			return simulation.place_flag_error(cell, flag_kind)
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
	elif event.is_action_pressed("prospect_tool"):
		select_tool("" if tool == "prospect" else "prospect")
	elif event.is_action_pressed("flag_tool"):
		select_tool("" if tool == "flag" else "flag")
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
	elif tool == "prospect":
		simulation.start_prospect(cell)
	elif tool == "flag":
		simulation.place_flag(cell, flag_kind)
	elif not tool.is_empty():
		simulation.place(tool, cell, manual_facing)
	else:
		selected = cell
		site.set_selection(selected, _has_selectable_structure(selected))
		_update_prospect_overlay()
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
	_update_prospect_overlay()
	hud.inspect(simulation, selected)
	hud.overhead_map.update_map(simulation, selected, paused)
	_sync_camera_radar()


func pan_camera_to_world(world_xz: Vector2) -> void:
	camera_rig.focus_world(world_xz)
	_sync_camera_radar()


func clear_selection() -> void:
	selected = Vector2i(999, 999)
	site.set_selection(selected, false)
	_update_prospect_overlay()
	hud.inspect(simulation, selected)
	hud.overhead_map.update_map(simulation, selected, paused)


func set_flag_kind(kind: String) -> void:
	if not SiteSurvey.is_valid_flag_kind(kind):
		return
	flag_kind = kind
	hud.set_flag_kind(kind)


func set_auto_flag(enabled: bool) -> void:
	if simulation.auto_flag_discoveries == enabled:
		hud.set_auto_flag_state(enabled)
		return
	simulation.auto_flag_discoveries = enabled
	hud.set_auto_flag_state(enabled)
	simulation.report("Auto-flag discoveries %s." % ("enabled" if enabled else "disabled"))


func _is_lab_selected() -> bool:
	return simulation.buildings.has(selected) and str(simulation.buildings[selected].get("kind", "")) == "lab"


func _update_prospect_overlay() -> void:
	if site == null:
		return
	var show_rings := tool == "prospect" or tool == "flag" or tool == "lab" or _is_lab_selected()
	site.set_prospect_overlay(show_rings)


func select_tool(kind: String) -> void:
	_cancel_line_drag()
	tool = BuildingCatalog.canonical_kind(kind) if BuildingCatalog.has_kind(kind) else kind
	manual_facing = -1
	hud.set_tool(tool)
	hud.set_facing_mode(manual_facing)
	site.hide_previews()
	site.set_overlay(not tool.is_empty())
	_update_prospect_overlay()


func toggle_pause() -> void:
	paused = not paused
	refresh()


func set_speed(value: int) -> void:
	speed = value
	refresh()


func restart() -> void:
	# Starting a new colony assigns a fresh colony_id and never overwrites saved colonies.
	selected = Vector2i(999, 999)
	paused = false
	speed = 1
	accumulator = 0.0
	last_autosave_day = 1
	autosave_charter_saved = false
	autosave_policy = ColonySaveStore.OverwritePolicy.SAME_COLONY_ONLY
	pending_overwrite_slot = ""
	pending_backup_slot = ""
	select_tool("")
	simulation.reset()
	refresh_save_banner()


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
	_update_prospect_overlay()
	hud.update_state(simulation, paused, speed, selected)
	_sync_camera_radar()
