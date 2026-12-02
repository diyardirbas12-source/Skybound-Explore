extends Node3D
## Mobile-friendly police response with bounded pursuit units and obstacle-aware steering.

@export_range(0.0, 15.0, 0.1) var response_delay: float = 2.0
@export_range(1, 3, 1) var max_police_units: int = 2
@export_range(5.0, 24.0, 0.5) var pursuit_speed: float = 13.5
@export_range(5.0, 80.0, 1.0) var spawn_radius: float = 34.0
@export_range(30.0, 220.0, 1.0) var lose_radius: float = 95.0
@export_range(0.1, 1.0, 0.05) var steering_interval: float = 0.20
@export_range(0.5, 8.0, 0.1) var acceleration: float = 4.5
@export_flags_3d_physics var obstacle_collision_mask: int = 1

var player: Node3D
var wanted_level: int = 0
var response_timer: float = 0.0
var scan_accumulator: float = 0.0
var police_units: Array[CharacterBody3D] = []
var siren_materials: Array[StandardMaterial3D] = []
var siren_phase: float = 0.0
var pursuit_speeds: Dictionary = {}
var obstacle_scan_timers: Dictionary = {}
var obstacle_directions: Dictionary = {}

func _ready() -> void:
    _resolve_player()

func _resolve_player() -> void:
    if not is_instance_valid(player):
        player = get_parent().get_node_or_null("Player") as Node3D

func _process(delta: float) -> void:
    _resolve_player()
    if not is_instance_valid(player):
        return
    _prune_invalid_units()
    scan_accumulator += delta
    if scan_accumulator < steering_interval:
        _animate_siren(delta)
        return
    var step := minf(scan_accumulator, steering_interval * 2.0)
    scan_accumulator = 0.0

    if wanted_level > 0:
        var nearest := _nearest_police_distance()
        if police_units.size() < mini(max_police_units, wanted_level):
            if police_units.is_empty() or nearest > lose_radius:
                response_timer += step
            else:
                response_timer = 0.0
            if response_timer >= response_delay:
                _spawn_police_unit(police_units.size())
                response_timer = 0.0
        elif nearest > lose_radius * 1.8:
            response_timer += step
            if response_timer >= 18.0:
                clear_wanted_level()
        else:
            response_timer = 0.0

    _animate_siren(step)

func _physics_process(delta: float) -> void:
    _resolve_player()
    if is_instance_valid(player) and not police_units.is_empty():
        _update_pursuit(delta)

func _nearest_police_distance() -> float:
    var nearest := INF
    for unit in police_units:
        if is_instance_valid(unit):
            nearest = minf(nearest, unit.global_position.distance_to(player.global_position))
    return nearest

func _prune_invalid_units() -> void:
    for index in range(police_units.size() - 1, -1, -1):
        var unit := police_units[index]
        if not is_instance_valid(unit) or unit.is_queued_for_deletion():
            police_units.remove_at(index)
            if is_instance_valid(unit):
                pursuit_speeds.erase(unit.get_instance_id())
                obstacle_scan_timers.erase(unit.get_instance_id())
                obstacle_directions.erase(unit.get_instance_id())

func raise_wanted_level(levels: int = 1) -> void:
    wanted_level = clampi(wanted_level + maxi(0, levels), 0, 3)
    response_timer = 0.0

func clear_wanted_level() -> void:
    wanted_level = 0
    response_timer = 0.0
    for unit in police_units:
        if is_instance_valid(unit):
            unit.queue_free()
    police_units.clear()
    pursuit_speeds.clear()
    obstacle_scan_timers.clear()
    obstacle_directions.clear()
    siren_materials.clear()

func get_active_police_count() -> int:
    _prune_invalid_units()
    return police_units.size()

