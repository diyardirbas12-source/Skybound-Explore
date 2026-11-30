extends Node3D
## Deterministic city generator with grounded GLB architecture, layered streets and mobile-friendly scenery.

@export var city_radius: float = 230.0
@export var ring_radii: Array[float] = [42.0, 88.0, 145.0, 205.0]
@export_range(4, 16, 1) var radial_roads: int = 8
@export var seed_value: int = 73421
@export_range(120.0, 3600.0, 30.0) var full_day_seconds: float = 900.0
@export_range(0.0, 1.0, 0.01) var starting_day_phase: float = 0.32

var day_phase: float = 0.0
var sun_light: DirectionalLight3D
var world_environment: WorldEnvironment

var rng := RandomNumberGenerator.new()
var ground_mat := StandardMaterial3D.new()
var road_mat := StandardMaterial3D.new()
var sidewalk_mat := StandardMaterial3D.new()
var park_mat := StandardMaterial3D.new()
var window_mat := StandardMaterial3D.new()
var trim_mat := StandardMaterial3D.new()
var tree_mat := StandardMaterial3D.new()
var foliage_light_mat := StandardMaterial3D.new()
var road_line_mat := StandardMaterial3D.new()

func _ready() -> void:
    rng.seed = seed_value
    day_phase = starting_day_phase
    _setup_materials()
    _build_ground()
    _build_ring_roads()
    _build_radial_roads()
    _build_district_blocks()
    _build_enterable_building()
    _build_central_plaza()
    _build_lighting()

func _process(delta: float) -> void:
    day_phase = fposmod(day_phase + delta / full_day_seconds, 1.0)
    _update_day_night()

func _setup_materials() -> void:
    ground_mat.albedo_color = Color(0.16, 0.20, 0.17)
    road_mat.albedo_color = Color(0.075, 0.082, 0.088)
    sidewalk_mat.albedo_color = Color(0.48, 0.46, 0.41)
    park_mat.albedo_color = Color(0.13, 0.29, 0.16)
    window_mat.albedo_color = Color(0.16, 0.25, 0.29)
    window_mat.metallic = 0.18
    window_mat.roughness = 0.24
    trim_mat.albedo_color = Color(0.78, 0.72, 0.61)
    tree_mat.albedo_color = Color(0.10, 0.22, 0.12)
    foliage_light_mat.albedo_color = Color(0.16, 0.30, 0.17)
    road_line_mat.albedo_color = Color(0.82, 0.78, 0.61)
    road_line_mat.roughness = 0.9
    for material in [ground_mat, road_mat, sidewalk_mat, park_mat, trim_mat]:
        material.roughness = 0.88

func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, collision := false) -> StaticBody3D:
    var body := StaticBody3D.new()
    body.position = pos
    var mesh_instance := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    mesh_instance.mesh = mesh
    mesh_instance.material_override = material
    body.add_child(mesh_instance)
    if collision:
        var shape_node := CollisionShape3D.new()
        var shape := BoxShape3D.new()
        shape.size = size
        shape_node.shape = shape
        body.add_child(shape_node)
    parent.add_child(body)
    return body

func _build_ground() -> void:
    _box(self, Vector3(city_radius * 2.5, 1.0, city_radius * 2.5), Vector3(0, -0.65, 0), ground_mat, true)

func _build_ring_roads() -> void:
    var segments := 128
    var markings := MultiMesh.new()
    markings.transform_format = MultiMesh.TRANSFORM_3D
    var marking_mesh := BoxMesh.new()
    marking_mesh.size = Vector3(0.13, 0.025, 2.25)
    markings.mesh = marking_mesh
    markings.instance_count = ring_radii.size() * int(segments / 8) * 2

    var marking_index := 0
    for ring_index in range(ring_radii.size()):
        var radius: float = ring_radii[ring_index]
        var segment_length := 2.0 * radius * sin(PI / segments) + 0.55
        var roads := MultiMesh.new()
        roads.transform_format = MultiMesh.TRANSFORM_3D
        var road_mesh := BoxMesh.new()
        road_mesh.size = Vector3(9.0, 0.12, segment_length)
        roads.mesh = road_mesh
        roads.instance_count = segments

        for i in range(segments):
            var mid := TAU * (float(i) + 0.5) / segments
            var basis := Basis(Vector3.UP, -mid)
            var position := Vector3(cos(mid) * radius, -0.05, sin(mid) * radius)
            roads.set_instance_transform(i, Transform3D(basis, position))
            if i % 8 == 0:
                for side in [-1.0, 1.0]:
                    var mark_position := position + basis * Vector3(side * 2.25, 0.075, 0.0)
                    markings.set_instance_transform(marking_index, Transform3D(basis, mark_position))
                    marking_index += 1

        var road_instance := MultiMeshInstance3D.new()
        road_instance.name = "RingRoad_%02d" % ring_index
        road_instance.multimesh = roads
        road_instance.material_override = road_mat
        add_child(road_instance)

    markings.instance_count = marking_index
    var marking_instance := MultiMeshInstance3D.new()
    marking_instance.name = "RingRoadLaneMarkings"
    marking_instance.multimesh = markings
    marking_instance.material_override = road_line_mat
    add_child(marking_instance)

