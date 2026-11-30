extends CharacterBody3D
class_name DriveableVehicle
## Lightweight arcade vehicle. Uses CharacterBody3D for predictable mobile physics.

@export var acceleration: float = 16.0
@export var reverse_acceleration: float = 9.0
@export var max_forward_speed: float = 25.0
@export var max_reverse_speed: float = 9.0
@export var steering_rate: float = 1.65
@export var drag: float = 5.0

var driver: CharacterBody3D
var speed: float = 0.0
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var vehicle_camera: Camera3D
var ignore_interact_until_release: bool = false

func _ready() -> void:
    _build_vehicle()
    add_to_group("driveable_vehicles")

func _build_vehicle() -> void:
    var body_mesh := MeshInstance3D.new()
    var body := BoxMesh.new()
    body.size = Vector3(2.0, 0.72, 4.0)
    body_mesh.mesh = body
    body_mesh.position.y = 0.82
    var paint := StandardMaterial3D.new()
    paint.albedo_color = Color(0.16, 0.25, 0.34)
    paint.metallic = 0.62
    paint.roughness = 0.3
    body_mesh.material_override = paint
    add_child(body_mesh)

    var cabin_mesh := MeshInstance3D.new()
    var cabin := BoxMesh.new()
    cabin.size = Vector3(1.58, 0.72, 1.85)
    cabin_mesh.mesh = cabin
    cabin_mesh.position = Vector3(0, 1.48, -0.18)
    var glass := StandardMaterial3D.new()
    glass.albedo_color = Color(0.10, 0.19, 0.23, 0.78)
    glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    glass.metallic = 0.25
    cabin_mesh.material_override = glass
    add_child(cabin_mesh)

    var wheel_material := StandardMaterial3D.new()
    wheel_material.albedo_color = Color(0.025, 0.028, 0.032)
    for x in [-1.04, 1.04]:
        for z in [-1.28, 1.28]:
            var wheel := MeshInstance3D.new()
            var wheel_mesh := CylinderMesh.new()
            wheel_mesh.top_radius = 0.39
            wheel_mesh.bottom_radius = 0.39
            wheel_mesh.height = 0.24
            wheel.mesh = wheel_mesh
            wheel.rotation.z = PI * 0.5
            wheel.position = Vector3(x, 0.4, z)
            wheel.material_override = wheel_material
            add_child(wheel)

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
    player.global_position = global_position + global_transform.basis.x * 2.4 + Vector3.UP * 0.25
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
    speed = 0.0

func _physics_process(delta: float) -> void:
    if not is_on_floor():
        velocity.y -= gravity * delta
    else:
        velocity.y = 0.0

    if driver == null:
        speed = move_toward(speed, 0.0, drag * delta)
        velocity.x = -global_transform.basis.z.x * speed
        velocity.z = -global_transform.basis.z.z * speed
        move_and_slide()
        return

    if ignore_interact_until_release:
        if not Input.is_action_pressed("interact"):
            ignore_interact_until_release = false
    elif Input.is_action_just_pressed("interact"):
        exit_vehicle(driver)
        return

    var throttle := Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
    var steering := Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
    if throttle > 0.0:
        speed = move_toward(speed, max_forward_speed, acceleration * throttle * delta)
    elif throttle < 0.0:
        speed = move_toward(speed, -max_reverse_speed, reverse_acceleration * -throttle * delta)
    else:
        speed = move_toward(speed, 0.0, drag * delta)

    var steer_factor := clampf(absf(speed) / 5.0, 0.0, 1.0)
    if absf(speed) > 0.15:
        rotation.y -= steering * steering_rate * steer_factor * signf(speed) * delta

    velocity.x = -global_transform.basis.z.x * speed
    velocity.z = -global_transform.basis.z.z * speed
    move_and_slide()
