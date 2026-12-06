class_name CommsBanner
extends PanelContainer

## Escalating CAPCOM Flight Director Comms banner with severity framing,
## 1-click Focus/Build action buttons, and collapsible message history.

signal action_tool_requested(kind: String)
signal focus_cell_requested(cell: Vector2i)

const MAX_HISTORY := 6

var speaker_label: Label
var severity_badge: Label
var message_label: Label
var action_button: Button
var history_toggle: Button
var history_box: VBoxContainer
var signal_bars: _SignalBars

var severity := "nominal"
var action_kind := ""
var action_cell := Vector2i(999, 999)
var history_lines: Array[String] = []
var history_open := false
var pulse_time := 0.0
var paused := false


func _ready() -> void:
	custom_minimum_size = Vector2(290, 0)
	add_theme_stylebox_override("panel", _panel_style("nominal", 0.0))
	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 6)
	add_child(root_box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	root_box.add_child(header)

	signal_bars = _SignalBars.new()
	signal_bars.custom_minimum_size = Vector2(18, 14)
	header.add_child(signal_bars)

	speaker_label = Label.new()
	speaker_label.text = "CAPCOM // FLIGHT"
	speaker_label.add_theme_font_size_override("font_size", 12)
	speaker_label.add_theme_color_override("font_color", CapcomTheme.ACCENT_CYAN)
	speaker_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(speaker_label)

	severity_badge = Label.new()
	severity_badge.text = "NOMINAL"
	severity_badge.add_theme_font_size_override("font_size", 11)
	severity_badge.add_theme_color_override("font_color", CapcomTheme.STATUS_OK)
	header.add_child(severity_badge)

	history_toggle = Button.new()
	history_toggle.text = "LOG"
	history_toggle.tooltip_text = "Show recent comms log"
	history_toggle.focus_mode = Control.FOCUS_NONE
	history_toggle.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_pill_button(history_toggle)
	history_toggle.pressed.connect(_toggle_history)
	header.add_child(history_toggle)

	message_label = Label.new()
	message_label.text = ""
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.add_theme_font_size_override("font_size", 13)
	message_label.add_theme_color_override("font_color", CapcomTheme.TEXT_PRIMARY)
	root_box.add_child(message_label)

	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 6)
	root_box.add_child(action_row)

	action_button = Button.new()
	action_button.visible = false
	action_button.focus_mode = Control.FOCUS_NONE
	action_button.add_theme_font_size_override("font_size", 12)
	CapcomTheme.style_button(action_button, CapcomTheme.STATUS_WARN, 10, 4, 5)
	action_button.pressed.connect(_on_action_pressed)
	action_row.add_child(action_button)

	history_box = VBoxContainer.new()
	history_box.visible = false
	history_box.add_theme_constant_override("separation", 3)
	root_box.add_child(history_box)


func _process(delta: float) -> void:
	signal_bars.paused = paused
	if severity == "critical" and not paused:
		pulse_time = fmod(pulse_time + delta * 4.5, TAU)
		add_theme_stylebox_override("panel", _panel_style("critical", 0.5 + 0.5 * sin(pulse_time)))
	elif severity != "critical" and pulse_time != 0.0:
		pulse_time = 0.0


func _panel_style(level: String, pulse: float) -> StyleBoxFlat:
	match level:
		"critical":
			var border := CapcomTheme.BORDER_CRIT.lerp(Color.WHITE, pulse * 0.35)
			return CapcomTheme.make_panel_box(Color(0.20, 0.04, 0.05, 0.94), border, 9, 2, 10, 8)
		"caution":
			return CapcomTheme.make_panel_box(Color(0.16, 0.11, 0.03, 0.92), CapcomTheme.BORDER_WARN, 9, 2, 10, 8)
		"good":
			return CapcomTheme.make_panel_box(Color(0.04, 0.13, 0.10, 0.92), CapcomTheme.STATUS_OK, 9, 1, 10, 8)
	return CapcomTheme.make_panel_box(CapcomTheme.BG_PANEL, CapcomTheme.BORDER_SUBTLE, 9, 1, 10, 8)


