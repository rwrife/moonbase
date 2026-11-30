class_name SiteSurvey
extends RefCounted

## Hand-authored immovable landmarks inside the surveyed site. Positions are world
## units on the XZ plane; radii are world units. Bulldozers cannot clear these.

const CELL_SIZE := 2.3
const DEFAULT_SURVEY_SEED := 19690720
const STARTER_SURVEY_RADIUS := 3
const BASE_LAB_PROSPECT_RADIUS := 5

const FLAG_ICE := "ice"
const FLAG_ILMENITE := "ilmenite"
const FLAG_HELIUM3 := "helium3"
const FLAG_LANDMARK := "landmark"
const FLAG_NOTE := "note"
const VALID_FLAG_KINDS: Array[String] = [
	FLAG_ICE, FLAG_ILMENITE, FLAG_HELIUM3, FLAG_LANDMARK, FLAG_NOTE
]
const FLAG_STYLES: Dictionary = {
	FLAG_ICE: {
		"label": "Water Ice",
		"icon": "ICE",
		"color": Color(0.32, 0.78, 0.92),
	},
	FLAG_ILMENITE: {
		"label": "Ilmenite / O2",
		"icon": "TiO2",
		"color": Color(0.86, 0.62, 0.28),
	},
	FLAG_HELIUM3: {
		"label": "Helium-3",
		"icon": "He3",
		"color": Color(0.68, 0.48, 0.94),
	},
	FLAG_LANDMARK: {
		"label": "Landmark",
		"icon": "LMK",
		"color": Color(0.92, 0.84, 0.34),
	},
	FLAG_NOTE: {
		"label": "Survey Note",
		"icon": "NOTE",
		"color": Color(0.88, 0.90, 0.94),
	},
}

const LANDMARK_CRATERS: Array[Vector3] = [
	Vector3(14.2, -13.6, 5.4),
	Vector3(-16.4, 15.4, 4.0),
	Vector3(19.4, 8.6, 3.1),
]
const BOULDERS: Array[Vector3] = [
	Vector3(9.5, 7.2, 1.05),
	Vector3(-11.2, -11.9, 1.3),
	Vector3(4.9, 18.1, 0.95),
	Vector3(20.4, -2.0, 1.15),
	Vector3(-13.6, 4.4, 0.85),
	Vector3(-4.3, -16.4, 1.2),
	Vector3(-21.0, -4.9, 1.0),
]


static func blocked_cells(radius: int) -> Dictionary:
	var result := {}
	for x in range(-radius, radius + 1):
		for y in range(-radius, radius + 1):
			var cell := Vector2i(x, y)
			var reason := feature_at(cell)
			if not reason.is_empty():
				result[cell] = reason
	return result


static func feature_at(cell: Vector2i) -> String:
	var center := Vector2(cell.x, cell.y) * CELL_SIZE
	for crater in LANDMARK_CRATERS:
		if center.distance_to(Vector2(crater.x, crater.y)) < crater.z * 1.05:
			return "crater"
	for boulder in BOULDERS:
		if center.distance_to(Vector2(boulder.x, boulder.y)) < boulder.z + CELL_SIZE * 0.45:
			return "boulder"
	return ""


## Returns the pre-surveyed starter zone around the origin (Chebyshev radius R = 3).
static func starter_surveyed_cells(map_radius: int, starter_radius: int = STARTER_SURVEY_RADIUS) -> Dictionary:
	var result := {}
	var r := mini(maxi(starter_radius, 0), map_radius)
	for x in range(-r, r + 1):
		for y in range(-r, r + 1):
			result[Vector2i(x, y)] = true
	return result


