class_name VehicleFleetSystem
extends RefCounted

## Deterministic simulation backend for Home Garage, vehicle fleet dispatch,
## A* road-preferring pathing, deferred bulldoze/build/haul jobs, and
## permanent non-fading lunar regolith tracks (#16).

const VEHICLE_BULLDOZER := "bulldozer"
const VEHICLE_CONSTRUCTION_ROVER := "construction_rover"
const VEHICLE_MINING_HAULER := "mining_hauler"

const JOB_BULLDOZE := "bulldoze"
const JOB_BUILD := "build"
const JOB_HAUL := "haul"

const STATE_IDLE := "idle"
const STATE_DRIVING_TO_JOB := "driving_to_job"
const STATE_WORKING := "working"
const STATE_RETURNING := "returning"

const JOB_STATUS_QUEUED := "queued"
const JOB_STATUS_ASSIGNED := "assigned"
const JOB_STATUS_WORKING := "working"

const NO_GARAGE_CELL := Vector2i(999, 999)

const COST_REGOLITH := 1.0
const COST_GRADED_PAD := 0.70
const COST_TRACK_LIGHT := 0.65
const COST_TRACK_WORN := 0.55
const WORN_TRACK_PASSES := 3

const DIRS: Array[Vector2i] = [
	Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN
]

var enabled: bool = false
var garage_cell: Vector2i = NO_GARAGE_CELL
var protected_garage: bool = false
var vehicles: Array[Dictionary] = []
var jobs: Array[Dictionary] = []
## Permanent regolith tracks keyed by cell (Vector2i -> {passes, depth, disturbance, last_dir}).
var tracks: Dictionary = {}
var next_vehicle_id: int = 1
var next_job_id: int = 1


func _init() -> void:
	reset()


func reset() -> void:
	enabled = false
	garage_cell = NO_GARAGE_CELL
	protected_garage = false
	vehicles.clear()
	jobs.clear()
	tracks.clear()
	next_vehicle_id = 1
	next_job_id = 1


func initialize_garage(cell: Vector2i, protect_demolition: bool = true) -> void:
	enabled = true
	garage_cell = cell
	protected_garage = protect_demolition
	vehicles.clear()
	jobs.clear()
	next_vehicle_id = 1
	next_job_id = 1
	_spawn_vehicle(VEHICLE_BULLDOZER, "Doz-01", JOB_BULLDOZE, 2.5, 0.5)
	_spawn_vehicle(VEHICLE_CONSTRUCTION_ROVER, "Build-01", JOB_BUILD, 3.0, 0.75)
	_spawn_vehicle(VEHICLE_MINING_HAULER, "Haul-01", JOB_HAUL, 3.5, 0.5)
	_stamp_track(cell, Vector2i.ZERO)


func _spawn_vehicle(kind: String, label: String, role: String, speed: float, work_dur: float) -> void:
	var vid := next_vehicle_id
	next_vehicle_id += 1
	vehicles.append({
		"id": vid,
		"kind": kind,
		"name": label,
		"role": role,
		"state": STATE_IDLE,
		"cell": garage_cell,
		"position": Vector2(float(garage_cell.x), float(garage_cell.y)),
		"heading": Vector2i.DOWN,
		"speed": speed,
		"work_duration": work_dur,
		"work_progress": 0.0,
		"path": [],
		"path_index": 0,
		"move_progress": 0.0,
		"job_id": -1,
	})


func has_pending_job_at(cell: Vector2i) -> bool:
	for j: Dictionary in jobs:
		if (j["cell"] as Vector2i) == cell:
			return true
	return false


func is_protected_garage(cell: Vector2i) -> bool:
	return enabled and protected_garage and garage_cell == cell


func track_at(cell: Vector2i) -> Dictionary:
	if not tracks.has(cell):
		return {"passes": 0, "depth": 0.0, "disturbance": 0.0, "worn": false}
	var t: Dictionary = tracks[cell]
	return {
		"passes": int(t["passes"]),
		"depth": float(t["depth"]),
		"disturbance": float(t["disturbance"]),
		"worn": int(t["passes"]) >= WORN_TRACK_PASSES,
		"last_dir": t["last_dir"],
	}