func set_report(message: String, simulation: ColonySimulation = null, is_paused: bool = false) -> void:
	paused = is_paused
	message_label.text = message
	if not message.is_empty() and (history_lines.is_empty() or history_lines[0] != message):
		history_lines.push_front(message)
		if history_lines.size() > MAX_HISTORY:
			history_lines.resize(MAX_HISTORY)
		_rebuild_history()
	_evaluate_context(message, simulation)


func _evaluate_context(message: String, simulation: ColonySimulation) -> void:
	var lower := message.to_lower()
	severity = "nominal"
	action_kind = ""
	action_cell = Vector2i(999, 999)
	action_button.visible = false

	var damaged_cell := _find_damaged_cell(simulation)
	var offline_hab := _find_offline_habitat(simulation)
	var active_hazard := _first_hazard(simulation, true)
	var forecast_hazard := _first_hazard(simulation, false)

	if damaged_cell != Vector2i(999, 999) or not active_hazard.is_empty() or "life-support alert" in lower or "fault" in lower or "meltdown" in lower or "runaway" in lower:
		severity = "critical"
		severity_badge.text = "ALERT!"
		severity_badge.add_theme_color_override("font_color", CapcomTheme.STATUS_CRIT)
		speaker_label.text = "CAPCOM // EMERGENCY"
		speaker_label.add_theme_color_override("font_color", CapcomTheme.STATUS_CRIT)
		var hazard_target := HazardPanel.parse_target_cell(active_hazard) if not active_hazard.is_empty() else HazardSystem.NO_TARGET_CELL
		var target := (
			hazard_target if hazard_target != HazardSystem.NO_TARGET_CELL else
			damaged_cell if damaged_cell != Vector2i(999, 999) else
			offline_hab
		)
		if target != Vector2i(999, 999):
			action_cell = target
			action_button.text = "FOCUS HAZARD" if hazard_target != HazardSystem.NO_TARGET_CELL else "FOCUS PROBLEM"
			CapcomTheme.style_button(action_button, CapcomTheme.STATUS_CRIT, 10, 4, 5)
			action_button.visible = true
	elif not forecast_hazard.is_empty() or "lunar night" in lower or "deficit" in lower or "insufficient" in lower or _night_warning(simulation):
		severity = "caution"
		severity_badge.text = "FORECAST" if not forecast_hazard.is_empty() else "CAUTION"
		severity_badge.add_theme_color_override("font_color", CapcomTheme.STATUS_WARN)
		speaker_label.text = "CAPCOM // HAZARD" if not forecast_hazard.is_empty() else "CAPCOM // ADVISORY"
		speaker_label.add_theme_color_override("font_color", CapcomTheme.STATUS_WARN)
		var forecast_target := HazardPanel.parse_target_cell(forecast_hazard) if not forecast_hazard.is_empty() else HazardSystem.NO_TARGET_CELL
		if forecast_target != HazardSystem.NO_TARGET_CELL:
			action_cell = forecast_target
			action_button.text = "FOCUS TARGET"
			CapcomTheme.style_button(action_button, CapcomTheme.STATUS_WARN, 10, 4, 5)
			action_button.visible = true
		elif "deficit" in lower:
			action_kind = "mine"
			action_button.text = "BUILD REFINERY"
			CapcomTheme.style_button(action_button, CapcomTheme.STATUS_WARN, 10, 4, 5)
			action_button.visible = true
		elif simulation != null and not _has_kind(simulation, "reactor"):
			action_kind = "reactor"
			action_button.text = "BUILD REACTOR"
			CapcomTheme.style_button(action_button, CapcomTheme.STATUS_WARN, 10, 4, 5)
			action_button.visible = true
	elif "delivered" in lower or "charter complete" in lower or "awarded" in lower:
		severity = "good"
		severity_badge.text = "CONFIRMED"
		severity_badge.add_theme_color_override("font_color", CapcomTheme.STATUS_OK)
		speaker_label.text = "CAPCOM // LOGISTICS" if "delivered" in lower else "CAPCOM // FLIGHT"
		speaker_label.add_theme_color_override("font_color", CapcomTheme.STATUS_OK)
		if "delivered" in lower and simulation != null:
			var pad := _find_kind(simulation, "landing_pad")
			if pad != Vector2i(999, 999):
				action_cell = pad
				action_button.text = "VIEW PAD"
				CapcomTheme.style_button(action_button, CapcomTheme.STATUS_OK, 10, 4, 5)
				action_button.visible = true
	else:
		severity = "nominal"
		severity_badge.text = "NOMINAL"
		severity_badge.add_theme_color_override("font_color", CapcomTheme.STATUS_OK)
		speaker_label.text = "CAPCOM // FLIGHT"
		speaker_label.add_theme_color_override("font_color", CapcomTheme.ACCENT_CYAN)

	signal_bars.color = CapcomTheme.STATUS_CRIT if severity == "critical" else (
		CapcomTheme.STATUS_WARN if severity == "caution" else CapcomTheme.ACCENT_CYAN
	)
	add_theme_stylebox_override("panel", _panel_style(severity, 0.0))


