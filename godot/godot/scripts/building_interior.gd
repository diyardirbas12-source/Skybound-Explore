extends Node3D
## Single enterable interior prototype. Player position is restored on exit.

const EXTERIOR_DOOR := Vector3(30.0, 0.0, -42.0)
const ENTRY_POINT := Vector3(500.0, 1.05, 499.0)
const EXIT_POINT := Vector3(500.0, 1.05, 495.4)
const INTERACTION_DISTANCE := 4.2

var inside := false
var saved_position := Vector3.ZERO
var saved_rotation := Vector3.ZERO
var interior_root: Node3D

func _ready() -> void:
    _build_room()

func try_interact(player: CharacterBody3D) -> bool:
    if not is_instance_valid(player):
        return false
    if inside:
        if player.global_position.distance_to(EXIT_POINT) <= INTERACTION_DISTANCE:
            _leave(player)
            return true
        return false
    if player.global_position.distance_to(EXTERIOR_DOOR) <= INTERACTION_DISTANCE:
        _enter(player)
        return true
    return false

func _enter(player: CharacterBody3D) -> void:
    saved_position = player.global_position
    saved_rotation = player.global_rotation
    inside = true
    player.velocity = Vector3.ZERO
    player.global_position = ENTRY_POINT
    player.global_rotation = Vector3.ZERO

func _leave(player: CharacterBody3D) -> void:
    inside = false
    player.velocity = Vector3.ZERO
    player.global_position = saved_position + Vector3(0.0, 0.05, 0.0)
    player.global_rotation = saved_rotation

func _build_room() -> void:
    interior_root = Node3D.new()
    interior_root.name = "CivicHouseInterior"
    interior_root.position = Vector3(500.0, 0.0, 500.0)
    add_child(interior_root)

    var plaster := StandardMaterial3D.new()
    plaster.albedo_color = Color(0.72, 0.68, 0.58)
    plaster.roughness = 0.92
    var floor_mat := StandardMaterial3D.new()
    floor_mat.albedo_color = Color(0.31, 0.27, 0.22)
    floor_mat.roughness = 0.84
    var wood := StandardMaterial3D.new()
    wood.albedo_color = Color(0.24, 0.14, 0.08)
    wood.roughness = 0.72
    var metal := StandardMaterial3D.new()
    metal.albedo_color = Color(0.16, 0.19, 0.20)
    metal.metallic = 0.48
    metal.roughness = 0.42

    _box(Vector3(12.0, 0.3, 11.0), Vector3(0.0, 0.0, 0.0), floor_mat, true)
    # Front wall is split around the doorway so the exit is physically traversable.
    _box(Vector3(4.2, 5.5, 0.35), Vector3(-3.9, 2.75, -5.35), plaster, true)
    _box(Vector3(4.2, 5.5, 0.35), Vector3(3.9, 2.75, -5.35), plaster, true)
    _box(Vector3(3.6, 0.7, 0.35), Vector3(0.0, 5.15, -5.35), plaster, true)
    _box(Vector3(0.35, 5.5, 11.0), Vector3(-5.85, 2.75, 0.0), plaster, true)
    _box(Vector3(0.35, 5.5, 11.0), Vector3(5.85, 2.75, 0.0), plaster, true)
    _box(Vector3(12.0, 5.5, 0.35), Vector3(0.0, 2.75, 5.35), plaster, true)

    _box(Vector3(3.6, 1.05, 0.85), Vector3(0.0, 0.68, -2.0), wood)
    _box(Vector3(2.8, 0.38, 0.72), Vector3(-2.2, 0.42, 1.4), wood)
    _box(Vector3(2.8, 0.38, 0.72), Vector3(2.2, 0.42, 1.4), wood)
    _box(Vector3(1.1, 0.8, 0.8), Vector3(-4.3, 0.55, -3.8), wood)
    _box(Vector3(2.0, 1.2, 0.3), Vector3(0.0, 2.6, -5.05), metal)

    var ceiling_light := OmniLight3D.new()
    ceiling_light.position = Vector3(0.0, 4.7, 0.0)
    ceiling_light.light_color = Color(1.0, 0.82, 0.61)
    ceiling_light.light_energy = 1.15
    ceiling_light.omni_range = 12.0
    interior_root.add_child(ceiling_light)

    var exit_sign := Label3D.new()
    exit_sign.text = "EXIT  •  PRESS E"
    exit_sign.position = Vector3(0.0, 2.65, -4.85)
    exit_sign.font_size = 40
    exit_sign.pixel_size = 0.012
    exit_sign.modulate = Color(0.45, 1.0, 0.62)
    interior_root.add_child(exit_sign)

func _box(dimensions: Vector3, local_position: Vector3, material: Material, collision := false) -> void:
    var body := StaticBody3D.new()
    body.position = local_position
    var mesh_instance := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = dimensions
    mesh_instance.mesh = mesh
    mesh_instance.material_override = material
    body.add_child(mesh_instance)
    if collision:
        var shape_node := CollisionShape3D.new()
        var shape := BoxShape3D.new()
        shape.size = dimensions
        shape_node.shape = shape
        body.add_child(shape_node)
    interior_root.add_child(body)
