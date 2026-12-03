extends CharacterBody3D
class_name DriveableVehicle
## Mobile-tuned vehicle dynamics: longitudinal acceleration, lateral tyre grip,
## speed-sensitive steering, suspension response and collision-aware velocity.

@export var acceleration: float = 13.5
@export var reverse_acceleration: float = 7.0
@export var max_forward_speed: float = 25.0
@export var max_reverse_speed: float = 8.0
@export var steering_rate: float = 1.35
@export var drag: float = 2.2
@export var brake_acceleration: float = 24.0
@export_range(1.0, 18.0, 0.5) var lateral_grip: float = 8.5
@export_range(0.1, 2.0, 0.05) var steering_grip: float = 0.85
@export_range(0.1, 1.0, 0.05) var handbrake_grip: float = 0.28
@export_range(0.0, 0.5, 0.01) var suspension_travel: float = 0.18
@export_range(1.0, 30.0, 0.5) var suspension_stiffness: float = 12.0
@export_flags_3d_physics var ground_collision_mask: int = 1

var driver: CharacterBody3D
var speed: float = 0.0
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var vehicle_camera: Camera3D
var ignore_interact_until_release: bool = false
var vehicle_wheels: Array[MeshInstance3D] = []
var front_wheels: Array[MeshInstance3D] = []
var wheel_rest_positions: Dictionary = {}
var steering_input: float = 0.0
var body_roll: float = 0.0
var vehicle_visual_root: Node3D
var imported_wheels: Array[MeshInstance3D] = []
var imported_vehicle_mesh_count: int = 0

# Surface grip is sampled at a low fixed rate to avoid adding a raycast to
# every physics frame. Ground bodies can override the default via metadata.
@export_range(0.05, 1.5, 0.05) var minimum_surface_grip: float = 0.45
@export_range(0.05, 1.5, 0.05) var maximum_surface_grip: float = 1.15
@export_range(0.05, 1.0, 0.05) var surface_sample_interval: float = 0.20
var surface_sample_timer: float = 0.0
var surface_grip_multiplier: float = 1.0

func _ready() -> void:
    _build_vehicle()
    add_to_group("driveable_vehicles")

func _build_vehicle() -> void:
    # Production player vehicles must be authored GLB assets. No primitive
    # body, cabin, wheels or trim are generated when the source asset is absent.
    _try_add_imported_player_vehicle()
    if vehicle_visual_root == null:
        push_error("Required player vehicle GLB is missing or invalid; vehicle controls disabled.")
        set_physics_process(false)
        return

    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = Vector3(2.05, 1.35, 4.05)
    collision.shape = shape
    collision.position.y = 0.78
    add_child(collision)

    vehicle_camera = Camera3D.new()
    vehicle_camera.position = Vector3(0, 3.2, 7.6)
    vehicle_camera.rotation_degrees = Vector3(-14, 180, 0)
    vehicle_camera.fov = 78.0
    add_child(vehicle_camera)

func _try_add_imported_player_vehicle() -> void:
    const model_path := "res://assets/vehicles/suv.glb"
    if not ResourceLoader.exists(model_path):
        push_error("Required player vehicle GLB is missing: " + model_path)
        return
    var packed := load(model_path) as PackedScene
    if packed == null:
        push_error("Required player vehicle GLB could not be imported: " + model_path)
        return
    var visual := packed.instantiate() as Node3D
    if visual == null:
        push_error("Required player vehicle GLB root is not Node3D: " + model_path)
        return
    visual.name = "PlayerVehicleGLB"
    add_child(visual)
    var bounds := _get_vehicle_visual_bounds(visual)
    if bounds.size.x <= 0.01 or bounds.size.y <= 0.01 or bounds.size.z <= 0.01:
        visual.queue_free()
        push_error("Required player vehicle GLB has invalid mesh bounds: " + model_path)
        return
    var fit := minf(2.08 / bounds.size.x, minf(1.92 / bounds.size.y, 4.18 / bounds.size.z))
    visual.scale = Vector3.ONE * fit
    visual.position = Vector3(
        -bounds.get_center().x * fit,
        0.02 - bounds.position.y * fit,
        -bounds.get_center().z * fit
    )
    for node in visual.find_children("*", "MeshInstance3D", true, false):
        var mesh_node := node as MeshInstance3D
        if mesh_node == null or mesh_node.mesh == null:
            continue
        imported_vehicle_mesh_count += 1
        mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
        mesh_node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
        var lower_name := (mesh_node.name + " " + str(mesh_node.mesh.resource_name)).to_lower()
        for surface_index in range(mesh_node.mesh.get_surface_count()):
            var source_material := mesh_node.get_active_material(surface_index) as StandardMaterial3D
            if source_material == null:
                continue
            var refined := source_material.duplicate(true) as StandardMaterial3D
            if refined == null:
                continue
            if lower_name.contains("wheel") or lower_name.contains("tire") or lower_name.contains("tyre") or lower_name.contains("rubber"):
                refined.roughness = 0.92
                refined.metallic = 0.0
            elif lower_name.contains("glass") or lower_name.contains("window"):
                refined.roughness = 0.12
                refined.metallic = 0.08
                refined.metallic_specular = 0.72
            elif lower_name.contains("chrome") or lower_name.contains("trim") or lower_name.contains("metal"):
                refined.roughness = 0.24
                refined.metallic = 0.82
            else:
                refined.roughness = minf(refined.roughness, 0.32)
                refined.metallic = maxf(refined.metallic, 0.38)
                refined.clearcoat_enabled = true
                refined.clearcoat = 0.42
                refined.clearcoat_roughness = 0.18
            mesh_node.set_surface_override_material(surface_index, refined)
        if lower_name.contains("wheel") or lower_name.contains("tire") or lower_name.contains("tyre"):
            imported_wheels.append(mesh_node)
    if imported_vehicle_mesh_count < 1:
        visual.queue_free()
        imported_wheels.clear()
        push_error("Player vehicle GLB contains no renderable mesh instances: " + model_path)
        return
    # Some authored GLBs combine the four tyres into one mesh. Keep the
    # imported model intact; animate wheels only when four independent meshes
    # are actually present, never synthesize replacement wheel geometry.
    if imported_wheels.size() < 4:
        imported_wheels.clear()
    vehicle_visual_root = visual