func _build_radial_roads() -> void:
    var roads := MultiMesh.new()
    roads.transform_format = MultiMesh.TRANSFORM_3D
    var road_mesh := BoxMesh.new()
    road_mesh.size = Vector3(9.0, 0.14, city_radius * 2.0)
    roads.mesh = road_mesh
    roads.instance_count = radial_roads

    var sidewalks := MultiMesh.new()
    sidewalks.transform_format = MultiMesh.TRANSFORM_3D
    var sidewalk_mesh := BoxMesh.new()
    sidewalk_mesh.size = Vector3(1.7, 0.18, city_radius * 2.0)
    sidewalks.mesh = sidewalk_mesh
    sidewalks.instance_count = radial_roads * 2

    var road_index := 0
    var sidewalk_index := 0
    for ray in range(radial_roads):
        var angle := TAU * float(ray) / radial_roads
        var basis := Basis(Vector3.UP, -angle)
        var center := Vector3.ZERO
        roads.set_instance_transform(road_index, Transform3D(basis, center))
        road_index += 1
        for side in [-1.0, 1.0]:
            var offset := Vector3(sin(angle) * 5.4 * side, 0.04, -cos(angle) * 5.4 * side)
            sidewalks.set_instance_transform(sidewalk_index, Transform3D(basis, center + offset))
            sidewalk_index += 1

    var road_instance := MultiMeshInstance3D.new()
    road_instance.name = "RadialRoadNetwork"
    road_instance.multimesh = roads
    road_instance.material_override = road_mat
    add_child(road_instance)

    var sidewalk_instance := MultiMeshInstance3D.new()
    sidewalk_instance.name = "RadialSidewalkNetwork"
    sidewalk_instance.multimesh = sidewalks
    sidewalk_instance.material_override = sidewalk_mat
    add_child(sidewalk_instance)

func _build_district_blocks() -> void:
    var radii := [58.0, 112.0, 173.0]
    for ring_index in range(radii.size()):
        var base_radius: float = radii[ring_index]
        var count := 48 if ring_index == 0 else 72
        for i in range(count):
            var angle := TAU * (float(i) + 0.5) / count
            var sector_angle := fposmod(angle, TAU / radial_roads)
            if sector_angle < 0.105 or sector_angle > TAU / radial_roads - 0.105:
                continue
            var radius := base_radius + rng.randf_range(-6.0, 6.0)
            var x := cos(angle) * radius
            var z := sin(angle) * radius
            if rng.randf() < (0.18 if ring_index == 2 else 0.07):
                _build_park(Vector3(x, 0.0, z), ring_index)
            else:
                _build_building(Vector3(x, 0.0, z), ring_index, angle)

