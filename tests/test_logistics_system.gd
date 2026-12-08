extends SceneTree

var failures := 0


func _init() -> void:
	test_import_validation_routing_and_missed_window_recovery()
	test_storage_capacity_and_commodity_conservation()
	test_contract_fulfillment_and_deadline_penalties()
	test_funding_board_commitments_met_and_missed()
	test_tourism_comfort_gating_and_resupply_burn()
	test_market_history_macro_events_and_budget_forecast()
	test_determinism_and_save_load_round_trip()
	if failures == 0:
		print("PASS: logistics imports, routing, storage, contracts, board commitments, tourism, market history, forecast and save/load")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func test_import_validation_routing_and_missed_window_recovery() -> void:
	var sim := ColonySimulation.new()
	var pads := sim.operational_landing_pad_ids()
	check(pads.size() == 1, "Starter colony must expose 1 operational landing pad")
	var pad_id := pads[0]

	# Reject over-payload-mass order without charging credits.
	var credits_before := sim.credits
	var over_mass := sim.order_earth_import(LogisticsSystem.SUPPLIES_IMPORT_ITEM, 25.0, pad_id)
	check(not bool(over_mass["ok"]), "Import exceeding landing window mass must be rejected")
	check(is_equal_approx(sim.credits, credits_before), "Rejected import must not deduct credits")

	# Reject unaffordable order without mutating state.
	sim.credits = 10.0
	var unaffordable := sim.order_earth_import(LogisticsSystem.SUPPLIES_IMPORT_ITEM, 5.0, pad_id)
	check(not bool(unaffordable["ok"]), "Unaffordable import must be rejected")
	check(is_equal_approx(sim.credits, 10.0), "Unaffordable import must not deduct credits")
	check(sim.logistics.import_orders.is_empty(), "Rejected import must not enqueue shipment")

	# Valid Earth import of supplies arrives after transit days and credits strictly once.
	sim.credits = 1800.0
	var ordered := sim.order_earth_import(LogisticsSystem.SUPPLIES_IMPORT_ITEM, 6.0, pad_id)
	check(bool(ordered["ok"]), "Valid supplies import should succeed")
	var order_id := int(ordered["order"]["id"])
	var expected_cost := float(ordered["cost"])
	check(is_equal_approx(sim.credits, 1800.0 - expected_cost), "Import must charge exact quoted cost once")
	check(int(ordered["order"]["arrival_day"]) == sim.day + LogisticsSystem.IMPORT_TRANSIT_DAYS,
		"Arrival day must respect transit window")

	# Advance to arrival day and verify delivery.
	var supplies_before := sim.supplies
	for _i in range(LogisticsSystem.IMPORT_TRANSIT_DAYS):
		sim.tick()
	# Starter pad also completes its initial +4 t visit during these 3 days; check import order settled + supplies gained >= 6.0.
	var settled_order: Dictionary = sim.logistics.import_orders[0]
	check(str(settled_order["status"]) == "delivered" and bool(settled_order["settled"]),
		"Arrived import must mark delivered and settled")
	check(sim.supplies >= supplies_before + 6.0 - 0.01,
		"Delivered Earth import must credit supplies stockpile")

	# Interrupted route / damaged pad: shipment must NOT teleport, transitions to missed_window,
	# and can be rerouted to a second operational pad or cancelled for partial refund.
	var sim2 := ColonySimulation.new()
	check(sim2.place("landing_pad", Vector2i(3, -2)), "Build backup landing pad")
	var pad_ids2 := sim2.operational_landing_pad_ids()
	check(pad_ids2.size() == 2, "Colony should have two operational landing pads")
	var first_pad := pad_ids2[0]
	var backup_pad := pad_ids2[1]

	var imp := sim2.order_earth_import(LogisticsSystem.COMMODITY_LLOX, 5.0, first_pad)
	check(bool(imp["ok"]), "Schedule LLOX import to first pad")
	var imp_id := int(imp["order"]["id"])
	# Damage first pad before arrival.
	check(sim2.set_building_condition(ColonySimulation.STARTER_LANDING_PAD_CELL, ColonySimulation.CONDITION_DAMAGED),
		"Damage starter landing pad before shipment arrives")
	for _i in range(LogisticsSystem.IMPORT_TRANSIT_DAYS):
		sim2.tick()
	var missed: Dictionary = sim2.logistics.import_orders[0]
	check(str(missed["status"]) == "missed_window" and not bool(missed["settled"]),
		"Damaged pad must cause missed_window instead of teleporting cargo")
	check(is_zero_approx(float(sim2.logistics.stockpiles[LogisticsSystem.COMMODITY_LLOX])),
		"Missed shipment must not credit LLOX stockpile")

	# Reroute to backup operational pad.
	var reroute := sim2.reroute_import(imp_id, backup_pad)
	check(bool(reroute["ok"]), "Rerouting missed shipment to operational backup pad should succeed")
	sim2.tick()
	check(is_equal_approx(float(sim2.logistics.stockpiles[LogisticsSystem.COMMODITY_LLOX]), 5.0),
		"Rerouted shipment must deliver exact cargo to backup pad")

	# Cancel missed shipment yields partial refund minus abort fee, strictly once.
	var sim3 := ColonySimulation.new()
	var p3 := sim3.operational_landing_pad_ids()[0]
	var imp3 := sim3.order_earth_import(LogisticsSystem.COMMODITY_WATER, 4.0, p3)
	check(bool(imp3["ok"]), "Schedule water import")
	var cost3 := float(imp3["cost"])
	var id3 := int(imp3["order"]["id"])
	sim3.set_building_condition(ColonySimulation.STARTER_LANDING_PAD_CELL, ColonySimulation.CONDITION_DAMAGED)
	for _i in range(LogisticsSystem.IMPORT_TRANSIT_DAYS):
		sim3.tick()
	var cr_before_cancel := sim3.credits
	var cancel_res := sim3.cancel_missed_import(id3)
	check(bool(cancel_res["ok"]), "Cancelling missed import must succeed")
	var expected_refund := snappedf(cost3 * (1.0 - LogisticsSystem.IMPORT_ABORT_FEE_RATIO), 0.1)
	check(is_equal_approx(sim3.credits, cr_before_cancel + expected_refund),
		"Cancellation must refund exact post-abort-fee credits")
	check(not bool(sim3.cancel_missed_import(id3)["ok"]),
		"Cancelled import cannot be refunded twice")


