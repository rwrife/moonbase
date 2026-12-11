extends SceneTree

var failures := 0


func _init() -> void:
	test_tiered_habitation_capacity_and_comfort()
	test_lunar_hotel_proximity_and_safety()
	test_labor_unrest_escalation_and_recovery()
	test_labor_negotiation_options()
	test_habitation_labor_save_round_trip()
	if failures == 0:
		print("PASS: tiered habitation, lunar tourism hotel, labor unrest & strike negotiations")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _make_rich_powered_sim() -> ColonySimulation:
	var sim := ColonySimulation.new()
	sim.credits = 20000.0
	# Add extra power, water, oxygen and heat capacity chained off starter hub (0,0).
	sim.place("reactor", Vector2i(0, -1), 0)
	sim.place("tunnel", Vector2i(1, 0), 0)
	sim.place("support_hub", Vector2i(2, 0), 0)
	sim.place("oxygen", Vector2i(2, -1), 0)
	sim.place("oxygen", Vector2i(2, 1), 2)
	# Connect a second ice extractor directly to tunnel (1, 0) from (1, -1) facing South (0).
	sim.surveyed[Vector2i(1, -1)] = true
	sim.subsurface[Vector2i(1, -1)]["ice"] = true
	sim.place("ice", Vector2i(1, -1), 0)
	sim.recalculate()
	return sim


func test_tiered_habitation_capacity_and_comfort() -> void:
	var sim := _make_rich_powered_sim()
	check(sim.crew == 8 and sim.safe_crew == 8,
		"Starter Basic Hab must provide 8 worker crew (got %d/%d)" % [sim.safe_crew, sim.crew])
	var starter_hab := sim.get_habitation_summary()
	check(is_zero_approx(float(starter_hab["comfort_morale_bonus"])),
		"Basic Hab alone must keep neutral 0.0 comfort morale bonus for baseline compatibility")

	# Place Inflatable Hab (50 crew, tier 2) connected to hub at (2,0) via (3,0).
	check(sim.place("inflatable_hab", Vector2i(3, 0), 1), "Inflatable habitat must place and connect")
	check(sim.buildings[Vector2i(3, 0)]["active"], "Supplied inflatable habitat must be active")
	check(sim.crew == 58 and sim.safe_crew == 58,
		"Basic (8) + Inflatable (50) must yield 58 crew (got %d/%d)" % [sim.safe_crew, sim.crew])
	var tier2_hab := sim.get_habitation_summary()
	check(float(tier2_hab["weighted_comfort"]) > 1.25 and float(tier2_hab["comfort_morale_bonus"]) > 0.4,
		"Inflatable habitat must raise weighted comfort and comfort morale bonus")

	# Place Advanced Habitat Complex (150 crew, tier 3) with extra utilities.
	sim.place("reactor", Vector2i(4, -1), 0)
	sim.place("power_line", Vector2i(4, 0), 0)
	sim.place("tunnel", Vector2i(4, 0), 0)
	sim.place("support_hub", Vector2i(5, 0), 0)
	sim.place("oxygen", Vector2i(5, -1), 0)
	sim.surveyed[Vector2i(5, 1)] = true
	sim.subsurface[Vector2i(5, 1)]["ice"] = true
	sim.place("ice", Vector2i(5, 1), 2)
	check(sim.place("advanced_hab", Vector2i(6, 0), 1), "Advanced habitat complex must place")
	check(sim.buildings[Vector2i(6, 0)]["active"], "Supplied advanced habitat must be active")
	check(sim.crew == 208 and sim.safe_crew == 208,
		"Basic (8) + Inflatable (50) + Advanced (150) must yield 208 crew (got %d/%d)" % [sim.safe_crew, sim.crew])
	var tier3_hab := sim.get_habitation_summary()
	check(bool(tier3_hab["has_common_areas"]) and float(tier3_hab["comfort_morale_bonus"]) > float(tier2_hab["comfort_morale_bonus"]),
		"Advanced habitat complex must enable common areas and further increase comfort bonus")

	# Verify comfort bonus increases daily morale faster than baseline +0.5/day.
	sim.morale = 70.0
	sim.tick()
	check(sim.morale > 71.0, "Higher-tier habitats must grant comfort morale bonus on safe days (got %.2f)" % sim.morale)

	# Verify UtilityNetwork priority keeps tiered habitats in PRIORITY_HABITAT and hotel in PRIORITY_PRODUCTION.
	check(UtilityNetwork.default_priority("inflatable_hab", BuildingCatalog.definition("inflatable_hab")) == UtilityNetwork.PRIORITY_HABITAT,
		"Inflatable habitat must use PRIORITY_HABITAT")
	check(UtilityNetwork.default_priority("advanced_hab", BuildingCatalog.definition("advanced_hab")) == UtilityNetwork.PRIORITY_HABITAT,
		"Advanced habitat must use PRIORITY_HABITAT")
	check(UtilityNetwork.default_priority("hotel", BuildingCatalog.definition("hotel")) == UtilityNetwork.PRIORITY_PRODUCTION,
		"Lunar hotel must use PRIORITY_PRODUCTION so crew habitats stay prioritized during shortages")