func _stamp_track(cell: Vector2i, direction: Vector2i) -> void:
	var prev_passes := 0
	if tracks.has(cell):
		prev_passes = int((tracks[cell] as Dictionary)["passes"])
	var new_passes := prev_passes + 1
	var depth := minf(1.0, 0.25 + float(new_passes) * 0.15)
	var disturbance := minf(1.0, 0.30 + float(new_passes) * 0.14)
	tracks[cell] = {
		"passes": new_passes,
		"depth": snappedf(depth, 0.001),
		"disturbance": snappedf(disturbance, 0.001),
		"last_dir": direction,
	}


func _cell_step_cost(cell: Vector2i, graded: Dictionary) -> float:
	if tracks.has(cell):
		var p := int((tracks[cell] as Dictionary)["passes"])
		return COST_TRACK_WORN if p >= WORN_TRACK_PASSES else COST_TRACK_LIGHT
	if graded.has(cell):
		return COST_GRADED_PAD
	return COST_REGOLITH


func _is_traversable(
		cell: Vector2i,
		start: Vector2i,
		goal: Vector2i,
		map_radius: int,
		blocked: Dictionary,
		buildings: Dictionary
) -> bool:
	if abs(cell.x) > map_radius or abs(cell.y) > map_radius:
		return false
	if blocked.has(cell):
		return false
	if cell == start or cell == goal:
		return true
	if buildings.has(cell):
		return false
	return true


## Deterministic orthogonal A* avoiding blocked landmarks and buildings while
## preferring graded pads and existing worn regolith tracks as roads.
func find_path(
		start: Vector2i,
		goal: Vector2i,
		map_radius: int,
		blocked: Dictionary,
		buildings: Dictionary,
		graded: Dictionary
) -> Array[Vector2i]:
	if start == goal:
		return [start]
	if not _is_traversable(goal, start, goal, map_radius, blocked, buildings):
		return []

	var open: Array[Vector2i] = [start]
	var in_open: Dictionary = {start: true}
	var closed: Dictionary = {}
	var came_from: Dictionary = {}
	var g_score: Dictionary = {start: 0.0}
	var f_score: Dictionary = {start: float(abs(goal.x - start.x) + abs(goal.y - start.y)) * COST_TRACK_WORN}

	while not open.is_empty():
		var best_idx := 0
		var best_cell := open[0]
		var best_f := float(f_score.get(best_cell, INF))
		for i in range(1, open.size()):
			var c := open[i]
			var cf := float(f_score.get(c, INF))
			if cf < best_f - 0.000001 or (
				is_equal_approx(cf, best_f)
				and (c.x < best_cell.x if c.x != best_cell.x else c.y < best_cell.y)
			):
				best_idx = i
				best_cell = c
				best_f = cf

		open.remove_at(best_idx)
		in_open.erase(best_cell)

		if best_cell == goal:
			var path: Array[Vector2i] = []
			var cur := goal
			while true:
				path.append(cur)
				if cur == start:
					break
				cur = came_from[cur]
			path.reverse()
			return path

		closed[best_cell] = true
		var cur_g := float(g_score[best_cell])

		for dir in DIRS:
			var nb := best_cell + dir
			if closed.has(nb):
				continue
			if not _is_traversable(nb, start, goal, map_radius, blocked, buildings):
				continue
			var step_cost := _cell_step_cost(nb, graded)
			var tentative_g := cur_g + step_cost
			if tentative_g + 0.000001 < float(g_score.get(nb, INF)):
				came_from[nb] = best_cell
				g_score[nb] = tentative_g
				var h := float(abs(goal.x - nb.x) + abs(goal.y - nb.y)) * COST_TRACK_WORN
				f_score[nb] = tentative_g + h
				if not in_open.has(nb):
					open.append(nb)
					in_open[nb] = true

	return []


