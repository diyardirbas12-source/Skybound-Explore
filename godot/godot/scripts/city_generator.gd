extends Node3D

signal world_ready
## Deterministic city generator with grounded GLB architecture, layered streets and mobile-friendly scenery.

# Expanded radial city footprint: 920 m across, with authored outer districts.
# Current generation instantiates the city at startup; sector streaming remains future work.
@export var city_radius: float = 460.0
@export var ring_radii: Array[float] = [90.0]
@export_range(4, 16, 1) var radial_roads: int = 8
@export var seed_value: int = 73421
@export_range(120.0, 3600.0, 30.0) var full_day_seconds: float = 900.0
@export_range(0.0, 1.0, 0.01) var starting_day_phase: float = 0.32

var day_phase: float = 0.0
@export_range(0.05, 0.25, 0.01) var environment_update_interval: float = 0.10
var environment_update_accumulator: float = 0.0
var sun_light: DirectionalLight3D
var world_environment: WorldEnvironment
var sky_material: PhysicalSkyMaterial

var rng := RandomNumberGenerator.new()
const TERRAIN_TOP_Y := -0.15
var street_lights: Array[OmniLight3D] = []
# World-space bounds of authored districts, landmarks and standalone buildings.
# Every generated road/lamp placement is checked against these parcels first.
var registered_structure_bounds: Array[Dictionary] = []
# Non-building assemblies (waterfront/promenade and sidewalk kits) are road
# exclusions, but they must not block a building intentionally placed on them.
var registered_road_only_bounds: Array[Dictionary] = []
var authored_road_layout: Array[Dictionary] = []
var authored_street_lamp_positions: Array[Vector3] = []

func _ready() -> void:
    rng.seed = seed_value
    day_phase = starting_day_phase

    # Stage expensive world construction across rendered frames. Building the
    # whole 920 m city in one _ready() call can starve Android's UI thread and
    # trigger the OS watchdog before the first frame is presented.
    print("WORLD_INIT_STAGE: terrain")
    await _build_ground()
    await get_tree().process_frame

    print("WORLD_INIT_STAGE: authored_districts")
    await _build_vinish_city_districts()
    await get_tree().process_frame

    print("WORLD_INIT_STAGE: landmarks")
    await _build_enterable_building()
    _build_central_plaza()
    await _build_modular_urban_props()
    await get_tree().process_frame

    # Build roads only after every authored district and building has registered
    # its real transformed bounds. Road tiles that touch occupied parcels are skipped.
    print("WORLD_INIT_STAGE: ring_roads")
    await _build_ring_roads()
    await get_tree().process_frame

    print("WORLD_INIT_STAGE: radial_roads")
    await _build_radial_roads()
    await get_tree().process_frame

    _build_ring_sidewalks()
    _build_road_surface_details()

    print("WORLD_INIT_STAGE: lighting_and_props")
    _build_lighting()
    _build_street_lighting()
    _install_runtime_world_systems()
    print("WORLD_INIT_COMPLETE")
    world_ready.emit()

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

func _build_ground() -> void:
    const TERRAIN_TILE_PATH := "res://assets/terrain/flat_terrain_tile.glb"
    const TILE_SIZE := 10.0
    const CHUNK_TILES := 10
    var terrain_parts := _load_glb_mesh_parts(TERRAIN_TILE_PATH)
    if terrain_parts.is_empty():
        push_error("Mandatory authored terrain tile produced no mesh parts.")
        return
    var terrain_bounds := _get_glb_parts_bounds(terrain_parts)
    if terrain_bounds.size.x < 9.9 or terrain_bounds.size.z < 9.9 or terrain_bounds.size.y < 0.1:
        push_error("Authored terrain GLB bounds do not match its declared 10 m tile: " + str(terrain_bounds))
        return
    # Create the collision floor before yielding while visual terrain is
    # generated. Otherwise the player falls through the world during startup.
    var ground_body := StaticBody3D.new()
    ground_body.name = "AuthoredTerrainGroundCollision"
    var ground_collision := CollisionShape3D.new()
    ground_collision.name = "CollisionShape3D"
    var ground_shape := BoxShape3D.new()
    ground_shape.size = Vector3(city_radius * 2.0, 0.8, city_radius * 2.0)
    ground_collision.shape = ground_shape
    ground_body.position = Vector3(0.0, TERRAIN_TOP_Y - 0.4, 0.0)
    ground_body.add_child(ground_collision)
    add_child(ground_body)

    var tiles_per_side := int(ceil(city_radius * 2.0 / TILE_SIZE))
    var chunks_per_side := int(ceil(float(tiles_per_side) / float(CHUNK_TILES)))
    for chunk_x in range(chunks_per_side):
        for chunk_z in range(chunks_per_side):
            var batches: Dictionary = {}
            for local_x in range(CHUNK_TILES):
                var tile_x := chunk_x * CHUNK_TILES + local_x
                if tile_x >= tiles_per_side:
                    continue
                for local_z in range(CHUNK_TILES):
                    var tile_z := chunk_z * CHUNK_TILES + local_z
                    if tile_z >= tiles_per_side:
                        continue
                    var center_x := -city_radius + TILE_SIZE * 0.5 + float(tile_x) * TILE_SIZE
                    var center_z := -city_radius + TILE_SIZE * 0.5 + float(tile_z) * TILE_SIZE
                    var translation := Vector3(
                        center_x - terrain_bounds.get_center().x,
                        TERRAIN_TOP_Y - terrain_bounds.end.y,
                        center_z - terrain_bounds.get_center().z
                    )
                    _append_glb_mesh_parts(terrain_parts, Transform3D(Basis.IDENTITY, translation), batches)
            _flush_glb_mesh_batches(batches, "AuthoredTerrainGround_%02d_%02d" % [chunk_x, chunk_z])
            # Yield after each 100 m terrain chunk so Android can render and
            # process input instead of monopolising the main thread.
            await get_tree().process_frame

    # Collision was installed before terrain generation to keep the player grounded.


func _get_glb_parts_bounds(parts: Array[Dictionary]) -> AABB:
    var combined := AABB()
    var found := false
    for part in parts:
        var mesh := part["mesh"] as Mesh
        if mesh == null:
            continue
        var part_transform: Transform3D = part["transform"]
        var part_bounds: AABB = mesh.get_aabb() * part_transform
        if not found:
            combined = part_bounds
            found = true
        else:
            combined = combined.merge(part_bounds)
    return combined


func _collect_glb_mesh_parts(node: Node, parent_transform: Transform3D, parts: Array[Dictionary]) -> void:
    var node_transform := parent_transform
    if node is Node3D:
        node_transform = parent_transform * (node as Node3D).transform
    if node is MeshInstance3D:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance.mesh != null:
            parts.append({
                "mesh": mesh_instance.mesh,
                "material": mesh_instance.material_override,
                "transform": node_transform
            })
    for child in node.get_children():
        _collect_glb_mesh_parts(child, node_transform, parts)


func _load_packed_scene_threaded(asset_path: String) -> PackedScene:
    var cached := ResourceLoader.get_cached_ref(asset_path) as PackedScene
    if cached != null:
        return cached

    var request_error := ResourceLoader.load_threaded_request(asset_path, "PackedScene", false)
    if request_error != OK:
        var initial_status := ResourceLoader.load_threaded_get_status(asset_path)
        if initial_status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
            push_error("Threaded GLB load could not be started: " + asset_path + " error=" + str(request_error))
            return null

    for waited_frames in range(1800):
        var status := ResourceLoader.load_threaded_get_status(asset_path)
        if status == ResourceLoader.THREAD_LOAD_LOADED:
            var loaded_resource := ResourceLoader.load_threaded_get(asset_path)
            var packed := loaded_resource as PackedScene
            if packed == null:
                push_error("Threaded GLB load did not return a PackedScene: " + asset_path)
            return packed
        if status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
            push_error("Threaded GLB load failed: " + asset_path + " status=" + str(status))
            return null
        await get_tree().process_frame
    push_error("Threaded GLB load timed out after 1800 frames: " + asset_path)
    return null


func _get_local_mesh_bounds_yielding(root_node: Node3D) -> AABB:
    var combined := AABB()
    var found := false
    var visited := 0
    var stack: Array[Dictionary] = [{
        "node": root_node,
        "transform": root_node.transform
    }]

    while not stack.is_empty():
        var entry: Dictionary = stack.pop_back()
        var node: Node = entry["node"]
        var current_transform: Transform3D = entry["transform"]
        if node is MeshInstance3D:
            var mesh_instance := node as MeshInstance3D
            if mesh_instance.mesh != null:
                var transformed_bounds: AABB = mesh_instance.mesh.get_aabb() * current_transform
                combined = transformed_bounds if not found else combined.merge(transformed_bounds)
                found = true

        for child in node.get_children():
            var child_transform := current_transform
            if child is Node3D:
                child_transform = current_transform * (child as Node3D).transform
            stack.append({"node": child, "transform": child_transform})

        visited += 1
        if visited % 96 == 0:
            await get_tree().process_frame

    return combined if found else AABB()