func _night_warning(simulation: ColonySimulation) -> bool:
	if simulation == null or simulation.is_night():
		return false
	var pos := (simulation.day - 1) % ColonySimulation.CYCLE_DAYS
	var to_night := ColonySimulation.DAYLIGHT_DAYS - pos
	return to_night <= 5 and not _has_kind(simulation, "reactor")


func _has_kind(simulation: ColonySimulation, kind: String) -> bool:
	return _find_kind(simulation, kind) != Vector2i(999, 999)


func _find_kind(simulation: ColonySimulation, kind: String) -> Vector2i:
	if simulation == null:
		return Vector2i(999, 999)
	for cell: Vector2i in simulation.buildings:
		if simulation.buildings[cell]["kind"] == kind:
			return cell
	return Vector2i(999, 999)


func _find_damaged_cell(simulation: ColonySimulation) -> Vector2i:
	if simulation == null:
		return Vector2i(999, 999)
	for cell: Vector2i in simulation.buildings:
		if str(simulation.buildings[cell].get("condition", ColonySimulation.CONDITION_OPERATIONAL)) == ColonySimulation.CONDITION_DAMAGED:
			return cell
	return Vector2i(999, 999)


func _find_offline_habitat(simulation: ColonySimulation) -> Vector2i:
	if simulation == null:
		return Vector2i(999, 999)
	for cell: Vector2i in simulation.buildings:
		var b: Dictionary = simulation.buildings[cell]
		if b["kind"] == "habitat" and not bool(b["active"]):
			return cell
	return Vector2i(999, 999)


func _first_hazard(simulation: ColonySimulation, ongoing: bool) -> Dictionary:
	if simulation == null or simulation.hazards == null:
		return {}
	var items := simulation.hazards.ongoing_hazards() if ongoing else simulation.hazards.forecasts()
	return {} if items.is_empty() else items[0]


func _on_action_pressed() -> void:
	if not action_kind.is_empty():
		action_tool_requested.emit(action_kind)
	elif action_cell != Vector2i(999, 999):
		focus_cell_requested.emit(action_cell)


func _toggle_history() -> void:
	history_open = not history_open
	history_box.visible = history_open
	history_toggle.text = "HIDE" if history_open else "LOG"


func _rebuild_history() -> void:
	for child in history_box.get_children():
		child.queue_free()
	var sep := HSeparator.new()
	history_box.add_child(sep)
	for line in history_lines:
		var lbl := Label.new()
		lbl.text = "- " + line
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_color", CapcomTheme.TEXT_MUTED)
		history_box.add_child(lbl)


class _SignalBars extends Control:
	var color := CapcomTheme.ACCENT_CYAN
	var paused := false
	var phase := 0.0

	func _process(delta: float) -> void:
		if paused:
			return
		phase = fmod(phase + delta * 5.0, TAU)
		queue_redraw()

	func _draw() -> void:
		for i in range(4):
			var h := 4.0 + (size.y - 5.0) * (0.35 + 0.65 * absf(sin(phase + float(i) * 1.1)))
			var x := float(i) * 4.5
			draw_rect(Rect2(x, size.y - h, 3.0, h), color, true)