func _get_vehicle_visual_bounds(root: Node3D) -> AABB:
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
        var local_bounds: AABB = mesh_node.mesh.get_aabb() * relative_transform
        result = local_bounds if not found else result.merge(local_bounds)
        found = true
    return result


func enter_vehicle(player: CharacterBody3D) -> void:
    if driver != null or not is_instance_valid(player):
        return
    driver = player
    ignore_interact_until_release = true
    player.set("active_vehicle", self)
    player.visible = false
    player.set_physics_process(false)
    var player_camera := player.get_node_or_null("CameraPivot/SpringArm3D/Camera3D") as Camera3D
    if player_camera != null:
        player_camera.current = false
    vehicle_camera.current = true

func exit_vehicle(player: CharacterBody3D) -> void:
    if driver != player:
        return
    var exit_position := global_position + global_transform.basis.x * 2.4 + Vector3.UP * 0.25
    var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.7, exit_position + Vector3.UP * 0.7, ground_collision_mask)
    query.exclude = [get_rid(), player.get_rid()]
    if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
        exit_position = global_position - global_transform.basis.x * 2.4 + Vector3.UP * 0.25
    player.global_position = exit_position
    player.global_rotation.y = global_rotation.y
    player.visible = true
    player.set("active_vehicle", null)
    player.velocity = Vector3.ZERO
    player.set_physics_process(true)
    var player_camera := player.get_node_or_null("CameraPivot/SpringArm3D/Camera3D") as Camera3D
    if player_camera != null:
        player_camera.current = true
    vehicle_camera.current = false
    driver = null