func _build_building(pos: Vector3, district: int, angle: float) -> void:
    var height := rng.randf_range(15.0, 29.0) if district == 0 else (rng.randf_range(8.0, 18.0) if district == 1 else rng.randf_range(5.0, 11.0))
    var width := rng.randf_range(9.0, 13.0)
    var depth := rng.randf_range(9.0, 15.0)
    var model_paths := [
        "res://assets/kenney_city_kit/building-type-a.glb",
        "res://assets/kenney_city_kit/building-type-b.glb",
        "res://assets/kenney_city_kit/building-type-c.glb"
    ]
    if district == 0 and rng.randf() < 0.18:
        model_paths.append("res://assets/town_midrise_office.glb")
    var model_path: String = model_paths[rng.randi_range(0, model_paths.size() - 1)]
    var packed_model: PackedScene = load(model_path) as PackedScene if ResourceLoader.exists(model_path) else null
    if packed_model != null:
        var building_body := StaticBody3D.new()
        building_body.position = pos
        building_body.rotation.y = angle + rng.randf_range(-0.12, 0.12)
        add_child(building_body)
        var model_instance := packed_model.instantiate() as Node3D
        if model_instance != null:
            model_instance.name = "CC0_GLTF_Building"
            if model_path.ends_with("town_midrise_office.glb"):
                model_instance.scale = Vector3(0.7, 0.6, 0.7)
            else:
                model_instance.scale = Vector3(width / 10.0, height / 12.0, depth / 10.0)
            building_body.add_child(model_instance)

            # Measure imported mesh bounds after the complete parent transform is active.
            building_body.force_update_transform()
            model_instance.force_update_transform()
            var model_bounds := _get_global_mesh_bounds(model_instance)
            print("GLB_ALIGN_BEFORE ", model_path, " root=", model_instance.global_position, " bounds=", model_bounds.position, " size=", model_bounds.size)
            var collision_size := Vector3(width, height, depth)
            if model_bounds.size.length() > 0.01:
                for correction_index in range(2):
                    model_instance.position.y += building_body.global_position.y - model_bounds.position.y
                    model_instance.force_update_transform()
                    model_bounds = _get_global_mesh_bounds(model_instance)
                collision_size = Vector3(maxf(model_bounds.size.x, 3.0), maxf(model_bounds.size.y, 4.0), maxf(model_bounds.size.z, 3.0))
                print("GLB_ALIGN_AFTER ", model_path, " root=", model_instance.global_position, " bounds=", model_bounds.position)
            var collision := CollisionShape3D.new()
            var collision_shape := BoxShape3D.new()
            collision_shape.size = collision_size
            collision.shape = collision_shape
            collision.position.y = collision_size.y * 0.5
            building_body.add_child(collision)
            return
        packed_model = null

    # Procedural fallback remains available if an asset is missing or fails to import.
    var palettes := [
        [Color(0.52, 0.47, 0.39), Color(0.43, 0.46, 0.46), Color(0.61, 0.56, 0.47)],
        [Color(0.68, 0.61, 0.49), Color(0.48, 0.51, 0.49), Color(0.57, 0.53, 0.47)],
        [Color(0.72, 0.66, 0.55), Color(0.58, 0.54, 0.47), Color(0.48, 0.49, 0.46)]
    ]
    var facade := StandardMaterial3D.new()
    facade.albedo_color = palettes[district][rng.randi_range(0, 2)]
    facade.roughness = 0.9
    var body := StaticBody3D.new()
    body.position = pos + Vector3(0, height * 0.5, 0)
    body.rotation.y = angle + rng.randf_range(-0.12, 0.12)
    var shell := MeshInstance3D.new()
    var shell_mesh := BoxMesh.new()
    shell_mesh.size = Vector3(width, height, depth)
    shell.mesh = shell_mesh
    shell.material_override = facade
    body.add_child(shell)
    var collision := CollisionShape3D.new()
    var collision_shape := BoxShape3D.new()
    collision_shape.size = Vector3(width, height, depth)
    collision.shape = collision_shape
    body.add_child(collision)
    add_child(body)
    _add_facade_windows(body, width, height, depth)
    _add_roof_details(body, width, height, depth)

