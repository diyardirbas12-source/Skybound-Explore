extends CharacterBody3D
class_name ExplorerPlayer
## Third-person controller with optional rigged GLB character and vehicle interaction.

@export_group("Movement")
@export var walk_speed: float = 4.8
@export var run_speed: float = 7.8
@export var jump_velocity: float = 4.5
@export var acceleration: float = 22.0
@export var deceleration: float = 28.0

@export_group("Camera")
@export var mouse_sensitivity: float = 0.003
@export var touch_sensitivity: float = 0.0054
@export var min_pitch_degrees: float = -55.0
@export var max_pitch_degrees: float = 35.0

@export_group("Character model")
@export var character_model_scene: PackedScene
@export var model_position_offset: Vector3 = Vector3.ZERO
@export var model_yaw_offset_degrees: float = 0.0
@export var idle_animation_name: StringName = &""
@export var walk_animation_name: StringName = &""
@export var run_animation_name: StringName = &""
@export var jump_animation_name: StringName = &""

@onready var pivot: Node3D = $CameraPivot
@onready var fallback_visual: MeshInstance3D = get_node_or_null("Visual") as MeshInstance3D

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var character_visual: Node3D
var animation_player: AnimationPlayer
var active_animation: StringName = &""
var active_vehicle: Node3D
var attached_character_mesh_count: int = 0
var character_local_bounds: AABB

func _ready() -> void:
    if not OS.has_feature("mobile"):
        Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
    _load_character_model()
    _discover_animations()

func _load_character_model() -> void:
    if fallback_visual != null:
        fallback_visual.visible = false
    if character_model_scene == null:
        push_error("Required player character GLB is not assigned in the main scene.")
        return
    var instance := character_model_scene.instantiate()
    if not instance is Node3D:
        push_error("Player character GLB root must be Node3D.")
        instance.queue_free()
        return
    character_visual = instance as Node3D
    character_visual.name = "RiggedCharacter"
    character_local_bounds = _get_character_local_bounds(character_visual)
    if character_local_bounds.size.y < 0.1:
        push_error("Player character GLB has no valid renderable vertical bounds.")
        character_visual.queue_free()
        character_visual = null
        return
    var collision_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
    var capsule := collision_shape.shape as CapsuleShape3D if collision_shape != null else null
    var feet_below_body := -capsule.height * 0.5 if capsule != null else -0.875
    character_visual.position = model_position_offset + Vector3(0.0, feet_below_body - character_local_bounds.position.y, 0.0)
    character_visual.rotation.y = deg_to_rad(model_yaw_offset_degrees)
    add_child(character_visual)
    # Dedicated Vinish people assets are complete dressed characters with their
    # own faces, skeletons and animation clips. Do not layer the older MakeHuman
    # hair/clothing meshes over them; keep those attachments only for the legacy base.
    var is_complete_people_model := character_model_scene.resource_path.contains("/assets/people/")
    if is_complete_people_model:
        var model_meshes := character_visual.find_children("*", "MeshInstance3D", true, false)
        if character_visual is MeshInstance3D:
            model_meshes.push_front(character_visual)
        attached_character_mesh_count = model_meshes.size()
    else:
        attached_character_mesh_count = CharacterAssembler.attach_skinned_parts(character_visual, PackedStringArray([
            "res://assets/character/hair_short02.glb",
            "res://assets/character/clothing_tshirt.glb",
            "res://assets/character/clothing_jeans.glb",
            "res://assets/character/clothing_shoes.glb"
        ]))
    _refine_character_materials(character_visual)
    if fallback_visual != null:
        fallback_visual.visible = false

func _get_character_local_bounds(root_node: Node3D) -> AABB:
    return _collect_character_local_bounds(root_node, root_node, root_node.transform)


func _collect_character_local_bounds(node: Node, root_node: Node3D, parent_transform: Transform3D) -> AABB:
    var accumulated := parent_transform
    if node != root_node and node is Node3D:
        accumulated = parent_transform * (node as Node3D).transform
    var combined := AABB()
    var has_bounds := false
    if node is MeshInstance3D:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance.mesh != null:
            combined = mesh_instance.get_aabb() * accumulated
            has_bounds = true
    for child in node.get_children():
        var child_bounds := _collect_character_local_bounds(child, root_node, accumulated)
        if child_bounds.size.length() > 0.001:
            combined = child_bounds if not has_bounds else combined.merge(child_bounds)
            has_bounds = true
    return combined


