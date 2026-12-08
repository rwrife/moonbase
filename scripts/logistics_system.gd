class_name LogisticsSystem
extends RefCounted

## Deterministic supply logistics, Lunar Commodities Exchange (5 commodities +
## 5-year price/demand history + Earth macro events), export contracts,
## Funding Board commitments, comfort-gated tourism, and budget forecasting.
## Pure simulation state: no scene-tree or UI dependencies.

const COMMODITY_LLOX := "llox"
const COMMODITY_WATER := "water"
const COMMODITY_HELIUM3 := "helium3"
const COMMODITY_ELECTRONICS := "electronics"
const COMMODITY_MATERIALS := "materials"
const COMMODITIES: Array[String] = [
	COMMODITY_LLOX,
	COMMODITY_WATER,
	COMMODITY_HELIUM3,
	COMMODITY_ELECTRONICS,
	COMMODITY_MATERIALS,
]

const COMMODITY_DEFS: Dictionary = {
	COMMODITY_LLOX: {
		"name": "Liquid Oxygen (LLOX)",
		"base_price": 18.0,
		"import_price": 28.0,
		"unit_mass_t": 1.0,
		"min_mult": 0.65,
		"max_mult": 1.85,
	},
	COMMODITY_WATER: {
		"name": "Purified Water",
		"base_price": 14.0,
		"import_price": 24.0,
		"unit_mass_t": 1.0,
		"min_mult": 0.65,
		"max_mult": 1.75,
	},
	COMMODITY_HELIUM3: {
		"name": "Helium-3",
		"base_price": 65.0,
		"import_price": 95.0,
		"unit_mass_t": 0.5,
		"min_mult": 0.70,
		"max_mult": 2.10,
	},
	COMMODITY_ELECTRONICS: {
		"name": "Electronics",
		"base_price": 42.0,
		"import_price": 60.0,
		"unit_mass_t": 0.5,
		"min_mult": 0.75,
		"max_mult": 1.80,
	},
	COMMODITY_MATERIALS: {
		"name": "Processed Materials",
		"base_price": 16.0,
		"import_price": 26.0,
		"unit_mass_t": 1.0,
		"min_mult": 0.70,
		"max_mult": 1.65,
	},
}

const SUPPLIES_IMPORT_ITEM := "supplies"
const SUPPLIES_IMPORT_PRICE_PER_T := 22.0
const IMPORT_LAUNCH_FEE := 40.0
const IMPORT_ABORT_FEE_RATIO := 0.20
const IMPORT_TRANSIT_DAYS := 3
const LANDING_WINDOW_MAX_MASS_T := 20.0
const BASE_PAD_STORAGE_CAPACITY := 40.0
const MAX_HISTORY_CYCLES := 60  # 5 years at 12 cycles/year

const EVENT_STEADY := "steady_demand"
const EVENT_MARS_BOOM := "mars_mission_boom"
const EVENT_RECESSION := "earth_recession"
const EVENT_RIVAL_COMPETITION := "rival_consortium"
const EVENT_ORBITAL_SHORTAGE := "orbital_depot_shortage"

const MACRO_EVENTS: Dictionary = {
	EVENT_STEADY: {
		"title": "Steady Cislunar Demand",
		"description": "Routine Earth-Moon shipping cadence; baseline commodity pricing.",
		"duration_cycles": 1,
		"multipliers": {
			COMMODITY_LLOX: 1.0,
			COMMODITY_WATER: 1.0,
			COMMODITY_HELIUM3: 1.0,
			COMMODITY_ELECTRONICS: 1.0,
			COMMODITY_MATERIALS: 1.0,
		},
	},
	EVENT_MARS_BOOM: {
		"title": "Mars Transfer Window Boom",
		"description": "Orbital propellant depots bid aggressively for lunar LLOX and Water.",
		"duration_cycles": 2,
		"multipliers": {
			COMMODITY_LLOX: 1.45,
			COMMODITY_WATER: 1.30,
			COMMODITY_HELIUM3: 1.05,
			COMMODITY_ELECTRONICS: 1.15,
			COMMODITY_MATERIALS: 1.10,
		},
	},
	EVENT_RECESSION: {
		"title": "Earth Budget Contraction",
		"description": "Terrestrial downturn cools commodity bids and tightens commercial budgets.",
		"duration_cycles": 2,
		"multipliers": {
			COMMODITY_LLOX: 0.85,
			COMMODITY_WATER: 0.90,
			COMMODITY_HELIUM3: 0.80,
			COMMODITY_ELECTRONICS: 0.82,
			COMMODITY_MATERIALS: 0.85,
		},
	},
	EVENT_RIVAL_COMPETITION: {
		"title": "Rival Consortium Underselling",
		"description": "Competing lunar operator floods Materials and Water spot markets.",
		"duration_cycles": 2,
		"multipliers": {
			COMMODITY_LLOX: 0.95,
			COMMODITY_WATER: 0.78,
			COMMODITY_HELIUM3: 1.10,
			COMMODITY_ELECTRONICS: 0.92,
			COMMODITY_MATERIALS: 0.75,
		},
	},
	EVENT_ORBITAL_SHORTAGE: {
		"title": "Orbital Fuel & Fusion Shortage",
		"description": "Cislunar stations pay premium rates for Helium-3 and Electronics.",
		"duration_cycles": 2,
		"multipliers": {
			COMMODITY_LLOX: 1.20,
			COMMODITY_WATER: 1.05,
			COMMODITY_HELIUM3: 1.50,
			COMMODITY_ELECTRONICS: 1.30,
			COMMODITY_MATERIALS: 1.00,
		},
	},
}

