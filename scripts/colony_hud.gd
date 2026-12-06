class_name ColonyHUD
extends CanvasLayer

## CAPCOM Arcade Deck + Interactive Overhead Tactical Map HUD coordinator,
## integrated with standardized Power/Service connectors, rotation, and HV power lines.

signal tool_selected(kind: String)
signal selection_cleared
signal rotate_requested
signal pause_requested
signal speed_requested(value: int)
signal restart_requested
signal camera_requested(command: String)
signal save_requested
signal load_requested(slot_id: String)
signal confirm_overwrite_requested
signal restore_backup_requested
signal focus_cell_requested(cell: Vector2i)
signal world_pan_requested(world_xz: Vector2)
signal demolish_cell_requested(cell: Vector2i)
signal repair_cell_requested(cell: Vector2i)
signal service_cell_requested(cell: Vector2i)
signal reinforce_cell_requested(cell: Vector2i)
signal scram_reactor_requested(cell: Vector2i)
signal isolate_cell_requested(cell: Vector2i, isolated: bool)
signal solar_shelter_requested(active: bool)
signal hazard_severity_requested(severity: String)
signal destructive_hazards_requested(enabled: bool)

var stats: Label
var utilities: Label
var logistics: Label
var save_status: Label
var objective: Label
var next_step_label: Label
var science_bar: ProgressBar
var exports_bar: ProgressBar
var event_log: Label
var details_panel: PanelContainer
var details_title: Label
var close_details_button: Button
var details_center_button: Button
var details_demolish_button: Button
var details_actions_box: VBoxContainer
var details_repair_button: Button
var details_service_button: Button
var details_reinforce_button: Button
var details_scram_button: Button
var details_isolate_button: Button
var inspector: Label
var tool_label: Label
var facing_label: Label
var rotate_button: Button
var pause_button: Button
var save_button: Button
var load_button: Button
var load_auto_button: Button
var confirm_overwrite_button: Button
var restore_backup_button: Button
var speed_buttons: Dictionary = {}
var tool_buttons: Dictionary = {}
var led_gauges: Dictionary = {}
var horizon_bar: HorizonBar
var overhead_map: OverheadMap
var comms_banner: CommsBanner
var hazard_panel: HazardPanel
var build_deck: BuildDeck
var cursor_hint: PanelContainer
var cursor_hint_label: Label

var mode := ""
var hovered_tool := ""
var current_selected := Vector2i(999, 999)
var last_simulation: ColonySimulation


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = CapcomTheme.build_root_theme()
	add_child(root)
	_build_top_bar(root)
	_build_save_bar(root)
	_build_left_column(root)
	_build_comms_banner(root)
	_build_overhead_map(root)
	_build_deck(root)
	_build_cursor_hint(root)


func _build_top_bar(root: Control) -> void:
	var top := _panel(root, Vector2(0, 0), Vector2(1, 0), Vector4(12, 10, -12, 74))
	top.add_theme_stylebox_override("panel", CapcomTheme.make_panel_box(
		CapcomTheme.BG_PANEL_SOLID, CapcomTheme.BORDER_SUBTLE, 9, 1, 10, 7
	))
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_child(bar)

	# 4 Segmented CAPCOM LED gauges
	for entry in [
		["power", "PWR"],
		["water", "H2O"],
		["oxygen", "O2"],
		["heat", "HEAT"],
	]:
		var gauge := LedGauge.new()
		gauge.configure(entry[0], entry[1])
		led_gauges[entry[0]] = gauge
		bar.add_child(gauge)

	# 30-Day Sun/Night Orbital Horizon Bar
	horizon_bar = HorizonBar.new()
	bar.add_child(horizon_bar)

	# Compact Economy / Supplies / Crew / Logistics readout box
	var vitals_panel := PanelContainer.new()
	vitals_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vitals_panel.add_theme_stylebox_override("panel", CapcomTheme.make_panel_box(
		CapcomTheme.BG_INSET, CapcomTheme.BORDER_SUBTLE, 6, 1, 9, 4
	))
	bar.add_child(vitals_panel)
	var vitals_box := VBoxContainer.new()
	vitals_box.add_theme_constant_override("separation", 2)
	vitals_panel.add_child(vitals_box)

	stats = _label("", 13)
	stats.add_theme_color_override("font_color", CapcomTheme.TEXT_PRIMARY)
	vitals_box.add_child(stats)

	logistics = _label("", 12)
	logistics.add_theme_color_override("font_color", Color(0.92, 0.80, 0.48))
	vitals_box.add_child(logistics)

	# Hidden compatibility label kept updated for any caller reading hud.utilities
	utilities = _label("", 12)
	utilities.visible = false
	vitals_box.add_child(utilities)

	# Compact Clock Cluster (Pause / 1x / 2x / 4x / Restart)
	var clock_box := HBoxContainer.new()
	clock_box.add_theme_constant_override("separation", 4)
	bar.add_child(clock_box)

	pause_button = _button("Pause", func(): pause_requested.emit())
	pause_button.tooltip_text = "Pause or resume simulation [Space]"
	CapcomTheme.style_button(pause_button, CapcomTheme.STATUS_WARN, 9, 5, 6)
	clock_box.add_child(pause_button)
	for speed in [1, 2, 4]:
		var button := _button("%dx" % speed, func(): speed_requested.emit(speed))
		button.toggle_mode = true
		button.tooltip_text = "Set simulation speed to %dx" % speed
		CapcomTheme.style_button(button, CapcomTheme.ACCENT_CYAN, 8, 5, 6)
		speed_buttons[speed] = button
		clock_box.add_child(button)

	var restart_btn := _button("Reset", func(): restart_requested.emit())
	restart_btn.tooltip_text = "Restart colony scenario"
	CapcomTheme.style_button(restart_btn, CapcomTheme.STATUS_CRIT, 8, 5, 6)
	clock_box.add_child(restart_btn)