func test_storage_capacity_and_commodity_conservation() -> void:
	var sim := ColonySimulation.new()
	var cap := sim.logistics.storage_capacity(sim.operational_landing_pad_ids().size())
	check(is_equal_approx(cap, LogisticsSystem.BASE_PAD_STORAGE_CAPACITY),
		"Storage capacity must match operational pad count")

	# Adding beyond capacity clamps strictly to available storage.
	var added := sim.logistics.add_commodity(LogisticsSystem.COMMODITY_MATERIALS, cap + 15.0, 1)
	check(is_equal_approx(added, cap), "Commodity storage must not exceed pad capacity")
	check(is_zero_approx(sim.logistics.available_storage(1)), "Full storage must report 0 headroom")

	# Spot export without operational pad must fail and conserve cargo.
	sim.set_building_condition(ColonySimulation.STARTER_LANDING_PAD_CELL, ColonySimulation.CONDITION_DAMAGED)
	var no_pad_exp := sim.export_commodity(LogisticsSystem.COMMODITY_MATERIALS, 5.0)
	check(not bool(no_pad_exp["ok"]), "Spot export must fail without operational landing pad")
	check(is_equal_approx(float(sim.logistics.stockpiles[LogisticsSystem.COMMODITY_MATERIALS]), cap),
		"Failed export must conserve commodity stockpile")

	# Restore pad and export 10 units.
	sim.set_building_condition(ColonySimulation.STARTER_LANDING_PAD_CELL, ColonySimulation.CONDITION_OPERATIONAL)
	var cr_before := sim.credits
	var exp_before := sim.exports
	var spot_p := sim.logistics.spot_price(LogisticsSystem.COMMODITY_MATERIALS)
	var ok_exp := sim.export_commodity(LogisticsSystem.COMMODITY_MATERIALS, 10.0)
	check(bool(ok_exp["ok"]), "Spot export with operational pad must succeed")
	check(is_equal_approx(float(sim.logistics.stockpiles[LogisticsSystem.COMMODITY_MATERIALS]), cap - 10.0),
		"Export must deduct exact quantity from stockpile")
	check(is_equal_approx(sim.credits, cr_before + snappedf(10.0 * spot_p, 0.1)),
		"Export must credit exact spot revenue")
	check(is_equal_approx(sim.exports, exp_before + 10.0), "Export must update total exports counter")