func queue_job(
		job_kind: String,
		target_cell: Vector2i,
		payload: Dictionary,
		map_radius: int,
		blocked: Dictionary,
		buildings: Dictionary,
		graded: Dictionary
) -> Dictionary:
	if not enabled or garage_cell == NO_GARAGE_CELL:
		return {"ok": false, "error": "Home Garage is not active."}
	if has_pending_job_at(target_cell):
		return {"ok": false, "error": "A vehicle job is already queued for this tile."}
	var probe_path := find_path(garage_cell, target_cell, map_radius, blocked, buildings, graded)
	if probe_path.is_empty():
		return {"ok": false, "error": "No passable rover route from Home Garage to target tile."}
	var jid := next_job_id
	next_job_id += 1
	var job := {
		"id": jid,
		"kind": job_kind,
		"cell": target_cell,
		"payload": payload.duplicate(true),
		"status": JOB_STATUS_QUEUED,
		"vehicle_id": -1,
	}
	jobs.append(job)
	_assign_idle_vehicles(map_radius, blocked, buildings, graded)
	return {"ok": true, "error": "", "job_id": jid, "path_length": probe_path.size()}


func _find_job_index(job_id: int) -> int:
	for i in range(jobs.size()):
		if int(jobs[i]["id"]) == job_id:
			return i
	return -1


func _assign_idle_vehicles(
		map_radius: int,
		blocked: Dictionary,
		buildings: Dictionary,
		graded: Dictionary
) -> void:
	for v: Dictionary in vehicles:
		var st := str(v["state"])
		if st != STATE_IDLE and st != STATE_RETURNING:
			continue
		var role := str(v["role"])
		for j: Dictionary in jobs:
			if str(j["status"]) != JOB_STATUS_QUEUED or str(j["kind"]) != role:
				continue
			var from_cell: Vector2i = v["cell"]
			var target: Vector2i = j["cell"]
			var path := find_path(from_cell, target, map_radius, blocked, buildings, graded)
			if path.is_empty():
				continue
			j["status"] = JOB_STATUS_ASSIGNED
			j["vehicle_id"] = int(v["id"])
			v["job_id"] = int(j["id"])
			v["path"] = path
			v["path_index"] = 0
			v["move_progress"] = 0.0
			v["work_progress"] = 0.0
			if path.size() <= 1:
				v["state"] = STATE_WORKING
				j["status"] = JOB_STATUS_WORKING
			else:
				v["state"] = STATE_DRIVING_TO_JOB
			break


## Advances all vehicles by delta_days. Returns an array of completed job dicts
## for ColonySimulation to apply (grading pads, commissioning modules, haul credits).
func advance(
		delta_days: float,
		map_radius: int,
		blocked: Dictionary,
		buildings: Dictionary,
		graded: Dictionary
) -> Array[Dictionary]:
	if not enabled or delta_days <= 0.0:
		return []

	_assign_idle_vehicles(map_radius, blocked, buildings, graded)
	var completed: Array[Dictionary] = []

	for v: Dictionary in vehicles:
		var remaining := delta_days
		var guard := 0
		while remaining > 0.000001 and guard < 64:
			guard += 1
			var st := str(v["state"])
			if st == STATE_IDLE:
				break
			elif st == STATE_DRIVING_TO_JOB or st == STATE_RETURNING:
				var path: Array = v["path"]
				var idx := int(v["path_index"])
				if path.size() <= 1 or idx >= path.size() - 1:
					if st == STATE_DRIVING_TO_JOB:
						v["state"] = STATE_WORKING
						v["work_progress"] = 0.0
						var ji := _find_job_index(int(v["job_id"]))
						if ji >= 0:
							jobs[ji]["status"] = JOB_STATUS_WORKING
					else:
						v["state"] = STATE_IDLE
						v["path"] = []
						v["path_index"] = 0
						v["move_progress"] = 0.0
					continue
				var cur_cell: Vector2i = path[idx]
				var next_cell: Vector2i = path[idx + 1]
				var speed := maxf(0.1, float(v["speed"]))
				var step_time := (1.0 - float(v["move_progress"])) / speed
				if remaining >= step_time:
					remaining -= step_time
					var dir := next_cell - cur_cell
					v["cell"] = next_cell
					v["position"] = Vector2(float(next_cell.x), float(next_cell.y))
					v["heading"] = dir
					v["path_index"] = idx + 1
					v["move_progress"] = 0.0
					_stamp_track(next_cell, dir)
				else:
					v["move_progress"] = float(v["move_progress"]) + remaining * speed
					var t := clampf(float(v["move_progress"]), 0.0, 1.0)
					v["position"] = Vector2(float(cur_cell.x), float(cur_cell.y)).lerp(
						Vector2(float(next_cell.x), float(next_cell.y)), t
					)
					v["heading"] = next_cell - cur_cell
					remaining = 0.0
			elif st == STATE_WORKING:
				var dur := maxf(0.05, float(v["work_duration"]))
				var work_left := (1.0 - float(v["work_progress"])) * dur
				if remaining >= work_left:
					remaining -= work_left
					v["work_progress"] = 1.0
					var jid := int(v["job_id"])
					var ji := _find_job_index(jid)
					if ji >= 0:
						var done_job: Dictionary = jobs[ji].duplicate(true)
						jobs.remove_at(ji)
						completed.append(done_job)
					v["job_id"] = -1
					v["work_progress"] = 0.0
					# Return to garage (or pick up next queued job on next assignment pass).
					if (v["cell"] as Vector2i) != garage_cell:
						var ret_path := find_path(v["cell"], garage_cell, map_radius, blocked, buildings, graded)
						v["path"] = ret_path
						v["path_index"] = 0
						v["move_progress"] = 0.0
						v["state"] = STATE_RETURNING if ret_path.size() > 1 else STATE_IDLE
					else:
						v["state"] = STATE_IDLE
					_assign_idle_vehicles(map_radius, blocked, buildings, graded)
				else:
					v["work_progress"] = float(v["work_progress"]) + remaining / dur
					remaining = 0.0

	return completed


