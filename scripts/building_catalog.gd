class_name BuildingCatalog
extends RefCounted

const DIR_N := Vector2i(0, -1)
const DIR_E := Vector2i(1, 0)
const DIR_S := Vector2i(0, 1)
const DIR_W := Vector2i(-1, 0)

const ALL_DIRS: Array[Vector2i] = [DIR_N, DIR_E, DIR_S, DIR_W]

const BIT_N := 1
const BIT_E := 2
const BIT_S := 4
const BIT_W := 8

const ORDER: Array[String] = [
	"support_hub", "tunnel", "power_line",
	"habitat", "solar", "reactor", "radiator", "battery",
	"ice", "water_tank", "oxygen", "oxygen_tank",
	"lab", "mine", "landing_pad"
]

## Standardized connectors in local unrotated space (facing 0: front = +Z / DIR_S):
## - service_ports: centerline docking corridor carrying humans, water, oxygen, heat and resources.
##   Most modules have 2 opposite ports (DIR_S, DIR_N) to chain linearly; terminal modules have 1 (DIR_S).
## - power_ports: HV electrical bus connections (also passed through mated service connectors).
const DATA: Dictionary = {
	"support_hub": {
		"name": "4-Way adapter", "cost": 90, "upkeep": 1,
		"color": Color(0.32, 0.72, 0.82),
		"service_ports": [DIR_N, DIR_E, DIR_S, DIR_W],
		"power_ports": [DIR_N, DIR_E, DIR_S, DIR_W],
		"is_hub": true,
		"description": "4-way pressurized hub and utility adapter. Connects humans, resources and power in all 4 directions."
	},
	"tunnel": {
		"name": "Connection tunnel", "cost": 20, "upkeep": 0,
		"color": Color(0.28, 0.58, 0.65),
		"service_ports": [DIR_N, DIR_E, DIR_S, DIR_W],
		"power_ports": [DIR_N, DIR_E, DIR_S, DIR_W],
		"is_line": true,
		"description": "Pressurized service corridor (drag to route). Carries humans, water, oxygen, heat and power."
	},
	"power_line": {
		"name": "Power line", "cost": 6, "upkeep": 0,
		"color": Color(0.95, 0.72, 0.22),
		"service_ports": [],
		"power_ports": [DIR_N, DIR_E, DIR_S, DIR_W],
		"is_line": true,
		"power_only": true,
		"description": "Elevated HV power line (drag to route). Carries electricity only; crosses cleanly over tunnels."
	},
	"habitat": {
		"name": "Habitat", "cost": 250, "upkeep": 2, "power_use": 3,
		"water_use": 2, "oxygen_use": 2, "heat_use": 2,
		"color": Color(0.78, 0.82, 0.88),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"description": "8 crew (2-port chainable). Uses 3 power, 2 water, 2 oxygen and 2 heat."
	},
	"solar": {
		"name": "Solar array", "cost": 160, "upkeep": 1, "power": 12,
		"color": Color(0.13, 0.32, 0.64),
		"service_ports": [DIR_S],
		"power_ports": [DIR_N, DIR_E, DIR_S, DIR_W],
		"description": "12 power in sunlight; zero at night (1-port terminal; wire remotely via power lines)."
	},
	"reactor": {
		"name": "Fission reactor", "cost": 600, "upkeep": 6, "power": 24, "heat": 12,
		"color": Color(0.91, 0.58, 0.24),
		"service_ports": [DIR_S],
		"power_ports": [DIR_N, DIR_E, DIR_S, DIR_W],
		"description": "24 power and 12 heat, including at night (1-port terminal; wire remotely via power lines)."
	},
	"radiator": {
		"name": "Thermal radiator", "cost": 180, "upkeep": 1, "power_use": 1,
		"heat_rejection": 12.0,
		"color": Color(0.84, 0.44, 0.30),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_N, DIR_E, DIR_S, DIR_W],
		"description": "Rejects up to 12 waste heat from the connected thermal loop using 1 power (2-port chainable)."
	},
	"battery": {
		"name": "Battery bank", "cost": 180, "upkeep": 1,
		"power_storage": 60.0, "power_charge_rate": 12.0, "power_discharge_rate": 12.0,
		"color": Color(0.92, 0.74, 0.24),
		"service_ports": [DIR_S],
		"power_ports": [DIR_N, DIR_E, DIR_S, DIR_W],
		"description": "Stores 60 power (12/d charge & discharge). Buffers solar surplus for lunar night."
	},
	"ice": {
		"name": "Ice extractor", "cost": 200, "upkeep": 2, "power_use": 3, "water": 10,
		"color": Color(0.32, 0.76, 0.85),
		"service_ports": [DIR_S],
		"power_ports": [DIR_S, DIR_E, DIR_W],
		"requires_survey": true,
		"description": "10 water using 3 power (1-port terminal). Requires a surveyed water-ice deposit."
	},
	"water_tank": {
		"name": "Water tank farm", "cost": 150, "upkeep": 1,
		"water_storage": 50.0, "water_charge_rate": 10.0, "water_discharge_rate": 10.0,
		"color": Color(0.24, 0.68, 0.88),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"description": "Stores 50 water (10/d fill & draw, 2-port chainable). Sustains life support during outages."
	},
	"oxygen": {
		"name": "Life support", "cost": 220, "upkeep": 2,
		"power_use": 3, "water_use": 2, "oxygen": 12, "heat": 4,
		"color": Color(0.38, 0.78, 0.56),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"description": "12 oxygen and 4 heat using 3 power and 2 water (2-port chainable)."
	},
	"oxygen_tank": {
		"name": "Oxygen reserve", "cost": 170, "upkeep": 1,
		"oxygen_storage": 60.0, "oxygen_charge_rate": 12.0, "oxygen_discharge_rate": 12.0,
		"color": Color(0.32, 0.82, 0.62),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"description": "Stores 60 oxygen (12/d fill & draw, 2-port chainable). Buffers breathable air reserves."
	},
	"lab": {
		"name": "Science lab", "cost": 300, "upkeep": 3, "power_use": 4,
		"color": Color(0.68, 0.52, 0.89),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"requires_crew_access": true,
		"prospect_radius": 5,
		"description": "1 science/day and R=5 prospecting range (2-port chainable). Requires power and service-corridor crew access."
	},
	"mine": {
		"name": "Regolith refinery", "cost": 280, "upkeep": 3, "power_use": 5,
		"color": Color(0.72, 0.61, 0.44),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"requires_crew_access": true,
		"description": "2 exports/day at 12 cr each (2-port chainable). Requires power and service-corridor crew access."
	},
	"landing_pad": {
		"name": "Landing pad", "cost": 240, "upkeep": 0,
		"color": Color(0.86, 0.68, 0.28),
		"service_ports": [DIR_S],
		"power_ports": [DIR_S, DIR_E, DIR_W],
		"description": "Receives +4 t supplies every 14-26 days per operational pad (1-port terminal; self-powered)."
	},
	"llox_plant": {
		"name": "LLOX processing plant", "cost": 360, "upkeep": 3, "power_use": 6, "water_use": 2,
		"color": Color(0.36, 0.72, 0.92),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"requires_crew_access": true,
		"commodity_output": "llox", "commodity_rate": 2.0,
		"description": "Produces 2.0 LLOX propellant/day for orbital export using 6 power and 2 water."
	},
	"water_plant": {
		"name": "Water processing plant", "cost": 320, "upkeep": 3, "power_use": 5, "water_use": 4,
		"color": Color(0.24, 0.62, 0.86),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"requires_crew_access": true,
		"commodity_output": "water", "commodity_rate": 2.5,
		"description": "Purifies 2.5 export-grade water/day using 5 power and 4 raw water."
	},
	"he3_miner": {
		"name": "Helium-3 miner", "cost": 520, "upkeep": 5, "power_use": 8,
		"color": Color(0.56, 0.78, 0.94),
		"service_ports": [DIR_S],
		"power_ports": [DIR_S, DIR_E, DIR_W],
		"requires_crew_access": true,
		"requires_survey": true,
		"requires_helium3": true,
		"commodity_output": "he3", "commodity_rate": 1.5,
		"description": "Extracts Helium-3 from surveyed He-3 regolith for fusion fuel or high-value export."
	},
	"electronics_plant": {
		"name": "Lunar electronics plant", "cost": 560, "upkeep": 5, "power_use": 8,
		"color": Color(0.42, 0.56, 0.84),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"requires_crew_access": true,
		"commodity_output": "electronics", "commodity_rate": 1.2,
		"description": "Fabricates 1.2 high-margin lunar electronics/day using 8 power."
	},
	"materials_plant": {
		"name": "Materials processing plant", "cost": 440, "upkeep": 4, "power_use": 7,
		"color": Color(0.76, 0.64, 0.42),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"requires_crew_access": true,
		"commodity_output": "materials", "commodity_rate": 2.0,
		"description": "Produces 2.0 solar cells & orbital structural materials/day (boosted on ilmenite-rich regolith)."
	},
	"greenhouse": {
		"name": "Greenhouse", "cost": 340, "upkeep": 2, "power_use": 4, "water_use": 3, "heat_use": 2, "oxygen": 4,
		"color": Color(0.32, 0.78, 0.44),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"requires_crew_access": true,
		"food_import_substitution": 1.0,
		"description": "Grows colony food to offset Earth imports, adds +4 oxygen and improves crew morale."
	},
	"observatory": {
		"name": "Astronomy observatory", "cost": 460, "upkeep": 4, "power_use": 5,
		"color": Color(0.74, 0.68, 0.90),
		"service_ports": [DIR_S],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"requires_crew_access": true,
		"science_output": 2.0,
		"science_grant_bonus": 75.0,
		"description": "Generates 2 science/day, boosts cycle science grants and adds +2d solar flare early warning."
	},
	"comms_array": {
		"name": "Communications array", "cost": 300, "upkeep": 2, "power_use": 4,
		"color": Color(0.82, 0.84, 0.88),
		"service_ports": [DIR_S],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"unlocks_market_ticker": true,
		"description": "High-gain Earth relay. Unlocks the live Lunar Commodity Market & Event Ticker."
	},
	"maintenance_facility": {
		"name": "Maintenance facility", "cost": 380, "upkeep": 3, "power_use": 5,
		"color": Color(0.84, 0.62, 0.32),
		"service_ports": [DIR_S, DIR_N],
		"power_ports": [DIR_S, DIR_N, DIR_E, DIR_W],
		"requires_crew_access": true,
		"repair_speed_bonus": 0.5,
		"spare_parts_discount": 0.35,
		"description": "Accelerates colony repairs (+50% speed) and reduces spare-parts resupply burn (-35% cost)."
	},
	"fusion_reactor": {
		"name": "Helium-3 fusion reactor", "cost": 1400, "upkeep": 9, "power": 80, "heat": 16,
		"color": Color(0.36, 0.84, 0.96),
		"service_ports": [DIR_S],
		"power_ports": [DIR_N, DIR_E, DIR_S, DIR_W],
		"he3_fuel_use": 0.5,
		"requires_tech": "helium3_fusion",
		"description": "80 power and 16 heat with zero meltdown risk. Consumes 0.5 Helium-3/day (late-game unlock)."
	},
	"mass_driver": {
		"name": "Electromagnetic mass driver", "cost": 1800, "upkeep": 10, "power_use": 24,
		"color": Color(0.92, 0.78, 0.34),
		"service_ports": [DIR_S],
		"power_ports": [DIR_N, DIR_E, DIR_S, DIR_W],
		"requires_crew_access": true,
		"mass_driver_capacity": 25.0,
		"requires_tech": "electromagnetic_mass_driver",
		"description": "Bulk orbital launcher (25 t/d at 95% net value) for lunar commodities and endgame exports."
	}
}