func _spawn_police_unit(index: int) -> void:
    var angle := PI + TAU * float(index) / float(maxi(1, max_police_units))
    var unit := CharacterBody3D.new()
    unit.name = "PolicePursuit_%02d" % index
    unit.collision_layer = 2
    unit.collision_mask = 1
    var collision := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(2.0, 1.4, 4.2)
    collision.shape = box
    collision.position.y = 0.7
    unit.add_child(collision)
    # Enter the scene tree before querying imported mesh world bounds.
    add_child(unit)

    var path := "res://assets/vehicles/suv.glb"
    var packed := load(path) as PackedScene if ResourceLoader.exists(path) else null
    if packed != null:
        var model := packed.instantiate() as Node3D
        if model != null:
            model.name = "PoliceVehicleGLB"
            unit.add_child(model)
            var bounds := _get_vehicle_bounds(model)
            if bounds.size.x > 0.01 and bounds.size.y > 0.01 and bounds.size.z > 0.01:
                var fit := minf(2.0 / bounds.size.x, minf(1.48 / bounds.size.y, 4.1 / bounds.size.z))
                model.scale = Vector3.ONE * fit
                model.position = Vector3(-bounds.get_center().x * fit, 0.02 - bounds.position.y * fit, -bounds.get_center().z * fit)
            for mesh_node in model.find_children("*", "MeshInstance3D", true, false):
                var mesh_instance := mesh_node as MeshInstance3D
                if mesh_instance == null:
                    continue
                mesh_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
                # Convert the detailed civilian SUV shell into an unbranded
                # dark-navy patrol vehicle while preserving glass, chrome,
                # interior upholstery and all authored PBR maps.
                for surface_index in range(mesh_instance.mesh.get_surface_count() if mesh_instance.mesh != null else 0):
                    var source_material := mesh_instance.get_active_material(surface_index) as StandardMaterial3D
                    if source_material == null:
                        continue
                    var material_name := source_material.resource_name.to_lower()
                    if material_name.contains("paint") or material_name.contains("body"):
                        var patrol_paint := source_material.duplicate(true) as StandardMaterial3D
                        if patrol_paint != null:
                            patrol_paint.albedo_color = Color(0.035, 0.075, 0.14)
                            patrol_paint.roughness = 0.34
                            mesh_instance.set_surface_override_material(surface_index, patrol_paint)
    if unit.get_node_or_null("PoliceVehicleGLB") == null:
        push_warning("PoliceManager: police GLB missing; using fallback vehicle.")
        var fallback := MeshInstance3D.new()
        var mesh := BoxMesh.new()
        mesh.size = Vector3(1.9, 0.7, 4.0)
        fallback.mesh = mesh
        fallback.position.y = 0.6
        var material := StandardMaterial3D.new()
        material.albedo_color = Color(0.045, 0.09, 0.17)
        material.roughness = 0.48
        fallback.material_override = material
        unit.add_child(fallback)

    _add_siren_bar(unit)
    var player_angle := atan2(player.global_position.z, player.global_position.x)
    var spawn_angle := player_angle + angle
    var road_radii: Array[float] = [42.0, 88.0, 145.0, 205.0, 300.0, 390.0, 445.0]
    var player_radius := Vector2(player.global_position.x, player.global_position.z).length()
    var road_radius: float = road_radii[0]
    var best_error := INF
    for candidate_radius in road_radii:
        var error := absf(float(candidate_radius) - player_radius)
        if error < best_error:
            best_error = error
            road_radius = float(candidate_radius)
    var lane_offset := -1.5 if index % 2 == 0 else 1.5
    var spawn_radius_on_lane := road_radius + lane_offset
    unit.global_position = Vector3(cos(spawn_angle) * spawn_radius_on_lane, 0.0, sin(spawn_angle) * spawn_radius_on_lane)
    unit.look_at(Vector3(player.global_position.x, unit.global_position.y, player.global_position.z), Vector3.UP)
    police_units.append(unit)
    pursuit_speeds[unit.get_instance_id()] = 0.0
    obstacle_scan_timers[unit.get_instance_id()] = 0.0