func _add_facade_windows(parent: Node3D, width: float, height: float, depth: float) -> void:
    var rows := maxi(1, int(height / 3.2))
    var cols_front := maxi(2, int(width / 2.4))
    var cols_side := maxi(2, int(depth / 2.4))
    var windows := MultiMesh.new()
    windows.transform_format = MultiMesh.TRANSFORM_3D
    var pane := BoxMesh.new()
    pane.size = Vector3(1.05, 1.35, 0.10)
    windows.mesh = pane
    windows.instance_count = rows * (cols_front + cols_side) * 2
    var idx := 0
    for row in range(rows):
        var y := -height * 0.5 + 2.2 + float(row) * 3.0
        if y > height * 0.5 - 1.0:
            continue
        for col in range(cols_front):
            var x := (float(col) - float(cols_front - 1) * 0.5) * (width / float(cols_front))
            windows.set_instance_transform(idx, Transform3D(Basis.IDENTITY, Vector3(x, y, depth * 0.5 + 0.055)))
            idx += 1
            windows.set_instance_transform(idx, Transform3D(Basis(Vector3(0, 1, 0), PI), Vector3(x, y, -depth * 0.5 - 0.055)))
            idx += 1
        for col in range(cols_side):
            var z := (float(col) - float(cols_side - 1) * 0.5) * (depth / float(cols_side))
            windows.set_instance_transform(idx, Transform3D(Basis(Vector3(0, 1, 0), PI * 0.5), Vector3(width * 0.5 + 0.055, y, z)))
            idx += 1
            windows.set_instance_transform(idx, Transform3D(Basis(Vector3(0, 1, 0), -PI * 0.5), Vector3(-width * 0.5 - 0.055, y, z)))
            idx += 1
    windows.instance_count = idx
    var window_instance := MultiMeshInstance3D.new()
    window_instance.multimesh = windows
    window_instance.material_override = window_mat
    parent.add_child(window_instance)

func _add_roof_details(parent: Node3D, width: float, height: float, depth: float) -> void:
    var parapet := MeshInstance3D.new()
    var parapet_mesh := BoxMesh.new()
    parapet_mesh.size = Vector3(width + 0.35, 0.45, depth + 0.35)
    parapet.mesh = parapet_mesh
    parapet.position.y = height * 0.5 + 0.18
    parapet.material_override = trim_mat
    parent.add_child(parapet)

func _build_park(pos: Vector3, district: int) -> void:
    var park_size := Vector3(15.0, 0.22, 18.0) if district == 2 else Vector3(11.0, 0.22, 13.0)
    _box(self, park_size, pos + Vector3(0, 0.06, 0), park_mat)
    for i in range(3):
        var local := Vector3(rng.randf_range(-park_size.x * 0.32, park_size.x * 0.32), 0.0, rng.randf_range(-park_size.z * 0.32, park_size.z * 0.32))
        _box(self, Vector3(0.24, 1.65, 0.24), pos + local + Vector3(0, 0.825, 0), trim_mat)
        var crown := MeshInstance3D.new()
        var crown_mesh := SphereMesh.new()
        crown_mesh.radius = rng.randf_range(0.72, 0.98)
        crown_mesh.height = crown_mesh.radius * 2.0
        crown.mesh = crown_mesh
        crown.position = pos + local + Vector3(0, 2.05, 0)
        crown.material_override = tree_mat if i % 2 == 0 else foliage_light_mat
        add_child(crown)

func _build_central_plaza() -> void:
    _box(self, Vector3(46, 0.25, 46), Vector3(0, 0.02, 0), sidewalk_mat)
    _box(self, Vector3(18, 0.3, 18), Vector3(0, 0.20, 0), park_mat)
    for i in range(8):
        var angle := TAU * float(i) / 8.0
        _build_park(Vector3(cos(angle) * 19.0, 0.0, sin(angle) * 19.0), 2)

func _build_lighting() -> void:
    sun_light = DirectionalLight3D.new()
    sun_light.rotation_degrees = Vector3(-48, -32, 0)
    sun_light.shadow_enabled = true
    sun_light.directional_shadow_max_distance = 85.0
    add_child(sun_light)
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.tonemap_exposure = 1.0
    env.tonemap_white = 6.0
    env.background_color = Color(0.42, 0.57, 0.72)
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color(0.55, 0.62, 0.72)
    env.ambient_light_energy = 0.55
    env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
    env.fog_enabled = true
    env.fog_light_color = Color(0.56, 0.66, 0.73)
    env.fog_density = 0.0012
    world_environment = WorldEnvironment.new()
    world_environment.environment = env
    add_child(world_environment)
    _update_day_night()

