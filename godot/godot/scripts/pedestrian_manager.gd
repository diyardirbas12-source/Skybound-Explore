extends Node3D
## Lightweight pedestrian crowd with proximity reactions and simple separation.
## Distinct licensed rigged human GLBs provide textured pedestrian visuals and baked locomotion clips.

@export_range(4, 24, 1) var pedestrian_count: int = 6
@export var walk_speed_min: float = 1.0
@export var walk_speed_max: float = 1.7
@export var sidewalk_radii: Array[float] = [81.0, 99.0]
@export var random_seed: int = 19027
@export var player_notice_distance: float = 5.5
@export var vehicle_notice_distance: float = 10.0
@export var flee_speed_multiplier: float = 1.65
@export var personal_space_radius: float = 1.35
@export var separation_strength: float = 2.2
@export var obstacle_probe_distance: float = 2.6
@export_flags_3d_physics var obstacle_collision_mask: int = 1

var rng := RandomNumberGenerator.new()
var pedestrians: Array[Node3D] = []
var destinations: Array[Vector3] = []
var speeds: Array[float] = []
var player: Node3D
var npc_character_paths: Array[String] = []
var npc_character_scenes: Array[PackedScene] = []
var npc_animations: Dictionary = {}
var ai_tick_accumulator: float = 0.0
var desired_crowd_count: int = 6
var population_ready: bool = false
var population_worker_active: bool = false
@export_range(0.05, 0.20, 0.01) var ai_tick_interval: float = 0.10

func _ready() -> void:
    rng.seed = random_seed
    player = get_parent().get_node_or_null("Player") as Node3D
    desired_crowd_count = clampi(pedestrian_count, 4, 24)
    # Define the source library before waiting for city generation. The quality
    # governor can request a target count while this node is suspended; the
    # request is remembered and applied only after safe spawn parcels exist.
    npc_character_paths = [
        "res://assets/people/casual-man.glb",
        "res://assets/people/casual-woman.glb",
        "res://assets/people/business-man.glb",
        "res://assets/people/business-woman.glb",
        "res://assets/people/construction-worker.glb",
        "res://assets/people/soldier.glb",
        "res://assets/people/doctor.glb",
        "res://assets/people/runner-woman.glb"
    ]
    var city := get_parent().get_node_or_null("City")
    if city != null and city.has_signal("world_ready"):
        await city.world_ready
    population_ready = true
    call_deferred("_refresh_population")


