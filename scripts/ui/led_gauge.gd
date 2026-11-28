class_name LedGauge
extends Control

## Segmented CAPCOM LED gauge showing supply vs demand, status label, and live hover delta.

const SEGMENT_COUNT := 8

var utility_key := "power"
var short_label := "PWR"
var supply := 0.0
var demand := 0.0
var preview_delta := 0.0
var pulse_phase := 0.0


func configure(key: String, label_text: String) -> void:
	utility_key = key
	short_label = label_text
	custom_minimum_size = Vector2(132, 46)
	mouse_filter = Control.MOUSE_FILTER_PASS
	queue_redraw()


func set_values(new_supply: float, new_demand: float) -> void:
	if not is_equal_approx(supply, new_supply) or not is_equal_approx(demand, new_demand):
		supply = new_supply
		demand = new_demand
		queue_redraw()


func set_preview_delta(delta: float) -> void:
	if not is_equal_approx(preview_delta, delta):
		preview_delta = delta
		queue_redraw()


func status_tag() -> String:
	if demand <= 0.0 and supply <= 0.0:
		return "IDLE"
	if supply < demand:
		return "LOW!"
	if supply <= demand + 2.0 and demand > 0.0:
		return "TIGHT"
	return "OK"


func _process(delta: float) -> void:
	if supply < demand:
		pulse_phase = fmod(pulse_phase + delta * 4.2, TAU)
		queue_redraw()
	elif pulse_phase != 0.0:
		pulse_phase = 0.0
		queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var tag := status_tag()
	var base_color := CapcomTheme.utility_color(utility_key)
	var state_color := CapcomTheme.STATUS_OK
	var border_color := CapcomTheme.BORDER_SUBTLE
	if tag == "LOW!":
		var pulse := 0.5 + 0.5 * sin(pulse_phase)
		state_color = CapcomTheme.STATUS_CRIT
		border_color = CapcomTheme.BORDER_CRIT.lerp(Color.WHITE, pulse * 0.35)
	elif tag == "TIGHT":
		state_color = CapcomTheme.STATUS_WARN
		border_color = CapcomTheme.BORDER_WARN * Color(1, 1, 1, 0.85)
	elif tag == "IDLE":
		state_color = CapcomTheme.TEXT_MUTED

	var bg := CapcomTheme.BG_INSET
	if tag == "LOW!":
		bg = Color(0.18, 0.04, 0.05, 0.94)
	draw_rect(rect, bg, true)
	draw_rect(rect, border_color, false, 1.5 if tag == "LOW!" else 1.0)

	# Icon + label + numeric ratio
	CapcomTheme.draw_icon(self, utility_key, Vector2(13, 14), 6.5, base_color)
	var font := get_theme_default_font()
	draw_string(font, Vector2(23, 18), short_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, CapcomTheme.TEXT_MUTED)

	var ratio_text := "%.0f/%.0f" % [supply, demand]
	var right_x := size.x - 6.0
	if not is_zero_approx(preview_delta):
		var delta_text := "%+.0f" % preview_delta
		var delta_color := CapcomTheme.STATUS_OK if preview_delta > 0.0 else CapcomTheme.STATUS_WARN
		var dw := font.get_string_size(delta_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_rect(Rect2(right_x - dw - 6, 5, dw + 6, 15), delta_color * Color(1, 1, 1, 0.22), true)
		draw_string(font, Vector2(right_x - dw - 3, 17), delta_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, delta_color)
		right_x -= dw + 10.0

	var rw := font.get_string_size(ratio_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	draw_string(font, Vector2(right_x - rw, 18), ratio_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, state_color)

	# Segmented LED bar (8 segments) + status symbol on right
	var tag_w := 34.0
	var bar_x := 7.0
	var bar_y := 27.0
	var bar_w := maxf(40.0, size.x - bar_x - tag_w - 8.0)
	var bar_h := 11.0
	var gap := 2.0
	var seg_w := (bar_w - gap * float(SEGMENT_COUNT - 1)) / float(SEGMENT_COUNT)

	var scale_max := maxf(maxf(demand * 1.5, supply), 4.0)
	var fill_ratio := clampf(supply / scale_max, 0.0, 1.0)
	var filled := int(round(fill_ratio * float(SEGMENT_COUNT)))
	if supply > 0.0 and filled == 0:
		filled = 1

	for i in range(SEGMENT_COUNT):
		var sx := bar_x + float(i) * (seg_w + gap)
		var seg_rect := Rect2(sx, bar_y, seg_w, bar_h)
		var lit := i < filled
		var seg_color := CapcomTheme.LED_OFF
		if lit:
			seg_color = state_color if tag == "LOW!" else base_color.lerp(state_color, 0.25)
		draw_rect(seg_rect, seg_color, true)

	# Demand threshold notch
	if demand > 0.0:
		var notch_x := bar_x + clampf(demand / scale_max, 0.0, 1.0) * bar_w
		draw_line(Vector2(notch_x, bar_y - 2.0), Vector2(notch_x, bar_y + bar_h + 2.0), Color.WHITE, 1.6)

	# Accessible text status tag
	draw_string(font, Vector2(size.x - tag_w - 4.0, 37), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, state_color)
