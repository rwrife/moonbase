class_name IndustrySystem
extends RefCounted

## Deterministic simulation backend for Phase 2 extended lunar industry roster,
## 5-commodity production, support facilities, Helium-3 fusion fuel, live
## market/event ticker, and Electromagnetic Mass Driver orbital exports (#35).

const COMMODITY_LLOX := "llox"
const COMMODITY_WATER := "water"
const COMMODITY_HE3 := "he3"
const COMMODITY_ELECTRONICS := "electronics"
const COMMODITY_MATERIALS := "materials"

const COMMODITIES: Array[String] = [
	COMMODITY_LLOX,
	COMMODITY_WATER,
	COMMODITY_HE3,
	COMMODITY_ELECTRONICS,
	COMMODITY_MATERIALS,
]

const BASE_PRICES: Dictionary = {
	COMMODITY_LLOX: 16.0,
	COMMODITY_WATER: 14.0,
	COMMODITY_HE3: 65.0,
	COMMODITY_ELECTRONICS: 48.0,
	COMMODITY_MATERIALS: 26.0,
}

const MARKET_EVENTS: Array[Dictionary] = [
	{
		"id": "leo_propellant_surge",
		"headline": "LEO depot refuel surge: LLOX spot prices +25%.",
		"commodity": COMMODITY_LLOX,
		"multiplier": 1.25,
	},
	{
		"id": "orbital_water_contract",
		"headline": "Cislunar station expansion: Purified Water +20%.",
		"commodity": COMMODITY_WATER,
		"multiplier": 1.20,
	},
	{
		"id": "earth_fusion_grid",
		"headline": "Earth clean-fusion grid tender: Helium-3 +30%.",
		"commodity": COMMODITY_HE3,
		"multiplier": 1.30,
	},
	{
		"id": "avionics_shortage",
		"headline": "Deep-space avionics shortage: Lunar Electronics +25%.",
		"commodity": COMMODITY_ELECTRONICS,
		"multiplier": 1.25,
	},
	{
		"id": "solar_array_boom",
		"headline": "Orbital solar power boom: Lunar Materials +20%.",
		"commodity": COMMODITY_MATERIALS,
		"multiplier": 1.20,
	},
]

const SHUTTLE_NET_RATE := 0.65
const MASS_DRIVER_NET_RATE := 0.95
const SHUTTLE_DAILY_CAPACITY_PER_PAD := 10.0
const MASS_DRIVER_DEFAULT_CAPACITY := 25.0
const ENDGAME_MASS_DRIVER_TARGET := 250.0

const GREENHOUSE_FOOD_SAVINGS := 12.0
const GREENHOUSE_SUPPLY_OFFSET := 0.25
const GREENHOUSE_MORALE_BONUS := 0.20
const MAX_GREENHOUSE_MORALE_BONUS := 0.60

const MAX_REPAIR_SPEED_MULTIPLIER := 2.5
const MAX_SPARE_PARTS_DISCOUNT := 0.60

var market_seed: int = 2077
var commodities: Dictionary = {}
var current_prices: Dictionary = {}
var active_market_event: Dictionary = {}
var market_event_days_left: int = 0

var ticker_unlocked: bool = false
var observatory_count: int = 0
var greenhouse_count: int = 0
var maintenance_count: int = 0
var active_fusion_reactors: int = 0
var active_mass_drivers: int = 0
var operational_pads: int = 0
var mass_driver_daily_capacity: float = 0.0
var shuttle_daily_capacity: float = 0.0

var fusion_fuel_starved: bool = false
var mass_driver_exported_today: float = 0.0
var shuttle_exported_today: float = 0.0
var mass_driver_exports_total: float = 0.0
var endgame_complete: bool = false

var last_summary: Dictionary = {}


func _init() -> void:
	reset()