func _process(delta: float) -> void:
    # Crowd steering and physics raycasts are not useful at render-frame rate.
    # Run decisions at a fixed 10 Hz and integrate the full elapsed interval;
    # rendering remains smooth because character transforms interpolate visually
    # at the engine frame rate. This cuts repeated O(n²) separation work on mobile.
    ai_tick_accumulator += delta
    if ai_tick_accumulator < ai_tick_interval:
        return
    var ai_delta := minf(ai_tick_accumulator, 0.20)
    ai_tick_accumulator = 0.0

    var vehicles := get_tree().get_nodes_in_group("driveable_vehicles")
    vehicles.append_array(get_tree().get_nodes_in_group("traffic_vehicles"))
    for index in range(pedestrians.size()):
        var person := pedestrians[index]
        if not is_instance_valid(person):
            continue

        var position_now := person.global_position
        # Distant pedestrians are background set dressing. Freeze their decision,
        # separation and obstacle queries outside the active 110 m gameplay bubble.
        # They resume normal AI as soon as the player approaches.
        if is_instance_valid(player) and position_now.distance_squared_to(player.global_position) > 12100.0:
            continue

        var flee_vector := Vector3.ZERO
        var fleeing := false

        if is_instance_valid(player) and player.visible:
            var player_offset: Vector3 = position_now - player.global_position
            player_offset.y = 0.0
            var player_distance := player_offset.length()
            if player_distance > 0.05 and player_distance < player_notice_distance:
                flee_vector += player_offset.normalized() * (1.0 - player_distance / player_notice_distance)
                fleeing = true

        for vehicle_node in vehicles:
            var vehicle := vehicle_node as Node3D
            if vehicle == null or not is_instance_valid(vehicle):
                continue
            var vehicle_offset: Vector3 = position_now - vehicle.global_position
            vehicle_offset.y = 0.0
            var vehicle_distance := vehicle_offset.length()
            if vehicle_distance > 0.05 and vehicle_distance < vehicle_notice_distance:
                var weight := 1.0 - vehicle_distance / vehicle_notice_distance
                flee_vector += vehicle_offset.normalized() * weight * 1.8
                fleeing = true

        var separation := Vector3.ZERO
        for other_index in range(pedestrians.size()):
            if other_index == index:
                continue
            var other := pedestrians[other_index]
            if not is_instance_valid(other):
                continue
            var offset: Vector3 = position_now - other.global_position
            offset.y = 0.0
            var distance := offset.length()
            if distance > 0.01 and distance < personal_space_radius:
                separation += offset.normalized() * (1.0 - distance / personal_space_radius)

        var desired_direction := Vector3.ZERO
        if fleeing and flee_vector.length_squared() > 0.01:
            var escape_target := position_now + flee_vector.normalized() * 8.0
            # Fleeing must not create a destination across a road or inside a
            # building parcel. Project it to a verified point on the sidewalk ring.
            destinations[index] = _project_to_sidewalk_ring(escape_target)
            var safe_escape_offset: Vector3 = destinations[index] - position_now
            safe_escape_offset.y = 0.0
            desired_direction = safe_escape_offset.normalized() if safe_escape_offset.length_squared() > 0.01 else Vector3.ZERO
        else:
            var target := destinations[index]
            var offset_to_target: Vector3 = target - position_now
            offset_to_target.y = 0.0
            if offset_to_target.length() < 1.4:
                _choose_next_destination(index)
                offset_to_target = destinations[index] - position_now
            desired_direction = offset_to_target.normalized()

        if separation.length_squared() > 0.001:
            desired_direction = (desired_direction + separation * separation_strength).normalized()

        if desired_direction.length_squared() > 0.001:
            desired_direction = _avoid_obstacles(position_now, desired_direction)
            var pace := speeds[index] * (flee_speed_multiplier if fleeing else 1.0)
            var proposed_position := person.global_position + desired_direction * pace * ai_delta
            var constrained_position := _project_to_sidewalk_ring(proposed_position)
            if is_finite(constrained_position.x) and is_finite(constrained_position.z):
                person.global_position = constrained_position
            var target_yaw := atan2(desired_direction.x, desired_direction.z)
            person.rotation.y = lerp_angle(person.rotation.y, target_yaw, minf(1.0, ai_delta * 5.0))
            _play_npc_animation(person, true, fleeing, pace)
        else:
            _play_npc_animation(person, false)

func _spawn_pedestrian(index: int) -> bool:
    if npc_character_scenes.is_empty():
        push_error("Cannot spawn pedestrian: no authored GLB characters are loaded.")
        return false
    var selected_scene: PackedScene = npc_character_scenes[index % npc_character_scenes.size()]
    var person := selected_scene.instantiate() as Node3D
    if person == null:
        push_error("Pedestrian GLB root must be Node3D: " + selected_scene.resource_path)
        return false
    person.name = "Pedestrian_%02d" % index
    # Explicit marker distinguishes an authored rigged pedestrian from a primitive placeholder.
    var rigged_marker := Node3D.new()
    rigged_marker.name = "RiggedPedestrian"
    person.add_child(rigged_marker)
    var radius: float = sidewalk_radii[rng.randi_range(0, sidewalk_radii.size() - 1)]
    var angle := rng.randf_range(0.0, TAU)
    var safe_spawn := _find_safe_sidewalk_position(angle, radius, 3.0)
    if not is_finite(safe_spawn.x) or not is_finite(safe_spawn.z):
        push_error("No collision-free authored sidewalk spawn was found for pedestrian %d." % index)
        person.free()
        return false
    person.position = safe_spawn
    person.scale = Vector3.ONE * 0.98
    var npc_anim := CharacterAssembler.find_animation_player(person)
    if npc_anim == null:
        var animation_nodes := person.find_children("*", "AnimationPlayer", true, false)
        if not animation_nodes.is_empty():
            npc_anim = animation_nodes[0] as AnimationPlayer
    if npc_anim == null:
        push_error("Pedestrian GLB has no AnimationPlayer: " + selected_scene.resource_path)
        person.free()
        return false
    var has_locomotion := false
    for clip_name in npc_anim.get_animation_list():
        var lowered_clip := clip_name.to_lower()
        if lowered_clip.contains("walk") or lowered_clip.contains("run") or lowered_clip.contains("idle") or lowered_clip.contains("stand"):
            var locomotion_clip := npc_anim.get_animation(clip_name)
            if locomotion_clip != null:
                locomotion_clip.loop_mode = Animation.LOOP_LINEAR
                has_locomotion = true
    if not has_locomotion:
        push_error("Pedestrian GLB has no locomotion clips: " + selected_scene.resource_path)
        person.free()
        return false
    npc_anim.speed_scale = rng.randf_range(0.94, 1.06)
    add_child(person)
    pedestrians.append(person)
    npc_animations[person.get_instance_id()] = npc_anim
    speeds.append(rng.randf_range(walk_speed_min, walk_speed_max))
    destinations.append(Vector3.ZERO)
    _choose_next_destination(index)
    return true

