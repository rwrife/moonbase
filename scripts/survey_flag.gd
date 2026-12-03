class_name SurveyFlag
extends Node3D

## Vacuum-rigid 3D tripod crossbar pennant for persistent lunar survey markers.
## Geometry stays strictly within a single grid cell (<= +/-1.15 on X/Z) with no
## atmospheric wind sway; color and icon code come from SiteSurvey.FLAG_STYLES.

const MAST_HEIGHT := 1.56
const CROSSBAR_LENGTH := 0.72
const PENNANT_WIDTH := 0.64
const PENNANT_HEIGHT := 0.38

var flag_id := -1
var flag_kind := SiteSurvey.FLAG_NOTE
var flag_label := ""
var cell := Vector2i.ZERO

var silver_mat: StandardMaterial3D
var dark_mat: StandardMaterial3D
var white_mat: StandardMaterial3D
var gold_mat: StandardMaterial3D
var pennant_mat: StandardMaterial3D
var beacon_mat: StandardMaterial3D

var pennant_mesh: MeshInstance3D
var beacon_mesh: MeshInstance3D
var icon_front: Label3D
var icon_back: Label3D


func _init() -> void:
	_build_geometry()


func _build_geometry() -> void:
	silver_mat = _metal_material(Color(0.76, 0.79, 0.83), 0.38, 0.72)
	dark_mat = _metal_material(Color(0.18, 0.21, 0.25), 0.65, 0.35)
	white_mat = _metal_material(Color(0.92, 0.94, 0.96), 0.55, 0.08)
	gold_mat = _metal_material(Color(0.84, 0.66, 0.24), 0.34, 0.78)
	pennant_mat = _metal_material(Color(0.88, 0.90, 0.94), 0.52, 0.12)
	beacon_mat = StandardMaterial3D.new()
	beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beacon_mat.albedo_color = Color(0.88, 0.90, 0.94)

	# Anchoring collar and central tripod hub.
	_add_cylinder(Vector3(0.0, 0.05, 0.0), 0.055, 0.055, 0.10, dark_mat, "AnchorCollar")
	_add_cylinder(Vector3(0.0, 0.26, 0.0), 0.062, 0.055, 0.07, silver_mat, "TripodHub")
	_add_cylinder(Vector3(0.0, 0.42, 0.0), 0.036, 0.036, 0.14, gold_mat, "ThermalWrap")

	# Three splayed tripod legs with regolith foot pads at 120 deg intervals.
	var hub := Vector3(0.0, 0.25, 0.0)
	for i in range(3):
		var angle := float(i) * (TAU / 3.0) + PI / 6.0
		var foot := Vector3(cos(angle) * 0.28, 0.015, sin(angle) * 0.28)
		_add_strut(hub, foot, 0.015, silver_mat, "TripodLeg%d" % i)
		_add_cylinder(foot, 0.058, 0.068, 0.03, dark_mat, "FootPad%d" % i)

	# Telescoping vertical mast with clamp rings.
	_add_cylinder(Vector3(0.0, MAST_HEIGHT * 0.5, 0.0), 0.024, 0.028, MAST_HEIGHT, silver_mat, "Mast")
	for ring_y in [0.68, 1.12]:
		_add_cylinder(Vector3(0.0, ring_y, 0.0), 0.034, 0.034, 0.04, dark_mat, "ClampRing")

	# Night-readable reflector beacon cap on top of mast.
	beacon_mesh = _add_cylinder(
		Vector3(0.0, MAST_HEIGHT + 0.035, 0.0), 0.036, 0.030, 0.07, beacon_mat, "BeaconCap"
	)

	# Horizontal vacuum-rigid tension crossbar and diagonal brace.
	var bar_y := MAST_HEIGHT - 0.08
	var bar_start := Vector3(0.0, bar_y, 0.0)
	var bar_end := Vector3(CROSSBAR_LENGTH, bar_y, 0.0)
	_add_strut(bar_start, bar_end, 0.016, silver_mat, "Crossbar")
	_add_cylinder(bar_end, 0.024, 0.024, 0.04, dark_mat, "CrossbarFinial")
	_add_strut(Vector3(0.0, bar_y - 0.28, 0.0), Vector3(0.28, bar_y, 0.0), 0.011, silver_mat, "CrossbarBrace")

	# Rigid composite pennant suspended cleanly from the crossbar.
	var pennant_center := Vector3(0.05 + PENNANT_WIDTH * 0.5, bar_y - 0.02 - PENNANT_HEIGHT * 0.5, 0.0)
	pennant_mesh = _add_box(
		pennant_center,
		Vector3(PENNANT_WIDTH, PENNANT_HEIGHT, 0.022),
		pennant_mat,
		"Pennant"
	)
	_add_box(
		Vector3(pennant_center.x, bar_y - 0.045, 0.0),
		Vector3(PENNANT_WIDTH + 0.004, 0.048, 0.026),
		white_mat,
		"HeaderBand"
	)

	# Dual-sided icon code labels so the flag reads from every orbit angle.
	icon_front = _make_icon_label(Vector3(pennant_center.x, pennant_center.y - 0.02, 0.014), 0.0)
	icon_front.name = "IconFront"
	add_child(icon_front)
	icon_back = _make_icon_label(Vector3(pennant_center.x, pennant_center.y - 0.02, -0.014), PI)
	icon_back.name = "IconBack"
	add_child(icon_back)