func reset(new_seed: int = 2077) -> void:
	market_seed = new_seed
	commodities = {}
	current_prices = {}
	for cid in COMMODITIES:
		commodities[cid] = 0.0
		current_prices[cid] = float(BASE_PRICES[cid])
	active_market_event = {}
	market_event_days_left = 0
	ticker_unlocked = false
	observatory_count = 0
	greenhouse_count = 0
	maintenance_count = 0
	active_fusion_reactors = 0
	active_mass_drivers = 0
	operational_pads = 0
	mass_driver_daily_capacity = 0.0
	shuttle_daily_capacity = 0.0
	fusion_fuel_starved = false
	mass_driver_exported_today = 0.0
	shuttle_exported_today = 0.0
	mass_driver_exports_total = 0.0
	endgame_complete = false
	last_summary = _build_summary()


func _is_operational(building: Dictionary) -> bool:
	return (
		float(building.get("build_progress", 1.0)) >= 1.0
		and str(building.get("condition", "operational")) == "operational"
		and not bool(building.get("isolated", false))
	)


func _sorted_cells(dict: Dictionary) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for key: Variant in dict.keys():
		if key is Vector2i:
			cells.append(key as Vector2i)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.x != b.x else a.y < b.y
	)
	return cells


func get_repair_speed_multiplier() -> float:
	if maintenance_count <= 0:
		return 1.0
	return minf(MAX_REPAIR_SPEED_MULTIPLIER, 1.0 + float(maintenance_count) * 0.5)


func get_repair_cost_multiplier() -> float:
	if maintenance_count <= 0:
		return 1.0
	var discount := minf(MAX_SPARE_PARTS_DISCOUNT, float(maintenance_count) * 0.35)
	return 1.0 - discount


func get_observatory_grant_bonus(buildings: Dictionary, catalog: Dictionary = BuildingCatalog.DATA) -> float:
	var bonus := 0.0
	for cell in _sorted_cells(buildings):
		var b: Dictionary = buildings[cell]
		if not _is_operational(b) or not bool(b.get("active", false)):
			continue
		var kind := BuildingCatalog.canonical_kind(str(b.get("kind", "")))
		if catalog.has(kind):
			bonus += float((catalog[kind] as Dictionary).get("science_grant_bonus", 0.0))
	return bonus


func refresh_facilities(buildings: Dictionary, catalog: Dictionary = BuildingCatalog.DATA) -> Dictionary:
	ticker_unlocked = false
	observatory_count = 0
	greenhouse_count = 0
	maintenance_count = 0
	active_fusion_reactors = 0
	active_mass_drivers = 0
	operational_pads = 0
	mass_driver_daily_capacity = 0.0
	shuttle_daily_capacity = 0.0

	for cell in _sorted_cells(buildings):
		var b: Dictionary = buildings[cell]
		if not _is_operational(b):
			continue
		var kind := BuildingCatalog.canonical_kind(str(b.get("kind", "")))
		if kind == "landing_pad":
			operational_pads += 1
			shuttle_daily_capacity += SHUTTLE_DAILY_CAPACITY_PER_PAD
		if not bool(b.get("active", false)):
			continue
		if not catalog.has(kind):
			continue
		var def: Dictionary = catalog[kind]
		if bool(def.get("unlocks_market_ticker", false)):
			ticker_unlocked = true
		if kind == "observatory":
			observatory_count += 1
		elif kind == "greenhouse":
			greenhouse_count += 1
		elif kind == "maintenance_facility":
			maintenance_count += 1
		elif kind == "fusion_reactor":
			active_fusion_reactors += 1
		elif kind == "mass_driver":
			active_mass_drivers += 1
			mass_driver_daily_capacity += float(def.get("mass_driver_capacity", MASS_DRIVER_DEFAULT_CAPACITY))

	last_summary = _build_summary()
	return last_summary