const SPONSORS: Array[Dictionary] = [
	{"name": "Ares Mars Initiative", "focus": "profit", "preferred": COMMODITY_LLOX},
	{"name": "Geneva Science Directorate", "focus": "science", "preferred": COMMODITY_ELECTRONICS},
	{"name": "Terran Orbital Corp", "focus": "profit", "preferred": COMMODITY_HELIUM3},
	{"name": "Lunar Safety Authority", "focus": "safety", "preferred": COMMODITY_WATER},
	{"name": "Pacific Lunar Consortium", "focus": "profit", "preferred": COMMODITY_MATERIALS},
]

const BOARD_COMMITMENTS: Dictionary = {
	"science_charter": {
		"id": "science_charter",
		"title": "Science Pioneer Charter",
		"focus": "science",
		"description": "Generate +15 science before the next board review.",
		"metric": "science_delta",
		"target": 15.0,
		"bonus": 220.0,
		"penalty": 80.0,
	},
	"commercial_export": {
		"id": "commercial_export",
		"title": "Commercial Export Mandate",
		"focus": "profit",
		"description": "Ship +30 export units or fulfill an export contract before review.",
		"metric": "exports_delta",
		"target": 30.0,
		"bonus": 250.0,
		"penalty": 100.0,
	},
	"safety_first": {
		"id": "safety_first",
		"title": "Zero-Incident Safety Pledge",
		"focus": "safety",
		"description": "Maintain 100% safe crew and >= 80 morale on board review day.",
		"metric": "safety_and_morale",
		"target": 80.0,
		"bonus": 180.0,
		"penalty": 75.0,
	},
	"mars_propellant": {
		"id": "mars_propellant",
		"title": "Mars Propellant Reserve",
		"focus": "profit",
		"description": "Hold at least 20 units of LLOX + Water combined on board review day.",
		"metric": "propellant_stockpile",
		"target": 20.0,
		"bonus": 280.0,
		"penalty": 110.0,
	},
}

const DEFAULT_SEED := 19900412
const MAX_OFFERED_CONTRACTS := 3
const MAX_ACTIVE_CONTRACTS := 3
const TOURISM_MIN_MORALE := 75.0
const TOURISM_RATE_PER_BERTH := 6.0
const RESUPPLY_BURN_PER_CREW_PER_CYCLE := 0.5  # tonnes per crew per 30-day cycle

var rng_seed: int = DEFAULT_SEED
var _rng := RandomNumberGenerator.new()

## Commodity stockpiles keyed by commodity id (float units).
var stockpiles: Dictionary = {}
## Extra storage capacity granted by cargo depots (added to operational pad capacity).
var depot_storage_bonus: float = 0.0
## Current spot prices and demand multipliers per commodity.
var prices: Dictionary = {}
var demand: Dictionary = {}
## Active Earth macro event id and remaining cycles.
var active_event: String = EVENT_STEADY
var event_cycles_remaining: int = 1
## Rolling 5-year (60-cycle) market history entries:
## { "cycle": int, "event": String, "prices": Dictionary, "demand": Dictionary }
var market_history: Array[Dictionary] = []
var cycle_index: int = 0

## In-flight and recent Earth import orders.
var import_orders: Array[Dictionary] = []
var next_order_id: int = 1

## Offered, active, and resolved export contracts.
var contracts: Array[Dictionary] = []
var next_contract_id: int = 1

## Active Funding Board commitment (empty Dictionary when none selected).
var board_commitment: Dictionary = {}
var board_history: Array[Dictionary] = []

## Comfort-gated lunar tourism state.
var tourism_enabled: bool = false
var tourist_berths: int = 0
var tourism_revenue_total: float = 0.0

## Resupply mass burn tracking (t/cycle) with local food/spares offsets.
var resupply_burn_enabled: bool = false
var local_food_offset_t: float = 0.0
var local_spares_offset_t: float = 0.0
var last_cycle_resupply_deficit_t: float = 0.0


func _init() -> void:
	reset()


func reset(new_seed: int = DEFAULT_SEED) -> void:
	rng_seed = new_seed
	_rng = RandomNumberGenerator.new()
	_rng.seed = rng_seed
	stockpiles.clear()
	prices.clear()
	demand.clear()
	for cid in COMMODITIES:
		stockpiles[cid] = 0.0
		prices[cid] = float(COMMODITY_DEFS[cid]["base_price"])
		demand[cid] = 1.0
	depot_storage_bonus = 0.0
	active_event = EVENT_STEADY
	event_cycles_remaining = 1
	market_history.clear()
	cycle_index = 0
	import_orders.clear()
	next_order_id = 1
	contracts.clear()
	next_contract_id = 1
	board_commitment = {}
	board_history.clear()
	tourism_enabled = false
	tourist_berths = 0
	tourism_revenue_total = 0.0
	resupply_burn_enabled = false
	local_food_offset_t = 0.0
	local_spares_offset_t = 0.0
	last_cycle_resupply_deficit_t = 0.0
	_seed_initial_history()
	_refresh_contract_offers(1)