## Returns all in-bounds cells within Euclidean radius of center in deterministic sorted order.
static func cells_in_radius(center: Vector2i, radius: int, map_radius: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if radius <= 0:
		return result
	var r_sq := float(radius * radius) + 0.001
	var min_x := maxi(-map_radius, center.x - radius)
	var max_x := mini(map_radius, center.x + radius)
	var min_y := maxi(-map_radius, center.y - radius)
	var max_y := mini(map_radius, center.y + radius)
	for x in range(min_x, max_x + 1):
		for y in range(min_y, max_y + 1):
			var dx := float(x - center.x)
			var dy := float(y - center.y)
			if dx * dx + dy * dy <= r_sq:
				result.append(Vector2i(x, y))
	return result


static func is_starter_ice_strip(cell: Vector2i, map_radius: int) -> bool:
	return (
		absi(cell.x) <= map_radius
		and absi(cell.y) <= map_radius
		and cell.x <= -3
		and cell.y >= -4
		and cell.y <= 4
	)


static func is_valid_flag_kind(kind: String) -> bool:
	return kind in VALID_FLAG_KINDS


static func flag_style(kind: String) -> Dictionary:
	return FLAG_STYLES.get(kind, FLAG_STYLES[FLAG_NOTE])


## Generates a deterministic seeded subsurface resource map for all in-bounds cells.
## Each entry includes: ice, ice_grade, ilmenite_pct, helium3_ppb, has_helium3,
## landmark, scenic_landmark, and primary_resource.
static func generate_subsurface_map(map_radius: int, survey_seed: int = DEFAULT_SURVEY_SEED) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = survey_seed

	var ice_pockets: Array[Vector3] = []
	for _i in range(3):
		var px := float(rng.randi_range(-map_radius + 1, map_radius - 1))
		var py := float(rng.randi_range(-map_radius + 1, map_radius - 1))
		# Keep seeded secondary ice pockets away from starter center (0,0)
		if Vector2(px, py).length() < 4.5:
			px = float(map_radius - 3) if px >= 0.0 else float(-map_radius + 3)
			py = float(map_radius - 3) if py >= 0.0 else float(-map_radius + 3)
		ice_pockets.append(Vector3(px, py, rng.randf_range(1.6, 2.4)))

	var ilmenite_pockets: Array[Vector3] = []
	for _i in range(4):
		var px := float(rng.randi_range(-map_radius + 1, map_radius - 1))
		var py := float(rng.randi_range(-map_radius + 1, map_radius - 1))
		ilmenite_pockets.append(Vector3(px, py, rng.randf_range(2.2, 3.4)))

	var he3_pockets: Array[Vector3] = []
	for _i in range(3):
		var px := float(rng.randi_range(-map_radius + 1, map_radius - 1))
		var py := float(rng.randi_range(-map_radius + 1, map_radius - 1))
		if Vector2(px, py).length() < 4.5:
			px = float(map_radius - 2) if px >= 0.0 else float(-map_radius + 2)
		he3_pockets.append(Vector3(px, py, rng.randf_range(1.8, 2.6)))

	var result := {}
	for x in range(-map_radius, map_radius + 1):
		for y in range(-map_radius, map_radius + 1):
			var cell := Vector2i(x, y)
			var pos := Vector2(float(x), float(y))
			var tile_noise := _tile_unit_noise(survey_seed, x, y)
			var tile_noise_b := _tile_unit_noise(survey_seed ^ 0x5bd1e995, x * 3 + 17, y * 5 - 11)
			var feature := feature_at(cell)
			var scenic := _scenic_landmark_at(cell, feature)

			var ice_strength := 0.0
			if is_starter_ice_strip(cell, map_radius):
				ice_strength = clampf(0.68 + tile_noise * 0.28, 0.65, 1.0)
			for pocket in ice_pockets:
				var dist := pos.distance_to(Vector2(pocket.x, pocket.y))
				if dist <= pocket.z:
					var falloff := 1.0 - (dist / maxf(pocket.z, 0.001))
					ice_strength = maxf(ice_strength, clampf(0.45 + falloff * 0.50 + tile_noise * 0.12, 0.0, 1.0))
			var has_ice := ice_strength >= 0.50 and feature.is_empty()

			var ilmenite_pct := 1.5 + tile_noise * 3.5
			for pocket in ilmenite_pockets:
				var dist := pos.distance_to(Vector2(pocket.x, pocket.y))
				if dist <= pocket.z:
					var falloff := 1.0 - (dist / maxf(pocket.z, 0.001))
					ilmenite_pct += falloff * 8.5
			ilmenite_pct = snappedf(clampf(ilmenite_pct, 1.0, 14.5), 0.1)

			var he3_ppb := 1.0 + tile_noise_b * 4.0
			for pocket in he3_pockets:
				var dist := pos.distance_to(Vector2(pocket.x, pocket.y))
				if dist <= pocket.z:
					var falloff := 1.0 - (dist / maxf(pocket.z, 0.001))
					he3_ppb += falloff * 22.0
			he3_ppb = snappedf(clampf(he3_ppb, 0.5, 30.0), 0.1)
			var has_he3 := he3_ppb >= 15.0 and feature.is_empty()

			var landmark := feature if not feature.is_empty() else scenic
			var primary := "none"
			if has_ice:
				primary = FLAG_ICE
			elif has_he3:
				primary = FLAG_HELIUM3
			elif not scenic.is_empty():
				primary = FLAG_LANDMARK
			elif ilmenite_pct >= 9.0 and feature.is_empty():
				primary = FLAG_ILMENITE
			elif not feature.is_empty():
				primary = FLAG_LANDMARK

			result[cell] = {
				"ice": has_ice,
				"ice_grade": snappedf(ice_strength if has_ice else 0.0, 0.01),
				"ilmenite_pct": ilmenite_pct,
				"helium3_ppb": he3_ppb,
				"has_helium3": has_he3,
				"landmark": landmark,
				"scenic_landmark": not scenic.is_empty(),
				"primary_resource": primary,
			}
	return result


static func _scenic_landmark_at(cell: Vector2i, feature: String) -> String:
	if not feature.is_empty():
		return ""
	var center := Vector2(cell.x, cell.y) * CELL_SIZE
	for crater in LANDMARK_CRATERS:
		var dist := center.distance_to(Vector2(crater.x, crater.y))
		if dist >= crater.z * 1.05 and dist <= crater.z * 1.32:
			return "crater_overlook"
	return ""


static func _tile_unit_noise(seed_val: int, x: int, y: int) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = (seed_val * 73856093) ^ (x * 19349663) ^ (y * 83492791)
	rng.randf()
	return rng.randf()