func _build_save_bar(root: Control) -> void:
	var save_panel := _panel(root, Vector2(0, 0), Vector2(1, 0), Vector4(272, 82, -344, 114))
	save_panel.add_theme_stylebox_override("panel", CapcomTheme.make_panel_box(
		CapcomTheme.BG_PANEL, CapcomTheme.BORDER_SUBTLE, 8, 1, 8, 4
	))
	var save_row := HBoxContainer.new()
	save_row.add_theme_constant_override("separation", 6)
	save_panel.add_child(save_row)

	save_button = _button("Save", func(): save_requested.emit())
	save_button.tooltip_text = "Save authoritative colony state to the manual slot."
	save_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_button(save_button, CapcomTheme.ACCENT_CYAN, 7, 3, 5)
	save_row.add_child(save_button)

	load_button = _button("Load", func(): load_requested.emit(ColonySaveStore.SLOT_MANUAL))
	load_button.tooltip_text = "Load colony from the manual save slot."
	load_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_button(load_button, CapcomTheme.ACCENT_CYAN, 7, 3, 5)
	save_row.add_child(load_button)

	load_auto_button = _button("Load Auto", func(): load_requested.emit(ColonySaveStore.SLOT_AUTOSAVE))
	load_auto_button.tooltip_text = "Load colony from the autosave slot."
	load_auto_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_button(load_auto_button, CapcomTheme.ACCENT_CYAN, 7, 3, 5)
	save_row.add_child(load_auto_button)

	confirm_overwrite_button = _button("Confirm Overwrite", func(): confirm_overwrite_requested.emit())
	confirm_overwrite_button.visible = false
	confirm_overwrite_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_button(confirm_overwrite_button, CapcomTheme.STATUS_WARN, 7, 3, 5)
	save_row.add_child(confirm_overwrite_button)

	restore_backup_button = _button("Restore Backup", func(): restore_backup_requested.emit())
	restore_backup_button.visible = false
	restore_backup_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_button(restore_backup_button, CapcomTheme.STATUS_WARN, 7, 3, 5)
	save_row.add_child(restore_backup_button)

	save_status = _label("Saves: ready", 11)
	save_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_status.clip_text = true
	save_status.add_theme_color_override("font_color", Color(0.68, 0.84, 0.92))
	save_row.add_child(save_status)


