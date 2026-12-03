extends Node3D
## Deterministic city generator with grounded GLB architecture, layered streets and mobile-friendly scenery.

# Expanded radial city footprint: 920 m across, with authored outer districts.
# Current generation instantiates the city at startup; sector streaming remains future work.
@export var city_radius: float = 460.0
@export var ring_radii: Array[float] = [42.0, 88.0, 145.0, 205.0, 300.0, 390.0, 445.0]
@export_range(4, 16, 1) var radial_roads: int = 12
@export var seed_value: int = 73421
@export_range(120.0, 3600.0, 30.0) var full_day_seconds: float = 900.0
@export_range(0.0, 1.0, 0.01) var starting_day_phase: float = 0.32

var day_phase: float = 0.0
@export_range(0.05, 0.25, 0.01) var environment_update_interval: float = 0.10
var environment_update_accumulator: float = 0.0
var sun_light: DirectionalLight3D
var world_environment: WorldEnvironment
var sky_material: ProceduralSkyMaterial

var rng := RandomNumberGenerator.new()
var ground_mat := StandardMaterial3D.new()
const TERRAIN_TOP_Y := -0.15

var road_mat := StandardMaterial3D.new()
var sidewalk_mat := StandardMaterial3D.new()
var paving_mat := StandardMaterial3D.new()
var park_mat := StandardMaterial3D.new()
var window_mat := StandardMaterial3D.new()
var trim_mat := StandardMaterial3D.new()
var window_frame_mat := StandardMaterial3D.new()
var tree_mat := StandardMaterial3D.new()
var foliage_light_mat := StandardMaterial3D.new()
var road_line_mat := StandardMaterial3D.new()
var facade_noise_texture: NoiseTexture2D
var facade_albedo_texture: Texture2D
var road_albedo_texture: Texture2D
var asphalt_normal_texture: NoiseTexture2D
var ground_noise_texture: NoiseTexture2D
var leaf_card_texture: Texture2D
var street_lights: Array[OmniLight3D] = []

func _ready() -> void:
    rng.seed = seed_value
    day_phase = starting_day_phase
    _setup_materials()
    _build_ground()
    _build_ring_roads()
    _build_ring_sidewalks()
    _build_radial_roads()
    _build_road_surface_details()
    _build_district_blocks()
    _build_enterable_building()
    _build_central_plaza()
    _build_lighting()
    _build_street_lighting()
    _build_modular_urban_props()
    _install_runtime_world_systems()

func _install_runtime_world_systems() -> void:
    var player_node := get_parent().get_node_or_null("Player") as Node3D
    var streamer := Node3D.new()
    streamer.name = "SectorStreamer"
    streamer.set_script(load("res://scripts/sector_streamer.gd"))
    add_child(streamer)
    streamer.call_deferred("configure", self, player_node)

    var weather := Node.new()
    weather.name = "WeatherController"
    weather.set_script(load("res://scripts/weather_controller.gd"))
    add_child(weather)

func _process(delta: float) -> void:
    day_phase = fposmod(day_phase + delta / full_day_seconds, 1.0)
    # Sky, ambient light and street lamps need not be rewritten every rendered
    # frame. A 10 Hz visual clock preserves smooth day progression while
    # avoiding repeated scene-wide property updates on low-end Android GPUs.
    environment_update_accumulator += delta
    if environment_update_accumulator >= environment_update_interval:
        environment_update_accumulator = fposmod(environment_update_accumulator, environment_update_interval)
        _update_day_night()

func _setup_materials() -> void:
    facade_albedo_texture = _create_surface_grain_texture(seed_value + 211, 0.035)
    road_albedo_texture = _create_surface_grain_texture(seed_value + 307, 0.075)
    var facade_noise := FastNoiseLite.new()
    facade_noise.seed = seed_value + 31
    facade_noise.frequency = 0.045
    facade_noise.fractal_octaves = 3
    facade_noise.fractal_gain = 0.42
    facade_noise_texture = NoiseTexture2D.new()
    facade_noise_texture.width = 256
    facade_noise_texture.height = 256
    facade_noise_texture.seamless = true
    facade_noise_texture.noise = facade_noise
    facade_noise_texture.as_normal_map = true
    facade_noise_texture.bump_strength = 0.12

    var ground_noise := FastNoiseLite.new()
    ground_noise.seed = seed_value + 73
    ground_noise.frequency = 0.025
    ground_noise.fractal_octaves = 4
    ground_noise_texture = NoiseTexture2D.new()
    ground_noise_texture.width = 256
    ground_noise_texture.height = 256
    ground_noise_texture.seamless = true
    ground_noise_texture.noise = ground_noise
    # The city ground spans hundreds of metres. Broad low-frequency noise creates
    # oversized cloudy stains at camera distance; use fine grain and stable color.
    ground_mat.albedo_color = Color(0.36, 0.39, 0.34)
    ground_mat.albedo_texture = _create_surface_grain_texture(seed_value + 73, 0.018)
    ground_mat.uv1_triplanar = true
    ground_mat.uv1_scale = Vector3(0.34, 0.34, 0.34)
    ground_mat.roughness = 0.97
    # Avoid high-frequency noise on long road meshes: their UV stretch creates
    # visible longitudinal streaks at gameplay distance. Keep color stable and
    # use only a very shallow micro-normal for asphalt grain.
    road_mat.albedo_color = Color(0.31, 0.325, 0.34)
    road_mat.albedo_texture = road_albedo_texture
    road_mat.roughness_texture = road_albedo_texture
    road_mat.roughness = 0.98
    road_mat.uv1_triplanar = true
    road_mat.uv1_scale = Vector3(0.34, 0.34, 0.34)
    road_mat.metallic = 0.0
    var asphalt_detail := FastNoiseLite.new()
    asphalt_detail.seed = seed_value + 127
    asphalt_detail.frequency = 0.28
    asphalt_detail.fractal_octaves = 4
    asphalt_normal_texture = NoiseTexture2D.new()
    asphalt_normal_texture.width = 512
    asphalt_normal_texture.height = 512
    asphalt_normal_texture.seamless = true
    asphalt_normal_texture.noise = asphalt_detail
    asphalt_normal_texture.as_normal_map = true
    asphalt_normal_texture.bump_strength = 0.035
    road_mat.normal_enabled = true
    road_mat.normal_texture = asphalt_normal_texture
    road_mat.normal_scale = 0.04

    leaf_card_texture = _create_leaf_card_texture()
    # Keep pedestrian paving legible at street level: noisy facade UVs on broad
    # horizontal surfaces produced stretched, ribbed-looking paths in the plaza.
    sidewalk_mat.albedo_color = Color(0.57, 0.56, 0.52)
    sidewalk_mat.albedo_texture = facade_albedo_texture
    sidewalk_mat.uv1_triplanar = true
    sidewalk_mat.uv1_scale = Vector3(0.48, 0.48, 0.48)
    sidewalk_mat.roughness = 0.94
    paving_mat.albedo_color = Color(0.67, 0.64, 0.57)
    paving_mat.albedo_texture = facade_albedo_texture
    paving_mat.uv1_triplanar = true
    paving_mat.uv1_scale = Vector3(0.48, 0.48, 0.48)
    paving_mat.roughness = 0.96
    park_mat.albedo_color = Color(0.13, 0.29, 0.16)
    window_mat.albedo_color = Color(0.20, 0.31, 0.37)
    window_mat.vertex_color_use_as_albedo = true
    window_mat.metallic = 0.10
    window_mat.roughness = 0.24
    window_mat.emission_enabled = true
    window_mat.emission = Color(1.0, 0.63, 0.28)
    window_mat.emission_energy_multiplier = 0.0
    trim_mat.albedo_color = Color(0.78, 0.72, 0.61)
    # Architectural trim uses a stable stone finish rather than stretched noise.
    trim_mat.roughness = 0.9
    window_frame_mat.albedo_color = Color(0.12, 0.15, 0.16)
    window_frame_mat.metallic = 0.42
    window_frame_mat.roughness = 0.56
    tree_mat.albedo_color = Color(0.10, 0.22, 0.12)
    foliage_light_mat.albedo_color = Color(0.16, 0.30, 0.17)
    road_line_mat.albedo_color = Color(0.82, 0.78, 0.61)
    road_line_mat.roughness = 0.9
    for material in [ground_mat, road_mat, sidewalk_mat, park_mat, trim_mat]:
        material.roughness = 0.88

func _create_surface_grain_texture(texture_seed: int, contrast: float) -> Texture2D:
    # Baked, low-contrast microvariation avoids stretched UV streaks on large
    # facade and asphalt meshes while preserving the district base colors.
    var noise := FastNoiseLite.new()
    noise.seed = texture_seed
    noise.frequency = 0.12
    noise.fractal_octaves = 4
    var fine_noise := FastNoiseLite.new()
    fine_noise.seed = texture_seed + 7919
    fine_noise.frequency = 0.43
    fine_noise.fractal_octaves = 2
    var image := Image.create(256, 256, false, Image.FORMAT_RGB8)
    for y in range(256):
        for x in range(256):
            var sample := noise.get_noise_2d(float(x), float(y))
            var fine_sample := fine_noise.get_noise_2d(float(x), float(y))
            var value := clampf(0.92 + sample * contrast + fine_sample * contrast * 0.16, 0.78, 1.0)
            image.set_pixel(x, y, Color(value, value, value))
    return ImageTexture.create_from_image(image)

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
            var position := Vector3(cos(mid) * radius, -0.095, sin(mid) * radius)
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

func _build_ring_sidewalks() -> void:
    # Build each ring with its own arc length so outer sidewalks remain continuous.
    var segments := 128
    for ring_index in range(ring_radii.size()):
        var radius: float = ring_radii[ring_index]
        var segment_length := 2.0 * radius * sin(PI / segments) + 0.48
        var sidewalk_mesh := BoxMesh.new()
        sidewalk_mesh.size = Vector3(1.55, 0.18, segment_length)
        var sidewalks := MultiMesh.new()
        sidewalks.transform_format = MultiMesh.TRANSFORM_3D
        sidewalks.mesh = sidewalk_mesh
        sidewalks.instance_count = segments * 2
        var curb_mesh := BoxMesh.new()
        curb_mesh.size = Vector3(0.16, 0.22, segment_length)
        var curbs := MultiMesh.new()
        curbs.transform_format = MultiMesh.TRANSFORM_3D
        curbs.mesh = curb_mesh
        curbs.instance_count = segments * 2
        var index := 0
        var curb_index := 0
        for i in range(segments):
            var angle := TAU * (float(i) + 0.5) / segments
            var basis := Basis(Vector3.UP, -angle)
            var center := Vector3(cos(angle) * radius, -0.06, sin(angle) * radius)
            for side in [-1.0, 1.0]:
                var sidewalk_offset := Vector3(side * 5.35, 0.0, 0.0)
                sidewalks.set_instance_transform(index, Transform3D(basis, center + basis * sidewalk_offset))
                index += 1
                var curb_offset := Vector3(side * 4.62, -0.015, 0.0)
                curbs.set_instance_transform(curb_index, Transform3D(basis, center + basis * curb_offset))
                curb_index += 1
        var sidewalk_instance := MultiMeshInstance3D.new()
        sidewalk_instance.name = "RingSidewalk_%02d" % ring_index
        sidewalk_instance.multimesh = sidewalks
        sidewalk_instance.material_override = sidewalk_mat
        add_child(sidewalk_instance)
        var curb_instance := MultiMeshInstance3D.new()
        curb_instance.name = "RingCurbs_%02d" % ring_index
        curb_instance.multimesh = curbs
        curb_instance.material_override = trim_mat
        add_child(curb_instance)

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
        var center := Vector3(0.0, -0.08, 0.0)
        roads.set_instance_transform(road_index, Transform3D(basis, center))
        road_index += 1
        for side in [-1.0, 1.0]:
            var offset := Vector3(sin(angle) * 5.4 * side, 0.02, -cos(angle) * 5.4 * side)
            sidewalks.set_instance_transform(sidewalk_index, Transform3D(basis, center + offset))
            sidewalk_index += 1

    # Continuous edge guidance gives the avenues a readable asphalt carriageway.
    var edge_mesh := BoxMesh.new()
    edge_mesh.size = Vector3(0.10, 0.026, city_radius * 2.0)
    var edge_lines := MultiMesh.new()
    edge_lines.transform_format = MultiMesh.TRANSFORM_3D
    edge_lines.mesh = edge_mesh
    edge_lines.instance_count = radial_roads * 2
    var edge_index := 0
    for ray in range(radial_roads):
        var edge_angle := TAU * float(ray) / radial_roads
        var edge_basis := Basis(Vector3.UP, -edge_angle)
        for side in [-1.0, 1.0]:
            var edge_position := edge_basis * Vector3(side * 4.28, -0.002, 0.0)
            edge_lines.set_instance_transform(edge_index, Transform3D(edge_basis, edge_position))
            edge_index += 1
    var edge_instance := MultiMeshInstance3D.new()
    edge_instance.name = "RadialRoadEdgeLines"
    edge_instance.multimesh = edge_lines
    edge_instance.material_override = road_line_mat
    add_child(edge_instance)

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

    # Dashed center lines make the radial avenues legible from street level.
    var dash_mesh := BoxMesh.new()
    dash_mesh.size = Vector3(0.13, 0.025, 2.0)
    var dashes := MultiMesh.new()
    dashes.transform_format = MultiMesh.TRANSFORM_3D
    dashes.mesh = dash_mesh
    var dash_count := int(ceil((city_radius * 2.0 - 10.0) / 9.0)) + 1
    dashes.instance_count = radial_roads * dash_count
    var dash_index := 0
    for ray in range(radial_roads):
        var angle := TAU * float(ray) / radial_roads
        var basis := Basis(Vector3.UP, -angle)
        for dash in range(dash_count):
            var distance := -city_radius + 5.0 + float(dash) * 9.0
            var dash_position := Vector3(0.0, -0.005, distance)
            dashes.set_instance_transform(dash_index, Transform3D(basis, dash_position))
            dash_index += 1
    var dash_instance := MultiMeshInstance3D.new()
    dash_instance.name = "RadialRoadLaneMarkings"
    dash_instance.multimesh = dashes
    dash_instance.material_override = road_line_mat
    add_child(dash_instance)

    # Zebra crossings at every radial-road / ring-road junction improve
    # pedestrian readability and make the avenue network feel inhabited.
    var crossing_mesh := BoxMesh.new()
    crossing_mesh.size = Vector3(7.45, 0.028, 0.46)
    var crossings := MultiMesh.new()
    crossings.transform_format = MultiMesh.TRANSFORM_3D
    crossings.mesh = crossing_mesh
    var stripes_per_crossing := 7
    crossings.instance_count = radial_roads * ring_radii.size() * stripes_per_crossing
    var crossing_index := 0
    for ray in range(radial_roads):
        var crossing_angle := TAU * float(ray) / radial_roads
        var crossing_basis := Basis(Vector3.UP, -crossing_angle)
        for radius in ring_radii:
            for stripe in range(stripes_per_crossing):
                var along_road := (float(stripe) - float(stripes_per_crossing - 1) * 0.5) * 0.76
                var crossing_position := Vector3(0.0, -0.002, radius + along_road)
                crossings.set_instance_transform(crossing_index, Transform3D(crossing_basis, crossing_position))
                crossing_index += 1
    var crossing_instance := MultiMeshInstance3D.new()
    crossing_instance.name = "RadialRoadZebraCrossings"
    crossing_instance.multimesh = crossings
    crossing_instance.material_override = road_line_mat
    add_child(crossing_instance)

