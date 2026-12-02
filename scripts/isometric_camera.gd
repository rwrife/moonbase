class_name IsometricCamera
extends Node3D

const PAN_LIMIT := 20.0
const DEFAULT_SIZE := 24.0
const DEFAULT_YAW_DEG := 45.0

var camera: Camera3D


func _ready() -> void:
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = DEFAULT_SIZE
	camera.position = Vector3(0, 26, 26)
	camera.rotation_degrees.x = -45.0
	camera.far = 200.0
	add_child(camera)
	camera.current = true
	rotation_degrees.y = DEFAULT_YAW_DEG


func _process(delta: float) -> void:
	var input := Input.get_vector("pan_left", "pan_right", "pan_up", "pan_down")
	pan(input * delta * camera.size * 0.5)


func pan(direction: Vector2) -> void:
	var movement := global_basis * Vector3(direction.x, 0, direction.y)
	position.x = clampf(position.x + movement.x, -PAN_LIMIT, PAN_LIMIT)
	position.z = clampf(position.z + movement.z, -PAN_LIMIT, PAN_LIMIT)


func focus_world(world_xz: Vector2) -> void:
	position.x = clampf(world_xz.x, -PAN_LIMIT, PAN_LIMIT)
	position.z = clampf(world_xz.y, -PAN_LIMIT, PAN_LIMIT)


func reset_view() -> void:
	position = Vector3.ZERO
	camera.size = DEFAULT_SIZE
	rotation_degrees.y = DEFAULT_YAW_DEG


func ground_view_quad(viewport_size: Vector2) -> PackedVector2Array:
	var quad := PackedVector2Array()
	if camera == null or viewport_size.x <= 1.0 or viewport_size.y <= 1.0:
		return quad
	var plane := Plane(Vector3.UP, 0.0)
	for corner in [
		Vector2(0.0, 0.0),
		Vector2(viewport_size.x, 0.0),
		Vector2(viewport_size.x, viewport_size.y),
		Vector2(0.0, viewport_size.y),
	]:
		var origin := camera.project_ray_origin(corner)
		var direction := camera.project_ray_normal(corner)
		var hit: Variant = plane.intersects_ray(origin, direction)
		if hit == null:
			return PackedVector2Array()
		quad.append(Vector2(hit.x, hit.z))
	return quad


func orbit(direction: float) -> void:
	rotation.y += direction * PI / 4.0


func zoom(direction: float) -> void:
	camera.size = clampf(camera.size + direction * 2.0, 12.0, 60.0)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("rotate_left"):
		orbit(-1)
	elif event.is_action_pressed("rotate_right"):
		orbit(1)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom(-1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom(1)