func _update_market_prices(day: int) -> void:
	if market_event_days_left > 0:
		market_event_days_left -= 1
		if market_event_days_left == 0:
			active_market_event = {}
	elif day > 1 and (day % 6) == 0:
		var idx := int(abs(market_seed + day * 13)) % MARKET_EVENTS.size()
		active_market_event = (MARKET_EVENTS[idx] as Dictionary).duplicate(true)
		market_event_days_left = 4

	var event_cid := str(active_market_event.get("commodity", ""))
	var event_mult := float(active_market_event.get("multiplier", 1.0))

	for i in range(COMMODITIES.size()):
		var cid := COMMODITIES[i]
		var base := float(BASE_PRICES[cid])
		# Deterministic gentle oscillation (+/- 12%) per commodity.
		var phase := float(day) * 0.45 + float(i) * 1.3 + float(market_seed % 17) * 0.2
		var drift := 1.0 + sin(phase) * 0.12
		var mult := drift * (event_mult if cid == event_cid else 1.0)
		current_prices[cid] = snappedf(maxf(1.0, base * mult), 0.1)


func get_market_ticker() -> Dictionary:
	if not ticker_unlocked:
		return {
			"unlocked": false,
			"reason": "Build an active Communications Array to unlock live market/event ticker.",
			"prices": {},
			"active_event": {},
			"event_days_left": 0,
		}
	return {
		"unlocked": true,
		"reason": "",
		"prices": current_prices.duplicate(true),
		"active_event": active_market_event.duplicate(true),
		"event_days_left": market_event_days_left,
	}


func step_day(context: Dictionary) -> Dictionary:
	var day := int(context.get("day", 1))
	var buildings: Dictionary = context.get("buildings", {})
	var subsurface: Dictionary = context.get("subsurface", {})
	var catalog: Dictionary = context.get("catalog", BuildingCatalog.DATA)
	var crew_safe := bool(context.get("crew_safe", false))

	mass_driver_exported_today = 0.0
	shuttle_exported_today = 0.0
	_update_market_prices(day)
	refresh_facilities(buildings, catalog)

	var produced: Dictionary = {}
	for cid in COMMODITIES:
		produced[cid] = 0.0

	var science_bonus := 0.0
	var food_savings_credits := 0.0
	var supply_offset := 0.0
	var morale_bonus := 0.0
	var reports: Array[String] = []
	var he3_fuel_demand := 0.0

	for cell in _sorted_cells(buildings):
		var b: Dictionary = buildings[cell]
		if not _is_operational(b) or not bool(b.get("active", false)):
			continue
		var kind := BuildingCatalog.canonical_kind(str(b.get("kind", "")))
		if not catalog.has(kind):
			continue
		var def: Dictionary = catalog[kind]

		# Fusion reactor He-3 fuel demand.
		var fuel_use := float(def.get("he3_fuel_use", 0.0))
		if fuel_use > 0.0:
			he3_fuel_demand += fuel_use

		# Crew-dependent industry and science production.
		if crew_safe:
			var cid := str(def.get("commodity_output", ""))
			var rate := float(def.get("commodity_rate", 0.0))
			if not cid.is_empty() and rate > 0.0 and commodities.has(cid):
				var yield_mult := 1.0
				var geo: Dictionary = subsurface.get(cell, {})
				if kind == "he3_miner":
					var ppb := float(geo.get("helium3_ppb", 15.0))
					yield_mult = clampf(ppb / 15.0, 0.75, 2.0)
				elif kind == "materials_plant":
					var ilm := float(geo.get("ilmenite_pct", 5.0))
					if ilm >= 9.0:
						yield_mult = 1.25
				var amount := snappedf(rate * yield_mult, 0.01)
				commodities[cid] = float(commodities[cid]) + amount
				produced[cid] = float(produced[cid]) + amount

			var sci := float(def.get("science_output", 0.0))
			if sci > 0.0:
				science_bonus += sci

			var food_sub := float(def.get("food_import_substitution", 0.0))
			if food_sub > 0.0:
				food_savings_credits += GREENHOUSE_FOOD_SAVINGS * food_sub
				supply_offset += GREENHOUSE_SUPPLY_OFFSET * food_sub
				morale_bonus += GREENHOUSE_MORALE_BONUS * food_sub

	morale_bonus = minf(MAX_GREENHOUSE_MORALE_BONUS, morale_bonus)

	# Consume Helium-3 fuel for active fusion reactors.
	var he3_consumed := 0.0
	if he3_fuel_demand > 0.0:
		var avail := float(commodities.get(COMMODITY_HE3, 0.0))
		if avail + 0.0001 >= he3_fuel_demand:
			commodities[COMMODITY_HE3] = maxf(0.0, avail - he3_fuel_demand)
			he3_consumed = he3_fuel_demand
			if fusion_fuel_starved:
				fusion_fuel_starved = false
				reports.append("Helium-3 fusion fuel restored; fusion reactors at full output.")
		else:
			commodities[COMMODITY_HE3] = 0.0
			he3_consumed = avail
			if not fusion_fuel_starved:
				fusion_fuel_starved = true
				reports.append("Fusion alert: Helium-3 fuel depleted! Expand He-3 mining to sustain fusion reactors.")
	else:
		fusion_fuel_starved = false

	last_summary = _build_summary()
	return {
		"produced": produced,
		"science_bonus": science_bonus,
		"food_savings_credits": food_savings_credits,
		"supply_offset": supply_offset,
		"morale_bonus": morale_bonus,
		"he3_fuel_demand": he3_fuel_demand,
		"he3_consumed": he3_consumed,
		"fusion_fuel_starved": fusion_fuel_starved,
		"reports": reports,
	}