func _build_road_surface_details() -> void:
    var dash_mesh := BoxMesh.new()
    dash_mesh.size = Vector3(0.16, 0.025, 3.1)
    var dash_multimesh := MultiMesh.new()
    dash_multimesh.transform_format = MultiMesh.TRANSFORM_3D
    dash_multimesh.mesh = dash_mesh
    var dashes_per_side := 11
    dash_multimesh.instance_count = radial_roads * 2 * dashes_per_side
    var dash_index := 0
    for road_index in range(radial_roads):
        var angle := TAU * float(road_index) / float(radial_roads)
        var forward := Vector3(sin(angle), 0.0, cos(angle))
        var right := Vector3(cos(angle), 0.0, -sin(angle))
        for dash_number in range(dashes_per_side):
            var radius := 34.0 + float(dash_number) * 17.0
            for lane_offset in [-3.7, 3.7]:
                var position: Vector3 = forward * radius + right * lane_offset
                dash_multimesh.set_instance_transform(dash_index, Transform3D(Basis(Vector3.UP, angle), Vector3(position.x, TERRAIN_TOP_Y + 0.018, position.z)))
                dash_index += 1
    var dash_material := StandardMaterial3D.new()
    dash_material.albedo_color = Color(0.88, 0.87, 0.78)
    dash_material.roughness = 0.92
    var dash_instance := MultiMeshInstance3D.new()
    dash_instance.name = "RadialRoadLaneDashes"
    dash_instance.multimesh = dash_multimesh
    dash_instance.material_override = dash_material
    add_child(dash_instance)

    var cover_mesh := CylinderMesh.new()
    cover_mesh.top_radius = 0.52
    cover_mesh.bottom_radius = 0.52
    cover_mesh.height = 0.035
    cover_mesh.radial_segments = 20
    var cover_multimesh := MultiMesh.new()
    cover_multimesh.transform_format = MultiMesh.TRANSFORM_3D
    cover_multimesh.mesh = cover_mesh
    cover_multimesh.instance_count = radial_roads * ring_radii.size()
    var cover_index := 0
    for ring_radius in ring_radii:
        for road_index in range(radial_roads):
            var angle := TAU * (float(road_index) + 0.35) / float(radial_roads)
            var position := Vector3(sin(angle) * ring_radius, TERRAIN_TOP_Y + 0.012, cos(angle) * ring_radius)
            cover_multimesh.set_instance_transform(cover_index, Transform3D(Basis.IDENTITY, position))
            cover_index += 1
    var cover_material := StandardMaterial3D.new()
    cover_material.albedo_color = Color(0.19, 0.21, 0.22)
    cover_material.roughness = 0.88
    cover_material.metallic = 0.28
    var cover_instance := MultiMeshInstance3D.new()
    cover_instance.name = "RoadManholeCovers"
    cover_instance.multimesh = cover_multimesh
    cover_instance.material_override = cover_material
    add_child(cover_instance)


func _build_district_blocks() -> void:
    var radii := [58.0, 112.0, 173.0]
    for ring_index in range(radii.size()):
        var base_radius: float = radii[ring_index]
        # The inner belts use deliberately fewer lots: the previous 48/72-slot
        # rings placed buildings closer together than their own footprints.
        # These counts leave room for real streets, setbacks and sidewalks.
        var count := 12 if ring_index == 0 else (24 if ring_index == 1 else 36)
        for i in range(count):
            var angle := TAU * (float(i) + 0.5) / count
            var sector_angle := fposmod(angle, TAU / radial_roads)
            if sector_angle < 0.105 or sector_angle > TAU / radial_roads - 0.105:
                continue
            # Reserve the western blocks for a coherent derelict district and
            # the eastern outer blocks for a separate waterfront neighbourhood.
            if ring_index >= 1 and cos(angle) < -0.70:
                continue
            if ring_index == 2 and cos(angle) > 0.70:
                continue
            var radius := base_radius + rng.randf_range(-0.9, 0.9)
            var x := cos(angle) * radius
            var z := sin(angle) * radius
            var block_position := Vector3(x, 0.0, z)
            if _is_near_enterable_landmark(block_position, 24.0) or _is_reserved_district_area(block_position):
                continue
            if ring_index == 0 and i == 2:
                if not _build_imported_office_building(block_position, angle, 24.0):
                    _build_realistic_building_fallback(block_position, ring_index, angle)
            elif ring_index == 0 and i == 7:
                if not _build_imported_city_building(block_position, angle, "skyscraper", 36.0):
                    _build_realistic_building_fallback(block_position, ring_index, angle)
            elif ring_index == 1 and i % 6 == 2:
                # Use authored residential GLBs inside the walkable city too;
                # previously these assets appeared only at the distant waterfront.
                var residential_asset := "waterfront/apartment_block" if i % 12 == 2 else "houses/townhouses"
                if not _build_imported_city_building(block_position, angle, residential_asset, 14.0):
                    _build_realistic_building_fallback(block_position, ring_index, angle)
            elif ring_index == 1 and i % 9 == 5:
                if not _build_imported_city_building(block_position, angle, "office_building", 15.0):
                    _build_realistic_building_fallback(block_position, ring_index, angle)
            elif ring_index == 2 and i % 18 == 4:
                if not _build_imported_city_building(block_position, angle, "waterfront/korean_apartment_tower", 18.0):
                    _build_realistic_building_fallback(block_position, ring_index, angle)
            elif ring_index == 2 and i % 18 == 11:
                if not _build_imported_city_building(block_position, angle, "mixed_use_building", 12.0):
                    _build_realistic_building_fallback(block_position, ring_index, angle)
            elif rng.randf() < (0.18 if ring_index == 2 else 0.07):
                _build_park(block_position, ring_index)
            elif rng.randf() < 0.82:
                # Prefer authored, textured architecture for most ordinary
                # blocks. Procedural shells remain as a fallback and visual
                # variation, rather than dominating the skyline as plain boxes.
                var architecture_cycle: Array[String] = [
                    "office_building", "mixed_use_building", "tokyo_grid_tower",
                    "tokyo_rounded_corner", "waterfront/apartment_block", "waterfront/mixed_tenant_block",
                    "houses/modern-house", "houses/townhouses", "houses/family-house"
                ]
                var residential_cycle: Array[String] = [
                    "houses/family-house", "houses/modern-house",
                    "houses/stone-cottage", "houses/bungalow",
                    "houses/townhouses", "houses/mediterranean-villa",
                    "residential_house", "waterfront/apartment_block",
                    "waterfront/mixed_tenant_block", "waterfront/korean_apartment_tower"
                ]
                var asset := architecture_cycle[rng.randi_range(0, architecture_cycle.size() - 1)]
                var target_height := rng.randf_range(16.0, 30.0) if ring_index == 0 else rng.randf_range(8.5, 17.0)
                if ring_index >= 1 and rng.randf() < 0.68:
                    asset = residential_cycle[rng.randi_range(0, residential_cycle.size() - 1)]
                    if asset.begins_with("houses/") or asset == "residential_house":
                        target_height = rng.randf_range(8.5, 12.5)
                if not _build_imported_city_building(block_position, angle, asset, target_height):
                    _build_realistic_building_fallback(block_position, ring_index, angle)
            else:
                _build_realistic_building_fallback(block_position, ring_index, angle)
    _build_ruined_district()
    _build_waterfront_district()
    _build_outer_districts()
    _build_residential_street()
    _build_industrial_district()


func _build_outer_districts() -> void:
    # Three additional concentric neighbourhood belts expand the playable
    # footprint while preserving clear corridors for radial avenues.
    var outer_radii: Array[float] = [260.0, 345.0, 425.0]
    # Raise outer-neighbourhood lot density without shrinking the 20 m
    # building footprint cap. The wider angular spacing keeps façades separated
    # while making the skyline and suburban belts read as continuous districts.
    var block_counts: Array[int] = [60, 72, 84]
    var asset_cycle: Array[String] = ["office_building", "mixed_use_building", "skyscraper", "tokyo_grid_tower", "tokyo_rounded_corner", "tokyo_mixeduse_tower", "waterfront/apartment_block", "waterfront/mixed_tenant_block"]
    for ring_index in range(outer_radii.size()):
        var base_radius: float = outer_radii[ring_index]
        var block_count: int = block_counts[ring_index]
        for block_index in range(block_count):
            var angle := TAU * (float(block_index) + 0.5) / float(block_count)
            var sector_angle := fposmod(angle, TAU / float(radial_roads))
            if sector_angle < 0.13 or sector_angle > TAU / float(radial_roads) - 0.13:
                continue
            # Keep the existing waterfront and derelict districts spatially distinct.
            if cos(angle) > 0.68 or cos(angle) < -0.70:
                continue
            var radius := base_radius + rng.randf_range(-1.5, 1.5)
            var position := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
            if _is_reserved_district_area(position):
                continue
            var asset_name: String = asset_cycle[(block_index + ring_index) % asset_cycle.size()]
            var target_height: float = [24.0, 32.0, 48.0][ring_index] + rng.randf_range(-4.0, 6.0)
            var placed := false
            var outer_house_cycle: Array[String] = [
                "houses/family-house", "houses/modern-house", "houses/stone-cottage",
                "houses/bungalow", "houses/townhouses", "houses/mediterranean-villa"
            ]
            # Keep the outer belts human-scaled: detached homes and apartment
            # blocks dominate the first belt, mid-rise housing the second, and
            # high-rise landmarks are concentrated toward the skyline belt.
            var residential_chances: Array[float] = [0.72, 0.48, 0.18]
            var residential_chance: float = residential_chances[ring_index]
            if rng.randf() < residential_chance:
                if ring_index == 0 or rng.randf() < 0.55:
                    var house_asset: String = outer_house_cycle[int(block_index / 3 + ring_index) % outer_house_cycle.size()]
                    placed = _build_imported_city_building(position, angle, house_asset, rng.randf_range(8.5, 12.5))
                else:
                    var apartment_asset: String = "waterfront/apartment_block" if block_index % 2 == 0 else "waterfront/mixed_tenant_block"
                    placed = _build_imported_city_building(position, angle, apartment_asset, rng.randf_range(15.0, 22.0))
            elif block_index % 10 != 0:
                placed = _build_imported_city_building(position, angle, asset_name, target_height)
            if not placed:
                # The procedural fallback remains deliberately lightweight.
                _build_realistic_building_fallback(position, 1 if ring_index == 0 else 2, angle)


func _build_residential_street() -> void:
    # A complete, human-scale residential street replaces the isolated-house
    # appearance seen in the previous rendered build. Geometry is deliberately
    # modular and uses the same PBR materials as the main city.
    var street_center_x := 165.0
    var street_center_z := 220.0
    _box(self, Vector3(9.0, 0.14, 164.0), Vector3(street_center_x, -0.075, street_center_z), road_mat, true)
    _box(self, Vector3(0.16, 0.025, 164.0), Vector3(street_center_x, 0.012, street_center_z), road_line_mat)
    for side_value in [-1.0, 1.0]:
        var side: float = float(side_value)
        var sidewalk_x: float = street_center_x + side * 6.0
        _box(self, Vector3(2.4, 0.18, 164.0), Vector3(sidewalk_x, -0.045, street_center_z), sidewalk_mat, true)
        _box(self, Vector3(0.22, 0.22, 164.0), Vector3(street_center_x + side * 4.62, -0.02, street_center_z), trim_mat)
        _box(self, Vector3(0.45, 0.12, 164.0), Vector3(street_center_x + side * 8.1, -0.06, street_center_z), park_mat)
    # Broken centre markings, rather than a single uninterrupted painted line.
    for dash_index in range(13):
        var dash_z := street_center_z - 76.0 + float(dash_index) * 12.0
        _box(self, Vector3(0.13, 0.025, 5.2), Vector3(street_center_x, 0.018, dash_z), road_line_mat)

    var house_models: Array[String] = [
        "houses/family-house", "houses/modern-house",
        "houses/stone-cottage", "houses/bungalow",
        "houses/townhouses", "houses/mediterranean-villa",
        "residential_house"
    ]
    var house_z_positions: Array[float] = [154.0, 196.0, 238.0, 280.0]
    var house_index := 0
    for side_value in [-1.0, 1.0]:
        var side: float = float(side_value)
        var house_x: float = street_center_x + side * 31.0
        for z_position in house_z_positions:
            var house_position := Vector3(house_x, 0.0, z_position)
            var house_height := 9.0 + float(house_index % 3) * 0.85
            var placed := false
            # Try every authored house model deterministically. A single GLB with
            # unusual bounds must not silently reduce the number of real homes.
            for candidate_offset in range(house_models.size()):
                var candidate_index := (house_index + candidate_offset) % house_models.size()
                var candidate_asset: String = house_models[candidate_index]
                if _build_imported_city_building(
                    house_position,
                    PI * 0.5 if side < 0.0 else -PI * 0.5,
                    candidate_asset,
                    house_height,
                    "houses_%02d" % house_index
                ):
                    placed = true
                    break
            if not placed:
                push_error("Residential street could not place an imported house at index %d." % house_index)
                _build_building(house_position, 1, 0.0)
            # Front garden, path and a short driveway tie every home to the street.
            _box(self, Vector3(20.0, 0.10, 25.0), house_position + Vector3(0.0, -0.08, 0.0), park_mat)
            _box(self, Vector3(3.2, 0.10, 17.0), Vector3(street_center_x + side * 16.0, -0.015, z_position), sidewalk_mat)
            _box(self, Vector3(1.25, 0.72, 0.18), Vector3(house_x + side * 10.0, 0.36, z_position - 12.0), trim_mat)
            _box(self, Vector3(1.25, 0.72, 0.18), Vector3(house_x + side * 10.0, 0.36, z_position + 12.0), trim_mat)
            _build_tree(Vector3(house_x + side * 12.0, 0.0, z_position - 8.0), 0.78, house_index + 3)
            if house_index in [0, 2, 5, 7]:
                var parked_path := "res://assets/vehicles/sedan.glb" if house_index % 2 == 0 else "res://assets/vehicles/suv.glb"
                _place_residential_vehicle(parked_path, "ResidentialParkedCar_%02d" % house_index, Vector3(street_center_x + side * 16.0, 0.0, z_position), PI * 0.5 if side < 0.0 else -PI * 0.5)
            house_index += 1

    # Street furniture and a small planted traffic-calming island give the
    # neighbourhood visible scale cues without adding costly dynamic lights.
    for lamp_index in range(5):
        var lamp_z := street_center_z - 68.0 + float(lamp_index) * 34.0
        var lamp_root := Node3D.new()
        lamp_root.name = "ResidentialStreetLamp_%02d" % lamp_index
        lamp_root.position = Vector3(street_center_x + 8.0, 0.0, lamp_z)
        add_child(lamp_root)
        var pole := MeshInstance3D.new()
        var pole_mesh := CylinderMesh.new()
        pole_mesh.top_radius = 0.045
        pole_mesh.bottom_radius = 0.07
        pole_mesh.height = 5.4
        pole.mesh = pole_mesh
        pole.position.y = 2.7
        pole.material_override = trim_mat
        lamp_root.add_child(pole)
        var arm := MeshInstance3D.new()
        var arm_mesh := BoxMesh.new()
        arm_mesh.size = Vector3(0.95, 0.07, 0.07)
        arm.mesh = arm_mesh
        arm.position = Vector3(-0.4, 5.2, 0.0)
        arm.material_override = trim_mat
        lamp_root.add_child(arm)
        var fixture := MeshInstance3D.new()
        var fixture_mesh := BoxMesh.new()
        fixture_mesh.size = Vector3(0.34, 0.10, 0.22)
        fixture.mesh = fixture_mesh
        fixture.position = Vector3(-0.82, 5.12, 0.0)
        var fixture_material := StandardMaterial3D.new()
        fixture_material.albedo_color = Color(0.93, 0.78, 0.48)
        fixture_material.emission_enabled = true
        fixture_material.emission = Color(0.85, 0.56, 0.26)
        fixture_material.emission_energy_multiplier = 0.35
        fixture.material_override = fixture_material
        lamp_root.add_child(fixture)