func _add_siren_bar(unit: Node3D) -> void:
    var bar := Node3D.new()
    bar.name = "PoliceLightbar"
    bar.position = Vector3(0.0, 1.48, -0.12)
    unit.add_child(bar)
    for side in [-1.0, 1.0]:
        var lens := MeshInstance3D.new()
        lens.name = "BlueLens" if side < 0.0 else "RedLens"
        var mesh := BoxMesh.new()
        mesh.size = Vector3(0.42, 0.13, 0.24)
        lens.mesh = mesh
        lens.position.x = side * 0.23
        var material := StandardMaterial3D.new()
        material.albedo_color = Color(0.12, 0.20, 0.95) if side < 0.0 else Color(0.85, 0.06, 0.05)
        material.emission_enabled = true
        material.emission = Color(0.1, 0.2, 1.0) if side < 0.0 else Color(1.0, 0.025, 0.01)
        material.emission_energy_multiplier = 2.0
        lens.material_override = material
        bar.add_child(lens)
        siren_materials.append(material)


func _get_vehicle_bounds(root: Node3D) -> AABB:
    root.force_update_transform()
    var combined := AABB()
    var found := false
    for node in root.find_children("*", "MeshInstance3D", true, false):
        var mesh_node := node as MeshInstance3D
        if mesh_node == null or mesh_node.mesh == null:
            continue
        mesh_node.force_update_transform()
        var bounds: AABB = mesh_node.mesh.get_aabb() * mesh_node.global_transform
        combined = bounds if not found else combined.merge(bounds)
        found = true
    return combined

func _animate_siren(delta: float) -> void:
    if siren_materials.is_empty():
        return
    siren_phase = fposmod(siren_phase + delta * 5.0, TAU)
    var blue_on := sin(siren_phase) >= 0.0
    for index in range(siren_materials.size()):
        var material := siren_materials[index]
        if not is_instance_valid(material):
            continue
        var is_blue := index % 2 == 0
        var active := is_blue == blue_on
        var base_color := Color(0.10, 0.20, 0.95) if is_blue else Color(0.85, 0.06, 0.05)
        var glow_color := Color(0.08, 0.18, 1.0) if is_blue else Color(1.0, 0.025, 0.01)
        material.albedo_color = base_color if active else base_color.darkened(0.72)
        material.emission = glow_color if active else Color.BLACK
        material.emission_energy_multiplier = 2.0 if active else 0.0

func _nearest_road_radius(radius: float) -> float:
    var road_radii: Array[float] = [42.0, 88.0, 145.0, 205.0, 300.0, 390.0]
    var nearest := road_radii[0]
    var best_error := INF
    for candidate in road_radii:
        var error := absf(radius - candidate)
        if error < best_error:
            best_error = error
            nearest = candidate
    return nearest


func _nearest_radial_road_angle(angle: float) -> float:
    var road_step := TAU / 12.0
    return wrapf(roundf(angle / road_step) * road_step, 0.0, TAU)


func _get_road_route_direction(unit: Node3D) -> Vector3:
    if not is_instance_valid(player) or not is_instance_valid(unit):
        return Vector3.ZERO
    var unit_position := unit.global_position
    var player_position := player.global_position
    var unit_radial := Vector2(unit_position.x, unit_position.z)
    var player_radial := Vector2(player_position.x, player_position.z)
    if unit_radial.length_squared() < 0.01 or player_radial.length_squared() < 0.01:
        return Vector3(player_position.x - unit_position.x, 0.0, player_position.z - unit_position.z).normalized()

    var current_angle := atan2(unit_radial.y, unit_radial.x)
    var player_angle := atan2(player_radial.y, player_radial.x)
    var current_ring := _nearest_road_radius(unit_radial.length())
    var target_ring := _nearest_road_radius(player_radial.length())
    var avenue_angle := _nearest_radial_road_angle(player_angle)
    var current_avenue := _nearest_radial_road_angle(current_angle)
    var angular_error := wrapf(avenue_angle - current_angle, -PI, PI)
    var target_point: Vector3

    # Stage 1: follow the current ring until reaching the radial avenue nearest
    # the player. Stage 2: use that avenue to change ring. Stage 3: follow the
    # destination ring toward the player's angular position.
    if absf(wrapf(avenue_angle - current_avenue, -PI, PI)) > 0.04:
        target_point = Vector3(cos(avenue_angle) * current_ring, unit_position.y, sin(avenue_angle) * current_ring)
    elif absf(unit_radial.length() - target_ring) > 3.0:
        target_point = Vector3(cos(avenue_angle) * target_ring, unit_position.y, sin(avenue_angle) * target_ring)
    else:
        target_point = Vector3(cos(player_angle) * target_ring, unit_position.y, sin(player_angle) * target_ring)

    var route_offset := target_point - unit_position
    route_offset.y = 0.0
    if route_offset.length_squared() < 0.25:
        var tangent := Vector3(-sin(current_angle), 0.0, cos(current_angle))
        return tangent if angular_error >= 0.0 else -tangent
    return route_offset.normalized()