func _seed_initial_history() -> void:
	# Seed 12 pre-founding cycles (1 baseline year) so charts have immediate context,
	# growing up to MAX_HISTORY_CYCLES (5 years = 60 cycles) as the colony runs.
	for i in range(-11, 1):
		var hist_prices: Dictionary = {}
		var hist_demand: Dictionary = {}
		for cid in COMMODITIES:
			var def: Dictionary = COMMODITY_DEFS[cid]
			var jitter := snappedf(_rng.randf_range(0.90, 1.10), 0.01)
			hist_demand[cid] = jitter
			hist_prices[cid] = snappedf(float(def["base_price"]) * jitter, 0.1)
		market_history.append({
			"cycle": i,
			"event": EVENT_STEADY,
			"prices": hist_prices,
			"demand": hist_demand,
		})
	var latest: Dictionary = market_history[market_history.size() - 1]
	prices = (latest["prices"] as Dictionary).duplicate(true)
	demand = (latest["demand"] as Dictionary).duplicate(true)


static func is_valid_commodity(commodity: String) -> bool:
	return commodity in COMMODITIES


static func commodity_unit_mass(item: String) -> float:
	if item == SUPPLIES_IMPORT_ITEM:
		return 1.0
	if COMMODITY_DEFS.has(item):
		return float(COMMODITY_DEFS[item]["unit_mass_t"])
	return 1.0


func total_stockpile_units() -> float:
	var total := 0.0
	for cid in COMMODITIES:
		total += float(stockpiles.get(cid, 0.0))
	return total


func storage_capacity(operational_pad_count: int) -> float:
	return float(maxi(0, operational_pad_count)) * BASE_PAD_STORAGE_CAPACITY + maxf(0.0, depot_storage_bonus)


func available_storage(operational_pad_count: int) -> float:
	return maxf(0.0, storage_capacity(operational_pad_count) - total_stockpile_units())


## Adds produced/offloaded commodity units respecting storage capacity.
## Returns the actual amount stored (never exceeds capacity).
func add_commodity(commodity: String, amount: float, operational_pad_count: int) -> float:
	if not is_valid_commodity(commodity) or amount <= 0.0:
		return 0.0
	var room := available_storage(operational_pad_count)
	var accepted := minf(amount, room)
	if accepted <= 0.0:
		return 0.0
	stockpiles[commodity] = snappedf(float(stockpiles.get(commodity, 0.0)) + accepted, 0.01)
	return accepted


## Removes commodity units conservatively (never below 0).
func consume_commodity(commodity: String, amount: float) -> bool:
	if not is_valid_commodity(commodity) or amount <= 0.0:
		return false
	var current := float(stockpiles.get(commodity, 0.0))
	if current + 0.0001 < amount:
		return false
	stockpiles[commodity] = maxf(0.0, snappedf(current - amount, 0.01))
	return true


func spot_price(commodity: String) -> float:
	if not is_valid_commodity(commodity):
		return 0.0
	return float(prices.get(commodity, float(COMMODITY_DEFS[commodity]["base_price"])))


func import_quote(item: String, quantity: float) -> Dictionary:
	if quantity <= 0.0:
		return {"ok": false, "error": "Import quantity must be positive."}
	var unit_price := 0.0
	if item == SUPPLIES_IMPORT_ITEM:
		unit_price = SUPPLIES_IMPORT_PRICE_PER_T
	elif is_valid_commodity(item):
		unit_price = float(COMMODITY_DEFS[item]["import_price"]) * float(demand.get(item, 1.0))
	else:
		return {"ok": false, "error": "Unknown import item '%s'." % item}
	var mass_t := snappedf(quantity * commodity_unit_mass(item), 0.01)
	var cargo_cost := snappedf(quantity * unit_price, 0.1)
	var total_cost := snappedf(cargo_cost + IMPORT_LAUNCH_FEE, 0.1)
	return {
		"ok": true,
		"item": item,
		"quantity": quantity,
		"mass_t": mass_t,
		"cargo_cost": cargo_cost,
		"launch_fee": IMPORT_LAUNCH_FEE,
		"total_cost": total_cost,
	}


func in_flight_mass_for_pad(pad_id: int) -> float:
	var total := 0.0
	for order in import_orders:
		if str(order["status"]) == "in_flight" and int(order["pad_id"]) == pad_id:
			total += float(order["mass_t"])
	return total