func _build_industrial_district() -> void:
    # Compact industrial quarter in the south-east outer city. Imported CC0
    # warehouse/fuel-station meshes are preferred; procedural shells keep the
    # district playable when an optional asset is unavailable.
    var industrial_sites: Array[Dictionary] = [
        {"position": Vector3(-70.0, 0.0, 358.0), "asset": "res://assets/ruins/abandoned_warehouse.glb", "name": "IndustrialWarehouse_A", "height": 15.0},
        {"position": Vector3(-100.0, 0.0, 360.0), "asset": "res://assets/ruins/abandoned_warehouse.glb", "name": "IndustrialWarehouse_B", "height": 12.5},
        {"position": Vector3(-130.0, 0.0, 350.0), "asset": "res://assets/ruins/abandoned_fuel_station.glb", "name": "IndustrialServiceDepot", "height": 8.5}
    ]
    for site in industrial_sites:
        var site_position: Vector3 = site["position"]
        var placed := _build_imported_district_building(
            site_position,
            -PI * 0.25,
            str(site["asset"]),
            str(site["name"]),
            float(site["height"])
        )
        if placed == null:
            # Keep a named district anchor even when the optional GLB cannot be
            # loaded. Tests, map markers and future interaction systems can
            # still identify the warehouse/service-depot location reliably.
            var site_anchor := Node3D.new()
            site_anchor.name = str(site["name"])
            site_anchor.position = site_position
            add_child(site_anchor)
            _build_building(site_position, 2, -PI * 0.25)
        # A low loading apron and striped service-yard edge make the area read
        # as a working industrial lot without adding expensive dynamic lights.
        var apron := MeshInstance3D.new()
        apron.name = str(site["name"]) + "_LoadingApron"
        var apron_mesh := BoxMesh.new()
        apron_mesh.size = Vector3(25.0, 0.10, 13.0)
        apron.mesh = apron_mesh
        var apron_material := StandardMaterial3D.new()
        apron_material.albedo_color = Color(0.25, 0.27, 0.27)
        apron_material.roughness = 0.96
        apron.material_override = apron_material
        apron.position = site_position + Vector3(0.0, TERRAIN_TOP_Y + 0.025, 15.0)
        apron.rotation.y = -PI * 0.25
        add_child(apron)


func _apply_building_visibility_lod(root_node: Node3D) -> void:
    # Keep authored architecture sharp nearby, but stop submitting distant facade
    # meshes to the renderer. Collision proxies remain active for gameplay safety.
    var mesh_nodes := root_node.find_children("*", "MeshInstance3D", true, false)
    if root_node is MeshInstance3D:
        mesh_nodes.push_front(root_node)
    for mesh_node in mesh_nodes:
        var mesh_instance := mesh_node as MeshInstance3D
        if mesh_instance == null:
            continue
        mesh_instance.visibility_range_end = 430.0
        mesh_instance.visibility_range_end_margin = 35.0


func _apply_tree_visibility_lod(root_node: Node3D) -> void:
    # Tree canopies contain many submeshes and transparent leaf cards. Cull them
    # earlier than buildings to protect fill-rate and memory bandwidth on Mali-G52.
    var mesh_nodes := root_node.find_children("*", "MeshInstance3D", true, false)
    if root_node is MeshInstance3D:
        mesh_nodes.push_front(root_node)
    for mesh_node in mesh_nodes:
        var mesh_instance := mesh_node as MeshInstance3D
        if mesh_instance == null:
            continue
        mesh_instance.visibility_range_end = 250.0
        mesh_instance.visibility_range_end_margin = 28.0


func _build_imported_district_building(pos: Vector3, angle: float, asset_path: String, node_name: String, target_height: float) -> Node3D:
    var packed := load(asset_path) as PackedScene
    if packed == null:
        push_warning("District GLB unavailable: " + asset_path)
        return null
    var instance := packed.instantiate() as Node3D
    if instance == null:
        push_warning("District GLB root is invalid: " + asset_path)
        return null
    # Apply the same physically based glass, metal, masonry and plaster tuning
    # used by the rest of the city to waterfront and landmark GLBs as well.
    _refine_imported_building_materials(instance)
    var local_bounds := _get_local_mesh_bounds(instance)
    if local_bounds.size.y < 0.1 or local_bounds.size.x < 0.1 or local_bounds.size.z < 0.1:
        push_warning("District GLB has invalid bounds: " + asset_path + " " + str(local_bounds))
        instance.free()
        return null
    var building := Node3D.new()
    building.name = node_name
    building.add_child(instance)
    var uniform_scale := _building_lot_scale(local_bounds, target_height, 20.0, angle)
    building.scale = Vector3.ONE * uniform_scale
    building.rotation.y = angle
    building.position = pos + Vector3(0.0, TERRAIN_TOP_Y - local_bounds.position.y * uniform_scale, 0.0)
    var collision_body := StaticBody3D.new()
    collision_body.name = "DistrictBuildingCollision"
    var collision := CollisionShape3D.new()
    var collision_box := BoxShape3D.new()
    collision_box.size = local_bounds.size
    collision.shape = collision_box
    collision.position = local_bounds.position + local_bounds.size * 0.5
    collision_body.add_child(collision)
    building.add_child(collision_body)
    _apply_building_visibility_lod(building)
    add_child(building)
    return building


func _build_ruined_district() -> void:
    # A dedicated post-disaster block on the west side. The same scanned shell
    # is reused at two scales; warehouse and fuel station add different silhouettes.
    var ruin_assets := [
        ["res://assets/ruins/ruined_apartment_shell.glb", "RuinedDistrictBuilding_Shell_A", 22.0],
        ["res://assets/ruins/ruined_apartment_shell.glb", "RuinedDistrictBuilding_Shell_B", 18.5],
        ["res://assets/ruins/abandoned_warehouse.glb", "RuinedDistrictBuilding_Warehouse", 13.5],
        ["res://assets/ruins/abandoned_fuel_station.glb", "RuinedDistrictBuilding_FuelStation", 8.5]
    ]
    var positions := [
        Vector3(-158.0, 0.0, -82.0),
        Vector3(-158.0, 0.0, -28.0),
        Vector3(-158.0, 0.0, 28.0),
        Vector3(-158.0, 0.0, 84.0)
    ]
    var placed: Array[Node3D] = []
    var hanging_vine_scene := load("res://assets/ruins/long_hanging_vine.glb") as PackedScene
    var creeping_ivy_scene := load("res://assets/ruins/creeping_ivy.glb") as PackedScene
    for index in range(ruin_assets.size()):
        var entry: Array = ruin_assets[index]
        var building := _build_imported_district_building(positions[index], PI * 0.5, str(entry[0]), str(entry[1]), float(entry[2]))
        if building == null:
            continue
        placed.append(building)
        var building_bounds := _get_local_mesh_bounds(building)
        if hanging_vine_scene != null:
            var vine_probe := hanging_vine_scene.instantiate() as Node3D
            if vine_probe != null:
                var vine_height := _get_local_mesh_bounds(vine_probe).size.y * 1.35
                vine_probe.free()
                for vine_index in range(3):
                    var vine := hanging_vine_scene.instantiate() as Node3D
                    if vine == null:
                        continue
                    vine.name = "RuinsVine_%02d_%02d" % [index, vine_index]
                    vine.scale = Vector3.ONE * 1.35
                    vine.rotation.y = PI * 0.5
                    var z_offset := (float(vine_index) - 1.0) * 5.8
                    vine.position = building.position + Vector3(building_bounds.size.x * 0.5 + 0.16, building_bounds.size.y - vine_height, z_offset)
                    add_child(vine)
        if creeping_ivy_scene != null:
            for patch_index in range(5):
                var patch := creeping_ivy_scene.instantiate() as Node3D
                if patch == null:
                    continue
                patch.name = "RuinsGroundIvy_%02d_%02d" % [index, patch_index]
                patch.scale = Vector3.ONE * 2.5
                patch.rotation.y = float(patch_index) * 0.9
                var z_offset := (float(patch_index) - 2.0) * 3.2
                patch.position = building.position + Vector3(building_bounds.size.x * 0.5 + 1.0, 0.015, z_offset)
                add_child(patch)

    var rubble_scene := load("res://assets/ruins/large_rubble_heap.glb") as PackedScene
    if rubble_scene != null:
        var rubble_positions := [
            Vector3(-145.0, 0.0, -112.0),
            Vector3(-145.0, 0.0, -52.0),
            Vector3(-145.0, 0.0, 8.0),
            Vector3(-145.0, 0.0, 68.0)
        ]
        for index in range(rubble_positions.size()):
            var rubble := rubble_scene.instantiate() as Node3D
            if rubble == null:
                continue
            rubble.name = "RuinsRubble_%02d" % index
            rubble.scale = Vector3.ONE * (0.78 + float(index % 2) * 0.16)
            rubble.rotation.y = float(index) * 0.71
            rubble.position = rubble_positions[index] + Vector3(0.0, TERRAIN_TOP_Y, 0.0)
            add_child(rubble)

    # Add a second layer of broken concrete facade, exposed floor slabs and
    # window remnants around the scanned shells.
    for index in range(positions.size()):
        _build_ruin_facade_details(positions[index], index, float(ruin_assets[index][2]))

    # A denser tree belt grows through the ruined street edges and rubble field.
    var ruin_tree_positions := [
        Vector3(-190.0, 0.0, -118.0), Vector3(-190.0, 0.0, -78.0),
        Vector3(-190.0, 0.0, -38.0), Vector3(-190.0, 0.0, 2.0),
        Vector3(-190.0, 0.0, 42.0), Vector3(-190.0, 0.0, 82.0),
        Vector3(-190.0, 0.0, 122.0),
        Vector3(-130.0, 0.0, -118.0), Vector3(-130.0, 0.0, -78.0),
        Vector3(-130.0, 0.0, -38.0), Vector3(-130.0, 0.0, 42.0),
        Vector3(-130.0, 0.0, 82.0), Vector3(-130.0, 0.0, 122.0),
        Vector3(-160.0, 0.0, -100.0), Vector3(-160.0, 0.0, -64.0),
        Vector3(-160.0, 0.0, -28.0), Vector3(-160.0, 0.0, 8.0),
        Vector3(-160.0, 0.0, 44.0), Vector3(-160.0, 0.0, 80.0)
    ]
    for index in range(ruin_tree_positions.size()):
        _build_tree(ruin_tree_positions[index], 1.75, index + 2)