func _update_pursuit(delta: float) -> void:
    for unit in police_units:
        if not is_instance_valid(unit):
            continue
        var offset := player.global_position - unit.global_position
        offset.y = 0.0
        if offset.length_squared() < 0.1:
            unit.velocity = Vector3.ZERO
            continue

        # Pursuit is routed over the authored concentric roads and radial
        # avenues instead of steering straight through building blocks.
        var direction := _get_road_route_direction(unit)
        if direction.length_squared() < 0.001:
            direction = offset.normalized()
        var instance_id := unit.get_instance_id()
        var scan_timer := float(obstacle_scan_timers.get(instance_id, 0.0)) - delta
        if scan_timer <= 0.0:
            scan_timer = 0.25
            obstacle_directions[instance_id] = _get_obstacle_aware_direction(unit, direction)
        obstacle_scan_timers[instance_id] = scan_timer
        var safe_direction: Vector3 = obstacle_directions.get(instance_id, direction)
        var current_speed := float(pursuit_speeds.get(instance_id, 0.0))
        var target_speed := pursuit_speed if safe_direction.length_squared() > 0.001 else 0.0
        var speed_rate := acceleration if target_speed > current_speed else acceleration * 2.4
        current_speed = move_toward(current_speed, target_speed, speed_rate * delta)
        pursuit_speeds[instance_id] = current_speed
        unit.velocity = safe_direction * current_speed if safe_direction.length_squared() > 0.001 else Vector3.ZERO
        unit.velocity.y = 0.0
        unit.move_and_slide()
        if safe_direction.length_squared() > 0.001:
            var desired_yaw := atan2(safe_direction.x, safe_direction.z)
            unit.rotation.y = lerp_angle(unit.rotation.y, desired_yaw, minf(1.0, delta * 3.5))


func _get_obstacle_aware_direction(unit: Node3D, desired_direction: Vector3) -> Vector3:
    var base_direction := desired_direction
    base_direction.y = 0.0
    if base_direction.length_squared() < 0.001:
        return Vector3.ZERO
    base_direction = base_direction.normalized()
    var space := get_world_3d().direct_space_state
    var ray_start := unit.global_position + Vector3.UP * 0.85
    var offsets: Array[float] = [0.0, 0.32, -0.32, 0.66, -0.66, 0.98, -0.98]
    var best_direction := Vector3.ZERO
    var best_score := -INF
    for angle_offset in offsets:
        var candidate := base_direction.rotated(Vector3.UP, angle_offset).normalized()
        var query := PhysicsRayQueryParameters3D.create(ray_start, ray_start + candidate * 6.5, obstacle_collision_mask)
        query.exclude = [unit.get_rid()]
        if not space.intersect_ray(query).is_empty():
            continue
        var probe := unit.global_position + candidate * 6.5
        var radius := Vector2(probe.x, probe.z).length()
        var ring_error := INF
        for road_radius in [42.0, 88.0, 145.0, 205.0, 300.0, 390.0]:
            ring_error = minf(ring_error, absf(radius - float(road_radius)))
        var angle := atan2(probe.z, probe.x)
        var radial_step := TAU / 12.0
        var nearest_avenue := roundf(angle / radial_step) * radial_step
        var avenue_error := absf(sin(wrapf(angle - nearest_avenue, -PI, PI))) * radius
        var road_error := minf(ring_error, avenue_error)
        var score := candidate.dot(base_direction) * 5.0 - road_error * 0.55 - absf(angle_offset) * 0.12
        if score > best_score:
            best_score = score
            best_direction = candidate
    return best_direction