func test_lunar_hotel_proximity_and_safety() -> void:
	# 1. Scenic hotel near flagged landmarks vs industrial hotel near mine & reactor.
	var scenic := _make_rich_powered_sim()
	# Remove reactor near (0,-1) and route a remote reactor south of solar(0,1) (>4 cells from hotel at (3,0)).
	scenic.demolish(Vector2i(0, -1))
	for py in [2, 3, 4, 5]:
		scenic.place("power_line", Vector2i(0, py), 0)
	scenic.place("reactor", Vector2i(0, 6), 2)
	check(scenic.place("hotel", Vector2i(3, 0), 1), "Lunar hotel must place on service corridor")
	check(scenic.buildings[Vector2i(3, 0)]["active"], "Supplied hotel with crew access must be active")
	check(scenic.crew == 8 and scenic.tourist_capacity == 20,
		"Hotel must provide 20 tourist capacity without inflating worker crew (crew=%d, tcap=%d)" % [
			scenic.crew, scenic.tourist_capacity
		])

	var base_tourism := scenic.get_tourism_summary()
	var base_rev := float(base_tourism["daily_revenue"])
	check(base_rev > 0.0 and int(base_tourism["tourists"]) > 0,
		"Active safe hotel must host tourists and project positive revenue")

	# Plant two nearby survey flags within scenic radius -> appeal & revenue must rise.
	scenic.surveyed[Vector2i(4, 1)] = true
	scenic.surveyed[Vector2i(3, 2)] = true
	scenic.place_flag(Vector2i(4, 1), SiteSurvey.FLAG_LANDMARK, "Tranquility Vista")
	scenic.place_flag(Vector2i(3, 2), SiteSurvey.FLAG_LANDMARK, "Mare Overlook")
	scenic.recalculate()
	var flagged_tourism := scenic.get_tourism_summary()
	var flagged_rev := float(flagged_tourism["daily_revenue"])
	check(flagged_rev > base_rev,
		"Flagged selenographic landmarks near hotel must boost tourism revenue (%.2f -> %.2f)" % [base_rev, flagged_rev])

	# Now place a mine and a fission reactor next to the hotel -> appeal & revenue must drop sharply.
	scenic.place("mine", Vector2i(4, 0), 1)
	scenic.place("reactor", Vector2i(3, -1), 0)
	scenic.recalculate()
	var polluted_tourism := scenic.get_tourism_summary()
	var polluted_rev := float(polluted_tourism["daily_revenue"])
	check(polluted_rev < flagged_rev,
		"Nearby mines and fission reactors must penalize hotel appeal and revenue (%.2f -> %.2f)" % [flagged_rev, polluted_rev])
	var hotel_detail: Dictionary = polluted_tourism["hotels"][0]
	check(int(hotel_detail["nearby_mines"]) >= 1 and int(hotel_detail["nearby_reactors"]) >= 1,
		"Hotel detail breakdown must report nearby industrial nuisances")

	# Verify daily tick actually credits tourism revenue.
	var credits_before := scenic.credits
	scenic.tick()
	check(scenic.tourism_revenue_last > 0.0, "Tick must record positive tourism revenue")
	check(scenic.credits > credits_before - 30.0, "Tourism revenue must be credited to colony treasury")

	# Verify isolated hotel without crew access stays inactive and earns zero.
	var isolated := ColonySimulation.new()
	isolated.credits = 5000.0
	isolated.place("hotel", Vector2i(5, 5), 0)
	check(not isolated.buildings[Vector2i(5, 5)]["active"], "Unconnected hotel must stay inactive")
	check(is_zero_approx(float(isolated.get_tourism_summary()["daily_revenue"])),
		"Inactive hotel must generate zero tourism revenue")


