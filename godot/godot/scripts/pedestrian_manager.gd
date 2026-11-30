extends Node3D
## Lightweight pedestrian crowd for the procedural city.
## Stylized placeholder people follow sidewalk loops; replace visuals with licensed rigged GLBs later.

@export_range(4, 24, 1) var pedestrian_count: int = 12
@export var walk_speed_min: float = 1.0
@export var walk_speed_max: float = 1.7
@export var sidewalk_radii: Array[float] = [35.0, 81.0, 138.0, 198.0]
@export var random_seed: int = 19027

var rng := RandomNumberGenerator.new()
var pedestrians: Array[Node3D] = []
var destinations: Array[Vector3] = []
var speeds: Array[float] = []

func _ready() -> void:
    rng.seed = random_seed
    for index in range(pedestrian_count):
        _spawn_pedestrian(index)

func _process(delta: float) -> void:
    for index in range(pedestrians.size()):
        var person := pedestrians[index]
        if not is_instance_valid(person):
            continue
        var target := destinations[index]
        var offset := target - person.position
        if offset.length() < 1.4:
            _choose_next_destination(index)
            offset = destinations[index] - person.position
        if offset.length_squared() > 0.01:
            var direction := offset.normalized()
            person.position += direction * speeds[index] * delta
            var target_yaw := atan2(direction.x, direction.z)
            person.rotation.y = lerp_angle(person.rotation.y, target_yaw, minf(1.0, delta * 4.0))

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