func get_summary() -> Dictionary:
	var vehicle_views: Array[Dictionary] = []
	for v: Dictionary in vehicles:
		vehicle_views.append({
			"id": int(v["id"]),
			"kind": str(v["kind"]),
			"name": str(v["name"]),
			"role": str(v["role"]),
			"state": str(v["state"]),
			"cell": v["cell"],
			"position": v["position"],
			"work_progress": float(v["work_progress"]),
			"job_id": int(v["job_id"]),
		})
	var job_views: Array[Dictionary] = []
	for j: Dictionary in jobs:
		job_views.append(j.duplicate(true))
	return {
		"enabled": enabled,
		"garage_cell": garage_cell,
		"protected_garage": protected_garage,
		"vehicles": vehicle_views,
		"jobs": job_views,
		"track_cells": tracks.size(),
	}


func export_state() -> Dictionary:
	var v_list: Array = []
	for v: Dictionary in vehicles:
		var path_arr: Array = []
		for p: Vector2i in v["path"]:
			path_arr.append([p.x, p.y])
		var cell: Vector2i = v["cell"]
		var pos: Vector2 = v["position"]
		var head: Vector2i = v["heading"]
		v_list.append({
			"id": int(v["id"]),
			"kind": str(v["kind"]),
			"name": str(v["name"]),
			"role": str(v["role"]),
			"state": str(v["state"]),
			"cell": [cell.x, cell.y],
			"position": [pos.x, pos.y],
			"heading": [head.x, head.y],
			"speed": float(v["speed"]),
			"work_duration": float(v["work_duration"]),
			"work_progress": float(v["work_progress"]),
			"path": path_arr,
			"path_index": int(v["path_index"]),
			"move_progress": float(v["move_progress"]),
			"job_id": int(v["job_id"]),
		})
	var j_list: Array = []
	for j: Dictionary in jobs:
		var jcell: Vector2i = j["cell"]
		j_list.append({
			"id": int(j["id"]),
			"kind": str(j["kind"]),
			"cell": [jcell.x, jcell.y],
			"payload": (j["payload"] as Dictionary).duplicate(true),
			"status": str(j["status"]),
			"vehicle_id": int(j["vehicle_id"]),
		})
	var t_list: Array = []
	for cell: Vector2i in tracks:
		var t: Dictionary = tracks[cell]
		var ldir: Vector2i = t["last_dir"]
		t_list.append({
			"cell": [cell.x, cell.y],
			"passes": int(t["passes"]),
			"depth": float(t["depth"]),
			"disturbance": float(t["disturbance"]),
			"last_dir": [ldir.x, ldir.y],
		})
	return {
		"enabled": enabled,
		"garage_cell": [garage_cell.x, garage_cell.y],
		"protected_garage": protected_garage,
		"next_vehicle_id": next_vehicle_id,
		"next_job_id": next_job_id,
		"vehicles": v_list,
		"jobs": j_list,
		"tracks": t_list,
	}