func _play_npc_animation(person: Node3D, moving: bool, running: bool = false, movement_speed: float = 1.35) -> void:
    var anim := npc_animations.get(person.get_instance_id()) as AnimationPlayer
    if anim == null:
        return
    # Keep the authored gait cadence proportional to the actual AI movement
    # speed. Fleeing pedestrians must not slide with a normal walking cycle.
    anim.speed_scale = clampf(movement_speed / 1.35, 0.72, 1.42) if moving else 1.0
    var desired := ""
    var available := anim.get_animation_list()
    if moving and running:
        for animation_name in available:
            var lowered := animation_name.to_lower()
            if lowered.contains("run") or lowered.contains("sprint"):
                desired = animation_name
                break
    if moving and desired == "":
        for animation_name in available:
            if animation_name.to_lower().contains("walk"):
                desired = animation_name
                break
    if not moving:
        for animation_name in available:
            var lowered := animation_name.to_lower()
            if lowered.contains("idle") or lowered.contains("stand"):
                desired = animation_name
                break
    if desired != "":
        if anim.current_animation != desired or not anim.is_playing():
            anim.play(desired, 0.22)


func _customize_pedestrian(character_root: Node3D, index: int) -> void:
    # Preserve the imported character's authored PBR textures and normal maps.
    # Only tint existing surface materials; replacing them with new flat-color
    # overrides erased skin/clothing detail and made the rig look synthetic.
    var shirt_colors := [
        Color(0.82, 0.88, 0.96), Color(0.94, 0.76, 0.70),
        Color(0.76, 0.91, 0.80), Color(0.96, 0.88, 0.73),
        Color(0.82, 0.84, 0.92), Color(0.96, 0.91, 0.80),
        Color(0.88, 0.78, 0.94), Color(0.98, 0.98, 0.92)
    ]
    var trouser_colors := [
        Color(0.72, 0.76, 0.84), Color(0.82, 0.84, 0.90),
        Color(0.88, 0.82, 0.73), Color(0.76, 0.86, 0.82)
    ]
    var skin_tints := [
        Color(1.0, 0.94, 0.88), Color(0.91, 0.82, 0.75),
        Color(1.0, 0.98, 0.91), Color(0.84, 0.75, 0.68),
        Color(0.96, 0.87, 0.80)
    ]
    for node in character_root.find_children("*", "MeshInstance3D", true, false):
        var mesh_node := node as MeshInstance3D
        if mesh_node == null or mesh_node.mesh == null:
            continue
        var mesh_name := (mesh_node.name + " " + str(mesh_node.mesh.resource_name)).to_lower()
        for surface_index in range(mesh_node.mesh.get_surface_count()):
            var source := mesh_node.get_active_material(surface_index) as StandardMaterial3D
            if source == null:
                continue
            var refined := source.duplicate(true) as StandardMaterial3D
            if refined == null:
                continue
            if mesh_name.contains("shirt") or mesh_name.contains("tshirt") or mesh_name.contains("top"):
                refined.albedo_color = refined.albedo_color * shirt_colors[index % shirt_colors.size()]
                refined.roughness = maxf(refined.roughness, 0.72)
            elif mesh_name.contains("jean") or mesh_name.contains("trouser") or mesh_name.contains("pant"):
                refined.albedo_color = refined.albedo_color * trouser_colors[(index * 3) % trouser_colors.size()]
                refined.roughness = maxf(refined.roughness, 0.82)
            elif mesh_name.contains("skin") or mesh_name.contains("body") or mesh_name.contains("head"):
                refined.albedo_color = refined.albedo_color * skin_tints[(index * 2) % skin_tints.size()]
                refined.roughness = clampf(refined.roughness, 0.48, 0.78)
                refined.subsurf_scatter_enabled = true
                refined.subsurf_scatter_strength = 0.08
            mesh_node.set_surface_override_material(surface_index, refined)
    var body_scale := rng.randf_range(0.97, 1.03)
    character_root.scale = Vector3.ONE * body_scale