func _build_left_column(root: Control) -> void:
	# Compact Founding Charter tracker (top-left)
	var charter := _panel(root, Vector2(0, 0), Vector2(0, 0), Vector4(12, 82, 260, 184))
	charter.add_theme_stylebox_override("panel", CapcomTheme.make_panel_box(
		CapcomTheme.BG_PANEL, CapcomTheme.BORDER_SUBTLE, 9, 1, 10, 6
	))
	var mission := VBoxContainer.new()
	mission.add_theme_constant_override("separation", 3)
	charter.add_child(mission)

	var charter_hdr := _label("FOUNDING CHARTER", 12)
	charter_hdr.add_theme_color_override("font_color", CapcomTheme.ACCENT_CYAN)
	mission.add_child(charter_hdr)

	science_bar = _progress_bar(Color(0.68, 0.52, 0.92), 30.0)
	exports_bar = _progress_bar(Color(0.94, 0.68, 0.28), 40.0)
	var bars_row := HBoxContainer.new()
	bars_row.add_theme_constant_override("separation", 6)
	bars_row.add_child(science_bar)
	bars_row.add_child(exports_bar)
	mission.add_child(bars_row)

	objective = _label("", 12)
	objective.add_theme_color_override("font_color", CapcomTheme.TEXT_PRIMARY)
	mission.add_child(objective)

	next_step_label = _label("", 11)
	next_step_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	next_step_label.add_theme_color_override("font_color", CapcomTheme.STATUS_WARN)
	mission.add_child(next_step_label)

	# Contextual Module/Tile Details Drawer (sits cleanly above OverheadMap at 1280x800)
	details_panel = _panel(root, Vector2(0, 0), Vector2(0, 1), Vector4(12, 192, 260, -318))
	details_panel.name = "DetailsPanel"
	details_panel.visible = false
	details_panel.add_theme_stylebox_override("panel", CapcomTheme.make_panel_box(
		CapcomTheme.BG_PANEL_SOLID, CapcomTheme.BORDER_BRIGHT, 9, 1, 10, 8
	))
	var details_box := VBoxContainer.new()
	details_box.add_theme_constant_override("separation", 5)
	details_panel.add_child(details_box)

	var details_header := HBoxContainer.new()
	details_header.add_theme_constant_override("separation", 4)
	details_box.add_child(details_header)

	details_title = _label("MODULE DETAILS", 13)
	details_title.add_theme_color_override("font_color", CapcomTheme.ACCENT_CYAN)
	details_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details_header.add_child(details_title)

	details_center_button = _button("Focus", func():
		if current_selected != Vector2i(999, 999):
			focus_cell_requested.emit(current_selected)
	)
	details_center_button.tooltip_text = "Center camera on selected tile"
	details_center_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_pill_button(details_center_button)
	details_header.add_child(details_center_button)

	close_details_button = _button("X", func(): selection_cleared.emit())
	close_details_button.tooltip_text = "Close details [Esc]"
	close_details_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_pill_button(close_details_button)
	details_header.add_child(close_details_button)

	details_box.add_child(HSeparator.new())

	var details_scroll := ScrollContainer.new()
	details_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	details_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details_box.add_child(details_scroll)

	inspector = _label("Click a module to inspect its properties, ports, power grid, and service corridor.", 12)
	inspector.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details_scroll.add_child(inspector)

	details_actions_box = VBoxContainer.new()
	details_actions_box.visible = false
	details_actions_box.add_theme_constant_override("separation", 4)
	details_box.add_child(details_actions_box)

	details_repair_button = _button("Repair Module", func():
		if current_selected != Vector2i(999, 999):
			repair_cell_requested.emit(current_selected)
	)
	details_repair_button.visible = false
	details_repair_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_button(details_repair_button, CapcomTheme.STATUS_OK, 8, 4, 5)
	details_actions_box.add_child(details_repair_button)

	details_scram_button = _button("EMERGENCY SCRAM", func():
		if current_selected != Vector2i(999, 999):
			scram_reactor_requested.emit(current_selected)
	)
	details_scram_button.visible = false
	details_scram_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_button(details_scram_button, CapcomTheme.STATUS_CRIT, 8, 4, 5)
	details_actions_box.add_child(details_scram_button)

	var maint_row := HBoxContainer.new()
	maint_row.add_theme_constant_override("separation", 4)
	details_actions_box.add_child(maint_row)

	details_service_button = _button("Service (15 cr)", func():
		if current_selected != Vector2i(999, 999):
			service_cell_requested.emit(current_selected)
	)
	details_service_button.visible = false
	details_service_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details_service_button.add_theme_font_size_override("font_size", 10)
	CapcomTheme.style_button(details_service_button, CapcomTheme.ACCENT_CYAN, 6, 3, 4)
	maint_row.add_child(details_service_button)

	details_reinforce_button = _button("Reinforce (25 cr)", func():
		if current_selected != Vector2i(999, 999):
			reinforce_cell_requested.emit(current_selected)
	)
	details_reinforce_button.visible = false
	details_reinforce_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details_reinforce_button.add_theme_font_size_override("font_size", 10)
	CapcomTheme.style_button(details_reinforce_button, CapcomTheme.STATUS_WARN, 6, 3, 4)
	maint_row.add_child(details_reinforce_button)

	details_isolate_button = _button("Isolate Module", func():
		if current_selected != Vector2i(999, 999) and last_simulation != null and last_simulation.buildings.has(current_selected):
			var cur_iso := bool(last_simulation.buildings[current_selected].get("isolated", false))
			isolate_cell_requested.emit(current_selected, not cur_iso)
	)
	details_isolate_button.visible = false
	details_isolate_button.add_theme_font_size_override("font_size", 10)
	CapcomTheme.style_button(details_isolate_button, CapcomTheme.STATUS_WARN, 6, 3, 4)
	details_actions_box.add_child(details_isolate_button)

	details_demolish_button = _button("Demolish Module (+25% refund)", func():
		if current_selected != Vector2i(999, 999):
			demolish_cell_requested.emit(current_selected)
	)
	details_demolish_button.visible = false
	details_demolish_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_button(details_demolish_button, CapcomTheme.STATUS_CRIT, 8, 4, 5)
	details_box.add_child(details_demolish_button)


func _build_comms_banner(root: Control) -> void:
	var right_column := VBoxContainer.new()
	right_column.name = "RightColumn"
	right_column.anchor_left = 1.0
	right_column.anchor_top = 0.0
	right_column.anchor_right = 1.0
	right_column.anchor_bottom = 0.0
	right_column.offset_left = -332
	right_column.offset_top = 82
	right_column.offset_right = -12
	right_column.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_column.add_theme_constant_override("separation", 6)
	root.add_child(right_column)

	comms_banner = CommsBanner.new()
	comms_banner.action_tool_requested.connect(func(kind: String): tool_selected.emit(kind))
	comms_banner.focus_cell_requested.connect(func(cell: Vector2i): focus_cell_requested.emit(cell))
	right_column.add_child(comms_banner)
	event_log = comms_banner.message_label

	hazard_panel = HazardPanel.new()
	hazard_panel.hazard_severity_requested.connect(func(sev: String): hazard_severity_requested.emit(sev))
	hazard_panel.destructive_hazards_toggled.connect(func(enabled: bool): destructive_hazards_requested.emit(enabled))
	hazard_panel.solar_shelter_toggled.connect(func(active: bool): solar_shelter_requested.emit(active))
	hazard_panel.focus_cell_requested.connect(func(cell: Vector2i): focus_cell_requested.emit(cell))
	right_column.add_child(hazard_panel)