func test_contract_fulfillment_and_deadline_penalties() -> void:
	var sim := ColonySimulation.new()
	var offers := sim.logistics.get_offered_contracts()
	check(offers.size() == LogisticsSystem.MAX_OFFERED_CONTRACTS,
		"Fresh colony should have seeded contract offers")

	var target_offer := offers[0]
	var cid := int(target_offer["id"])
	var commodity := str(target_offer["commodity"])
	var qty := float(target_offer["quantity"])
	var reward := float(target_offer["reward"])

	var acc := sim.accept_contract(cid)
	check(bool(acc["ok"]), "Accepting valid offered contract should succeed")
	check(not bool(sim.accept_contract(cid)["ok"]), "Cannot accept same contract twice")

	# Fulfill fails when stockpile is insufficient.
	check(not bool(sim.fulfill_contract(cid)["ok"]),
		"Contract fulfillment must reject when stockpile lacks cargo")

	# Stock exact quantity + 2 units, fulfill, verify conservation and single payment.
	sim.logistics.add_commodity(commodity, qty + 2.0, 1)
	var cr_before := sim.credits
	var ful := sim.fulfill_contract(cid)
	check(bool(ful["ok"]), "Contract fulfillment with sufficient cargo and pad must succeed")
	check(is_equal_approx(float(sim.logistics.stockpiles[commodity]), 2.0),
		"Contract fulfillment must conserve exact cargo remainder")
	check(is_equal_approx(sim.credits, cr_before + reward),
		"Contract fulfillment must credit exact reward")
	check(not bool(sim.fulfill_contract(cid)["ok"]),
		"Fulfilled contract cannot be paid twice")

	# Missed deadline applies penalty strictly once.
	var offer2 := sim.logistics.get_offered_contracts()[0]
	var cid2 := int(offer2["id"])
	var deadline2 := int(offer2["deadline_day"])
	var pen2 := float(offer2["penalty"])
	check(bool(sim.accept_contract(cid2)["ok"]), "Accept second contract to test deadline")

	# Advance to deadline day (not yet expired).
	while sim.day < deadline2:
		sim.tick()
	var active_before := sim.logistics.get_active_contracts()
	check(active_before.size() == 1, "Contract must remain active on exact deadline day")

	# One more day passes deadline -> penalty applied once.
	var credits_on_deadline := sim.credits
	sim.tick()
	var active_after := sim.logistics.get_active_contracts()
	check(active_after.is_empty(), "Contract past deadline must transition out of active")
	# Net change on this day is -upkeep (starter upkeep = 8) - pen2 (no grant on this day unless cycle boundary).
	var found_failed := false
	for c in sim.logistics.contracts:
		if int(c["id"]) == cid2:
			found_failed = (str(c["status"]) == "failed" and bool(c["settled"]))
	check(found_failed, "Missed contract must be marked failed and settled")
	var credits_after_fail := sim.credits
	check(credits_after_fail < credits_on_deadline - pen2 + 1.0,
		"Missed contract must apply penalty on first day past deadline")
	# Advance another day: penalty must NOT apply a second time.
	sim.tick()
	check(sim.credits >= credits_after_fail - 20.0,
		"Missed contract penalty must not repeat on subsequent days")


