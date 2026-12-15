class_name OverheadMap
extends PanelContainer

## Interactive 21x21 Overhead Tactical Map ("Orbital Radar") with lens filters,
## live camera viewport box, click/drag panning, and docked camera compass.

signal world_pan_requested(world_xz: Vector2)
signal camera_command_requested(command: String)
signal lens_changed(lens: String)

const LENSES: Array[Array] = [
	["all", "ALL"],
	["power", "PWR"],
	["life", "SVC"],
	["heat", "THM"],
	["prospect", "PROSP"],
	["radiation", "RAD"],
	["staffing", "STAFF"],
]

var radar_canvas: _RadarCanvas
var status_label: Label
var collapse_button: Button
var body_box: VBoxContainer
var lens_buttons: Dictionary = {}
var current_lens := "all"
var collapsed := false


func _ready() -> void:
	add_theme_stylebox_override("panel", CapcomTheme.make_panel_box(
		CapcomTheme.BG_PANEL, CapcomTheme.BORDER_SUBTLE, 9, 1, 8, 7
	))
	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 5)
	add_child(root_box)

	# Header bar
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	root_box.add_child(header)

	var title := Label.new()
	title.text = "ORBITAL RADAR"
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", CapcomTheme.ACCENT_CYAN)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	status_label = Label.new()
	status_label.text = "NOMINAL"
	status_label.add_theme_font_size_override("font_size", 11)
	status_label.add_theme_color_override("font_color", CapcomTheme.STATUS_OK)
	header.add_child(status_label)

	collapse_button = Button.new()
	collapse_button.text = "-"
	collapse_button.tooltip_text = "Toggle overhead map [M]"
	collapse_button.focus_mode = Control.FOCUS_NONE
	collapse_button.custom_minimum_size = Vector2(22, 20)
	collapse_button.add_theme_font_size_override("font_size", 12)
	CapcomTheme.style_pill_button(collapse_button)
	collapse_button.pressed.connect(toggle_collapsed)
	header.add_child(collapse_button)

	body_box = VBoxContainer.new()
	body_box.add_theme_constant_override("separation", 5)
	root_box.add_child(body_box)

	# One-tap diagnostic lens strip
	var lens_row := HBoxContainer.new()
	lens_row.add_theme_constant_override("separation", 3)
	body_box.add_child(lens_row)
	for entry in LENSES:
		var lens_id: String = entry[0]
		var btn := Button.new()
		btn.text = entry[1]
		btn.toggle_mode = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 11)
		CapcomTheme.style_pill_button(btn, _lens_accent(lens_id))
		btn.pressed.connect(func(): set_lens(lens_id))
		lens_buttons[lens_id] = btn
		lens_row.add_child(btn)
	lens_buttons["all"].set_pressed_no_signal(true)

	# 21x21 interactive radar canvas
	radar_canvas = _RadarCanvas.new()
	radar_canvas.custom_minimum_size = Vector2(198, 198)
	radar_canvas.world_pan_requested.connect(func(pos: Vector2): world_pan_requested.emit(pos))
	body_box.add_child(radar_canvas)

	# Docked compact camera compass (replaces old 8 top-bar buttons)
	var cam_row := HBoxContainer.new()
	cam_row.add_theme_constant_override("separation", 3)
	body_box.add_child(cam_row)
	for item in [
		["<Q", "Orbit -", "Orbit left [Q]"],
		["E>", "Orbit +", "Orbit right [E]"],
		["+", "Zoom +", "Zoom in [Wheel Up]"],
		["-", "Zoom -", "Zoom out [Wheel Down]"],
		["HOME", "Home", "Center camera on starter outpost"],
	]:
		var btn := Button.new()
		btn.text = item[0]
		btn.tooltip_text = item[2]
		btn.focus_mode = Control.FOCUS_NONE
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 11)
		CapcomTheme.style_pill_button(btn)
		var cmd: String = item[1]
		btn.pressed.connect(func(): camera_command_requested.emit(cmd))
		cam_row.add_child(btn)