func _get_world_mesh_bounds_yielding(root_node: Node3D) -> AABB:
    root_node.force_update_transform()
    var combined := AABB()
    var found := false
    var visited := 0
    var stack: Array[Dictionary] = [{
        "node": root_node,
        "transform": root_node.global_transform
    }]

    while not stack.is_empty():
        var entry: Dictionary = stack.pop_back()
        var node: Node = entry["node"]
        var current_transform: Transform3D = entry["transform"]
        if node is MeshInstance3D:
            var mesh_instance := node as MeshInstance3D
            if mesh_instance.mesh != null:
                var world_bounds: AABB = mesh_instance.mesh.get_aabb() * current_transform
                combined = world_bounds if not found else combined.merge(world_bounds)
                found = true

        for child in node.get_children():
            var child_transform := current_transform
            if child is Node3D:
                child_transform = current_transform * (child as Node3D).transform
            stack.append({"node": child, "transform": child_transform})

        visited += 1
        if visited % 96 == 0:
            await get_tree().process_frame

    return combined if found else AABB()


func _load_glb_mesh_parts(asset_path: String) -> Array[Dictionary]:
    var packed := load(asset_path) as PackedScene
    if packed == null:
        push_error("Mandatory authored GLB failed to load: " + asset_path)
        return []
    var root := packed.instantiate()
    if root == null:
        push_error("Mandatory authored GLB failed to instantiate: " + asset_path)
        return []
    var parts: Array[Dictionary] = []
    _collect_glb_mesh_parts(root, Transform3D.IDENTITY, parts)
    root.free()
    if parts.is_empty():
        push_error("Mandatory authored GLB contains no MeshInstance3D: " + asset_path)
    return parts


func _append_glb_mesh_parts(parts: Array[Dictionary], placement: Transform3D, batches: Dictionary) -> void:
    for part in parts:
        var mesh := part["mesh"] as Mesh
        var material := part["material"] as Material
        var material_id := material.get_instance_id() if material != null else 0
        var key := "%d:%d" % [mesh.get_instance_id(), material_id]
        if not batches.has(key):
            batches[key] = {"mesh": mesh, "material": material, "transforms": []}
        var entry: Dictionary = batches[key]
        var transforms: Array = entry["transforms"]
        var part_transform: Transform3D = part["transform"]
        transforms.append(placement * part_transform)
        entry["transforms"] = transforms
        batches[key] = entry


func _flush_glb_mesh_batches(batches: Dictionary, root_name: String) -> void:
    var batch_index := 0
    for key in batches.keys():
        var entry: Dictionary = batches[key]
        var transforms: Array = entry["transforms"]
        var multimesh := MultiMesh.new()
        multimesh.transform_format = MultiMesh.TRANSFORM_3D
        multimesh.mesh = entry["mesh"] as Mesh
        multimesh.instance_count = transforms.size()
        for index in range(transforms.size()):
            var instance_transform: Transform3D = transforms[index]
            multimesh.set_instance_transform(index, instance_transform)
        var instance := MultiMeshInstance3D.new()
        instance.name = "%s_%03d" % [root_name, batch_index]
        instance.multimesh = multimesh
        var material := entry["material"] as Material
        if material != null:
            instance.material_override = material
        add_child(instance)
        batch_index += 1
    if batch_index == 0:
        push_error("No authored GLB meshes were batched for " + root_name)


func _road_tile_transform(position: Vector3, yaw: float, length_m: float, width_scale: float) -> Transform3D:
    var scale := Vector3(length_m / 16.0, 1.0, width_scale)
    return Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(scale), position)



func _build_ring_roads() -> void:
    const ROAD_PATH := "res://assets/roads/four_lane_city_road.glb"
    var road_parts := _load_glb_mesh_parts(ROAD_PATH)
    if road_parts.is_empty():
        return
    var batches: Dictionary = {}
    for ring_index in range(ring_radii.size()):
        var radius: float = ring_radii[ring_index]
        var segment_count := maxi(12, int(round(TAU * radius / 8.0)))
        var segment_length := TAU * radius / float(segment_count)
        for segment_index in range(segment_count):
            var angle := TAU * (float(segment_index) + 0.5) / float(segment_count)
            var position := Vector3(cos(angle) * radius, TERRAIN_TOP_Y + 0.018, sin(angle) * radius)
            var yaw := angle - PI * 0.5
            var clearance := 8.0
            if not is_city_position_clear(position, clearance):
                continue
            authored_road_layout.append({"kind": "ring", "position": position, "clearance": clearance})
            _append_glb_mesh_parts(road_parts, _road_tile_transform(position, yaw, segment_length, 1.0), batches)
            if segment_index % 16 == 15:
                await get_tree().process_frame
    _flush_glb_mesh_batches(batches, "AuthoredGLBRingRoad")


func _build_ring_sidewalks() -> void:
    # The road GLB includes authored concrete gutters; no primitive sidewalk
    # meshes are generated alongside it.
    pass


func _build_radial_roads() -> void:
    const ROAD_PATH := "res://assets/roads/four_lane_city_road.glb"
    const JUNCTION_PATH := "res://assets/roads/scramble_crossing_junction.glb"
    var road_parts := _load_glb_mesh_parts(ROAD_PATH)
    var junction_parts := _load_glb_mesh_parts(JUNCTION_PATH)
    if road_parts.is_empty() or junction_parts.is_empty():
        return
    var road_batches: Dictionary = {}
    var junction_batches: Dictionary = {}
    var tile_count := maxi(1, int(ceil(city_radius * 2.0 / 8.0)))
    var tile_length := city_radius * 2.0 / float(tile_count)
    # Each axis is emitted once as a full diameter. Iterating all four compass
    # directions here would stamp the same GLB road over itself twice, causing
    # z-fighting and visibly doubled lane markings.
    var unique_axes := maxi(1, int(floor(float(radial_roads) * 0.5)))
    for axis_index in range(unique_axes):
        var angle := TAU * float(axis_index) / float(radial_roads)
        var yaw := angle - PI * 0.5
        var park_exit_distance: float = 42.0 / maxf(absf(sin(angle)), absf(cos(angle)))
        for tile_index in range(tile_count):
            var distance := -city_radius + (float(tile_index) + 0.5) * tile_length
            if absf(distance) < park_exit_distance:
                continue
            var position := Vector3(sin(angle) * distance, TERRAIN_TOP_Y + 0.018, cos(angle) * distance)
            var clearance := 8.0
            if not is_city_position_clear(position, clearance):
                continue
            authored_road_layout.append({"kind": "radial", "position": position, "clearance": clearance})
            _append_glb_mesh_parts(road_parts, _road_tile_transform(position, yaw, tile_length, 1.0), road_batches)
            if tile_index % 24 == 23:
                await get_tree().process_frame
        for radius in ring_radii:
            for direction_sign in [-1.0, 1.0]:
                var junction_position := Vector3(
                    sin(angle) * radius * float(direction_sign),
                    TERRAIN_TOP_Y + 0.028,
                    cos(angle) * radius * float(direction_sign)
                )
                var junction_clearance := 12.0
                if not is_city_position_clear(junction_position, junction_clearance):
                    continue
                authored_road_layout.append({"kind": "junction", "position": junction_position, "clearance": junction_clearance})
                var junction_yaw := yaw if direction_sign > 0.0 else yaw + PI
                var junction_transform := Transform3D(Basis(Vector3.UP, junction_yaw), junction_position)
                _append_glb_mesh_parts(junction_parts, junction_transform, junction_batches)
    _flush_glb_mesh_batches(road_batches, "AuthoredGLBRadialRoad")
    _flush_glb_mesh_batches(junction_batches, "AuthoredGLBRoadJunction")


func _build_road_surface_details() -> void:
    # Lane paint, gutters and junction markings are part of the authored road GLBs.
    pass


