class_name HazardPanel
extends PanelContainer

## Compact CAPCOM Hazard Operations & Forecast panel.
## Displays active hazards, warning countdowns, cause chains, mitigation guidance,
## Solar Shelter posture, and sandbox hazard severity / destructive-mode toggles.

signal hazard_severity_requested(severity: String)
signal destructive_hazards_toggled(enabled: bool)
signal solar_shelter_toggled(active: bool)
signal focus_cell_requested(cell: Vector2i)

const SEVERITY_LABELS := {
	HazardSystem.SEVERITY_OFF: "OFF",
	HazardSystem.SEVERITY_LOW: "LOW",
	HazardSystem.SEVERITY_STANDARD: "STD",
	HazardSystem.SEVERITY_HIGH: "HIGH",
}

const HAZARD_TITLES := {
	HazardSystem.HAZARD_SOLAR_FLARE: "Solar Flare",
	HazardSystem.HAZARD_METEOROID_IMPACT: "Meteoroid Impact",
	HazardSystem.HAZARD_DUST_ABRASION: "Dust Abrasion",
	HazardSystem.HAZARD_EQUIPMENT_FAILURE: "Equipment Fault",
	HazardSystem.HAZARD_THERMAL_RUNAWAY: "Reactor Thermal Runaway",
}

var title_label: Label
var status_badge: Label
var collapse_button: Button
var body_box: VBoxContainer
var severity_buttons: Dictionary = {}
var destructive_button: Button
var shelter_button: Button
var summary_label: Label
var hazard_list_box: VBoxContainer
var history_label: Label

var collapsed := false
var _last_list_signature := ""


func _ready() -> void:
	custom_minimum_size = Vector2(320, 0)
	add_theme_stylebox_override("panel", CapcomTheme.make_panel_box(
		CapcomTheme.BG_PANEL, CapcomTheme.BORDER_SUBTLE, 9, 1, 10, 8
	))

	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 6)
	add_child(root_box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	root_box.add_child(header)

	title_label = Label.new()
	title_label.text = "HAZARD OPS"
	title_label.add_theme_font_size_override("font_size", 12)
	title_label.add_theme_color_override("font_color", CapcomTheme.ACCENT_CYAN)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_label)

	status_badge = Label.new()
	status_badge.text = "OFF"
	status_badge.add_theme_font_size_override("font_size", 11)
	status_badge.add_theme_color_override("font_color", CapcomTheme.TEXT_MUTED)
	header.add_child(status_badge)

	collapse_button = Button.new()
	collapse_button.text = "HIDE"
	collapse_button.tooltip_text = "Collapse or expand Hazard Operations panel"
	collapse_button.focus_mode = Control.FOCUS_NONE
	collapse_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_pill_button(collapse_button)
	collapse_button.pressed.connect(toggle_collapsed)
	header.add_child(collapse_button)

	body_box = VBoxContainer.new()
	body_box.add_theme_constant_override("separation", 6)
	root_box.add_child(body_box)

	# Sandbox / Scenario hazard severity selector row
	var sev_row := HBoxContainer.new()
	sev_row.add_theme_constant_override("separation", 4)
	body_box.add_child(sev_row)

	var sev_lbl := Label.new()
	sev_lbl.text = "Mode:"
	sev_lbl.add_theme_font_size_override("font_size", 11)
	sev_lbl.add_theme_color_override("font_color", CapcomTheme.TEXT_MUTED)
	sev_row.add_child(sev_lbl)

	for sev: String in HazardSystem.VALID_SEVERITIES:
		var btn := Button.new()
		btn.text = str(SEVERITY_LABELS.get(sev, sev.to_upper()))
		btn.toggle_mode = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 10)
		btn.tooltip_text = "Set hazard severity to %s" % sev
		var accent := CapcomTheme.STATUS_CRIT if sev == HazardSystem.SEVERITY_HIGH else (
			CapcomTheme.STATUS_WARN if sev == HazardSystem.SEVERITY_STANDARD else CapcomTheme.ACCENT_CYAN
		)
		CapcomTheme.style_button(btn, accent, 7, 3, 4)
		btn.pressed.connect(func(): hazard_severity_requested.emit(sev))
		severity_buttons[sev] = btn
		sev_row.add_child(btn)

	destructive_button = Button.new()
	destructive_button.text = "SAFE"
	destructive_button.toggle_mode = true
	destructive_button.focus_mode = Control.FOCUS_NONE
	destructive_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	destructive_button.add_theme_font_size_override("font_size", 10)
	destructive_button.tooltip_text = "Toggle destructive hazard damage (sandbox gate)"
	CapcomTheme.style_button(destructive_button, CapcomTheme.STATUS_CRIT, 6, 3, 4)
	destructive_button.pressed.connect(func():
		destructive_hazards_toggled.emit(destructive_button.button_pressed)
	)
	sev_row.add_child(destructive_button)

	# Colony-wide Solar Shelter posture button
	shelter_button = Button.new()
	shelter_button.text = "Solar Shelter: STANDBY"
	shelter_button.toggle_mode = true
	shelter_button.focus_mode = Control.FOCUS_NONE
	shelter_button.add_theme_font_size_override("font_size", 11)
	shelter_button.tooltip_text = "Order crew into connected habitats during solar flares"
	CapcomTheme.style_button(shelter_button, CapcomTheme.STATUS_WARN, 8, 4, 5)
	shelter_button.pressed.connect(func():
		solar_shelter_toggled.emit(shelter_button.button_pressed)
	)
	body_box.add_child(shelter_button)

	body_box.add_child(HSeparator.new())

	summary_label = Label.new()
	summary_label.text = "Hazards disabled (Sandbox). Select LOW, STD, or HIGH for forecasts."
	summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary_label.add_theme_font_size_override("font_size", 11)
	summary_label.add_theme_color_override("font_color", CapcomTheme.TEXT_MUTED)
	body_box.add_child(summary_label)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 0)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_box.add_child(scroll)

	hazard_list_box = VBoxContainer.new()
	hazard_list_box.add_theme_constant_override("separation", 5)
	hazard_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(hazard_list_box)

	history_label = Label.new()
	history_label.visible = false
	history_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	history_label.add_theme_font_size_override("font_size", 10)
	history_label.add_theme_color_override("font_color", CapcomTheme.TEXT_DIM)
	body_box.add_child(history_label)


