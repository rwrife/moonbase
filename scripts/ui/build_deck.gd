class_name BuildDeck
extends PanelContainer

## Bottom-center CAPCOM Arcade Build Deck with category tabs, custom visual module cards,
## live I/O badges, "NEED" shortage pulses, and hover-delta preview signals.

signal tool_selected(kind: String)
signal tool_hovered(kind: String)
signal rotate_requested
signal flag_kind_selected(kind: String)
signal auto_flag_toggled(enabled: bool)

const CATEGORIES: Array[Array] = [
	["all", "ALL"],
	["links", "LINKS"],
	["power", "POWER"],
	["life", "LIFE"],
	["ops", "OPS"],
]

const KIND_CATEGORY: Dictionary = {
	"support_hub": "links",
	"tunnel": "links",
	"power_line": "links",
	"link": "links",
	"solar": "power",
	"reactor": "power",
	"radiator": "power",
	"battery": "power",
	"ice": "life",
	"water_tank": "life",
	"oxygen": "life",
	"oxygen_tank": "life",
	"habitat": "life",
	"lab": "ops",
	"mine": "ops",
	"landing_pad": "ops",
}

const SHORT_NAMES: Dictionary = {
	"support_hub": "4-Way Hub",
	"tunnel": "Tunnel",
	"power_line": "Power Line",
	"link": "Tunnel",
	"habitat": "Habitat",
	"solar": "Solar",
	"reactor": "Reactor",
	"radiator": "Radiator",
	"battery": "Battery",
	"ice": "Ice Drill",
	"water_tank": "H2O Tank",
	"oxygen": "Life Sup",
	"oxygen_tank": "O2 Tank",
	"lab": "Sci Lab",
	"mine": "Refinery",
	"landing_pad": "Pad",
}

const IO_BADGES: Dictionary = {
	"support_hub": "4-Port Hub",
	"tunnel": "Svc + Pwr",
	"power_line": "HV Power",
	"link": "Svc + Pwr",
	"habitat": "8 Crew",
	"solar": "+12P Day",
	"reactor": "+24P +12H",
	"radiator": "-1P 12H Rej",
	"battery": "60P Store",
	"ice": "-3P +10W",
	"water_tank": "50W Store",
	"oxygen": "-3P +12O",
	"oxygen_tank": "60O Store",
	"lab": "+1 Sci/d",
	"mine": "+24 cr/d",
	"landing_pad": "+4t Cargo",
}

var tool_buttons: Dictionary = {}
var category_buttons: Dictionary = {}
var flag_kind_buttons: Dictionary = {}
var survey_row: HBoxContainer
var survey_hint_label: Label
var auto_flag_button: Button
var mode_label: Label
var facing_label: Label
var rotate_button: Button
var active_category := "all"
var active_mode := ""
var active_flag_kind := SiteSurvey.FLAG_NOTE
var cards_row: HBoxContainer