func test_funding_board_commitments_met_and_missed() -> void:
	# Met commitment: Safety Pledge with safe crew and high morale.
	var sim := ColonySimulation.new()
	check(sim.place("reactor", Vector2i(0, -1)), "Add reactor so colony survives lunar night")
	var commit := sim.commit_funding_board("safety_first")
	check(bool(commit["ok"]), "Committing to Safety Pledge must succeed")
	check(not bool(sim.commit_funding_board("science_charter")["ok"]),
		"Cannot hold two active board commitments simultaneously")

	var review_day := int(commit["commitment"]["review_day"])
	while sim.day < review_day - 1:
		sim.tick()
	var cr_before_review := sim.credits
	sim.tick()  # day == review_day (31): base grant 300 + safety_first bonus 180 - upkeep 14
	check(str(sim.logistics.board_commitment["outcome"]) == "met"
		and bool(sim.logistics.board_commitment["settled"]),
		"Safety Pledge must settle as met when crew is safe and morale >= 80")
	check(is_equal_approx(sim.credits, cr_before_review + 300.0 + 180.0 - 14.0),
		"Met board commitment must add exact milestone bonus once")

	# Missed commitment: Science Pioneer without any science labs.
	var sim2 := ColonySimulation.new()
	check(sim2.place("reactor", Vector2i(0, -1)), "Add reactor for survival")
	var commit2 := sim2.commit_funding_board("science_charter")
	check(bool(commit2["ok"]), "Commit to Science Pioneer charter")
	var review_day2 := int(commit2["commitment"]["review_day"])
	while sim2.day < review_day2 - 1:
		sim2.tick()
	var cr2_before := sim2.credits
	sim2.tick()  # day 31: base grant 300 - science_charter penalty 80 - upkeep 14
	check(str(sim2.logistics.board_commitment["outcome"]) == "missed"
		and bool(sim2.logistics.board_commitment["settled"]),
		"Unmet Science Pioneer charter must settle as missed")
	check(is_equal_approx(sim2.credits, cr2_before + 300.0 - 80.0 - 14.0),
		"Missed board commitment must apply exact penalty once")


func test_tourism_comfort_gating_and_resupply_burn() -> void:
	var sim := ColonySimulation.new()
	sim.set_tourism_policy(true, 2)
	check(sim.morale >= LogisticsSystem.TOURISM_MIN_MORALE and sim.safe_crew == sim.crew,
		"Starter colony should meet tourism comfort baseline")
	var cr_before := sim.credits
	sim.tick()
	# Starter upkeep = 8; tourism revenue > 0 when safe & morale >= 75.
	check(sim.logistics.tourism_revenue_total > 0.0,
		"Tourism must earn revenue when crew is safe and morale >= 75")
	check(sim.credits > cr_before - 8.0, "Tourism revenue must be credited to colony budget")

	# Drop morale below comfort floor -> tourism revenue must drop to 0 (not passive multiplier).
	var rev_before := sim.logistics.tourism_revenue_total
	sim.morale = 50.0
	sim.tick()
	check(is_equal_approx(sim.logistics.tourism_revenue_total, rev_before),
		"Tourism must yield zero revenue when morale is below comfort threshold")

	# Resupply mass burn with local food/spares offset.
	var sim_burn := ColonySimulation.new()
	sim_burn.place("reactor", Vector2i(0, -1))
	sim_burn.logistics.resupply_burn_enabled = true
	sim_burn.logistics.local_food_offset_t = 1.5
	var expected_burn := sim_burn.logistics.calculate_resupply_burn_t(sim_burn.crew)
	# 8 crew * 0.5 t/cycle - 1.5 t offset = 2.5 t/cycle
	check(is_equal_approx(expected_burn, 2.5),
		"Resupply burn must equal crew burn minus local food/spares offset")
	sim_burn.supplies = 10.0
	sim_burn.day = 30
	var sup_before := sim_burn.supplies
	sim_burn.tick()  # day 31 cycle boundary triggers resupply burn
	check(sim_burn.supplies <= sup_before - 2.5 + 4.1,
		"Cycle boundary must consume resupply burn from supplies")