func configure(entry: Dictionary) -> void:
	flag_id = int(entry.get("id", -1))
	flag_kind = str(entry.get("kind", SiteSurvey.FLAG_NOTE))
	flag_label = str(entry.get("label", ""))
	if entry.has("cell") and entry["cell"] is Vector2i:
		cell = entry["cell"]
	var style := SiteSurvey.flag_style(flag_kind)
	var accent: Color = style.get("color", Color(0.88, 0.90, 0.94))
	var icon_text := str(style.get("icon", "NOTE"))
	pennant_mat.albedo_color = accent
	beacon_mat.albedo_color = accent.lightened(0.25)
	var ink := Color(0.08, 0.11, 0.15) if accent.get_luminance() > 0.45 else Color(0.96, 0.98, 1.0)
	for lbl in [icon_front, icon_back]:
		lbl.text = icon_text
		lbl.modulate = ink
	name = "SurveyFlag_%d" % flag_id if flag_id >= 0 else "SurveyFlag"


func _metal_material(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	return mat


func _add_box(at: Vector3, size: Vector3, material: Material, node_name: String) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var inst := MeshInstance3D.new()
	inst.name = node_name
	inst.mesh = mesh
	inst.material_override = material
	inst.position = at
	add_child(inst)
	return inst


func _add_cylinder(at: Vector3, top_r: float, bottom_r: float, height: float,
		material: Material, node_name: String) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_r
	mesh.bottom_radius = bottom_r
	mesh.height = height
	mesh.radial_segments = 16
	var inst := MeshInstance3D.new()
	inst.name = node_name
	inst.mesh = mesh
	inst.material_override = material
	inst.position = at
	add_child(inst)
	return inst


func _add_strut(a: Vector3, b: Vector3, radius: float, material: Material, node_name: String) -> MeshInstance3D:
	var diff := b - a
	var length := diff.length()
	var inst := _add_cylinder((a + b) * 0.5, radius, radius, maxf(length, 0.001), material, node_name)
	var dir := diff.normalized()
	if absf(dir.dot(Vector3.UP)) > 0.999:
		return inst
	var axis := Vector3.UP.cross(dir).normalized()
	var angle := acos(clampf(Vector3.UP.dot(dir), -1.0, 1.0))
	inst.basis = Basis(axis, angle)
	return inst


func _make_icon_label(at: Vector3, yaw: float) -> Label3D:
	var label := Label3D.new()
	label.font_size = 34
	label.pixel_size = 0.0042
	label.position = at
	label.rotation = Vector3(0.0, yaw, 0.0)
	label.outline_size = 0
	return label