## Validates and queues an Earth import order. Returns {ok, error, order, cost}.
## Caller (ColonySimulation) deducts `cost` only when ok == true.
func place_import_order(
		item: String,
		quantity: float,
		pad_id: int,
		current_day: int,
		available_credits: float,
		operational_pad_ids: Array[int]
) -> Dictionary:
	var quote := import_quote(item, quantity)
	if not bool(quote["ok"]):
		return quote
	if not (pad_id in operational_pad_ids):
		return {"ok": false, "error": "Target landing pad #%d is not operational." % pad_id}
	var mass_t := float(quote["mass_t"])
	var scheduled_mass := in_flight_mass_for_pad(pad_id)
	if scheduled_mass + mass_t > LANDING_WINDOW_MAX_MASS_T + 0.0001:
		return {
			"ok": false,
			"error": "Landing window payload limit exceeded on pad #%d (%.1f/%.1f t)." % [
				pad_id, scheduled_mass + mass_t, LANDING_WINDOW_MAX_MASS_T
			],
		}
	if item != SUPPLIES_IMPORT_ITEM:
		var room := available_storage(operational_pad_ids.size())
		if quantity > room + 0.0001:
			return {
				"ok": false,
				"error": "Insufficient cargo storage headroom (%.1f available, need %.1f)." % [room, quantity],
			}
	var total_cost := float(quote["total_cost"])
	if available_credits + 0.0001 < total_cost:
		return {
			"ok": false,
			"error": "Insufficient credits for Earth import (need %.1f cr)." % total_cost,
		}
	var order := {
		"id": next_order_id,
		"item": item,
		"quantity": quantity,
		"mass_t": mass_t,
		"cost_paid": total_cost,
		"pad_id": pad_id,
		"ordered_day": current_day,
		"arrival_day": current_day + IMPORT_TRANSIT_DAYS,
		"status": "in_flight",
		"settled": false,
		"reason": "In transit to Landing pad #%d" % pad_id,
	}
	next_order_id += 1
	import_orders.append(order)
	return {"ok": true, "error": "", "order": order.duplicate(true), "cost": total_cost}


## Reroutes a missed-window shipment to another operational pad (explicit recovery).
func reroute_import_order(
		order_id: int,
		new_pad_id: int,
		current_day: int,
		operational_pad_ids: Array[int]
) -> Dictionary:
	if not (new_pad_id in operational_pad_ids):
		return {"ok": false, "error": "Reroute target pad #%d is not operational." % new_pad_id}
	for order in import_orders:
		if int(order["id"]) != order_id:
			continue
		if str(order["status"]) != "missed_window" or bool(order["settled"]):
			return {"ok": false, "error": "Import #%d is not awaiting reroute." % order_id}
		var mass_t := float(order["mass_t"])
		if in_flight_mass_for_pad(new_pad_id) + mass_t > LANDING_WINDOW_MAX_MASS_T + 0.0001:
			return {"ok": false, "error": "Reroute pad #%d exceeds payload window limit." % new_pad_id}
		order["pad_id"] = new_pad_id
		order["arrival_day"] = current_day + 1
		order["status"] = "in_flight"
		order["reason"] = "Rerouted to Landing pad #%d" % new_pad_id
		return {"ok": true, "error": "", "order": order.duplicate(true)}
	return {"ok": false, "error": "Import order #%d not found." % order_id}


## Cancels a missed-window shipment and returns partial refund (minus abort fee).
func cancel_missed_import(order_id: int) -> Dictionary:
	for order in import_orders:
		if int(order["id"]) != order_id:
			continue
		if str(order["status"]) != "missed_window" or bool(order["settled"]):
			return {"ok": false, "error": "Import #%d cannot be cancelled." % order_id}
		var refund := snappedf(float(order["cost_paid"]) * (1.0 - IMPORT_ABORT_FEE_RATIO), 0.1)
		order["status"] = "cancelled"
		order["settled"] = true
		order["reason"] = "Aborted after missed window (%.1f cr refunded)" % refund
		return {"ok": true, "error": "", "refund": refund, "order": order.duplicate(true)}
	return {"ok": false, "error": "Import order #%d not found." % order_id}


## Spot-sells a stockpiled commodity via an operational landing pad.
## Strictly conserves cargo and rejects when no operational pad exists.
func export_commodity_spot(
		commodity: String,
		quantity: float,
		operational_pad_count: int
) -> Dictionary:
	if not is_valid_commodity(commodity):
		return {"ok": false, "error": "Unknown commodity '%s'." % commodity}
	if quantity <= 0.0:
		return {"ok": false, "error": "Export quantity must be positive."}
	if operational_pad_count <= 0:
		return {"ok": false, "error": "An operational landing pad is required to export cargo."}
	if not consume_commodity(commodity, quantity):
		return {
			"ok": false,
			"error": "Insufficient %s in stockpile (have %.1f, need %.1f)." % [
				commodity, float(stockpiles.get(commodity, 0.0)), quantity
			],
		}
	var revenue := snappedf(quantity * spot_price(commodity), 0.1)
	return {
		"ok": true,
		"error": "",
		"commodity": commodity,
		"quantity": quantity,
		"revenue": revenue,
	}


func get_offered_contracts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c in contracts:
		if str(c["status"]) == "offered":
			out.append(c.duplicate(true))
	return out


func get_active_contracts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c in contracts:
		if str(c["status"]) == "active":
			out.append(c.duplicate(true))
	return out


func accept_contract(contract_id: int) -> Dictionary:
	var active_count := 0
	for c in contracts:
		if str(c["status"]) == "active":
			active_count += 1
	if active_count >= MAX_ACTIVE_CONTRACTS:
		return {"ok": false, "error": "Maximum active contracts (%d) reached." % MAX_ACTIVE_CONTRACTS}
	for c in contracts:
		if int(c["id"]) != contract_id:
			continue
		if str(c["status"]) != "offered":
			return {"ok": false, "error": "Contract #%d is no longer available." % contract_id}
		c["status"] = "active"
		return {"ok": true, "error": "", "contract": c.duplicate(true)}
	return {"ok": false, "error": "Contract #%d not found." % contract_id}


