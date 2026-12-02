extends Node3D
## Small, mobile-friendly ring-road traffic simulation.

const TRAFFIC_VEHICLE_SCRIPT := preload("res://scripts/traffic_vehicle.gd")

@export_range(0, 12, 1) var traffic_count: int = 10
@export var ring_radii: Array[float] = [42.0, 88.0, 145.0, 205.0]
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
    var angle := PI * 0.5 + float(lane_slot) * TAU / 3.0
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

    # Parent before importing/inspecting the GLB: MeshInstance3D global
    # transforms are only valid after the vehicle belongs to the scene tree.
    add_child(car)
    _build_car_visual(car, index)
    traffic_vehicles.append(car)

func _build_car_visual(car: CharacterBody3D, index: int) -> void:
    # Use authored CC0 GLB vehicles for traffic. Keep physics/collision separate
    # so a visual asset can never destabilize the driving simulation.
    # Police liveries are reserved for PoliceManager. Civilian traffic
    # cycles between the two civilian body styles instead of spawning an
    # unmarked police cruiser as ordinary road traffic.
    var model_paths := [
        "res://assets/vehicles/sedan.glb",
        "res://assets/vehicles/suv.glb",
        "res://assets/vehicles/sport-sedan.glb",
        "res://assets/vehicles/boxy-off-roader.glb",
        "res://assets/vehicles/rear-engine-sports-coupe.glb",
        "res://assets/vehicles/hot-hatchback.glb"
    ]
    var model_path: String = model_paths[index % model_paths.size()]
    var packed := load(model_path) as PackedScene if ResourceLoader.exists(model_path) else null
    if packed != null:
        var visual := packed.instantiate() as Node3D
        if visual != null:
            visual.name = "TrafficVehicleGLB"
            # Add to the active scene tree before reading global transforms.
            # Calling global_transform on an unparented GLB produces engine errors.
            car.add_child(visual)
            var bounds := _get_visual_bounds(visual)
            if bounds.size.x > 0.01 and bounds.size.y > 0.01 and bounds.size.z > 0.01:
                # Fit the imported model to the established 4.1 m traffic footprint.
                var fit := minf(2.0 / bounds.size.x, minf(1.48 / bounds.size.y, 4.1 / bounds.size.z))
                visual.scale = Vector3.ONE * fit
                visual.position = Vector3(
                    -bounds.get_center().x * fit,
                    0.02 - bounds.position.y * fit,
                    -bounds.get_center().z * fit
                )
            _apply_vehicle_material_quality(visual)
            return
    # A missing asset is a build error, but retain a safe visible fallback for
    # editor sessions where the CI-downloaded GLB pack has not been imported.
    push_warning("TrafficManager: missing GLB vehicle asset: " + model_path)
    _build_fallback_vehicle(car, index)

func _get_visual_bounds(root: Node3D) -> AABB:
    # Return bounds in the imported root's local space. Using world-space bounds
    # here adds the traffic car's city position a second time when centering the
    # GLB, which displaced vehicles farther from the origin.
    var result := AABB()
    var found := false
    var inverse_root := root.global_transform.affine_inverse()
    var mesh_nodes := root.find_children("*", "MeshInstance3D", true, false)
    if root is MeshInstance3D:
        mesh_nodes.push_front(root)
    for node in mesh_nodes:
        var mesh_node := node as MeshInstance3D
        if mesh_node == null or mesh_node.mesh == null:
            continue
        var relative_transform := inverse_root * mesh_node.global_transform
        var transformed: AABB = mesh_node.mesh.get_aabb() * relative_transform
        result = transformed if not found else result.merge(transformed)
        found = true
    return result

func _apply_vehicle_material_quality(root: Node) -> void:
    for node in root.find_children("*", "MeshInstance3D", true, false):
        var mesh_node := node as MeshInstance3D
        if mesh_node == null:
            continue
        mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
        mesh_node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
        if mesh_node.mesh == null:
            continue
        for surface_index in range(mesh_node.mesh.get_surface_count()):
            var source := mesh_node.get_active_material(surface_index) as StandardMaterial3D
            if source == null:
                continue
            var refined := source.duplicate(true) as StandardMaterial3D
            if refined == null:
                continue
            var label := (source.resource_name + " " + mesh_node.name).to_lower()
            if label.contains("glass") or label.contains("window"):
                refined.metallic = 0.0
                refined.roughness = minf(refined.roughness, 0.16)
                refined.clearcoat_enabled = true
                refined.clearcoat = 0.55
            elif label.contains("tire") or label.contains("tyre") or label.contains("rubber"):
                refined.metallic = 0.0
                refined.roughness = maxf(refined.roughness, 0.88)
            elif label.contains("chrome") or label.contains("metal") or label.contains("rim"):
                refined.metallic = maxf(refined.metallic, 0.72)
                refined.roughness = clampf(refined.roughness, 0.22, 0.42)
            else:
                refined.metallic = maxf(refined.metallic, 0.18)
                refined.roughness = clampf(refined.roughness, 0.28, 0.48)
                refined.clearcoat_enabled = true
                refined.clearcoat = 0.28
            mesh_node.set_surface_override_material(surface_index, refined)

func _build_fallback_vehicle(car: CharacterBody3D, index: int) -> void:
    var paint := StandardMaterial3D.new()
    var palette := [Color(0.58, 0.12, 0.10), Color(0.12, 0.25, 0.48), Color(0.68, 0.66, 0.58)]
    paint.albedo_color = palette[index % palette.size()]
    paint.metallic = 0.3
    paint.roughness = 0.42
    var body := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = Vector3(1.9, 0.65, 4.0)
    body.mesh = mesh
    body.position.y = 0.58
    body.material_override = paint
    car.add_child(body)
    var cabin := MeshInstance3D.new()
    var cabin_mesh := BoxMesh.new()
    cabin_mesh.size = Vector3(1.5, 0.7, 2.0)
    cabin.mesh = cabin_mesh
    cabin.position = Vector3(0.0, 1.15, 0.1)
    var glass := StandardMaterial3D.new()
    glass.albedo_color = Color(0.08, 0.13, 0.17)
    glass.roughness = 0.18
    cabin.material_override = glass
    car.add_child(cabin)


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
