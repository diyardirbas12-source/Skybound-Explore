extends CharacterBody3D
## Lightweight ring-road AI car. Uses physics collisions and slows for traffic ahead.

@export var ring_radius: float = 88.0
@export var orbit_angle: float = 0.0
@export var travel_direction: float = 1.0
@export var cruise_speed: float = 8.0
@export var braking_rate: float = 8.0

var current_speed: float = 0.0
var wheel_nodes: Array[MeshInstance3D] = []

func _ready() -> void:
    add_to_group("traffic_vehicles")
    collision_layer = 2
    collision_mask = 1
    current_speed = cruise_speed
    for wheel_node in find_children("TrafficWheel_*", "MeshInstance3D", true, false):
        var wheel := wheel_node as MeshInstance3D
        if wheel != null:
            wheel_nodes.append(wheel)

func _physics_process(delta: float) -> void:
    var radial := Vector2(global_position.x, global_position.z)
    if radial.length() > 0.1:
        orbit_angle = atan2(radial.y, radial.x)

    var forward := Vector3(-sin(orbit_angle), 0.0, cos(orbit_angle)) * travel_direction
    forward = forward.normalized()
    var ray_start := global_position + Vector3.UP * 0.8
    var ray_end := ray_start + forward * 8.0
    var query := PhysicsRayQueryParameters3D.create(ray_start, ray_end, 3)
    query.exclude = [get_rid()]
    var obstacle := get_world_3d().direct_space_state.intersect_ray(query)
    var target_speed := cruise_speed if obstacle.is_empty() else 0.0
    current_speed = move_toward(current_speed, target_speed, braking_rate * delta)

    velocity = forward * current_speed
    velocity.y = 0.0
    move_and_slide()
    for wheel in wheel_nodes:
        if is_instance_valid(wheel):
            wheel.rotate_object_local(Vector3.RIGHT, current_speed * delta / 0.38)

    var updated_radial := Vector2(global_position.x, global_position.z)
    if updated_radial.length() > 0.1:
        orbit_angle = atan2(updated_radial.y, updated_radial.x)
    var desired_yaw := atan2(-forward.x, -forward.z)
    rotation.y = lerp_angle(rotation.y, desired_yaw, minf(1.0, delta * 8.0))
