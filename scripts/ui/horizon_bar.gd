class_name HorizonBar
extends Control

## Visual 30-day lunar illumination cycle strip showing sunlit vs dark windows and countdown.

var day := 1
var cycle_pos := 0.0
var night := false


func _ready() -> void:
	custom_minimum_size = Vector2(188, 46)
	mouse_filter = Control.MOUSE_FILTER_PASS


func update_cycle(current_day: int, current_cycle_day: float, is_currently_night: bool) -> void:
	day = current_day
	cycle_pos = current_cycle_day
	night = is_currently_night
	queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var cycle_days := float(ColonySimulation.CYCLE_DAYS)
	var daylight_days := float(ColonySimulation.DAYLIGHT_DAYS)
	var day_in_cycle := ((day - 1) % ColonySimulation.CYCLE_DAYS)
	var days_to_night := maxi(0, ColonySimulation.DAYLIGHT_DAYS - day_in_cycle)
	var days_to_dawn := maxi(0, ColonySimulation.CYCLE_DAYS - day_in_cycle)
	var warn_soon := (not night) and days_to_night <= 5

	var border := CapcomTheme.BORDER_SUBTLE
	if night:
		border = Color(0.45, 0.62, 1.0, 0.95)
	elif warn_soon:
		border = CapcomTheme.BORDER_WARN
	draw_rect(rect, CapcomTheme.BG_INSET, true)
	draw_rect(rect, border, false, 1.5 if (night or warn_soon) else 1.0)

	var font := get_theme_default_font()
	var icon_kind := "moon" if night else "sun"
	var icon_color := Color(0.62, 0.78, 1.0) if night else CapcomTheme.UTIL_POWER
	CapcomTheme.draw_icon(self, icon_kind, Vector2(13, 14), 6.2, icon_color)

	var left_text := "DAY %d" % day
	draw_string(font, Vector2(24, 18), left_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, CapcomTheme.TEXT_PRIMARY)

	var right_text := ("NIGHT  %dd" % days_to_dawn) if night else ("DARK IN %dd" % days_to_night)
	var right_color := Color(0.68, 0.82, 1.0) if night else (CapcomTheme.STATUS_WARN if warn_soon else CapcomTheme.TEXT_MUTED)
	var rw := font.get_string_size(right_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	draw_string(font, Vector2(size.x - rw - 7.0, 18), right_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, right_color)

	# 30-day horizontal track (80% sunlit, 20% lunar night)
	var bar_x := 8.0
	var bar_y := 27.0
	var bar_w := size.x - 16.0
	var bar_h := 11.0
	var split_x := bar_x + bar_w * (daylight_days / cycle_days)

	draw_rect(Rect2(bar_x, bar_y, split_x - bar_x, bar_h), Color(0.95, 0.74, 0.25, 0.85), true)
	draw_rect(Rect2(split_x, bar_y, bar_x + bar_w - split_x, bar_h), Color(0.14, 0.22, 0.45, 0.95), true)
	draw_line(Vector2(split_x, bar_y - 1.0), Vector2(split_x, bar_y + bar_h + 1.0), CapcomTheme.STATUS_WARN, 1.6)
	draw_rect(Rect2(bar_x, bar_y, bar_w, bar_h), CapcomTheme.BORDER_SUBTLE, false, 1.0)

	# Current day needle
	var progress := clampf(cycle_pos / cycle_days, 0.0, 1.0)
	var needle_x := bar_x + progress * bar_w
	draw_rect(Rect2(needle_x - 2.0, bar_y - 3.0, 4.0, bar_h + 6.0), Color.WHITE, true)