func _build_ruin_facade_details(origin: Vector3, building_index: int, target_height: float) -> void:
    var facade_root := Node3D.new()
    facade_root.name = "RuinsFacadeDetail_%02d" % building_index
    facade_root.position = origin + Vector3(0.0, TERRAIN_TOP_Y, 0.0)
    facade_root.rotation.y = PI * 0.5
    add_child(facade_root)

    var concrete := StandardMaterial3D.new()
    concrete.albedo_color = [Color(0.34, 0.35, 0.32), Color(0.40, 0.39, 0.35), Color(0.29, 0.32, 0.31)][building_index % 3]
    concrete.roughness = 0.96
    concrete.normal_enabled = true
    concrete.normal_texture = facade_noise_texture
    concrete.normal_scale = 0.16
    var dark_glass := StandardMaterial3D.new()
    dark_glass.albedo_color = Color(0.045, 0.075, 0.082)
    dark_glass.roughness = 0.42
    dark_glass.metallic = 0.12
    var rust := StandardMaterial3D.new()
    rust.albedo_color = Color(0.22, 0.105, 0.055)
    rust.metallic = 0.58
    rust.roughness = 0.82

    # Batch all facade elements by material: one draw call for concrete,
    # one for broken glazing and one for exposed reinforcement per building.
    var concrete_transforms: Array[Transform3D] = []
    var glass_transforms: Array[Transform3D] = []
    var bar_transforms: Array[Transform3D] = []
    var floors := maxi(3, int(floor(target_height / 3.15)))
    for floor_index in range(floors):
        var floor_y := 0.35 + float(floor_index) * 3.05
        for face_side in [-1.0, 1.0]:
            var face_z: float = float(face_side) * 6.0
            _append_ruin_box_transform(concrete_transforms, Vector3(0.0, floor_y, face_z * 0.90), Vector3(13.0, 0.28, 1.05))
            for pier_x in [-5.45, -1.85, 1.85, 5.45]:
                _append_ruin_box_transform(concrete_transforms, Vector3(pier_x, floor_y + 1.48, face_z), Vector3(0.42, 2.55, 0.34))
            _append_ruin_box_transform(concrete_transforms, Vector3(0.0, floor_y + 2.78, face_z), Vector3(6.7, 0.34, 0.38))
            _append_ruin_box_transform(concrete_transforms, Vector3(0.0, floor_y + 0.22, face_z), Vector3(6.7, 0.28, 0.42))
            if (floor_index + building_index + int(face_side)) % 3 != 0:
                _append_ruin_box_transform(glass_transforms, Vector3(-0.02, floor_y + 1.48, face_z - face_side * 0.20), Vector3(2.55, 1.85, 0.08))

    for bar_index in range(7):
        var bar_height := rng.randf_range(0.9, 2.2)
        var bar_tilt := deg_to_rad(rng.randf_range(-18.0, 18.0))
        var bar_basis := Basis(Vector3.FORWARD, bar_tilt) * Basis.from_scale(Vector3(1.0, bar_height, 1.0))
        bar_transforms.append(Transform3D(bar_basis, Vector3(-5.6 + float(bar_index) * 1.8, target_height + 0.65, 5.8)))

    _add_ruin_mesh_batch(facade_root, "ConcreteFacadeBatch", BoxMesh.new(), concrete_transforms, concrete)
    _add_ruin_mesh_batch(facade_root, "BrokenGlazingBatch", BoxMesh.new(), glass_transforms, dark_glass)
    var rebar_mesh := CylinderMesh.new()
    rebar_mesh.top_radius = 0.035
    rebar_mesh.bottom_radius = 0.035
    rebar_mesh.height = 1.0
    rebar_mesh.radial_segments = 6
    _add_ruin_mesh_batch(facade_root, "ExposedRebarBatch", rebar_mesh, bar_transforms, rust)


func _append_ruin_box_transform(transforms: Array[Transform3D], position: Vector3, size: Vector3) -> void:
    transforms.append(Transform3D(Basis.from_scale(size), position))


func _add_ruin_mesh_batch(parent: Node3D, node_name: String, mesh: Mesh, transforms: Array[Transform3D], material: Material) -> void:
    if transforms.is_empty():
        return
    var multimesh := MultiMesh.new()
    multimesh.transform_format = MultiMesh.TRANSFORM_3D
    multimesh.mesh = mesh
    multimesh.instance_count = transforms.size()
    for index in range(transforms.size()):
        multimesh.set_instance_transform(index, transforms[index])
    var instance := MultiMeshInstance3D.new()
    instance.name = node_name
    instance.multimesh = multimesh
    instance.material_override = material
    parent.add_child(instance)

func _build_waterfront_district() -> void:
    # Water lies beyond the east edge of the city; the quay and promenade
    # connect three distinct modern residential blocks to the shoreline.
    var water := MeshInstance3D.new()
    water.name = "WaterfrontSea"
    var water_mesh := PlaneMesh.new()
    water_mesh.size = Vector2(180.0, city_radius * 2.6)
    water_mesh.subdivide_width = 40
    water_mesh.subdivide_depth = 96
    water.mesh = water_mesh
    var water_shader := Shader.new()
    water_shader.code = """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 deep_color : source_color = vec3(0.025, 0.115, 0.16);
uniform vec3 reflected_sky_color : source_color = vec3(0.34, 0.48, 0.55);
uniform float wave_amplitude = 0.075;
void vertex() {
    float wave_a = sin(VERTEX.x * 0.045 + TIME * 0.72);
    float wave_b = sin(VERTEX.z * 0.022 - TIME * 0.46);
    float wave_c = sin((VERTEX.x + VERTEX.z) * 0.018 + TIME * 0.31);
    VERTEX.y += (wave_a * 0.45 + wave_b * 0.40 + wave_c * 0.15) * wave_amplitude;
}
void fragment() {
    float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
    float fresnel = pow(1.0 - facing, 3.0);
    ALBEDO = mix(deep_color, reflected_sky_color, fresnel * 0.42);
    METALLIC = 0.18;
    ROUGHNESS = mix(0.24, 0.075, fresnel);
    SPECULAR = 0.72;
}
"""
    var water_material := ShaderMaterial.new()
    water_material.shader = water_shader
    water.material_override = water_material
    water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    water.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    water.position = Vector3(351.0, -0.085, 0.0)
    add_child(water)

    var promenade := MeshInstance3D.new()
    promenade.name = "WaterfrontPromenade"
    var promenade_mesh := BoxMesh.new()
    promenade_mesh.size = Vector3(10.0, 0.22, city_radius * 2.25)
    promenade.mesh = promenade_mesh
    promenade.material_override = sidewalk_mat
    promenade.position = Vector3(255.0, -0.035, 0.0)
    add_child(promenade)

    var seawall := MeshInstance3D.new()
    seawall.name = "WaterfrontSeawall"
    var seawall_mesh := BoxMesh.new()
    seawall_mesh.size = Vector3(1.2, 2.2, city_radius * 2.25)
    seawall.mesh = seawall_mesh
    seawall.material_override = trim_mat
    seawall.position = Vector3(261.0, -1.25, 0.0)
    add_child(seawall)

    var waterfront_assets := [
        ["res://assets/waterfront/apartment_block.glb", "WaterfrontBuilding_ApartmentBlock", 22.0],
        ["res://assets/waterfront/korean_apartment_tower.glb", "WaterfrontBuilding_Tower", 34.0],
        ["res://assets/waterfront/mixed_tenant_block.glb", "WaterfrontBuilding_MixedTenant", 24.0]
    ]
    var positions := [
        Vector3(232.0, 0.0, -62.0),
        Vector3(232.0, 0.0, 0.0),
        Vector3(232.0, 0.0, 62.0)
    ]
    for index in range(waterfront_assets.size()):
        var entry: Array = waterfront_assets[index]
        _build_imported_district_building(positions[index], PI * 0.5, str(entry[0]), str(entry[1]), float(entry[2]))

    # Fill the residential skyline with secondary mid-rise blocks while keeping
    # the three authored landmark buildings as the district's visual anchors.
    var infill_assets := [
        ["res://assets/waterfront/apartment_block.glb", "WaterfrontResidentialInfill_A", 16.0],
        ["res://assets/waterfront/mixed_tenant_block.glb", "WaterfrontResidentialInfill_B", 18.0],
        ["res://assets/waterfront/apartment_block.glb", "WaterfrontResidentialInfill_C", 15.0],
        ["res://assets/waterfront/mixed_tenant_block.glb", "WaterfrontResidentialInfill_D", 17.0]
    ]
    var infill_positions := [
        Vector3(207.0, 0.0, -105.0), Vector3(207.0, 0.0, -35.0),
        Vector3(207.0, 0.0, 35.0), Vector3(207.0, 0.0, 105.0)
    ]
    for index in range(infill_assets.size()):
        var entry: Array = infill_assets[index]
        _build_imported_district_building(infill_positions[index], PI * 0.5, str(entry[0]), str(entry[1]), float(entry[2]))

    # Keep one continuous planting row along the outer promenade. The
    # removed inner row at x=227 intersected apartment footprints at x=207
    # and x=232, hiding facades and obstructing the building approach.
    for index in range(19):
        _build_tree(Vector3(251.0, 0.0, -144.0 + float(index) * 16.0), 1.42, index + 1)


func _build_imported_office_building(pos: Vector3, angle: float, target_height: float) -> bool:
    var packed := load("res://assets/town_midrise_office.glb") as PackedScene
    if packed == null:
        push_warning("Realistic office GLB unavailable; using procedural building fallback.")
        return false
    var building := Node3D.new()
    building.name = "ImportedGLBOfficeBuilding"
    var instance := packed.instantiate() as Node3D
    if instance == null:
        push_warning("Realistic office GLB root is invalid; using procedural building fallback.")
        building.free()
        return false
    building.add_child(instance)
    var local_bounds := _get_local_mesh_bounds(instance)
    if local_bounds.size.y < 2.0:
        push_warning("Normalized office GLB has invalid local bounds: " + str(local_bounds))
        building.free()
        return false
    var uniform_scale := _building_lot_scale(local_bounds, target_height, 20.0, angle)
    building.scale = Vector3.ONE * uniform_scale
    building.rotation.y = angle
    building.position = pos + Vector3(0.0, TERRAIN_TOP_Y - local_bounds.position.y * uniform_scale, 0.0)
    # Match the imported mesh bounds with a single low-cost collision volume so
    # the expanded outer districts cannot be walked or driven through.
    var collision_body := StaticBody3D.new()
    collision_body.name = "ImportedBuildingCollision"
    var collision := CollisionShape3D.new()
    var collision_box := BoxShape3D.new()
    collision_box.size = local_bounds.size
    collision.shape = collision_box
    collision.position = local_bounds.position + local_bounds.size * 0.5
    collision_body.add_child(collision)
    building.add_child(collision_body)
    _apply_building_visibility_lod(building)
    add_child(building)
    return true


func _build_imported_city_building(pos: Vector3, angle: float, asset_name: String, target_height: float, instance_label: String = "") -> bool:
    var asset_path := "res://assets/%s.glb" % asset_name if asset_name.begins_with("waterfront/") else "res://assets/city_buildings/%s.glb" % asset_name
    var packed := load(asset_path) as PackedScene
    if packed == null:
        push_warning("Textured city building unavailable: " + asset_path)
        return false
    var instance := packed.instantiate() as Node3D
    if instance == null:
        push_warning("Textured city building root is invalid: " + asset_path)
        return false
    var local_bounds := _get_local_mesh_bounds(instance)
    if local_bounds.size.y < 0.1 or local_bounds.size.x < 0.1 or local_bounds.size.z < 0.1:
        push_warning("Textured city building has invalid normalized bounds: " + str(local_bounds))
        instance.free()
        return false
    _refine_imported_building_materials(instance)
    var building := Node3D.new()
    building.name = "ImportedCityBuilding_" + (instance_label if not instance_label.is_empty() else asset_name.replace("/", "_").replace("-", "_"))
    building.add_child(instance)
    var uniform_scale := _building_lot_scale(local_bounds, target_height, 20.0, angle)
    building.scale = Vector3.ONE * uniform_scale
    building.rotation.y = angle
    building.position = pos + Vector3(0.0, TERRAIN_TOP_Y - local_bounds.position.y * uniform_scale, 0.0)
    # Every imported city landmark receives a matching low-cost collision proxy.
    # Keep the proxy in the building's local space so the parent scale and
    # rotation transform the visual mesh and collision volume identically.
    var collision_body := StaticBody3D.new()
    collision_body.name = "ImportedBuildingCollision"
    var collision := CollisionShape3D.new()
    var collision_box := BoxShape3D.new()
    collision_box.size = local_bounds.size
    collision.shape = collision_box
    collision.position = local_bounds.position + local_bounds.size * 0.5
    collision_body.add_child(collision)
    building.add_child(collision_body)
    _apply_building_visibility_lod(building)
    add_child(building)
    return true


func _is_reserved_district_area(position: Vector3) -> bool:
    # Keep authored neighbourhoods and landmarks on their own parcels. These
    # exclusion envelopes prevent generic radial lots from intruding into them.
    var residential_delta := Vector2(position.x - 165.0, position.z - 220.0)
    if absf(residential_delta.x) < 52.0 and absf(residential_delta.y) < 112.0:
        return true
    var industrial_centres := [Vector2(-70.0, 358.0), Vector2(-100.0, 360.0), Vector2(-130.0, 350.0)]
    for centre in industrial_centres:
        if Vector2(position.x, position.z).distance_to(centre) < 28.0:
            return true
    # The western ruin strip and eastern waterfront have dedicated layouts.
    if position.x < -138.0 and absf(position.z) < 112.0:
        return true
    if position.x > 190.0 and absf(position.z) < 160.0:
        return true
    return false


func _is_near_enterable_landmark(position: Vector3, clearance: float) -> bool:
    var landmark_origins := [
        Vector3(64.7, 0.0, -26.8),
        Vector3(-55.45, 0.0, 42.84),
        Vector3(-9.14, 0.0, -69.4),
        Vector3(122.0, 0.0, 122.0),
        Vector3(-122.0, 0.0, -122.0)
    ]
    for landmark_origin in landmark_origins:
        if Vector2(position.x - landmark_origin.x, position.z - landmark_origin.z).length() < clearance:
            return true
    return false


func _building_lot_scale(bounds: AABB, target_height: float, max_footprint: float, angle: float = 0.0) -> float:
    # Constrain the rotated world-space footprint, not just the unrotated GLB
    # dimensions. This prevents long facades from crossing sidewalks or lots.
    var height_scale := target_height / maxf(bounds.size.y, 0.1)
    var c := absf(cos(angle))
    var s := absf(sin(angle))
    var projected_x := c * bounds.size.x + s * bounds.size.z
    var projected_z := s * bounds.size.x + c * bounds.size.z
    var horizontal_extent := maxf(projected_x, projected_z)
    var footprint_scale := max_footprint / maxf(horizontal_extent, 0.1)
    return minf(height_scale, footprint_scale)


func _refine_imported_building_materials(root_node: Node3D) -> void:
    var mesh_nodes := root_node.find_children("*", "MeshInstance3D", true, false)
    if root_node is MeshInstance3D:
        mesh_nodes.push_front(root_node)
    for node in mesh_nodes:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance == null or mesh_instance.mesh == null:
            continue
        mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
        mesh_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
        mesh_instance.extra_cull_margin = 0.25
        for surface_index in range(mesh_instance.mesh.get_surface_count()):
            var source := mesh_instance.get_active_material(surface_index) as StandardMaterial3D
            if source == null:
                continue
            var refined := source.duplicate(true) as StandardMaterial3D
            if refined == null:
                continue
            var label := (source.resource_name + " " + mesh_instance.name).to_lower()
            if label.contains("glass") or label.contains("window"):
                refined.metallic = minf(refined.metallic, 0.22)
                refined.roughness = minf(refined.roughness, 0.24)
                refined.clearcoat_enabled = true
                refined.clearcoat = 0.35
            elif label.contains("metal") or label.contains("steel") or label.contains("aluminium"):
                refined.metallic = maxf(refined.metallic, 0.58)
                refined.roughness = clampf(refined.roughness, 0.28, 0.52)
            elif label.contains("brick") or label.contains("concrete") or label.contains("stone") or label.contains("plaster"):
                refined.metallic = 0.0
                refined.roughness = maxf(refined.roughness, 0.82)
            else:
                refined.metallic = minf(refined.metallic, 0.12)
                refined.roughness = maxf(refined.roughness, 0.68)
            mesh_instance.set_surface_override_material(surface_index, refined)