func _build_overhead_map(root: Control) -> void:
	overhead_map = OverheadMap.new()
	overhead_map.anchor_left = 0.0
	overhead_map.anchor_top = 1.0
	overhead_map.anchor_right = 0.0
	overhead_map.anchor_bottom = 1.0
	overhead_map.offset_left = 12
	overhead_map.offset_bottom = -12
	overhead_map.grow_vertical = Control.GROW_DIRECTION_BEGIN
	overhead_map.world_pan_requested.connect(func(pos: Vector2): world_pan_requested.emit(pos))
	overhead_map.camera_command_requested.connect(func(cmd: String): camera_requested.emit(cmd))
	root.add_child(overhead_map)


func _build_deck(root: Control) -> void:
	build_deck = BuildDeck.new()
	build_deck.anchor_left = 1.0
	build_deck.anchor_top = 1.0
	build_deck.anchor_right = 1.0
	build_deck.anchor_bottom = 1.0
	build_deck.offset_right = -12
	build_deck.offset_bottom = -12
	build_deck.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	build_deck.grow_vertical = Control.GROW_DIRECTION_BEGIN
	build_deck.tool_selected.connect(func(kind: String): tool_selected.emit(kind))
	build_deck.tool_hovered.connect(_on_tool_hovered)
	build_deck.rotate_requested.connect(func(): rotate_requested.emit())
	root.add_child(build_deck)
	tool_buttons = build_deck.tool_buttons
	tool_label = build_deck.mode_label
	facing_label = build_deck.facing_label
	rotate_button = build_deck.rotate_button


func _build_cursor_hint(root: Control) -> void:
	cursor_hint = PanelContainer.new()
	cursor_hint.visible = false
	cursor_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cursor_hint.add_theme_stylebox_override("panel", CapcomTheme.make_panel_box(
		Color(0.18, 0.04, 0.05, 0.94), CapcomTheme.BORDER_CRIT, 6, 1, 8, 4
	))
	cursor_hint_label = _label("", 12)
	cursor_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cursor_hint_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.90))
	cursor_hint.add_child(cursor_hint_label)
	root.add_child(cursor_hint)


func _progress_bar(fill_color: Color, max_val: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = max_val
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 7)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bg := StyleBoxFlat.new()
	bg.bg_color = CapcomTheme.BG_INSET
	bg.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _panel(parent: Control, start: Vector2, end: Vector2, offsets: Vector4) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.anchor_left = start.x
	panel.anchor_top = start.y
	panel.anchor_right = end.x
	panel.anchor_bottom = end.y
	panel.offset_left = offsets.x
	panel.offset_top = offsets.y
	panel.offset_right = offsets.z
	panel.offset_bottom = offsets.w
	parent.add_child(panel)
	return panel


func _label(text: String, font_size: int = 13) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	return label


func _button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(callback)
	return button


func _on_tool_hovered(kind: String) -> void:
	hovered_tool = kind
	_refresh_gauge_deltas()


func _refresh_gauge_deltas() -> void:
	var preview_kind := hovered_tool if not hovered_tool.is_empty() else mode
	var is_night := last_simulation != null and last_simulation.is_night()
	for utility: String in led_gauges:
		var delta := 0.0
		if BuildingCatalog.has_kind(preview_kind):
			var data := BuildingCatalog.definition(preview_kind)
			var prod := float(data.get(utility, 0.0))
			if BuildingCatalog.canonical_kind(preview_kind) == "solar" and utility == "power" and is_night:
				prod = 0.0
			var use := float(data.get(utility + "_use", 0.0))
			delta = prod - use
		led_gauges[utility].set_preview_delta(delta)


func set_tool(kind: String) -> void:
	mode = kind
	build_deck.set_mode(kind)
	if kind.is_empty():
		hide_cursor_hint()
	_refresh_gauge_deltas()


func set_facing_mode(manual_facing: int) -> void:
	build_deck.set_facing_mode(manual_facing)


func toggle_overhead_map() -> void:
	overhead_map.toggle_collapsed()


func show_cursor_hint(screen_pos: Vector2, message: String) -> void:
	if message.is_empty():
		cursor_hint.visible = false
		return
	cursor_hint_label.text = message
	cursor_hint.visible = true
	cursor_hint.reset_size()
	var vp := get_viewport().get_visible_rect().size
	var x := clampf(screen_pos.x + 16.0, 12.0, maxf(12.0, vp.x - cursor_hint.size.x - 12.0))
	var y := clampf(screen_pos.y - 34.0, 80.0, maxf(80.0, vp.y - cursor_hint.size.y - 12.0))
	cursor_hint.position = Vector2(x, y)


func hide_cursor_hint() -> void:
	if cursor_hint != null:
		cursor_hint.visible = false


func show_notification(message: String, simulation: ColonySimulation, paused: bool) -> void:
	comms_banner.set_report(message, simulation, paused)


func update_camera_quad(quad_xz: PackedVector2Array) -> void:
	overhead_map.update_camera_quad(quad_xz)


