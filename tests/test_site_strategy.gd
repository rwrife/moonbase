extends SceneTree

var failures := 0


func _init() -> void:
	test_multi_site_strategic_tradeoffs()
	test_coordinate_transforms_and_queries()
	test_sunlit_ridges_and_lava_tube_shelter()
	test_slope_and_exhausted_deposit_rejections()
	test_determinism_and_save_load_roundtrip()
	if failures == 0:
		print("PASS: multi-site strategic terrain, slopes, sunlit ridges, lava-tube shelter, deposit depletion and save/load")
	quit(failures)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _find_first_cell(sim: ColonySimulation, predicate: Callable) -> Vector2i:
	for x in range(-ColonySimulation.MAP_RADIUS, ColonySimulation.MAP_RADIUS + 1):
		for y in range(-ColonySimulation.MAP_RADIUS, ColonySimulation.MAP_RADIUS + 1):
			var cell := Vector2i(x, y)
			if predicate.call(cell):
				return cell
	return Vector2i(999, 999)


func test_multi_site_strategic_tradeoffs() -> void:
	var polar := SiteSurvey.site_summary_stats(ColonySimulation.MAP_RADIUS, 202612, SiteSurvey.SITE_POLAR_CRATER_RIM)
	var mare := SiteSurvey.site_summary_stats(ColonySimulation.MAP_RADIUS, 202612, SiteSurvey.SITE_MARE_TRANQUILLITATIS)
	var tube := SiteSurvey.site_summary_stats(ColonySimulation.MAP_RADIUS, 202612, SiteSurvey.SITE_LAVA_TUBE_SKYLIGHT)

	check(SiteSurvey.valid_site_ids().size() >= 3, "At least three strategic lunar sites must be defined")
	check(int(polar["daylight_days"]) > int(tube["daylight_days"]) and int(tube["daylight_days"]) > int(mare["daylight_days"]),
		"Polar rim must have longest daylight, lava tube intermediate, equatorial mare shortest")
	check(int(polar["ice_cells"]) > int(mare["ice_cells"]),
		"Polar crater rim must offer substantially more water-ice cells than Mare Tranquillitatis")
	check(float(mare["mean_ilmenite_pct"]) > float(polar["mean_ilmenite_pct"]) + 3.0,
		"Mare Tranquillitatis must have richer ilmenite concentrations than Polar Crater Rim")
	check(float(mare["mean_helium3_ppb"]) > float(polar["mean_helium3_ppb"]) + 5.0,
		"Mare Tranquillitatis must have richer Helium-3 concentrations than Polar Crater Rim")
	check(int(tube["sheltered_cells"]) > 0 and int(polar["sheltered_cells"]) == 0 and int(mare["sheltered_cells"]) == 0,
		"Only Lava Tube Skylight must provide natural lava-tube shelter tiles")
	check(int(tube["steep_slope_cells"]) > int(mare["steep_slope_cells"]),
		"Lava Tube Skylight must have more steep unbuildable slope tiles than flat Mare Tranquillitatis")

	# Verify runtime day/night cycle and solar scaling differ across sites.
	var sim_polar := ColonySimulation.new()
	sim_polar.reset(1972, "", 202612, SiteSurvey.SITE_POLAR_CRATER_RIM)
	var sim_mare := ColonySimulation.new()
	sim_mare.reset(1972, "", 202612, SiteSurvey.SITE_MARE_TRANQUILLITATIS)

	check(sim_mare.totals("power").x > sim_polar.totals("power").x,
		"Mare Tranquillitatis overhead sun must produce higher daytime solar output than Polar Rim")
	check(sim_polar.ice_remaining_at(Vector2i(-3, 0)) > sim_mare.ice_remaining_at(Vector2i(-3, 0)) * 4.0,
		"Mare Tranquillitatis starter ice pad must hold a much smaller shallow reserve than Polar Rim")

	sim_polar.day = 18
	sim_mare.day = 18
	check(not sim_polar.is_night() and sim_mare.is_night(),
		"Day 18 must still be daylight on Polar Crater Rim but already night on Mare Tranquillitatis")


