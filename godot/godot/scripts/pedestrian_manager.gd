extends Node3D
## Lightweight pedestrian crowd with proximity reactions and simple separation.
## Distinct licensed rigged human GLBs provide textured pedestrian visuals and baked locomotion clips.

@export_range(4, 24, 1) var pedestrian_count: int = 16
@export var walk_speed_min: float = 1.0
@export var walk_speed_max: float = 1.7
@export var sidewalk_radii: Array[float] = [35.0, 81.0, 138.0, 198.0]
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
var character_scene: PackedScene
var npc_character_scenes: Array[PackedScene] = []
var npc_animations: Dictionary = {}
var ai_tick_accumulator: float = 0.0
@export_range(0.05, 0.20, 0.01) var ai_tick_interval: float = 0.10

func _ready() -> void:
    rng.seed = random_seed
    player = get_parent().get_node_or_null("Player") as Node3D
    character_scene = load("res://assets/character/human_base_anim.glb") as PackedScene if ResourceLoader.exists("res://assets/character/human_base_anim.glb") else null
    # Prefer individually authored, rigged people with their own faces, body proportions,
    # clothing textures and embedded locomotion clips. The legacy modular character is
    # retained only as a safe fallback for editor sessions without the downloaded pack.
    var people_paths: Array[String] = [
        "res://assets/people/casual-man.glb",
        "res://assets/people/casual-woman.glb",
        "res://assets/people/business-man.glb",
        "res://assets/people/business-woman.glb",
        "res://assets/people/construction-worker.glb",
        "res://assets/people/soldier.glb",
        "res://assets/people/doctor.glb",
        "res://assets/people/runner-woman.glb"
    ]
    for people_path in people_paths:
        if ResourceLoader.exists(people_path):
            var people_scene := load(people_path) as PackedScene
            if people_scene != null:
                npc_character_scenes.append(people_scene)
    for index in range(pedestrian_count):
        _spawn_pedestrian(index)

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
            desired_direction = flee_vector.normalized()
            var escape_target := position_now + desired_direction * 8.0
            # Fleeing must not create a destination across a road or outside
            # the sidewalk network. Project the escape point back to its
            # nearest authored sidewalk ring while preserving its direction.
            destinations[index] = _project_to_sidewalk_ring(escape_target)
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
            person.global_position += desired_direction * pace * ai_delta
            var target_yaw := atan2(desired_direction.x, desired_direction.z)
            person.rotation.y = lerp_angle(person.rotation.y, target_yaw, minf(1.0, ai_delta * 5.0))
            _play_npc_animation(person, true, fleeing, pace)
        else:
            _play_npc_animation(person, false)