func _physics_process(delta: float) -> void:
    if not is_on_floor():
        velocity.y -= gravity * delta
    else:
        velocity.y = 0.0

    if driver == null:
        var idle_forward := -global_transform.basis.z
        var idle_speed := velocity.dot(idle_forward)
        idle_speed = move_toward(idle_speed, 0.0, drag * delta)
        velocity.x = idle_forward.x * idle_speed
        velocity.z = idle_forward.z * idle_speed
        move_and_slide()
        _update_suspension(delta)
        return

    if ignore_interact_until_release:
        if not Input.is_action_pressed("interact"):
            ignore_interact_until_release = false
    elif Input.is_action_just_pressed("interact"):
        exit_vehicle(driver)
        return

    var throttle := Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
    var steering := Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
    steering_input = steering
    var forward := -global_transform.basis.z
    var right := global_transform.basis.x
    var planar_velocity := Vector3(velocity.x, 0.0, velocity.z)
    var longitudinal_speed := planar_velocity.dot(forward)
    var lateral_speed := planar_velocity.dot(right)

    if throttle > 0.0:
        var target_speed := max_forward_speed * throttle
        var rate := acceleration if longitudinal_speed >= -0.2 else brake_acceleration
        longitudinal_speed = move_toward(longitudinal_speed, target_speed, rate * delta)
    elif throttle < 0.0:
        var target_speed := max_reverse_speed * throttle
        var rate := reverse_acceleration if longitudinal_speed <= 0.2 else brake_acceleration
        longitudinal_speed = move_toward(longitudinal_speed, target_speed, rate * -throttle * delta)
    else:
        longitudinal_speed = move_toward(longitudinal_speed, 0.0, drag * delta)

    _update_surface_grip(delta)
    var handbrake := Input.is_action_pressed("move_back") and longitudinal_speed > 2.0
    var grip := lateral_grip * surface_grip_multiplier * (handbrake_grip if handbrake else 1.0)
    lateral_speed = move_toward(lateral_speed, 0.0, grip * delta)
    var speed_ratio := clampf(absf(longitudinal_speed) / 7.0, 0.0, 1.0)
    var traction_factor := clampf(1.0 - absf(lateral_speed) / 18.0, 0.35, 1.0)
    var yaw_rate := steering * steering_rate * speed_ratio * steering_grip * traction_factor
    if longitudinal_speed < -0.1:
        yaw_rate = -yaw_rate
    rotation.y -= yaw_rate * delta

    speed = longitudinal_speed
    forward = -global_transform.basis.z
    right = global_transform.basis.x
    velocity.x = forward.x * longitudinal_speed + right.x * lateral_speed
    velocity.z = forward.z * longitudinal_speed + right.z * lateral_speed

    for wheel in vehicle_wheels:
        if is_instance_valid(wheel):
            wheel.rotate_object_local(Vector3.RIGHT, longitudinal_speed * delta / 0.39)
    for wheel in front_wheels:
        if is_instance_valid(wheel):
            wheel.rotation.y = -steering_input * 0.32
    for wheel in imported_wheels:
        if is_instance_valid(wheel):
            wheel.rotate_object_local(Vector3.RIGHT, longitudinal_speed * delta / 0.39)

    body_roll = lerpf(body_roll, -steering * speed_ratio * 0.045, minf(1.0, delta * 5.0))
    if is_instance_valid(vehicle_visual_root):
        vehicle_visual_root.rotation.z = body_roll
    move_and_slide()
    if get_slide_collision_count() > 0:
        var collision := get_last_slide_collision()
        var collision_normal := collision.get_normal()
        var impact_speed := Vector3(velocity.x, 0.0, velocity.z).length()
        if impact_speed > 3.0:
            var normal_component := Vector3(velocity.x, 0.0, velocity.z).dot(collision_normal)
            if normal_component < 0.0:
                velocity -= collision_normal * normal_component * 1.25
                speed *= 0.72
    _update_suspension(delta)

func _update_surface_grip(delta: float) -> void:
    surface_sample_timer -= delta
    if surface_sample_timer > 0.0:
        return
    surface_sample_timer = maxf(0.05, surface_sample_interval)

    if not is_inside_tree() or get_world_3d() == null:
        surface_grip_multiplier = 1.0
        return

    var ray_start := global_position + Vector3.UP * 0.35
    var ray_end := global_position - Vector3.UP * 0.85
    var query := PhysicsRayQueryParameters3D.create(ray_start, ray_end, ground_collision_mask)
    query.exclude = [get_rid()]
    query.collide_with_areas = false
    var hit := get_world_3d().direct_space_state.intersect_ray(query)
    if hit.is_empty():
        surface_grip_multiplier = 1.0
        return

    var collider := hit.get("collider") as Object
    var grip_value := 1.0
    if collider != null and collider.has_meta("surface_grip"):
        grip_value = float(collider.get_meta("surface_grip"))
    elif collider is PhysicsBody3D:
        var physics_material: PhysicsMaterial = (collider as PhysicsBody3D).physics_material_override
        if physics_material != null:
            grip_value = physics_material.friction

    surface_grip_multiplier = clampf(grip_value, minimum_surface_grip, maximum_surface_grip)


func _update_suspension(delta: float) -> void:
    if not is_inside_tree():
        return
    var space := get_world_3d().direct_space_state
    for wheel in vehicle_wheels:
        if not is_instance_valid(wheel):
            continue
        var rest_y := float(wheel_rest_positions.get(wheel.get_instance_id(), 0.4))
        var mount := to_global(Vector3(wheel.position.x, 0.48, wheel.position.z))
        var query := PhysicsRayQueryParameters3D.create(mount, mount - Vector3.UP * 0.72, ground_collision_mask)
        query.exclude = [get_rid()]
        var hit := space.intersect_ray(query)
        var target_y := rest_y
        if not hit.is_empty():
            var hit_position: Vector3 = hit.get("position", mount - Vector3.UP * 0.48)
            var distance := mount.distance_to(hit_position)
            var compression := clampf((0.50 - distance) * suspension_stiffness * 0.025, -suspension_travel, suspension_travel)
            target_y += compression
        wheel.position.y = move_toward(wheel.position.y, target_y, maxf(0.01, suspension_stiffness * delta * 0.025))