func update_state(simulation: ColonySimulation, paused: bool, speed: int,
		selected: Vector2i) -> void:
	last_simulation = simulation
	current_selected = selected

	var net_credits := _net_daily_credits(simulation)
	var net_tag := "%+.0f/d" % net_credits
	stats.text = "Credits %.0f (%s)  |  Supplies %.0f %s  |  Crew %d/%d  |  Morale %.0f%%" % [
		simulation.credits, net_tag, simulation.supplies, ColonySimulation.SUPPLY_DELIVERY_UNIT,
		simulation.safe_crew, simulation.crew, simulation.morale
	]

	var parts: PackedStringArray = []
	for utility in ["power", "water", "oxygen", "heat"]:
		var total := simulation.totals(utility)
		led_gauges[utility].set_values(total.x, total.y)
		parts.append("%s %.0f/%.0f" % [utility.capitalize(), total.x, total.y])
	utilities.text = "Supply / demand: " + " | ".join(parts)
	_refresh_gauge_deltas()

	horizon_bar.update_cycle(simulation.day, simulation.cycle_day(), simulation.is_night())
	update_delivery_status(simulation, selected)

	science_bar.value = minf(simulation.science, 30.0)
	exports_bar.value = minf(simulation.exports, 40.0)
	objective.text = "Sci %.0f/30  |  Exp %.0f/40  |  Day %d/30" % [
		simulation.science, simulation.exports, simulation.day
	]
	next_step_label.text = _recommended_next_step(simulation)

	comms_banner.set_report(simulation.last_report, simulation, paused)
	hazard_panel.update_state(simulation)
	pause_button.text = "Resume" if paused else "Pause"
	for value: int in speed_buttons:
		speed_buttons[value].set_pressed_no_signal(value == speed)

	build_deck.update_state(simulation)
	overhead_map.update_map(simulation, selected, paused)
	inspect(simulation, selected)


func _net_daily_credits(simulation: ColonySimulation) -> float:
	var upkeep := 0.0
	var income := 0.0
	for b: Dictionary in simulation.buildings.values():
		var kind: String = b["kind"]
		upkeep += float(BuildingCatalog.definition(kind)["upkeep"])
		if bool(b["active"]) and bool(b.get("crew_access", false)) and kind == "mine":
			income += 24.0
	return income - upkeep


func _recommended_next_step(simulation: ColonySimulation) -> String:
	if simulation.charter_complete:
		return "CHARTER COMPLETE! Keep expanding."
	if simulation.hazards != null:
		var ongoing := simulation.hazards.ongoing_hazards()
		if not ongoing.is_empty():
			var kind := str(ongoing[0].get("kind", ""))
			return "HAZARD ACTIVE: %s — check Hazard Ops." % HazardPanel.hazard_title(kind)
	for b: Dictionary in simulation.buildings.values():
		if str(b.get("condition", ColonySimulation.CONDITION_OPERATIONAL)) == ColonySimulation.CONDITION_DAMAGED:
			return "FAULT: Select damaged module to start repairs."
	if simulation.safe_crew < simulation.crew:
		return "ALERT: Restore power/water/O2/heat to habitats."
	var has_reactor := false
	var has_lab := false
	var has_mine := false
	for b: Dictionary in simulation.buildings.values():
		match str(b["kind"]):
			"reactor":
				has_reactor = true
			"lab":
				has_lab = true
			"mine":
				has_mine = true
	var pos := (simulation.day - 1) % ColonySimulation.CYCLE_DAYS
	var days_to_night := maxi(0, ColonySimulation.DAYLIGHT_DAYS - pos)
	if not has_reactor and (simulation.is_night() or days_to_night <= 10):
		return "Next: Build a Fission Reactor before Day 25 night."
	if not has_lab and simulation.science < 30.0:
		return "Next: Add a Science Lab (+1 Sci/d) on a service corridor."
	if not has_mine and simulation.exports < 40.0:
		return "Next: Add a Regolith Refinery (+24 cr/d)."
	return "Nominal: Maintain Morale >= 65% through Day 30."


func update_delivery_status(simulation: ColonySimulation, selected: Vector2i) -> void:
	var summary := simulation.next_delivery_summary()
	var active_pads: int = summary["active_pads"]
	if active_pads > 0:
		logistics.text = "Supply pads: %d active  |  Next landing: %.1fd (%s)" % [
			active_pads,
			float(summary["next_time"]),
			ColonySimulation.phase_label(str(summary["next_phase"]))
		]
	else:
		logistics.text = "Supply pads: 0 active  (Build a Landing pad for +%.0f %s deliveries)" % [
			ColonySimulation.SUPPLY_DELIVERY_AMOUNT,
			ColonySimulation.SUPPLY_DELIVERY_UNIT,
		]
	horizon_bar.update_cycle(simulation.day, simulation.cycle_day(), simulation.is_night())
	overhead_map.update_map(simulation, selected, pause_button.text == "Resume")
	if simulation.buildings.has(selected) and simulation.buildings[selected]["kind"] == "landing_pad":
		inspect(simulation, selected)


func _status_text(building: Dictionary) -> String:
	var build_p := float(building.get("build_progress", 1.0))
	if build_p < 1.0:
		return "UNDER CONSTRUCTION (%.0f%%)" % (build_p * 100.0)
	var cond := str(building.get("condition", ColonySimulation.CONDITION_OPERATIONAL))
	if cond == ColonySimulation.CONDITION_DAMAGED:
		return "DAMAGED (FAULT)"
	if cond == ColonySimulation.CONDITION_REPAIRING:
		return "UNDER REPAIR (%.0f%%)" % (float(building.get("repair_progress", 0.0)) * 100.0)
	return "ONLINE" if building["active"] else "OFFLINE"


