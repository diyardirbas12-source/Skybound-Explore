extends Node3D
## Small, mobile-friendly ring-road traffic simulation.

const TRAFFIC_VEHICLE_SCRIPT := preload("res://scripts/traffic_vehicle.gd")

@export_range(0, 12, 1) var traffic_count: int = 6
@export var ring_radii: Array[float] = [88.0, 145.0, 205.0]
@export var speed_min: float = 7.0
@export var speed_max: float = 10.0
@export var random_seed: int = 28117

var rng := RandomNumberGenerator.new()
var traffic_vehicles: Array[CharacterBody3D] = []

func _ready() -> void:
    rng.seed = random_seed
    for index in range(traffic_count):
        _spawn_traffic_vehicle(index)

func get_traffic_count() -> int:
    return traffic_vehicles.size()

func set_traffic_limit(target_count: int) -> void:
    var safe_count := clampi(target_count, 0, 12)
    while traffic_vehicles.size() > safe_count:
        var vehicle: CharacterBody3D = traffic_vehicles.pop_back()
        if is_instance_valid(vehicle):
            vehicle.queue_free()
    while traffic_vehicles.size() < safe_count:
        _spawn_traffic_vehicle(traffic_vehicles.size())

func _spawn_traffic_vehicle(index: int) -> void:
    var ring_index := index % ring_radii.size()
    var lane_slot := int(index / ring_radii.size())
    var direction := 1.0 if lane_slot % 2 == 0 else -1.0
    var lane_offset := -1.7 if direction > 0.0 else 1.7
    var radius: float = ring_radii[ring_index] + lane_offset
    var angle := 0.55 + float(lane_slot) * TAU / 3.0
    var car := CharacterBody3D.new()
    car.name = "TrafficCar_%02d" % index
    car.set_script(TRAFFIC_VEHICLE_SCRIPT)
    car.set("ring_radius", radius)
    car.set("orbit_angle", angle)
    car.set("travel_direction", direction)
    car.set("cruise_speed", rng.randf_range(speed_min, speed_max))
    car.position = Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
    car.rotation.y = atan2(-(-sin(angle) * direction), -(cos(angle) * direction))
    car.collision_layer = 2
    car.collision_mask = 1

    var collision := CollisionShape3D.new()
    collision.position.y = 0.72
    var collision_box := BoxShape3D.new()
    collision_box.size = Vector3(2.05, 1.42, 4.25)
    collision.shape = collision_box
    car.add_child(collision)

    _build_car_visual(car, index)
    add_child(car)
    traffic_vehicles.append(car)