func _find_safe_sidewalk_position(origin_angle: float, preferred_radius: float, clearance: float = 3.0) -> Vector3:
    if sidewalk_radii.is_empty():
        return Vector3(INF, 0.0, INF)
    var ordered_radii: Array[float] = sidewalk_radii.duplicate()
    ordered_radii.sort_custom(func(a: float, b: float) -> bool:
        return absf(a - preferred_radius) < absf(b - preferred_radius)
    )
    var city := get_parent().get_node_or_null("City")
    for radius in ordered_radii:
        # Probe both sides of the intended angle in small increments. This
        # keeps pedestrians on the same street ring while avoiding blocked lots.
        for step in range(25):
            var signed_step := 0.0
            if step > 0:
                var magnitude := float(ceil(float(step) * 0.5)) * 0.055
                signed_step = magnitude if step % 2 == 1 else -magnitude
            var angle := origin_angle + signed_step
            var candidate := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
            var clear := true
            if city != null and city.has_method("is_city_position_clear"):
                clear = bool(city.call("is_city_position_clear", candidate, clearance))
            if clear:
                return candidate
    return Vector3(INF, 0.0, INF)


func _project_to_sidewalk_ring(point: Vector3) -> Vector3:
    if sidewalk_radii.is_empty():
        return Vector3(INF, 0.0, INF)
    var radial := Vector2(point.x, point.z)
    var angle := atan2(radial.y, radial.x) if radial.length_squared() > 0.0001 else 0.0
    var radius := float(sidewalk_radii[0])
    var nearest_error := INF
    for candidate_radius in sidewalk_radii:
        var error := absf(radial.length() - float(candidate_radius))
        if error < nearest_error:
            nearest_error = error
            radius = float(candidate_radius)
    return _find_safe_sidewalk_position(angle, radius, 3.0)


func _choose_next_destination(index: int) -> void:
    var person := pedestrians[index]
    var current_radius := Vector2(person.position.x, person.position.z).length()
    var angle := atan2(person.position.z, person.position.x)
    var direction := -1.0 if rng.randf() < 0.5 else 1.0
    var sidewalk_radius := sidewalk_radii[0]
    var nearest_error := INF
    for candidate_radius in sidewalk_radii:
        var error := absf(current_radius - float(candidate_radius))
        if error < nearest_error:
            nearest_error = error
            sidewalk_radius = float(candidate_radius)

    # Choose the next point on the same sidewalk loop. Every candidate is
    # checked against all registered city parcels before it becomes a target.
    for attempt in range(20):
        var angular_step := rng.randf_range(0.12, 0.26) + float(attempt) * 0.025
        var next_angle := angle + direction * angular_step
        var candidate := _find_safe_sidewalk_position(next_angle, sidewalk_radius, 3.0)
        if is_finite(candidate.x) and is_finite(candidate.z):
            destinations[index] = candidate
            return
        direction *= -1.0
    # If both adjacent arcs are blocked, hold position rather than walking
    # through a building or across a carriageway.
    destinations[index] = person.position

func _avoid_obstacles(origin: Vector3, direction: Vector3) -> Vector3:
    var flat_direction := direction
    flat_direction.y = 0.0
    if flat_direction.length_squared() < 0.001:
        return Vector3.ZERO
    flat_direction = flat_direction.normalized()

    var space := get_world_3d().direct_space_state
    var ray_start := origin + Vector3.UP * 0.9
    var ray_end := ray_start + flat_direction * obstacle_probe_distance
    var query := PhysicsRayQueryParameters3D.create(ray_start, ray_end, obstacle_collision_mask)
    query.collide_with_areas = false
    var hit := space.intersect_ray(query)
    if hit.is_empty():
        return flat_direction

    var wall_normal: Vector3 = hit.get("normal", Vector3.ZERO)
    wall_normal.y = 0.0
    if wall_normal.length_squared() > 0.01:
        wall_normal = wall_normal.normalized()

    var left := flat_direction.rotated(Vector3.UP, PI * 0.62)
    var right := flat_direction.rotated(Vector3.UP, -PI * 0.62)
    var candidates: Array[Vector3] = [left, right]
    if wall_normal.length_squared() > 0.01:
        candidates.insert(0, (wall_normal + left * 0.35).normalized())
        candidates.insert(1, (wall_normal + right * 0.35).normalized())

    for candidate in candidates:
        var candidate_end := ray_start + candidate * obstacle_probe_distance
        var candidate_query := PhysicsRayQueryParameters3D.create(ray_start, candidate_end, obstacle_collision_mask)
        candidate_query.collide_with_areas = false
        if space.intersect_ray(candidate_query).is_empty():
            return candidate

    return wall_normal if wall_normal.length_squared() > 0.01 else -flat_direction