func _condition_label(building: Dictionary) -> String:
	var cond := str(building.get("condition", ColonySimulation.CONDITION_OPERATIONAL))
	if cond == ColonySimulation.CONDITION_DAMAGED:
		return "Damaged (fault)"
	if cond == ColonySimulation.CONDITION_REPAIRING:
		return "Repairing (%.0f%%)" % (float(building.get("repair_progress", 0.0)) * 100.0)
	var build_p := float(building.get("build_progress", 1.0))
	if build_p < 1.0:
		return "Constructing (%.0f%%)" % (build_p * 100.0)
	return "Operational"


func _module_outputs(building: Dictionary, data: Dictionary, simulation: ColonySimulation) -> String:
	var outputs: PackedStringArray = []
	for utility in ["power", "water", "oxygen", "heat"]:
		var amount := float(data.get(utility, 0.0))
		if amount > 0.0:
			if building["kind"] == "solar" and utility == "power" and simulation.is_night():
				outputs.append("0 %s (night)" % utility)
			else:
				outputs.append("+%.0f %s" % [amount, utility])
	match str(building["kind"]):
		"habitat":
			outputs.append("8 crew capacity")
		"lab":
			outputs.append("+1 science/day")
		"mine":
			outputs.append("+2 exports/day (+24 cr/d)")
		"landing_pad":
			outputs.append("+%.0f %s supplies / %.0f-%.0fd" % [
				ColonySimulation.SUPPLY_DELIVERY_AMOUNT,
				ColonySimulation.SUPPLY_DELIVERY_UNIT,
				ColonySimulation.SUPPLY_DELIVERY_INTERVAL_MIN,
				ColonySimulation.SUPPLY_DELIVERY_INTERVAL_MAX
			])
		"radiator":
			var cap := float(data.get("heat_rejection", 0.0))
			var rejected := float(building.get("heat_rejected", 0.0))
			var load_pct := float(building.get("heat_load", 0.0)) * 100.0
			outputs.append("-%.1f/%.0f heat rejected (%.0f%% load)" % [rejected, cap, load_pct])
		"support_hub":
			outputs.append("4-way service hub + HV power bus")
		"tunnel":
			outputs.append("Service corridor + power bus")
		"power_line":
			outputs.append("HV power transmission")
	for utility in ["power", "water", "oxygen", "heat"]:
		var cap := float(data.get(utility + "_storage", 0.0))
		if cap > 0.0:
			var rate := float(data.get(utility + "_discharge_rate", cap))
			outputs.append("%.0f %s reserve (%.0f/d)" % [cap, utility, rate])
	return "None" if outputs.is_empty() else ", ".join(outputs)


func _module_demands(data: Dictionary) -> String:
	var demands: PackedStringArray = []
	for utility in ["power", "water", "oxygen", "heat"]:
		var amount := float(data.get(utility + "_use", 0.0))
		if amount > 0.0:
			demands.append("%.0f %s" % [amount, utility])
	return "None" if demands.is_empty() else ", ".join(demands)


func _port_names(mask: int) -> String:
	var names: PackedStringArray = []
	if (mask & BuildingCatalog.BIT_N) != 0:
		names.append("N")
	if (mask & BuildingCatalog.BIT_E) != 0:
		names.append("E")
	if (mask & BuildingCatalog.BIT_S) != 0:
		names.append("S")
	if (mask & BuildingCatalog.BIT_W) != 0:
		names.append("W")
	return "none" if names.is_empty() else "/".join(names)


func _service_port_mask(kind: String, facing: int) -> int:
	var mask := 0
	for dir: Vector2i in BuildingCatalog.world_service_ports(kind, facing):
		mask |= BuildingCatalog.dir_bit(dir)
	return mask