func _spawn_pedestrian(index: int) -> void:
    var person := Node3D.new()
    person.name = "Pedestrian_%02d" % index
    var radius: float = sidewalk_radii[rng.randi_range(0, sidewalk_radii.size() - 1)]
    var angle := rng.randf_range(0.0, TAU)
    if index < 8:
        # Seed the new residential street with a visible, mixed pedestrian
        # population instead of scattering every resident around empty rings.
        var street_side := -1.0 if index % 2 == 0 else 1.0
        var street_z := 154.0 + float(index / 2) * 34.0 + rng.randf_range(-4.0, 4.0)
        person.position = Vector3(165.0 + street_side * 6.0, 0.0, street_z)
    else:
        person.position = Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)

    var outfit := StandardMaterial3D.new()
    var palette := [
        Color(0.22, 0.31, 0.48), Color(0.48, 0.25, 0.19),
        Color(0.25, 0.38, 0.30), Color(0.48, 0.43, 0.34),
        Color(0.27, 0.28, 0.32), Color(0.52, 0.48, 0.40)
    ]
    outfit.albedo_color = palette[rng.randi_range(0, palette.size() - 1)]
    var torso := MeshInstance3D.new()
    var torso_mesh := CapsuleMesh.new()
    torso_mesh.radius = 0.25
    torso_mesh.height = 0.96
    torso.mesh = torso_mesh
    torso.position.y = 0.78
    torso.material_override = outfit
    person.add_child(torso)

    var skin := StandardMaterial3D.new()
    skin.albedo_color = Color(0.68, 0.49, 0.36)
    var head := MeshInstance3D.new()
    var head_mesh := SphereMesh.new()
    head_mesh.radius = 0.19
    head_mesh.height = 0.38
    head.mesh = head_mesh
    head.position.y = 1.48
    head.material_override = skin
    person.add_child(head)

    var trousers := StandardMaterial3D.new()
    trousers.albedo_color = Color(0.16, 0.18, 0.20)
    trousers.roughness = 0.92
    var footwear := StandardMaterial3D.new()
    footwear.albedo_color = Color(0.045, 0.04, 0.035)
    footwear.roughness = 0.96
    for side in [-1.0, 1.0]:
        var arm := MeshInstance3D.new()
        var arm_mesh := CapsuleMesh.new()
        arm_mesh.radius = 0.085
        arm_mesh.height = 0.62
        arm.mesh = arm_mesh
        arm.position = Vector3(side * 0.31, 0.76, 0.0)
        arm.rotation.z = side * -0.12
        arm.material_override = outfit
        person.add_child(arm)

        var leg := MeshInstance3D.new()
        var leg_mesh := CapsuleMesh.new()
        leg_mesh.radius = 0.115
        leg_mesh.height = 0.72
        leg.mesh = leg_mesh
        leg.position = Vector3(side * 0.13, 0.29, 0.0)
        leg.material_override = trousers
        person.add_child(leg)

        var shoe := MeshInstance3D.new()
        var shoe_mesh := BoxMesh.new()
        shoe_mesh.size = Vector3(0.22, 0.13, 0.34)
        shoe.mesh = shoe_mesh
        shoe.position = Vector3(side * 0.13, 0.055, -0.055)
        shoe.material_override = footwear
        person.add_child(shoe)

    var selected_scene: PackedScene = character_scene
    if not npc_character_scenes.is_empty():
        selected_scene = npc_character_scenes[index % npc_character_scenes.size()]
    if selected_scene != null:
        for child in person.get_children():
            if child is MeshInstance3D:
                (child as MeshInstance3D).visible = false
        var character_instance := selected_scene.instantiate() as Node3D
        if character_instance != null:
            character_instance.name = "RiggedPedestrian"
            character_instance.scale = Vector3.ONE * 0.98
            person.add_child(character_instance)
            # The old MakeHuman base is only used when the dedicated varied
            # character pack is unavailable; its skinned parts remain compatible.
            if npc_character_scenes.is_empty():
                CharacterAssembler.attach_skinned_parts(character_instance, PackedStringArray([
                    "res://assets/character/hair_short02.glb",
                    "res://assets/character/clothing_tshirt.glb",
                    "res://assets/character/clothing_jeans.glb",
                    "res://assets/character/clothing_shoes.glb"
                ]))
                _customize_pedestrian(character_instance, index)
            var npc_anim := CharacterAssembler.find_animation_player(character_instance)
            if npc_anim == null:
                var animation_nodes := character_instance.find_children("*", "AnimationPlayer", true, false)
                if not animation_nodes.is_empty():
                    npc_anim = animation_nodes[0] as AnimationPlayer
            if npc_anim != null:
                # Keep locomotion clips looping and give each pedestrian a small
                # cadence variation so a crowd does not march in perfect sync.
                for clip_name in npc_anim.get_animation_list():
                    var lowered_clip := clip_name.to_lower()
                    if lowered_clip.contains("walk") or lowered_clip.contains("run") or lowered_clip.contains("idle") or lowered_clip.contains("stand"):
                        var locomotion_clip := npc_anim.get_animation(clip_name)
                        if locomotion_clip != null:
                            locomotion_clip.loop_mode = Animation.LOOP_LINEAR
                npc_anim.speed_scale = rng.randf_range(0.94, 1.06)
                npc_animations[person.get_instance_id()] = npc_anim
    add_child(person)
    pedestrians.append(person)
    speeds.append(rng.randf_range(walk_speed_min, walk_speed_max))
    destinations.append(Vector3.ZERO)
    _choose_next_destination(index)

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

func _project_to_sidewalk_ring(point: Vector3) -> Vector3:
    if sidewalk_radii.is_empty():
        return Vector3(point.x, 0.0, point.z)
    var radial := Vector2(point.x, point.z)
    var angle := atan2(radial.y, radial.x) if radial.length_squared() > 0.0001 else 0.0
    var radius := float(sidewalk_radii[0])
    var nearest_error := INF
    for candidate_radius in sidewalk_radii:
        var candidate := float(candidate_radius)
        var error := absf(radial.length() - candidate)
        if error < nearest_error:
            nearest_error = error
            radius = candidate
    return Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)


func _choose_next_destination(index: int) -> void:
    var person := pedestrians[index]
    var current_radius := Vector2(person.position.x, person.position.z).length()
    var angle := atan2(person.position.z, person.position.x)
    var direction := -1.0 if rng.randf() < 0.5 else 1.0
    # Keep pedestrians on the authored sidewalk rings. Earlier random radial
    # drift sent walkers diagonally across carriageways and building plots.
    var sidewalk_radius := sidewalk_radii[0]
    var nearest_error := INF
    for candidate_radius in sidewalk_radii:
        var error := absf(current_radius - float(candidate_radius))
        if error < nearest_error:
            nearest_error = error
            sidewalk_radius = float(candidate_radius)
    var angular_step := rng.randf_range(0.12, 0.26)
    var next_angle := angle + direction * angular_step
    # Small deterministic lane variation keeps walkers from occupying the
    # exact same line while keeping them within the sidewalk's safe band.
    var radius := sidewalk_radius + rng.randf_range(-0.45, 0.45)
    destinations[index] = Vector3(cos(next_angle) * radius, 0.0, sin(next_angle) * radius)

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

func set_crowd_limit(target_count: int) -> void:
    var safe_count := clampi(target_count, 4, 24)
    while pedestrians.size() > safe_count:
        var person: Node3D = pedestrians.pop_back()
        if is_instance_valid(person):
            npc_animations.erase(person.get_instance_id())
            person.queue_free()
        destinations.pop_back()
        speeds.pop_back()
    while pedestrians.size() < safe_count:
        _spawn_pedestrian(pedestrians.size())