func _load_npc_scene_threaded(model_path: String) -> PackedScene:
    var cached := ResourceLoader.get_cached_ref(model_path) as PackedScene
    if cached != null:
        return cached

    var request_error := ResourceLoader.load_threaded_request(model_path, "PackedScene", false)
    if request_error != OK:
        var initial_status := ResourceLoader.load_threaded_get_status(model_path)
        if initial_status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
            push_error("Could not begin threaded pedestrian GLB load: " + model_path + " error=" + str(request_error))
            return null

    for waited_frames in range(1800):
        var status := ResourceLoader.load_threaded_get_status(model_path)
        if status == ResourceLoader.THREAD_LOAD_LOADED:
            var loaded_resource := ResourceLoader.load_threaded_get(model_path)
            var packed := loaded_resource as PackedScene
            if packed == null:
                push_error("Threaded pedestrian GLB load did not return PackedScene: " + model_path)
            return packed
        if status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
            push_error("Threaded pedestrian GLB load failed: " + model_path + " status=" + str(status))
            return null
        await get_tree().process_frame
    push_error("Threaded pedestrian GLB load timed out after 1800 frames: " + model_path)
    return null


func _ensure_npc_character_scenes(required_count: int) -> bool:
    var target_count := clampi(required_count, 0, npc_character_paths.size())
    while npc_character_scenes.size() < target_count:
        var model_path: String = npc_character_paths[npc_character_scenes.size()]
        if not ResourceLoader.exists(model_path):
            push_error("Required pedestrian GLB is missing: " + model_path)
            return false
        var model_scene := await _load_npc_scene_threaded(model_path)
        if model_scene == null:
            push_error("Required pedestrian GLB failed to import: " + model_path)
            return false
        npc_character_scenes.append(model_scene)
        # One character rig/texture set enters memory per rendered frame. This
        # avoids a burst of GLB decompression on the low-memory Android target.
        await get_tree().process_frame
    return true


func set_crowd_limit(target_count: int) -> void:
    desired_crowd_count = clampi(target_count, 4, 24)
    # AdaptiveQuality runs before this manager's city-ready continuation on
    # first launch. Remember the request instead of creating nodes in a loop
    # with an empty model list (which previously caused an infinite loop).
    if population_ready:
        call_deferred("_refresh_population")


func _refresh_population() -> void:
    if not population_ready or population_worker_active:
        return
    population_worker_active = true

    while true:
        var target_count := desired_crowd_count
        var required_models := mini(target_count, npc_character_paths.size())
        var character_models_ready := await _ensure_npc_character_scenes(required_models)
        if not character_models_ready:
            set_process(false)
            break

        while pedestrians.size() > desired_crowd_count:
            var person: Node3D = pedestrians.pop_back()
            if is_instance_valid(person):
                npc_animations.erase(person.get_instance_id())
                person.queue_free()
            if not destinations.is_empty():
                destinations.pop_back()
            if not speeds.is_empty():
                speeds.pop_back()
            await get_tree().process_frame

        var spawn_failed := false
        while pedestrians.size() < desired_crowd_count:
            var next_index := pedestrians.size()
            if not _spawn_pedestrian(next_index):
                push_error("Crowd population stopped safely after a pedestrian failed to spawn.")
                spawn_failed = true
                break
            await get_tree().process_frame

        if spawn_failed or pedestrians.size() == desired_crowd_count:
            break

    population_worker_active = false
    # A quality target can change while threaded GLB loading is suspended.
    # Re-check after releasing the worker lock so the newest request is never lost.
    if population_ready and pedestrians.size() != desired_crowd_count:
        call_deferred("_refresh_population")