func _lens_accent(lens_id: String) -> Color:
	match lens_id:
		"power":
			return CapcomTheme.UTIL_POWER
		"life":
			return CapcomTheme.UTIL_WATER
		"heat":
			return CapcomTheme.UTIL_HEAT
		"prospect":
			return Color(0.74, 0.56, 0.94)
		"radiation":
			return CapcomTheme.STATUS_WARN
		"staffing":
			return CapcomTheme.STATUS_OK
	return CapcomTheme.ACCENT_CYAN


func set_lens(lens_id: String) -> void:
	current_lens = lens_id
	for key: String in lens_buttons:
		lens_buttons[key].set_pressed_no_signal(key == lens_id)
	radar_canvas.lens = lens_id
	radar_canvas.queue_redraw()
	lens_changed.emit(lens_id)


func toggle_collapsed() -> void:
	collapsed = not collapsed
	body_box.visible = not collapsed
	collapse_button.text = "+" if collapsed else "-"


func update_map(simulation: ColonySimulation, selected: Vector2i, paused: bool) -> void:
	radar_canvas.simulation = simulation
	radar_canvas.selected_cell = selected
	radar_canvas.paused = paused
	var has_alert := false
	for cell: Vector2i in simulation.buildings:
		var b: Dictionary = simulation.buildings[cell]
		if str(b.get("condition", ColonySimulation.CONDITION_OPERATIONAL)) == ColonySimulation.CONDITION_DAMAGED:
			has_alert = true
			break
		if not bool(b["active"]) and b["kind"] != "solar":
			has_alert = true
	if has_alert:
		status_label.text = "ALERT!"
		status_label.add_theme_color_override("font_color", CapcomTheme.STATUS_CRIT)
	elif simulation.is_night():
		status_label.text = "NIGHT"
		status_label.add_theme_color_override("font_color", Color(0.62, 0.78, 1.0))
	else:
		status_label.text = "NOMINAL"
		status_label.add_theme_color_override("font_color", CapcomTheme.STATUS_OK)
	radar_canvas.queue_redraw()


func update_camera_quad(quad_xz: PackedVector2Array) -> void:
	radar_canvas.camera_quad = quad_xz
	radar_canvas.queue_redraw()