func test_coordinate_transforms_and_queries() -> void:
	for cell in [Vector2i(0, 0), Vector2i(-3, 4), Vector2i(7, -8), Vector2i(-10, 10)]:
		var world_xz := SiteSurvey.cell_to_world_xz(cell)
		var back := SiteSurvey.world_xz_to_cell(world_xz)
		check(back == cell, "Coordinate transform must round-trip cell %s" % str(cell))

	var sim := ColonySimulation.new()
	sim.reset(555, "", 555, SiteSurvey.SITE_LAVA_TUBE_SKYLIGHT)
	var sample_cell := Vector2i(3, 0)
	var direct := SiteSurvey.resources_at(555, sample_cell, ColonySimulation.MAP_RADIUS, SiteSurvey.SITE_LAVA_TUBE_SKYLIGHT)
	var sim_raw := sim.raw_subsurface_at(sample_cell)
	check(bool(direct.get("sheltered", false)) == bool(sim_raw.get("sheltered", false)),
		"SiteSurvey.resources_at must match ColonySimulation subsurface shelter state")
	check(is_equal_approx(float(direct.get("ilmenite_pct", -1.0)), float(sim_raw.get("ilmenite_pct", -2.0))),
		"SiteSurvey.resources_at must match ColonySimulation ilmenite query")


func test_sunlit_ridges_and_lava_tube_shelter() -> void:
	# 1. Sunlit ridge bonus on Polar Crater Rim.
	var polar := ColonySimulation.new()
	polar.reset(1972, "", 19690720, SiteSurvey.SITE_POLAR_CRATER_RIM)
	var ridge_cell := _find_first_cell(polar, func(c: Vector2i) -> bool:
		var t := polar.terrain_at(c)
		return (
			bool(t.get("sunlit_ridge", false))
			and bool(t.get("buildable_slope", false))
			and not polar.blocked.has(c)
			and not polar.buildings.has(c)
		)
	)
	check(ridge_cell != Vector2i(999, 999), "Polar Crater Rim must contain a buildable sunlit ridge cell")
	var base_power := polar.totals("power").x
	check(polar.place("solar", ridge_cell), "Placing solar array on sunlit ridge must succeed")
	var ridge_gain := polar.totals("power").x - base_power
	var base_solar := float(BuildingCatalog.definition("solar")["power"])
	check(ridge_gain > base_solar * 1.14,
		"Solar array on sunlit ridge must exceed nominal 12 power output (got %.2f)" % ridge_gain)

	# 2. Lava tube shelter: rejects solar, cuts heat demand, deflects meteoroids & shields solar flares.
	var tube := ColonySimulation.new()
	tube.reset(1972, "", 19690720, SiteSurvey.SITE_LAVA_TUBE_SKYLIGHT)
	var shelter_cell := _find_first_cell(tube, func(c: Vector2i) -> bool:
		return tube.is_sheltered(c) and not tube.blocked.has(c) and not tube.buildings.has(c)
	)
	check(shelter_cell != Vector2i(999, 999), "Lava Tube Skylight must expose open sheltered cells")
	var credits_before := tube.credits
	check(not tube.place("solar", shelter_cell), "Solar array placement inside lava tube must be rejected")
	check(is_equal_approx(tube.credits, credits_before), "Rejected solar placement in lava tube must not charge credits")
	check("lava tube" in tube.placement_error("solar", shelter_cell).to_lower(),
		"Rejection message must explain lava-tube solar restriction")

	# Heat demand reduction inside lava-tube shelter.
	var base_heat_demand := tube.totals("heat").y
	check(tube.place("habitat", shelter_cell), "Placing habitat inside lava-tube shelter must succeed")
	var sheltered_heat_added := tube.totals("heat").y - base_heat_demand
	var nominal_hab_heat := float(BuildingCatalog.definition("habitat")["heat_use"])
	check(sheltered_heat_added < nominal_hab_heat * 0.70,
		"Sheltered habitat must use reduced heat demand (got %.2f vs %.2f)" % [sheltered_heat_added, nominal_hab_heat])

	# Meteoroid deflection by lava-tube rock canopy.
	tube.set_hazard_severity(HazardSystem.SEVERITY_STANDARD)
	tube.set_destructive_hazards_enabled(true)
	tube.hazards.schedule_hazard(HazardSystem.HAZARD_METEOROID_IMPACT, tube.day, shelter_cell, 1, 1)
	tube.tick()
	check(str(tube.buildings[shelter_cell]["condition"]) == ColonySimulation.CONDITION_OPERATIONAL,
		"Lava-tube rock canopy must protect sheltered module from destructive meteoroid impact")

	# Solar flare shielding when all habitats are inside lava-tube shelter (even if unpowered).
	tube.demolish(Vector2i(-1, 0))
	var morale_before_flare := tube.morale
	tube.hazards.schedule_hazard(HazardSystem.HAZARD_SOLAR_FLARE, tube.day, HazardSystem.NO_TARGET_CELL, 0, 1)
	tube.tick()
	# Morale drops by at most the -3.0 unsupported habitat penalty, NOT an additional -4.0 solar flare exposure penalty.
	check(tube.morale >= morale_before_flare - 3.01,
		"Sheltered lava-tube habitat must prevent solar flare radiation morale penalty")