func get_character_foot_alignment_error() -> float:
    if character_visual == null or character_local_bounds.size.y < 0.1:
        return INF
    var collision_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
    var capsule := collision_shape.shape as CapsuleShape3D if collision_shape != null else null
    var expected_foot_y := -capsule.height * 0.5 if capsule != null else -0.875
    var actual_foot_y := character_visual.position.y + character_local_bounds.position.y
    return absf(actual_foot_y - expected_foot_y)


func _refine_character_materials(root_node: Node3D) -> void:
    # Preserve the source model's texture maps while tuning physically plausible
    # roughness/specular response for skin, eyes, hair and fabric on mobile.
    var mesh_nodes := root_node.find_children("*", "MeshInstance3D", true, false)
    if root_node is MeshInstance3D:
        mesh_nodes.push_front(root_node)
    for node in mesh_nodes:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance == null or mesh_instance.mesh == null:
            continue
        mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
        mesh_instance.extra_cull_margin = 0.35
        for surface_index in range(mesh_instance.mesh.get_surface_count()):
            var source_material := mesh_instance.get_active_material(surface_index) as StandardMaterial3D
            if source_material == null:
                continue
            var refined := source_material.duplicate(true) as StandardMaterial3D
            if refined == null:
                continue
            var material_label := (source_material.resource_name + " " + mesh_instance.name).to_lower()
            if material_label.contains("eye"):
                refined.roughness = 0.16
                refined.metallic = 0.0
                refined.metallic_specular = 0.62
                refined.clearcoat_enabled = true
                refined.clearcoat = 0.18
            elif material_label.contains("skin") or material_label.contains("body") or material_label.contains("face"):
                refined.roughness = 0.58
                refined.metallic = 0.0
                refined.metallic_specular = 0.48
                refined.subsurf_scatter_enabled = true
                refined.subsurf_scatter_strength = 0.12
                refined.subsurf_scatter_transmittance_color = Color(0.88, 0.56, 0.43)
            elif material_label.contains("hair"):
                refined.roughness = 0.48
                refined.metallic = 0.0
                refined.metallic_specular = 0.42
                refined.anisotropy_enabled = true
                refined.anisotropy = 0.32
            else:
                refined.roughness = maxf(refined.roughness, 0.76)
                refined.metallic = minf(refined.metallic, 0.06)
                refined.clearcoat_enabled = true
                refined.clearcoat = 0.04
            mesh_instance.set_surface_override_material(surface_index, refined)

func _discover_animations() -> void:
    if character_visual == null:
        return
    animation_player = _find_animation_player(character_visual)
    if animation_player == null:
        if character_model_scene != null:
            push_warning("Imported character has no AnimationPlayer; movement works without clips.")
        return
    var names := animation_player.get_animation_list()
    if idle_animation_name == &"":
        idle_animation_name = _find_animation_name(names, ["idle", "stand"])
    if walk_animation_name == &"":
        walk_animation_name = _find_animation_name(names, ["walk"])
    if run_animation_name == &"":
        run_animation_name = _find_animation_name(names, ["run", "sprint"])
    if jump_animation_name == &"":
        jump_animation_name = _find_animation_name(names, ["jump", "fall"])

    # Walk/run/idle clips must loop continuously; otherwise the character
    # reaches the end of one cycle and freezes while the player keeps moving.
    for clip_name in [idle_animation_name, walk_animation_name, run_animation_name]:
        if clip_name != &"" and animation_player.has_animation(clip_name):
            var clip := animation_player.get_animation(clip_name)
            if clip != null:
                clip.loop_mode = Animation.LOOP_LINEAR

    if walk_animation_name == &"" or run_animation_name == &"":
        push_warning("Character locomotion clips are incomplete; check the imported GLB animation tracks.")

func _find_animation_player(root: Node) -> AnimationPlayer:
    if root is AnimationPlayer:
        return root as AnimationPlayer
    for child in root.get_children():
        var found := _find_animation_player(child)
        if found != null:
            return found
    return null

func _find_animation_name(names: PackedStringArray, keywords: Array[String]) -> StringName:
    for keyword in keywords:
        for animation_name in names:
            if animation_name.to_lower().contains(keyword):
                return StringName(animation_name)
    return &""