## Fulfills an active contract: checks pad, conserves cargo, pays reward strictly once.
func fulfill_contract(contract_id: int, operational_pad_count: int) -> Dictionary:
	if operational_pad_count <= 0:
		return {"ok": false, "error": "An operational landing pad is required to dispatch contract cargo."}
	for c in contracts:
		if int(c["id"]) != contract_id:
			continue
		if str(c["status"]) != "active" or bool(c.get("settled", false)):
			return {"ok": false, "error": "Contract #%d is not active or already settled." % contract_id}
		var cid := str(c["commodity"])
		var qty := float(c["quantity"])
		if not consume_commodity(cid, qty):
			return {
				"ok": false,
				"error": "Need %.1f %s in stockpile to fulfill contract #%d (have %.1f)." % [
					qty, cid, contract_id, float(stockpiles.get(cid, 0.0))
				],
			}
		c["status"] = "fulfilled"
		c["settled"] = true
		return {
			"ok": true,
			"error": "",
			"reward": float(c["reward"]),
			"science_bonus": float(c.get("science_bonus", 0.0)),
			"quantity": qty,
			"commodity": cid,
			"contract": c.duplicate(true),
		}
	return {"ok": false, "error": "Contract #%d not found." % contract_id}


## Commits the colony to a Funding Board milestone for the current cycle.
func commit_to_board(
		commitment_id: String,
		current_day: int,
		cycle_days: int,
		baseline_science: float,
		baseline_exports: float
) -> Dictionary:
	if not BOARD_COMMITMENTS.has(commitment_id):
		return {"ok": false, "error": "Unknown Funding Board commitment '%s'." % commitment_id}
	if not board_commitment.is_empty() and not bool(board_commitment.get("settled", false)):
		return {"ok": false, "error": "A Funding Board commitment is already active for this cycle."}
	var def: Dictionary = BOARD_COMMITMENTS[commitment_id]
	var next_review_day := ((int((current_day - 1) / cycle_days)) + 1) * cycle_days + 1
	board_commitment = {
		"id": commitment_id,
		"title": str(def["title"]),
		"focus": str(def["focus"]),
		"metric": str(def["metric"]),
		"target": float(def["target"]),
		"bonus": float(def["bonus"]),
		"penalty": float(def["penalty"]),
		"committed_day": current_day,
		"review_day": next_review_day,
		"baseline_science": baseline_science,
		"baseline_exports": baseline_exports,
		"contracts_fulfilled_start": _count_fulfilled_contracts(),
		"settled": false,
		"outcome": "active",
	}
	return {"ok": true, "error": "", "commitment": board_commitment.duplicate(true)}


func _count_fulfilled_contracts() -> int:
	var count := 0
	for c in contracts:
		if str(c["status"]) == "fulfilled":
			count += 1
	return count


func set_tourism(enabled: bool, berths: int = 2) -> void:
	tourism_enabled = enabled
	tourist_berths = maxi(0, berths) if enabled else 0


func calculate_resupply_burn_t(crew_count: int) -> float:
	var gross := float(maxi(0, crew_count)) * RESUPPLY_BURN_PER_CREW_PER_CYCLE
	var offset := maxf(0.0, local_food_offset_t) + maxf(0.0, local_spares_offset_t)
	return maxf(0.0, snappedf(gross - offset, 0.01))


func calculate_daily_tourism_revenue(
		crew_safe: bool,
		morale: float,
		spare_habitat_berths: int
) -> float:
	if not tourism_enabled or tourist_berths <= 0:
		return 0.0
	if not crew_safe or morale < TOURISM_MIN_MORALE:
		return 0.0
	var active_berths := mini(tourist_berths, maxi(0, spare_habitat_berths))
	if active_berths <= 0:
		return 0.0
	# Comfort scales from 1.0x at 75 morale up to 1.5x at 100 morale.
	var comfort_mult := 1.0 + clampf((morale - TOURISM_MIN_MORALE) / 50.0, 0.0, 0.5)
	return snappedf(float(active_berths) * TOURISM_RATE_PER_BERTH * comfort_mult, 0.1)


