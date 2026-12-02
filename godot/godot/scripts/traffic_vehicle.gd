extends CharacterBody3D
## Lightweight ring-road AI car. Uses physics collisions and slows for traffic ahead.

@export var ring_radius: float = 88.0
@export var orbit_angle: float = 0.0
@export var travel_direction: float = 1.0
@export var cruise_speed: float = 8.0
@export var braking_rate: float = 8.0
@export var acceleration_rate: float = 3.2
@export var safe_following_distance: float = 10.0
@export var emergency_braking_distance: float = 5.0

var current_speed: float = 0.0
var wheel_nodes: Array[MeshInstance3D] = []
var obstacle_scan_timer: float = 0.0
var obstacle_ahead: bool = false
var lead_vehicle_distance: float = INF
var lead_vehicle_speed: float = 0.0
const OBSTACLE_SCAN_INTERVAL: float = 0.12

func _ready() -> void:
    add_to_group("traffic_vehicles")
    collision_layer = 2
    collision_mask = 1
    current_speed = cruise_speed
    # Imported realistic vehicle assets expose authored wheel meshes with
    # several naming conventions; discover them instead of relying on the old
    # procedural TrafficWheel_* prefix.
    for wheel_node in find_children("*", "MeshInstance3D", true, false):
        var wheel := wheel_node as MeshInstance3D
        if wheel == null:
            continue
        var wheel_name := (wheel.name + " " + str(wheel.mesh.resource_name if wheel.mesh != null else "")).to_lower()
        if wheel_name.contains("wheel") or wheel_name.contains("tyre") or wheel_name.contains("tire"):
            wheel_nodes.append(wheel)

func _physics_process(delta: float) -> void:
    var radial := Vector2(global_position.x, global_position.z)
    if radial.length() > 0.1:
        orbit_angle = atan2(radial.y, radial.x)

    var forward := Vector3(-sin(orbit_angle), 0.0, cos(orbit_angle)) * travel_direction
    forward = forward.normalized()
    # Ray queries are intentionally sampled at 8.3 Hz rather than every
    # physics frame. This reduces CPU/physics-server work on low-memory phones.
    obstacle_scan_timer -= delta
    if obstacle_scan_timer <= 0.0:
        obstacle_scan_timer = OBSTACLE_SCAN_INTERVAL
        var ray_start := global_position + Vector3.UP * 0.8
        var ray_end := ray_start + forward * emergency_braking_distance
        var query := PhysicsRayQueryParameters3D.create(ray_start, ray_end, 1)
        query.exclude = [get_rid()]
        obstacle_ahead = not get_world_3d().direct_space_state.intersect_ray(query).is_empty()
        lead_vehicle_distance = INF
        lead_vehicle_speed = cruise_speed
        # Follow same-lane traffic with a speed gap instead of repeatedly
        # stopping at another vehicle's collision proxy.
        for candidate_node in get_tree().get_nodes_in_group("traffic_vehicles"):
            var candidate := candidate_node as Node3D
            if candidate == null or candidate == self or not is_instance_valid(candidate):
                continue
            var candidate_radial := Vector2(candidate.global_position.x, candidate.global_position.z)
            var own_radial := Vector2(global_position.x, global_position.z)
            if absf(candidate_radial.length() - ring_radius) > 2.8:
                continue
            var angular_gap := fposmod((atan2(candidate_radial.y, candidate_radial.x) - orbit_angle) * travel_direction, TAU)
            var distance_ahead := angular_gap * ring_radius
            if distance_ahead > 0.5 and distance_ahead < lead_vehicle_distance:
                lead_vehicle_distance = distance_ahead
                lead_vehicle_speed = float(candidate.get("current_speed"))

    var target_speed := cruise_speed
    if obstacle_ahead:
        target_speed = 0.0
    elif lead_vehicle_distance < safe_following_distance:
        var gap_factor := clampf((lead_vehicle_distance - emergency_braking_distance) / maxf(0.1, safe_following_distance - emergency_braking_distance), 0.0, 1.0)
        target_speed = minf(cruise_speed, lead_vehicle_speed * gap_factor)
    var rate := braking_rate if target_speed < current_speed else acceleration_rate
    current_speed = move_toward(current_speed, target_speed, rate * delta)

    velocity = forward * current_speed
    velocity.y = 0.0
    move_and_slide()
    for wheel in wheel_nodes:
        if is_instance_valid(wheel):
            wheel.rotate_object_local(Vector3.RIGHT, current_speed * delta / 0.38)

    # Keep the vehicle on its authored circular lane after collision response.
    # Tangential CharacterBody motion alone slowly drifts away from a ring road.
    var corrected_radial := Vector2(global_position.x, global_position.z)
    if corrected_radial.length_squared() > 0.01:
        orbit_angle = atan2(corrected_radial.y, corrected_radial.x)
        var corrected_position := global_position
        corrected_position.x = cos(orbit_angle) * ring_radius
        corrected_position.z = sin(orbit_angle) * ring_radius
        global_position = corrected_position

    var desired_yaw := atan2(-forward.x, -forward.z)
    rotation.y = lerp_angle(rotation.y, desired_yaw, minf(1.0, delta * 8.0))