func inspect(simulation: ColonySimulation, cell: Vector2i) -> void:
	current_selected = cell
	if not simulation.buildings.has(cell):
		_hide_details_hazard_actions()
		if simulation.power_lines.has(cell):
			details_panel.visible = true
			details_demolish_button.visible = true
			details_demolish_button.text = "Demolish Power Line (+25%)"
			details_title.text = "POWER LINE DETAILS"
			var pl: Dictionary = simulation.power_lines[cell]
			var pnet: Dictionary = simulation.power_networks[pl["power_network"]]
			var p_ok := bool(pnet["powered"])
			var lines: PackedStringArray = [
				"Power line #%d" % pl["id"],
				"Tile %d, %d  /  %s" % [cell.x, cell.y, "ENERGIZED" if pl["active"] else "UNPOWERED"],
				"Carries high-voltage power only (no crew or pressurized service corridor).",
				"Connected power sides: %s" % _port_names(int(pl.get("power_mask", 0))),
				"",
				"Properties:",
				"Cost: %d cr  |  Upkeep: 0 cr/d" % int(BuildingCatalog.definition("power_line")["cost"]),
				"Output: HV power transmission",
				"Demand: None",
				"",
				"HV Power grid: %.0f / %.0f" % [float(pnet["supply"]), float(pnet["demand"])],
				"Power status: " + ("nominal" if p_ok else "overloaded / unpowered"),
			]
			inspector.text = "\n".join(lines)
			return
		details_demolish_button.visible = false
		if not simulation.is_inside(cell):
			details_panel.visible = false
			details_title.text = "MODULE DETAILS"
			inspector.text = "Click a module to inspect its properties, ports, power grid, and service corridor.\nFrosted ground contains ice."
			return
		details_panel.visible = true
		details_title.text = "TILE DETAILS"
		var lines: PackedStringArray = ["Tile %d, %d" % [cell.x, cell.y]]
		if simulation.blocked.has(cell):
			lines.append("Immovable %s: cannot be built on." % simulation.blocked[cell])
		elif simulation.graded.has(cell):
			lines.append("Graded construction pad.")
		else:
			lines.append("Rough regolith: bulldoze or build to level it.")
		if simulation.has_ice(cell):
			lines.append("Ice deposit: suitable for an ice extractor.")
		inspector.text = "\n".join(lines)
		return
	details_panel.visible = true
	details_demolish_button.visible = true
	details_demolish_button.text = "Demolish Module (+25% refund)"
	details_title.text = "MODULE DETAILS"
	var building: Dictionary = simulation.buildings[cell]
	var data := BuildingCatalog.definition(building["kind"])
	var pnet: Dictionary = simulation.power_networks[building["power_network"]]
	var snet: Dictionary = simulation.service_networks[building["service_network"]]
	var facing := int(building.get("facing", 0))
	var avail_service := _service_port_mask(building["kind"], facing)
	var lines: PackedStringArray = [
		"%s #%d" % [data["name"], building["id"]],
		"Tile %d, %d  /  %s" % [cell.x, cell.y, _status_text(building)],
		str(data["description"]),
		"",
		"Properties:",
		"Cost: %d cr  |  Upkeep: %d cr/d" % [int(data["cost"]), int(data["upkeep"])],
		"Condition: %s" % _condition_label(building),
		"Output: %s" % _module_outputs(building, data, simulation),
		"Demand: %s" % _module_demands(data),
		"Facing: %s  |  Service ports: %s (mated: %s)" % [
			BuildingCatalog.facing_label(facing),
			_port_names(avail_service),
			_port_names(int(building.get("service_mask", 0))),
		],
	]
	if simulation.power_lines.has(cell):
		lines.append("Overhead HV power line crossing present (demolish removes line first).")
	if bool(building.get("isolated", false)):
		lines.append("Isolation: ISOLATED from power & service networks")
	if simulation.hazards != null:
		var hz := simulation.hazards
		var wear := hz.get_dust_wear(cell)
		if wear > 0.001:
			lines.append("Dust abrasion wear: %.0f%% (Service to clear)" % (wear * 100.0))
		if hz.is_cell_reinforced(cell):
			lines.append("Reinforced plating: %dd remaining" % int(hz.reinforced_cells.get(cell, 0)))
		if str(building["kind"]) == "reactor":
			var temp := hz.get_reactor_temp(cell)
			var stage := hz.get_reactor_stage(cell).to_upper()
			var crater_note := "  |  Crater containment (-60% spread)" if HazardSystem.is_crater_sited(cell, simulation.blocked) else ""
			lines.append("Reactor core: %.0fC (%s)%s" % [temp, stage, crater_note])
		for h: Dictionary in hz.active_hazards:
			if HazardPanel.parse_target_cell(h) == cell:
				var phase := str(h.get("phase", ""))
				var timing := "ACTIVE (%dd left)" % int(h.get("duration_remaining", 1)) if phase == HazardSystem.PHASE_ACTIVE else "T-%dd" % int(h.get("warning_remaining", 0))
				lines.append("Hazard [%s]: %s" % [timing, HazardPanel.hazard_title(str(h.get("kind", "")))])
				var cause := str(h.get("cause", ""))
				if not cause.is_empty():
					lines.append("  Cause: %s" % cause)
				var mitigation := str(h.get("mitigation", ""))
				if not mitigation.is_empty():
					lines.append("  Action: %s" % mitigation)
	_update_details_hazard_actions(simulation, cell, building)
	var storage_layer := str(building.get("storage_layer", ""))
	var storage_cap := float(building.get("storage_capacity", 0.0))
	if not storage_layer.is_empty() and storage_cap > 0.0:
		var stored_dict: Variant = building.get("stored", {})
		var cur_stored := float((stored_dict as Dictionary).get(storage_layer, 0.0)) if stored_dict is Dictionary else 0.0
		var fill_pct := clampf(float(building.get("storage_fill", 0.0)), 0.0, 1.0) * 100.0
		var flow := int(building.get("storage_flow", 0))
		var flow_label := (
			"OFFLINE" if not bool(building.get("active", false)) else
			"CHARGING" if flow > 0 else
			"DISCHARGING" if flow < 0 else
			"IDLE"
		)
		lines.append("Reserve: %.1f / %.0f %s (%.0f%%)  |  Flow: %s" % [
			cur_stored, storage_cap, storage_layer, fill_pct, flow_label
		])
	if building["kind"] == "landing_pad":
		var delivery := simulation.delivery_for_cell(cell)
		if not delivery.is_empty():
			var next_t := simulation.time_to_next_delivery(int(building["id"]))
			lines.append("Lander: %s  /  Next +%.0f %s in %.1fd" % [
				ColonySimulation.phase_label(str(delivery["phase"])),
				ColonySimulation.SUPPLY_DELIVERY_AMOUNT,
				ColonySimulation.SUPPLY_DELIVERY_UNIT,
				next_t
			])
			lines.append("Colony supplies: %.0f %s" % [
				simulation.supplies, ColonySimulation.SUPPLY_DELIVERY_UNIT
			])
	lines.append("")
	lines.append("Power grid (supply / demand):")
	lines.append("Power: %.0f/%.0f  (%s)" % [
		float(pnet["supply"]), float(pnet["demand"]),
		"nominal" if bool(pnet["powered"]) else "overloaded / unpowered"
	])
	lines.append("Service corridor (supply / demand):")
	lines.append("Water: %.0f/%.0f   |   Oxygen: %.0f/%.0f" % [
		snet["supply"]["water"], snet["demand"]["water"],
		snet["supply"]["oxygen"], snet["demand"]["oxygen"]
	])
	lines.append("Heat: %.0f/%.0f   |   Crew access: %s" % [
		snet["supply"]["heat"], snet["demand"]["heat"],
		"YES" if bool(building.get("crew_access", false)) else "NO"
	])
	var s_shortages: Array[String] = snet["shortages"]
	lines.append("Service shortage: " + ("none" if s_shortages.is_empty() else ", ".join(s_shortages)))
	inspector.text = "\n".join(lines)