func _update_day_night() -> void:
    if sun_light == null or world_environment == null:
        return
    var solar_angle := day_phase * TAU - PI * 0.5
    var daylight := clampf((sin(solar_angle) + 0.12) / 0.82, 0.0, 1.0)
    var warm_factor := 1.0 - clampf(abs(sin(solar_angle)) * 2.5, 0.0, 1.0)
    sun_light.rotation_degrees = Vector3(-sin(solar_angle) * 78.0, -32.0, 0.0)
    sun_light.light_energy = lerpf(0.035, 1.15, daylight)
    sun_light.light_color = Color(1.0, 0.72, 0.52).lerp(Color(1.0, 0.96, 0.88), daylight)
    var env: Environment = world_environment.environment
    env.ambient_light_energy = lerpf(0.12, 0.62, daylight)
    env.ambient_light_color = Color(0.12, 0.16, 0.27).lerp(Color(0.58, 0.64, 0.72), daylight)
    env.background_color = Color(0.025, 0.035, 0.09).lerp(Color(0.42, 0.57, 0.72), daylight)
    if warm_factor > 0.0:
        env.background_color = env.background_color.lerp(Color(0.83, 0.43, 0.25), warm_factor * 0.28)


func _get_global_mesh_bounds(root_node: Node3D) -> AABB:
    var combined := AABB()
    var has_bounds := false
    var mesh_nodes := root_node.find_children("*", "MeshInstance3D", true, false)
    if root_node is MeshInstance3D:
        mesh_nodes.push_front(root_node)
    for mesh_node in mesh_nodes:
        var mesh_instance := mesh_node as MeshInstance3D
        if mesh_instance == null or mesh_instance.mesh == null:
            continue
        mesh_instance.force_update_transform()
        var mesh_bounds := mesh_instance.mesh.get_aabb() * mesh_instance.global_transform
        combined = mesh_bounds if not has_bounds else combined.merge(mesh_bounds)
        has_bounds = true
    return combined

func _build_enterable_building() -> void:
    _build_landmark(Vector3(64.7, 0.0, -26.8), "CIVIC HOUSE")
    _build_landmark(Vector3(-55.45, 0.0, 42.84), "MARKET HALL")
    _build_landmark(Vector3(-9.14, 0.0, -69.4), "COMMUNITY HOUSE")

func _build_landmark(origin: Vector3, label_text: String) -> void:
    var wall_mat := StandardMaterial3D.new()
    wall_mat.albedo_color = Color(0.66, 0.58, 0.46)
    wall_mat.roughness = 0.88
    var door_mat := StandardMaterial3D.new()
    door_mat.albedo_color = Color(0.22, 0.13, 0.08)
    var building := Node3D.new()
    building.name = label_text.replace(" ", "") + "_Enterable"
    building.position = origin
    add_child(building)
    _box(building, Vector3(1.0, 7.0, 12.0), Vector3(-6.5, 3.5, 0.0), wall_mat, true)
    _box(building, Vector3(1.0, 7.0, 12.0), Vector3(6.5, 3.5, 0.0), wall_mat, true)
    _box(building, Vector3(12.0, 7.0, 1.0), Vector3(0.0, 3.5, 5.5), wall_mat, true)
    _box(building, Vector3(14.0, 0.55, 12.0), Vector3(0.0, 7.0, 0.0), wall_mat, true)
    _box(building, Vector3(4.0, 1.1, 1.0), Vector3(0.0, 6.45, -5.5), wall_mat, true)
    _box(building, Vector3(14.0, 0.3, 12.0), Vector3(0.0, 0.15, 0.0), sidewalk_mat, true)
    # Door leaf is visibly swung open and has no collision.
    var door_leaf := _box(building, Vector3(2.4, 4.8, 0.22), Vector3(1.25, 2.4, -5.82), door_mat)
    door_leaf.rotation.y = PI * 0.5
    _box(building, Vector3(3.2, 0.22, 0.35), Vector3(0.0, 4.95, -5.82), trim_mat)
    _box(building, Vector3(0.22, 5.0, 0.35), Vector3(-1.5, 2.5, -5.82), trim_mat)
    _box(building, Vector3(0.22, 5.0, 0.35), Vector3(1.5, 2.5, -5.82), trim_mat)
    var sign := Label3D.new()
    sign.text = label_text + "  •  E TO ENTER"
    sign.position = Vector3(0.0, 5.55, -6.15)
    sign.font_size = 40
    sign.pixel_size = 0.008
    sign.modulate = Color(0.95, 0.84, 0.62)
    building.add_child(sign)
