class_name SiteSurvey
extends RefCounted

## Hand-authored immovable landmarks inside the surveyed site. Positions are world
## units on the XZ plane; radii are world units. Bulldozers cannot clear these.

const CELL_SIZE := 2.3
const DEFAULT_SURVEY_SEED := 19690720
const STARTER_SURVEY_RADIUS := 3
const BASE_LAB_PROSPECT_RADIUS := 5
const MAX_BUILDABLE_SLOPE_DEG := 18.0
const SUNLIT_RIDGE_THRESHOLD := 1.15

const SITE_POLAR_CRATER_RIM := "polar_crater_rim"
const SITE_MARE_TRANQUILLITATIS := "mare_tranquillitatis"
const SITE_LAVA_TUBE_SKYLIGHT := "lava_tube_skylight"
const DEFAULT_SITE_ID := SITE_POLAR_CRATER_RIM
const VALID_SITE_IDS: Array[String] = [
	SITE_POLAR_CRATER_RIM,
	SITE_MARE_TRANQUILLITATIS,
	SITE_LAVA_TUBE_SKYLIGHT,
]

## Strategic lunar site definitions. Values are explicit gameplay abstractions
## inspired by real lunar environments rather than flight-grade ephemeris models.
const SITE_PROFILES: Dictionary = {
	SITE_POLAR_CRATER_RIM: {
		"id": SITE_POLAR_CRATER_RIM,
		"name": "Polar Crater Rim",
		"inspiration": "South Polar Shackleton-like crater rim (gameplay abstraction)",
		"summary": "Extended polar daylight, sunlit rim ridges, and abundant near-surface ice pockets; moderate rim slopes and exposed surface hazards.",
		"cycle_days": 30,
		"daylight_days": 24,
		"solar_base_scale": 1.0,
		"ridge_bonus": 0.25,
		"ice_pocket_count": 3,
		"has_starter_ice_strip": true,
		"starter_ice_reserve": 1200.0,
		"base_ice_reserve": 1200.0,
		"base_ore_reserve": 400.0,
		"ilmenite_bonus": 0.0,
		"he3_bonus": 0.0,
		"he3_pocket_count": 3,
		"slope_scale": 1.0,
		"has_lava_tube_shelter": false,
		"shelter_heat_scale": 0.65,
		"radiation_multiplier": 1.0,
		"hauling_distance_factor": 1.0,
	},
	SITE_MARE_TRANQUILLITATIS: {
		"id": SITE_MARE_TRANQUILLITATIS,
		"name": "Mare Tranquillitatis Basalt Plain",
		"inspiration": "Equatorial mare basalt plain (gameplay abstraction)",
		"summary": "Flat, easy-to-build terrain with rich ilmenite and Helium-3 deposits and strong overhead sun, offset by long lunar nights and scarce water ice.",
		"cycle_days": 30,
		"daylight_days": 16,
		"solar_base_scale": 1.15,
		"ridge_bonus": 0.10,
		"ice_pocket_count": 1,
		"has_starter_ice_strip": false,
		"starter_ice_reserve": 120.0,
		"base_ice_reserve": 260.0,
		"base_ore_reserve": 640.0,
		"ilmenite_bonus": 6.0,
		"he3_bonus": 9.0,
		"he3_pocket_count": 5,
		"slope_scale": 0.45,
		"has_lava_tube_shelter": false,
		"shelter_heat_scale": 0.65,
		"radiation_multiplier": 1.2,
		"hauling_distance_factor": 0.85,
	},
	SITE_LAVA_TUBE_SKYLIGHT: {
		"id": SITE_LAVA_TUBE_SKYLIGHT,
		"name": "Lava Tube Skylight",
		"inspiration": "Lunar mare pit skylight and subsurface lava tube (gameplay abstraction)",
		"summary": "Natural basalt rock canopy shelters modules from solar flares, meteoroids, dust, and extreme cold, at the cost of steeper rim slopes and zero sunlight inside the tube.",
		"cycle_days": 30,
		"daylight_days": 20,
		"solar_base_scale": 0.90,
		"ridge_bonus": 0.22,
		"ice_pocket_count": 2,
		"has_starter_ice_strip": false,
		"starter_ice_reserve": 400.0,
		"base_ice_reserve": 500.0,
		"base_ore_reserve": 420.0,
		"ilmenite_bonus": 2.0,
		"he3_bonus": 3.0,
		"he3_pocket_count": 3,
		"slope_scale": 1.45,
		"has_lava_tube_shelter": true,
		"shelter_heat_scale": 0.65,
		"radiation_multiplier": 0.85,
		"hauling_distance_factor": 1.2,
	},
}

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