func test_labor_unrest_escalation_and_recovery() -> void:
	var sim := _make_rich_powered_sim()
	sim.place("lab", Vector2i(3, 0), 1)
	sim.place("mine", Vector2i(4, 0), 1)
	sim.recalculate()
	check(sim.labor_stage == HabitationLaborSystem.STAGE_CALM and is_equal_approx(sim.labor_production_multiplier, 1.0),
		"Colony must start in calm labor stage with 1.0 production multiplier")

	# Drop morale into Discontent (< 55).
	sim.morale = 50.0
	sim.tick()
	check(sim.labor_stage == HabitationLaborSystem.STAGE_DISCONTENT,
		"Morale below 55 must enter discontent stage (got %s)" % sim.labor_stage)
	check(is_equal_approx(sim.labor_production_multiplier, 0.95),
		"Discontent must set production multiplier to 0.95")

	# Drop morale into Miner Fights (< 42).
	sim.morale = 38.0
	sim.tick()
	check(sim.labor_stage == HabitationLaborSystem.STAGE_MINER_FIGHTS,
		"Morale below 42 must escalate to miner_fights (got %s)" % sim.labor_stage)
	check(is_equal_approx(sim.labor_production_multiplier, 0.85),
		"Miner fights must set production multiplier to 0.85")

	# Drop morale into Slowdown (< 30).
	sim.morale = 25.0
	sim.tick()
	check(sim.labor_stage == HabitationLaborSystem.STAGE_SLOWDOWN,
		"Morale below 30 must escalate to slowdown (got %s)" % sim.labor_stage)
	check(is_equal_approx(sim.labor_production_multiplier, 0.65),
		"Slowdown must set production multiplier to 0.65")
	check(sim.habitation_labor.can_negotiate(), "Negotiation must be available during slowdown")

	# Drop morale into formal Strike (< 20).
	sim.morale = 15.0
	sim.tick()
	check(sim.labor_stage == HabitationLaborSystem.STAGE_STRIKE,
		"Morale below 20 must escalate to formal strike (got %s)" % sim.labor_stage)
	check(is_zero_approx(sim.labor_production_multiplier),
		"Formal strike must halt industrial/science production (multiplier 0.0)")

	# Confirm production is actually halted during strike while life support remains active.
	var sci_before := sim.science
	var exp_before := sim.exports
	sim.tick()
	check(is_equal_approx(sim.science, sci_before) and is_equal_approx(sim.exports, exp_before),
		"Lab science and refinery exports must halt during a formal strike")
	check(sim.safe_crew == sim.crew and sim.crew > 0,
		"Life support must stay operational during strike so colony remains recoverable")

	# Confirm calm recovery from discontent when morale recovers >= 60.
	var recover := _make_rich_powered_sim()
	recover.morale = 48.0
	recover.tick()
	check(recover.labor_stage == HabitationLaborSystem.STAGE_DISCONTENT, "Setup discontent for recovery test")
	recover.morale = 64.0
	recover.tick()
	check(recover.labor_stage == HabitationLaborSystem.STAGE_CALM,
		"Recovering morale >= 60 must de-escalate discontent back to calm")