func export_commodity(commodity_id: String, amount: float, via_mass_driver: bool = false) -> Dictionary:
	if not commodities.has(commodity_id):
		return {"ok": false, "error": "Unknown commodity: %s." % commodity_id}
	if amount <= 0.0 or is_nan(amount) or is_inf(amount):
		return {"ok": false, "error": "Export amount must be positive."}
	var stock := float(commodities[commodity_id])
	if stock + 0.0001 < amount:
		return {
			"ok": false,
			"error": "Insufficient %s stockpile (have %.2f, need %.2f)." % [commodity_id, stock, amount],
		}

	var net_rate := SHUTTLE_NET_RATE
	if via_mass_driver:
		if active_mass_drivers <= 0 or mass_driver_daily_capacity <= 0.0:
			return {"ok": false, "error": "No active Electromagnetic Mass Driver available."}
		var remaining := mass_driver_daily_capacity - mass_driver_exported_today
		if amount > remaining + 0.0001:
			return {
				"ok": false,
				"error": "Exceeds daily Mass Driver capacity (%.2f remaining today)." % maxf(0.0, remaining),
			}
		net_rate = MASS_DRIVER_NET_RATE
	else:
		if operational_pads <= 0 or shuttle_daily_capacity <= 0.0:
			return {"ok": false, "error": "No operational Landing Pad available for shuttle export."}
		var remaining_pad := shuttle_daily_capacity - shuttle_exported_today
		if amount > remaining_pad + 0.0001:
			return {
				"ok": false,
				"error": "Exceeds daily shuttle export capacity (%.2f remaining today)." % maxf(0.0, remaining_pad),
			}

	var unit_price := float(current_prices.get(commodity_id, BASE_PRICES[commodity_id]))
	var gross := amount * unit_price
	var revenue := snappedf(gross * net_rate, 0.01)
	var launch_fee := snappedf(gross - revenue, 0.01)

	commodities[commodity_id] = maxf(0.0, stock - amount)
	var newly_completed_endgame := false
	if via_mass_driver:
		mass_driver_exported_today += amount
		mass_driver_exports_total += amount
		if not endgame_complete and mass_driver_exports_total >= ENDGAME_MASS_DRIVER_TARGET:
			endgame_complete = true
			newly_completed_endgame = true
	else:
		shuttle_exported_today += amount

	last_summary = _build_summary()
	var mode_label := "Mass Driver" if via_mass_driver else "Shuttle"
	return {
		"ok": true,
		"error": "",
		"commodity": commodity_id,
		"amount": amount,
		"mode": "mass_driver" if via_mass_driver else "shuttle",
		"unit_price": unit_price,
		"revenue": revenue,
		"launch_fee": launch_fee,
		"newly_completed_endgame": newly_completed_endgame,
		"report": "%s exported %.1f %s for %.0f credits (launch fee %.0f cr)." % [
			mode_label, amount, commodity_id, revenue, launch_fee
		],
	}


