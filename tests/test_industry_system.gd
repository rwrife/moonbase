extends SceneTree

var failures := 0


func _init() -> void:
	test_five_commodity_production_and_he3_gating()
	test_support_and_science_facilities()
	test_fusion_reactor_fuel_and_zero_meltdown()
	test_mass_driver_exports_and_endgame()
	test_industry_save_round_trip()
	if failures == 0:
		print("PASS: 5-commodity industry, support facilities, He-3 fusion power, market ticker and mass-driver endgame")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _make_industrial_sim() -> ColonySimulation:
	var sim := ColonySimulation.new()
	sim.credits = 40000.0
	# Build a robust power + water + oxygen + service spine off starter hub (0,0).
	sim.place("reactor", Vector2i(0, -1), 0)
	sim.place("tunnel", Vector2i(1, 0), 0)
	sim.place("support_hub", Vector2i(2, 0), 0)
	sim.place("reactor", Vector2i(2, -1), 0)
	sim.place("oxygen", Vector2i(2, 1), 2)
	sim.surveyed[Vector2i(1, -1)] = true
	sim.subsurface[Vector2i(1, -1)]["ice"] = true
	sim.place("ice", Vector2i(1, -1), 0)
	sim.place("tunnel", Vector2i(3, 0), 0)
	sim.place("support_hub", Vector2i(4, 0), 0)
	sim.recalculate()
	return sim


func test_five_commodity_production_and_he3_gating() -> void:
	var sim := _make_industrial_sim()
	# He-3 miner must reject unsurveyed tile and non-He3 tile without charging credits.
	var credits_before := sim.credits
	sim.surveyed.erase(Vector2i(4, -1))
	check(not sim.place("he3_miner", Vector2i(4, -1), 0), "He-3 miner must reject unsurveyed tile")
	check(is_equal_approx(sim.credits, credits_before), "Rejected unsurveyed He-3 miner must not charge credits")

	sim.surveyed[Vector2i(4, -1)] = true
	sim.subsurface[Vector2i(4, -1)]["has_helium3"] = false
	check(not sim.place("he3_miner", Vector2i(4, -1), 0), "He-3 miner must reject surveyed tile without He-3")
	check(is_equal_approx(sim.credits, credits_before), "Rejected non-He3 tile must not charge credits")

	# Mark a surveyed He-3 pocket and place all 5 commodity structures on the service spine.
	sim.subsurface[Vector2i(4, -1)]["has_helium3"] = true
	sim.subsurface[Vector2i(4, -1)]["helium3_ppb"] = 22.5
	check(sim.place("he3_miner", Vector2i(4, -1), 0), "He-3 miner must place on surveyed He-3 deposit")
	check(sim.place("llox_plant", Vector2i(4, 1), 2), "LLOX plant must place on hub")
	check(sim.place("tunnel", Vector2i(5, 0), 0), "Extend spine")
	check(sim.place("support_hub", Vector2i(6, 0), 0), "Add second industrial hub")
	check(sim.place("water_plant", Vector2i(6, -1), 0), "Water plant must place")
	check(sim.place("electronics_plant", Vector2i(6, 1), 2), "Electronics plant must place")
	check(sim.place("materials_plant", Vector2i(7, 0), 1), "Materials plant must place")
	# Add extra reactor power for all 5 plants.
	sim.place("power_line", Vector2i(0, 2), 0)
	sim.place("reactor", Vector2i(0, 3), 2)
	sim.recalculate()

	for cell in [Vector2i(4, -1), Vector2i(4, 1), Vector2i(6, -1), Vector2i(6, 1), Vector2i(7, 0)]:
		check(sim.buildings[cell]["active"], "Industrial plant at %s must be active (%s)" % [
			str(cell), str(sim.buildings[cell].get("status_reason", ""))
		])

	sim.tick()
	var stock: Dictionary = sim.get_industry_summary()["commodities"]
	for cid in IndustrySystem.COMMODITIES:
		check(float(stock[cid]) > 0.0, "Commodity '%s' must accumulate after safe crewed day (got %.2f)" % [
			cid, float(stock[cid])
		])
	check(float(stock[IndustrySystem.COMMODITY_HE3]) > 1.5,
		"Rich 22.5 ppb He-3 deposit must boost He-3 output above 1.5 baseline")