func _build_realistic_building_fallback(pos: Vector3, district: int, angle: float) -> void:
    # Procedural box architecture is now the last-resort path only. Retry
    # several authored, textured GLB buildings before allowing a primitive shell.
    # Keep the skyline coherent by district: the inner rings use commercial
    # architecture while outer neighbourhoods use detached houses and low-rise
    # residential buildings. This avoids random villas appearing between towers.
    var authored_candidates: Array[String]
    if district <= 1:
        authored_candidates = [
            "office_building",
            "mixed_use_building",
            "tokyo_grid_tower",
            "tokyo_rounded_corner",
            "waterfront/mixed_tenant_block",
            "waterfront/apartment_block"
        ]
    else:
        authored_candidates = [
            "houses/family-house",
            "houses/modern-house",
            "houses/stone-cottage",
            "houses/bungalow",
            "houses/townhouses",
            "houses/mediterranean-villa",
            "residential_house",
            "waterfront/apartment_block"
        ]
    var start_index := rng.randi_range(0, authored_candidates.size() - 1)
    for offset in range(authored_candidates.size()):
        var candidate: String = authored_candidates[posmod(start_index + offset, authored_candidates.size())]
        var is_house := candidate.begins_with("houses/") or candidate == "residential_house"
        var target_height := rng.randf_range(7.5, 12.5) if is_house else rng.randf_range(15.0, 30.0)
        if candidate == "waterfront/apartment_block" or candidate == "waterfront/mixed_tenant_block":
            target_height = rng.randf_range(16.0, 24.0) if district > 1 else rng.randf_range(22.0, 34.0)
        if _build_imported_city_building(pos, angle, candidate, target_height):
            return
    # Preserve a playable fallback if an asset is genuinely missing at runtime.
    _build_building(pos, district, angle)


func _build_building(pos: Vector3, district: int, angle: float) -> void:
    var height := rng.randf_range(15.0, 29.0) if district == 0 else (rng.randf_range(8.0, 18.0) if district == 1 else rng.randf_range(5.0, 11.0))
    var width := rng.randf_range(10.0, 14.0)
    var depth := rng.randf_range(10.0, 16.0)

    # The imported office asset remains available in the project, but is not
    # placed as a landmark until its source pivot/transform is corrected upstream.

    var palettes := [
        [Color(0.40, 0.43, 0.44), Color(0.48, 0.47, 0.43), Color(0.34, 0.39, 0.42)],
        [Color(0.66, 0.59, 0.48), Color(0.49, 0.52, 0.51), Color(0.58, 0.55, 0.49)],
        [Color(0.72, 0.66, 0.55), Color(0.61, 0.57, 0.50), Color(0.49, 0.51, 0.49)]
    ]
    var facade := StandardMaterial3D.new()
    facade.albedo_color = palettes[district][rng.randi_range(0, 2)]
    # Keep facade color clean: the previous high-contrast noise albedo read as
    # large dirty blotches at gameplay distance. District palettes provide variation.
    facade.albedo_texture = facade_albedo_texture
    facade.uv1_triplanar = true
    facade.uv1_scale = Vector3(0.62, 0.62, 0.62)
    facade.roughness = 0.86
    facade.normal_enabled = true
    facade.normal_texture = facade_noise_texture
    facade.normal_scale = 0.22

    var building := StaticBody3D.new()
    building.name = "DetailedProceduralBuilding"
    building.position = pos + Vector3(0.0, height * 0.5 + TERRAIN_TOP_Y, 0.0)
    building.rotation.y = angle + rng.randf_range(-0.035, 0.035)
    var shell := MeshInstance3D.new()
    shell.name = "BuildingShell"
    var shell_mesh := BoxMesh.new()
    shell_mesh.size = Vector3(width, height, depth)
    shell.mesh = shell_mesh
    shell.material_override = facade
    building.add_child(shell)
    var collision := CollisionShape3D.new()
    var collision_shape := BoxShape3D.new()
    collision_shape.size = Vector3(width, height, depth)
    collision.shape = collision_shape
    building.add_child(collision)
    add_child(building)
    _add_facade_windows(building, width, height, depth)
    _add_facade_architecture(building, width, height, depth, district)
    _add_roof_details(building, width, height, depth)
    if district >= 2:
        _add_residential_roof_and_entry(building, width, height, depth, facade)
    _apply_building_visibility_lod(building)


func _add_residential_roof_and_entry(parent: Node3D, width: float, height: float, depth: float, facade: StandardMaterial3D) -> void:
    # Low-rise blocks receive a pitched roof, visible eaves, a defined entrance
    # and ground-floor shop/home glazing instead of ending as flat rectangular boxes.
    var roof_material := StandardMaterial3D.new()
    roof_material.albedo_color = Color(0.24, 0.19, 0.16) if rng.randf() < 0.55 else Color(0.34, 0.29, 0.23)
    roof_material.roughness = 0.94
    var eaves_material := StandardMaterial3D.new()
    eaves_material.albedo_color = facade.albedo_color.darkened(0.18)
    eaves_material.roughness = 0.9

    var roof_half_width := width * 0.29
    var roof_rise := clampf(width * 0.16, 1.0, 1.8)
    for side in [-1.0, 1.0]:
        var roof := MeshInstance3D.new()
        roof.name = "PitchedRoof_%s" % str(side)
        var roof_mesh := BoxMesh.new()
        roof_mesh.size = Vector3(width * 0.62, 0.20, depth + 0.55)
        roof.mesh = roof_mesh
        roof.position = Vector3(side * roof_half_width, height * 0.5 + roof_rise * 0.5, 0.0)
        roof.rotation.z = -side * atan2(roof_rise, roof_half_width * 2.0)
        roof.material_override = roof_material
        parent.add_child(roof)

    var fascia := MeshInstance3D.new()
    var fascia_mesh := BoxMesh.new()
    fascia_mesh.size = Vector3(width + 0.28, 0.22, 0.18)
    fascia.mesh = fascia_mesh
    fascia.position = Vector3(0.0, height * 0.5 + 0.10, depth * 0.5 + 0.04)
    fascia.material_override = eaves_material
    parent.add_child(fascia)

    var entrance_mat := StandardMaterial3D.new()
    entrance_mat.albedo_color = Color(0.19, 0.13, 0.095)
    entrance_mat.roughness = 0.76
    var entrance := MeshInstance3D.new()
    entrance.name = "ResidentialEntranceDoor"
    var entrance_mesh := BoxMesh.new()
    entrance_mesh.size = Vector3(1.05, 2.25, 0.10)
    entrance.mesh = entrance_mesh
    entrance.position = Vector3(width * 0.22, -height * 0.5 + 1.15, depth * 0.5 + 0.09)
    entrance.material_override = entrance_mat
    parent.add_child(entrance)

    var porch := MeshInstance3D.new()
    porch.name = "ResidentialPorchCanopy"
    var porch_mesh := BoxMesh.new()
    porch_mesh.size = Vector3(2.0, 0.12, 0.95)
    porch.mesh = porch_mesh
    porch.position = Vector3(width * 0.22, -height * 0.5 + 2.35, depth * 0.5 + 0.48)
    porch.material_override = eaves_material
    parent.add_child(porch)


func _add_facade_architecture(parent: Node3D, width: float, height: float, depth: float, district: int) -> void:
    var floor_count := maxi(2, int(height / 3.1))
    var concrete := StandardMaterial3D.new()
    concrete.albedo_color = Color(0.49, 0.51, 0.50)
    concrete.roughness = 0.84
    var dark_metal := StandardMaterial3D.new()
    dark_metal.albedo_color = Color(0.105, 0.14, 0.16)
    dark_metal.metallic = 0.62
    dark_metal.roughness = 0.38

    # Continuous slab edges, corner pilasters and deep window reveals break up flat box silhouettes.
    for floor_index in range(floor_count):
        var y := -height * 0.5 + float(floor_index + 1) * (height / float(floor_count))
        for side in [-1.0, 1.0]:
            var band := MeshInstance3D.new()
            var band_mesh := BoxMesh.new()
            band_mesh.size = Vector3(width + 0.24, 0.13, 0.16)
            band.mesh = band_mesh
            band.position = Vector3(0.0, y, side * (depth * 0.5 + 0.035))
            band.material_override = concrete
            parent.add_child(band)
            var side_band := MeshInstance3D.new()
            var side_mesh := BoxMesh.new()
            side_mesh.size = Vector3(0.16, 0.13, depth + 0.24)
            side_band.mesh = side_mesh
            side_band.position = Vector3(side * (width * 0.5 + 0.035), y, 0.0)
            side_band.material_override = concrete
            parent.add_child(side_band)

    for x_side in [-1.0, 1.0]:
        for z_side in [-1.0, 1.0]:
            var pilaster := MeshInstance3D.new()
            var pilaster_mesh := BoxMesh.new()
            pilaster_mesh.size = Vector3(0.22, height, 0.22)
            pilaster.mesh = pilaster_mesh
            pilaster.position = Vector3(x_side * (width * 0.5 - 0.08), 0.0, z_side * (depth * 0.5 - 0.08))
            pilaster.material_override = dark_metal
            parent.add_child(pilaster)

    # Narrow projecting facade fins catch side light and create real depth between window bays.
    var front_fin_count := maxi(2, int(width / 3.2))
    for fin_index in range(1, front_fin_count):
        var fin_x := -width * 0.5 + width * float(fin_index) / float(front_fin_count)
        for side in [-1.0, 1.0]:
            var fin := MeshInstance3D.new()
            var fin_mesh := BoxMesh.new()
            fin_mesh.size = Vector3(0.13, height * 0.94, 0.20)
            fin.mesh = fin_mesh
            fin.position = Vector3(fin_x, 0.0, side * (depth * 0.5 + 0.035))
            fin.material_override = concrete
            parent.add_child(fin)
    var side_fin_count := maxi(2, int(depth / 3.2))
    for fin_index in range(1, side_fin_count):
        var fin_z := -depth * 0.5 + depth * float(fin_index) / float(side_fin_count)
        for side in [-1.0, 1.0]:
            var fin := MeshInstance3D.new()
            var fin_mesh := BoxMesh.new()
            fin_mesh.size = Vector3(0.20, height * 0.94, 0.13)
            fin.mesh = fin_mesh
            fin.position = Vector3(side * (width * 0.5 + 0.035), 0.0, fin_z)
            fin.material_override = concrete
            parent.add_child(fin)

    # Ground-floor shopfront glazing and a projecting entrance canopy.
    var shop_glass := MeshInstance3D.new()
    var shop_mesh := BoxMesh.new()
    shop_mesh.size = Vector3(width * 0.72, 2.35, 0.08)
    shop_glass.mesh = shop_mesh
    shop_glass.position = Vector3(0.0, -height * 0.5 + 1.55, depth * 0.5 + 0.07)
    shop_glass.material_override = window_mat
    parent.add_child(shop_glass)
    var canopy := MeshInstance3D.new()
    var canopy_mesh := BoxMesh.new()
    canopy_mesh.size = Vector3(width * 0.78, 0.16, 1.05)
    canopy.mesh = canopy_mesh
    canopy.position = Vector3(0.0, -height * 0.5 + 2.85, depth * 0.5 + 0.48)
    canopy.material_override = dark_metal
    parent.add_child(canopy)

    # Recessed residential balconies with slab, top rail and batched vertical balusters.
    if district > 0:
        var balcony_count := maxi(1, int(width / 3.0))
        var balcony_bar_mesh := BoxMesh.new()
        balcony_bar_mesh.size = Vector3(0.045, 0.48, 0.045)
        var balcony_bars := MultiMesh.new()
        balcony_bars.transform_format = MultiMesh.TRANSFORM_3D
        balcony_bars.mesh = balcony_bar_mesh
        var balcony_bar_count := int(ceil(float(floor_count) * 0.5)) * balcony_count * 5
        balcony_bars.instance_count = balcony_bar_count
        var balcony_bar_index := 0
        for floor_index in range(1, floor_count, 2):
            var y := -height * 0.5 + float(floor_index) * (height / float(floor_count)) + 0.48
            for balcony_index in range(balcony_count):
                var x := (float(balcony_index) - float(balcony_count - 1) * 0.5) * (width / float(balcony_count))
                var balcony_width := width / float(balcony_count) * 0.76
                var slab := MeshInstance3D.new()
                var slab_mesh := BoxMesh.new()
                slab_mesh.size = Vector3(balcony_width * 1.03, 0.10, 0.62)
                slab.mesh = slab_mesh
                slab.position = Vector3(x, y, depth * 0.5 + 0.30)
                slab.material_override = concrete
                parent.add_child(slab)
                var rail := MeshInstance3D.new()
                var rail_mesh := BoxMesh.new()
                rail_mesh.size = Vector3(balcony_width, 0.055, 0.055)
                rail.mesh = rail_mesh
                rail.position = Vector3(x, y + 0.52, depth * 0.5 + 0.58)
                rail.material_override = dark_metal
                parent.add_child(rail)
                for bar_index in range(5):
                    var bar_x := x + (float(bar_index) - 2.0) * balcony_width / 5.0
                    var bar_transform := Transform3D(Basis.IDENTITY, Vector3(bar_x, y + 0.27, depth * 0.5 + 0.58))
                    balcony_bars.set_instance_transform(balcony_bar_index, bar_transform)
                    balcony_bar_index += 1
        balcony_bars.instance_count = balcony_bar_index
        var balcony_bar_instance := MultiMeshInstance3D.new()
        balcony_bar_instance.name = "BalconyVerticalBalusters"
        balcony_bar_instance.multimesh = balcony_bars
        balcony_bar_instance.material_override = dark_metal
        parent.add_child(balcony_bar_instance)


