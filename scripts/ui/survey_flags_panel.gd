class_name SurveyFlagsPanel
extends PanelContainer

## Collapsible HUD Survey Flags Directory listing active 3D survey flags with
## color/icon badges, click-to-pan camera focus, remove buttons, and an Auto-Flag toggle.

signal focus_cell_requested(cell: Vector2i)
signal remove_flag_requested(flag_id: int)
signal auto_flag_toggled(enabled: bool)

var count_label: Label
var auto_flag_button: Button
var collapse_button: Button
var body_box: VBoxContainer
var empty_label: Label
var list_scroll: ScrollContainer
var list_box: VBoxContainer
var flag_buttons: Dictionary = {}
var remove_buttons: Dictionary = {}
var collapsed := false
var _last_signature := ""


func _ready() -> void:
	name = "SurveyFlagsPanel"
	add_theme_stylebox_override("panel", CapcomTheme.make_panel_box(
		CapcomTheme.BG_PANEL, CapcomTheme.BORDER_SUBTLE, 9, 1, 9, 6
	))
	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 5)
	add_child(root_box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 5)
	root_box.add_child(header)

	count_label = Label.new()
	count_label.text = "SURVEY FLAGS (0)"
	count_label.add_theme_font_size_override("font_size", 12)
	count_label.add_theme_color_override("font_color", CapcomTheme.ACCENT_CYAN)
	count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(count_label)

	auto_flag_button = Button.new()
	auto_flag_button.text = "Auto-Flag: ON"
	auto_flag_button.tooltip_text = "Automatically plant a 3D survey flag when prospecting discovers a resource or landmark"
	auto_flag_button.toggle_mode = true
	auto_flag_button.button_pressed = true
	auto_flag_button.focus_mode = Control.FOCUS_NONE
	auto_flag_button.add_theme_font_size_override("font_size", 10)
	CapcomTheme.style_pill_button(auto_flag_button, CapcomTheme.STATUS_OK)
	auto_flag_button.toggled.connect(func(pressed: bool): auto_flag_toggled.emit(pressed))
	header.add_child(auto_flag_button)

	collapse_button = Button.new()
	collapse_button.text = "-"
	collapse_button.tooltip_text = "Collapse or expand Survey Flags Directory"
	collapse_button.focus_mode = Control.FOCUS_NONE
	collapse_button.custom_minimum_size = Vector2(22, 20)
	collapse_button.add_theme_font_size_override("font_size", 12)
	CapcomTheme.style_pill_button(collapse_button)
	collapse_button.pressed.connect(toggle_collapsed)
	header.add_child(collapse_button)

	body_box = VBoxContainer.new()
	body_box.add_theme_constant_override("separation", 4)
	root_box.add_child(body_box)

	empty_label = Label.new()
	empty_label.text = "No flags planted. Press [F] to drop a flag or [P] to prospect."
	empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	empty_label.add_theme_font_size_override("font_size", 11)
	empty_label.add_theme_color_override("font_color", CapcomTheme.TEXT_MUTED)
	body_box.add_child(empty_label)

	list_scroll = ScrollContainer.new()
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_scroll.custom_minimum_size = Vector2(0, 0)
	list_scroll.visible = false
	body_box.add_child(list_scroll)

	list_box = VBoxContainer.new()
	list_box.add_theme_constant_override("separation", 3)
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.add_child(list_box)


func toggle_collapsed() -> void:
	collapsed = not collapsed
	body_box.visible = not collapsed
	collapse_button.text = "+" if collapsed else "-"


func set_auto_flag_state(enabled: bool) -> void:
	if auto_flag_button == null:
		return
	auto_flag_button.set_pressed_no_signal(enabled)
	auto_flag_button.text = "Auto-Flag: ON" if enabled else "Auto-Flag: OFF"


func update_flags(simulation: ColonySimulation) -> void:
	set_auto_flag_state(simulation.auto_flag_discoveries)
	var active := simulation.active_flags()
	count_label.text = "SURVEY FLAGS (%d)" % active.size()

	var sig_parts: PackedStringArray = []
	for entry: Dictionary in active:
		var cell: Vector2i = entry["cell"]
		sig_parts.append("%d:%s:%s:%d,%d" % [
			int(entry["id"]),
			str(entry.get("kind", SiteSurvey.FLAG_NOTE)),
			str(entry.get("label", "")),
			cell.x,
			cell.y,
		])
	var signature := "|".join(sig_parts)
	if signature == _last_signature:
		return
	_last_signature = signature

	for child in list_box.get_children():
		child.queue_free()
	flag_buttons.clear()
	remove_buttons.clear()

	empty_label.visible = active.is_empty()
	list_scroll.visible = not active.is_empty()
	list_scroll.custom_minimum_size = Vector2(0, mini(active.size() * 28, 168))

	for entry: Dictionary in active:
		var flag_id := int(entry["id"])
		var cell: Vector2i = entry["cell"]
		var kind := str(entry.get("kind", SiteSurvey.FLAG_NOTE))
		var style := SiteSurvey.flag_style(kind)
		var icon_txt := str(style.get("icon", "NOTE"))
		var accent: Color = style.get("color", CapcomTheme.ACCENT_CYAN)
		var flag_label := str(entry.get("label", style.get("label", "Flag")))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list_box.add_child(row)

		var focus_btn := Button.new()
		focus_btn.text = "[%s] %s  (%d, %d)" % [icon_txt, flag_label, cell.x, cell.y]
		focus_btn.tooltip_text = "Pan camera to Survey Flag #%d at (%d, %d)" % [flag_id, cell.x, cell.y]
		focus_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		focus_btn.clip_text = true
		focus_btn.focus_mode = Control.FOCUS_NONE
		focus_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		focus_btn.add_theme_font_size_override("font_size", 11)
		CapcomTheme.style_pill_button(focus_btn, accent)
		var target_cell := cell
		focus_btn.pressed.connect(func(): focus_cell_requested.emit(target_cell))
		row.add_child(focus_btn)
		flag_buttons[flag_id] = focus_btn

		var del_btn := Button.new()
		del_btn.text = "X"
		del_btn.tooltip_text = "Remove Survey Flag #%d" % flag_id
		del_btn.focus_mode = Control.FOCUS_NONE
		del_btn.custom_minimum_size = Vector2(22, 22)
		del_btn.add_theme_font_size_override("font_size", 10)
		CapcomTheme.style_pill_button(del_btn, CapcomTheme.STATUS_CRIT)
		var target_id := flag_id
		del_btn.pressed.connect(func(): remove_flag_requested.emit(target_id))
		row.add_child(del_btn)
		remove_buttons[flag_id] = del_btn