func _ready() -> void:
	add_theme_stylebox_override("panel", CapcomTheme.make_panel_box(
		CapcomTheme.BG_PANEL, CapcomTheme.BORDER_SUBTLE, 9, 1, 10, 7
	))
	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 6)
	add_child(root_box)

	# Top strip: category tabs + mode status + Facing/Rotate/Inspect/Bulldoze/Demolish
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 5)
	root_box.add_child(top_row)

	for entry in CATEGORIES:
		var cat_id: String = entry[0]
		var btn := Button.new()
		btn.text = entry[1]
		btn.toggle_mode = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 11)
		CapcomTheme.style_pill_button(btn, _cat_accent(cat_id))
		btn.pressed.connect(func(): set_category(cat_id))
		category_buttons[cat_id] = btn
		top_row.add_child(btn)
	category_buttons["all"].set_pressed_no_signal(true)

	mode_label = Label.new()
	mode_label.text = "MODE: INSPECT"
	mode_label.add_theme_font_size_override("font_size", 12)
	mode_label.add_theme_color_override("font_color", CapcomTheme.ACCENT_CYAN)
	mode_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_row.add_child(mode_label)

	facing_label = Label.new()
	facing_label.text = "Facing: Auto"
	facing_label.add_theme_font_size_override("font_size", 11)
	facing_label.add_theme_color_override("font_color", CapcomTheme.TEXT_MUTED)
	top_row.add_child(facing_label)

	rotate_button = Button.new()
	rotate_button.text = "Rotate [R]"
	rotate_button.tooltip_text = "Rotate module facing 90 deg clockwise [R]"
	rotate_button.focus_mode = Control.FOCUS_NONE
	rotate_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_pill_button(rotate_button, CapcomTheme.ACCENT_CYAN)
	rotate_button.pressed.connect(func(): rotate_requested.emit())
	top_row.add_child(rotate_button)

	var inspect_btn := Button.new()
	inspect_btn.text = "Inspect [Esc]"
	inspect_btn.focus_mode = Control.FOCUS_NONE
	inspect_btn.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_pill_button(inspect_btn)
	inspect_btn.pressed.connect(func(): tool_selected.emit(""))
	top_row.add_child(inspect_btn)

	var prospect_btn := Button.new()
	prospect_btn.text = "Prospect [P]"
	prospect_btn.tooltip_text = "Scan an unsurveyed tile within an operational Science Lab's R=5 range [P]"
	prospect_btn.toggle_mode = true
	prospect_btn.focus_mode = Control.FOCUS_NONE
	prospect_btn.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_pill_button(prospect_btn, Color(0.68, 0.48, 0.94))
	prospect_btn.pressed.connect(func(): tool_selected.emit("" if active_mode == "prospect" else "prospect"))
	tool_buttons["prospect"] = prospect_btn
	top_row.add_child(prospect_btn)

	var flag_btn := Button.new()
	flag_btn.text = "Flag [F]"
	flag_btn.tooltip_text = "Plant a persistent 3D survey flag on any open tile [F]"
	flag_btn.toggle_mode = true
	flag_btn.focus_mode = Control.FOCUS_NONE
	flag_btn.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_pill_button(flag_btn, Color(0.32, 0.78, 0.92))
	flag_btn.pressed.connect(func(): tool_selected.emit("" if active_mode == "flag" else "flag"))
	tool_buttons["flag"] = flag_btn
	top_row.add_child(flag_btn)

	var bulldoze := Button.new()
	bulldoze.text = "Bulldoze (%d cr)" % int(ColonySimulation.BULLDOZE_COST)
	bulldoze.tooltip_text = "Clear rocks and level regolith into a construction pad."
	bulldoze.toggle_mode = true
	bulldoze.focus_mode = Control.FOCUS_NONE
	bulldoze.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_pill_button(bulldoze, CapcomTheme.STATUS_WARN)
	bulldoze.pressed.connect(func(): tool_selected.emit("bulldoze"))
	tool_buttons["bulldoze"] = bulldoze
	top_row.add_child(bulldoze)

	var demolish := Button.new()
	demolish.text = "Demolish (25%)"
	demolish.tooltip_text = "Dismantle a module or power line and recover 25% of its cost."
	demolish.toggle_mode = true
	demolish.focus_mode = Control.FOCUS_NONE
	demolish.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_pill_button(demolish, CapcomTheme.STATUS_CRIT)
	demolish.pressed.connect(func(): tool_selected.emit("demolish"))
	tool_buttons["demolish"] = demolish
	top_row.add_child(demolish)

	# Contextual Survey Bar (visible only in Prospect or Flag tool mode)
	survey_row = HBoxContainer.new()
	survey_row.add_theme_constant_override("separation", 5)
	survey_row.visible = false
	root_box.add_child(survey_row)

	survey_hint_label = Label.new()
	survey_hint_label.text = "FLAG TYPE:"
	survey_hint_label.add_theme_font_size_override("font_size", 11)
	survey_hint_label.add_theme_color_override("font_color", CapcomTheme.ACCENT_CYAN)
	survey_row.add_child(survey_hint_label)

	for kind_id: String in SiteSurvey.VALID_FLAG_KINDS:
		var style := SiteSurvey.flag_style(kind_id)
		var fbtn := Button.new()
		fbtn.text = str(style["icon"])
		fbtn.tooltip_text = "Flag type: %s" % str(style["label"])
		fbtn.toggle_mode = true
		fbtn.focus_mode = Control.FOCUS_NONE
		fbtn.add_theme_font_size_override("font_size", 11)
		CapcomTheme.style_pill_button(fbtn, style["color"])
		var captured_kind := kind_id
		fbtn.pressed.connect(func():
			set_flag_kind(captured_kind)
			flag_kind_selected.emit(captured_kind)
		)
		flag_kind_buttons[kind_id] = fbtn
		survey_row.add_child(fbtn)
	flag_kind_buttons[active_flag_kind].set_pressed_no_signal(true)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	survey_row.add_child(spacer)

	auto_flag_button = Button.new()
	auto_flag_button.text = "Auto-Flag Discoveries: ON"
	auto_flag_button.tooltip_text = "Automatically plant a 3D survey flag when prospecting finds a deposit or landmark"
	auto_flag_button.toggle_mode = true
	auto_flag_button.button_pressed = true
	auto_flag_button.focus_mode = Control.FOCUS_NONE
	auto_flag_button.add_theme_font_size_override("font_size", 11)
	CapcomTheme.style_pill_button(auto_flag_button, CapcomTheme.STATUS_OK)
	auto_flag_button.toggled.connect(func(pressed: bool): auto_flag_toggled.emit(pressed))
	survey_row.add_child(auto_flag_button)

	# Visual building card deck
	cards_row = HBoxContainer.new()
	cards_row.add_theme_constant_override("separation", 4)
	root_box.add_child(cards_row)

	for kind in BuildingCatalog.ORDER:
		var data := BuildingCatalog.definition(kind)
		var card := BuildCardButton.new()
		card.configure(kind, SHORT_NAMES.get(kind, data["name"]), int(data["cost"]),
			IO_BADGES.get(kind, ""), data["color"])
		card.tooltip_text = "%s (%d cr)\n%s" % [data["name"], int(data["cost"]), data["description"]]
		card.pressed.connect(func():
			tool_selected.emit("" if active_mode == kind else kind)
		)
		card.mouse_entered.connect(func(): tool_hovered.emit(kind))
		card.mouse_exited.connect(func(): tool_hovered.emit(""))
		tool_buttons[kind] = card
		cards_row.add_child(card)


