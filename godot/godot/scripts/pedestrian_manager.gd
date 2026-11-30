extends Node3D
## Lightweight pedestrian crowd with proximity reactions and simple separation.
## Visuals remain placeholders until licensed rigged GLBs are integrated.

@export_range(4, 24, 1) var pedestrian_count: int = 12
@export var walk_speed_min: float = 1.0
@export var walk_speed_max: float = 1.7
@export var sidewalk_radii: Array[float] = [35.0, 81.0, 138.0, 198.0]
@export var random_seed: int = 19027
@export var player_notice_distance: float = 5.5
@export var vehicle_notice_distance: float = 10.0
@export var flee_speed_multiplier: float = 1.65
@export var personal_space_radius: float = 1.35
@export var separation_strength: float = 2.2

var rng := RandomNumberGenerator.new()
var pedestrians: Array[Node3D] = []
var destinations: Array[Vector3] = []
var speeds: Array[float] = []
var player: Node3D

func _ready() -> void:
    rng.seed = random_seed
    player = get_parent().get_node_or_null("Player") as Node3D
    for index in range(pedestrian_count):
        _spawn_pedestrian(index)

func _process(delta: float) -> void:
    var vehicles := get_tree().get_nodes_in_group("driveable_vehicles")
    for index in range(pedestrians.size()):
        var person := pedestrians[index]
        if not is_instance_valid(person):
            continue

        var position_now := person.global_position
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
            var escape_radius := Vector2(escape_target.x, escape_target.z).length()
            if escape_radius > 205.0:
                escape_target = escape_target.normalized() * 205.0
            destinations[index] = Vector3(escape_target.x, 0.0, escape_target.z)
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
            var pace := speeds[index] * (flee_speed_multiplier if fleeing else 1.0)
            person.global_position += desired_direction * pace * delta
            var target_yaw := atan2(desired_direction.x, desired_direction.z)
            person.rotation.y = lerp_angle(person.rotation.y, target_yaw, minf(1.0, delta * 5.0))

func _spawn_pedestrian(index: int) -> void:
    var person := Node3D.new()
    person.name = "Pedestrian_%02d" % index
    var radius: float = sidewalk_radii[rng.randi_range(0, sidewalk_radii.size() - 1)]
    var angle := rng.randf_range(0.0, TAU)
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
    torso_mesh.radius = 0.27
    torso_mesh.height = 1.15
    torso.mesh = torso_mesh
    torso.position.y = 0.88
    torso.material_override = outfit
    person.add_child(torso)

    var skin := StandardMaterial3D.new()
    skin.albedo_color = Color(0.68, 0.49, 0.36)
    var head := MeshInstance3D.new()
    var head_mesh := SphereMesh.new()
    head_mesh.radius = 0.19
    head_mesh.height = 0.38
    head.mesh = head_mesh
    head.position.y = 1.58
    head.material_override = skin
    person.add_child(head)

    add_child(person)
    pedestrians.append(person)
    speeds.append(rng.randf_range(walk_speed_min, walk_speed_max))
    destinations.append(Vector3.ZERO)
    _choose_next_destination(index)

func _choose_next_destination(index: int) -> void:
    var person := pedestrians[index]
    var current_radius := Vector2(person.position.x, person.position.z).length()
    var angle := atan2(person.position.z, person.position.x)
    var direction := -1.0 if rng.randf() < 0.5 else 1.0
    var next_angle := angle + direction * rng.randf_range(0.16, 0.38)
    var radius := clampf(current_radius + rng.randf_range(-1.5, 1.5), 30.0, 202.0)
    destinations[index] = Vector3(cos(next_angle) * radius, 0.0, sin(next_angle) * radius)