static func is_valid_site(site_id: String) -> bool:
	return site_id in VALID_SITE_IDS


static func canonical_site_id(site_id: String) -> String:
	return site_id if is_valid_site(site_id) else DEFAULT_SITE_ID


static func valid_site_ids() -> Array[String]:
	return VALID_SITE_IDS.duplicate()


static func site_profile(site_id: String = DEFAULT_SITE_ID) -> Dictionary:
	var canonical := canonical_site_id(site_id)
	return (SITE_PROFILES[canonical] as Dictionary).duplicate(true)


## Stable, renderer-independent grid <-> world XZ coordinate transforms.
static func cell_to_world_xz(cell: Vector2i) -> Vector2:
	return Vector2(float(cell.x) * CELL_SIZE, float(cell.y) * CELL_SIZE)


static func world_xz_to_cell(world_xz: Vector2) -> Vector2i:
	return Vector2i(int(round(world_xz.x / CELL_SIZE)), int(round(world_xz.y / CELL_SIZE)))


static func is_starter_clearing(cell: Vector2i) -> bool:
	return absi(cell.x) <= 3 and absi(cell.y) <= 2


static func is_valid_flag_kind(kind: String) -> bool:
	return kind in VALID_FLAG_KINDS


static func flag_style(kind: String) -> Dictionary:
	return FLAG_STYLES.get(kind, FLAG_STYLES[FLAG_NOTE])