func import_state(raw: Variant) -> void:
	reset()
	if not (raw is Dictionary):
		return
	var data: Dictionary = raw
	enabled = bool(data.get("enabled", false))
	var gc: Variant = data.get("garage_cell", [NO_GARAGE_CELL.x, NO_GARAGE_CELL.y])
	if gc is Array and (gc as Array).size() == 2:
		garage_cell = Vector2i(int((gc as Array)[0]), int((gc as Array)[1]))
	protected_garage = bool(data.get("protected_garage", false))
	next_vehicle_id = maxi(1, int(data.get("next_vehicle_id", 1)))
	next_job_id = maxi(1, int(data.get("next_job_id", 1)))
	for rv: Variant in data.get("vehicles", []):
		if not (rv is Dictionary):
			continue
		var vd: Dictionary = rv
		var c_arr: Array = vd.get("cell", [0, 0])
		var p_arr: Array = vd.get("position", [0.0, 0.0])
		var h_arr: Array = vd.get("heading", [0, 1])
		var path: Array[Vector2i] = []
		for rp: Variant in vd.get("path", []):
			if rp is Array and (rp as Array).size() == 2:
				path.append(Vector2i(int((rp as Array)[0]), int((rp as Array)[1])))
		vehicles.append({
			"id": int(vd.get("id", next_vehicle_id)),
			"kind": str(vd.get("kind", VEHICLE_BULLDOZER)),
			"name": str(vd.get("name", "Rover")),
			"role": str(vd.get("role", JOB_BULLDOZE)),
			"state": str(vd.get("state", STATE_IDLE)),
			"cell": Vector2i(int(c_arr[0]), int(c_arr[1])),
			"position": Vector2(float(p_arr[0]), float(p_arr[1])),
			"heading": Vector2i(int(h_arr[0]), int(h_arr[1])),
			"speed": maxf(0.1, float(vd.get("speed", 2.5))),
			"work_duration": maxf(0.05, float(vd.get("work_duration", 0.5))),
			"work_progress": clampf(float(vd.get("work_progress", 0.0)), 0.0, 1.0),
			"path": path,
			"path_index": maxi(0, int(vd.get("path_index", 0))),
			"move_progress": clampf(float(vd.get("move_progress", 0.0)), 0.0, 1.0),
			"job_id": int(vd.get("job_id", -1)),
		})
	for rj: Variant in data.get("jobs", []):
		if not (rj is Dictionary):
			continue
		var jd: Dictionary = rj
		var jc: Array = jd.get("cell", [0, 0])
		jobs.append({
			"id": int(jd.get("id", next_job_id)),
			"kind": str(jd.get("kind", JOB_BULLDOZE)),
			"cell": Vector2i(int(jc[0]), int(jc[1])),
			"payload": (jd.get("payload", {}) as Dictionary).duplicate(true),
			"status": str(jd.get("status", JOB_STATUS_QUEUED)),
			"vehicle_id": int(jd.get("vehicle_id", -1)),
		})
	for rt: Variant in data.get("tracks", []):
		if not (rt is Dictionary):
			continue
		var td: Dictionary = rt
		var tc: Array = td.get("cell", [0, 0])
		var ld: Array = td.get("last_dir", [0, 0])
		var cell := Vector2i(int(tc[0]), int(tc[1]))
		tracks[cell] = {
			"passes": maxi(1, int(td.get("passes", 1))),
			"depth": clampf(float(td.get("depth", 0.4)), 0.0, 1.0),
			"disturbance": clampf(float(td.get("disturbance", 0.44)), 0.0, 1.0),
			"last_dir": Vector2i(int(ld[0]), int(ld[1])),
		}
