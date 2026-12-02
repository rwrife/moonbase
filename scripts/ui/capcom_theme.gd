class_name CapcomTheme
extends RefCounted

## Shared palette, style factories, and vector icon drawing for the CAPCOM HUD.

const BG_PANEL := Color(0.030, 0.050, 0.082, 0.90)
const BG_PANEL_SOLID := Color(0.028, 0.046, 0.076, 0.96)
const BG_CARD := Color(0.058, 0.092, 0.145, 0.95)
const BG_CARD_HOVER := Color(0.090, 0.145, 0.220, 0.98)
const BG_CARD_ACTIVE := Color(0.085, 0.215, 0.290, 0.98)
const BG_CARD_DISABLED := Color(0.036, 0.052, 0.078, 0.72)
const BG_INSET := Color(0.018, 0.032, 0.056, 0.95)

const BORDER_SUBTLE := Color(0.17, 0.30, 0.42, 0.92)
const BORDER_BRIGHT := Color(0.32, 0.86, 0.96, 1.0)
const BORDER_WARN := Color(0.98, 0.74, 0.22, 1.0)
const BORDER_CRIT := Color(0.98, 0.28, 0.26, 1.0)

const TEXT_PRIMARY := Color(0.94, 0.97, 1.0)
const TEXT_MUTED := Color(0.60, 0.71, 0.82)
const TEXT_DIM := Color(0.42, 0.52, 0.62)

const ACCENT_CYAN := Color(0.36, 0.88, 0.96)
const STATUS_OK := Color(0.24, 0.88, 0.58)
const STATUS_WARN := Color(0.98, 0.74, 0.24)
const STATUS_CRIT := Color(0.98, 0.30, 0.28)

const UTIL_POWER := Color(0.98, 0.80, 0.28)
const UTIL_WATER := Color(0.28, 0.82, 0.96)
const UTIL_OXYGEN := Color(0.28, 0.88, 0.62)
const UTIL_HEAT := Color(0.98, 0.48, 0.24)

const LED_OFF := Color(0.11, 0.16, 0.24, 0.95)


static func utility_color(utility: String) -> Color:
	match utility:
		"power":
			return UTIL_POWER
		"water":
			return UTIL_WATER
		"oxygen":
			return UTIL_OXYGEN
		"heat":
			return UTIL_HEAT
	return ACCENT_CYAN


static func make_panel_box(bg: Color = BG_PANEL, border: Color = BORDER_SUBTLE,
		radius: int = 8, border_width: int = 1, pad_h: int = 10, pad_v: int = 8) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.content_margin_left = pad_h
	box.content_margin_right = pad_h
	box.content_margin_top = pad_v
	box.content_margin_bottom = pad_v
	return box


static func style_button(button: Button, accent: Color = ACCENT_CYAN,
		pad_h: int = 10, pad_v: int = 5, radius: int = 6) -> void:
	var normal := make_panel_box(BG_CARD, BORDER_SUBTLE, radius, 1, pad_h, pad_v)
	var hover := make_panel_box(BG_CARD_HOVER, accent.lerp(Color.WHITE, 0.15), radius, 1, pad_h, pad_v)
	var pressed := make_panel_box(BG_CARD_ACTIVE, accent, radius, 2, pad_h, pad_v)
	var disabled := make_panel_box(BG_CARD_DISABLED, BORDER_SUBTLE * Color(1, 1, 1, 0.45), radius, 1, pad_h, pad_v)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_color_override("font_color", TEXT_PRIMARY)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.add_theme_color_override("font_disabled_color", TEXT_DIM)


static func style_pill_button(button: Button, accent: Color = ACCENT_CYAN) -> void:
	style_button(button, accent, 8, 3, 5)


static func build_root_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 14
	theme.set_stylebox("panel", "PanelContainer", make_panel_box())
	theme.set_color("font_color", "Label", TEXT_PRIMARY)
	return theme