static func canonical_kind(kind: String) -> String:
	return "tunnel" if kind == "link" else kind


static func has_kind(kind: String) -> bool:
	return DATA.has(canonical_kind(kind))


static func definition(kind: String) -> Dictionary:
	return DATA[canonical_kind(kind)]


static func is_power_only(kind: String) -> bool:
	return bool(definition(kind).get("power_only", false))


static func is_line_tool(kind: String) -> bool:
	return bool(definition(kind).get("is_line", false))


static func required_tech(kind: String) -> String:
	if not has_kind(kind):
		return ""
	return str(definition(kind).get("requires_tech", ""))


static func commodity_output(kind: String) -> String:
	if not has_kind(kind):
		return ""
	return str(definition(kind).get("commodity_output", ""))


static func storage_layer(kind: String) -> String:
	if not has_kind(kind):
		return ""
	var data := definition(kind)
	for layer in ["power", "water", "oxygen", "heat"]:
		if float(data.get(layer + "_storage", 0.0)) > 0.0:
			return layer
	return ""


static func storage_capacity(kind: String, layer: String = "") -> float:
	if not has_kind(kind):
		return 0.0
	var target := layer if not layer.is_empty() else storage_layer(kind)
	if target.is_empty():
		return 0.0
	return float(definition(kind).get(target + "_storage", 0.0))