class _RadarCanvas extends Control:
	signal world_pan_requested(world_xz: Vector2)

	var simulation: ColonySimulation
	var selected_cell := Vector2i(999, 999)
	var camera_quad: PackedVector2Array = PackedVector2Array()
	var lens := "all"
	var paused := false
	var dragging := false
	var anim_time := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(delta: float) -> void:
		if paused:
			return
		anim_time = fmod(anim_time + delta * 3.0, TAU)
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
			if event.pressed:
				_emit_pan(event.position)
			accept_event()
		elif event is InputEventMouseMotion and dragging:
			_emit_pan(event.position)
			accept_event()

	func _emit_pan(local_pos: Vector2) -> void:
		var grid_span := float(ColonySimulation.MAP_RADIUS * 2 + 1)
		var pad := 6.0
		var inner := maxf(1.0, minf(size.x, size.y) - pad * 2.0)
		var nx := clampf((local_pos.x - pad) / inner, 0.0, 1.0)
		var ny := clampf((local_pos.y - pad) / inner, 0.0, 1.0)
		var cell_x := (nx - 0.5) * grid_span
		var cell_y := (ny - 0.5) * grid_span
		world_pan_requested.emit(Vector2(cell_x * LunarSite.CELL_SIZE, cell_y * LunarSite.CELL_SIZE))

	func _world_to_canvas(world_xz: Vector2) -> Vector2:
		var grid_span := float(ColonySimulation.MAP_RADIUS * 2 + 1)
		var world_span := grid_span * LunarSite.CELL_SIZE
		var pad := 6.0
		var inner := minf(size.x, size.y) - pad * 2.0
		var nx := clampf(world_xz.x / world_span + 0.5, 0.0, 1.0)
		var ny := clampf(world_xz.y / world_span + 0.5, 0.0, 1.0)
		return Vector2(pad + nx * inner, pad + ny * inner)

	func _cell_rect(cell: Vector2i) -> Rect2:
		var grid_n := ColonySimulation.MAP_RADIUS * 2 + 1
		var pad := 6.0
		var inner := minf(size.x, size.y) - pad * 2.0
		var step := inner / float(grid_n)
		var gx := float(cell.x + ColonySimulation.MAP_RADIUS)
		var gy := float(cell.y + ColonySimulation.MAP_RADIUS)
		return Rect2(pad + gx * step, pad + gy * step, step, step)

	func _draw() -> void:
		var bg := Color(0.014, 0.025, 0.044, 0.98)
		draw_rect(Rect2(Vector2.ZERO, size), bg, true)
		draw_rect(Rect2(Vector2.ZERO, size), CapcomTheme.BORDER_SUBTLE, false, 1.0)

		var pad := 6.0
		var inner := minf(size.x, size.y) - pad * 2.0
		var center := Vector2(pad + inner * 0.5, pad + inner * 0.5)
		# Subtle orbital radar rings & crosshairs
		draw_arc(center, inner * 0.24, 0.0, TAU, 36, Color(0.16, 0.34, 0.46, 0.24), 1.0)
		draw_arc(center, inner * 0.44, 0.0, TAU, 48, Color(0.16, 0.34, 0.46, 0.20), 1.0)
		draw_line(Vector2(pad, center.y), Vector2(pad + inner, center.y), Color(0.16, 0.34, 0.46, 0.16), 1.0)
		draw_line(Vector2(center.x, pad), Vector2(center.x, pad + inner), Color(0.16, 0.34, 0.46, 0.16), 1.0)

		if simulation == null:
			return

		var r := ColonySimulation.MAP_RADIUS
		var grid_n := float(r * 2 + 1)
		var world_span := grid_n * LunarSite.CELL_SIZE
		var px_per_unit := inner / world_span

		# Surveyed resource heatmaps, fog-of-war, ice strip, radiation & graded pads
		var flare_active := false
		if simulation.hazards != null:
			for h: Dictionary in simulation.hazards.ongoing_hazards():
				if str(h.get("kind", "")) == HazardSystem.HAZARD_SOLAR_FLARE:
					flare_active = true
					break
		for x in range(-r, r + 1):
			for y in range(-r, r + 1):
				var cell := Vector2i(x, y)
				var cr := _cell_rect(cell)
				if lens == "prospect":
					if not simulation.is_surveyed(cell):
						draw_rect(cr, Color(0.02, 0.03, 0.05, 0.62), true)
					else:
						var geo: Dictionary = simulation.subsurface.get(cell, {})
						if bool(geo.get("ice", false)):
							draw_rect(cr, Color(0.20, 0.78, 0.96, 0.42), true)
						elif bool(geo.get("has_helium3", false)):
							draw_rect(cr, Color(0.72, 0.42, 0.96, 0.44), true)
						elif float(geo.get("ilmenite_pct", 0.0)) >= 9.0:
							draw_rect(cr, Color(0.92, 0.66, 0.26, 0.34), true)
						else:
							draw_rect(cr, Color(0.22, 0.30, 0.38, 0.16), true)
				elif lens == "radiation":
					var sheltered_tile := simulation.hazards != null and simulation.hazards.is_crater_sited(cell, simulation.blocked)
					if sheltered_tile:
						draw_rect(cr, Color(0.22, 0.72, 0.52, 0.28), true)
					elif flare_active:
						draw_rect(cr, Color(0.95, 0.38, 0.18, 0.22), true)
				else:
					if simulation.has_surveyed_ice(cell):
						var ice_alpha := 0.36 if lens == "life" else 0.19
						draw_rect(cr, Color(0.22, 0.72, 0.92, ice_alpha), true)
					elif simulation.graded.has(cell):
						draw_rect(cr, Color(0.26, 0.32, 0.40, 0.28), true)

		# Landmark craters & boulders
		for crater in SiteSurvey.LANDMARK_CRATERS:
			var cp := _world_to_canvas(Vector2(crater.x, crater.y))
			var cr_px := crater.z * px_per_unit
			draw_circle(cp, cr_px, Color(0.05, 0.07, 0.10, 0.72))
			draw_arc(cp, cr_px, 0.0, TAU, 24, Color(0.32, 0.38, 0.46, 0.65), 1.2)
		for boulder in SiteSurvey.BOULDERS:
			var bp := _world_to_canvas(Vector2(boulder.x, boulder.y))
			draw_circle(bp, maxf(2.0, boulder.z * px_per_unit), Color(0.42, 0.46, 0.52, 0.78))

		# Science Lab prospecting coverage circles (in all and prospect lenses)
		if lens == "prospect" or lens == "all":
			var ring_alpha := 0.68 if lens == "prospect" else 0.26
			for cell: Vector2i in simulation.buildings:
				var rad_cells := simulation.effective_lab_prospect_radius(cell)
				if rad_cells > 0:
					var lpos := _cell_rect(cell).get_center()
					var r_px := float(rad_cells) * LunarSite.CELL_SIZE * px_per_unit
					draw_arc(lpos, r_px, 0.0, TAU, 36, Color(0.68, 0.52, 0.96, ring_alpha), 1.3)

		# Planted Survey Flags (in all and prospect lenses)
		if lens == "prospect" or lens == "all":
			for fid: Variant in simulation.flags:
				var f: Dictionary = simulation.flags[fid]
				if bool(f.get("stowed", false)):
					continue
				var fcell: Vector2i = f["cell"]
				var fcenter := _cell_rect(fcell).get_center()
				var style := SiteSurvey.flag_style(str(f.get("kind", SiteSurvey.FLAG_NOTE)))
				var fcol: Color = style["color"]
				var d := 3.4 if lens == "prospect" else 2.5
				var diamond := PackedVector2Array([
					fcenter + Vector2(0, -d),
					fcenter + Vector2(d, 0),
					fcenter + Vector2(0, d),
					fcenter + Vector2(-d, 0),
				])
				draw_colored_polygon(diamond, fcol)

		# Network connection links: HV power lines (amber) & service corridors (cyan)
		var power_cells: Dictionary = {}
		for cell: Vector2i in simulation.buildings:
			power_cells[cell] = true
		for cell: Vector2i in simulation.power_lines:
			power_cells[cell] = true
		for cell: Vector2i in power_cells:
			var a_pos := _cell_rect(cell).get_center()
			for dir in [Vector2i.RIGHT, Vector2i.DOWN]:
				var nb: Vector2i = cell + dir
				if not power_cells.has(nb):
					continue
				var b_pos := _cell_rect(nb).get_center()
				var svc_linked: bool = simulation.buildings.has(cell) and simulation.buildings.has(nb) \
					and simulation.service_connected(cell, nb)
				var pwr_linked: bool = simulation.power_connected(cell, nb)
				if svc_linked:
					var a_b: Dictionary = simulation.buildings[cell]
					var b_b: Dictionary = simulation.buildings[nb]
					var link_ok := bool(a_b["active"]) and bool(b_b["active"])
					var line_col := Color(0.30, 0.84, 0.95, 0.72) if link_ok else Color(0.96, 0.52, 0.24, 0.70)
					draw_line(a_pos, b_pos, line_col, 2.0)
				elif pwr_linked:
					var pwr_col := CapcomTheme.UTIL_POWER * Color(1, 1, 1, 0.80)
					draw_line(a_pos, b_pos, pwr_col, 1.4)

		# Standalone HV power line pylon blips
		for cell: Vector2i in simulation.power_lines:
			if simulation.buildings.has(cell):
				continue
			var cr := _cell_rect(cell)
			var pl: Dictionary = simulation.power_lines[cell]
			var pl_col := CapcomTheme.UTIL_POWER if bool(pl.get("active", false)) else CapcomTheme.UTIL_POWER.darkened(0.45)
			draw_circle(cr.get_center(), maxf(1.8, cr.size.x * 0.22), pl_col)

		# Building pips + lander blips + damage beacons
		var pulse := 0.5 + 0.5 * sin(anim_time)
		for cell: Vector2i in simulation.buildings:
			var b: Dictionary = simulation.buildings[cell]
			var kind: String = b["kind"]
			var cr := _cell_rect(cell)
			var pip := cr.grow(-1.0)
			var col := _pip_color(cell, kind, b)
			draw_rect(pip, col, true)

			var cond := str(b.get("condition", ColonySimulation.CONDITION_OPERATIONAL))
			if cond == ColonySimulation.CONDITION_DAMAGED:
				var ring_r := cr.size.x * (0.7 + pulse * 0.45)
				draw_arc(cr.get_center(), ring_r, 0.0, TAU, 16, CapcomTheme.STATUS_CRIT, 1.8)
				draw_line(pip.position, pip.end, Color.WHITE, 1.4)
				draw_line(Vector2(pip.end.x, pip.position.y), Vector2(pip.position.x, pip.end.y), Color.WHITE, 1.4)
			elif not bool(b["active"]) and kind != "solar":
				draw_rect(cr, CapcomTheme.STATUS_WARN * Color(1, 1, 1, 0.45 + pulse * 0.55), false, 1.4)

			if kind == "landing_pad":
				var delivery := simulation.delivery_for_cell(cell)
				var phase := str(delivery.get("phase", "waiting"))
				if phase in ["approaching", "descending", "delivering"]:
					var ring_r := cr.size.x * (0.65 + pulse * 0.6)
					draw_arc(cr.get_center(), ring_r, 0.0, TAU, 20, CapcomTheme.UTIL_POWER, 1.6)

		# Selected cell highlight
		if simulation.is_inside(selected_cell):
			var sr := _cell_rect(selected_cell).grow(1.5)
			draw_rect(sr, CapcomTheme.ACCENT_CYAN, false, 1.6)

		# Live camera viewport box
		if camera_quad.size() == 4:
			var pts := PackedVector2Array()
			for world_pt in camera_quad:
				pts.append(_world_to_canvas(world_pt))
			pts.append(pts[0])
			draw_polyline(pts, Color(0.95, 0.98, 1.0, 0.85), 1.4, true)

	func _pip_color(cell: Vector2i, kind: String, building: Dictionary) -> Color:
		var cond := str(building.get("condition", ColonySimulation.CONDITION_OPERATIONAL))
		if cond == ColonySimulation.CONDITION_DAMAGED:
			return CapcomTheme.STATUS_CRIT
		var data := BuildingCatalog.definition(kind)
		if lens == "all":
			var base: Color = data["color"]
			return base if bool(building["active"]) else base.darkened(0.45)
		match lens:
			"power":
				if float(data.get("power", 0.0)) > 0.0:
					return CapcomTheme.UTIL_POWER if bool(building["active"]) else CapcomTheme.TEXT_DIM
				if float(data.get("power_use", 0.0)) > 0.0:
					return CapcomTheme.STATUS_OK if bool(building["active"]) else CapcomTheme.STATUS_CRIT
			"life":
				if float(data.get("water", 0.0)) > 0.0 or float(data.get("oxygen", 0.0)) > 0.0:
					return CapcomTheme.UTIL_WATER if kind == "ice" else CapcomTheme.UTIL_OXYGEN
				if kind == "habitat":
					return CapcomTheme.STATUS_OK if bool(building["active"]) else CapcomTheme.STATUS_CRIT
			"heat":
				if kind == "reactor" and simulation != null and simulation.hazards != null:
					var temp := simulation.hazards.get_reactor_temp(cell)
					return CapcomTheme.UTIL_HEAT if temp < 60.0 else CapcomTheme.STATUS_CRIT
				if float(data.get("heat", 0.0)) > 0.0 or float(data.get("heat_rejection", 0.0)) > 0.0:
					return CapcomTheme.UTIL_HEAT
				if float(data.get("heat_use", 0.0)) > 0.0:
					return CapcomTheme.STATUS_OK if bool(building["active"]) else Color(0.35, 0.62, 1.0)
			"prospect":
				if kind == "lab":
					return Color(0.74, 0.56, 0.96) if bool(building["active"]) else CapcomTheme.TEXT_DIM
				if kind == "ice" or kind == "mine":
					return data["color"]
			"radiation":
				if kind == "habitat":
					var sheltered := simulation != null and simulation.hazards != null and simulation.hazards.solar_shelter_active
					return CapcomTheme.STATUS_OK if (bool(building["active"]) or sheltered) else CapcomTheme.STATUS_CRIT
				if kind == "reactor":
					return CapcomTheme.STATUS_WARN
			"staffing":
				if kind == "habitat":
					return CapcomTheme.STATUS_OK if bool(building["active"]) else CapcomTheme.STATUS_CRIT
				if bool(data.get("requires_crew_access", false)):
					return CapcomTheme.ACCENT_CYAN if bool(building.get("crew_access", false)) else CapcomTheme.STATUS_CRIT
		return Color(0.28, 0.34, 0.42, 0.65)