func _create_leaf_card_texture() -> Texture2D:
    # A small hand-generated leaf atlas: transparent silhouette, tapered tip,
    # midrib and subtle tonal variation. Alpha scissor keeps mobile overdraw low.
    var image := Image.create(64, 128, false, Image.FORMAT_RGBA8)
    image.fill(Color(0.0, 0.0, 0.0, 0.0))
    for y in range(128):
        var v := (float(y) + 0.5) / 128.0
        var half_width := maxf(0.012, sin(PI * v) * 0.43)
        for x in range(64):
            var u := (float(x) + 0.5) / 64.0
            var lateral := absf(u - 0.5)
            if lateral > half_width:
                continue
            var edge := clampf((half_width - lateral) * 34.0, 0.0, 1.0)
            var vein_distance := absf(u - 0.5)
            var vein := 0.12 if vein_distance < 0.012 else 0.0
            var variation := 0.88 + 0.12 * sin(float(x * 13 + y * 7))
            var green := clampf(0.34 + variation * 0.30 - v * 0.045 + vein, 0.0, 1.0)
            image.set_pixel(x, y, Color(0.045 + green * 0.12, green, 0.025 + green * 0.075, edge))
    return ImageTexture.create_from_image(image)


func _build_tree(tree_pos: Vector3, tree_scale: float, variant: int) -> void:
    # Prefer authored species models: beech, sugar maple and plane tree each
    # carry a distinct branching pattern, trunk and leaf silhouette.
    var tree_model_paths := [
        "res://assets/trees/beech_tree.glb",
        "res://assets/trees/sugar_maple.glb",
        "res://assets/trees/plane_tree.glb",
        "res://assets/polyhaven/tree_small_02.glb"
    ]
    var selected_tree_path: String = tree_model_paths[posmod(variant, tree_model_paths.size())]
    var selected_tree_scene := load(selected_tree_path) as PackedScene
    # Keep the authored species mesh. Normalize every imported surface to a
    # mobile-friendly alpha-scissor material so leaf-card alpha textures remain
    # visible in the Android Compatibility renderer. The previous forced
    # procedural fallback broke the authored-tree regression test.
    if selected_tree_scene != null:
        var imported_root := Node3D.new()
        imported_root.name = "NaturalBroadleafTree"
        imported_root.add_to_group("city_trees")
        imported_root.position = tree_pos + Vector3(0.0, TERRAIN_TOP_Y, 0.0)
        # Poly Haven's scanned Tree Small 02 is already authored at real-world
        # scale; the earlier broadleaf set uses a larger source scale.
        var model_scale := 1.0 if selected_tree_path.contains("polyhaven/tree_small_02") else 0.92
        imported_root.scale = Vector3.ONE * tree_scale * model_scale
        var imported_tree := selected_tree_scene.instantiate() as Node3D
        if imported_tree != null:
            imported_tree.name = "ImportedTreeModel"
            _refine_imported_tree_materials(imported_tree)
            imported_root.add_child(imported_tree)
            # Some mobile exports lose thin alpha-tested leaf cards. Add a
            # bounds-fitted canopy layer to restore a full, natural crown without
            # changing the scanned trunk, branch geometry or source pivot.
            _add_imported_tree_canopy(imported_tree, variant)
            _apply_tree_visibility_lod(imported_root)
            add_child(imported_root)
            return

    # Procedural fallback remains available for offline editor runs without CI assets.
    var root_node := Node3D.new()
    root_node.name = "NaturalBroadleafTree"
    root_node.add_to_group("city_trees")
    root_node.position = tree_pos + Vector3(0.0, TERRAIN_TOP_Y, 0.0)
    root_node.scale = Vector3.ONE * tree_scale
    add_child(root_node)

    var bark := StandardMaterial3D.new()
    bark.albedo_color = Color(0.22, 0.145, 0.085) if variant % 2 == 0 else Color(0.29, 0.19, 0.11)
    bark.roughness = 0.98
    bark.normal_enabled = true
    bark.normal_texture = facade_noise_texture
    bark.normal_scale = 0.34
    var trunk := MeshInstance3D.new()
    var trunk_mesh := CylinderMesh.new()
    trunk_mesh.top_radius = 0.085
    trunk_mesh.bottom_radius = 0.30
    trunk_mesh.height = 4.0
    trunk_mesh.radial_segments = 16
    trunk.mesh = trunk_mesh
    trunk.position.y = 2.0
    trunk.material_override = bark
    root_node.add_child(trunk)

    # Uneven scaffold branches create a branching silhouette rather than a single pole.
    for branch_index in range(9):
        var branch_angle := TAU * float(branch_index) / 9.0 + float(variant) * 0.31
        var branch_height := 1.8 + float(branch_index % 4) * 0.43
        var branch_length := 0.82 + float((branch_index * 3 + variant) % 5) * 0.17
        var start := Vector3(0.0, branch_height, 0.0)
        var end := Vector3(cos(branch_angle) * branch_length, 3.45 + float(branch_index % 3) * 0.35, sin(branch_angle) * branch_length)
        _add_tree_branch(root_node, start, end, 0.15 - float(branch_index % 3) * 0.02, bark)

    var leaf_material := StandardMaterial3D.new()
    var greens := [Color(0.72, 0.88, 0.64), Color(0.62, 0.82, 0.53), Color(0.78, 0.86, 0.57), Color(0.55, 0.76, 0.47)]
    leaf_material.albedo_color = greens[posmod(variant, greens.size())]
    leaf_material.vertex_color_use_as_albedo = true
    leaf_material.albedo_texture = leaf_card_texture
    leaf_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
    leaf_material.alpha_scissor_threshold = 0.42
    leaf_material.cull_mode = BaseMaterial3D.CULL_DISABLED
    leaf_material.roughness = 1.0

    # Individual leaf cards replace the conspicuous smooth sphere clumps.
    # MultiMesh batches the foliage for Android while retaining varied angles.
    var leaf_mesh := PlaneMesh.new()
    leaf_mesh.size = Vector2(0.48, 0.94)
    var leaves := MultiMesh.new()
    leaves.transform_format = MultiMesh.TRANSFORM_3D
    leaves.use_colors = true
    leaves.mesh = leaf_mesh
    leaves.instance_count = 720
    for leaf_index in range(leaves.instance_count):
        var angle := rng.randf_range(0.0, TAU)
        var radial := sqrt(rng.randf()) * 1.62
        var height_offset := rng.randf_range(-0.88, 1.12)
        var leaf_position := Vector3(cos(angle) * radial, 4.62 + height_offset, sin(angle) * radial)
        var yaw := rng.randf_range(0.0, TAU)
        var pitch := rng.randf_range(-0.82, 0.82)
        var roll := rng.randf_range(-0.55, 0.55)
        var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.FORWARD, roll)
        var leaf_scale := rng.randf_range(0.72, 1.24)
        basis = basis.scaled(Vector3(leaf_scale, leaf_scale, leaf_scale))
        leaves.set_instance_transform(leaf_index, Transform3D(basis, leaf_position))
        var leaf_tone := rng.randf_range(0.78, 1.12)
        leaves.set_instance_color(leaf_index, Color(leaf_tone, leaf_tone * rng.randf_range(0.94, 1.04), leaf_tone * 0.82, 1.0))
    var foliage := MultiMeshInstance3D.new()
    foliage.name = "IndividualLeafCards"
    foliage.multimesh = leaves
    foliage.material_override = leaf_material
    root_node.add_child(foliage)

    # Volumetric low-poly foliage lobes soften the leaf-card silhouette at distance.
    var canopy_material := StandardMaterial3D.new()
    canopy_material.albedo_color = Color.WHITE
    canopy_material.vertex_color_use_as_albedo = true
    canopy_material.roughness = 1.0
    var canopy_mesh := SphereMesh.new()
    canopy_mesh.radial_segments = 14
    canopy_mesh.rings = 8
    var canopy_lobes := MultiMesh.new()
    canopy_lobes.transform_format = MultiMesh.TRANSFORM_3D
    canopy_lobes.use_colors = true
    canopy_lobes.mesh = canopy_mesh
    canopy_lobes.instance_count = 0
    for lobe_index in range(canopy_lobes.instance_count):
        var angle := TAU * float(lobe_index) / float(canopy_lobes.instance_count) + rng.randf_range(-0.18, 0.18)
        var radial := rng.randf_range(0.28, 1.42)
        var lobe_position := Vector3(cos(angle) * radial, rng.randf_range(4.12, 5.34), sin(angle) * radial)
        var lobe_scale := Vector3(rng.randf_range(0.48, 0.82), rng.randf_range(0.38, 0.66), rng.randf_range(0.48, 0.82))
        canopy_lobes.set_instance_transform(lobe_index, Transform3D(Basis.from_scale(lobe_scale), lobe_position))
        var canopy_tone := rng.randf_range(0.82, 1.18)
        canopy_lobes.set_instance_color(lobe_index, Color(0.14 * canopy_tone, 0.34 * canopy_tone, 0.075 * canopy_tone, 1.0))
    var canopy_instance := MultiMeshInstance3D.new()
    canopy_instance.name = "VolumetricLeafCanopy"
    canopy_instance.multimesh = canopy_lobes
    canopy_instance.material_override = canopy_material
    root_node.add_child(canopy_instance)
    _apply_tree_visibility_lod(root_node)


func _add_imported_tree_canopy(imported_tree: Node3D, variant: int) -> void:
    var bounds := _get_local_mesh_bounds(imported_tree)
    if bounds.size.y < 2.0 or bounds.size.x < 0.5 or bounds.size.z < 0.5:
        return

    var canopy_radius := clampf(maxf(bounds.size.x, bounds.size.z) * 0.42, 0.90, 2.65)
    var canopy_center_y := bounds.position.y + bounds.size.y * 0.77
    var canopy_half_height := maxf(0.72, bounds.size.y * 0.19)
    var green_palette := [
        Color(0.18, 0.34, 0.13),
        Color(0.22, 0.39, 0.15),
        Color(0.15, 0.30, 0.12),
        Color(0.25, 0.40, 0.17)
    ]

    var leaf_material := StandardMaterial3D.new()
    leaf_material.albedo_color = green_palette[posmod(variant, green_palette.size())]
    leaf_material.vertex_color_use_as_albedo = true
    leaf_material.albedo_texture = leaf_card_texture
    leaf_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
    leaf_material.alpha_scissor_threshold = 0.28
    leaf_material.cull_mode = BaseMaterial3D.CULL_DISABLED
    leaf_material.roughness = 0.96

    var leaf_mesh := PlaneMesh.new()
    leaf_mesh.size = Vector2(0.36, 0.58)
    var leaves := MultiMesh.new()
    leaves.transform_format = MultiMesh.TRANSFORM_3D
    leaves.use_colors = true
    leaves.mesh = leaf_mesh
    leaves.instance_count = 180
    for index in range(leaves.instance_count):
        var angle := rng.randf_range(0.0, TAU)
        var radial := sqrt(rng.randf()) * canopy_radius
        var y := canopy_center_y + rng.randf_range(-canopy_half_height, canopy_half_height)
        var position := Vector3(cos(angle) * radial, y, sin(angle) * radial)
        var yaw := rng.randf_range(0.0, TAU)
        var pitch := rng.randf_range(-0.9, 0.9)
        var roll := rng.randf_range(-0.7, 0.7)
        var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.FORWARD, roll)
        var scale_factor := rng.randf_range(0.72, 1.30)
        basis = basis.scaled(Vector3(scale_factor, scale_factor, scale_factor))
        leaves.set_instance_transform(index, Transform3D(basis, position))
        var tint := rng.randf_range(0.78, 1.12)
        leaves.set_instance_color(index, Color(tint, tint * rng.randf_range(0.94, 1.04), tint * 0.76, 1.0))

    var foliage := MultiMeshInstance3D.new()
    foliage.name = "BoundsFittedLeafCanopy"
    foliage.multimesh = leaves
    foliage.material_override = leaf_material
    foliage.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    imported_tree.add_child(foliage)

    # A small number of smooth, overlapping crown volumes prevents distant
    # foliage from disappearing between individual alpha-tested leaves.
    var crown_material := StandardMaterial3D.new()
    crown_material.albedo_color = green_palette[posmod(variant, green_palette.size())].lightened(0.12)
    crown_material.roughness = 1.0
    crown_material.cull_mode = BaseMaterial3D.CULL_DISABLED
    var crown_mesh := SphereMesh.new()
    crown_mesh.radial_segments = 24
    crown_mesh.rings = 12
    var crowns := MultiMesh.new()
    crowns.transform_format = MultiMesh.TRANSFORM_3D
    crowns.mesh = crown_mesh
    crowns.instance_count = 0
    for index in range(crowns.instance_count):
        var angle := TAU * float(index) / float(crowns.instance_count) + rng.randf_range(-0.2, 0.2)
        var radial := rng.randf_range(0.0, canopy_radius * 0.66)
        var position := Vector3(cos(angle) * radial, canopy_center_y + rng.randf_range(-canopy_half_height * 0.72, canopy_half_height * 0.72), sin(angle) * radial)
        var crown_scale := Vector3(rng.randf_range(0.34, 0.58), rng.randf_range(0.30, 0.48), rng.randf_range(0.34, 0.58))
        crowns.set_instance_transform(index, Transform3D(Basis.from_scale(crown_scale), position))
    var crown_instance := MultiMeshInstance3D.new()
    crown_instance.name = "DistantCanopyFill"
    crown_instance.multimesh = crowns
    crown_instance.material_override = crown_material
    crown_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    imported_tree.add_child(crown_instance)


func _refine_imported_tree_materials(root_node: Node3D) -> void:
    var mesh_nodes := root_node.find_children("*", "MeshInstance3D", true, false)
    if root_node is MeshInstance3D:
        mesh_nodes.push_front(root_node)
    for node in mesh_nodes:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance == null or mesh_instance.mesh == null:
            continue
        for surface_index in range(mesh_instance.mesh.get_surface_count()):
            var source_material := mesh_instance.get_active_material(surface_index) as StandardMaterial3D
            if source_material == null:
                continue
            var material_label := (source_material.resource_name + " " + mesh_instance.name).to_lower()
            var named_foliage := material_label.contains("leaf") or material_label.contains("leaves") or material_label.contains("foliage")
            var alpha_cutout := _texture_has_cutout_alpha(source_material.albedo_texture)
            # Do not force alpha-scissor on bark, branches or opaque trunk surfaces.
            # Some imported GLBs use opaque wood materials; changing their render
            # mode can create unexpected sorting and visibility differences.
            if not named_foliage and not alpha_cutout:
                continue
            var refined := source_material.duplicate(true) as StandardMaterial3D
            if refined == null:
                continue
            refined.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
            refined.alpha_scissor_threshold = 0.38 if named_foliage else 0.22
            refined.cull_mode = BaseMaterial3D.CULL_DISABLED
            refined.roughness = maxf(refined.roughness, 0.88)
            # Thin alpha-tested foliage creates oversized, noisy shadow patches
            # on mobile renderers. Keep the leaf cards lit by the sun but do not
            # let every card contribute a hard shadow to the road below.
            mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            mesh_instance.set_surface_override_material(surface_index, refined)