func _build_vinish_city_districts() -> void:
    # Four complete Vinish.Dev districts replace the old scattered procedural
    # building belts. Each imported scene is centered, grounded and uniformly
    # fitted to its own city block without changing project or mobile settings.
    var districts: Array[Dictionary] = [
        {"name": "NewYorkMidtown", "path": "res://assets/city_scenes/new_york_midtown_avenue.glb", "position": Vector3(-230.0, 0.0, -230.0), "yaw": 0.0, "footprint": 300.0, "height": 268.64},
        {"name": "NewYorkBrownstones", "path": "res://assets/city_scenes/new_york_brownstone_street.glb", "position": Vector3(-230.0, 0.0, 230.0), "yaw": PI * 0.5, "footprint": 300.0, "height": 31.76},
        {"name": "ParisBoulevard", "path": "res://assets/city_scenes/paris_boulevard_and_arch.glb", "position": Vector3(230.0, 0.0, -230.0), "yaw": 0.0, "footprint": 300.0, "height": 54.60},
        {"name": "DubaiMarina", "path": "res://assets/city_scenes/dubai_marina.glb", "position": Vector3(230.0, 0.0, 230.0), "yaw": 0.0, "footprint": 300.0, "height": 252.0}
    ]
    var imported_building_total := 0
    var imported_mesh_total := 0
    var signature_tower_marked := false
    for district_data in districts:
        var asset_path: String = district_data["path"]
        var packed := await _load_packed_scene_threaded(asset_path)
        if packed == null:
            push_error("Required Vinish.Dev city district GLB failed to load: " + asset_path)
            return
        var instance := packed.instantiate()
        if not instance is Node3D:
            push_error("Vinish.Dev city district root must be Node3D: " + asset_path)
            instance.free()
            return
        var district := instance as Node3D
        var local_bounds := await _get_local_mesh_bounds_yielding(district)
        if local_bounds.size.x < 1.0 or local_bounds.size.y < 1.0 or local_bounds.size.z < 1.0:
            push_error("Vinish.Dev city district has invalid or empty mesh bounds: " + asset_path + " " + str(local_bounds))
            district.free()
            return

        var yaw: float = float(district_data["yaw"])
        var footprint: float = float(district_data["footprint"])
        var target_height: float = float(district_data["height"])
        var uniform_scale := _building_lot_scale(local_bounds, target_height, footprint, yaw)
        if not is_finite(uniform_scale) or uniform_scale <= 0.0001:
            push_error("Vinish.Dev city district produced an invalid fit scale: " + asset_path)
            district.free()
            return

        # Rotate the source bounds around its own center, then place its lowest
        # vertex on the existing terrain plane. This prevents buried streets,
        # floating houses and clipped skyline geometry caused by assumed pivots.
        var rotated_center := Basis(Vector3.UP, yaw) * Vector3(local_bounds.get_center().x, 0.0, local_bounds.get_center().z)
        var target_position: Vector3 = district_data["position"]
        district.name = "VinishDistrict_" + str(district_data["name"])
        district.scale = Vector3.ONE * uniform_scale
        district.rotation.y = yaw
        district.position = Vector3(
            target_position.x - rotated_center.x * uniform_scale,
            TERRAIN_TOP_Y - local_bounds.position.y * uniform_scale,
            target_position.z - rotated_center.z * uniform_scale
        )
        district.add_to_group("vinish_city_districts")
        add_child(district)
        var district_world_bounds := await _get_world_mesh_bounds_yielding(district)
        if not _register_structure_bounds_from_aabb(district, district_world_bounds, true, 2.0):
            district.queue_free()
            return

        var mesh_nodes := district.find_children("*", "MeshInstance3D", true, false)
        if district is MeshInstance3D:
            mesh_nodes.push_front(district)
        if mesh_nodes.is_empty():
            push_error("Vinish.Dev city district imported without renderable meshes: " + asset_path)
            return
        for mesh_index in range(mesh_nodes.size()):
            var mesh_instance := mesh_nodes[mesh_index] as MeshInstance3D
            if mesh_instance != null and mesh_instance.mesh != null:
                imported_mesh_total += 1
                mesh_instance.visibility_range_end = 340.0 if OS.has_feature("mobile") else 520.0
                mesh_instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
            if mesh_index % 96 == 95:
                await get_tree().process_frame

        # Count authored building objects by their source names. The broad name
        # patterns cover the four source libraries' distinct naming conventions.
        var district_nodes := district.find_children("*", "Node3D", true, false)
        for node_index in range(district_nodes.size()):
            var node := district_nodes[node_index] as Node3D
            if node == null:
                continue
            var lower_name := node.name.to_lower()
            # Match the source's documented building instances, excluding rooftop
            # water towers, street props, cars and other non-building meshes.
            var is_building := (
                lower_name.contains("limestone_building")
                or lower_name.contains("brick_building")
                or lower_name.contains("row_house")
                or lower_name.contains("corner_deli_building")
                or lower_name.contains("limestone_block")
                or ((lower_name.contains("tower") or lower_name.contains("skyscraper")) and not lower_name.contains("water_tower"))
            )
            if is_building:
                node.add_to_group("city_buildings")
                imported_building_total += 1
                if not signature_tower_marked and (lower_name.contains("tower") or lower_name.contains("skyscraper")):
                    node.add_to_group("city_signature_tower")
                    # Runtime groups are not a durable identifier after a
                    # hierarchy is packed into a streaming PackedScene. Keep a
                    # lightweight named marker child so the landmark remains
                    # discoverable without renaming or modifying the source GLB.
                    var landmark_marker := Node.new()
                    landmark_marker.name = "CitySignatureTowerLandmark"
                    node.add_child(landmark_marker)
                    signature_tower_marked = true
            if node_index % 96 == 95:
                await get_tree().process_frame

        print("VINISH_DISTRICT_FITTED: %s source_bounds=%s scale=%.5f world_position=%s meshes=%d" % [
            district.name, local_bounds, uniform_scale, district.position, mesh_nodes.size()
        ])
        # Load one authored district per frame. The four source GLBs remain
        # unchanged; only their instantiation is staggered to reduce startup
        # spikes on memory-constrained Android devices.
        await get_tree().process_frame

    if imported_building_total < 430:
        push_error("Vinish city districts are not sufficiently dense: expected at least 430 authored building nodes, found %d." % imported_building_total)
        return
    if imported_mesh_total < 430:
        push_error("Vinish city districts are missing authored mesh density: expected at least 430 renderable meshes, found %d." % imported_mesh_total)
        return
    if not signature_tower_marked:
        push_error("Vinish city districts do not contain a named skyline tower landmark.")
        return
    print("VINISH_CITY_DISTRICTS_LOADED: %d authored building nodes and %d renderable meshes across four fitted districts." % [imported_building_total, imported_mesh_total])

    # Keep dedicated gameplay landmarks outside the four imported city blocks.
    await _build_ruined_district()
    await _build_waterfront_district()
    await _build_industrial_district()


func _build_district_blocks() -> void:
    # The 84 m square authored park reaches 59.4 m at its corners; keep the first building belt outside it.
    var radii := [72.0, 120.0, 180.0]
    for ring_index in range(radii.size()):
        var base_radius: float = radii[ring_index]
        # The inner belts use deliberately fewer lots: the previous 48/72-slot
        # rings placed buildings closer together than their own footprints.
        # These counts leave room for real streets, setbacks and sidewalks.
        var count := 18 if ring_index == 0 else (30 if ring_index == 1 else 42)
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
                    _skip_missing_authored_building(block_position, ring_index, angle)
            elif ring_index == 0 and i == 7:
                if not _build_imported_city_building(block_position, angle, "skyscraper", 42.0):
                    _skip_missing_authored_building(block_position, ring_index, angle)
            elif ring_index == 0 and i == 12:
                if not _build_imported_city_building(block_position, angle, "tokyo_highrise_grid_facade_tower", 68.0):
                    _skip_missing_authored_building(block_position, ring_index, angle)
            elif ring_index == 1 and i % 6 == 2:
                # Use authored residential GLBs inside the walkable city too;
                # previously these assets appeared only at the distant waterfront.
                var residential_asset := "waterfront/apartment_block" if i % 12 == 2 else "houses/townhouses"
                if not _build_imported_city_building(block_position, angle, residential_asset, 14.0):
                    _skip_missing_authored_building(block_position, ring_index, angle)
            elif ring_index == 1 and i % 9 == 5:
                if not _build_imported_city_building(block_position, angle, "office_building", 15.0):
                    _skip_missing_authored_building(block_position, ring_index, angle)
            elif ring_index == 2 and i % 18 == 4:
                if not _build_imported_city_building(block_position, angle, "waterfront/korean_apartment_tower", 18.0):
                    _skip_missing_authored_building(block_position, ring_index, angle)
            elif ring_index == 2 and i % 18 == 11:
                if not _build_imported_city_building(block_position, angle, "mixed_use_building", 12.0):
                    _skip_missing_authored_building(block_position, ring_index, angle)
            elif rng.randf() < (0.06 if ring_index == 2 else 0.025):
                _build_park(block_position, ring_index)
            else:
                # Ordinary blocks are placed only from authored, textured GLB architecture.
                var architecture_cycle: Array[String] = [
                    "office_building", "mixed_use_building", "skyscraper",
                    "tokyo_highrise_grid_facade_tower", "houses/modern-house",
                    "houses/townhouses", "houses/family-house"
                ]
                var residential_cycle: Array[String] = [
                    "houses/family-house", "houses/modern-house",
                    "houses/stone-cottage", "houses/bungalow",
                    "houses/townhouses", "houses/mediterranean-villa",
                    "residential_house"
                ]
                var asset := architecture_cycle[rng.randi_range(0, architecture_cycle.size() - 1)]
                var target_height := rng.randf_range(24.0, 42.0) if ring_index == 0 else rng.randf_range(10.0, 20.0)
                if asset == "tokyo_highrise_grid_facade_tower":
                    target_height = rng.randf_range(58.0, 82.0)
                if ring_index >= 1 and rng.randf() < 0.68:
                    asset = residential_cycle[rng.randi_range(0, residential_cycle.size() - 1)]
                    if asset.begins_with("houses/") or asset == "residential_house":
                        target_height = rng.randf_range(8.5, 12.5)
                if not _build_imported_city_building(block_position, angle, asset, target_height):
                    _skip_missing_authored_building(block_position, ring_index, angle)
    _build_ruined_district()
    _build_waterfront_district()
    _build_outer_districts()
    _build_residential_street()
    _build_industrial_district()