func test_support_and_science_facilities() -> void:
	var sim := _make_industrial_sim()

	# 1. Market/Event Ticker starts locked, unlocks with active Communications Array.
	check(not bool(sim.get_market_ticker()["unlocked"]), "Market ticker must start locked without Comms Array")
	check(sim.place("comms_array", Vector2i(4, -1), 0), "Place Communications Array")
	check(sim.buildings[Vector2i(4, -1)]["active"], "Powered Communications Array must be active")
	var ticker := sim.get_market_ticker()
	check(bool(ticker["unlocked"]) and (ticker["prices"] as Dictionary).size() == 5,
		"Active Communications Array must unlock live 5-commodity market ticker")

	# 2. Astronomy Observatory: +2 science/day, cycle grant bonus, and +2d solar flare early warning.
	check(sim.place("observatory", Vector2i(4, 1), 2), "Place Astronomy Observatory")
	check(sim.buildings[Vector2i(4, 1)]["active"], "Crewed Observatory must be active")
	var sci_before := sim.science
	sim.tick()
	check(is_equal_approx(sim.science - sci_before, 2.0),
		"Active Observatory must generate 2.0 science/day (got %.2f)" % (sim.science - sci_before))
	check(is_equal_approx(sim.industry.get_observatory_grant_bonus(sim.buildings), 75.0),
		"Active Observatory must add 75 cr science grant bonus per cycle")
	var flare := sim.hazards.schedule_hazard(HazardSystem.HAZARD_SOLAR_FLARE, sim.day, HazardSystem.NO_TARGET_CELL, -1, -1, true)
	check(int(flare["warning_remaining"]) == HazardSystem.BASE_SOLAR_FLARE_WARNING + HazardSystem.OBSERVATORY_WARNING_BONUS,
		"Observatory must grant +2 days solar flare early warning")

	# 3. Greenhouse: food import substitution (supplies + morale boost).
	check(sim.place("greenhouse", Vector2i(5, 0), 1), "Place Greenhouse")
	check(sim.buildings[Vector2i(5, 0)]["active"], "Supplied Greenhouse must be active")
	sim.morale = 70.0
	var sup_before := sim.supplies
	sim.tick()
	check(sim.supplies > sup_before and sim.morale > 70.5,
		"Active Greenhouse must substitute food imports (+supplies and extra morale)")

	# 4. Maintenance Facility: reduces repair/service cost and accelerates repair speed.
	var base_service := sim.service_cost()
	var base_repair := float(sim.repair_cost(Vector2i(0, 1))["credits"])
	check(sim.place("tunnel", Vector2i(3, 1), 0), "Connect maintenance branch")
	check(sim.place("maintenance_facility", Vector2i(3, 2), 2), "Place Maintenance Facility")
	check(sim.buildings[Vector2i(3, 2)]["active"], "Supplied Maintenance Facility must be active")
	check(sim.service_cost() < base_service and float(sim.repair_cost(Vector2i(0, 1))["credits"]) < base_repair,
		"Active Maintenance Facility must reduce spare-parts repair & service costs")
	check(sim.industry.get_repair_speed_multiplier() > 1.0,
		"Active Maintenance Facility must accelerate repair speed")
	sim.set_building_condition(Vector2i(0, 1), ColonySimulation.CONDITION_DAMAGED)
	check(sim.start_repair(Vector2i(0, 1)), "Start discounted repair on solar array")
	sim.tick()
	var prog := float(sim.buildings[Vector2i(0, 1)]["repair_progress"])
	check(prog >= 0.74 or str(sim.buildings[Vector2i(0, 1)]["condition"]) == ColonySimulation.CONDITION_OPERATIONAL,
		"Maintenance Facility must speed repair beyond baseline 0.5/day (got %.2f)" % prog)


func test_fusion_reactor_fuel_and_zero_meltdown() -> void:
	var sim := _make_industrial_sim()
	var credits_before := sim.credits
	check(not sim.place("fusion_reactor", Vector2i(4, -1), 0),
		"Fusion reactor must be blocked before helium3_fusion research is unlocked")
	check(is_equal_approx(sim.credits, credits_before),
		"Blocked late-game placement must not charge credits")

	sim.research_unlocked.append("helium3_fusion")
	sim.industry.commodities[IndustrySystem.COMMODITY_HE3] = 1.0
	check(sim.place("fusion_reactor", Vector2i(4, -1), 0),
		"Unlocked Fusion reactor must place cleanly")
	check(sim.buildings[Vector2i(4, -1)]["active"], "Fueled Fusion reactor must be active")
	var power_totals := sim.totals("power")
	check(power_totals.x >= 80.0, "Fusion reactor must contribute 80 power (got %.1f)" % power_totals.x)

	# Verify zero thermal-runaway / meltdown risk even without radiators!
	sim.hazards.set_severity(HazardSystem.SEVERITY_HIGH)
	sim.tick() # consumes 0.5 He-3 -> 0.5 left
	check(not sim.hazards.reactor_temp.has(Vector2i(4, -1)),
		"Fusion reactor must have zero fission thermal-runaway tracking")
	check(is_equal_approx(float(sim.industry.commodities[IndustrySystem.COMMODITY_HE3]), 0.5),
		"Fusion reactor must consume 0.5 He-3 per day")

	# Consume remaining 0.5 He-3, then next day runs dry -> starved!
	sim.tick()
	sim.tick()
	check(sim.industry.fusion_fuel_starved and not sim.buildings[Vector2i(4, -1)]["active"],
		"Depleted He-3 fuel must starve fusion reactor cleanly")
	check(str(sim.buildings[Vector2i(4, -1)]["status_reason"]) == "No Helium-3 fuel",
		"Starved fusion reactor must report clear fuel status reason")

	# Replenishing He-3 restores fusion reactor on next tick.
	sim.industry.commodities[IndustrySystem.COMMODITY_HE3] = 2.0
	sim.tick()
	check(not sim.industry.fusion_fuel_starved and sim.buildings[Vector2i(4, -1)]["active"],
		"Replenishing He-3 must restore fusion reactor output")


