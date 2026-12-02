extends Node3D
## Three separate, traversable interiors with saved exterior return positions.

const EXTERIOR_DOORS: Array[Vector3] = [
    Vector3(64.7, 0.0, -32.8),
    Vector3(-55.45, 0.0, 36.84),
    Vector3(-9.14, 0.0, -75.4),
    Vector3(122.0, 0.0, 116.0),
    Vector3(-122.0, 0.0, -128.0)
]
const INTERIOR_ORIGINS: Array[Vector3] = [
    Vector3(500.0, 0.0, 500.0),
    Vector3(500.0, 0.0, 540.0),
    Vector3(500.0, 0.0, 580.0),
    Vector3(500.0, 0.0, 620.0),
    Vector3(500.0, 0.0, 660.0)
]
const INTERACTION_DISTANCE := 4.2

var inside := false
var current_building_index := -1
var saved_position := Vector3.ZERO
var saved_rotation := Vector3.ZERO
var interior_root: Node3D

func _ready() -> void:
    for index in range(INTERIOR_ORIGINS.size()):
        _build_room(index)

func get_door_position(index: int) -> Vector3:
    return EXTERIOR_DOORS[index]

func get_exit_position(index: int) -> Vector3:
    return INTERIOR_ORIGINS[index] + Vector3(0.0, 1.05, -4.6)

func get_interior_origin(index: int) -> Vector3:
    return INTERIOR_ORIGINS[index]

func is_inside_building() -> bool:
    return inside

func try_interact(player: CharacterBody3D) -> bool:
    if not is_instance_valid(player):
        return false
    if inside:
        if player.global_position.distance_to(get_exit_position(current_building_index)) <= INTERACTION_DISTANCE:
            _leave(player)
            return true
        return false
    for index in range(EXTERIOR_DOORS.size()):
        if player.global_position.distance_to(EXTERIOR_DOORS[index]) <= INTERACTION_DISTANCE:
            _enter(player, index)
            return true
    return false

func _enter(player: CharacterBody3D, index: int) -> void:
    saved_position = player.global_position
    saved_rotation = player.global_rotation
    current_building_index = index
    inside = true
    player.velocity = Vector3.ZERO
    player.global_position = INTERIOR_ORIGINS[index] + Vector3(0.0, 1.05, -1.0)
    player.global_rotation = Vector3.ZERO

func _leave(player: CharacterBody3D) -> void:
    inside = false
    player.velocity = Vector3.ZERO
    player.global_position = saved_position + Vector3(0.0, 0.05, 0.0)
    player.global_rotation = saved_rotation
    current_building_index = -1