func test_slope_and_exhausted_deposit_rejections() -> void:
	var sim := ColonySimulation.new()
	sim.reset(1972, "", 19690720, SiteSurvey.SITE_LAVA_TUBE_SKYLIGHT)
	var steep_cell := _find_first_cell(sim, func(c: Vector2i) -> bool:
		return sim.is_steep_slope(c) and not sim.blocked.has(c) and not sim.buildings.has(c)
	)
	check(steep_cell != Vector2i(999, 999), "Lava Tube Skylight must contain steep unbuildable slope cells")
	var credits_before := sim.credits
	check(not sim.place("habitat", steep_cell), "Placing module on steep slope must be rejected")
	check(is_equal_approx(sim.credits, credits_before) and not sim.buildings.has(steep_cell),
		"Rejected steep-slope placement must not charge credits or add building")
	check("slope" in sim.placement_error("habitat", steep_cell).to_lower(),
		"Steep-slope rejection error must mention slope")
	check(sim.place_line_path("tunnel", [steep_cell]) == 0 and is_equal_approx(sim.credits, credits_before),
		"Routing tunnel across steep slope must fail without charging")

	# Exhaust starter water-ice deposit on Mare Tranquillitatis (shallow 120.0 reserve = 12 days at 10/day).
	var mare := ColonySimulation.new()
	mare.reset(1972, "", 19690720, SiteSurvey.SITE_MARE_TRANQUILLITATIS)
	var ice_cell := Vector2i(-3, 0)
	var start_ice := mare.ice_remaining_at(ice_cell)
	check(start_ice > 0.0 and start_ice <= 130.0, "Mare starter ice pad should have shallow finite reserve")
	mare.tick()
	check(mare.ice_remaining_at(ice_cell) < start_ice, "Active ice extractor must deplete ice reserve each day")
	check(mare.set_deposit_extracted(ice_cell, "ice", start_ice), "Should be able to exhaust deposit deterministically")
	check(mare.is_ice_exhausted(ice_cell), "Deposit must report exhausted at zero remaining reserve")
	check(not bool(mare.buildings[ice_cell]["active"]), "Ice extractor on exhausted deposit must go inactive")
	check("exhausted" in str(mare.buildings[ice_cell]["status_reason"]).to_lower(),
		"Exhausted ice extractor must report exhausted status reason")
	mare.demolish(ice_cell)
	var credits_ice := mare.credits
	check(not mare.place("ice", ice_cell) and is_equal_approx(mare.credits, credits_ice),
		"Placing new ice extractor on exhausted deposit must fail without charging")

	# Exhaust mineral deposit under a mine.
	var mine_sim := ColonySimulation.new()
	check(mine_sim.place("reactor", Vector2i(0, -1)), "Place reactor")
	check(mine_sim.place("lab", Vector2i(1, 0)), "Place lab")
	var mine_cell := Vector2i(2, 0)
	check(mine_sim.place("mine", mine_cell), "Place mine")
	var start_ore := mine_sim.ore_remaining_at(mine_cell)
	mine_sim.tick()
	check(mine_sim.ore_remaining_at(mine_cell) < start_ore, "Active mine must deplete ore reserve each day")
	mine_sim.set_deposit_extracted(mine_cell, "ore", start_ore)
	check(mine_sim.is_ore_exhausted(mine_cell), "Mineral deposit must report exhausted at zero reserve")
	check(not bool(mine_sim.buildings[mine_cell]["active"]), "Mine on exhausted deposit must go inactive")
	var exports_before := mine_sim.exports
	mine_sim.tick()
	check(is_equal_approx(mine_sim.exports, exports_before), "Exhausted mine must produce zero exports")
	mine_sim.demolish(mine_cell)
	var credits_mine := mine_sim.credits
	check(not mine_sim.place("mine", mine_cell) and is_equal_approx(mine_sim.credits, credits_mine),
		"Placing new mine on exhausted mineral deposit must fail without charging")