## Generates a deterministic seeded subsurface resource and strategic terrain map
## for all in-bounds cells of the selected lunar site.
## Each entry includes: site_id, ice, ice_grade, ice_reserve_max, ore_reserve_max,
## ilmenite_pct, helium3_ppb, has_helium3, slope_deg, buildable_slope,
## sunlight_factor, sunlit_ridge, sheltered, landmark, scenic_landmark, and primary_resource.
static func generate_subsurface_map(
		map_radius: int,
		survey_seed: int = DEFAULT_SURVEY_SEED,
		site_id: String = DEFAULT_SITE_ID
) -> Dictionary:
	var canonical_site := canonical_site_id(site_id)
	var profile: Dictionary = SITE_PROFILES[canonical_site]
	var site_salt := _site_seed_salt(canonical_site)
	var rng := RandomNumberGenerator.new()
	rng.seed = survey_seed ^ site_salt

	var ice_pocket_count := int(profile.get("ice_pocket_count", 3))
	var ice_pockets: Array[Vector3] = []
	for _i in range(ice_pocket_count):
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

	var he3_pocket_count := int(profile.get("he3_pocket_count", 3))
	var he3_pockets: Array[Vector3] = []
	for _i in range(he3_pocket_count):
		var px := float(rng.randi_range(-map_radius + 1, map_radius - 1))
		var py := float(rng.randi_range(-map_radius + 1, map_radius - 1))
		if Vector2(px, py).length() < 4.5:
			px = float(map_radius - 2) if px >= 0.0 else float(-map_radius + 2)
		he3_pockets.append(Vector3(px, py, rng.randf_range(1.8, 2.6)))

	# Deterministic sunlit ridges (high-elevation rim segments) and steep slope pockets.
	var ridge_pockets: Array[Vector3] = []
	for _i in range(2):
		var rx := float(rng.randi_range(-map_radius + 2, map_radius - 2))
		var ry := float(rng.randi_range(-map_radius + 2, map_radius - 2))
		if Vector2(rx, ry).length() < 4.0:
			rx = float(map_radius - 3) if rx >= 0.0 else float(-map_radius + 3)
			ry = float(map_radius - 4) if ry >= 0.0 else float(-map_radius + 4)
		ridge_pockets.append(Vector3(rx, ry, rng.randf_range(2.0, 3.0)))

	var steep_pockets: Array[Vector3] = []
	for _i in range(3):
		var sx := float(rng.randi_range(-map_radius + 1, map_radius - 1))
		var sy := float(rng.randi_range(-map_radius + 1, map_radius - 1))
		if Vector2(sx, sy).length() < 4.5 or (sx >= 3.0 and sy >= 3.0):
			sx = float(-map_radius + 2) if sx >= 0.0 else float(map_radius - 2)
			sy = float(-map_radius + 2)
		steep_pockets.append(Vector3(sx, sy, rng.randf_range(1.5, 2.5)))

	var has_lava_tube := bool(profile.get("has_lava_tube_shelter", false))
	var tube_pockets: Array[Vector3] = []
	if has_lava_tube:
		# Anchor cavern directly east of starter outpost so players can immediately build into shelter.
		tube_pockets.append(Vector3(3.5, 0.0, 2.2))
		var tx := float(rng.randi_range(-map_radius + 2, map_radius - 2))
		var ty := float(rng.randi_range(-map_radius + 2, map_radius - 2))
		if Vector2(tx, ty).length() < 5.0:
			tx = float(-map_radius + 3)
			ty = float(map_radius - 3)
		tube_pockets.append(Vector3(tx, ty, 2.1))

	var has_starter_strip := bool(profile.get("has_starter_ice_strip", true))
	var starter_ice_reserve := float(profile.get("starter_ice_reserve", 240.0))
	var base_ice_reserve := float(profile.get("base_ice_reserve", 220.0))
	var base_ore_reserve := float(profile.get("base_ore_reserve", 180.0))
	var ilmenite_bonus := float(profile.get("ilmenite_bonus", 0.0))
	var he3_bonus := float(profile.get("he3_bonus", 0.0))
	var slope_scale := float(profile.get("slope_scale", 1.0))
	var ridge_bonus := float(profile.get("ridge_bonus", 0.25))

	var result := {}
	for x in range(-map_radius, map_radius + 1):
		for y in range(-map_radius, map_radius + 1):
			var cell := Vector2i(x, y)
			var pos := Vector2(float(x), float(y))
			var tile_noise := _tile_unit_noise(survey_seed ^ site_salt, x, y)
			var tile_noise_b := _tile_unit_noise((survey_seed ^ site_salt) ^ 0x5bd1e995, x * 3 + 17, y * 5 - 11)
			var tile_noise_c := _tile_unit_noise((survey_seed ^ site_salt) ^ 0x27d4eb2d, x * 7 - 13, y * 11 + 5)
			var feature := feature_at(cell)
			var scenic := _scenic_landmark_at(cell, feature)
			var in_starter_clearing := is_starter_clearing(cell)

			# Lava-tube shelter footprint (never covers starter solar/landing pad or immovable landmarks).
			var sheltered := false
			if has_lava_tube and feature.is_empty() and cell != Vector2i(0, 1) and cell != Vector2i(0, -2) and cell != Vector2i(-3, 0):
				for tp in tube_pockets:
					if pos.distance_to(Vector2(tp.x, tp.y)) <= tp.z:
						sheltered = true
						break

			# Slope calculation (starter clearing and sheltered cavern floor remain buildable).
			var raw_slope := (2.0 + tile_noise_c * 9.5) * slope_scale
			for sp in steep_pockets:
				var sdist := pos.distance_to(Vector2(sp.x, sp.y))
				if sdist <= sp.z:
					var sfalloff := 1.0 - (sdist / maxf(sp.z, 0.001))
					raw_slope += (8.0 + sfalloff * 14.0) * slope_scale
			if in_starter_clearing or sheltered:
				raw_slope = minf(raw_slope, 8.5)
			var slope_deg := snappedf(clampf(raw_slope, 0.5, 35.0), 0.1)
			var buildable_slope := slope_deg < MAX_BUILDABLE_SLOPE_DEG

			# Sunlight factor (0.0 inside lava tubes; 1.0 on starter solar cell; boosted on sunlit ridges).
			var sunlight_factor := 1.0
			if sheltered:
				sunlight_factor = 0.0
			elif not in_starter_clearing:
				var ridge_boost := 0.0
				for rp in ridge_pockets:
					var rdist := pos.distance_to(Vector2(rp.x, rp.y))
					if rdist <= rp.z:
						var rfalloff := 1.0 - (rdist / maxf(rp.z, 0.001))
						ridge_boost = maxf(ridge_boost, rfalloff * ridge_bonus)
				sunlight_factor = snappedf(clampf(0.95 + tile_noise * 0.10 + ridge_boost, 0.70, 1.30), 0.01)
			var sunlit_ridge := not sheltered and sunlight_factor >= SUNLIT_RIDGE_THRESHOLD

			# Ice deposits & finite reserves.
			var ice_strength := 0.0
			var is_starter_ice_pad := (cell == Vector2i(-3, 0))
			if has_starter_strip and is_starter_ice_strip(cell, map_radius):
				ice_strength = clampf(0.68 + tile_noise * 0.28, 0.65, 1.0)
			elif is_starter_ice_pad:
				ice_strength = clampf(0.60 + tile_noise * 0.18, 0.58, 0.85)
			for pocket in ice_pockets:
				var dist := pos.distance_to(Vector2(pocket.x, pocket.y))
				if dist <= pocket.z:
					var falloff := 1.0 - (dist / maxf(pocket.z, 0.001))
					ice_strength = maxf(ice_strength, clampf(0.45 + falloff * 0.50 + tile_noise * 0.12, 0.0, 1.0))
			var has_ice := ice_strength >= 0.50 and feature.is_empty()
			var ice_reserve_max := 0.0
			if has_ice:
				if is_starter_ice_pad and not has_starter_strip:
					ice_reserve_max = starter_ice_reserve
				else:
					ice_reserve_max = snappedf(base_ice_reserve * (0.75 + ice_strength * 0.50), 1.0)

			# Ilmenite & Helium-3 mineral variation + finite ore reserves.
			var ilmenite_pct := 1.5 + tile_noise * 3.5 + ilmenite_bonus
			for pocket in ilmenite_pockets:
				var dist := pos.distance_to(Vector2(pocket.x, pocket.y))
				if dist <= pocket.z:
					var falloff := 1.0 - (dist / maxf(pocket.z, 0.001))
					ilmenite_pct += falloff * 8.5
			ilmenite_pct = snappedf(clampf(ilmenite_pct, 1.0, 22.0), 0.1)

			var he3_ppb := 1.0 + tile_noise_b * 4.0 + he3_bonus
			for pocket in he3_pockets:
				var dist := pos.distance_to(Vector2(pocket.x, pocket.y))
				if dist <= pocket.z:
					var falloff := 1.0 - (dist / maxf(pocket.z, 0.001))
					he3_ppb += falloff * 22.0
			he3_ppb = snappedf(clampf(he3_ppb, 0.5, 42.0), 0.1)
			var has_he3 := he3_ppb >= 15.0 and feature.is_empty()

			var ore_reserve_max := 0.0
			if feature.is_empty():
				var richness := 0.8 + (ilmenite_pct / 22.0) * 0.5 + tile_noise_b * 0.2
				ore_reserve_max = snappedf(base_ore_reserve * richness, 1.0)

			var landmark := feature if not feature.is_empty() else scenic
			if landmark.is_empty() and sheltered:
				landmark = "lava_tube_shelter"
			var primary := "none"
			if has_ice:
				primary = FLAG_ICE
			elif has_he3:
				primary = FLAG_HELIUM3
			elif not scenic.is_empty() or sheltered:
				primary = FLAG_LANDMARK
			elif ilmenite_pct >= 9.0 and feature.is_empty():
				primary = FLAG_ILMENITE
			elif not feature.is_empty():
				primary = FLAG_LANDMARK

			result[cell] = {
				"site_id": canonical_site,
				"ice": has_ice,
				"ice_grade": snappedf(ice_strength if has_ice else 0.0, 0.01),
				"ice_reserve_max": ice_reserve_max,
				"ore_reserve_max": ore_reserve_max,
				"ilmenite_pct": ilmenite_pct,
				"helium3_ppb": he3_ppb,
				"has_helium3": has_he3,
				"slope_deg": slope_deg,
				"buildable_slope": buildable_slope,
				"sunlight_factor": sunlight_factor,
				"sunlit_ridge": sunlit_ridge,
				"sheltered": sheltered,
				"landmark": landmark,
				"scenic_landmark": not scenic.is_empty(),
				"primary_resource": primary,
			}
	return result