func _build_summary() -> Dictionary:
	return {
		"commodities": commodities.duplicate(true),
		"prices": current_prices.duplicate(true),
		"ticker_unlocked": ticker_unlocked,
		"active_market_event": active_market_event.duplicate(true),
		"market_event_days_left": market_event_days_left,
		"observatory_count": observatory_count,
		"greenhouse_count": greenhouse_count,
		"maintenance_count": maintenance_count,
		"repair_speed_multiplier": get_repair_speed_multiplier(),
		"repair_cost_multiplier": get_repair_cost_multiplier(),
		"active_fusion_reactors": active_fusion_reactors,
		"fusion_fuel_starved": fusion_fuel_starved,
		"active_mass_drivers": active_mass_drivers,
		"mass_driver_daily_capacity": mass_driver_daily_capacity,
		"mass_driver_exported_today": mass_driver_exported_today,
		"mass_driver_exports_total": mass_driver_exports_total,
		"endgame_target": ENDGAME_MASS_DRIVER_TARGET,
		"endgame_complete": endgame_complete,
		"operational_pads": operational_pads,
		"shuttle_daily_capacity": shuttle_daily_capacity,
		"shuttle_exported_today": shuttle_exported_today,
	}


func export_state() -> Dictionary:
	return {
		"market_seed": market_seed,
		"commodities": commodities.duplicate(true),
		"current_prices": current_prices.duplicate(true),
		"active_market_event": active_market_event.duplicate(true),
		"market_event_days_left": market_event_days_left,
		"fusion_fuel_starved": fusion_fuel_starved,
		"mass_driver_exported_today": mass_driver_exported_today,
		"shuttle_exported_today": shuttle_exported_today,
		"mass_driver_exports_total": mass_driver_exports_total,
		"endgame_complete": endgame_complete,
	}


func import_state(raw: Variant) -> void:
	reset()
	if not (raw is Dictionary):
		return
	var data: Dictionary = raw
	market_seed = int(data.get("market_seed", 2077))
	var raw_comm: Variant = data.get("commodities", {})
	if raw_comm is Dictionary:
		for cid in COMMODITIES:
			commodities[cid] = maxf(0.0, float((raw_comm as Dictionary).get(cid, 0.0)))
	var raw_prices: Variant = data.get("current_prices", {})
	if raw_prices is Dictionary:
		for cid in COMMODITIES:
			var p := float((raw_prices as Dictionary).get(cid, BASE_PRICES[cid]))
			current_prices[cid] = maxf(1.0, p)
	var raw_ev: Variant = data.get("active_market_event", {})
	if raw_ev is Dictionary and not (raw_ev as Dictionary).is_empty():
		active_market_event = (raw_ev as Dictionary).duplicate(true)
	market_event_days_left = maxi(0, int(data.get("market_event_days_left", 0)))
	fusion_fuel_starved = bool(data.get("fusion_fuel_starved", false))
	mass_driver_exported_today = maxf(0.0, float(data.get("mass_driver_exported_today", 0.0)))
	shuttle_exported_today = maxf(0.0, float(data.get("shuttle_exported_today", 0.0)))
	mass_driver_exports_total = maxf(0.0, float(data.get("mass_driver_exports_total", 0.0)))
	endgame_complete = bool(data.get("endgame_complete", false))
	last_summary = _build_summary()