static func draw_icon(canvas: CanvasItem, kind: String, center: Vector2,
		radius: float, color: Color) -> void:
	var r := radius
	match kind:
		"power":
			var pts := PackedVector2Array([
				center + Vector2(r * 0.12, -r * 0.95),
				center + Vector2(-r * 0.65, r * 0.08),
				center + Vector2(-r * 0.05, r * 0.08),
				center + Vector2(-r * 0.22, r * 0.95),
				center + Vector2(r * 0.65, -r * 0.12),
				center + Vector2(r * 0.05, -r * 0.12),
			])
			canvas.draw_colored_polygon(pts, color)
		"water":
			var pts := PackedVector2Array([
				center + Vector2(0.0, -r * 0.92),
				center + Vector2(r * 0.62, r * 0.05),
				center + Vector2(r * 0.52, r * 0.62),
				center + Vector2(0.0, r * 0.90),
				center + Vector2(-r * 0.52, r * 0.62),
				center + Vector2(-r * 0.62, r * 0.05),
			])
			canvas.draw_colored_polygon(pts, color)
		"oxygen":
			canvas.draw_arc(center + Vector2(-r * 0.28, r * 0.12), r * 0.48, 0.0, TAU, 16, color, 2.0, true)
			canvas.draw_arc(center + Vector2(r * 0.36, -r * 0.26), r * 0.34, 0.0, TAU, 14, color, 2.0, true)
		"heat":
			for i in [-1, 0, 1]:
				var x := center.x + float(i) * r * 0.46
				var p1 := Vector2(x, center.y + r * 0.72)
				var p2 := Vector2(x - r * 0.14, center.y)
				var p3 := Vector2(x + r * 0.14, center.y - r * 0.72)
				canvas.draw_line(p1, p2, color, 2.0, true)
				canvas.draw_line(p2, p3, color, 2.0, true)
		"support_hub":
			canvas.draw_line(center + Vector2(-r * 0.82, 0), center + Vector2(r * 0.82, 0), color, 2.2, true)
			canvas.draw_line(center + Vector2(0, -r * 0.82), center + Vector2(0, r * 0.82), color, 2.2, true)
			canvas.draw_circle(center, r * 0.36, color)
		"tunnel", "link":
			canvas.draw_line(center + Vector2(-r * 0.78, -r * 0.28), center + Vector2(r * 0.78, -r * 0.28), color, 2.0, true)
			canvas.draw_line(center + Vector2(-r * 0.78, r * 0.28), center + Vector2(r * 0.78, r * 0.28), color, 2.0, true)
			canvas.draw_rect(Rect2(center + Vector2(-r * 0.82, -r * 0.42), Vector2(r * 0.28, r * 0.84)), color, true)
			canvas.draw_rect(Rect2(center + Vector2(r * 0.54, -r * 0.42), Vector2(r * 0.28, r * 0.84)), color, true)
		"power_line":
			canvas.draw_line(center + Vector2(-r * 0.36, r * 0.82), center + Vector2(0, -r * 0.82), color, 2.0, true)
			canvas.draw_line(center + Vector2(r * 0.36, r * 0.82), center + Vector2(0, -r * 0.82), color, 2.0, true)
			canvas.draw_line(center + Vector2(-r * 0.72, -r * 0.38), center + Vector2(r * 0.72, -r * 0.38), color, 2.0, true)
			canvas.draw_line(center + Vector2(-r * 0.48, r * 0.14), center + Vector2(r * 0.48, r * 0.14), color, 1.6, true)
		"habitat":
			var dome := Rect2(center + Vector2(-r * 0.72, -r * 0.35), Vector2(r * 1.44, r * 0.95))
			canvas.draw_rect(dome, color, false, 2.0)
			canvas.draw_arc(center + Vector2(0, -r * 0.35), r * 0.72, PI, TAU, 16, color, 2.0, true)
			canvas.draw_rect(Rect2(center + Vector2(-r * 0.25, -r * 0.08), Vector2(r * 0.5, r * 0.36)), color, true)
		"solar":
			var panel := Rect2(center + Vector2(-r * 0.82, -r * 0.52), Vector2(r * 1.64, r * 1.04))
			canvas.draw_rect(panel, color * Color(1, 1, 1, 0.22), true)
			canvas.draw_rect(panel, color, false, 1.8)
			canvas.draw_line(center + Vector2(0, -r * 0.52), center + Vector2(0, r * 0.52), color, 1.4)
			canvas.draw_line(center + Vector2(-r * 0.82, 0), center + Vector2(r * 0.82, 0), color, 1.4)
		"reactor":
			canvas.draw_arc(center, r * 0.76, 0.0, TAU, 18, color, 2.0, true)
			canvas.draw_circle(center, r * 0.24, color)
			for k in range(3):
				var a := -PI * 0.5 + float(k) * TAU / 3.0
				var p1 := center + Vector2(cos(a), sin(a)) * (r * 0.36)
				var p2 := center + Vector2(cos(a), sin(a)) * (r * 0.74)
				canvas.draw_line(p1, p2, color, 2.6, true)
		"radiator":
			canvas.draw_line(center + Vector2(0, -r * 0.80), center + Vector2(0, r * 0.80), color, 2.2, true)
			var left_wing := Rect2(center + Vector2(-r * 0.86, -r * 0.56), Vector2(r * 0.68, r * 1.12))
			var right_wing := Rect2(center + Vector2(r * 0.18, -r * 0.56), Vector2(r * 0.68, r * 1.12))
			canvas.draw_rect(left_wing, color * Color(1, 1, 1, 0.22), true)
			canvas.draw_rect(right_wing, color * Color(1, 1, 1, 0.22), true)
			canvas.draw_rect(left_wing, color, false, 1.8)
			canvas.draw_rect(right_wing, color, false, 1.8)
			canvas.draw_line(center + Vector2(-r * 0.52, -r * 0.56), center + Vector2(-r * 0.52, r * 0.56), color, 1.2)
			canvas.draw_line(center + Vector2(r * 0.52, -r * 0.56), center + Vector2(r * 0.52, r * 0.56), color, 1.2)
		"battery":
			var body := Rect2(center + Vector2(-r * 0.52, -r * 0.56), Vector2(r * 1.04, r * 1.24))
			canvas.draw_rect(body, color * Color(1, 1, 1, 0.20), true)
			canvas.draw_rect(body, color, false, 1.8)
			canvas.draw_rect(Rect2(center + Vector2(-r * 0.22, -r * 0.78), Vector2(r * 0.44, r * 0.22)), color, true)
			for row in [-0.24, 0.06, 0.36]:
				canvas.draw_rect(Rect2(center + Vector2(-r * 0.34, r * row), Vector2(r * 0.68, r * 0.16)), color, true)
		"water_tank":
			for tx in [-0.38, 0.38]:
				var tank := Rect2(center + Vector2(r * (tx - 0.28), -r * 0.58), Vector2(r * 0.56, r * 1.22))
				canvas.draw_rect(tank, color * Color(1, 1, 1, 0.22), true)
				canvas.draw_rect(tank, color, false, 1.8)
				canvas.draw_line(center + Vector2(r * (tx - 0.28), 0.0), center + Vector2(r * (tx + 0.28), 0.0), color, 1.4)
			canvas.draw_line(center + Vector2(-r * 0.42, -r * 0.70), center + Vector2(r * 0.42, -r * 0.70), color, 2.0)
		"oxygen_tank":
			canvas.draw_rect(Rect2(center + Vector2(-r * 0.76, -r * 0.54), Vector2(r * 1.52, r * 1.12)), color, false, 1.6)
			for sx in [-0.34, 0.34]:
				canvas.draw_circle(center + Vector2(r * sx, r * 0.04), r * 0.32, color * Color(1, 1, 1, 0.25))
				canvas.draw_arc(center + Vector2(r * sx, r * 0.04), r * 0.32, 0.0, TAU, 16, color, 1.8, true)
		"ice":
			var tri := PackedVector2Array([
				center + Vector2(-r * 0.55, -r * 0.55),
				center + Vector2(r * 0.55, -r * 0.55),
				center + Vector2(0.0, r * 0.82),
			])
			canvas.draw_colored_polygon(tri, color * Color(1, 1, 1, 0.28))
			canvas.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), color, 1.8, true)
			canvas.draw_line(center + Vector2(-r * 0.72, -r * 0.55), center + Vector2(r * 0.72, -r * 0.55), color, 2.0)
		"lab":
			canvas.draw_arc(center + Vector2(0, -r * 0.05), r * 0.68, PI * 1.12, PI * 1.88, 12, color, 2.0, true)
			canvas.draw_line(center + Vector2(0, -r * 0.05), center + Vector2(0, r * 0.75), color, 2.0)
			canvas.draw_line(center + Vector2(-r * 0.52, r * 0.75), center + Vector2(r * 0.52, r * 0.75), color, 2.0)
			canvas.draw_circle(center + Vector2(0, -r * 0.36), r * 0.16, color)
		"mine":
			var hop := PackedVector2Array([
				center + Vector2(-r * 0.78, -r * 0.55),
				center + Vector2(r * 0.78, -r * 0.55),
				center + Vector2(r * 0.42, r * 0.58),
				center + Vector2(-r * 0.42, r * 0.58),
			])
			canvas.draw_colored_polygon(hop, color * Color(1, 1, 1, 0.25))
			canvas.draw_polyline(PackedVector2Array([hop[0], hop[1], hop[2], hop[3], hop[0]]), color, 1.8, true)
			canvas.draw_line(center + Vector2(-r * 0.55, 0), center + Vector2(r * 0.55, 0), color, 1.6)
		"landing_pad":
			canvas.draw_arc(center, r * 0.78, 0.0, TAU, 18, color, 1.8, true)
			canvas.draw_line(center + Vector2(-r * 0.32, -r * 0.42), center + Vector2(-r * 0.32, r * 0.42), color, 2.0)
			canvas.draw_line(center + Vector2(r * 0.32, -r * 0.42), center + Vector2(r * 0.32, r * 0.42), color, 2.0)
			canvas.draw_line(center + Vector2(-r * 0.32, 0), center + Vector2(r * 0.32, 0), color, 2.0)
		"bulldoze":
			canvas.draw_rect(Rect2(center + Vector2(-r * 0.75, -r * 0.32), Vector2(r * 0.95, r * 0.68)), color * Color(1, 1, 1, 0.25), true)
			canvas.draw_rect(Rect2(center + Vector2(-r * 0.75, -r * 0.32), Vector2(r * 0.95, r * 0.68)), color, false, 1.8)
			canvas.draw_line(center + Vector2(r * 0.42, -r * 0.55), center + Vector2(r * 0.76, r * 0.55), color, 2.4, true)
		"demolish":
			canvas.draw_line(center + Vector2(-r * 0.58, -r * 0.58), center + Vector2(r * 0.58, r * 0.58), color, 2.4, true)
			canvas.draw_line(center + Vector2(r * 0.58, -r * 0.58), center + Vector2(-r * 0.58, r * 0.58), color, 2.4, true)
		"sun":
			canvas.draw_circle(center, r * 0.45, color)
			for k in range(8):
				var a := float(k) * TAU / 8.0
				canvas.draw_line(center + Vector2(cos(a), sin(a)) * (r * 0.62), center + Vector2(cos(a), sin(a)) * (r * 0.92), color, 1.6, true)
		"moon":
			canvas.draw_arc(center, r * 0.62, -PI * 0.35, PI * 1.15, 16, color, 2.4, true)
		_:
			canvas.draw_circle(center, r * 0.5, color)