func _play_character_animation(animation_name: StringName, playback_rate: float = 1.0) -> void:
    if animation_player == null or animation_name == &"":
        return
    if not animation_player.has_animation(animation_name):
        return
    # Match the authored gait cadence to actual horizontal movement speed.
    animation_player.speed_scale = clampf(playback_rate, 0.65, 1.5)
    if active_animation == animation_name and animation_player.is_playing():
        return
    active_animation = animation_name
    animation_player.play(animation_name, 0.20)

func _unhandled_input(event: InputEvent) -> void:
    if active_vehicle != null:
        return
    if event is InputEventMouseButton and event.pressed and not OS.has_feature("mobile"):
        Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
    elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
        _rotate_camera(event.relative, mouse_sensitivity)
    elif event is InputEventScreenDrag and event.position.x > get_viewport().get_visible_rect().size.x * 0.42:
        _rotate_camera(event.relative, touch_sensitivity)
    elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _rotate_camera(relative: Vector2, sensitivity: float) -> void:
    rotate_y(-relative.x * sensitivity)
    pivot.rotate_x(-relative.y * sensitivity)
    pivot.rotation.x = clampf(pivot.rotation.x, deg_to_rad(min_pitch_degrees), deg_to_rad(max_pitch_degrees))

func _physics_process(delta: float) -> void:
    if Input.is_action_just_pressed("save_game"):
        _save_game()
    if Input.is_action_just_pressed("load_game"):
        _load_game()
    if Input.is_action_just_pressed("interact"):
        var interior_manager := get_node_or_null("/root/SkyboundExplorer/BuildingInterior")
        if interior_manager == null or not interior_manager.try_interact(self):
            _try_enter_vehicle()

    if not is_on_floor():
        velocity.y -= gravity * delta
    elif Input.is_action_just_pressed("jump"):
        velocity.y = jump_velocity

    var input_2d := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
    var direction := (global_transform.basis * Vector3(input_2d.x, 0.0, input_2d.y)).normalized()
    var moving := input_2d.length() > 0.1
    var running := Input.is_action_pressed("sprint") and moving
    var target_speed := run_speed if running else walk_speed
    var target_velocity := direction * target_speed
    var rate := acceleration if direction.length_squared() > 0.001 else deceleration
    velocity.x = move_toward(velocity.x, target_velocity.x, rate * delta)
    velocity.z = move_toward(velocity.z, target_velocity.z, rate * delta)

    if character_visual != null and direction.length_squared() > 0.01:
        var target_yaw := atan2(direction.x, direction.z) + deg_to_rad(model_yaw_offset_degrees)
        character_visual.rotation.y = lerp_angle(character_visual.rotation.y, target_yaw, minf(1.0, 12.0 * delta))

    move_and_slide()
    var horizontal_speed := Vector2(velocity.x, velocity.z).length()
    var actually_moving := horizontal_speed > 0.22
    var actually_running := actually_moving and running
    _update_character_animation(actually_running, actually_moving, horizontal_speed)

func _try_enter_vehicle() -> void:
    var nearest: DriveableVehicle
    var nearest_distance := 5.0
    for node in get_tree().get_nodes_in_group("driveable_vehicles"):
        var vehicle := node as DriveableVehicle
        if vehicle == null or vehicle.driver != null:
            continue
        var distance := global_position.distance_to(vehicle.global_position)
        if distance < nearest_distance:
            nearest = vehicle
            nearest_distance = distance
    if nearest != null:
        nearest.enter_vehicle(self)

func _save_game() -> void:
    var manager := get_node_or_null("/root/SkyboundExplorer/SaveManager")
    var city := get_node_or_null("/root/SkyboundExplorer/City")
    if manager != null and city != null:
        manager.save_state(self, city)

func _load_game() -> void:
    var manager := get_node_or_null("/root/SkyboundExplorer/SaveManager")
    var city := get_node_or_null("/root/SkyboundExplorer/City")
    if manager != null and city != null:
        manager.load_state(self, city)

func _update_character_animation(running: bool, moving: bool, horizontal_speed: float) -> void:
    if not is_on_floor():
        _play_character_animation(jump_animation_name, 1.0)
    elif moving and running:
        var run_rate := horizontal_speed / maxf(run_speed, 0.1)
        _play_character_animation(run_animation_name, run_rate)
    elif moving:
        var walk_rate := horizontal_speed / maxf(walk_speed, 0.1)
        _play_character_animation(walk_animation_name, walk_rate)
    else:
        _play_character_animation(idle_animation_name, 1.0)