func _cat_accent(cat_id: String) -> Color:
	match cat_id:
		"links":
			return CapcomTheme.ACCENT_CYAN
		"power":
			return CapcomTheme.UTIL_POWER
		"life":
			return CapcomTheme.UTIL_WATER
		"ops":
			return Color(0.74, 0.56, 0.94)
	return CapcomTheme.ACCENT_CYAN


func set_category(cat_id: String) -> void:
	active_category = cat_id
	for key: String in category_buttons:
		category_buttons[key].set_pressed_no_signal(key == cat_id)
	for kind in BuildingCatalog.ORDER:
		var card: Button = tool_buttons[kind]
		card.visible = (cat_id == "all") or (KIND_CATEGORY.get(kind, "ops") == cat_id)


func set_mode(kind: String) -> void:
	active_mode = kind
	var flag_label := str(SiteSurvey.flag_style(active_flag_kind)["label"]).to_upper()
	mode_label.text = "MODE: " + (
		"INSPECT" if kind.is_empty() else
		"DEMOLISH" if kind == "demolish" else
		"BULLDOZE" if kind == "bulldoze" else
		"PROSPECT" if kind == "prospect" else
		("SURVEY FLAG (%s)" % flag_label) if kind == "flag" else
		str(BuildingCatalog.definition(kind)["name"]).to_upper()
	)
	if survey_row != null:
		survey_row.visible = (kind == "prospect" or kind == "flag")
		var is_flag := (kind == "flag")
		survey_hint_label.text = "FLAG TYPE:" if is_flag else "PROSPECT: Click unsurveyed tiles inside a Science Lab ring"
		for fkey: String in flag_kind_buttons:
			flag_kind_buttons[fkey].visible = is_flag
	for key: String in tool_buttons:
		tool_buttons[key].set_pressed_no_signal(key == kind)
		tool_buttons[key].queue_redraw()


func set_flag_kind(kind: String) -> void:
	if not SiteSurvey.is_valid_flag_kind(kind):
		return
	active_flag_kind = kind
	for key: String in flag_kind_buttons:
		flag_kind_buttons[key].set_pressed_no_signal(key == kind)
	if active_mode == "flag":
		set_mode("flag")


func set_auto_flag_state(enabled: bool) -> void:
	if auto_flag_button == null:
		return
	auto_flag_button.set_pressed_no_signal(enabled)
	auto_flag_button.text = "Auto-Flag Discoveries: ON" if enabled else "Auto-Flag Discoveries: OFF"