func _texture_has_cutout_alpha(texture: Texture2D) -> bool:
    if texture == null:
        return false
    var image := texture.get_image()
    if image == null or image.is_empty() or image.get_format() == Image.FORMAT_RGB8:
        return false
    var width := image.get_width()
    var height := image.get_height()
    if width < 2 or height < 2:
        return false
    # Sparse sampling keeps the one-time import/material pass inexpensive.
    for y in range(0, height, maxi(1, int(height / 12))):
        for x in range(0, width, maxi(1, int(width / 12))):
            if image.get_pixel(x, y).a < 0.92:
                return true
    return false


func _add_tree_branch(parent: Node3D, start: Vector3, finish: Vector3, radius: float, material: Material) -> void:
    var direction := finish - start
    var branch := MeshInstance3D.new()
    var branch_mesh := CylinderMesh.new()
    branch_mesh.top_radius = radius * 0.52
    branch_mesh.bottom_radius = radius
    branch_mesh.height = direction.length()
    branch_mesh.radial_segments = 7
    branch.mesh = branch_mesh
    branch.position = (start + finish) * 0.5
    branch.quaternion = Quaternion(Vector3.UP, direction.normalized())
    branch.material_override = material
    parent.add_child(branch)


func _add_facade_windows(parent: Node3D, width: float, height: float, depth: float) -> void:
    var rows := maxi(1, int(height / 3.2))
    var cols_front := maxi(2, int(width / 2.4))
    var cols_side := maxi(2, int(depth / 2.4))
    var windows := MultiMesh.new()
    windows.transform_format = MultiMesh.TRANSFORM_3D
    windows.use_colors = true
    var pane := BoxMesh.new()
    pane.size = Vector3(1.05, 1.35, 0.10)
    windows.mesh = pane
    var max_windows := rows * (cols_front + cols_side) * 2
    windows.instance_count = max_windows
    var horizontal_frames := MultiMesh.new()
    horizontal_frames.transform_format = MultiMesh.TRANSFORM_3D
    var horizontal_mesh := BoxMesh.new()
    horizontal_mesh.size = Vector3(1.18, 0.055, 0.075)
    horizontal_frames.mesh = horizontal_mesh
    var vertical_frames := MultiMesh.new()
    vertical_frames.transform_format = MultiMesh.TRANSFORM_3D
    var vertical_mesh := BoxMesh.new()
    vertical_mesh.size = Vector3(0.055, 1.48, 0.075)
    vertical_frames.mesh = vertical_mesh
    horizontal_frames.instance_count = max_windows * 2
    vertical_frames.instance_count = max_windows * 2
    var idx := 0
    var h_idx := 0
    var v_idx := 0
    for row in range(rows):
        var y := -height * 0.5 + 2.2 + float(row) * 3.0
        if y > height * 0.5 - 1.0:
            continue
        for col in range(cols_front):
            var x := (float(col) - float(cols_front - 1) * 0.5) * (width / float(cols_front))
            _add_window_set(windows, horizontal_frames, vertical_frames, idx, h_idx, v_idx, Vector3(x, y, depth * 0.5 + 0.055), 0.0)
            idx += 1
            h_idx += 2
            v_idx += 2
            _add_window_set(windows, horizontal_frames, vertical_frames, idx, h_idx, v_idx, Vector3(x, y, -depth * 0.5 - 0.055), PI)
            idx += 1
            h_idx += 2
            v_idx += 2
        for col in range(cols_side):
            var z := (float(col) - float(cols_side - 1) * 0.5) * (depth / float(cols_side))
            _add_window_set(windows, horizontal_frames, vertical_frames, idx, h_idx, v_idx, Vector3(width * 0.5 + 0.055, y, z), PI * 0.5)
            idx += 1
            h_idx += 2
            v_idx += 2
            _add_window_set(windows, horizontal_frames, vertical_frames, idx, h_idx, v_idx, Vector3(-width * 0.5 - 0.055, y, z), -PI * 0.5)
            idx += 1
            h_idx += 2
            v_idx += 2
    windows.instance_count = idx
    horizontal_frames.instance_count = h_idx
    vertical_frames.instance_count = v_idx
    var window_instance := MultiMeshInstance3D.new()
    window_instance.multimesh = windows
    window_instance.material_override = window_mat
    parent.add_child(window_instance)
    var horizontal_instance := MultiMeshInstance3D.new()
    horizontal_instance.name = "WindowHorizontalFrames"
    horizontal_instance.multimesh = horizontal_frames
    horizontal_instance.material_override = window_frame_mat
    parent.add_child(horizontal_instance)
    var vertical_instance := MultiMeshInstance3D.new()
    vertical_instance.name = "WindowVerticalFrames"
    vertical_instance.multimesh = vertical_frames
    vertical_instance.material_override = window_frame_mat
    parent.add_child(vertical_instance)


func _add_window_set(windows: MultiMesh, horizontal: MultiMesh, vertical: MultiMesh, window_index: int, horizontal_index: int, vertical_index: int, position: Vector3, yaw: float) -> void:
    var face_basis := Basis(Vector3.UP, yaw)
    windows.set_instance_transform(window_index, Transform3D(face_basis, position))
    # A restrained mix of cool reflective glazing and occasional warm interiors
    # breaks the repeated single-color window grid without adding draw calls.
    var pane_tint := Color(0.72, 0.82, 0.88)
    if window_index % 11 == 0:
        pane_tint = Color(1.0, 0.78, 0.53)
    elif window_index % 5 == 0:
        pane_tint = Color(0.52, 0.67, 0.76)
    windows.set_instance_color(window_index, pane_tint)
    horizontal.set_instance_transform(horizontal_index, Transform3D(face_basis, position + face_basis * Vector3(0.0, 0.72, 0.0)))
    horizontal.set_instance_transform(horizontal_index + 1, Transform3D(face_basis, position + face_basis * Vector3(0.0, -0.72, 0.0)))
    vertical.set_instance_transform(vertical_index, Transform3D(face_basis, position + face_basis * Vector3(-0.57, 0.0, 0.0)))
    vertical.set_instance_transform(vertical_index + 1, Transform3D(face_basis, position + face_basis * Vector3(0.57, 0.0, 0.0)))

func _add_roof_details(parent: Node3D, width: float, height: float, depth: float) -> void:
    var parapet := MeshInstance3D.new()
    var parapet_mesh := BoxMesh.new()
    parapet_mesh.size = Vector3(width + 0.35, 0.45, depth + 0.35)
    parapet.mesh = parapet_mesh
    parapet.position.y = height * 0.5 + 0.18
    parapet.material_override = trim_mat
    parent.add_child(parapet)

    # Rooftop service equipment and vent stacks break the empty-box roof silhouette.
    var equipment_material := StandardMaterial3D.new()
    equipment_material.albedo_color = Color(0.34, 0.37, 0.37)
    equipment_material.metallic = 0.38
    equipment_material.roughness = 0.72
    for unit_index in range(2):
        var unit := MeshInstance3D.new()
        unit.name = "RooftopHVAC_%02d" % unit_index
        var unit_mesh := BoxMesh.new()
        unit_mesh.size = Vector3(1.45, 0.82, 0.95)
        unit.mesh = unit_mesh
        unit.position = Vector3(-width * 0.22 + float(unit_index) * width * 0.44, height * 0.5 + 0.64, -depth * 0.18)
        unit.material_override = equipment_material
        parent.add_child(unit)
        var grille := MeshInstance3D.new()
        var grille_mesh := BoxMesh.new()
        grille_mesh.size = Vector3(1.05, 0.48, 0.035)
        grille.mesh = grille_mesh
        grille.position = unit.position + Vector3(0.0, 0.0, 0.49)
        grille.material_override = window_frame_mat
        parent.add_child(grille)
    for vent_index in range(3):
        var vent := MeshInstance3D.new()
        var vent_mesh := CylinderMesh.new()
        vent_mesh.top_radius = 0.10
        vent_mesh.bottom_radius = 0.13
        vent_mesh.height = 0.72
        vent_mesh.radial_segments = 10
        vent.mesh = vent_mesh
        vent.position = Vector3(-width * 0.32 + float(vent_index) * width * 0.32, height * 0.5 + 0.58, depth * 0.30)
        vent.material_override = equipment_material
        parent.add_child(vent)

func _park_mesh(mesh: Mesh, position: Vector3, material: Material, node_name: String = "") -> MeshInstance3D:
    var instance := MeshInstance3D.new()
    instance.mesh = mesh
    instance.position = position
    instance.material_override = material
    if not node_name.is_empty():
        instance.name = node_name
    add_child(instance)
    return instance

func _build_park(pos: Vector3, district: int) -> void:
    var park_size := Vector2(17.0, 20.0) if district == 2 else Vector2(13.0, 15.0)
    # A thin grass inset sits directly on the terrain; paths and planting beds are flush.
    var lawn := BoxMesh.new()
    lawn.size = Vector3(park_size.x, 0.12, park_size.y)
    _park_mesh(lawn, pos + Vector3(0.0, -0.09, 0.0), park_mat, "ParkLawn")
    var path_material := StandardMaterial3D.new()
    path_material.albedo_color = Color(0.62, 0.59, 0.52)
    path_material.roughness = 0.94
    var path_x := BoxMesh.new()
    path_x.size = Vector3(1.35, 0.10, park_size.y - 0.6)
    _park_mesh(path_x, pos + Vector3(0.0, -0.075, 0.0), path_material)
    var path_z := BoxMesh.new()
    path_z.size = Vector3(park_size.x - 0.6, 0.10, 1.35)
    _park_mesh(path_z, pos + Vector3(0.0, -0.072, 0.0), path_material)
    # Varied broadleaf trees: tapered trunks, visible limbs and irregular clustered foliage.
    var tree_positions := [
        Vector3(-park_size.x * 0.34, 0.0, -park_size.y * 0.34),
        Vector3(park_size.x * 0.34, 0.0, -park_size.y * 0.34),
        Vector3(-park_size.x * 0.34, 0.0, park_size.y * 0.34),
        Vector3(park_size.x * 0.34, 0.0, park_size.y * 0.34)
    ]
    for tree_index in range(tree_positions.size()):
        _build_tree(pos + tree_positions[tree_index], rng.randf_range(0.82, 1.16), tree_index + district)
    # Low clipped hedges define the planting beds and frame the walking paths.
    for side in [-1.0, 1.0]:
        for row in [-1.0, 1.0]:
            var hedge := BoxMesh.new()
            hedge.size = Vector3(2.8, 0.62, 0.48)
            var hedge_material := StandardMaterial3D.new()
            hedge_material.albedo_color = Color(0.075, 0.19, 0.105)
            hedge_material.roughness = 1.0
            _park_mesh(hedge, pos + Vector3(side * park_size.x * 0.25, 0.25, row * 1.55), hedge_material)
    # Small flower clusters add scale and color without expensive particles.
    for flower_index in range(12):
        var flower := SphereMesh.new()
        flower.radius = 0.11
        flower.height = 0.22
        var flower_material := StandardMaterial3D.new()
        flower_material.albedo_color = [Color(0.78, 0.42, 0.31), Color(0.86, 0.72, 0.39), Color(0.68, 0.62, 0.78)][flower_index % 3]
        var flower_pos := pos + Vector3(
            rng.randf_range(-park_size.x * 0.39, park_size.x * 0.39),
            0.12,
            rng.randf_range(-park_size.y * 0.39, park_size.y * 0.39)
        )
        _park_mesh(flower, flower_pos, flower_material, "ParkFlower")

func _build_central_plaza() -> void:
    # Broad, level pedestrian square with a central green and four separated garden beds.
    _box(self, Vector3(46, 0.16, 46), Vector3(0, -0.07, 0), sidewalk_mat)
    var central_lawn := CylinderMesh.new()
    central_lawn.top_radius = 8.4
    central_lawn.bottom_radius = 8.4
    central_lawn.height = 0.12
    _park_mesh(central_lawn, Vector3(0.0, -0.08, 0.0), park_mat, "PlazaCentralLawn")
    var crossing := BoxMesh.new()
    crossing.size = Vector3(1.7, 0.10, 43.0)
    _park_mesh(crossing, Vector3(0.0, -0.065, 0.0), paving_mat, "PlazaNorthSouthWalk")
    var crossing_two := BoxMesh.new()
    crossing_two.size = Vector3(43.0, 0.10, 1.7)
    _park_mesh(crossing_two, Vector3(0.0, -0.062, 0.0), paving_mat, "PlazaEastWestWalk")
    # Four small gardens leave clear routes between the square and its entrances.
    for angle_index in range(4):
        var angle := TAU * float(angle_index) / 4.0 + PI * 0.25
        _build_park(Vector3(cos(angle) * 15.0, 0.0, sin(angle) * 15.0), 1)
    # A low circular fountain gives the plaza a recognizable focal point.
    var fountain_base := CylinderMesh.new()
    fountain_base.top_radius = 2.1
    fountain_base.bottom_radius = 2.35
    fountain_base.height = 0.42
    var stone_material := StandardMaterial3D.new()
    stone_material.albedo_color = Color(0.53, 0.55, 0.54)
    stone_material.roughness = 0.78
    _park_mesh(fountain_base, Vector3(0.0, 0.22, 0.0), stone_material, "PlazaFountainBasin")

# Restored runtime and bounds helpers removed from the city generator during earlier edits.