func _build_outer_districts() -> void:
    # Five staggered belts replace the previous sparse three-ring layout.
    # Their radial spacing leaves room for the authored ring roads and building setbacks.
    var outer_radii: Array[float] = [240.0, 280.0, 335.0, 375.0, 425.0]
    var block_counts: Array[int] = [60, 68, 80, 88, 100]
    var asset_cycle: Array[String] = [
        "office_building", "mixed_use_building", "skyscraper",
        "tokyo_highrise_grid_facade_tower"
    ]
    var residential_chances: Array[float] = [0.88, 0.78, 0.58, 0.36, 0.18]
    for ring_index in range(outer_radii.size()):
        var base_radius: float = outer_radii[ring_index]
        var block_count: int = block_counts[ring_index]
        for block_index in range(block_count):
            # Half-step offsets alternate between belts, preventing repeated radial rows.
            var stagger := 0.5 if ring_index % 2 == 0 else 1.0
            var angle := TAU * (float(block_index) + stagger) / float(block_count)
            var sector_angle := fposmod(angle, TAU / float(radial_roads))
            if sector_angle < 0.13 or sector_angle > TAU / float(radial_roads) - 0.13:
                continue
            # The radial-road clearance above and explicit reserved-district
            # bounds below are sufficient; do not discard whole east/west city sectors.
            var radius := base_radius + rng.randf_range(-1.2, 1.2)
            var position := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
            if _is_reserved_district_area(position):
                continue
            var asset_name: String = asset_cycle[(block_index + ring_index) % asset_cycle.size()]
            var target_height: float = [24.0, 30.0, 38.0, 50.0, 64.0][ring_index] + rng.randf_range(-3.0, 7.0)
            var placed := false
            # A guaranteed signature tower anchors the business skyline and
            # ensures the newly downloaded Tokyo asset is visibly represented.
            if ring_index == 2 and block_index == 23:
                placed = _build_imported_city_building(
                    position, angle, "tokyo_highrise_grid_facade_tower", 76.0,
                    "SkylineSignatureTower"
                )
            elif rng.randf() < residential_chances[ring_index]:
                if ring_index <= 1:
                    var house_cycle: Array[String] = [
                        "houses/family-house", "houses/modern-house", "houses/stone-cottage",
                        "houses/bungalow", "houses/townhouses", "houses/mediterranean-villa"
                    ]
                    var house_asset: String = house_cycle[posmod(block_index + ring_index * 2, house_cycle.size())]
                    placed = _build_imported_city_building(position, angle, house_asset, rng.randf_range(9.0, 13.0))
                else:
                    var apartment_cycle: Array[String] = [
                        "waterfront/apartment_block", "waterfront/korean_apartment_tower",
                        "waterfront/mixed_tenant_block"
                    ]
                    var apartment_asset: String = apartment_cycle[posmod(block_index + ring_index, apartment_cycle.size())]
                    placed = _build_imported_city_building(position, angle, apartment_asset, rng.randf_range(16.0, 28.0))
            else:
                if ring_index >= 2 and block_index % 7 == 0:
                    asset_name = "tokyo_highrise_grid_facade_tower"
                    target_height = rng.randf_range(58.0, 82.0)
                placed = _build_imported_city_building(position, angle, asset_name, target_height)
            if not placed:
                # Fail closed: never leave a silent empty lot when a required building was selected.
                _skip_missing_authored_building(position, ring_index + 3, angle)



func _build_residential_street() -> void:
    const ROAD_PATH := "res://assets/roads/four_lane_city_road.glb"
    var road_parts := _load_glb_mesh_parts(ROAD_PATH)
    if road_parts.is_empty():
        return
    var street_center_x := 165.0
    var street_center_z := 220.0
    var road_batches: Dictionary = {}
    var segment_count := 21
    var segment_length := 164.0 / float(segment_count)
    for segment_index in range(segment_count):
        var z_position := street_center_z - 82.0 + (float(segment_index) + 0.5) * segment_length
        var placement := _road_tile_transform(
            Vector3(street_center_x, TERRAIN_TOP_Y + 0.018, z_position),
            -PI * 0.5,
            segment_length,
            0.72
        )
        _append_glb_mesh_parts(road_parts, placement, road_batches)
    _flush_glb_mesh_batches(road_batches, "AuthoredGLBResidentialRoad")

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
                push_error("Residential street could not place a mandatory authored house GLB at index %d." % house_index)
            _build_tree(Vector3(house_x + side * 12.0, 0.0, z_position - 8.0), 0.78, house_index + 3)
            if house_index in [0, 2, 5, 7]:
                var parked_path := "res://assets/vehicles/sedan.glb" if house_index % 2 == 0 else "res://assets/vehicles/suv.glb"
                _place_residential_vehicle(parked_path, "ResidentialParkedCar_%02d" % house_index, Vector3(street_center_x + side * 16.0, 0.0, z_position), PI * 0.5 if side < 0.0 else -PI * 0.5)
            house_index += 1