func test_determinism_and_save_load_roundtrip() -> void:
	var a := ColonySimulation.new()
	var b := ColonySimulation.new()
	a.reset(7777, "colony-det-a", 8888, SiteSurvey.SITE_MARE_TRANQUILLITATIS)
	b.reset(7777, "colony-det-b", 8888, SiteSurvey.SITE_MARE_TRANQUILLITATIS)
	check(a.subsurface == b.subsurface, "Same site_id and survey_seed must generate identical terrain and resource maps")

	a.tick()
	a.tick()
	var exported := a.export_state()
	var json_text := JSON.stringify(exported)
	var parsed: Variant = JSON.parse_string(json_text)
	check(parsed is Dictionary, "Exported state must round-trip through JSON")

	var loaded := ColonySimulation.new()
	var res := loaded.import_state_detailed(parsed)
	check(bool(res["ok"]), "Loading non-default site save with deposit depletion must succeed: %s" % str(res.get("error", "")))
	check(loaded.site_id == SiteSurvey.SITE_MARE_TRANQUILLITATIS, "Loaded site_id must match saved site")
	check(loaded.subsurface == a.subsurface, "Loaded subsurface/terrain map must match original site map")
	check(is_equal_approx(loaded.ice_remaining_at(Vector2i(-3, 0)), a.ice_remaining_at(Vector2i(-3, 0))),
		"Loaded ice deposit depletion must match saved state")
	check(loaded.daylight_days() == 16, "Loaded site daylight cycle must reflect saved site_id")

	# Reject tampered site_id and negative depletion without mutating live simulation.
	var bad_site: Dictionary = (parsed as Dictionary).duplicate(true)
	bad_site["site_id"] = "mars_olympus_mons"
	var bad_site_res := loaded.import_state_detailed(bad_site)
	check(not bool(bad_site_res["ok"]) and loaded.site_id == SiteSurvey.SITE_MARE_TRANQUILLITATIS,
		"Invalid site_id in save must be rejected without mutating live state")

	var bad_dep: Dictionary = (parsed as Dictionary).duplicate(true)
	bad_dep["deposit_depletion"] = [{"cell": [-3, 0], "ice": -5.0, "ore": 0.0}]
	var bad_dep_res := loaded.import_state_detailed(bad_dep)
	check(not bool(bad_dep_res["ok"]), "Negative deposit_depletion must be rejected by SaveSchema")
