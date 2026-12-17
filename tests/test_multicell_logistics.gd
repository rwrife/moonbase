extends SceneTree

var failures := 0


func _init() -> void:
	test_multicell_footprint_placement_rotation_and_demolition()
	test_missed_landing_window_and_heavy_pad_delivery()
	test_cargo_depot_container_count_matches_stockpile()
	test_multicell_save_load_round_trip()
	if failures == 0:
		print("PASS: multi-cell footprints, heavy landing pad, missed windows, cargo depot containers and save round-trip")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func test_multicell_footprint_placement_rotation_and_demolition() -> void:
	var sim := ColonySimulation.new()
	sim.credits = 5000.0

	# 1. 2x2 Heavy Landing Pad occupies all 4 cells and grades all 4 cells.
	var anchor := Vector2i(2, -4)
	var fp := sim.footprint_cells_for("heavy_landing_pad", anchor, 0)
	check(fp.size() == 4, "2x2 Heavy Landing Pad must declare 4 footprint cells")
	check(sim.place("heavy_landing_pad", anchor, 0), "2x2 Heavy Landing Pad must place on open 2x2 area")
	for c in fp:
		check(sim.is_cell_occupied(c) and sim.anchor_for_cell(c) == anchor and sim.graded.has(c),
			"Every 2x2 footprint cell %s must be occupied, mapped to anchor, and graded" % str(c))

	# 2. Overlapping ANY secondary cell of the 2x2 pad must fail without charging credits.
	var secondary: Vector2i = fp[fp.size() - 1]
	if secondary == anchor:
		secondary = fp[0]
	var cr_before := sim.credits
	check(not sim.place("solar", secondary, 0), "Placing a module on a secondary multi-cell tile must be rejected")
	check(is_equal_approx(sim.credits, cr_before), "Rejected multi-cell overlap must not charge credits")

	# 3. Partial out-of-bounds placement must fail without charging credits.
	var edge_anchor := Vector2i(ColonySimulation.MAP_RADIUS, 0)
	check(not sim.place("heavy_landing_pad", edge_anchor, 0),
		"Multi-cell structure extending past map edge must be rejected")
	check(is_equal_approx(sim.credits, cr_before), "Rejected out-of-bounds multi-cell must not charge credits")

	# 4. Demolishing a secondary cell must dismantle the entire 2x2 pad and free all 4 cells.
	check(sim.demolish(secondary), "Demolishing secondary cell of multi-cell building must succeed")
	for c in fp:
		check(not sim.is_cell_occupied(c), "All footprint cells must be freed after demolition: %s" % str(c))

	# 5. 2x1 Cargo Depot rotates its occupied footprint cells cleanly with facing.
	var depot_f0 := sim.footprint_cells_for("cargo_depot", Vector2i(2, 2), 0)
	var depot_f1 := sim.footprint_cells_for("cargo_depot", Vector2i(2, 2), 1)
	check(depot_f0.size() == 2 and depot_f1.size() == 2 and depot_f0 != depot_f1,
		"Rotating 2x1 Cargo Depot must rotate its occupied footprint cells")


func test_missed_landing_window_and_heavy_pad_delivery() -> void:
	var sim := ColonySimulation.new()
	sim.credits = 5000.0
	var pad_cell := Vector2i(2, -4)
	check(sim.place("heavy_landing_pad", pad_cell, 0), "Place Heavy Landing Pad")
	var pad_id := int(sim.buildings[pad_cell]["id"])
	check(sim.deliveries.has(pad_id), "Heavy Landing Pad must register an independent delivery schedule")

	# Close both starter pad and heavy pad windows -> missed window, NO cargo delivered!
	sim.set_landing_window_open(ColonySimulation.STARTER_LANDING_PAD_CELL, false)
	check(sim.set_landing_window_open(pad_cell, false), "Closing landing window must succeed")
	var supplies_before := sim.supplies
	var interval := float(sim.deliveries[pad_id]["interval"])
	sim.advance_deliveries(interval)
	check(int(sim.deliveries[pad_id]["missed_windows"]) >= 1,
		"Closed landing window must increment missed_windows counter")
	check(is_equal_approx(sim.supplies, supplies_before),
		"Missed landing window on closed pad must produce no cargo delivery from that pad")

	# Re-open heavy pad landing window -> next cycle delivers +8 t supplies!
	sim.set_landing_window_open(pad_cell, true)
	var next_interval := float(sim.deliveries[pad_id]["interval"])
	var pre_open_supplies := sim.supplies
	sim.advance_deliveries(next_interval)
	check(is_equal_approx(sim.supplies - pre_open_supplies, 8.0),
		"Open Heavy Landing Pad window must deliver +8 t supplies (got %.1f)" % (sim.supplies - pre_open_supplies))


func test_cargo_depot_container_count_matches_stockpile() -> void:
	var sim := ColonySimulation.new()
	sim.credits = 5000.0
	var depot_cell := Vector2i(1, 0)
	check(sim.place("cargo_depot", depot_cell, 0), "Place 2x1 Cargo Depot")
	check(is_equal_approx(sim.cargo_storage_capacity(), 40.0),
		"Operational Cargo Depot must report 40 t cargo storage capacity")

	sim.supplies = 0.0
	check(sim.depot_container_count(depot_cell) == 0, "Empty stockpile must show 0 containers")
	sim.supplies = 4.0
	var c_low := sim.depot_container_count(depot_cell)
	sim.supplies = 16.0
	var c_mid := sim.depot_container_count(depot_cell)
	sim.supplies = 40.0
	var c_full := sim.depot_container_count(depot_cell)
	check(c_low > 0 and c_mid > c_low and c_full == 12,
		"Depot container count must scale monotonically with stockpile up to 12 (%d -> %d -> %d)" % [
			c_low, c_mid, c_full
		])


func test_multicell_save_load_round_trip() -> void:
	var sim := ColonySimulation.new()
	sim.credits = 5000.0
	var pad_cell := Vector2i(2, -4)
	var depot_cell := Vector2i(1, 0)
	check(sim.place("heavy_landing_pad", pad_cell, 0), "Place Heavy Landing Pad for save test")
	check(sim.place("cargo_depot", depot_cell, 0), "Place Cargo Depot for save test")
	sim.set_landing_window_open(pad_cell, false)
	sim.supplies = 14.0
	var exported := sim.export_state()

	var restored := ColonySimulation.new()
	var res := restored.import_state_detailed(exported)
	check(bool(res["ok"]), "Save with multi-cell structures must import cleanly: %s" % str(res.get("error", "")))
	for c in restored.footprint_cells_for("heavy_landing_pad", pad_cell, 0):
		check(restored.is_cell_occupied(c) and restored.anchor_for_cell(c) == pad_cell,
			"Restored 2x2 Heavy Landing Pad must rebuild cell_to_anchor for %s" % str(c))
	var pad_id := int(restored.buildings[pad_cell]["id"])
	check(not bool(restored.deliveries[pad_id]["window_open"]),
		"Landing window_open state must round-trip in save")
	check(restored.depot_container_count(depot_cell) == sim.depot_container_count(depot_cell),
		"Restored Cargo Depot container count must match stockpile")