## Advances daily logistics: resolves arrivals, contract deadlines, tourism,
## board commitment review, and cycle-boundary market updates.
## Returns a result Dictionary for ColonySimulation to apply atomically.
func step_day(context: Dictionary) -> Dictionary:
	var current_day: int = int(context.get("day", 1))
	var cycle_days: int = maxi(1, int(context.get("cycle_days", 30)))
	var operational_pad_ids: Array[int] = []
	for pid in context.get("operational_pad_ids", []):
		operational_pad_ids.append(int(pid))
	var crew_count: int = int(context.get("crew", 0))
	var crew_safe: bool = bool(context.get("crew_safe", false))
	var morale: float = float(context.get("morale", 85.0))
	var spare_berths: int = int(context.get("spare_habitat_berths", 0))
	var current_science: float = float(context.get("science", 0.0))
	var current_exports: float = float(context.get("exports", 0.0))
	var current_supplies: float = float(context.get("supplies", 0.0))

	var credits_delta := 0.0
	var supplies_delta := 0.0
	var reports: Array[String] = []

	# 1. Resolve arriving Earth import orders.
	for order in import_orders:
		if str(order["status"]) != "in_flight" or bool(order["settled"]):
			continue
		if current_day < int(order["arrival_day"]):
			continue
		var pad_id := int(order["pad_id"])
		var item := str(order["item"])
		var qty := float(order["quantity"])
		if not (pad_id in operational_pad_ids):
			order["status"] = "missed_window"
			order["reason"] = "Landing pad #%d unavailable; reroute or abort." % pad_id
			reports.append(
				"Import #%d missed landing window at pad #%d (pad offline). Reroute or cancel for partial refund." % [
					int(order["id"]), pad_id
				]
			)
			continue
		if item == SUPPLIES_IMPORT_ITEM:
			supplies_delta += qty
			order["status"] = "delivered"
			order["settled"] = true
			order["reason"] = "Delivered %.1f t supplies to pad #%d" % [qty, pad_id]
			reports.append("Earth import #%d delivered %.1f t supplies to Landing pad #%d." % [
				int(order["id"]), qty, pad_id
			])
		else:
			var room := available_storage(operational_pad_ids.size())
			if room + 0.0001 < qty:
				order["status"] = "missed_window"
				order["reason"] = "Cargo storage full; free space and reroute or abort."
				reports.append(
					"Import #%d held in orbit: insufficient cargo storage (%.1f free, need %.1f)." % [
						int(order["id"]), room, qty
					]
				)
				continue
			add_commodity(item, qty, operational_pad_ids.size())
			order["status"] = "delivered"
			order["settled"] = true
			order["reason"] = "Delivered %.1f %s to pad #%d" % [qty, item, pad_id]
			reports.append("Earth import #%d delivered %.1f %s to Landing pad #%d." % [
				int(order["id"]), qty, item, pad_id
			])

	# 2. Enforce contract deadlines (apply penalty strictly once) and expire old offers.
	for c in contracts:
		var status := str(c["status"])
		if status == "active" and not bool(c.get("settled", false)) and current_day > int(c["deadline_day"]):
			var pen := float(c["penalty"])
			c["status"] = "failed"
			c["settled"] = true
			credits_delta -= pen
			reports.append("Contract #%d (%s) missed deadline: -%.0f cr penalty applied." % [
				int(c["id"]), str(c["title"]), pen
			])
		elif status == "offered" and current_day > int(c["offer_expires_day"]):
			c["status"] = "expired"

	# 3. Comfort-gated tourism revenue.
	var tourism_rev := calculate_daily_tourism_revenue(crew_safe, morale, spare_berths)
	if tourism_rev > 0.0:
		credits_delta += tourism_rev
		tourism_revenue_total = snappedf(tourism_revenue_total + tourism_rev, 0.1)

	# 4. Funding Board commitment review (evaluated strictly once on review_day).
	if not board_commitment.is_empty() and not bool(board_commitment.get("settled", false)):
		if current_day >= int(board_commitment["review_day"]):
			var met := _evaluate_board_commitment(
				board_commitment, current_science, current_exports, crew_safe, morale
			)
			board_commitment["settled"] = true
			if met:
				var bonus := float(board_commitment["bonus"])
				board_commitment["outcome"] = "met"
				credits_delta += bonus
				reports.append("Funding Board commitment '%s' met: +%.0f cr milestone grant!" % [
					str(board_commitment["title"]), bonus
				])
			else:
				var penalty := float(board_commitment["penalty"])
				board_commitment["outcome"] = "missed"
				credits_delta -= penalty
				reports.append("Funding Board commitment '%s' missed: -%.0f cr penalty." % [
					str(board_commitment["title"]), penalty
				])
			board_history.append(board_commitment.duplicate(true))
			if board_history.size() > 20:
				board_history.remove_at(0)

	# 5. Cycle boundary: update market, macro events, contract offers, and optional resupply burn.
	if current_day > 1 and (current_day - 1) % cycle_days == 0:
		var market_msg := _advance_market_cycle(current_day)
		if not market_msg.is_empty():
			reports.append(market_msg)
		_refresh_contract_offers(current_day)
		if resupply_burn_enabled and crew_count > 0:
			var burn_t := calculate_resupply_burn_t(crew_count)
			var available_t := maxf(0.0, current_supplies + supplies_delta)
			var consumed_t := minf(burn_t, available_t)
			supplies_delta -= consumed_t
			last_cycle_resupply_deficit_t = maxf(0.0, snappedf(burn_t - consumed_t, 0.01))
			if last_cycle_resupply_deficit_t > 0.0:
				reports.append(
					"Resupply shortfall: %.1f t unfulfilled this cycle (order Earth imports or build offsets)." % last_cycle_resupply_deficit_t
				)
		else:
			last_cycle_resupply_deficit_t = 0.0

	return {
		"credits_delta": snappedf(credits_delta, 0.1),
		"supplies_delta": snappedf(supplies_delta, 0.01),
		"tourism_revenue": tourism_rev,
		"reports": reports,
	}


func _evaluate_board_commitment(
		commitment: Dictionary,
		current_science: float,
		current_exports: float,
		crew_safe: bool,
		morale: float
) -> bool:
	var metric := str(commitment["metric"])
	var target := float(commitment["target"])
	match metric:
		"science_delta":
			return (current_science - float(commitment["baseline_science"])) >= target - 0.0001
		"exports_delta":
			var delta := current_exports - float(commitment["baseline_exports"])
			var fulfilled_delta := _count_fulfilled_contracts() - int(commitment.get("contracts_fulfilled_start", 0))
			return delta >= target - 0.0001 or fulfilled_delta >= 1
		"safety_and_morale":
			return crew_safe and morale >= target - 0.0001
		"propellant_stockpile":
			var combined := float(stockpiles.get(COMMODITY_LLOX, 0.0)) + float(stockpiles.get(COMMODITY_WATER, 0.0))
			return combined >= target - 0.0001
	return false