static func normalize_facing(facing: int) -> int:
	return ((facing % 4) + 4) % 4


## Rotates a local cardinal direction by facing * 90 deg around +Y (matching Node3D.rotation_degrees.y).
static func rotate_dir(local_dir: Vector2i, facing: int) -> Vector2i:
	match normalize_facing(facing):
		1:
			return Vector2i(local_dir.y, -local_dir.x)
		2:
			return Vector2i(-local_dir.x, -local_dir.y)
		3:
			return Vector2i(-local_dir.y, local_dir.x)
	return local_dir


## Converts a world cardinal direction into the module's local unrotated frame.
static func unrotate_dir(world_dir: Vector2i, facing: int) -> Vector2i:
	return rotate_dir(world_dir, -facing)


static func dir_bit(direction: Vector2i) -> int:
	if direction == DIR_N:
		return BIT_N
	if direction == DIR_E:
		return BIT_E
	if direction == DIR_S:
		return BIT_S
	if direction == DIR_W:
		return BIT_W
	return 0


static func world_service_ports(kind: String, facing: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for local_dir: Vector2i in definition(kind).get("service_ports", []):
		result.append(rotate_dir(local_dir, facing))
	return result


static func world_power_ports(kind: String, facing: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for local_dir: Vector2i in definition(kind).get("power_ports", []):
		result.append(rotate_dir(local_dir, facing))
	return result


static func facing_label(facing: int) -> String:
	match normalize_facing(facing):
		0:
			return "South (+Z)"
		1:
			return "East (+X)"
		2:
			return "North (-Z)"
		3:
			return "West (-X)"
	return "South (+Z)"