func test_mass_driver_exports_and_endgame() -> void:
	var sim := _make_industrial_sim()
	check(not sim.place("mass_driver", Vector2i(4, -1), 0),
		"Mass Driver must require electromagnetic_mass_driver research unlock")

	sim.research_unlocked.append("electromagnetic_mass_driver")
	sim.research_unlocked.append("helium3_fusion")
	sim.industry.commodities[IndustrySystem.COMMODITY_HE3] = 50.0
	sim.place("fusion_reactor", Vector2i(4, 1), 2)
	check(sim.place("mass_driver", Vector2i(4, -1), 0), "Unlocked Mass Driver must place")
	check(sim.buildings[Vector2i(4, -1)]["active"], "Powered & crewed Mass Driver must be active")

	# Compare shuttle export (65% net) vs Mass Driver export (95% net) for identical commodity & quantity.
	sim.industry.commodities[IndustrySystem.COMMODITY_MATERIALS] = 300.0
	var shuttle_res := sim.export_commodity(IndustrySystem.COMMODITY_MATERIALS, 10.0, false)
	var md_res := sim.export_commodity(IndustrySystem.COMMODITY_MATERIALS, 10.0, true)
	check(bool(shuttle_res["ok"]) and bool(md_res["ok"]), "Both shuttle and mass-driver exports must succeed")
	check(float(md_res["revenue"]) > float(shuttle_res["revenue"]) * 1.4,
		"Mass Driver (95%% net) must yield far higher net revenue than shuttle (65%% net)")

	# Reject over-daily-capacity Mass Driver launch without mutating stockpile.
	var stock_before := float(sim.industry.commodities[IndustrySystem.COMMODITY_MATERIALS])
	var over_cap := sim.export_commodity(IndustrySystem.COMMODITY_MATERIALS, 20.0, true)
	check(not bool(over_cap["ok"]) and is_equal_approx(float(sim.industry.commodities[IndustrySystem.COMMODITY_MATERIALS]), stock_before),
		"Over-capacity Mass Driver export must fail cleanly without mutating stockpile")

	# Launch bulk shipments across days until Mass-Driver Endgame (250 t) completes.
	while not sim.industry.endgame_complete:
		sim.tick()
		var batch := sim.export_commodity(IndustrySystem.COMMODITY_MATERIALS, 25.0, true)
		check(bool(batch["ok"]), "Daily bulk Mass Driver launch must succeed: %s" % str(batch.get("error", "")))
	check(sim.industry.endgame_complete and sim.industry.mass_driver_exports_total >= IndustrySystem.ENDGAME_MASS_DRIVER_TARGET,
		"Reaching 250 t of Mass Driver exports must complete the Mass-Driver Endgame milestone")


func test_industry_save_round_trip() -> void:
	var sim := _make_industrial_sim()
	sim.research_unlocked.append("helium3_fusion")
	sim.research_unlocked.append("electromagnetic_mass_driver")
	sim.place("comms_array", Vector2i(4, -1), 0)
	sim.place("observatory", Vector2i(4, 1), 2)
	sim.industry.commodities[IndustrySystem.COMMODITY_LLOX] = 42.5
	sim.industry.commodities[IndustrySystem.COMMODITY_HE3] = 12.0
	sim.industry.mass_driver_exports_total = 125.0
	var exported := sim.export_state()

	var restored := ColonySimulation.new()
	var res := restored.import_state_detailed(exported)
	check(bool(res["ok"]), "Save with extended industry structures and commodities must import cleanly: %s" % str(res.get("error", "")))
	check(is_equal_approx(float(restored.industry.commodities[IndustrySystem.COMMODITY_LLOX]), 42.5)
		and is_equal_approx(float(restored.industry.commodities[IndustrySystem.COMMODITY_HE3]), 12.0),
		"Commodity stockpiles must round-trip exactly")
	check(is_equal_approx(restored.industry.mass_driver_exports_total, 125.0)
		and restored.industry.ticker_unlocked,
		"Mass-driver endgame progress and Comms Array ticker state must round-trip")