## Convenience renderer-independent resource query for a single cell.
static func resources_at(
		survey_seed: int,
		cell: Vector2i,
		map_radius: int = 10,
		site_id: String = DEFAULT_SITE_ID
) -> Dictionary:
	if absi(cell.x) > map_radius or absi(cell.y) > map_radius:
		return {}
	var full_map := generate_subsurface_map(map_radius, survey_seed, site_id)
	return (full_map.get(cell, {}) as Dictionary).duplicate(true)


## Deterministic aggregate metrics for comparing sites in tests and site-selection UI.
static func site_summary_stats(
		map_radius: int,
		survey_seed: int = DEFAULT_SURVEY_SEED,
		site_id: String = DEFAULT_SITE_ID
) -> Dictionary:
	var canonical_site := canonical_site_id(site_id)
	var profile: Dictionary = SITE_PROFILES[canonical_site]
	var data := generate_subsurface_map(map_radius, survey_seed, canonical_site)
	var total_cells := data.size()
	var ice_cells := 0
	var ridge_cells := 0
	var sheltered_cells := 0
	var steep_cells := 0
	var ilmenite_sum := 0.0
	var he3_sum := 0.0
	for cell: Vector2i in data:
		var entry: Dictionary = data[cell]
		if bool(entry.get("ice", false)):
			ice_cells += 1
		if bool(entry.get("sunlit_ridge", false)):
			ridge_cells += 1
		if bool(entry.get("sheltered", false)):
			sheltered_cells += 1
		if not bool(entry.get("buildable_slope", true)):
			steep_cells += 1
		ilmenite_sum += float(entry.get("ilmenite_pct", 0.0))
		he3_sum += float(entry.get("helium3_ppb", 0.0))
	var denom := maxf(1.0, float(total_cells))
	return {
		"site_id": canonical_site,
		"name": str(profile.get("name", canonical_site)),
		"daylight_days": int(profile.get("daylight_days", 24)),
		"cycle_days": int(profile.get("cycle_days", 30)),
		"solar_base_scale": float(profile.get("solar_base_scale", 1.0)),
		"ice_cells": ice_cells,
		"sunlit_ridge_cells": ridge_cells,
		"sheltered_cells": sheltered_cells,
		"steep_slope_cells": steep_cells,
		"mean_ilmenite_pct": snappedf(ilmenite_sum / denom, 0.01),
		"mean_helium3_ppb": snappedf(he3_sum / denom, 0.01),
	}


static func _site_seed_salt(canonical_site: String) -> int:
	match canonical_site:
		SITE_POLAR_CRATER_RIM:
			return 0
		SITE_MARE_TRANQUILLITATIS:
			return 0x1a2b3c4d
		SITE_LAVA_TUBE_SKYLIGHT:
			return 0x5e6f7a8b
	return 0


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