func _advance_market_cycle(_current_day: int) -> String:
	cycle_index += 1
	event_cycles_remaining -= 1
	var event_notice := ""
	if event_cycles_remaining <= 0:
		var event_keys: Array[String] = [
			EVENT_STEADY,
			EVENT_MARS_BOOM,
			EVENT_RECESSION,
			EVENT_RIVAL_COMPETITION,
			EVENT_ORBITAL_SHORTAGE,
		]
		var idx := _rng.randi_range(0, event_keys.size() - 1)
		active_event = event_keys[idx]
		var ev_def: Dictionary = MACRO_EVENTS[active_event]
		event_cycles_remaining = int(ev_def["duration_cycles"])
		if active_event != EVENT_STEADY:
			event_notice = "Market Ticker: %s — %s" % [str(ev_def["title"]), str(ev_def["description"])]

	var ev_mults: Dictionary = MACRO_EVENTS[active_event]["multipliers"]
	for cid in COMMODITIES:
		var def: Dictionary = COMMODITY_DEFS[cid]
		var ev_m := float(ev_mults.get(cid, 1.0))
		var noise := _rng.randf_range(0.92, 1.08)
		var prev_d := float(demand.get(cid, 1.0))
		# Mean-reverting stochastic demand modulated by Earth macro event.
		var next_d := clampf(
			prev_d * 0.35 + (ev_m * noise) * 0.65,
			float(def["min_mult"]),
			float(def["max_mult"])
		)
		demand[cid] = snappedf(next_d, 0.02)
		prices[cid] = snappedf(float(def["base_price"]) * float(demand[cid]), 0.1)

	market_history.append({
		"cycle": cycle_index,
		"event": active_event,
		"prices": prices.duplicate(true),
		"demand": demand.duplicate(true),
	})
	while market_history.size() > MAX_HISTORY_CYCLES:
		market_history.remove_at(0)
	return event_notice


func _refresh_contract_offers(current_day: int) -> void:
	var open_offers := 0
	for c in contracts:
		if str(c["status"]) == "offered":
			open_offers += 1
	while open_offers < MAX_OFFERED_CONTRACTS:
		var sponsor_def: Dictionary = SPONSORS[_rng.randi_range(0, SPONSORS.size() - 1)]
		var cid := str(sponsor_def["preferred"])
		var qty := float(_rng.randi_range(6, 18))
		var unit_p := spot_price(cid)
		# Contract pays a 20% premium over spot; penalty is 35% of reward.
		var reward := snappedf(qty * unit_p * 1.20, 1.0)
		var penalty := snappedf(reward * 0.35, 1.0)
		var duration := _rng.randi_range(12, 24)
		var focus := str(sponsor_def["focus"])
		var sci_bonus := 4.0 if focus == "science" else 0.0
		contracts.append({
			"id": next_contract_id,
			"sponsor": str(sponsor_def["name"]),
			"title": "%s: %.0f %s" % [str(sponsor_def["name"]), qty, cid.to_upper()],
			"commodity": cid,
			"quantity": qty,
			"reward": reward,
			"penalty": penalty,
			"science_bonus": sci_bonus,
			"focus": focus,
			"offered_day": current_day,
			"offer_expires_day": current_day + 20,
			"deadline_day": current_day + duration,
			"status": "offered",
			"settled": false,
		})
		next_contract_id += 1
		open_offers += 1


## Forecasts budget solvency and compares profit/science/safety tradeoffs.
func forecast_budget(context: Dictionary) -> Dictionary:
	var credits: float = float(context.get("credits", 0.0))
	var daily_upkeep: float = float(context.get("daily_upkeep", 0.0))
	var daily_export_income: float = float(context.get("daily_export_income", 0.0))
	var crew_count: int = int(context.get("crew", 0))
	var crew_safe: bool = bool(context.get("crew_safe", false))
	var morale: float = float(context.get("morale", 85.0))
	var spare_berths: int = int(context.get("spare_habitat_berths", 0))

	var daily_tourism := calculate_daily_tourism_revenue(crew_safe, morale, spare_berths)
	var daily_net := snappedf(daily_export_income + daily_tourism - daily_upkeep, 0.1)
	var days_to_deficit := -1
	if daily_net < -0.0001:
		days_to_deficit = 0 if credits <= 0.0 else int(ceil(credits / absf(daily_net)))

	var pending_contract_rewards := 0.0
	var pending_contract_penalties := 0.0
	for c in contracts:
		if str(c["status"]) == "active" and not bool(c.get("settled", false)):
			pending_contract_rewards += float(c["reward"])
			pending_contract_penalties += float(c["penalty"])

	var board_bonus := 0.0
	var board_penalty := 0.0
	if not board_commitment.is_empty() and not bool(board_commitment.get("settled", false)):
		board_bonus = float(board_commitment["bonus"])
		board_penalty = float(board_commitment["penalty"])

	return {
		"credits": credits,
		"daily_upkeep": daily_upkeep,
		"daily_export_income": daily_export_income,
		"daily_tourism_income": daily_tourism,
		"daily_net": daily_net,
		"projected_30d_delta": snappedf(daily_net * 30.0, 0.1),
		"days_to_deficit": days_to_deficit,
		"deficit_risk": days_to_deficit >= 0 and days_to_deficit <= 30,
		"pending_contract_rewards": pending_contract_rewards,
		"pending_contract_penalties": pending_contract_penalties,
		"board_projected_bonus": board_bonus,
		"board_projected_penalty": board_penalty,
		"resupply_burn_per_cycle_t": calculate_resupply_burn_t(crew_count),
		"active_event": active_event,
		"tradeoffs": {
			"profit": "Active contracts (+%.0f cr potential, -%.0f cr risk); spot LLOX %.1f cr." % [
				pending_contract_rewards, pending_contract_penalties, spot_price(COMMODITY_LLOX)
			],
			"science": "Science contracts and Science Pioneer board charter (+220 cr milestone).",
			"safety": "Zero-Incident Safety Pledge (+180 cr) and comfort-gated tourism (%.1f cr/d)." % daily_tourism,
		},
	}