func _hide_details_hazard_actions() -> void:
	if details_actions_box != null:
		details_actions_box.visible = false
	for btn: Button in [
		details_repair_button, details_service_button, details_reinforce_button,
		details_scram_button, details_isolate_button
	]:
		if btn != null:
			btn.visible = false


func _update_details_hazard_actions(simulation: ColonySimulation, cell: Vector2i, building: Dictionary) -> void:
	if details_actions_box == null:
		return
	details_actions_box.visible = true
	var cond := str(building.get("condition", ColonySimulation.CONDITION_OPERATIONAL))
	var is_operational := simulation.is_building_operational(building)
	var is_damaged := cond == ColonySimulation.CONDITION_DAMAGED
	var is_reactor := str(building.get("kind", "")) == "reactor"
	var is_isolated := bool(building.get("isolated", false))

	# Repair button (damaged modules)
	details_repair_button.visible = is_damaged
	if is_damaged:
		var est := simulation.repair_cost(cell)
		var err := simulation.repair_error(cell)
		details_repair_button.text = "Repair (%.0f cr, %dd)" % [float(est["credits"]), int(est["days"])]
		details_repair_button.disabled = not err.is_empty()
		details_repair_button.tooltip_text = "Start repairs on this module" if err.is_empty() else err

	# Preventive Maintenance & Reinforce buttons (operational modules)
	details_service_button.visible = is_operational
	if is_operational:
		var srv_err := simulation.service_error(cell)
		details_service_button.text = "Service (%.0f cr)" % HazardSystem.SERVICE_COST
		details_service_button.disabled = not srv_err.is_empty()
		details_service_button.tooltip_text = "Clear dust wear, cool reactor, and avert forecast equipment faults" if srv_err.is_empty() else srv_err

	details_reinforce_button.visible = is_operational
	if is_operational:
		var reinf_err := simulation.reinforce_error(cell)
		details_reinforce_button.text = "Reinforce (%.0f cr)" % HazardSystem.REINFORCE_COST
		details_reinforce_button.disabled = not reinf_err.is_empty()
		details_reinforce_button.tooltip_text = "Install 4-day meteoroid impact plating" if reinf_err.is_empty() else reinf_err

	# Reactor SCRAM button
	details_scram_button.visible = is_reactor
	if is_reactor:
		var temp := simulation.hazards.get_reactor_temp(cell) if simulation.hazards != null else 20.0
		var stage := simulation.hazards.get_reactor_stage(cell) if simulation.hazards != null else HazardSystem.THERMAL_NOMINAL
		details_scram_button.text = "EMERGENCY SCRAM (%.0fC)" % temp if stage == HazardSystem.THERMAL_CRITICAL else "SCRAM Reactor (%.0fC)" % temp
		details_scram_button.tooltip_text = "Isolate reactor and force emergency core cooling (-45C)"

	# Isolate / Reconnect toggle
	details_isolate_button.visible = true
	details_isolate_button.text = "Reconnect to Grid" if is_isolated else "Isolate Module"
	details_isolate_button.tooltip_text = (
		"Reconnect this module to power and service networks"
		if is_isolated else
		"Disconnect this module from power and service networks"
	)


func update_save_status(message: String, is_error: bool = false,
		can_confirm_overwrite: bool = false, can_restore_backup: bool = false,
		confirm_label: String = "Confirm Overwrite",
		backup_label: String = "Restore Backup") -> void:
	save_status.text = message
	save_status.tooltip_text = message
	save_status.add_theme_color_override(
		"font_color",
		Color(1.0, 0.64, 0.42) if is_error else Color(0.68, 0.84, 0.92)
	)
	confirm_overwrite_button.text = confirm_label
	confirm_overwrite_button.visible = can_confirm_overwrite
	restore_backup_button.text = backup_label
	restore_backup_button.visible = can_restore_backup