func _build_car_visual(car: CharacterBody3D, index: int) -> void:
    var paint := StandardMaterial3D.new()
    var palette := [
        Color(0.58, 0.12, 0.10), Color(0.12, 0.25, 0.48),
        Color(0.68, 0.66, 0.58), Color(0.12, 0.34, 0.27),
        Color(0.68, 0.42, 0.12), Color(0.18, 0.19, 0.22)
    ]
    paint.albedo_color = palette[index % palette.size()]
    paint.metallic = 0.38
    paint.roughness = 0.34

    var glass := StandardMaterial3D.new()
    glass.albedo_color = Color(0.10, 0.18, 0.22)
    glass.metallic = 0.24
    glass.roughness = 0.18

    var chassis := MeshInstance3D.new()
    var chassis_mesh := BoxMesh.new()
    chassis_mesh.size = Vector3(2.0, 0.68, 4.1)
    chassis.mesh = chassis_mesh
    chassis.position.y = 0.58
    chassis.material_override = paint
    car.add_child(chassis)

    var cabin := MeshInstance3D.new()
    var cabin_mesh := BoxMesh.new()
    cabin_mesh.size = Vector3(1.52, 0.76, 2.05)
    cabin.mesh = cabin_mesh
    cabin.position = Vector3(0.0, 1.25, 0.18)
    cabin.material_override = glass
    car.add_child(cabin)

    var wheel_mat := StandardMaterial3D.new()
    wheel_mat.albedo_color = Color(0.035, 0.04, 0.045)
    for x in [-1.0, 1.0]:
        for z in [-1.32, 1.32]:
            var wheel := MeshInstance3D.new()
            var wheel_mesh := CylinderMesh.new()
            wheel_mesh.top_radius = 0.38
            wheel_mesh.bottom_radius = 0.38
            wheel_mesh.height = 0.24
            wheel.mesh = wheel_mesh
            wheel.rotation.z = PI * 0.5
            wheel.position = Vector3(x, 0.37, z)
            wheel.material_override = wheel_mat
            wheel.name = "TrafficWheel_%s_%s" % [str(x), str(z)]
            car.add_child(wheel)

            var hub := MeshInstance3D.new()
            var hub_mesh := CylinderMesh.new()
            hub_mesh.top_radius = 0.17
            hub_mesh.bottom_radius = 0.17
            hub_mesh.height = 0.255
            hub.mesh = hub_mesh
            hub.rotation.z = PI * 0.5
            hub.position = Vector3(x * 1.006, 0.37, z)
            var hub_mat := StandardMaterial3D.new()
            hub_mat.albedo_color = Color(0.44, 0.47, 0.50)
            hub_mat.metallic = 0.84
            hub_mat.roughness = 0.25
            hub.material_override = hub_mat
            car.add_child(hub)

    var trim := StandardMaterial3D.new()
    trim.albedo_color = Color(0.045, 0.05, 0.055)
    var chrome := StandardMaterial3D.new()
    chrome.albedo_color = Color(0.5, 0.54, 0.57)
    chrome.metallic = 0.88
    chrome.roughness = 0.22
    _add_car_detail(car, "FrontBumper", Vector3(1.9, 0.15, 0.15), Vector3(0, 0.42, -2.08), trim)
    _add_car_detail(car, "RearBumper", Vector3(1.9, 0.15, 0.15), Vector3(0, 0.42, 2.08), trim)
    _add_car_detail(car, "FrontGrille", Vector3(0.66, 0.22, 0.045), Vector3(0, 0.67, -2.09), chrome)
    for x in [-0.67, 0.67]:
        _add_car_detail(car, "SideMirror", Vector3(0.18, 0.13, 0.22), Vector3(x * 1.38, 1.34, -0.78), trim)
        _add_car_detail(car, "RearLamp", Vector3(0.34, 0.19, 0.055), Vector3(x, 0.75, 2.08), _make_emissive(Color(0.72, 0.025, 0.018)))
    var lamp_mat := StandardMaterial3D.new()
    lamp_mat.albedo_color = Color(1.0, 0.88, 0.62)
    lamp_mat.emission_enabled = true
    lamp_mat.emission = Color(1.0, 0.72, 0.35)
    for x in [-0.66, 0.66]:
        var lamp := MeshInstance3D.new()
        var lamp_mesh := BoxMesh.new()
        lamp_mesh.size = Vector3(0.34, 0.18, 0.08)
        lamp.mesh = lamp_mesh
        lamp.position = Vector3(x, 0.68, -2.08)
        lamp.material_override = lamp_mat
        car.add_child(lamp)

    _add_car_detail(car, "FrontPlate", Vector3(0.42, 0.10, 0.025), Vector3(0, 0.50, -2.13), chrome)
    _add_car_detail(car, "RearPlate", Vector3(0.42, 0.10, 0.025), Vector3(0, 0.50, 2.13), chrome)


func _make_emissive(color: Color) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.emission_enabled = true
    material.emission = color
    material.emission_energy_multiplier = 0.75
    return material


func _add_car_detail(car: Node3D, node_name: String, dimensions: Vector3, local_position: Vector3, material: Material) -> void:
    var detail := MeshInstance3D.new()
    detail.name = node_name
    var mesh := BoxMesh.new()
    mesh.size = dimensions
    detail.mesh = mesh
    detail.position = local_position
    detail.material_override = material
    car.add_child(detail)