func export_state() -> Dictionary:
	return {
		"rng_seed": rng_seed,
		"rng_state": str(_rng.state),
		"stockpiles": stockpiles.duplicate(true),
		"depot_storage_bonus": depot_storage_bonus,
		"prices": prices.duplicate(true),
		"demand": demand.duplicate(true),
		"active_event": active_event,
		"event_cycles_remaining": event_cycles_remaining,
		"market_history": market_history.duplicate(true),
		"cycle_index": cycle_index,
		"import_orders": import_orders.duplicate(true),
		"next_order_id": next_order_id,
		"contracts": contracts.duplicate(true),
		"next_contract_id": next_contract_id,
		"board_commitment": board_commitment.duplicate(true),
		"board_history": board_history.duplicate(true),
		"tourism_enabled": tourism_enabled,
		"tourist_berths": tourist_berths,
		"tourism_revenue_total": tourism_revenue_total,
		"resupply_burn_enabled": resupply_burn_enabled,
		"local_food_offset_t": local_food_offset_t,
		"local_spares_offset_t": local_spares_offset_t,
		"last_cycle_resupply_deficit_t": last_cycle_resupply_deficit_t,
	}


func import_state(data: Dictionary) -> void:
	reset(int(data.get("rng_seed", DEFAULT_SEED)))
	if data.has("rng_state"):
		_rng.state = str(data["rng_state"]).to_int()
	if data.get("stockpiles") is Dictionary:
		for cid in COMMODITIES:
			stockpiles[cid] = maxf(0.0, float((data["stockpiles"] as Dictionary).get(cid, 0.0)))
	depot_storage_bonus = maxf(0.0, float(data.get("depot_storage_bonus", 0.0)))
	if data.get("prices") is Dictionary:
		for cid in COMMODITIES:
			prices[cid] = maxf(1.0, float((data["prices"] as Dictionary).get(cid, COMMODITY_DEFS[cid]["base_price"])))
	if data.get("demand") is Dictionary:
		for cid in COMMODITIES:
			demand[cid] = maxf(0.1, float((data["demand"] as Dictionary).get(cid, 1.0)))
	var ev := str(data.get("active_event", EVENT_STEADY))
	active_event = ev if MACRO_EVENTS.has(ev) else EVENT_STEADY
	event_cycles_remaining = maxi(0, int(data.get("event_cycles_remaining", 1)))
	cycle_index = int(data.get("cycle_index", 0))
	market_history.clear()
	if data.get("market_history") is Array:
		for entry in data["market_history"]:
			if entry is Dictionary:
				market_history.append((entry as Dictionary).duplicate(true))
	if market_history.is_empty():
		_seed_initial_history()
	import_orders.clear()
	if data.get("import_orders") is Array:
		for order in data["import_orders"]:
			if order is Dictionary:
				import_orders.append((order as Dictionary).duplicate(true))
	next_order_id = maxi(1, int(data.get("next_order_id", 1)))
	contracts.clear()
	if data.get("contracts") is Array:
		for c in data["contracts"]:
			if c is Dictionary:
				contracts.append((c as Dictionary).duplicate(true))
	next_contract_id = maxi(1, int(data.get("next_contract_id", 1)))
	board_commitment = (data["board_commitment"] as Dictionary).duplicate(true) if data.get("board_commitment") is Dictionary else {}
	board_history.clear()
	if data.get("board_history") is Array:
		for bh in data["board_history"]:
			if bh is Dictionary:
				board_history.append((bh as Dictionary).duplicate(true))
	tourism_enabled = bool(data.get("tourism_enabled", false))
	tourist_berths = maxi(0, int(data.get("tourist_berths", 0)))
	tourism_revenue_total = maxf(0.0, float(data.get("tourism_revenue_total", 0.0)))
	resupply_burn_enabled = bool(data.get("resupply_burn_enabled", false))
	local_food_offset_t = maxf(0.0, float(data.get("local_food_offset_t", 0.0)))
	local_spares_offset_t = maxf(0.0, float(data.get("local_spares_offset_t", 0.0)))
	last_cycle_resupply_deficit_t = maxf(0.0, float(data.get("last_cycle_resupply_deficit_t", 0.0)))
