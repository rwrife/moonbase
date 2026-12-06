extends SceneTree

var failures := 0


func _init() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func click(at: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = at
	root.push_input(motion, true)
	await process_frame
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = at
	event.pressed = true
	root.push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	root.push_input(event, true)
	await process_frame


func run() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	var game: ColonyGame = packed.instantiate()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	game.configure_save_store(ColonySaveStore.new(SaveStorageBackend.MemoryBackend.new()))
	check(game.site.models.size() == 6, "Scene must display starter modules including 4-Way adapter and landing pad")
	check_module_visuals(game)
	check_day_night_fade(game)
	check_connectors_and_power_lines_visuals(game)
	check_storage_structures_visuals(game)
	check_structure_states(game)
	check_thermal_radiator_array(game)
	await check_prospecting_and_survey_flag_visuals(game)
	await check_landing_pad_and_supply_ships(game)
	await check_save_load_and_recovery_ui(game)
	await check_capcom_hud_and_overhead_map(game)
	await check_hazard_hud_and_repair_controls(game)
	check(game.camera_rig.camera.projection == Camera3D.PROJECTION_ORTHOGONAL,
		"Gameplay camera must be orthographic")
	for entry in [
		["pan_left", KEY_LEFT], ["pan_right", KEY_RIGHT],
		["pan_up", KEY_UP], ["pan_down", KEY_DOWN],
		["rotate_cw", KEY_R]
	]:
		var events := InputMap.action_get_events(entry[0])
		var idx := 0 if entry[0] == "rotate_cw" else 1
		check(events[idx].physical_keycode == entry[1], "Key mapping must match " + entry[0])
	var button: Button = game.hud.tool_buttons["reactor"]
	await click(button.get_global_rect().get_center())
	check(game.tool == "reactor", "HUD must select construction mode")
	check(game.simulation.buildings.size() == 6, "UI clicks must not place world modules")
	var build_screen := game.camera_rig.camera.unproject_position(
		game.site.surface_position(Vector2i(0, -1)))
	await click(build_screen)
	check(game.site.models.size() == 7, "Construction must synchronize world visuals")
	var credits: float = game.simulation.credits
	await click(build_screen)
	check(game.simulation.credits == credits and game.site.models.size() == 7,
		"Clicking an occupied cell must not charge or add a duplicate visual")
	check(game.hud.event_log.text == "This tile is occupied.", "World rejection must reach HUD")
	game.select_tool("")
	check(not game.site.selection_box.visible and not game.hud.details_panel.visible,
		"Ground selection box and details panel must start hidden")
	game.activate_cell(Vector2i(0, -1))
	check("Fission reactor" in game.hud.inspector.text, "Selection must inspect local module")
	check(game.site.selection_box.visible, "Selecting a module must show the ground selection box")
	var expected_pos := game.site.surface_position(Vector2i(0, -1))
	check(is_equal_approx(game.site.selection_box.position.x, expected_pos.x)
		and is_equal_approx(game.site.selection_box.position.z, expected_pos.z)
		and game.site.selection_box.position.y > expected_pos.y,
		"Ground selection box must align with the selected module's ground pad")
	check(game.hud.details_panel.visible and game.hud.details_title.text == "MODULE DETAILS",
		"Selecting a module must display the module details panel")
	check("Cost: 600 cr" in game.hud.inspector.text and "Upkeep: 6 cr/d" in game.hud.inspector.text
		and "+24 power" in game.hud.inspector.text and "Condition: Operational" in game.hud.inspector.text,
		"Details panel must show module properties and outputs")
	game.hud.close_details_button.pressed.emit()
	check(not game.site.selection_box.visible and not game.hud.details_panel.visible,
		"Closing the details panel must clear selection and hide the ground box")
	game.activate_cell(Vector2i(0, -1))
	check(game.site.selection_box.visible and game.hud.details_panel.visible,
		"Re-selecting a module must restore the ground box and details panel")
	game.select_tool("demolish")
	game.activate_cell(Vector2i(0, -1))
	await process_frame
	check(game.site.models.size() == 6, "Demolition must remove visual module")
	check(not game.site.selection_box.visible and not game.hud.details_panel.visible,
		"Demolishing the selected module must hide the ground selection box and details panel")
	var pad := Vector2i(4, -4)
	var rough := game.site.terrain.pad_targets.has(pad)
	var hidden_before := _visible_rocks(game.site, pad)
	game.select_tool("bulldoze")
	check(game.hud.tool_buttons["bulldoze"].button_pressed, "HUD must show bulldoze mode")
	game.activate_cell(pad)
	check(not rough and game.site.terrain.pad_targets.has(pad), "Bulldozing must grade the terrain")
	var level: float = game.site.terrain.pad_targets[pad]
	var center := LunarSite.cell_position(pad)
	var flat := true
	for offset in [Vector2(-0.9, -0.9), Vector2(0.9, 0.9), Vector2(0.9, -0.9), Vector2(0, 0)]:
		flat = flat and absf(game.site.terrain.height_at(center.x + offset.x, center.z + offset.y) - level) < 0.002
	check(flat, "Graded pad must be level")
	check(_visible_rocks(game.site, pad) == 0, "Bulldozing must clear rocks (had %d)" % hidden_before)
	var blocked: Vector2i = game.simulation.blocked.keys()[0]
	check(not game.tool_error(blocked).is_empty(), "Preview must reject immovable landmarks")
	game.select_tool("")
	game.activate_cell(blocked)
	check("Immovable" in game.hud.inspector.text, "Inspector must describe immovable terrain")
	check(not game.site.selection_box.visible and game.hud.details_panel.visible
		and game.hud.details_title.text == "TILE DETAILS",
		"Selecting an empty/blocked tile must hide the module selection box and show tile details")
	game.toggle_pause()
	for i in range(8):
		game.advance(0.25)
	check(game.simulation.day == 1, "Pause must freeze simulation")
	game.toggle_pause()
	game.hud.speed_buttons[1].pressed.emit()
	check(game.speed == 1, "HUD must select 1x speed")
	for i in range(4):
		game.advance(0.25)
	check(game.simulation.day == 1, "1x clock must move slower than one day per second")
	for i in range(12):
		game.advance(0.25)
	check(game.simulation.day == 2, "1x must tick once every SECONDS_PER_DAY seconds")
	game.hud.speed_buttons[4].pressed.emit()
	check(game.speed == 4, "HUD must select 4x speed")
	for i in range(4):
		game.advance(0.25)
	check(game.simulation.day == 3, "4x must tick four times faster than 1x")
	game.advance(60)
	check(game.simulation.day == 3, "Background gaps must not fast-forward the colony")
	game.restart()
	check(not game.site.terrain.pad_targets.has(pad) and _visible_rocks(game.site, pad) == hidden_before,
		"Restart must restore undisturbed regolith and rocks")
	check(game.simulation.day == 1 and game.speed == 1 and not game.paused,
		"Restart must clear clock, pause, speed and scenario")
	game.simulation.demolish(Vector2i(0, 1))
	game.simulation.place("reactor", Vector2i(0, 1))
	game.restart()
	check(game.site.models[Vector2i(0, 1)].get_meta("kind") == "solar",
		"Restart must replace visuals when a starter module changed type")
	check(game.site.models[Vector2i(0, 1)].operating_time == 0.0,
		"Replacement starter modules must begin with a fresh animation clock")
	var cell := Vector2i(-3, 2)
	var screen: Vector2 = game.camera_rig.camera.unproject_position(game.site.surface_position(cell))
	check(LunarSite.world_cell(game.ground_point(screen)) == cell, "Camera ray must resolve grid cell")
	game.camera_command("Orbit +")
	screen = game.camera_rig.camera.unproject_position(game.site.surface_position(cell))
	check(LunarSite.world_cell(game.ground_point(screen)) == cell, "Orbit must preserve grid mapping")
	game.site.show_preview(cell, false, true)
	check(game.site.preview.visible and game.site.preview.material_override == game.site.bad_material,
		"Invalid construction preview must visibly reject placement")
	for i in range(100):
		game.camera_command("Zoom +")
	check(game.camera_rig.camera.size == 12, "Zoom must respect lower bound")
	for i in range(100):
		game.camera_command("Zoom -")
	check(game.camera_rig.camera.size == 60, "Zoom must respect upper bound")
	var args := OS.get_cmdline_user_args()
	if "--capture" in args and DisplayServer.get_name() != "headless":
		game.restart()
		game.simulation.place("reactor", Vector2i(0, -1))
		game.simulation.place("lab", Vector2i(1, 0))
		game.simulation.place("mine", Vector2i(2, 0))
		game.camera_rig.camera.size = 27
		game.camera_rig.rotation_degrees.y = 45
		game.selected = Vector2i(0, 0)
		game.refresh()
		await process_frame
		await RenderingServer.frame_post_draw
		var path := args[args.find("--capture") + 1]
		check(root.get_texture().get_image().save_png(path) == OK, "Render capture must save")
	game.queue_free()
	await process_frame
	if failures == 0:
		print("PASS: scene, HUD, connectors, power lines, selection panel, twilight, construction, clock, restart, states, supply landings and camera integration")
	quit(1 if failures else 0)


func _visible_rocks(site: LunarSite, cell: Vector2i) -> int:
	var count := 0
	for entry: Array in site.cell_rocks.get(cell, []):
		var transform: Transform3D = entry[0].get_instance_transform(entry[1])
		if transform.basis.get_scale().x > 0.0001 and LunarSite.world_cell(transform.origin) == cell:
			count += 1
	return count


func check_connectors_and_power_lines_visuals(game: ColonyGame) -> void:
	# Starter 4-Way adapter at (0,0) has West & South sleeves extended, East & North capped.
	var hub: LunarModule = game.site.models[Vector2i(0, 0)]
	check(hub._service_sleeves[BuildingCatalog.DIR_W].visible and hub._service_sleeves[BuildingCatalog.DIR_S].visible,
		"4-Way adapter must extend sleeves toward connected West and South modules")
	check(not hub._service_sleeves[BuildingCatalog.DIR_E].visible and hub._service_caps[BuildingCatalog.DIR_E].visible,
		"4-Way adapter must seal unconnected East bulkhead")

	# Connecting a Lab on East dynamically extends the East docking sleeve and hides the East cap.
	game.simulation.place("lab", Vector2i(1, 0))
	check(hub._service_sleeves[BuildingCatalog.DIR_E].visible and not hub._service_caps[BuildingCatalog.DIR_E].visible,
		"4-Way adapter must dynamically extend East sleeve when Lab docks")

	# Power line crossing over a tunnel renders both visuals independently and stays in bounds.
	var cross_cell := Vector2i(2, 2)
	game.simulation.place("tunnel", cross_cell)
	game.simulation.place("power_line", cross_cell)
	check(game.site.models.has(cross_cell) and game.site.power_line_models.has(cross_cell),
		"Scene must render overhead Power Line alongside Connection Tunnel on crossing tile")
	game.simulation.demolish(cross_cell)
	check(game.site.models.has(cross_cell) and not game.site.power_line_models.has(cross_cell),
		"Demolishing crossing must remove Power Line visual while preserving Tunnel visual")

	# Verify ALL 16 bitmask states for support_hub, tunnel, and power_line stay strictly within cell bounds.
	for kind in ["support_hub", "tunnel", "power_line"]:
		var model := LunarModule.new()
		game.site.add_child(model)
		model.build(kind)
		model.set_active(true)
		for mask in range(16):
			model.set_connections(mask, mask)
			check(_fits_cell(module_bounds(model, model)),
				"%s mask %d must stay inside cell footprint" % [kind, mask])
		model.free()

	# Verify manual rotation HUD feedback and 3D ghost module preview with port markers.
	game.select_tool("habitat")
	check(game.hud.facing_label.text == "Facing: Auto", "Selecting module must start in Auto facing mode")
	game.rotate_preview()
	check(game.manual_facing == 1 and "East" in game.hud.facing_label.text,
		"Rotate command must advance manual facing and update HUD")
	var masks := game.simulation.preview_connection_masks("habitat", Vector2i(1, 0), game.manual_facing)
	game.site.show_module_preview("habitat", Vector2i(1, 0), game.manual_facing, true, true, masks)
	check(game.site.preview_root.visible and game.site.preview_ghost != null
		and game.site.preview_ports_root.get_child_count() > 0,
		"3D module ghost preview must display oriented mesh and port markers")
	game.select_tool("")
	game.restart()


func check_module_visuals(game: ColonyGame) -> void:
	var solar: LunarModule = game.site.models[Vector2i(0, 1)]
	var hub: LunarModule = game.site.models[Vector2i(0, 0)]
	var ice: LunarModule = game.site.models[Vector2i(-3, 0)]
	var oxygen: LunarModule = game.site.models[Vector2i(-2, 0)]
	var habitat: LunarModule = game.site.models[Vector2i(-1, 0)]
	var landing_pad: LunarModule = game.site.models[ColonySimulation.STARTER_LANDING_PAD_CELL]
	var initial_rotation := ice.mechanism.rotation.y
	var initial_tracking := solar.mechanism.rotation.x
	var initial_pump := oxygen.mechanism.position.y
	var initial_beacon := landing_pad.mechanism.rotation.y
	var initial_hub := hub.mechanism.rotation.y
	game.advance(0.25)
	check(ice.mechanism.rotation.y != initial_rotation, "Powered extractor must turn its drill")
	check(solar.mechanism.rotation.x != initial_tracking, "Sunlit array must track slowly")
	check(oxygen.mechanism.position.y != initial_pump, "Active life support must stroke its pump")
	check(landing_pad.mechanism.rotation.y != initial_beacon, "Active landing pad must scan its approach beacon")
	check(hub.mechanism.rotation.y != initial_hub, "Active 4-Way adapter must scan its comms dish")
	check(habitat.glass.emission_energy_multiplier > 0.0, "Supported habitat windows must be lit")
	check(ice.work_light.visible, "Powered service equipment must illuminate its work area")
	game.toggle_pause()
	var paused_rotation := ice.mechanism.rotation.y
	var paused_lamp: Material = ice.lamps[0].material_override
	game.advance(0.25)
	check(ice.mechanism.rotation.y == paused_rotation, "Pause must freeze operating mechanisms")
	check(ice.lamps[0].material_override == paused_lamp, "Pause must freeze telemetry animation")
	game.toggle_pause()
	game.set_speed(4)
	var before := ice.operating_time
	game.advance(0.1)
	check(is_equal_approx(ice.operating_time - before, 0.4), "Animation must follow game speed")
	game.simulation.day = ColonySimulation.DAYLIGHT_DAYS + 1
	game.simulation.day_accumulator = 0.0
	game.simulation.recalculate()
	game.refresh()
	var night_tracking := solar.mechanism.rotation.x
	var night_drill := ice.mechanism.rotation.y
	game.advance(0.1)
	check(not solar.active and not ice.active and not oxygen.active and not habitat.active,
		"Night power loss must reach every starter consumer's operating state")
	check(solar.mechanism.rotation.x == night_tracking and ice.mechanism.rotation.y == night_drill,
		"Offline solar tracking and extraction must stop")
	check(habitat.glass.emission_energy_multiplier == 0.0, "Offline habitat windows must go dark")
	check(not ice.work_light.visible, "Offline work lights must turn off")
	check(oxygen.lamps.all(func(lamp: MeshInstance3D): return lamp.material_override == oxygen.unlit),
		"Offline equipment must not show running telemetry")
	game.simulation.place("reactor", Vector2i(0, -1))
	var reactor: LunarModule = game.site.models[Vector2i(0, -1)]
	check(reactor.active and ice.active and habitat.active and not solar.active,
		"Night reactor must restore consumers without claiming solar generation")
	for kind in ["support_hub", "tunnel", "power_line", "lab", "mine", "landing_pad"]:
		var model := LunarModule.new()
		model.build(kind)
		model.set_active(true)
		model.advance(0.25)
		check(model.lamps.size() > 0, "Every module needs operating telemetry: " + kind)
		if not (kind in ["tunnel", "power_line"]):
			check(model.mechanism != null, "Production/hub module needs a functional mechanism: " + kind)
		model.free()
	for model: LunarModule in game.site.models.values():
		var bounds := module_bounds(model, model)
		check(_fits_cell(bounds),
			"Detailed hardware must fit its construction cell: " + str(model.get_meta("kind")))
		check(bounds.size.y >= 1.7,
			"Starter and reactor silhouettes must be substantial: " + str(model.get_meta("kind")))
	game.restart()


func check_day_night_fade(game: ColonyGame) -> void:
	game.restart()
	check(is_equal_approx(game.site.sun.light_energy, LunarSite.DAY_ENERGY),
		"New game must start with full daylight energy")
	game.simulation.day = ColonySimulation.DAYLIGHT_DAYS - 1
	game.simulation.day_accumulator = 0.5
	game.refresh()
	var prev_energy := game.site.sun.light_energy
	check(is_equal_approx(prev_energy, LunarSite.DAY_ENERGY),
		"Dusk start must still be at full daylight energy")
	var saw_intermediate := false
	for i in range(24):
		game.advance(0.25)
		var energy := game.site.sun.light_energy
		check(energy <= prev_energy + 0.0001, "Dusk lighting must fade monotonically downward")
		if energy < LunarSite.DAY_ENERGY - 0.1 and energy > LunarSite.NIGHT_ENERGY + 0.1:
			saw_intermediate = true
		prev_energy = energy
	check(saw_intermediate, "Dusk transition must pass through intermediate faded lighting")
	check(is_equal_approx(game.site.sun.light_energy, LunarSite.NIGHT_ENERGY),
		"Dusk transition must settle at night lighting energy")
	game.simulation.day = ColonySimulation.CYCLE_DAYS
	game.simulation.day_accumulator = 0.25
	game.refresh()
	var mid_dawn_energy := game.site.sun.light_energy
	check(mid_dawn_energy > LunarSite.NIGHT_ENERGY + 0.1 and mid_dawn_energy < LunarSite.DAY_ENERGY - 0.1,
		"Dawn midpoint must render intermediate lighting")
	game.toggle_pause()
	game.advance(0.25)
	check(is_equal_approx(game.site.sun.light_energy, mid_dawn_energy),
		"Pause must freeze day/night lighting transition")
	game.toggle_pause()
	prev_energy = game.site.sun.light_energy
	for i in range(12):
		game.advance(0.25)
		var energy := game.site.sun.light_energy
		check(energy >= prev_energy - 0.0001, "Dawn lighting must fade monotonically upward")
		prev_energy = energy
	check(is_equal_approx(game.site.sun.light_energy, LunarSite.DAY_ENERGY),
		"Dawn transition must settle back at full daylight energy")
	game.restart()


func check_storage_structures_visuals(game: ColonyGame) -> void:
	for kind in ["battery", "water_tank", "oxygen_tank"]:
		var model := LunarModule.new()
		game.site.add_child(model)
		model.build(kind)
		model.set_active(true)
		check(model.storage_segments.size() == 6 and model.storage_gauge_bar != null
			and model.storage_gauge_pointer != null,
			"Storage structure must expose segmented gauge, physical bar, and pointer: " + kind)
		check(model.flow_lamps.size() >= 4 and model.lamps.size() > 0 and model.mechanism != null,
			"Storage structure must have flow lamps, telemetry lamps, and mechanism: " + kind)
		check(model.work_light != null and model.work_light.visible,
			"Active storage structure must enable service light: " + kind)

		# Footprint and minimum height across all 4 facings and connector states.
		for f in range(4):
			model.set_facing(f)
			model.set_connections(15, 15)
			var bounds := module_bounds(model, model)
			check(_fits_cell(bounds), "Storage structure must fit cell bounds at facing %d: %s" % [f, kind])
			check(bounds.size.y >= 1.7, "Storage structure must meet >= 1.7m height rule: " + kind)

		# Fill level indicator matches authoritative quantity with non-color cues (bar scale + pointer Y + segments).
		model.set_storage_state(0.0, 0)
		var empty_ptr_y := model.storage_gauge_pointer.position.y
		var empty_bar_sy := model.storage_gauge_bar.scale.y
		var empty_lit := model.storage_segments.filter(func(s: MeshInstance3D): return s.material_override == model.lit).size()

		model.set_storage_state(0.5, 0)
		var half_ptr_y := model.storage_gauge_pointer.position.y
		var half_bar_sy := model.storage_gauge_bar.scale.y
		var half_lit := model.storage_segments.filter(func(s: MeshInstance3D): return s.material_override == model.lit).size()

		model.set_storage_state(1.0, 0)
		var full_ptr_y := model.storage_gauge_pointer.position.y
		var full_bar_sy := model.storage_gauge_bar.scale.y
		var full_lit := model.storage_segments.filter(func(s: MeshInstance3D): return s.material_override == model.lit).size()

		check(empty_lit == 0 and half_lit == 3 and full_lit == 6,
			"Lit gauge segments must match 0%%/50%%/100%% fill: " + kind)
		check(empty_ptr_y < half_ptr_y and half_ptr_y < full_ptr_y,
			"Physical gauge pointer height must rise monotonically without relying on color: " + kind)
		check(empty_bar_sy < half_bar_sy and half_bar_sy < full_bar_sy,
			"Physical gauge bar scale must grow monotonically from empty to full: " + kind)

		# Flow animation direction reverses between charging (+1) and discharging (-1) and stops when idle (0) or offline.
		model.set_storage_state(0.5, 1)
		var charge_t0 := model.flow_time
		model.advance(0.25)
		var charge_t1 := model.flow_time
		var charge_lit := model.flow_lamps.filter(func(l: MeshInstance3D): return l.material_override == model.lit).size()
		check(charge_t1 > charge_t0 and charge_lit > 0,
			"Charging storage must advance flow wave inward with lit lamps: " + kind)

		model.set_storage_state(0.5, -1)
		model.advance(0.25)
		var discharge_t := model.flow_time
		var discharge_lit := model.flow_lamps.filter(func(l: MeshInstance3D): return l.material_override == model.warn_lit).size()
		check(discharge_t < charge_t1 and discharge_lit > 0,
			"Discharging storage must reverse flow direction and switch to discharge lamps: " + kind)

		model.set_storage_state(0.5, 0)
		var idle_t := model.flow_time
		model.advance(0.25)
		check(is_equal_approx(model.flow_time, idle_t),
			"Idle storage must stop flow animation: " + kind)
		check(model.flow_lamps.all(func(l: MeshInstance3D): return l.material_override == model.unlit),
			"Idle storage must turn off flow lamps: " + kind)

		model.set_storage_state(0.5, 1)
		model.set_active(false)
		var offline_t := model.flow_time
		model.advance(0.25)
		check(is_equal_approx(model.flow_time, offline_t) and not model.work_light.visible,
			"Offline storage must freeze flow animation and disable service light: " + kind)
		check(model.flow_lamps.all(func(l: MeshInstance3D): return l.material_override == model.unlit),
			"Offline storage must turn off flow lamps: " + kind)
		model.free()

	# Live scene & HUD integration: place battery, verify fill/flow sync, pause freeze, and inspector text.
	var batt_cell := Vector2i(1, 1)
	check(game.simulation.place("battery", batt_cell), "Scene must allow placing battery bank")
	var batt_model: LunarModule = game.site.models[batt_cell]
	check(batt_model.storage_flow == 1, "Placed battery in daylight surplus must sync charging flow")
	game.simulation.set_building_stored(batt_cell, "power", 30.0)
	check(is_equal_approx(batt_model.storage_fill, 0.5), "Scene must sync authoritative storage fill to module")
	game.activate_cell(batt_cell)
	check("Battery bank" in game.hud.inspector.text and "Reserve: 30.0 / 60 power (50%)" in game.hud.inspector.text
		and "Flow: CHARGING" in game.hud.inspector.text,
		"Inspector must display battery reserve quantity and flow state")
	game.toggle_pause()
	var paused_flow := batt_model.flow_time
	game.advance(0.25)
	check(is_equal_approx(batt_model.flow_time, paused_flow), "Pause must freeze storage flow animation")
	game.toggle_pause()
	game.restart()


func check_structure_states(game: ColonyGame) -> void:
	# Verify shared construction (0%, 50%, 100%), damaged and repairing states across ALL catalog kinds.
	for kind in BuildingCatalog.ORDER:
		var model := LunarModule.new()
		game.site.add_child(model)
		model.build(kind)
		model.set_active(true)
		var pristine_white_v := model.white.albedo_color.v

		model.set_build_progress(0.0)
		check(model.foundation_root.visible and model.construction_rig.visible,
			"0%% construction must show foundation and construction rig: " + kind)
		check(not model.damage_rig.visible and not model.repair_rig.visible,
			"Construction state must hide damage/repair rigs: " + kind)
		var visible_at_0 := _count_visible_body_parts(model)
		check(visible_at_0 == 0, "0%% construction must hide primary body parts: " + kind)
		check(_fits_cell(module_bounds(model, model)),
			"0%% construction state must fit cell footprint: " + kind)

		model.set_build_progress(0.5)
		var visible_at_50 := _count_visible_body_parts(model)
		check(visible_at_50 > 0 and visible_at_50 < model._body_parts.size(),
			"50%% construction must partially reveal primary form: " + kind)
		var crane_before := model.construction_arm.rotation.y
		model.advance(0.25)
		check(model.construction_arm.rotation.y != crane_before,
			"Construction crane arm must animate while building: " + kind)
		check(_fits_cell(module_bounds(model, model)),
			"50%% construction state must fit cell footprint: " + kind)

		model.set_build_progress(1.0)
		check(not model.construction_rig.visible, "100%% build must hide construction rig: " + kind)
		check(_count_visible_body_parts(model) == model._body_parts.size(),
			"100%% build must reveal all body parts: " + kind)

		model.set_condition(ColonySimulation.CONDITION_DAMAGED)
		check(model.damage_rig.visible and model.hazard_placard.visible and model.bent_panel.visible,
			"Damaged state must display non-color hazard placard and bent panel: " + kind)
		check(model.white.albedo_color.v < pristine_white_v - 0.1,
			"Damaged state must dust-darken structure surfaces: " + kind)
		model.advance(0.35)
		check(_fits_cell(module_bounds(model, model)),
			"Damaged state must fit cell footprint: " + kind)

		model.set_condition(ColonySimulation.CONDITION_REPAIRING, 0.6)
		check(model.repair_rig.visible and not model.damage_rig.visible,
			"Repairing state must show repair rig and hide damage rig: " + kind)
		var arm_before := model.repair_arm.rotation.y
		model.advance(0.25)
		check(model.repair_arm.rotation.y != arm_before,
			"Repair arm must articulate during repair: " + kind)
		check(model.repair_segments[0].material_override == model.repair_lit
			and model.repair_segments[4].material_override == model.unlit,
			"Repair progress strip must reflect partial progress: " + kind)
		check(_fits_cell(module_bounds(model, model)),
			"Repairing state must fit cell footprint: " + kind)

		model.set_condition(ColonySimulation.CONDITION_OPERATIONAL)
		check(not model.damage_rig.visible and not model.repair_rig.visible,
			"Operational state must hide damage and repair rigs: " + kind)
		check(is_equal_approx(model.white.albedo_color.v, pristine_white_v),
			"Operational state must restore clean surface color: " + kind)
		check(_fits_cell(module_bounds(model, model)),
			"Operational state must fit cell footprint: " + kind)
		model.free()

	var hab_cell := Vector2i(-1, 0)
	var hab_model: LunarModule = game.site.models[hab_cell]
	game.simulation.set_building_build_progress(hab_cell, 0.5)
	game.activate_cell(hab_cell)
	check(hab_model.construction_rig.visible, "Simulation build_progress must drive LunarModule visuals")
	check("UNDER CONSTRUCTION" in game.hud.inspector.text, "Inspector must report construction state")
	game.toggle_pause()
	var paused_crane := hab_model.construction_arm.rotation.y
	game.advance(0.25)
	check(hab_model.construction_arm.rotation.y == paused_crane, "Pause must freeze construction arm")
	game.toggle_pause()

	game.simulation.set_building_build_progress(hab_cell, 1.0)
	game.simulation.set_building_condition(hab_cell, ColonySimulation.CONDITION_DAMAGED)
	game.activate_cell(hab_cell)
	check(hab_model.damage_rig.visible, "Simulation damaged condition must drive LunarModule visuals")
	check("DAMAGED" in game.hud.inspector.text, "Inspector must report damaged state without color")
	game.toggle_pause()
	var paused_state_time := hab_model.state_time
	game.advance(0.25)
	check(hab_model.state_time == paused_state_time, "Pause must freeze damaged warning pattern")
	game.toggle_pause()

	game.simulation.set_building_condition(hab_cell, ColonySimulation.CONDITION_REPAIRING, 0.6)
	game.activate_cell(hab_cell)
	check(hab_model.repair_rig.visible, "Simulation repairing condition must drive LunarModule visuals")
	check("UNDER REPAIR" in game.hud.inspector.text, "Inspector must report repair progress")
	game.toggle_pause()
	var paused_repair := hab_model.repair_arm.rotation.y
	game.advance(0.25)
	check(hab_model.repair_arm.rotation.y == paused_repair, "Pause must freeze repair arm")
	game.toggle_pause()
	game.restart()


func check_landing_pad_and_supply_ships(game: ColonyGame) -> void:
	var pad_cell := ColonySimulation.STARTER_LANDING_PAD_CELL
	check(game.site.models.has(pad_cell) and game.site.landers.has(pad_cell),
		"Scene must spawn starter landing pad and its supply lander")
	var lander: SupplyLander = game.site.landers[pad_cell]
	check(lander.visible and lander.current_phase == "approaching",
		"Starter supply lander must be visible on approach at new game")
	check("Supplies 0 t" in game.hud.stats.text, "HUD must display initial supply stockpile")
	check("Next landing:" in game.hud.logistics.text, "HUD must display delivery timing")

	game.toggle_pause()
	var paused_y := lander.craft.position.y
	game.advance(0.25)
	check(lander.craft.position.y == paused_y and game.simulation.supplies == 0.0,
		"Pause must freeze lander motion and deliveries")
	game.toggle_pause()

	var y_start := lander.craft.position.y
	for i in range(24):
		game.advance(0.25)
	check(lander.craft.position.y < y_start, "Supply ship must visibly descend toward the pad")
	check(game.simulation.supplies == 0.0, "No supply may be credited while ship is still descending")

	for i in range(16):
		game.advance(0.20)
	check(is_equal_approx(game.simulation.supplies, ColonySimulation.SUPPLY_DELIVERY_AMOUNT),
		"Completed landing must credit one supply shipment")
	check("Supplies 4 t" in game.hud.stats.text, "HUD must update supply stockpile after delivery")
	check(lander.current_phase == "departing", "Lander must depart after delivery completes")
	var y_depart := lander.craft.position.y
	game.advance(0.25)
	check(lander.craft.position.y > y_depart, "Departing lander must visibly climb away from pad")
	check(is_equal_approx(game.simulation.supplies, ColonySimulation.SUPPLY_DELIVERY_AMOUNT),
		"Departure motion must not double-credit supplies")

	var supplies_before_gap := game.simulation.supplies
	game.set_speed(4)
	game.advance(120.0)
	check(is_equal_approx(game.simulation.supplies, supplies_before_gap),
		"Large background gap must be clamped and not trigger phantom deliveries")

	var pad2_cell := Vector2i(3, -2)
	check(game.simulation.place("landing_pad", pad2_cell), "Constructing second landing pad must succeed")
	check(game.site.landers.size() == 2, "Second landing pad must get its own SupplyLander instance")
	check(game.site.landers[pad_cell] != game.site.landers[pad2_cell],
		"Pads must not share mutable lander instances")
	check("Supply pads: 2 active" in game.hud.logistics.text, "HUD must show active pad count")

	game.simulation.demolish(pad2_cell)
	await process_frame
	check(game.site.landers.size() == 1 and not game.site.landers.has(pad2_cell),
		"Demolishing a landing pad must remove its SupplyLander")

	game.restart()
	await process_frame
	check(game.site.landers.size() == 1 and game.site.landers[pad_cell].visible
		and game.site.landers[pad_cell].current_phase == "approaching",
		"Restart must restore starter landing pad and approaching supply ship")
	check(game.simulation.supplies == 0.0, "Restart must reset supplies to 0")


func check_capcom_hud_and_overhead_map(game: ColonyGame) -> void:
	game.restart()
	await process_frame
	# 1. Segmented LED gauges track real simulation totals + hover delta previews
	var pwr_gauge: LedGauge = game.hud.led_gauges["power"]
	var heat_gauge: LedGauge = game.hud.led_gauges["heat"]
	check(is_equal_approx(pwr_gauge.supply, 12.0) and is_equal_approx(pwr_gauge.demand, 9.0),
		"Power LED gauge must mirror starter supply and demand")
	check(pwr_gauge.status_tag() == "OK", "Power gauge must report OK with surplus")
	game.hud._on_tool_hovered("reactor")
	check(is_equal_approx(pwr_gauge.preview_delta, 24.0) and is_equal_approx(heat_gauge.preview_delta, 12.0),
		"Hovering Reactor card must preview +24 power and +12 heat deltas on LED gauges")
	game.hud._on_tool_hovered("")
	check(is_zero_approx(pwr_gauge.preview_delta), "Clearing hover must reset LED gauge delta")

	# 2. BuildDeck category filtering & Rotate [R] control
	game.hud.build_deck.set_category("power")
	check(game.hud.tool_buttons["reactor"].visible and game.hud.tool_buttons["solar"].visible
		and not game.hud.tool_buttons["lab"].visible,
		"Power category must show power modules and hide ops modules")
	game.hud.build_deck.set_category("links")
	check(game.hud.tool_buttons["support_hub"].visible and game.hud.tool_buttons["tunnel"].visible
		and game.hud.tool_buttons["power_line"].visible and not game.hud.tool_buttons["reactor"].visible,
		"Links category must show standardized connector tools")
	game.hud.build_deck.set_category("all")
	check(game.hud.tool_buttons["lab"].visible and game.hud.tool_buttons["mine"].visible,
		"All category must restore every module card")
	check(game.hud.rotate_button != null and game.hud.facing_label != null and "Auto" in game.hud.facing_label.text,
		"CAPCOM build deck must expose Rotate [R] facing control")

	# 3. OverheadMap click-to-pan, lens switching, and collapse toggle
	var radar_rect: Rect2 = game.hud.overhead_map.radar_canvas.get_global_rect()
	check(radar_rect.size.x >= 180.0 and radar_rect.size.y >= 180.0,
		"Overhead radar canvas must have substantial interactive size")
	var cam_before := game.camera_rig.position
	await click(radar_rect.position + radar_rect.size * Vector2(0.82, 0.22))
	check(game.camera_rig.position.distance_to(cam_before) > 2.0,
		"Clicking overhead radar must pan camera toward clicked lunar sector")
	game.camera_command("Home")
	check(game.camera_rig.position == Vector3.ZERO, "Home camera command must recenter outpost")
	game.hud.overhead_map.set_lens("power")
	check(game.hud.overhead_map.current_lens == "power", "Overhead map lens must switch to power")
	game.hud.overhead_map.set_lens("all")
	game.hud.toggle_overhead_map()
	check(game.hud.overhead_map.collapsed and not game.hud.overhead_map.body_box.visible,
		"Toggling overhead map must collapse radar body")
	game.hud.toggle_overhead_map()
	check(not game.hud.overhead_map.collapsed and game.hud.overhead_map.body_box.visible,
		"Toggling overhead map again must restore radar body")

	# 4. CAPCOM CommsBanner escalation and 1-click Focus Problem action
	game.simulation.place("reactor", Vector2i(0, -1))
	game.simulation.set_building_condition(Vector2i(0, -1), ColonySimulation.CONDITION_DAMAGED)
	game.simulation.report("Life-support alert: Reactor #7 damaged!")
	check(game.hud.comms_banner.severity == "critical" and game.hud.comms_banner.action_button.visible,
		"Damaged module alert must escalate CAPCOM comms to critical with 1-click action")
	game.hud.comms_banner.action_button.pressed.emit()
	check(game.selected == Vector2i(0, -1) and game.hud.details_panel.visible,
		"Clicking FOCUS PROBLEM must select and inspect the damaged module")

	# 5. 3D adjacency link previews when hovering next to existing modules
	game.site.show_preview(Vector2i(1, 0), true, true)
	game.site.show_preview_links(Vector2i(1, 0), game.simulation, true)
	check(game.site.preview_links[Vector2i.LEFT].visible and not game.site.preview_links[Vector2i.RIGHT].visible,
		"3D build preview must highlight adjacent utility link connections")
	game.site.hide_preview_links()
	game.restart()


func _has_named_descendant(node: Node, target_name: String) -> bool:
	if node.name == target_name:
		return true
	for child in node.get_children():
		if _has_named_descendant(child, target_name):
			return true
	return false


func check_thermal_radiator_array(game: ColonyGame) -> void:
	game.restart()
	# 1. Verify footprint bounds across all 4 facings, full 360-degree feathering sweep, and stowed pose.
	var standalone := LunarModule.new()
	game.site.add_child(standalone)
	standalone.build("radiator")
	var base_bounds := module_bounds(standalone, standalone)
	check(base_bounds.size.y >= 1.7, "Thermal radiator must meet minimum 1.7-unit height")
	check(standalone.lamps.size() >= 4, "Thermal radiator must expose coolant-loop telemetry lamps")
	check(standalone.work_light != null, "Thermal radiator must include a shared service light")
	check(_has_named_descendant(standalone, "RadiatorPanel"),
		"Thermal radiator must build wings with shared RadiatorPanel helper")
	for f in range(4):
		standalone.set_facing(f)
		standalone.set_active(false)
		check(_fits_cell(module_bounds(standalone, standalone)),
			"Offline stowed radiator must fit cell bounds at facing %d" % f)
		standalone.set_active(true)
		for step_idx in range(16):
			standalone.mechanism.rotation.y = TAU * float(step_idx) / 16.0
			check(_fits_cell(module_bounds(standalone, standalone)),
				"Feathering radiator must fit cell bounds at facing %d step %d" % [f, step_idx])
	standalone.free()

	# 2. Verify reactor uses the same shared RadiatorPanel helper and stays within bounds.
	check(game.simulation.place("reactor", Vector2i(0, -1)), "Place reactor for consistency check")
	var reactor_model: LunarModule = game.site.models[Vector2i(0, -1)]
	check(_has_named_descendant(reactor_model, "RadiatorPanel"),
		"Reactor side fins must share RadiatorPanel helper")
	check(_fits_cell(module_bounds(reactor_model, reactor_model)),
		"Reactor with shared radiator panels must stay within cell bounds")

	# 3. Place thermal radiator on the starter outpost (low load) vs with reactor (full load).
	game.restart()
	check(game.simulation.place("radiator", Vector2i(1, 0)), "Place thermal radiator on hub East port")
	var rad: LunarModule = game.site.models[Vector2i(1, 0)]
	check(rad.active and rad.work_light.visible, "Active radiator must enable its service light")
	check(rad.heat_load > 0.0 and rad.heat_load < 0.5, "Starter loop must give radiator a low partial heat_load")
	var yaw_before := rad.mechanism.rotation.y
	var phase_before := rad.radiator_phase
	game.advance(0.25)
	var low_load_delta := rad.radiator_phase - phase_before
	check(rad.mechanism.rotation.y != yaw_before and low_load_delta > 0.0,
		"Active thermal radiator must feather its wings while unpaused")

	# Pause freezes feathering and telemetry lamps.
	game.toggle_pause()
	var paused_yaw := rad.mechanism.rotation.y
	var paused_lamp: Material = rad.lamps[0].material_override
	game.advance(0.25)
	check(is_equal_approx(rad.mechanism.rotation.y, paused_yaw),
		"Pause must freeze thermal radiator wing feathering")
	check(rad.lamps[0].material_override == paused_lamp,
		"Pause must freeze thermal radiator coolant-loop lamps")
	game.toggle_pause()

	# Adding a reactor raises heat_load to 1.0 and measurably increases animation rate.
	check(game.simulation.place("reactor", Vector2i(0, -1)), "Add reactor to raise thermal rejection load")
	check(is_equal_approx(rad.heat_load, 1.0), "Reactor excess heat must drive radiator model to full heat_load")
	var high_phase_before := rad.radiator_phase
	game.advance(0.25)
	var high_load_delta := rad.radiator_phase - high_phase_before
	check(high_load_delta > low_load_delta * 2.0,
		"Radiator animation rate must scale up with simulated heat load")

	# HUD inspector reports thermal radiator rejection load.
	game.select_tool("")
	game.activate_cell(Vector2i(1, 0))
	check("Thermal radiator" in game.hud.inspector.text and "heat rejected" in game.hud.inspector.text,
		"Inspector must display Thermal radiator heat rejection readout")

	# Going offline (night without reactor) parks wings in stowed pose and freezes them.
	game.simulation.demolish(Vector2i(0, -1))
	game.simulation.day = ColonySimulation.DAYLIGHT_DAYS + 1
	game.simulation.day_accumulator = 0.0
	game.simulation.recalculate()
	game.refresh()
	check(not rad.active and not rad.work_light.visible,
		"Offline radiator must turn off active state and service light")
	check(is_equal_approx(rad.mechanism.rotation.y, LunarModule.RADIATOR_STOWED_YAW),
		"Offline radiator must park mast at stowed yaw")
	check(rad._radiator_wings.size() == 2
		and is_equal_approx(rad._radiator_wings[0].rotation.y, -LunarModule.RADIATOR_STOWED_CANT)
		and is_equal_approx(rad._radiator_wings[1].rotation.y, LunarModule.RADIATOR_STOWED_CANT),
		"Offline radiator wings must fold into stowed pose")
	check(rad.lamps.all(func(lamp: MeshInstance3D): return lamp.material_override == rad.unlit),
		"Offline radiator lamps must be unlit")
	var stowed_yaw := rad.mechanism.rotation.y
	game.advance(0.25)
	check(is_equal_approx(rad.mechanism.rotation.y, stowed_yaw),
		"Offline radiator must stay frozen in stowed pose during advance()")
	game.restart()


func _count_visible_body_parts(model: LunarModule) -> int:
	var count := 0
	for entry: Dictionary in model._body_parts:
		if (entry["node"] as Node3D).visible:
			count += 1
	return count


func _fits_cell(bounds: AABB) -> bool:
	return (
		bounds.position.x >= -LunarSite.CELL_SIZE * 0.5 - 0.001
		and bounds.end.x <= LunarSite.CELL_SIZE * 0.5 + 0.001
		and bounds.position.z >= -LunarSite.CELL_SIZE * 0.5 - 0.001
		and bounds.end.z <= LunarSite.CELL_SIZE * 0.5 + 0.001
	)


func module_bounds(node: Node3D, model: LunarModule) -> AABB:
	var bounds := AABB()
	if node is MeshInstance3D:
		var transform := model.global_transform.affine_inverse() * node.global_transform
		bounds = transform * node.get_aabb()
	for child in node.get_children():
		if child is Node3D:
			bounds = bounds.merge(module_bounds(child, model))
	return bounds


func check_save_load_and_recovery_ui(game: ColonyGame) -> void:
	var mem := SaveStorageBackend.MemoryBackend.new()
	game.configure_save_store(ColonySaveStore.new(mem))
	game.restart()
	await process_frame

	# Lifecycle suspend on untouched starter colony must not create a noisy autosave.
	var fresh_suspend := game.on_lifecycle_suspend()
	check(not fresh_suspend["ok"] and fresh_suspend["error_code"] == "skipped_fresh",
		"Lifecycle suspend must skip autosave on untouched Day 1 starter colony")

	# Build Colony A, grade terrain, advance time past an autosave milestone, and manually save via HUD.
	var colony_a_id := game.simulation.colony_id
	check(game.simulation.place("reactor", Vector2i(0, -1)), "Place Colony A reactor")
	check(game.simulation.bulldoze(Vector2i(4, -4)), "Grade Colony A extra pad")
	game.set_speed(4)
	for i in range(24):
		game.advance(0.25) # +6 days at 4s/day -> Day 7, triggers interval autosave
	check(game.simulation.day == 7, "Colony A should reach Day 7")
	check(mem.key_exists(ColonySaveStore.primary_key(ColonySaveStore.SLOT_AUTOSAVE)),
		"Reaching autosave interval must populate autosave slot")

	await click(game.hud.save_button.get_global_rect().get_center())
	check(game.last_save_result["ok"], "HUD Save button must save Colony A")
	check("Saved colony (Day 7)" in game.hud.save_status.text, "HUD must report successful manual save")

	# Mutate Colony A further (Day 10 + extra lab), save again to create Day 7 backup.
	check(game.simulation.place("lab", Vector2i(1, 1)), "Place Colony A lab")
	for i in range(12):
		game.advance(0.25) # +3 days at 4s/day -> Day 10
	game.hud.save_button.pressed.emit()
	check(game.last_save_result["ok"] and mem.key_exists(ColonySaveStore.backup_key(ColonySaveStore.SLOT_MANUAL)),
		"Second manual save must rotate previous save into backup")

	# Restart starts Colony B without overwriting Colony A's manual or autosave slots.
	game.restart()
	await process_frame
	check(game.simulation.colony_id != colony_a_id and game.site.models.size() == 6,
		"Restart must create a distinct new colony and restore starter visuals")
	check(not game.site.terrain.pad_targets.has(Vector2i(4, -4)),
		"Restart must clear Colony A graded pad")

	# Attempting to save Colony B over Colony A must be blocked and show Confirm Overwrite button.
	game.hud.save_button.pressed.emit()
	check(not game.last_save_result["ok"] and game.last_save_result["error_code"] == "colony_conflict",
		"Saving Colony B over Colony A must trigger colony_conflict")
	check(game.hud.confirm_overwrite_button.visible and "SAVE WARNING:" in game.hud.save_status.text,
		"HUD must show explicit warning and Confirm Overwrite button on colony conflict")

	# Clicking Load Auto recovers Colony A cleanly in both simulation and 3D scene.
	game.hud.load_auto_button.pressed.emit()
	await process_frame
	check(game.last_save_result["ok"] and game.simulation.colony_id == colony_a_id,
		"HUD Load Auto must recover Colony A after restart")
	check(game.site.models.has(Vector2i(0, -1)) and game.site.terrain.pad_targets.has(Vector2i(4, -4)),
		"Loading save must restore 3D modules and graded terrain pads")
	check(not game.hud.confirm_overwrite_button.visible,
		"Successful load must clear pending overwrite prompt")

	# Lifecycle suspend on progressed Colony A updates autosave cleanly.
	game.advance(0.25)
	var suspend_res := game.on_lifecycle_suspend()
	check(suspend_res["ok"], "Lifecycle suspend must autosave progressed same-colony session")

	# Corrupt manual primary: HUD Load must display explicit error + Restore Backup without altering live state.
	var day_before_corrupt := game.simulation.day
	mem.store[ColonySaveStore.primary_key(ColonySaveStore.SLOT_MANUAL)] = "{corrupted_json"
	game.hud.load_button.pressed.emit()
	check(not game.last_save_result["ok"] and game.last_save_result["error_code"] == "corrupt_json",
		"Loading corrupt manual save must report corrupt_json")
	check(game.simulation.day == day_before_corrupt,
		"Failed corrupt load must not reset or alter active colony")
	check("LOAD ERROR:" in game.hud.save_status.text and game.hud.restore_backup_button.visible,
		"HUD must surface corrupt save error and reveal Restore Backup button")

	# Clicking Restore Backup recovers Day 7 snapshot cleanly while preserving corrupt primary.
	game.hud.restore_backup_button.pressed.emit()
	await process_frame
	check(game.last_save_result["ok"] and game.simulation.day == 7,
		"HUD Restore Backup must load the preserved Day 7 backup")
	check(mem.store[ColonySaveStore.primary_key(ColonySaveStore.SLOT_MANUAL)] == "{corrupted_json",
		"Backup restore must keep the corrupt primary preserved")

	# Explicit Confirm Overwrite after restart succeeds and clears prompt.
	game.restart()
	await process_frame
	game.hud.save_button.pressed.emit()
	check(game.hud.confirm_overwrite_button.visible,
		"Saving over protected corrupt file must require explicit confirmation")
	game.hud.confirm_overwrite_button.pressed.emit()
	check(game.last_save_result["ok"] and not game.hud.confirm_overwrite_button.visible,
		"Clicking Confirm Overwrite must complete the explicit overwrite")

	# Storage unavailable must be visibly reported in HUD.
	mem.available = false
	game.hud.save_button.pressed.emit()
	check(not game.last_save_result["ok"] and game.last_save_result["error_code"] == "storage_unavailable",
		"Unavailable storage must fail save cleanly")
	check("SAVE ERROR:" in game.hud.save_status.text, "Storage denial must be visible in HUD")
	mem.available = true

	# Reset to clean fresh store for subsequent tests in run().
	game.configure_save_store(ColonySaveStore.new(SaveStorageBackend.MemoryBackend.new()))
	game.restart()
	await process_frame


func check_prospecting_and_survey_flag_visuals(game: ColonyGame) -> void:
	game.restart()
	await process_frame
	var site := game.site
	var sim := game.simulation

	# 1. Geological fog-of-war in terrain overlay_image.
	var starter_px := site.overlay_image.get_pixel(10, 10)
	check(starter_px.a > 0.5, "Starter surveyed origin must be marked surveyed in overlay alpha")
	var far_cell := Vector2i(6, 0)
	var far_px := site.overlay_image.get_pixel(far_cell.x + 10, far_cell.y + 10)
	check(far_px.a < 0.5, "Unsurveyed cell outside starter zone must be marked unsurveyed in overlay alpha")
	var unsurveyed_ice := Vector2i(-5, 0)
	check(sim.has_ice(unsurveyed_ice) and not sim.is_surveyed(unsurveyed_ice),
		"Test fixture expects (-5, 0) to be unsurveyed ice")
	var ice_fog_px := site.overlay_image.get_pixel(unsurveyed_ice.x + 10, unsurveyed_ice.y + 10)
	check(ice_fog_px.r < 0.5 and ice_fog_px.a < 0.5,
		"Unsurveyed ice must stay hidden under geological fog-of-war in overlay texture")

	# 2. Persistent 3D SurveyFlag creation, styling, footprint bounds, auto-stow, and removal.
	var flag_cell := Vector2i(2, 2)
	var flag_id := sim.place_flag(flag_cell, SiteSurvey.FLAG_ICE, "Ice Pocket A")
	check(flag_id > 0 and site.survey_flags.has(flag_id),
		"Planting a survey flag must spawn a 3D SurveyFlag visual")
	var flag_node: SurveyFlag = site.survey_flags[flag_id]
	check(flag_node.icon_front.text == "ICE" and flag_node.icon_back.text == "ICE",
		"SurveyFlag must display dual-sided icon code matching SiteSurvey.FLAG_STYLES")
	var expected_pos := site.surface_position(flag_cell)
	check(flag_node.position.distance_to(expected_pos) < 0.01,
		"SurveyFlag must sit on the tile's terrain surface position")
	var max_extent := 0.0
	for child in flag_node.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			var aabb := mi.transform * mi.mesh.get_aabb()
			max_extent = maxf(max_extent, maxf(absf(aabb.position.x), absf(aabb.end.x)))
			max_extent = maxf(max_extent, maxf(absf(aabb.position.z), absf(aabb.end.z)))
	check(max_extent <= LunarSite.CELL_SIZE * 0.5,
		"SurveyFlag 3D geometry must stay within single-cell footprint (got %.3f)" % max_extent)

	# Building on a flagged tile must succeed and auto-stow the 3D flag visual.
	check(sim.place("tunnel", flag_cell), "Building on a flagged tile must not be blocked by the flag")
	await process_frame
	check(not site.survey_flags.has(flag_id),
		"Auto-stowing a flag on build must remove its 3D SurveyFlag visual")

	# Explicit flag removal must remove the 3D visual.
	var he3_flag_id := sim.place_flag(Vector2i(2, -2), SiteSurvey.FLAG_HELIUM3, "He3 Trace")
	check(site.survey_flags.has(he3_flag_id) and site.survey_flags[he3_flag_id].icon_front.text == "He3",
		"Helium-3 flag must render with He3 icon code")
	check(sim.remove_flag(he3_flag_id), "Removing survey flag must succeed")
	await process_frame
	check(not site.survey_flags.has(he3_flag_id), "Removing survey flag must free its 3D visual")

	# 3. Operational Science Lab prospecting range rings.
	check(site.prospect_rings.is_empty(), "Starter colony without Science Lab must have no prospect rings")
	check(sim.place("reactor", Vector2i(0, -1)), "Placing reactor at (0, -1) to power Science Lab")
	var lab_cell := Vector2i(1, 0)
	check(sim.place("lab", lab_cell), "Placing connected Science Lab at (1, 0) must succeed")
	await process_frame
	check(site.prospect_rings.has(lab_cell),
		"Operational Science Lab must create a 3D prospecting range ring")
	check(not site.prospect_rings_root.visible,
		"Prospect range rings must default hidden until overlay is enabled")
	site.set_prospect_overlay(true)
	check(site.prospect_rings_root.visible, "set_prospect_overlay(true) must show lab range rings")
	site.set_prospect_overlay(false)
	check(not site.prospect_rings_root.visible, "set_prospect_overlay(false) must hide lab range rings")

	# 4. Active prospecting scan marker, scanner rotation, pause freeze, and completion reveal.
	var scan_cell := Vector2i(6, 0)
	check(not sim.is_surveyed(scan_cell), "Target scan cell (6, 0) must begin unsurveyed")
	check(sim.start_prospect(scan_cell), "Queueing prospecting scan within lab range must succeed")
	await process_frame
	check(site.prospect_markers.has(scan_cell),
		"Queued prospecting scan must spawn a 3D scan marker")
	var marker: Node3D = site.prospect_markers[scan_cell]
	var head := marker.get_node("ScannerHead") as Node3D
	var yaw_before := head.rotation.y
	site.advance_modules(0.5, sim)
	check(not is_equal_approx(head.rotation.y, yaw_before),
		"Active prospecting scan marker must animate ScannerHead during advance_modules")

	# Isolating the lab pauses the job and freezes the scanner head.
	check(sim.set_building_isolated(lab_cell, true), "Isolating Science Lab must succeed")
	await process_frame
	check(not site.prospect_rings.has(lab_cell),
		"Isolating Science Lab must remove its active prospecting range ring")
	check(bool(marker.get_meta("paused", false)),
		"Prospecting marker must reflect paused state when lab loses coverage")
	var paused_yaw := head.rotation.y
	site.advance_modules(0.5, sim)
	check(is_equal_approx(head.rotation.y, paused_yaw),
		"Paused prospecting marker must freeze ScannerHead rotation")

	# Re-enabling lab and completing scan clears marker and reveals tile in overlay_image.
	check(sim.set_building_isolated(lab_cell, false), "Reconnecting Science Lab must succeed")
	sim.advance(2.1)
	await process_frame
	check(sim.is_surveyed(scan_cell), "Completing scan must mark target cell surveyed")
	check(not site.prospect_markers.has(scan_cell),
		"Completing prospecting scan must remove its 3D scan marker")
	var revealed_px := site.overlay_image.get_pixel(scan_cell.x + 10, scan_cell.y + 10)
	check(revealed_px.a > 0.5,
		"Completing prospecting scan must clear geological fog-of-war in overlay_image")

	game.restart()
	await process_frame


func check_hazard_hud_and_repair_controls(game: ColonyGame) -> void:
	game.restart()
	await process_frame
	var hud := game.hud
	var hp := hud.hazard_panel
	var sim := game.simulation
	check(hp != null, "ColonyHUD must mount HazardPanel")
	check(hp.status_badge.text == "OFF", "HazardPanel must start in OFF sandbox state")
	check(not hp.destructive_button.button_pressed and hp.destructive_button.text == "SAFE",
		"HazardPanel must start in SAFE non-destructive mode")

	# 1. Sandbox severity & destructive mode toggles
	hp.severity_buttons[HazardSystem.SEVERITY_STANDARD].pressed.emit()
	await process_frame
	check(sim.hazards.severity == HazardSystem.SEVERITY_STANDARD,
		"Clicking STD severity button must set simulation hazard severity to standard")
	check(hp.status_badge.text == "CLEAR", "HazardPanel badge must show CLEAR when enabled with no hazards")

	hp.destructive_button.button_pressed = true
	hp.destructive_button.pressed.emit()
	await process_frame
	check(sim.hazards.destructive_enabled,
		"Toggling destructive button must enable destructive hazards in simulation")
	check(hp.destructive_button.text == "LETHAL", "Destructive button must display LETHAL when enabled")

	# 2. Forecast hazard -> HazardPanel WATCH + CommsBanner FORECAST + Solar Shelter prompt
	sim.hazards.schedule_hazard(HazardSystem.HAZARD_SOLAR_FLARE, sim.day, HazardSystem.NO_TARGET_CELL, 2, 2, false)
	game.refresh()
	await process_frame
	check(hp.status_badge.text == "WATCH (1)", "Forecasted hazard must update HazardPanel badge to WATCH (1)")
	check(hp.hazard_list_box.get_child_count() == 1, "HazardPanel must render one card for forecasted hazard")
	check("Flare Incoming" in hp.shelter_button.text,
		"Solar Shelter button must prompt when a solar flare is forecast")
	check(hud.comms_banner.severity == "caution" and hud.comms_banner.severity_badge.text == "FORECAST",
		"CommsBanner must escalate to FORECAST caution when a hazard is forecasted")

	hp.shelter_button.button_pressed = true
	hp.shelter_button.pressed.emit()
	await process_frame
	check(sim.hazards.solar_shelter_active and "ENGAGED" in hp.shelter_button.text,
		"Solar Shelter toggle must engage simulation shelter posture")

	# 3. Active targeted hazard -> HazardPanel ACTIVE + CommsBanner critical ALERT + Focus target
	var hab_cell := Vector2i(-1, 0)
	sim.hazards.schedule_hazard(HazardSystem.HAZARD_METEOROID_IMPACT, sim.day, hab_cell, 0, 1, false)
	game.refresh()
	await process_frame
	check(hp.status_badge.text == "ACTIVE (1)", "Active hazard must update HazardPanel badge to ACTIVE (1)")
	check(hud.comms_banner.severity == "critical" and hud.comms_banner.action_button.visible
		and hud.comms_banner.action_cell == hab_cell,
		"CommsBanner must escalate to critical ALERT with FOCUS HAZARD action for active targeted hazard")

	# 4. DetailsPanel controls: Service, Reinforce, Isolate/Reconnect, Repair
	sim.hazards.dust_wear[hab_cell] = 0.4
	sim.hazards.schedule_hazard(HazardSystem.HAZARD_EQUIPMENT_FAILURE, sim.day, hab_cell, 1, 1, false)
	game.activate_cell(hab_cell)
	await process_frame
	check("Dust abrasion wear: 40%" in hud.inspector.text,
		"Inspector must display dust abrasion wear percentage")
	check(hud.details_service_button.visible and not hud.details_service_button.disabled,
		"Operational module must enable preventive Service button")
	var cr_before_service := sim.credits
	hud.details_service_button.pressed.emit()
	await process_frame
	check(is_equal_approx(sim.credits, cr_before_service - HazardSystem.SERVICE_COST),
		"Service button must charge SERVICE_COST through ColonySimulation")
	check(is_zero_approx(sim.hazards.get_dust_wear(hab_cell)),
		"Service button must clear dust abrasion wear on selected module")

	var cr_before_reinforce := sim.credits
	hud.details_reinforce_button.pressed.emit()
	await process_frame
	check(is_equal_approx(sim.credits, cr_before_reinforce - HazardSystem.REINFORCE_COST),
		"Reinforce button must charge REINFORCE_COST through ColonySimulation")
	check(sim.hazards.is_cell_reinforced(hab_cell) and "Reinforced plating:" in hud.inspector.text,
		"Reinforce button must reinforce cell and display countdown in inspector")

	hud.details_isolate_button.pressed.emit()
	await process_frame
	check(bool(sim.buildings[hab_cell].get("isolated", false)),
		"Isolate button must isolate selected module")
	check("ISOLATED" in hud.inspector.text and hud.details_isolate_button.text == "Reconnect to Grid",
		"Isolated module must show ISOLATED telemetry and Reconnect button")
	hud.details_isolate_button.pressed.emit()
	await process_frame
	check(not bool(sim.buildings[hab_cell].get("isolated", false)),
		"Reconnect button must reconnect isolated module")

	# Damaged module Repair button
	sim.set_building_condition(hab_cell, ColonySimulation.CONDITION_DAMAGED)
	game.activate_cell(hab_cell)
	await process_frame
	check(hud.details_repair_button.visible and not hud.details_repair_button.disabled,
		"Damaged module must show enabled Repair button when affordable")
	var repair_est := sim.repair_cost(hab_cell)
	var cr_before_repair := sim.credits
	hud.details_repair_button.pressed.emit()
	await process_frame
	check(str(sim.buildings[hab_cell]["condition"]) == ColonySimulation.CONDITION_REPAIRING,
		"Repair button must transition damaged module to repairing")
	check(is_equal_approx(sim.credits, cr_before_repair - float(repair_est["credits"])),
		"Repair button must charge exact repair_cost credits")

	# 5. Reactor core temp telemetry & SCRAM button
	var reactor_cell := Vector2i(0, -1)
	check(sim.place("reactor", reactor_cell), "Placing reactor at (0, -1) must succeed")
	sim.hazards.reactor_temp[reactor_cell] = 78.0
	game.activate_cell(reactor_cell)
	await process_frame
	check(hud.details_scram_button.visible and "EMERGENCY SCRAM" in hud.details_scram_button.text,
		"Critical reactor must show EMERGENCY SCRAM button")
	check("Reactor core: 78C (CRITICAL)" in hud.inspector.text,
		"Inspector must display reactor core temperature and thermal stage")
	hud.details_scram_button.pressed.emit()
	await process_frame
	check(bool(sim.buildings[reactor_cell].get("isolated", false)),
		"SCRAM button must isolate reactor")
	check(sim.hazards.get_reactor_temp(reactor_cell) < 40.0,
		"SCRAM button must cool reactor core below elevated threshold")

	game.restart()
	await process_frame