func test_labor_negotiation_options() -> void:
	# 1. Negotiation rejected when calm.
	var calm_sim := _make_rich_powered_sim()
	var calm_res := calm_sim.negotiate_labor(HabitationLaborSystem.NEGOTIATION_CONCESSION)
	check(not bool(calm_res["ok"]), "Negotiation must be rejected when labor stage is calm")

	# 2. Concession: validates credits before mutating, then succeeds when affordable.
	var conc_sim := _make_rich_powered_sim()
	conc_sim.morale = 12.0
	conc_sim.tick()
	check(conc_sim.labor_stage == HabitationLaborSystem.STAGE_STRIKE, "Strike active for concession test")
	conc_sim.credits = 20.0
	var broke_res := conc_sim.negotiate_labor(HabitationLaborSystem.NEGOTIATION_CONCESSION)
	check(not bool(broke_res["ok"]) and conc_sim.labor_stage == HabitationLaborSystem.STAGE_STRIKE
		and is_equal_approx(conc_sim.credits, 20.0),
		"Unaffordable concession must fail cleanly without mutating credits or stage")

	conc_sim.credits = 500.0
	var morale_pre := conc_sim.morale
	var ok_conc := conc_sim.negotiate_labor(HabitationLaborSystem.NEGOTIATION_CONCESSION)
	check(bool(ok_conc["ok"]) and conc_sim.labor_stage == HabitationLaborSystem.STAGE_CALM,
		"Affordable concession must settle strike and return to calm")
	check(conc_sim.credits < 500.0 and conc_sim.morale > morale_pre,
		"Concession must deduct cost and raise morale")

	# 3. Build commitment: fulfillment path vs breach path.
	var fulfill_sim := _make_rich_powered_sim()
	fulfill_sim.morale = 12.0
	fulfill_sim.tick()
	var commit_res := fulfill_sim.negotiate_labor(HabitationLaborSystem.NEGOTIATION_BUILD_COMMITMENT)
	check(bool(commit_res["ok"]) and fulfill_sim.labor_stage == HabitationLaborSystem.STAGE_CALM,
		"Build commitment must immediately end strike")
	check(not fulfill_sim.habitation_labor.commitment.is_empty(),
		"Active habitation build commitment must be tracked")
	# Place and supply an inflatable_hab -> next tick must fulfill commitment.
	check(fulfill_sim.place("inflatable_hab", Vector2i(3, 0), 1), "Place upgraded habitat to fulfill commitment")
	var morale_before_fulfill := fulfill_sim.morale
	fulfill_sim.tick()
	check(fulfill_sim.habitation_labor.commitment.is_empty(),
		"Bringing upgraded habitat online must complete build commitment")
	check(fulfill_sim.morale >= morale_before_fulfill + 5.0,
		"Fulfilling build commitment must grant completion morale bonus")

	var breach_sim := _make_rich_powered_sim()
	breach_sim.morale = 12.0
	breach_sim.tick()
	breach_sim.negotiate_labor(HabitationLaborSystem.NEGOTIATION_BUILD_COMMITMENT)
	var deadline := int(breach_sim.habitation_labor.commitment["deadline_day"])
	while breach_sim.day <= deadline:
		breach_sim.tick()
	check(breach_sim.labor_stage == HabitationLaborSystem.STAGE_STRIKE,
		"Missing habitation build commitment deadline must trigger an immediate strike")

	# 4. Shift adjustment: temporary 75% output cap + morale recovery.
	var shift_sim := _make_rich_powered_sim()
	shift_sim.place("lab", Vector2i(3, 0), 1)
	shift_sim.morale = 12.0
	shift_sim.tick()
	var shift_res := shift_sim.negotiate_labor(HabitationLaborSystem.NEGOTIATION_SHIFT_ADJUSTMENT)
	check(bool(shift_res["ok"]) and shift_sim.labor_stage == HabitationLaborSystem.STAGE_CALM,
		"Shift adjustment must end strike immediately")
	check(is_equal_approx(shift_sim.labor_production_multiplier, HabitationLaborSystem.SHIFT_ADJUSTMENT_MULTIPLIER),
		"Shift adjustment must cap production at 75%%")
	var sci_start := shift_sim.science
	shift_sim.tick()
	check(is_equal_approx(shift_sim.science - sci_start, 0.75),
		"Reduced shift schedule must scale lab science output to 0.75/day (got %.2f)" % (shift_sim.science - sci_start))
	# Restore morale before reduced shifts conclude so colony returns to calm 1.0 multiplier.
	shift_sim.morale = 70.0
	for _i in range(HabitationLaborSystem.SHIFT_ADJUSTMENT_DAYS):
		shift_sim.tick()
	check(is_equal_approx(shift_sim.labor_production_multiplier, 1.0),
		"After shift adjustment expires with healthy morale, production multiplier must return to 1.0")


func test_habitation_labor_save_round_trip() -> void:
	var sim := _make_rich_powered_sim()
	sim.place("inflatable_hab", Vector2i(3, 0), 1)
	sim.place("hotel", Vector2i(4, 0), 1)
	sim.morale = 14.0
	sim.tick()
	check(sim.labor_stage == HabitationLaborSystem.STAGE_STRIKE, "Strike state set before commitment")
	sim.negotiate_labor(HabitationLaborSystem.NEGOTIATION_BUILD_COMMITMENT)
	var exported := sim.export_state()

	var restored := ColonySimulation.new()
	var res := restored.import_state_detailed(exported)
	check(bool(res["ok"]), "Save with tiered habitats, hotel and labor state must import cleanly: %s" % str(res.get("error", "")))
	check(restored.crew == sim.crew and restored.tourist_capacity == sim.tourist_capacity,
		"Tiered crew and hotel tourist capacity must round-trip")
	check(restored.labor_stage == sim.labor_stage
		and restored.habitation_labor.truce_days == sim.habitation_labor.truce_days
		and restored.habitation_labor.commitment == sim.habitation_labor.commitment,
		"Labor unrest stage, truce days and build commitment must round-trip exactly")