func _build_room(index: int) -> void:
    interior_root = Node3D.new()
    interior_root.name = ["CivicHouseInterior", "MarketHallInterior", "CommunityHouseInterior", "ClinicInterior", "AutoWorkshopInterior"][index]
    interior_root.position = INTERIOR_ORIGINS[index]
    add_child(interior_root)

    var plaster := StandardMaterial3D.new()
    plaster.albedo_color = [Color(0.72, 0.68, 0.58), Color(0.66, 0.63, 0.55), Color(0.70, 0.66, 0.59), Color(0.72, 0.78, 0.76), Color(0.48, 0.49, 0.47)][index]
    plaster.roughness = 0.94
    var plaster_noise := FastNoiseLite.new()
    plaster_noise.seed = 420 + index
    plaster_noise.frequency = 0.055
    plaster_noise.fractal_octaves = 3
    var plaster_texture := NoiseTexture2D.new()
    plaster_texture.width = 192
    plaster_texture.height = 192
    plaster_texture.seamless = true
    plaster_texture.noise = plaster_noise
    plaster.albedo_texture = plaster_texture
    plaster.uv1_scale = Vector3(2.0, 2.0, 2.0)
    var floor_mat := StandardMaterial3D.new()
    floor_mat.albedo_color = Color(0.31, 0.27, 0.22)
    floor_mat.roughness = 0.88
    floor_mat.albedo_texture = plaster_texture
    floor_mat.uv1_scale = Vector3(3.0, 3.0, 3.0)
    var wood := StandardMaterial3D.new()
    wood.albedo_color = Color(0.24, 0.14, 0.08)
    wood.roughness = 0.68
    wood.metallic = 0.02
    var metal := StandardMaterial3D.new()
    metal.albedo_color = Color(0.16, 0.19, 0.20)
    metal.metallic = 0.48
    metal.roughness = 0.42

    _box(Vector3(12.0, 0.3, 11.0), Vector3(0.0, 0.0, 0.0), floor_mat, true)
    _box(Vector3(12.0, 0.24, 11.0), Vector3(0.0, 5.58, 0.0), plaster, true)
    # Split front wall creates a physically open exit aperture.
    _box(Vector3(4.2, 5.5, 0.35), Vector3(-3.9, 2.75, -5.35), plaster, true)
    _box(Vector3(4.2, 5.5, 0.35), Vector3(3.9, 2.75, -5.35), plaster, true)
    _box(Vector3(3.6, 0.7, 0.35), Vector3(0.0, 5.15, -5.35), plaster, true)
    _box(Vector3(0.35, 5.5, 11.0), Vector3(-5.85, 2.75, 0.0), plaster, true)
    _box(Vector3(0.35, 5.5, 11.0), Vector3(5.85, 2.75, 0.0), plaster, true)
    _box(Vector3(12.0, 5.5, 0.35), Vector3(0.0, 2.75, 5.35), plaster, true)

    # Interior furnishings are deliberately kept clear of the doorway and player spawn.
    _box(Vector3(3.6, 1.05, 0.85), Vector3(0.0, 0.68, -1.9), wood)
    _box(Vector3(2.8, 0.38, 0.72), Vector3(-2.2, 0.42, 1.4), wood)
    _box(Vector3(2.8, 0.38, 0.72), Vector3(2.2, 0.42, 1.4), wood)
    _box(Vector3(1.1, 0.8, 0.8), Vector3(-4.3, 0.55, -3.4), wood)
    _box(Vector3(2.0, 1.2, 0.3), Vector3(0.0, 2.6, -5.05), metal)
    # Layered shelves, reception counter, wall panels and seating create a legible interior.
    _box(Vector3(0.38, 2.5, 2.6), Vector3(-5.35, 1.35, 1.5), wood)
    _box(Vector3(0.38, 2.5, 2.6), Vector3(5.35, 1.35, 1.5), wood)
    for shelf_y in [0.65, 1.35, 2.05]:
        _box(Vector3(0.55, 0.08, 2.35), Vector3(-5.0, shelf_y, 1.5), wood)
        _box(Vector3(0.55, 0.08, 2.35), Vector3(5.0, shelf_y, 1.5), wood)
    _box(Vector3(3.8, 1.05, 0.8), Vector3(0.0, 0.55, 3.25), wood)
    _box(Vector3(3.3, 0.12, 0.18), Vector3(0.0, 2.4, 5.12), metal)
    _box(Vector3(2.4, 1.45, 0.12), Vector3(-3.1, 2.9, 5.12), wood)
    _box(Vector3(2.4, 1.45, 0.12), Vector3(3.1, 2.9, 5.12), wood)
    # Distinct room identities: market shelves, community seating, clinic beds and workshop benches.
    if index == 1:
        for shelf_index in range(4):
            var shelf_z := -3.4 + float(shelf_index) * 1.65
            _box(Vector3(1.0, 1.8, 0.22), Vector3(-4.55, 1.0, shelf_z), wood)
            _box(Vector3(1.0, 1.8, 0.22), Vector3(4.55, 1.0, shelf_z), wood)
            for level in range(3):
                _box(Vector3(0.42, 0.28, 0.34), Vector3(-4.45, 0.55 + float(level) * 0.52, shelf_z), metal)
                _box(Vector3(0.42, 0.28, 0.34), Vector3(4.45, 0.55 + float(level) * 0.52, shelf_z), metal)
    elif index == 2:
        for table_x in [-2.8, 2.8]:
            _box(Vector3(2.2, 0.18, 1.4), Vector3(table_x, 0.92, 1.0), wood)
            for seat_z in [-0.15, 2.15]:
                _box(Vector3(1.5, 0.12, 0.42), Vector3(table_x, 0.48, seat_z), wood)
    elif index == 3:
        var clinical_white := StandardMaterial3D.new()
        clinical_white.albedo_color = Color(0.78, 0.83, 0.81)
        clinical_white.roughness = 0.9
        var clinical_teal := StandardMaterial3D.new()
        clinical_teal.albedo_color = Color(0.10, 0.38, 0.39)
        for bed_x in [-2.8, 2.8]:
            _box(Vector3(2.5, 0.22, 1.0), Vector3(bed_x, 0.72, 1.0), clinical_white)
            _box(Vector3(2.5, 0.12, 0.55), Vector3(bed_x, 0.88, 1.0), clinical_white)
            _box(Vector3(0.16, 1.35, 1.2), Vector3(bed_x - 1.35, 1.05, 1.0), clinical_teal)
        _box(Vector3(2.8, 0.95, 0.7), Vector3(0.0, 0.55, 3.5), clinical_white)
        var clinic_sign := Label3D.new()
        clinic_sign.text = "FIRST AID  •  CLINIC"
        clinic_sign.position = Vector3(0.0, 3.8, -5.0)
        clinic_sign.font_size = 34
        clinic_sign.modulate = Color(0.25, 0.92, 0.76)
        interior_root.add_child(clinic_sign)
    elif index == 4:
        var workshop_metal := StandardMaterial3D.new()
        workshop_metal.albedo_color = Color(0.22, 0.25, 0.27)
        workshop_metal.metallic = 0.48
        workshop_metal.roughness = 0.62
        _box(Vector3(4.4, 1.0, 1.0), Vector3(0.0, 0.55, 2.9), wood)
        _box(Vector3(4.8, 1.8, 0.55), Vector3(-4.7, 1.0, 0.6), workshop_metal)
        _box(Vector3(4.8, 1.8, 0.55), Vector3(4.7, 1.0, 0.6), workshop_metal)
        for machine_x in [-2.5, 2.5]:
            var machine := MeshInstance3D.new()
            var machine_mesh := CylinderMesh.new()
            machine_mesh.top_radius = 0.48
            machine_mesh.bottom_radius = 0.58
            machine_mesh.height = 1.25
            machine.mesh = machine_mesh
            machine.position = Vector3(machine_x, 0.78, -2.6)
            machine.material_override = workshop_metal
            interior_root.add_child(machine)
        var workshop_sign := Label3D.new()
        workshop_sign.text = "AUTO SERVICE  •  WORKSHOP"
        workshop_sign.position = Vector3(0.0, 3.8, -5.0)
        workshop_sign.font_size = 30
        workshop_sign.modulate = Color(1.0, 0.72, 0.30)
        interior_root.add_child(workshop_sign)

    # Side-wall window-like glazed panels and metal frames.
    var glass := StandardMaterial3D.new()
    glass.albedo_color = Color(0.12, 0.24, 0.30)
    glass.metallic = 0.62
    glass.roughness = 0.12
    glass.emission_enabled = true
    glass.emission = Color(0.08, 0.14, 0.18)
    glass.emission_energy_multiplier = 0.22
    for side in [-1.0, 1.0]:
        _box(Vector3(0.08, 1.45, 2.0), Vector3(side * 5.58, 3.25, -2.0), glass)
        _box(Vector3(0.16, 0.10, 2.15), Vector3(side * 5.55, 4.02, -2.0), metal)
        _box(Vector3(0.16, 0.10, 2.15), Vector3(side * 5.55, 2.48, -2.0), metal)

    var ceiling_light := OmniLight3D.new()
    ceiling_light.position = Vector3(0.0, 4.7, 0.0)
    ceiling_light.light_color = Color(1.0, 0.82, 0.61)
    ceiling_light.light_energy = 1.15
    ceiling_light.omni_range = 12.0
    ceiling_light.shadow_enabled = false
    interior_root.add_child(ceiling_light)
    var wall_light := OmniLight3D.new()
    wall_light.position = Vector3(-4.9, 3.8, -0.2)
    wall_light.light_color = Color(1.0, 0.73, 0.48)
    wall_light.light_energy = 0.55
    wall_light.omni_range = 7.0
    wall_light.shadow_enabled = false
    interior_root.add_child(wall_light)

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