func toggle_collapsed() -> void:
	collapsed = not collapsed
	body_box.visible = not collapsed
	collapse_button.text = "SHOW" if collapsed else "HIDE"


func update_state(simulation: ColonySimulation) -> void:
	if simulation == null or simulation.hazards == null:
		return
	var hz := simulation.hazards
	var ongoing := hz.ongoing_hazards()
	var upcoming := hz.forecasts()

	# Sync severity buttons
	for sev: String in severity_buttons:
		var btn: Button = severity_buttons[sev]
		btn.set_pressed_no_signal(hz.severity == sev)

	destructive_button.set_pressed_no_signal(hz.destructive_enabled)
	destructive_button.text = "LETHAL" if hz.destructive_enabled else "SAFE"
	destructive_button.tooltip_text = (
		"Destructive impacts ENABLED — hazards can damage structures"
		if hz.destructive_enabled else
		"Safe mode — hazards warn and degrade morale without structural damage"
	)

	shelter_button.set_pressed_no_signal(hz.solar_shelter_active)
	var flare_pending := _has_kind(ongoing, HazardSystem.HAZARD_SOLAR_FLARE) or _has_kind(upcoming, HazardSystem.HAZARD_SOLAR_FLARE)
	if hz.solar_shelter_active:
		shelter_button.text = "Solar Shelter: ENGAGED"
	elif flare_pending:
		shelter_button.text = "ENGAGE Solar Shelter (Flare Incoming)"
	else:
		shelter_button.text = "Solar Shelter: STANDBY"

	# Status badge & panel border accent
	var border_color := CapcomTheme.BORDER_SUBTLE
	if not ongoing.is_empty():
		status_badge.text = "ACTIVE (%d)" % ongoing.size()
		status_badge.add_theme_color_override("font_color", CapcomTheme.STATUS_CRIT)
		border_color = CapcomTheme.BORDER_CRIT
	elif not upcoming.is_empty():
		status_badge.text = "WATCH (%d)" % upcoming.size()
		status_badge.add_theme_color_override("font_color", CapcomTheme.STATUS_WARN)
		border_color = CapcomTheme.BORDER_WARN
	elif hz.severity == HazardSystem.SEVERITY_OFF:
		status_badge.text = "OFF"
		status_badge.add_theme_color_override("font_color", CapcomTheme.TEXT_MUTED)
	else:
		status_badge.text = "CLEAR"
		status_badge.add_theme_color_override("font_color", CapcomTheme.STATUS_OK)
	add_theme_stylebox_override("panel", CapcomTheme.make_panel_box(
		CapcomTheme.BG_PANEL, border_color, 9, 1 if border_color == CapcomTheme.BORDER_SUBTLE else 2, 10, 8
	))

	# Summary line
	if hz.severity == HazardSystem.SEVERITY_OFF and ongoing.is_empty() and upcoming.is_empty():
		summary_label.text = "Hazards disabled (Sandbox). Enable LOW, STD, or HIGH for forecasts."
		summary_label.visible = true
	elif ongoing.is_empty() and upcoming.is_empty():
		var obs_note := "Observatory online (+2d flare warning)." if _has_observatory(simulation) else "Build Science Lab for +2d flare warning."
		summary_label.text = "All clear (%s, %s). %s" % [
			hz.severity.to_upper(),
			"destructive" if hz.destructive_enabled else "safe",
			obs_note,
		]
		summary_label.visible = true
	else:
		summary_label.visible = false

	# Rebuild hazard cards only when the displayed list changes
	var sig := _compute_signature(ongoing, upcoming)
	if sig != _last_list_signature:
		_last_list_signature = sig
		_rebuild_hazard_cards(ongoing, upcoming)

	# Recent resolved outcomes
	if hz.hazard_history.is_empty():
		history_label.visible = false
	else:
		var lines: PackedStringArray = ["Recent:"]
		var start_idx := maxi(0, hz.hazard_history.size() - 2)
		for i in range(hz.hazard_history.size() - 1, start_idx - 1, -1):
			var h: Dictionary = hz.hazard_history[i]
			var kind_name := str(HAZARD_TITLES.get(str(h.get("kind", "")), str(h.get("kind", "Hazard"))))
			var outcome := str(h.get("outcome", "resolved")).replace("_", " ")
			lines.append("• %s: %s" % [kind_name, outcome])
		history_label.text = "\n".join(lines)
		history_label.visible = true