func test_market_history_macro_events_and_budget_forecast() -> void:
	var sim := ColonySimulation.new()
	check(sim.logistics.market_history.size() == 12,
		"Initial market history should seed 12 baseline cycles")
	check(sim.place("reactor", Vector2i(0, -1)), "Add reactor to run multi-cycle market check")

	# Advance 2 cycles (60 days) and confirm market history grows and stays bounded.
	for _i in range(60):
		sim.tick()
	check(sim.logistics.market_history.size() == 14,
		"Two 30-day cycles must append 2 market history snapshots")

	# Budget forecast detects deficit risk when upkeep exceeds income.
	var deficit_sim := ColonySimulation.new()
	deficit_sim.credits = 80.0
	var fc := deficit_sim.budget_forecast()
	check(float(fc["daily_net"]) < 0.0, "Starter colony without refineries must project negative daily net")
	check(bool(fc["deficit_risk"]), "Low-credit negative-net colony must flag deficit_risk")
	check(int(fc["days_to_deficit"]) > 0 and int(fc["days_to_deficit"]) <= 15,
		"Budget forecast must compute finite days_to_deficit")
	var tradeoffs: Dictionary = fc["tradeoffs"]
	check(tradeoffs.has("profit") and tradeoffs.has("science") and tradeoffs.has("safety"),
		"Budget forecast must expose profit, science, and safety tradeoff comparisons")


func test_determinism_and_save_load_round_trip() -> void:
	var a := ColonySimulation.new()
	var b := ColonySimulation.new()
	a.reset(2026)
	b.reset(2026)
	a.place("reactor", Vector2i(0, -1))
	b.place("reactor", Vector2i(0, -1))
	var offer_a := a.logistics.get_offered_contracts()[0]
	var offer_b := b.logistics.get_offered_contracts()[0]
	check(offer_a == offer_b, "Same seed must generate identical initial contract offers")
	a.accept_contract(int(offer_a["id"]))
	b.accept_contract(int(offer_b["id"]))
	a.order_earth_import(LogisticsSystem.COMMODITY_HELIUM3, 4.0)
	b.order_earth_import(LogisticsSystem.COMMODITY_HELIUM3, 4.0)
	a.commit_funding_board("safety_first")
	b.commit_funding_board("safety_first")

	# Advance halfway through import transit, then save/load `b` and compare future ticks!
	a.tick()
	b.tick()
	var exported := b.export_state()
	var restored := ColonySimulation.new()
	var res := restored.import_state_detailed(exported)
	check(bool(res["ok"]), "Save/load with active logistics, in-flight imports, and contracts must succeed")
	check(restored.logistics.import_orders == b.logistics.import_orders,
		"Save/load must preserve in-flight import orders identically")
	check(restored.logistics.contracts == b.logistics.contracts,
		"Save/load must preserve contracts and deadlines identically")
	check(restored.logistics.board_commitment == b.logistics.board_commitment,
		"Save/load must preserve active Funding Board commitment")
	check(restored.logistics.market_history == b.logistics.market_history,
		"Save/load must preserve market price/demand history")

	# Advance both `a` and `restored` 35 more days to verify RNG & state determinism after reload.
	for _i in range(35):
		a.tick()
		restored.tick()
	check(is_equal_approx(a.credits, restored.credits),
		"Post-reload simulation credits must match uninterrupted run")
	check(a.logistics.stockpiles == restored.logistics.stockpiles,
		"Post-reload commodity stockpiles must match uninterrupted run")
	check(a.logistics.prices == restored.logistics.prices,
		"Post-reload market prices must match uninterrupted run")
	check(a.logistics.active_event == restored.logistics.active_event,
		"Post-reload macro event must match uninterrupted run")