func _build_industrial_district() -> void:
    # Compact industrial quarter. Every building is a required authored GLB;
    # a missing asset is a hard scene error, never a procedural shell fallback.
    var industrial_sites: Array[Dictionary] = [
        {"position": Vector3(-70.0, 0.0, 415.0), "asset": "res://assets/ruins/abandoned_warehouse.glb", "name": "IndustrialWarehouse_A", "height": 15.0},
        {"position": Vector3(-105.0, 0.0, 415.0), "asset": "res://assets/ruins/abandoned_warehouse.glb", "name": "IndustrialWarehouse_B", "height": 12.5},
        {"position": Vector3(-140.0, 0.0, 415.0), "asset": "res://assets/ruins/abandoned_fuel_station.glb", "name": "IndustrialServiceDepot", "height": 8.5}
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
            push_error("Mandatory industrial GLB could not be placed: " + str(site["asset"]))
            return
        await get_tree().process_frame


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
        push_error("Required district GLB unavailable: " + asset_path)
        return null
    var instance := packed.instantiate() as Node3D
    if instance == null:
        push_error("Required district GLB root is invalid: " + asset_path)
        return null
    # Apply the same physically based glass, metal, masonry and plaster tuning
    # used by the rest of the city to waterfront and landmark GLBs as well.
    _refine_imported_building_materials(instance)
    var local_bounds := _get_local_mesh_bounds(instance)
    if local_bounds.size.y < 0.1 or local_bounds.size.x < 0.1 or local_bounds.size.z < 0.1:
        push_error("Required district GLB has invalid bounds: " + asset_path + " " + str(local_bounds))
        instance.free()
        return null
    var building := Node3D.new()
    building.name = node_name
    building.add_to_group("city_buildings")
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
    if not _register_structure_bounds(building, true, 2.0):
        building.queue_free()
        return null
    # local_bounds already includes every imported GLB node transform. The
    # placement above therefore puts its lowest mesh vertex exactly on the
    # terrain plane; do not apply a second world-space correction here.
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
    # Place the derelict block on a reserved northern edge parcel, outside all
    # four source-city footprints and clear of the north-south arterial.
    var positions := [
        Vector3(-220.0, 0.0, -445.0),
        Vector3(-190.0, 0.0, -445.0),
        Vector3(-160.0, 0.0, -445.0),
        Vector3(-130.0, 0.0, -445.0)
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
                    await get_tree().process_frame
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
                await get_tree().process_frame
        await get_tree().process_frame

    var rubble_scene := load("res://assets/ruins/large_rubble_heap.glb") as PackedScene
    if rubble_scene != null:
        var rubble_positions := [
            Vector3(-250.0, 0.0, -420.0),
            Vector3(-220.0, 0.0, -420.0),
            Vector3(-190.0, 0.0, -420.0),
            Vector3(-160.0, 0.0, -420.0)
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
            if not _register_structure_bounds(rubble, false, 1.0):
                rubble.queue_free()
            await get_tree().process_frame

    # A denser tree belt grows through the ruined street edges and rubble field.
    var ruin_tree_positions := [
        Vector3(-445.0, 0.0, -118.0), Vector3(-445.0, 0.0, -78.0),
        Vector3(-445.0, 0.0, -38.0), Vector3(-445.0, 0.0, 2.0),
        Vector3(-445.0, 0.0, 42.0), Vector3(-445.0, 0.0, 82.0),
        Vector3(-445.0, 0.0, 122.0),
        Vector3(-375.0, 0.0, -118.0), Vector3(-375.0, 0.0, -78.0),
        Vector3(-375.0, 0.0, -38.0), Vector3(-375.0, 0.0, 42.0),
        Vector3(-375.0, 0.0, 82.0), Vector3(-375.0, 0.0, 122.0),
        Vector3(-410.0, 0.0, -100.0), Vector3(-410.0, 0.0, -64.0),
        Vector3(-410.0, 0.0, -28.0), Vector3(-410.0, 0.0, 8.0),
        Vector3(-410.0, 0.0, 44.0), Vector3(-410.0, 0.0, 80.0)
    ]
    for index in range(ruin_tree_positions.size()):
        _build_tree(ruin_tree_positions[index], 1.75, index + 2)
        if index % 2 == 1:
            await get_tree().process_frame


func _build_waterfront_district() -> void:
    # The waterfront environment is assembled exclusively from reviewed GLB
    # scenes. Keep the three primary residential landmarks as individually
    # addressable nodes so collision, grounding and visual tests can inspect them.
    # Place the waterfront assembly in the eastern gap between Paris and Dubai.
    # Fit the original GLB to a 70 m coastal parcel without altering its source mesh.
    var waterfront_packed := load("res://assets/waterfront/waterfront_tile_with_promenade.glb") as PackedScene
    if waterfront_packed == null:
        push_error("Mandatory waterfront GLB failed to import.")
        return
    var waterfront_probe := waterfront_packed.instantiate() as Node3D
    if waterfront_probe == null:
        push_error("Mandatory waterfront GLB root is not Node3D.")
        return
    var waterfront_source_bounds := _get_local_mesh_bounds(waterfront_probe)
    waterfront_probe.free()
    var waterfront_horizontal_extent := maxf(waterfront_source_bounds.size.x, waterfront_source_bounds.size.z)
    var waterfront_scale := minf(1.0, 76.0 / maxf(waterfront_horizontal_extent, 0.1))
    var waterfront_tile := _place_authored_site_glb(
        "res://assets/waterfront/waterfront_tile_with_promenade.glb",
        "AuthoredWaterfrontDistrict", Vector3(420.0, TERRAIN_TOP_Y, 230.0), 0.0, waterfront_scale, false
    )
    if waterfront_tile == null or not _configure_waterfront_water(waterfront_tile):
        push_error("Mandatory waterfront GLB does not expose a usable authored water surface.")
        return

    # The seven supplementary residential buildings form one ordered coastal
    # frontage beyond the four original districts, not scattered infill on their roads.
    var primary_sites: Array[Dictionary] = [
        {"asset": "res://assets/waterfront/apartment_block.glb", "name": "WaterfrontBuilding_Apartment", "position": Vector3(435.0, 0.0, 146.0), "height": 20.0},
        {"asset": "res://assets/waterfront/korean_apartment_tower.glb", "name": "WaterfrontBuilding_Tower", "position": Vector3(435.0, 0.0, 202.0), "height": 28.0},
        {"asset": "res://assets/waterfront/mixed_tenant_block.glb", "name": "WaterfrontBuilding_MixedUse", "position": Vector3(435.0, 0.0, 258.0), "height": 17.0}
    ]
    for site in primary_sites:
        var placed := _build_imported_district_building(
            site["position"], -PI * 0.5, str(site["asset"]),
            str(site["name"]), float(site["height"])
        )
        if placed == null:
            push_error("Mandatory waterfront building GLB could not be placed: " + str(site["asset"]))
            return
        await get_tree().process_frame

    var infill_sites: Array[Dictionary] = [
        {"asset": "res://assets/waterfront/apartment_block.glb", "name": "WaterfrontResidentialInfill_A", "position": Vector3(435.0, 0.0, 174.0), "height": 13.0},
        {"asset": "res://assets/waterfront/korean_apartment_tower.glb", "name": "WaterfrontResidentialInfill_B", "position": Vector3(435.0, 0.0, 230.0), "height": 15.0},
        {"asset": "res://assets/waterfront/mixed_tenant_block.glb", "name": "WaterfrontResidentialInfill_C", "position": Vector3(435.0, 0.0, 286.0), "height": 12.0},
        {"asset": "res://assets/waterfront/apartment_block.glb", "name": "WaterfrontResidentialInfill_D", "position": Vector3(435.0, 0.0, 314.0), "height": 13.0}
    ]
    for site in infill_sites:
        var placed := _build_imported_district_building(
            site["position"], -PI * 0.5, str(site["asset"]),
            str(site["name"]), float(site["height"])
        )
        if placed == null:
            push_error("Mandatory waterfront infill GLB could not be placed: " + str(site["asset"]))
            return
        await get_tree().process_frame

func _build_imported_office_building(pos: Vector3, angle: float, target_height: float) -> bool:
    var asset_path := "res://assets/town_midrise_office.glb"
    var packed := load(asset_path) as PackedScene
    if packed == null:
        push_error("Required authored office GLB unavailable: " + asset_path)
        return false
    var building := Node3D.new()
    building.name = "ImportedGLBOfficeBuilding"
    var instance := packed.instantiate() as Node3D
    if instance == null:
        push_error("Required authored office GLB root is invalid: " + asset_path)
        building.free()
        return false
    building.add_child(instance)
    var local_bounds := _get_local_mesh_bounds(instance)
    if local_bounds.size.y < 2.0:
        push_error("Required authored office GLB has invalid local bounds: " + str(local_bounds))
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
    if not _register_structure_bounds(building, true, 2.0):
        building.queue_free()
        return false
    # local_bounds already includes the imported root and nested mesh offsets.
    # Positioning from that AABB is the authoritative grounding operation; a
    # second global-space correction is unsafe while the parent is being built.
    return true


func _build_imported_city_building(pos: Vector3, angle: float, asset_name: String, target_height: float, instance_label: String = "") -> bool:
    var asset_path := "res://assets/%s.glb" % asset_name if asset_name.begins_with("waterfront/") else "res://assets/city_buildings/%s.glb" % asset_name
    if asset_name == "tokyo_highrise_grid_facade_tower" and not ResourceLoader.exists(asset_path):
        push_warning("Tokyo Highrise Grid Facade Tower download is unavailable; using the installed authored skyscraper GLB for this skyline lot.")
        asset_name = "skyscraper"
        asset_path = "res://assets/city_buildings/skyscraper.glb"
    var packed := load(asset_path) as PackedScene
    if packed == null:
        push_error("Required authored city building unavailable: " + asset_path)
        return false
    var instance := packed.instantiate() as Node3D
    if instance == null:
        push_error("Required authored city building root is invalid: " + asset_path)
        return false
    var local_bounds := _get_local_mesh_bounds(instance)
    if local_bounds.size.y < 0.1 or local_bounds.size.x < 0.1 or local_bounds.size.z < 0.1:
        push_error("Required authored city building has invalid bounds: " + str(local_bounds))
        instance.free()
        return false
    _refine_imported_building_materials(instance)
    var building := Node3D.new()
    building.name = "ImportedCityBuilding_" + (instance_label if not instance_label.is_empty() else asset_name.replace("/", "_").replace("-", "_"))
    building.add_to_group("city_buildings")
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
    if not _register_structure_bounds(building, true, 2.0):
        building.queue_free()
        return false
    return true


func _is_reserved_district_area(position: Vector3) -> bool:
    # Keep authored neighbourhoods and landmarks on their own parcels. These
    # exclusion envelopes prevent generic radial lots from intruding into them.
    # Dedicated waterfront and civic parcels are kept clear of any legacy lot pass.
    for landmark_origin in [
        Vector3(-60.0, 0.0, -220.0), Vector3(-60.0, 0.0, -180.0),
        Vector3(-60.0, 0.0, -140.0), Vector3(-60.0, 0.0, 140.0),
        Vector3(-60.0, 0.0, 180.0)
    ]:
        if Vector2(position.x - landmark_origin.x, position.z - landmark_origin.z).length() < 34.0:
            return true
    var industrial_centres := [Vector2(-70.0, 358.0), Vector2(-100.0, 360.0), Vector2(-130.0, 350.0)]
    for centre in industrial_centres:
        if Vector2(position.x, position.z).distance_to(centre) < 28.0:
            return true
    # Reserved northern ruin strip and eastern waterfront service parcel.
    if position.z < -400.0 and absf(position.x) < 180.0:
        return true
    if position.x > 390.0 and absf(position.z) < 180.0:
        return true
    return false


func _is_near_enterable_landmark(position: Vector3, clearance: float) -> bool:
    var landmark_origins := [
        Vector3(-60.0, 0.0, -220.0),
        Vector3(-60.0, 0.0, -180.0),
        Vector3(-60.0, 0.0, -140.0),
        Vector3(-60.0, 0.0, 140.0),
        Vector3(-60.0, 0.0, 180.0)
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


func _skip_missing_authored_building(pos: Vector3, district: int, angle: float) -> void:
    push_error("Required authored city building placement failed at %s (district %d, angle %.3f)." % [str(pos), district, angle])

func _build_building(_pos: Vector3, _district: int, _angle: float) -> void:
    # Deliberately empty: this project never substitutes procedural geometry for an authored GLB.
    return

func _build_tree(tree_pos: Vector3, tree_scale: float, variant: int) -> void:
    # Trees must come from the pinned GLB library. Never synthesize a trunk,
    # branches or foliage when an authored species model is missing.
    var tree_model_paths: Array[String] = [
        "res://assets/trees/beech_tree.glb",
        "res://assets/trees/sugar_maple.glb",
        "res://assets/trees/plane_tree.glb",
        "res://assets/polyhaven/tree_small_02.glb",
        "res://assets/polyhaven/jacaranda_tree.glb",
        "res://assets/polyhaven/island_tree_01.glb"
    ]
    var selected_tree_path := tree_model_paths[posmod(variant, tree_model_paths.size())]
    var packed := load(selected_tree_path) as PackedScene
    if packed == null:
        push_error("Required tree GLB could not be loaded: " + selected_tree_path)
        return
    var imported_root := Node3D.new()
    imported_root.name = "NaturalBroadleafTree"
    imported_root.add_to_group("city_trees")
    imported_root.position = tree_pos + Vector3(0.0, TERRAIN_TOP_Y, 0.0)
    var model_scale := 0.92
    if selected_tree_path.contains("polyhaven/tree_small_02"):
        model_scale = 1.0
    elif selected_tree_path.contains("polyhaven/jacaranda_tree"):
        # The source Jacaranda is a wide mature canopy; fit it to an urban
        # street-tree envelope while preserving its authored proportions.
        model_scale = 0.34
    elif selected_tree_path.contains("polyhaven/island_tree_01"):
        # Coastal specimen is authored substantially larger than a street tree.
        model_scale = 0.55
    imported_root.scale = Vector3.ONE * tree_scale * model_scale
    var imported_tree := packed.instantiate() as Node3D
    if imported_tree == null:
        push_error("Tree GLB root is not Node3D: " + selected_tree_path)
        imported_root.free()
        return
    imported_tree.name = "ImportedTreeModel"
    _refine_imported_tree_materials(imported_tree)
    imported_root.add_child(imported_tree)
    var tree_bounds := _get_local_mesh_bounds(imported_root)
    if tree_bounds.size.length() > 0.1:
        var camera_occluder := StaticBody3D.new()
        camera_occluder.name = "CameraOnlyFoliageOccluder"
        camera_occluder.collision_layer = 4
        camera_occluder.collision_mask = 0
        var canopy_shape := CollisionShape3D.new()
        var canopy_sphere := SphereShape3D.new()
        canopy_sphere.radius = maxf(maxf(tree_bounds.size.x, tree_bounds.size.z) * 0.42, 0.8)
        canopy_shape.shape = canopy_sphere
        canopy_shape.position = Vector3(
            tree_bounds.get_center().x,
            tree_bounds.position.y + tree_bounds.size.y * 0.68,
            tree_bounds.get_center().z
        )
        camera_occluder.add_child(canopy_shape)
        imported_root.add_child(camera_occluder)
    _apply_tree_visibility_lod(imported_root)
    add_child(imported_root)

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


func _build_park(pos: Vector3, district: int) -> void:
    # Park vegetation comes only from imported, textured tree GLBs.
    var park_size := Vector2(17.0, 20.0) if district == 2 else Vector2(13.0, 15.0)
    var offsets := [
        Vector3(-park_size.x * 0.34, 0.0, -park_size.y * 0.34),
        Vector3(park_size.x * 0.34, 0.0, -park_size.y * 0.34),
        Vector3(-park_size.x * 0.34, 0.0, park_size.y * 0.34),
        Vector3(park_size.x * 0.34, 0.0, park_size.y * 0.34)
    ]
    for index in range(offsets.size()):
        _build_tree(pos + offsets[index], rng.randf_range(0.82, 1.16), index + district)

func _build_central_plaza() -> void:
    # A single authored 120 m city-park assembly replaces the primitive plaza,
    # lawn, crossings and fountain. Its 0.7 scale gives an 84 m central block.
    _place_authored_site_glb(
        "res://assets/terrain/city_park_block_tile.glb",
        "AuthoredCentralPark",
        Vector3(0.0, TERRAIN_TOP_Y + 0.015, 0.0),
        0.0,
        0.70,
        true
    )

# Restored runtime and bounds helpers removed from the city generator during earlier edits.

# Restored runtime helpers retained from the last complete city-generator revision.
func _build_lighting() -> void:
    sun_light = DirectionalLight3D.new()
    sun_light.rotation_degrees = Vector3(-48, -32, 0)
    sun_light.light_color = Color(1.0, 0.95, 0.87)
    sun_light.light_energy = 1.12
    sun_light.shadow_enabled = not OS.has_feature("mobile")
    sun_light.shadow_opacity = 0.70
    sun_light.directional_shadow_max_distance = 36.0 if OS.has_feature("mobile") else 112.0
    sun_light.directional_shadow_blend_splits = true
    sun_light.shadow_bias = 0.055
    sun_light.shadow_normal_bias = 1.25
    add_child(sun_light)
    var env := Environment.new()
    var sky := Sky.new()
    sky_material = PhysicalSkyMaterial.new()
    # Physically based atmospheric scattering follows the DirectionalLight3D
    # sun; no procedurally painted sky or generated cloud texture is used.
    sky_material.turbidity = 3.2
    sky_material.rayleigh_coefficient = 2.0
    sky_material.mie_coefficient = 0.005
    sky_material.mie_eccentricity = 0.8
    sky_material.sun_disk_scale = 1.0
    sky_material.use_debanding = true
    sky_material.ground_color = Color(0.13, 0.15, 0.15)
    sky_material.energy_multiplier = 1.0
    sky.sky_material = sky_material
    sky.radiance_size = Sky.RADIANCE_SIZE_64
    env.background_mode = Environment.BG_SKY
    env.sky = sky
    env.tonemap_mode = Environment.TONE_MAPPER_ACES
    env.tonemap_exposure = 1.02
    env.tonemap_white = 5.2
    env.adjustment_enabled = true
    env.adjustment_brightness = 1.0
    env.adjustment_contrast = 1.10
    env.adjustment_saturation = 1.02
    env.glow_enabled = not OS.has_feature("mobile")
    env.glow_intensity = 1.15
    env.glow_bloom = 0.055
    env.glow_hdr_threshold = 0.92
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


func _build_street_lighting() -> void:
    const STREET_LAMP_PATH := "res://assets/urban_modular/city_street_lamp.glb"
    var lamp_parts := _load_glb_mesh_parts(STREET_LAMP_PATH)
    if lamp_parts.is_empty():
        push_error("Mandatory authored city street-lamp GLB has no mesh parts.")
        return
    var lamp_bounds := _get_glb_parts_bounds(lamp_parts)
    if lamp_bounds.size.y < 8.5 or lamp_bounds.size.z < 3.0:
        push_error("Authored city street-lamp bounds do not match the 9 m lamp asset: " + str(lamp_bounds))
        return
    var batches: Dictionary = {}
    var lamp_index := 0
    # Ring-road lamps sit on the outer sidewalk and aim their LED arms inward.
    for ring_radius in ring_radii:
        for index in range(12):
            var angle := TAU * float(index) / 12.0
            var radius := ring_radius + 7.5
            var position := Vector3(cos(angle) * radius, TERRAIN_TOP_Y, sin(angle) * radius)
            var yaw := -PI * 0.5 - angle
            if is_city_position_clear(position, 9.0):
                _append_street_lamp(lamp_parts, lamp_bounds, position, yaw, batches, lamp_index)
                lamp_index += 1
    # Every unique arterial diameter receives lamps on both sidewalk edges.
    # Opposite directions are emitted explicitly, without duplicate ray passes.
    var unique_axes := maxi(1, int(floor(float(radial_roads) * 0.5)))
    for spoke in range(unique_axes):
        var angle := TAU * float(spoke) / float(radial_roads)
        var base_radial := Vector3(sin(angle), 0.0, cos(angle))
        var tangent := Vector3(cos(angle), 0.0, -sin(angle))
        for direction_sign in [-1.0, 1.0]:
            var radial := base_radial * float(direction_sign)
            for distance in [120.0, 250.0, 380.0]:
                for side in [-1.0, 1.0]:
                    var position := radial * float(distance) + tangent * float(side) * 7.5
                    position.y = TERRAIN_TOP_Y
                    var yaw: float = angle - PI * 0.5 if side > 0.0 else angle + PI * 0.5
                    if is_city_position_clear(position, 9.0):
                        _append_street_lamp(lamp_parts, lamp_bounds, position, yaw, batches, lamp_index)
                        lamp_index += 1
    _flush_glb_mesh_batches(batches, "AuthoredStreetLamp")
    for lamp_node in find_children("AuthoredStreetLamp_*", "MultiMeshInstance3D", true, false):
        (lamp_node as MultiMeshInstance3D).visibility_range_end = 430.0


func _append_street_lamp(parts: Array[Dictionary], bounds: AABB, world_position: Vector3, yaw: float, batches: Dictionary, lamp_index: int) -> void:
    authored_street_lamp_positions.append(world_position)
    var basis := Basis(Vector3.UP, yaw)
    var center := Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
    var horizontal_center := basis * Vector3(center.x, 0.0, center.z)
    var translation := world_position - horizontal_center - Vector3(0.0, center.y, 0.0)
    _append_glb_mesh_parts(parts, Transform3D(basis, translation), batches)
    # One low-cost emitter for every fourth visible pole; the lamp GLB supplies
    # its own emissive LED head on every instance.
    var emitter_interval := 8 if OS.has_feature("mobile") else 4
    if lamp_index % emitter_interval == 0:
        var emitter := OmniLight3D.new()
        emitter.name = "StreetLampEmitter_%03d" % lamp_index
        emitter.position = world_position + basis * Vector3(0.0, 8.55, 1.71)
        emitter.light_color = Color(1.0, 0.76, 0.48)
        emitter.light_energy = 0.0
        emitter.omni_range = 18.0
        emitter.shadow_enabled = false
        add_child(emitter)
        street_lights.append(emitter)

func _update_day_night() -> void:
    if sun_light == null or world_environment == null:
        return
    var solar_angle := day_phase * TAU - PI * 0.5
    var daylight := clampf((sin(solar_angle) + 0.12) / 0.82, 0.0, 1.0)
    var warm_factor := 1.0 - clampf(abs(sin(solar_angle)) * 2.5, 0.0, 1.0)
    sun_light.rotation_degrees = Vector3(-sin(solar_angle) * 78.0, -32.0, 0.0)
    sun_light.light_energy = lerpf(0.06, 1.05, daylight)
    sun_light.light_color = Color(1.0, 0.72, 0.52).lerp(Color(1.0, 0.96, 0.88), daylight)
    for lamp in street_lights:
        lamp.light_energy = lerpf(0.0, 1.35, 1.0 - daylight)
    var env: Environment = world_environment.environment
    env.ambient_light_energy = lerpf(0.28, 0.82, daylight)
    env.ambient_light_color = Color(0.12, 0.16, 0.27).lerp(Color(0.58, 0.64, 0.72), daylight)
    env.background_color = Color(0.025, 0.035, 0.09).lerp(Color(0.34, 0.51, 0.70), daylight)
    if sky_material != null:
        # PhysicalSkyMaterial derives the sky gradient and sun disk from the
        # actual sun direction; these controls tune atmospheric haze by phase.
        sky_material.energy_multiplier = lerpf(0.14, 1.0, daylight)
        sky_material.turbidity = lerpf(6.0, 3.2, daylight) + warm_factor * 1.1
        sky_material.rayleigh_coefficient = lerpf(1.1, 2.0, daylight)
        sky_material.mie_coefficient = lerpf(0.009, 0.005, daylight)
        sky_material.ground_color = Color(0.015, 0.018, 0.03).lerp(Color(0.13, 0.15, 0.15), daylight)
    env.fog_light_color = Color(0.045, 0.06, 0.12).lerp(Color(0.64, 0.71, 0.77), daylight)
    if warm_factor > 0.0:
        env.background_color = env.background_color.lerp(Color(0.83, 0.43, 0.25), warm_factor * 0.28)
        env.fog_light_color = env.fog_light_color.lerp(Color(0.83, 0.43, 0.25), warm_factor * 0.28)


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


func _horizontal_bounds_overlap(a: AABB, b: AABB, clearance: float = 0.0) -> bool:
    # Y is intentionally ignored: street and building contact is a plan-view
    # problem, and a tall tower must reserve its full ground footprint.
    var a_min_x := a.position.x - clearance
    var a_max_x := a.position.x + a.size.x + clearance
    var a_min_z := a.position.z - clearance
    var a_max_z := a.position.z + a.size.z + clearance
    var b_min_x := b.position.x
    var b_max_x := b.position.x + b.size.x
    var b_min_z := b.position.z
    var b_max_z := b.position.z + b.size.z
    return a_min_x < b_max_x and a_max_x > b_min_x and a_min_z < b_max_z and a_max_z > b_min_z


func _register_structure_bounds(root_node: Node3D, validate_overlap: bool = true, required_gap: float = 2.0) -> bool:
    return _register_structure_bounds_from_aabb(
        root_node, _get_world_mesh_bounds(root_node), validate_overlap, required_gap
    )


func _register_structure_bounds_from_aabb(root_node: Node3D, bounds: AABB, validate_overlap: bool = true, required_gap: float = 2.0) -> bool:
    if bounds.size.x < 0.1 or bounds.size.z < 0.1:
        push_error("CITY_LAYOUT_INVALID_BOUNDS: " + root_node.name)
        return false
    if validate_overlap:
        for entry in registered_structure_bounds:
            var existing_bounds: AABB = entry["bounds"]
            if _horizontal_bounds_overlap(bounds, existing_bounds, required_gap):
                push_error("CITY_LAYOUT_BUILDING_OVERLAP: %s overlaps %s" % [root_node.name, str(entry["name"])])
                return false
    var entry := {"name": root_node.name, "bounds": bounds}
    if validate_overlap:
        registered_structure_bounds.append(entry)
    else:
        registered_road_only_bounds.append(entry)
    return true


func _position_hits_bounds(world_position: Vector3, entry: Dictionary, clearance: float) -> bool:
    var bounds: AABB = entry["bounds"]
    return (
        world_position.x >= bounds.position.x - clearance
        and world_position.x <= bounds.position.x + bounds.size.x + clearance
        and world_position.z >= bounds.position.z - clearance
        and world_position.z <= bounds.position.z + bounds.size.z + clearance
    )


func is_city_position_clear(world_position: Vector3, clearance: float = 0.0) -> bool:
    for entry in registered_structure_bounds:
        if _position_hits_bounds(world_position, entry, clearance):
            return false
    for entry in registered_road_only_bounds:
        if _position_hits_bounds(world_position, entry, clearance):
            return false
    return true


func get_registered_structure_bounds() -> Array[AABB]:
    var result: Array[AABB] = []
    for entry in registered_structure_bounds:
        result.append(entry["bounds"])
    for entry in registered_road_only_bounds:
        result.append(entry["bounds"])
    return result


func get_authored_road_layout() -> Array[Dictionary]:
    return authored_road_layout.duplicate(true)


func get_authored_street_lamp_positions() -> Array[Vector3]:
    return authored_street_lamp_positions.duplicate()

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
    # Five landmarks form a single civic row inside the central north-south
    # development corridor, offset from both arterial axes and the park.
    _build_landmark(Vector3(-60.0, 0.0, -220.0), "CIVIC HOUSE")
    await get_tree().process_frame
    _build_landmark(Vector3(-60.0, 0.0, -180.0), "MARKET HALL")
    await get_tree().process_frame
    _build_landmark(Vector3(-60.0, 0.0, -140.0), "COMMUNITY HOUSE")
    await get_tree().process_frame
    _build_landmark(Vector3(-60.0, 0.0, 140.0), "CLINIC")
    await get_tree().process_frame
    _build_landmark(Vector3(-60.0, 0.0, 180.0), "AUTO WORKSHOP")
    await get_tree().process_frame

func _build_landmark(origin: Vector3, label_text: String) -> void:
    var asset_path := ""
    var target_height := 9.0
    var max_footprint := 16.0
    var model_yaw: float = 0.0
    match label_text:
        "CIVIC HOUSE":
            asset_path = "res://assets/city_buildings/houses/mediterranean-villa.glb"
            target_height = 9.0
            max_footprint = 14.0
        "MARKET HALL":
            asset_path = "res://assets/interiors/market_hall.glb"
            target_height = 6.0
            max_footprint = 16.0
            model_yaw = PI
        "COMMUNITY HOUSE":
            asset_path = "res://assets/town_midrise_office.glb"
            target_height = 20.0
            max_footprint = 20.0
        "CLINIC":
            asset_path = "res://assets/city_buildings/hospital_building.glb"
            target_height = 22.0
            max_footprint = 24.0
            model_yaw = PI
        "AUTO WORKSHOP":
            asset_path = "res://assets/interiors/auto_workshop.glb"
            target_height = 9.0
            max_footprint = 18.0
            model_yaw = PI
        _:
            push_error("Unknown enterable landmark label: " + label_text)
            return
    var packed := load(asset_path) as PackedScene
    if packed == null:
        push_error("Mandatory enterable landmark GLB failed to load: " + asset_path)
        return
    var instance := packed.instantiate() as Node3D
    if instance == null:
        push_error("Mandatory enterable landmark GLB root is not Node3D: " + asset_path)
        return
    var bounds := _get_local_mesh_bounds(instance)
    if bounds.size.x < 1.0 or bounds.size.y < 1.0 or bounds.size.z < 1.0:
        push_error("Mandatory enterable landmark has invalid mesh bounds: " + asset_path)
        instance.free()
        return
    _refine_imported_building_materials(instance)
    var uniform_scale := _building_lot_scale(bounds, target_height, max_footprint, 0.0)
    var building := Node3D.new()
    building.name = label_text.replace(" ", "") + "_Enterable"
    building.scale = Vector3.ONE * uniform_scale
    building.position = origin + Vector3(0.0, TERRAIN_TOP_Y, 0.0)
    instance.name = "AuthoredLandmarkGLB"
    instance.position = Vector3(-bounds.get_center().x, -bounds.position.y, -bounds.get_center().z)
    instance.rotation.y = model_yaw
    building.add_child(instance)
    _add_landmark_collision_shell(building, bounds)
    _apply_building_visibility_lod(building)
    add_child(building)
    var door_marker := Marker3D.new()
    door_marker.name = "LandmarkDoor"
    door_marker.position = Vector3(0.0, 0.0, -bounds.size.z * 0.5)
    building.add_child(door_marker)
    if not _register_structure_bounds(building, true, 2.0):
        building.queue_free()


func _add_landmark_collision_shell(building: Node3D, bounds: AABB) -> void:
    # Physics-only collision follows the authored building envelope and leaves
    # a real opening at the front entrance; no visible geometry is synthesized.
    var width := bounds.size.x
    var depth := bounds.size.z
    var height := bounds.size.y
    var wall_thickness := 0.24
    var door_width := clampf(width * 0.28, 2.8, 4.2)
    var side_width := maxf((width - door_width) * 0.5, 0.1)
    _add_landmark_collision_box(building, "LandmarkLeftCollision", Vector3(wall_thickness, height, depth), Vector3(-width * 0.5, height * 0.5, 0.0))
    _add_landmark_collision_box(building, "LandmarkRightCollision", Vector3(wall_thickness, height, depth), Vector3(width * 0.5, height * 0.5, 0.0))
    _add_landmark_collision_box(building, "LandmarkRearCollision", Vector3(width, height, wall_thickness), Vector3(0.0, height * 0.5, depth * 0.5))
    var front_z := -depth * 0.5
    for side in [-1.0, 1.0]:
        var x_position: float = float(side) * (door_width * 0.5 + side_width * 0.5)
        _add_landmark_collision_box(building, "LandmarkFrontCollision_%s" % str(side), Vector3(side_width, height, wall_thickness), Vector3(x_position, height * 0.5, front_z))


func _add_landmark_collision_box(parent: Node3D, node_name: String, dimensions: Vector3, local_position: Vector3) -> void:
    var body := StaticBody3D.new()
    body.name = node_name
    body.position = local_position
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = dimensions
    collision.shape = shape
    body.add_child(collision)
    parent.add_child(body)


func _build_modular_urban_props() -> void:
    # These four authored sidewalk kits sit beside the north/south avenue.
    # Register them before road placement so a road segment cannot pass through
    # their furniture, kerbs or pedestrian assembly.
    var positions: Array[Vector3] = [
        Vector3(-22.0, TERRAIN_TOP_Y, -180.0),
        Vector3(22.0, TERRAIN_TOP_Y, -180.0),
        Vector3(-22.0, TERRAIN_TOP_Y, 180.0),
        Vector3(22.0, TERRAIN_TOP_Y, 180.0)
    ]
    for index in range(positions.size()):
        var yaw := 0.0 if index % 2 == 0 else PI
        _place_authored_site_glb("res://assets/urban_modular/sidewalk_and_street_furniture_kit.glb",
            "AuthoredStreetFurniture_%02d" % index, positions[index], yaw, 1.0, false)
        await get_tree().process_frame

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


func _configure_waterfront_water(waterfront_root: Node3D) -> bool:
    # Reuse the water mesh authored in the waterfront GLB. The animated material
    # is applied to that real mesh; no PlaneMesh or other runtime geometry is made.
    var mesh_nodes := waterfront_root.find_children("*", "MeshInstance3D", true, false)
    if waterfront_root is MeshInstance3D:
        mesh_nodes.push_front(waterfront_root)
    var water_source: MeshInstance3D = null
    for candidate in mesh_nodes:
        var mesh_instance := candidate as MeshInstance3D
        if mesh_instance == null or mesh_instance.mesh == null:
            continue
        var labels := mesh_instance.name + " " + mesh_instance.mesh.resource_name
        for surface_index in range(mesh_instance.mesh.get_surface_count()):
            var source_material := mesh_instance.get_active_material(surface_index)
            if source_material != null:
                labels += " " + source_material.resource_name
        var normalized_label := labels.to_lower()
        if normalized_label.contains("water") or normalized_label.contains("ocean") or normalized_label.contains("sea"):
            water_source = mesh_instance
            break
    if water_source == null:
        var available_meshes: Array[String] = []
        for candidate in mesh_nodes:
            var mesh_instance := candidate as MeshInstance3D
            if mesh_instance != null:
                available_meshes.append(mesh_instance.name + " [" + mesh_instance.mesh.resource_name + "]")
        push_error("Waterfront GLB has no identifiable authored water mesh. Imported meshes: " + ", ".join(available_meshes))
        return false

    var water_material := ShaderMaterial.new()
    var water_shader := Shader.new()
    water_shader.code = """
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform vec4 deep_water : source_color = vec4(0.018, 0.19, 0.27, 1.0);
uniform vec4 sunlit_water : source_color = vec4(0.12, 0.43, 0.51, 1.0);

void vertex() {
    float long_wave = sin(VERTEX.x * 0.17 + TIME * 0.72) * 0.035;
    float cross_wave = cos(VERTEX.z * 0.13 - TIME * 0.57) * 0.025;
    VERTEX.y += long_wave + cross_wave;
}

void fragment() {
    float ripple_a = sin(UV.x * 52.0 + TIME * 0.82);
    float ripple_b = cos(UV.y * 43.0 - TIME * 0.66);
    float highlights = smoothstep(0.48, 0.94, ripple_a * ripple_b);
    ALBEDO = mix(deep_water.rgb, sunlit_water.rgb, highlights * 0.42);
    METALLIC = 0.34;
    ROUGHNESS = 0.16;
    SPECULAR = 0.92;
}
"""
    water_material.shader = water_shader
    var waterfront_sea := MeshInstance3D.new()
    waterfront_sea.name = "WaterfrontSea"
    waterfront_sea.mesh = water_source.mesh
    waterfront_sea.material_override = water_material
    waterfront_sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    waterfront_sea.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    waterfront_sea.add_to_group("animated_water")
    add_child(waterfront_sea)
    waterfront_sea.global_transform = water_source.global_transform
    water_source.visible = false
    return true


func _place_authored_site_glb(path: String, node_name: String, world_pos: Vector3, yaw: float, uniform_scale: float, validate_overlap: bool = true) -> Node3D:
    if not ResourceLoader.exists(path):
        push_error("Mandatory authored site GLB is missing: " + path)
        return null
    var packed := load(path) as PackedScene
    if packed == null:
        push_error("Mandatory authored site GLB failed to import: " + path)
        return null
    var instance := packed.instantiate() as Node3D
    if instance == null:
        push_error("Mandatory authored site GLB root is not Node3D: " + path)
        return null
    var bounds := _get_local_mesh_bounds(instance)
    if bounds.size.length() < 0.1:
        push_error("Mandatory authored site GLB has no measurable mesh bounds: " + path)
        instance.free()
        return null
    instance.name = node_name
    instance.scale = Vector3.ONE * uniform_scale
    instance.rotation.y = yaw
    var center := Vector3(bounds.position.x + bounds.size.x * 0.5, bounds.position.y, bounds.position.z + bounds.size.z * 0.5) * uniform_scale
    var horizontal_center := Basis(Vector3.UP, yaw) * Vector3(center.x, 0.0, center.z)
    instance.position = world_pos - horizontal_center - Vector3(0.0, center.y, 0.0)
    add_child(instance)
    if not _register_structure_bounds(instance, validate_overlap, 2.0):
        instance.queue_free()
        return null
    return instance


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