static func hazard_title(kind: String) -> String:
	return str(HAZARD_TITLES.get(kind, kind.capitalize()))


static func parse_target_cell(entry: Dictionary) -> Vector2i:
	var raw: Variant = entry.get("target_cell", [])
	if raw is Array and raw.size() == 2:
		return Vector2i(int(raw[0]), int(raw[1]))
	return HazardSystem.NO_TARGET_CELL


func _rebuild_hazard_cards(ongoing: Array[Dictionary], upcoming: Array[Dictionary]) -> void:
	for child in hazard_list_box.get_children():
		child.queue_free()
	var shown := 0
	for h: Dictionary in ongoing:
		if shown >= 3:
			break
		hazard_list_box.add_child(_make_hazard_card(h, true))
		shown += 1
	for h: Dictionary in upcoming:
		if shown >= 3:
			break
		hazard_list_box.add_child(_make_hazard_card(h, false))
		shown += 1


func _make_hazard_card(entry: Dictionary, is_active: bool) -> PanelContainer:
	var card := PanelContainer.new()
	var accent := CapcomTheme.STATUS_CRIT if is_active else CapcomTheme.STATUS_WARN
	var bg := Color(0.18, 0.04, 0.05, 0.90) if is_active else Color(0.14, 0.10, 0.03, 0.88)
	card.add_theme_stylebox_override("panel", CapcomTheme.make_panel_box(bg, accent, 6, 1, 8, 6))

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	card.add_child(box)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 6)
	box.add_child(top_row)

	var kind := str(entry.get("kind", ""))
	var target := parse_target_cell(entry)
	var tag := "ACTIVE" if is_active else "T-%dd" % int(entry.get("warning_remaining", 0))
	var duration_note := " (%dd left)" % int(entry.get("duration_remaining", 1)) if is_active else ""
	var title := Label.new()
	title.text = "[%s] %s%s" % [tag, hazard_title(kind), duration_note]
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 11)
	title.add_theme_color_override("font_color", accent)
	top_row.add_child(title)

	if target != HazardSystem.NO_TARGET_CELL:
		var focus_btn := Button.new()
		focus_btn.text = "(%d,%d)" % [target.x, target.y]
		focus_btn.tooltip_text = "Focus target tile (%d, %d)" % [target.x, target.y]
		focus_btn.focus_mode = Control.FOCUS_NONE
		focus_btn.add_theme_font_size_override("font_size", 10)
		CapcomTheme.style_button(focus_btn, accent, 6, 2, 4)
		focus_btn.pressed.connect(func(): focus_cell_requested.emit(target))
		top_row.add_child(focus_btn)

	var cause := str(entry.get("cause", ""))
	if not cause.is_empty():
		var cause_lbl := Label.new()
		cause_lbl.text = "Cause: %s" % cause
		cause_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cause_lbl.add_theme_font_size_override("font_size", 10)
		cause_lbl.add_theme_color_override("font_color", CapcomTheme.TEXT_PRIMARY)
		box.add_child(cause_lbl)

	var mitigation := str(entry.get("mitigation", ""))
	if not mitigation.is_empty():
		var mit_lbl := Label.new()
		mit_lbl.text = "Action: %s" % mitigation
		mit_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		mit_lbl.add_theme_font_size_override("font_size", 10)
		mit_lbl.add_theme_color_override("font_color", CapcomTheme.TEXT_MUTED)
		box.add_child(mit_lbl)

	return card


func _compute_signature(ongoing: Array[Dictionary], upcoming: Array[Dictionary]) -> String:
	var parts: PackedStringArray = []
	for h: Dictionary in ongoing:
		parts.append("A:%d:%s:%d:%s" % [
			int(h.get("id", 0)), str(h.get("kind", "")),
			int(h.get("duration_remaining", 0)), str(h.get("target_cell", []))
		])
	for h: Dictionary in upcoming:
		parts.append("F:%d:%s:%d:%s" % [
			int(h.get("id", 0)), str(h.get("kind", "")),
			int(h.get("warning_remaining", 0)), str(h.get("target_cell", []))
		])
	return "|".join(parts)


func _has_kind(entries: Array[Dictionary], kind: String) -> bool:
	for h: Dictionary in entries:
		if str(h.get("kind", "")) == kind:
			return true
	return false


func _has_observatory(simulation: ColonySimulation) -> bool:
	for b: Dictionary in simulation.buildings.values():
		var kind := str(b.get("kind", ""))
		if (kind == "lab" or kind == "observatory") and bool(b.get("active", false)):
			return true
	return false
