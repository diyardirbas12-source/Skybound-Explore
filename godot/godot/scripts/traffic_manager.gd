extends Node3D
## Asynchronous, mobile-friendly ring-road traffic simulation.

const TRAFFIC_VEHICLE_SCRIPT := preload("res://scripts/traffic_vehicle.gd")
const TRAFFIC_MODEL_PATHS := [
    "res://assets/vehicles/sedan.glb",
    "res://assets/vehicles/suv.glb",
    "res://assets/vehicles/sport-sedan.glb",
    "res://assets/vehicles/boxy-off-roader.glb",
    "res://assets/vehicles/rear-engine-sports-coupe.glb",
    "res://assets/vehicles/hot-hatchback.glb"
]

@export_range(0, 12, 1) var traffic_count: int = 3
@export var ring_radii: Array[float] = [90.0]
@export var speed_min: float = 7.0
@export var speed_max: float = 10.0
@export var random_seed: int = 28117

var rng := RandomNumberGenerator.new()
var traffic_vehicles: Array[CharacterBody3D] = []
var desired_traffic_count: int = 3
var population_ready: bool = false
var population_worker_active: bool = false


func _ready() -> void:
    rng.seed = random_seed
    desired_traffic_count = clampi(traffic_count, 0, 12)
    var city := get_parent().get_node_or_null("City")
    if city != null and city.has_signal("world_ready"):
        await city.world_ready
    population_ready = true
    call_deferred("_refresh_population")


func get_traffic_count() -> int:
    return traffic_vehicles.size()


func set_traffic_limit(target_count: int) -> void:
    desired_traffic_count = clampi(target_count, 0, 12)
    if population_ready:
        call_deferred("_refresh_population")


func _refresh_population() -> void:
    if not population_ready or population_worker_active:
        return
    if ring_radii.is_empty() or TRAFFIC_MODEL_PATHS.is_empty():
        push_error("Traffic population cannot start: road radii or authored vehicle library is empty.")
        return

    population_worker_active = true
    var spawn_failed := false

    while true:
        while traffic_vehicles.size() > desired_traffic_count:
            var vehicle: CharacterBody3D = traffic_vehicles.pop_back()
            if is_instance_valid(vehicle):
                vehicle.queue_free()
            await get_tree().process_frame

        while traffic_vehicles.size() < desired_traffic_count:
            var next_index := traffic_vehicles.size()
            var spawned := await _spawn_traffic_vehicle(next_index)
            if not spawned:
                spawn_failed = true
                break
            await get_tree().process_frame

        if spawn_failed or traffic_vehicles.size() == desired_traffic_count:
            break

    population_worker_active = false
    # A target can change while a GLB is loading. Do not lose the newest
    # request when the current worker releases its lock.
    if not spawn_failed and traffic_vehicles.size() != desired_traffic_count:
        call_deferred("_refresh_population")


func _load_vehicle_scene_threaded(model_path: String) -> PackedScene:
    var cached := ResourceLoader.get_cached_ref(model_path) as PackedScene
    if cached != null:
        return cached

    var request_error := ResourceLoader.load_threaded_request(model_path, "PackedScene", false)
    if request_error != OK:
        var initial_status := ResourceLoader.load_threaded_get_status(model_path)
        if initial_status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
            push_error("Could not begin threaded traffic GLB load: " + model_path + " error=" + str(request_error))
            return null

    for waited_frames in range(1800):
        var status := ResourceLoader.load_threaded_get_status(model_path)
        if status == ResourceLoader.THREAD_LOAD_LOADED:
            var loaded_resource := ResourceLoader.load_threaded_get(model_path)
            var packed := loaded_resource as PackedScene
            if packed == null:
                push_error("Threaded traffic GLB did not return PackedScene: " + model_path)
            return packed
        if status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
            push_error("Threaded traffic GLB load failed: " + model_path + " status=" + str(status))
            return null
        await get_tree().process_frame

    push_error("Threaded traffic GLB load timed out after 1800 frames: " + model_path)
    return null


func _spawn_traffic_vehicle(index: int) -> bool:
    if ring_radii.is_empty():
        push_error("Cannot spawn traffic vehicle: ring_radii is empty.")
        return false

    var model_path: String = TRAFFIC_MODEL_PATHS[index % TRAFFIC_MODEL_PATHS.size()]
    if not ResourceLoader.exists(model_path):
        push_error("Required traffic GLB is missing: " + model_path)
        return false
    var packed := await _load_vehicle_scene_threaded(model_path)
    if packed == null:
        return false

    var visual := packed.instantiate() as Node3D
    if visual == null:
        push_error("Traffic GLB root must be Node3D: " + model_path)
        return false
    visual.name = "TrafficVehicleGLB"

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
    # Attach the complete GLB hierarchy before entering the SceneTree so the
    # vehicle's _ready() discovers its authored wheel meshes on first entry.
    car.add_child(visual)
    add_child(car)

    var bounds := _get_visual_bounds(visual)
    if bounds.size.x <= 0.01 or bounds.size.y <= 0.01 or bounds.size.z <= 0.01:
        push_error("Traffic GLB contains no measurable renderable bounds: " + model_path)
        car.queue_free()
        return false

    var fit := minf(2.0 / bounds.size.x, minf(1.48 / bounds.size.y, 4.1 / bounds.size.z))
    visual.scale = Vector3.ONE * fit
    visual.position = Vector3(
        -bounds.get_center().x * fit,
        0.02 - bounds.position.y * fit,
        -bounds.get_center().z * fit
    )
    _apply_vehicle_material_quality(visual)
    traffic_vehicles.append(car)
    return true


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

func _make_emissive(color: Color) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.emission_enabled = true
    material.emission = color
    material.emission_energy_multiplier = 0.75
    return material