# Restored runtime helpers retained from the last complete city-generator revision.
func _build_lighting() -> void:
    sun_light = DirectionalLight3D.new()
    sun_light.rotation_degrees = Vector3(-48, -32, 0)
    sun_light.light_color = Color(1.0, 0.95, 0.87)
    sun_light.light_energy = 1.12
    sun_light.shadow_enabled = true
    sun_light.shadow_opacity = 0.70
    sun_light.directional_shadow_max_distance = 112.0
    sun_light.directional_shadow_blend_splits = true
    sun_light.shadow_bias = 0.055
    sun_light.shadow_normal_bias = 1.25
    add_child(sun_light)
    var env := Environment.new()
    var sky := Sky.new()
    sky_material = ProceduralSkyMaterial.new()
    # Natural daylight gradient with a soft cloud layer; avoid the flat,
    # uniform cyan sky that made the city read like a blockout scene.
    sky_material.sky_top_color = Color(0.095, 0.205, 0.355)
    sky_material.sky_horizon_color = Color(0.62, 0.73, 0.82)
    sky_material.sky_curve = 0.34
    sky_material.sky_cover = _create_cloud_cover_texture()
    sky_material.sky_cover_modulate = Color(0.96, 0.98, 1.0, 0.24)
    sky_material.ground_bottom_color = Color(0.13, 0.15, 0.15)
    sky_material.ground_horizon_color = Color(0.50, 0.56, 0.57)
    sky_material.ground_curve = 0.30
    sky_material.sun_angle_max = 12.0
    sky_material.sun_curve = 0.10
    sky.sky_material = sky_material
    sky.radiance_size = Sky.RADIANCE_SIZE_128
    env.background_mode = Environment.BG_SKY
    env.sky = sky
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.tonemap_exposure = 1.02
    env.tonemap_white = 5.2
    env.adjustment_enabled = true
    env.adjustment_brightness = 1.0
    env.adjustment_contrast = 1.12
    env.adjustment_saturation = 1.06
    env.background_color = Color(0.45, 0.58, 0.69)
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.ambient_light_color = Color(0.57, 0.64, 0.71)
    env.ambient_light_energy = 0.76
    env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
    env.fog_enabled = true
    env.fog_light_color = Color(0.64, 0.71, 0.77)
    env.fog_density = 0.00008
    world_environment = WorldEnvironment.new()
    world_environment.environment = env
    add_child(world_environment)
    _update_day_night()

func _create_cloud_cover_texture() -> Texture2D:
    # Deterministic low-frequency cloud masks generated once at startup.
    # This is a lightweight sky texture, not a costly volumetric cloud system.
    var noise := FastNoiseLite.new()
    noise.seed = seed_value + 991
    noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
    noise.frequency = 0.018
    noise.fractal_octaves = 4
    noise.fractal_gain = 0.48
    var image := Image.create(512, 256, false, Image.FORMAT_RGBA8)
    for y in range(256):
        for x in range(512):
            var sample := noise.get_noise_2d(float(x), float(y))
            var cloud := smoothstep(0.04, 0.48, sample)
            image.set_pixel(x, y, Color(cloud, cloud, cloud, 1.0))
    return ImageTexture.create_from_image(image)


func _build_street_lighting() -> void:
    for index in range(16):
        var angle := TAU * float(index) / 16.0
        var radius := 38.0 if index % 2 == 0 else 92.0
        var pole := Node3D.new()
        pole.name = "StreetLamp_%02d" % index
        pole.position = Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
        add_child(pole)
        var post := MeshInstance3D.new()
        var post_mesh := CylinderMesh.new()
        post_mesh.top_radius = 0.055
        post_mesh.bottom_radius = 0.085
        post_mesh.height = 5.2
        post.mesh = post_mesh
        post.position.y = 2.6
        post.material_override = trim_mat
        pole.add_child(post)
        var arm := MeshInstance3D.new()
        var arm_mesh := BoxMesh.new()
        arm_mesh.size = Vector3(1.15, 0.08, 0.08)
        arm.mesh = arm_mesh
        arm.position = Vector3(0.48, 5.05, 0.0)
        arm.material_override = trim_mat
        pole.add_child(arm)
        var lamp := OmniLight3D.new()
        lamp.position = Vector3(0.92, 4.9, 0.0)
        lamp.light_color = Color(1.0, 0.76, 0.48)
        lamp.light_energy = 0.0
        lamp.omni_range = 13.0
        lamp.shadow_enabled = false
        pole.add_child(lamp)
        street_lights.append(lamp)

func _update_day_night() -> void:
    if sun_light == null or world_environment == null:
        return
    var solar_angle := day_phase * TAU - PI * 0.5
    var daylight := clampf((sin(solar_angle) + 0.12) / 0.82, 0.0, 1.0)
    var warm_factor := 1.0 - clampf(abs(sin(solar_angle)) * 2.5, 0.0, 1.0)
    sun_light.rotation_degrees = Vector3(-sin(solar_angle) * 78.0, -32.0, 0.0)
    sun_light.light_energy = lerpf(0.06, 1.05, daylight)
    sun_light.light_color = Color(1.0, 0.72, 0.52).lerp(Color(1.0, 0.96, 0.88), daylight)
    window_mat.emission_energy_multiplier = lerpf(0.0, 0.85, 1.0 - daylight)
    for lamp in street_lights:
        lamp.light_energy = lerpf(0.0, 1.35, 1.0 - daylight)
    var env: Environment = world_environment.environment
    env.ambient_light_energy = lerpf(0.28, 0.82, daylight)
    env.ambient_light_color = Color(0.12, 0.16, 0.27).lerp(Color(0.58, 0.64, 0.72), daylight)
    env.background_color = Color(0.025, 0.035, 0.09).lerp(Color(0.34, 0.51, 0.70), daylight)
    if sky_material != null:
        sky_material.sky_top_color = Color(0.012, 0.022, 0.055).lerp(Color(0.075, 0.23, 0.49), daylight)
        sky_material.sky_horizon_color = Color(0.035, 0.045, 0.085).lerp(Color(0.52, 0.69, 0.86), daylight)
        sky_material.ground_bottom_color = Color(0.015, 0.018, 0.03).lerp(Color(0.20, 0.22, 0.21), daylight)
        sky_material.ground_horizon_color = Color(0.07, 0.08, 0.12).lerp(Color(0.58, 0.60, 0.57), daylight)
        if warm_factor > 0.0:
            sky_material.sky_horizon_color = sky_material.sky_horizon_color.lerp(Color(0.95, 0.48, 0.30), warm_factor * 0.24)
    if warm_factor > 0.0:
        env.background_color = env.background_color.lerp(Color(0.83, 0.43, 0.25), warm_factor * 0.28)


func _get_world_mesh_bounds(root_node: Node3D) -> AABB:
    # Return a true world-space AABB. Each mesh's global transform already
    # contains the imported root scale/offset, parent rotation and city position.
    # Do not multiply by the root transform a second time.
    root_node.force_update_transform()
    var combined := AABB()
    var has_bounds := false
    var mesh_nodes := root_node.find_children("*", "MeshInstance3D", true, false)
    if root_node is MeshInstance3D:
        mesh_nodes.push_front(root_node)
    for node in mesh_nodes:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance == null or mesh_instance.mesh == null:
            continue
        mesh_instance.force_update_transform()
        var world_transform: Transform3D = mesh_instance.global_transform
        var world_bounds: AABB = mesh_instance.mesh.get_aabb() * world_transform
        combined = world_bounds if not has_bounds else combined.merge(world_bounds)
        has_bounds = true
    return combined

func _get_local_mesh_bounds(root_node: Node3D) -> AABB:
    # Include the imported root transform: glTF-Transform's center operation stores
    # the grounded pivot as a root translation, and placement must compensate for it.
    return _collect_local_mesh_bounds(root_node, root_node, root_node.transform)

func _collect_local_mesh_bounds(node: Node, root_node: Node3D, parent_transform: Transform3D) -> AABB:
    var accumulated := parent_transform
    if node != root_node and node is Node3D:
        accumulated = parent_transform * (node as Node3D).transform
    var combined := AABB()
    var has_bounds := false
    if node is MeshInstance3D:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance.mesh != null:
            var mesh_bounds: AABB = mesh_instance.mesh.get_aabb()
            var min_corner := Vector3(INF, INF, INF)
            var max_corner := Vector3(-INF, -INF, -INF)
            for corner_index in range(8):
                var local_corner := mesh_bounds.position
                local_corner.x += mesh_bounds.size.x if (corner_index & 1) != 0 else 0.0
                local_corner.y += mesh_bounds.size.y if (corner_index & 2) != 0 else 0.0
                local_corner.z += mesh_bounds.size.z if (corner_index & 4) != 0 else 0.0
                var transformed_corner: Vector3 = accumulated * local_corner
                min_corner = min_corner.min(transformed_corner)
                max_corner = max_corner.max(transformed_corner)
            combined = AABB(min_corner, max_corner - min_corner)
            has_bounds = true
    for child in node.get_children():
        var child_bounds := _collect_local_mesh_bounds(child, root_node, accumulated)
        if child_bounds.size.length() > 0.001:
            combined = child_bounds if not has_bounds else combined.merge(child_bounds)
            has_bounds = true
    return combined

func _build_enterable_building() -> void:
    _build_landmark(Vector3(64.7, 0.0, -26.8), "CIVIC HOUSE")
    _build_landmark(Vector3(-55.45, 0.0, 42.84), "MARKET HALL")
    _build_landmark(Vector3(-9.14, 0.0, -69.4), "COMMUNITY HOUSE")
    _build_landmark(Vector3(122.0, 0.0, 122.0), "CLINIC")
    _build_landmark(Vector3(-122.0, 0.0, -122.0), "AUTO WORKSHOP")

func _build_landmark(origin: Vector3, label_text: String) -> void:
    var wall_mat := StandardMaterial3D.new()
    wall_mat.albedo_color = Color(0.66, 0.58, 0.46)
    wall_mat.roughness = 0.88
    var door_mat := StandardMaterial3D.new()
    door_mat.albedo_color = Color(0.22, 0.13, 0.08)
    var building := Node3D.new()
    building.name = label_text.replace(" ", "") + "_Enterable"
    building.position = origin + Vector3(0.0, TERRAIN_TOP_Y, 0.0)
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


func _build_modular_urban_props() -> void:
    # Modular GLB street furniture is instanced, not duplicated as hand-built meshes.
    for index in range(8):
        var bench_angle := TAU * float(index) / 8.0
        var tangent := bench_angle + PI * 0.5
        var plaza_pos := Vector3(cos(bench_angle) * 28.0, 0.02, sin(bench_angle) * 28.0)
        _place_urban_glb("res://assets/urban_modular/street_bench.glb", "PlazaBench_%02d" % index, plaza_pos, tangent, 1.0)
        var bin_pos := Vector3(cos(bench_angle) * 21.5, 0.02, sin(bench_angle) * 21.5)
        _place_urban_glb("res://assets/urban_modular/street_bin.glb", "PlazaBin_%02d" % index, bin_pos, bench_angle, 1.0)

    for index in range(8):
        var shelter_angle := TAU * float(index) / 8.0
        var stop_pos := Vector3(cos(shelter_angle) * 94.0, 0.02, sin(shelter_angle) * 94.0)
        _place_urban_glb("res://assets/urban_modular/bus_shelter.glb", "BusShelter_%02d" % index, stop_pos, shelter_angle + PI * 0.5, 1.0)

    for index in range(12):
        var lamp_angle := TAU * float(index) / 12.0
        var lamp_pos := Vector3(cos(lamp_angle) * 151.0, 0.02, sin(lamp_angle) * 151.0)
        if index % 2 == 0:
            # Six high-detail, CC0 Poly Haven cast-iron lamps become the hero
            # street fixtures; the lightweight modular lamps remain for fill.
            _place_urban_glb("res://assets/polyhaven/street_lamp_01.glb", "PolyHavenStreetLamp_%02d" % index, lamp_pos, lamp_angle, 1.0)
        else:
            _place_urban_glb("res://assets/urban_modular/street_lamp_modular.glb", "ModularLamp_%02d" % index, lamp_pos, lamp_angle, 1.0)

    # Repeated street-level details break up empty pavements and make districts
    # read as inhabited places. Props are decorative GLBs without physics bodies.
    for index in range(24):
        var angle := TAU * (float(index) + 0.25) / 24.0
        var side := 1.0 if index % 2 == 0 else -1.0
        var radius := 43.0 if index % 3 == 0 else (88.0 if index % 3 == 1 else 145.0)
        var utility_pos := Vector3(cos(angle) * radius, 0.02, sin(angle) * radius)
        var tangent := angle + PI * 0.5
        if index % 3 == 0:
            _place_urban_glb("res://assets/urban_modular/utility_cabinet.glb", "UtilityCabinet_%02d" % index, utility_pos, tangent, 1.0)
        elif index % 3 == 1:
            _place_urban_glb("res://assets/urban_modular/street_planter.glb", "StreetPlanter_%02d" % index, utility_pos, tangent, 1.0)
        else:
            _place_urban_glb("res://assets/urban_modular/street_hydrant.glb", "StreetHydrant_%02d" % index, utility_pos, tangent, 1.0)
        if index % 2 == 0:
            var bollard_pos := Vector3(cos(angle) * (radius + side * 2.0), 0.02, sin(angle) * (radius + side * 2.0))
            _place_urban_glb("res://assets/urban_modular/street_bollard.glb", "StreetBollard_%02d" % index, bollard_pos, tangent, 1.0)


func _place_residential_vehicle(path: String, node_name: String, world_pos: Vector3, yaw: float) -> void:
    if not ResourceLoader.exists(path):
        push_warning("Residential parked vehicle missing: " + path)
        return
    var packed := load(path) as PackedScene
    if packed == null:
        push_warning("Residential parked vehicle failed to import: " + path)
        return
    var root := Node3D.new()
    root.name = node_name
    root.position = world_pos + Vector3(0.0, TERRAIN_TOP_Y, 0.0)
    root.rotation.y = yaw
    root.add_to_group("residential_parked_vehicles")
    add_child(root)
    var model := packed.instantiate() as Node3D
    if model == null:
        root.queue_free()
        return
    root.add_child(model)
    var bounds := _get_local_mesh_bounds(model)
    if bounds.size.x < 0.5 or bounds.size.y < 0.4 or bounds.size.z < 1.0:
        root.queue_free()
        return
    var fit := minf(1.95 / bounds.size.x, minf(1.62 / bounds.size.y, 4.55 / bounds.size.z))
    model.scale = Vector3.ONE * fit
    model.position = Vector3(-bounds.get_center().x * fit, -bounds.position.y * fit, -bounds.get_center().z * fit)
    for mesh_node in model.find_children("*", "MeshInstance3D", true, false):
        var mesh_instance := mesh_node as MeshInstance3D
        if mesh_instance != null:
            mesh_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
            mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _place_urban_glb(path: String, node_name: String, world_pos: Vector3, yaw: float, uniform_scale: float) -> void:
    if not ResourceLoader.exists(path):
        push_warning("Urban GLB asset missing: " + path)
        return
    var packed := load(path) as PackedScene
    if packed == null:
        push_error("Urban GLB did not import as PackedScene: " + path)
        return
    var instance := packed.instantiate() as Node3D
    if instance == null:
        push_error("Urban GLB root is not Node3D: " + path)
        return
    instance.name = node_name
    instance.position = world_pos
    instance.rotation.y = yaw
    instance.scale = Vector3.ONE * uniform_scale
    add_child(instance)

