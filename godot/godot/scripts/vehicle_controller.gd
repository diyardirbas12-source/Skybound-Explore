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
var vehicle_wheels: Array[MeshInstance3D] = []
var front_wheels: Array[MeshInstance3D] = []
var steering_input: float = 0.0
@export var brake_acceleration: float = 30.0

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
            wheel.name = "VehicleWheel_%s_%s" % [str(x), str(z)]
            add_child(wheel)
            vehicle_wheels.append(wheel)
            if z < 0.0:
                front_wheels.append(wheel)

            var hub := MeshInstance3D.new()
            var hub_mesh := CylinderMesh.new()
            hub_mesh.top_radius = 0.19
            hub_mesh.bottom_radius = 0.19
            hub_mesh.height = 0.255
            hub.mesh = hub_mesh
            hub.rotation.z = PI * 0.5
            hub.position = Vector3(x * 1.006, 0.4, z)
            var hub_material := StandardMaterial3D.new()
            hub_material.albedo_color = Color(0.42, 0.46, 0.49)
            hub_material.metallic = 0.82
            hub_material.roughness = 0.24
            hub.material_override = hub_material
            add_child(hub)

    _build_exterior_details(paint, glass)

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

func _build_exterior_details(paint: StandardMaterial3D, glass: StandardMaterial3D) -> void:
    var dark_trim := StandardMaterial3D.new()
    dark_trim.albedo_color = Color(0.045, 0.052, 0.06)
    dark_trim.roughness = 0.72
    var chrome := StandardMaterial3D.new()
    chrome.albedo_color = Color(0.48, 0.52, 0.55)
    chrome.metallic = 0.88
    chrome.roughness = 0.22
    var headlamp := StandardMaterial3D.new()
    headlamp.albedo_color = Color(1.0, 0.91, 0.72)
    headlamp.emission_enabled = true
    headlamp.emission = Color(1.0, 0.76, 0.42)
    headlamp.emission_energy_multiplier = 1.4
    var tail_lamp := StandardMaterial3D.new()
    tail_lamp.albedo_color = Color(0.72, 0.025, 0.018)
    tail_lamp.emission_enabled = true
    tail_lamp.emission = Color(0.65, 0.018, 0.012)
    tail_lamp.emission_energy_multiplier = 0.8

    _add_detail_box("FrontLowerBumper", Vector3(1.92, 0.16, 0.16), Vector3(0, 0.48, -2.04), dark_trim)
    _add_detail_box("RearLowerBumper", Vector3(1.92, 0.16, 0.16), Vector3(0, 0.48, 2.04), dark_trim)
    _add_detail_box("FrontGrille", Vector3(0.72, 0.22, 0.045), Vector3(0, 0.72, -2.045), chrome)
    for x in [-0.69, 0.69]:
        _add_detail_box("Headlamp", Vector3(0.42, 0.19, 0.055), Vector3(x, 0.94, -2.035), headlamp)
        _add_detail_box("RearLamp", Vector3(0.38, 0.20, 0.055), Vector3(x, 0.91, 2.035), tail_lamp)
        _add_detail_box("SideMirror", Vector3(0.20, 0.13, 0.24), Vector3(x * 1.38, 1.43, -0.78), dark_trim)
        _add_detail_box("DoorHandle", Vector3(0.22, 0.045, 0.035), Vector3(x * 0.99, 1.05, 0.15), chrome)
    _add_detail_box("FrontPlate", Vector3(0.48, 0.12, 0.025), Vector3(0, 0.53, -2.13), chrome)
    _add_detail_box("RearPlate", Vector3(0.48, 0.12, 0.025), Vector3(0, 0.53, 2.13), chrome)
    _add_detail_box("RoofPanel", Vector3(1.36, 0.055, 1.35), Vector3(0, 1.86, -0.18), paint)


func _add_detail_box(node_name: String, dimensions: Vector3, local_position: Vector3, material: Material) -> MeshInstance3D:
    var detail := MeshInstance3D.new()
    detail.name = node_name
    var mesh := BoxMesh.new()
    mesh.size = dimensions
    detail.mesh = mesh
    detail.position = local_position
    detail.material_override = material
    add_child(detail)
    return detail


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
    steering_input = steering
    if throttle > 0.0:
        var forward_accel := acceleration if speed >= 0.0 else brake_acceleration
        speed = move_toward(speed, max_forward_speed, forward_accel * throttle * delta)
    elif throttle < 0.0:
        var reverse_accel := reverse_acceleration if speed <= 0.0 else brake_acceleration
        speed = move_toward(speed, -max_reverse_speed, reverse_accel * -throttle * delta)
    else:
        speed = move_toward(speed, 0.0, drag * delta)

    # Steering authority grows progressively with road speed; counter-steering
    # naturally reverses when backing up instead of rotating like a tank.
    var steer_factor := clampf(absf(speed) / 8.0, 0.0, 1.0)
    if absf(speed) > 0.15:
        rotation.y -= steering * steering_rate * steer_factor * signf(speed) * delta

    for wheel in vehicle_wheels:
        if is_instance_valid(wheel):
            wheel.rotate_object_local(Vector3.RIGHT, speed * delta / 0.39)
    for wheel in front_wheels:
        if is_instance_valid(wheel):
            wheel.rotation.y = -steering_input * 0.32

    velocity.x = -global_transform.basis.z.x * speed
    velocity.z = -global_transform.basis.z.z * speed
    move_and_slide()