func set_facing_mode(manual_facing: int) -> void:
	if facing_label == null:
		return
	if manual_facing < 0:
		facing_label.text = "Facing: Auto"
	else:
		facing_label.text = "Facing: %s" % BuildingCatalog.facing_label(manual_facing)


func update_state(simulation: ColonySimulation) -> void:
	set_auto_flag_state(simulation.auto_flag_discoveries)
	var needed := _compute_needed(simulation)
	for kind: String in tool_buttons:
		if kind == "bulldoze":
			tool_buttons[kind].disabled = simulation.credits < ColonySimulation.BULLDOZE_COST
		elif BuildingCatalog.has_kind(kind):
			var cost := float(BuildingCatalog.definition(kind)["cost"])
			var card: BuildCardButton = tool_buttons[kind]
			card.disabled = simulation.credits < cost
			card.set_recommended(needed.has(kind))


func _compute_needed(simulation: ColonySimulation) -> Dictionary:
	var result := {}
	var p := simulation.totals("power")
	var w := simulation.totals("water")
	var o := simulation.totals("oxygen")
	var h := simulation.totals("heat")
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
	if p.x < p.y or (days_to_night <= 6 and not has_reactor) or (simulation.is_night() and not has_reactor):
		result["reactor"] = true
		if not simulation.is_night():
			result["solar"] = true
	if w.x < w.y:
		result["ice"] = true
	if o.x < o.y or h.x < h.y:
		result["oxygen"] = true
	if not has_lab and simulation.science < 30.0:
		result["lab"] = true
	if not has_mine and simulation.exports < 40.0:
		result["mine"] = true
	return result


class BuildCardButton extends Button:
	var kind := ""
	var display_name := ""
	var cost := 0
	var io_text := ""
	var accent := CapcomTheme.ACCENT_CYAN
	var recommended := false

	func configure(k: String, label_text: String, build_cost: int, io: String, col: Color) -> void:
		kind = k
		display_name = label_text
		cost = build_cost
		io_text = io
		accent = col
		text = ""
		toggle_mode = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(78, 66)
		CapcomTheme.style_button(self, col, 3, 4, 7)

	func set_recommended(value: bool) -> void:
		if recommended != value:
			recommended = value
			queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		var alpha := 0.45 if disabled else 1.0
		var icon_col := accent * Color(1, 1, 1, alpha)

		# Subtle top accent bar
		var top_col := CapcomTheme.BORDER_BRIGHT if button_pressed else (
			CapcomTheme.STATUS_WARN if recommended and not disabled else accent * Color(1, 1, 1, 0.55)
		)
		draw_rect(Rect2(6, 2, size.x - 12, 2.5), top_col, true)

		# Vector emblem
		CapcomTheme.draw_icon(self, kind, Vector2(18, 21), 8.5, icon_col)

		# Recommended "NEED" chip (top-right corner above cost)
		if recommended and not disabled and not button_pressed:
			draw_rect(Rect2(size.x - 36, 5, 30, 11), CapcomTheme.STATUS_WARN, true)
			draw_string(font, Vector2(size.x - 34, 14), "NEED", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.06, 0.08, 0.12))

		# Cost readout cleanly below NEED slot
		var cost_str := "%d cr" % cost
		var cost_col := CapcomTheme.STATUS_CRIT if disabled else CapcomTheme.STATUS_OK
		var cw := font.get_string_size(cost_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string(font, Vector2(size.x - cw - 6.0, 29), cost_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, cost_col)

		# Module short name
		var name_col := CapcomTheme.TEXT_DIM if disabled else CapcomTheme.TEXT_PRIMARY
		draw_string(font, Vector2(8, 44), display_name, HORIZONTAL_ALIGNMENT_LEFT, int(size.x - 14), 12, name_col)

		# Compact I/O telemetry badge at bottom
		draw_rect(Rect2(6, 49, size.x - 12, 14), CapcomTheme.BG_INSET * Color(1, 1, 1, 0.9), true)
		var io_col := CapcomTheme.TEXT_DIM if disabled else CapcomTheme.ACCENT_CYAN
		draw_string(font, Vector2(9, 60), io_text, HORIZONTAL_ALIGNMENT_LEFT, int(size.x - 18), 10, io_col)
