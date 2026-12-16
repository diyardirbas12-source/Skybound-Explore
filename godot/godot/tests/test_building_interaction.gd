extends SceneTree

const MAIN_SCENE := preload("res://scenes/main.tscn")

var _test_world: Node

func _initialize() -> void:
    call_deferred("_run_tests")

func _run_tests() -> void:
    var world := MAIN_SCENE.instantiate()
    _test_world = world
    root.add_child(world)
    # City generation is intentionally spread across frames on Android.
    # Wait for the real completion signal before asserting district inventory;
    # a fixed two-frame delay races the asynchronous GLB district loader.
    var city_initialization := world.get_node("City")
    await city_initialization.world_ready
    await process_frame # allow deferred streamer configuration to start
    var streamer_ready := city_initialization.get_node_or_null("SectorStreamer")
    if streamer_ready != null and streamer_ready.has_signal("indexing_completed") and not bool(streamer_ready.call("is_indexing_complete")):
        await streamer_ready.indexing_completed
    await physics_frame
    await physics_frame

    var player := world.get_node("Player") as CharacterBody3D
    var manager := world.get_node("BuildingInterior")
    var crowd_manager := world.get_node("PedestrianManager")
    var traffic_manager := world.get_node("TrafficManager")
    if traffic_manager == null or not traffic_manager.has_method("set_traffic_limit"):
        _fail("Traffic manager did not initialize its population API.")
        return
    var initial_traffic_target := 3 if OS.has_feature("mobile") else 6
    if not await _wait_for_traffic_count(traffic_manager, initial_traffic_target):
        _fail("Traffic manager did not finish loading the initial authored vehicles.")
        return
    if traffic_manager.get_traffic_count() != initial_traffic_target:
        _fail("Traffic manager created an incorrect number of initial ring-road vehicles.")
        return
    var traffic_car := traffic_manager.get_child(0) as CharacterBody3D
    var traffic_visual := traffic_car.get_node_or_null("TrafficVehicleGLB") as Node3D
    if traffic_visual == null:
        _fail("AI traffic car must use an imported GLB visual.")
        return
    var vehicle_meshes := traffic_visual.find_children("*", "MeshInstance3D", true, false)
    if vehicle_meshes.is_empty():
        _fail("Imported traffic GLB contains no renderable meshes.")
        return
    var traffic_start := traffic_car.global_position
    for frame_index in range(8):
        await physics_frame
    if traffic_car.global_position.distance_to(traffic_start) < 0.1:
        _fail("AI traffic vehicle did not move along its ring road.")
        return
    for frame_index in range(60):
        await physics_frame
    var traffic_radius := Vector2(traffic_car.global_position.x, traffic_car.global_position.z).length()
    var authored_radius := float(traffic_car.get("ring_radius"))
    if absf(traffic_radius - authored_radius) > 0.15:
        _fail("AI traffic vehicle drifted outside its authored circular lane: expected %.2f, got %.2f." % [authored_radius, traffic_radius])
        return
    if float(traffic_car.get("acceleration_rate")) <= 0.0 or float(traffic_car.get("braking_rate")) <= float(traffic_car.get("acceleration_rate")):
        _fail("Traffic AI must use distinct smooth acceleration and stronger braking rates.")
        return
    if float(traffic_car.get("safe_following_distance")) <= float(traffic_car.get("emergency_braking_distance")):
        _fail("Traffic AI following-distance thresholds are invalid.")
        return
    if crowd_manager == null or not crowd_manager.has_method("set_crowd_limit"):
        _fail("PedestrianManager script did not load cleanly.")
        return
    var pedestrian_ai_tick := float(crowd_manager.get("ai_tick_interval"))
    if pedestrian_ai_tick < 0.05 or pedestrian_ai_tick > 0.20:
        _fail("Pedestrian AI tick interval is outside the safe mobile performance range.")
        return
    var initial_crowd_target := 6 if OS.has_feature("mobile") else 12
    if not await _wait_for_crowd_size(crowd_manager, initial_crowd_target):
        _fail("Pedestrian population did not initialize to its adaptive quality target.")
        return
    var office_model := load("res://assets/town_midrise_office.glb") as PackedScene
    if office_model == null:
        _fail("Realistic CC0 office GLB did not import as a PackedScene.")
        return
    if not player.has_method("get_character_foot_alignment_error"):
        _fail("Player controller does not expose its measured foot-to-capsule alignment.")
        return
    var foot_alignment_error := float(player.call("get_character_foot_alignment_error"))
    if foot_alignment_error > 0.06:
        _fail("Character GLB feet are not aligned to the capsule bottom; error %.3fm." % foot_alignment_error)
        return
    var player_capsule := (player.get_node("CollisionShape3D") as CollisionShape3D).shape as CapsuleShape3D
    var ground_body := world.get_node("City/AuthoredTerrainGroundCollision") as StaticBody3D
    var ground_shape := ground_body.get_node("CollisionShape3D") as CollisionShape3D
    var ground_box := ground_shape.shape as BoxShape3D
    var terrain_top := ground_body.global_position.y + ground_box.size.y * 0.5
    var expected_player_y := terrain_top + player_capsule.height * 0.5
    var player_ground_error := absf(player.global_position.y - expected_player_y)
    if player_ground_error > 0.12:
        _fail("Player capsule is not grounded: actual Y %.3f, expected %.3f from collision slab top %.3f (error %.3f)." % [player.global_position.y, expected_player_y, terrain_top, player_ground_error])
        return
    var city_node := world.get_node("City")
    var pedestrian_destinations: Array = crowd_manager.get("destinations")
    var sidewalk_radii: Array = crowd_manager.get("sidewalk_radii")
    var pedestrian_nodes: Array = crowd_manager.get("pedestrians")
    for pedestrian in pedestrian_nodes:
        if not city_node.call("is_city_position_clear", (pedestrian as Node3D).global_position, 3.0):
            _fail("A pedestrian spawned inside an occupied building or roadway parcel.")
            return
    for destination in pedestrian_destinations:
        if not city_node.call("is_city_position_clear", destination, 3.0):
            _fail("A pedestrian destination crosses an occupied building or reserved parcel.")
            return
        var destination_radius := Vector2(destination.x, destination.z).length()
        var nearest_sidewalk_error := INF
        for sidewalk_radius in sidewalk_radii:
            nearest_sidewalk_error = minf(nearest_sidewalk_error, absf(destination_radius - float(sidewalk_radius)))
        if nearest_sidewalk_error > 0.6:
            _fail("Pedestrian route destination left its authored sidewalk ring.")
            return

    # Verify the authored road tiles do not overlap any district, building,
    # landmark, park or reserved sidewalk assembly in the final world-space plan.
    var authored_road_layout: Array = city_node.call("get_authored_road_layout")
    var registered_bounds: Array = city_node.call("get_registered_structure_bounds")
    if authored_road_layout.size() < 100:
        _fail("The connected arterial grid is incomplete: only %d checked road segments were placed." % authored_road_layout.size())
        return
    var radial_spokes: Dictionary = {}
    for road_record in authored_road_layout:
        if str(road_record.get("kind", "")) != "radial":
            continue
        var spoke_position: Vector3 = road_record["position"]
        var spoke_angle := fposmod(atan2(spoke_position.x, spoke_position.z), TAU)
        var spoke_index := posmod(int(round(spoke_angle / (TAU / 8.0))), 8)
        radial_spokes[spoke_index] = true
    if radial_spokes.size() < 8:
        _fail("The city must connect all eight radial directions; only %d were built." % radial_spokes.size())
        return
    for road_record in authored_road_layout:
        var road_position: Vector3 = road_record["position"]
        var road_clearance: float = float(road_record["clearance"])
        for bounds_variant in registered_bounds:
            var occupied: AABB = bounds_variant
            var overlaps_x := road_position.x >= occupied.position.x - road_clearance and road_position.x <= occupied.position.x + occupied.size.x + road_clearance
            var overlaps_z := road_position.z >= occupied.position.z - road_clearance and road_position.z <= occupied.position.z + occupied.size.z + road_clearance
            if overlaps_x and overlaps_z:
                _fail("An authored road tile overlaps an occupied city parcel at %s." % str(road_position))
                return

    var lamp_positions: Array = city_node.call("get_authored_street_lamp_positions")
    for lamp_position_variant in lamp_positions:
        var lamp_position: Vector3 = lamp_position_variant
        if not city_node.call("is_city_position_clear", lamp_position, 9.0):
            _fail("An authored street lamp was placed inside a building or reserved parcel at %s." % str(lamp_position))
            return

    var vinish_building_count := 0
    var vinish_authored_tree_count := 0
    var district_names := ["VinishDistrict_NewYorkMidtown", "VinishDistrict_NewYorkBrownstones", "VinishDistrict_ParisBoulevard", "VinishDistrict_DubaiMarina"]
    var sector_streamer := city_node.get_node_or_null("SectorStreamer")
    var packed_sector_scenes: Array = []
    if sector_streamer != null and sector_streamer.has_method("get_all_packed_sectors"):
        packed_sector_scenes = sector_streamer.call("get_all_packed_sectors")

    # The streamer packs distant districts and releases their live roots. Count
    # source-authored building nodes by their original imported names inside the
    # resident or packed district. Do not rely on SceneTree group metadata here:
    # imported GLB descendants can retain their names while group metadata is not
    # a reliable inventory after PackedScene serialization/re-instantiation.
    for required_name in district_names:
        var district: Node3D = city_node.find_child(required_name, true, false) as Node3D
        var preview_to_free: Node3D = null
        if district == null:
            for packed_variant in packed_sector_scenes:
                var packed_sector := packed_variant as PackedScene
                if packed_sector == null:
                    continue
                var sector_preview := packed_sector.instantiate() as Node3D
                if sector_preview == null:
                    continue
                var packed_district := sector_preview.find_child(required_name, true, false) as Node3D
                if packed_district != null:
                    district = packed_district
                    preview_to_free = sector_preview
                    break
                sector_preview.free()
        if district == null:
            _fail("Required Vinish city district is absent from both resident City nodes and packed streaming sectors: " + required_name)
            return

        # Walk the packed hierarchy directly instead of relying on
        # find_children(type="Node3D"). Imported GLBs can expose source
        # instances through inherited/imported node classes; the generator's
        # pre-pack inventory is authoritative, so inspect every serialized
        # descendant by its original source name.
        var district_count := _count_vinish_building_nodes(district)
        var district_tree_count := _count_authored_tree_nodes(district)
        print("VINISH_DISTRICT_TEST_COUNT: %s buildings=%d trees=%d" % [required_name, district_count, district_tree_count])
        vinish_building_count += district_count
        vinish_authored_tree_count += district_tree_count
        if preview_to_free != null:
            preview_to_free.free()

    if vinish_building_count < 430:
        _fail("The connected Vinish city requires at least 430 source-authored building nodes across its four districts; found %d." % vinish_building_count)
        return

    if city_node.get_node_or_null("AuthoredCentralPark") == null:
        _fail("The central park is not backed by its required authored GLB.")
        return
    # Count the durable named marker in live sectors and inactive packed
    # sectors. Runtime SceneTree groups are intentionally not used as serialized
    # landmark identity.
    var skyline_tower_count := _count_nodes_named(city_node, "CitySignatureTowerLandmark")
    if sector_streamer != null and sector_streamer.has_method("get_inactive_packed_sectors"):
        var inactive_skyline_sectors: Array = sector_streamer.call("get_inactive_packed_sectors")
        for packed_variant in inactive_skyline_sectors:
            var packed_skyline := packed_variant as PackedScene
            if packed_skyline == null:
                continue
            var skyline_preview := packed_skyline.instantiate()
            if skyline_preview != null:
                skyline_tower_count += _count_nodes_named(skyline_preview, "CitySignatureTowerLandmark")
                skyline_preview.free()
    if skyline_tower_count != 1:
        _fail("The imported Vinish city districts must expose exactly one serialized skyline landmark marker; found %d." % skyline_tower_count)
        return
    if city_node.find_children("CameraOnlyFoliageOccluder", "StaticBody3D", true, false).is_empty():
        _fail("Tree canopy camera-occlusion colliders are missing.")
        return
    if city_node.find_children("AuthoredTerrainGround_*", "MultiMeshInstance3D", true, false).is_empty():
        _fail("The city terrain is missing its authored tiled GLB ground.")
        return
    var street_lamp_batches := city_node.find_children("AuthoredStreetLamp_*", "MultiMeshInstance3D", true, false)
    if street_lamp_batches.is_empty():
        _fail("The ring and radial roads are missing authored street-lamp GLB instances.")
        return
    var street_lamp_instance_count := 0
    for lamp_batch_node in street_lamp_batches:
        var lamp_batch := lamp_batch_node as MultiMeshInstance3D
        if lamp_batch != null and lamp_batch.multimesh != null:
            street_lamp_instance_count = maxi(street_lamp_instance_count, lamp_batch.multimesh.instance_count)
    if street_lamp_instance_count < 24:
        _fail("The four-axis central ring grid must place at least 18 authored street-lamp instances; found %d." % street_lamp_instance_count)
        return
    if city_node.find_children("StreetLampEmitter_*", "OmniLight3D", true, false).size() < 8:
        _fail("The street-lamp night-light emitters are incomplete.")
        return
    if city_node.find_children("AuthoredLandmarkGLB", "Node3D", true, false).size() != 5:
        _fail("All five enterable landmarks must use authored GLB exteriors.")
        return
    var sector_streamer_for_snapshot := city_node.get_node_or_null("SectorStreamer")
    if sector_streamer_for_snapshot != null and sector_streamer_for_snapshot.has_method("get_inactive_packed_sectors"):
        var sector_snapshot_root := Node3D.new()
        sector_snapshot_root.name = "SectorValidationSnapshot"
        city_node.add_child(sector_snapshot_root)
        var packed_snapshots: Array = sector_streamer_for_snapshot.call("get_inactive_packed_sectors")
        for packed_variant in packed_snapshots:
            var packed_scene := packed_variant as PackedScene
            if packed_scene == null:
                continue
            var preview := packed_scene.instantiate() as Node3D
            if preview == null:
                continue
            preview.visible = false
            sector_snapshot_root.add_child(preview)
            for collision_variant in preview.find_children("*", "CollisionObject3D", true, false):
                var collision := collision_variant as CollisionObject3D
                if collision != null:
                    collision.collision_layer = 0
                    collision.collision_mask = 0
    var urban_glb_paths := [
        "res://assets/urban_modular/sidewalk_and_street_furniture_kit.glb",
        "res://assets/waterfront/waterfront_tile_with_promenade.glb"
    ]
    for urban_path in urban_glb_paths:
        if not ResourceLoader.exists(urban_path) or not (load(urban_path) is PackedScene):
            _fail("Modular urban GLB failed to import: " + urban_path)
            return
    for polyhaven_path in [
        "res://assets/polyhaven/tree_small_02.glb"
    ]:
        if not ResourceLoader.exists(polyhaven_path) or not (load(polyhaven_path) is PackedScene):
            _fail("Optimized Poly Haven CC0 GLB failed to import: " + polyhaven_path)
            return
    # The current city is built from the four source-authored Vinish districts.
    # Legacy procedural residential lots and their imported-house/car assertions
    # are not part of this scene generation path. Validate LOD on the actual
    # Vinish meshes instead, including meshes stored in inactive packed sectors.
    var vinish_lod_mesh_count := _count_lod_meshes(city_node, 400.0)
    for packed_variant in packed_sector_scenes:
        var lod_sector := packed_variant as PackedScene
        if lod_sector == null:
            continue
        var lod_preview := lod_sector.instantiate()
        if lod_preview != null:
            vinish_lod_mesh_count += _count_lod_meshes(lod_preview, 400.0)
            lod_preview.free()
    if vinish_lod_mesh_count < 430:
        _fail("The four authored Vinish districts must preserve long-range mesh LOD; found %d qualifying meshes." % vinish_lod_mesh_count)
        return


    var new_district_assets := [
        "res://assets/ruins/ruined_apartment_shell.glb",
        "res://assets/ruins/abandoned_warehouse.glb",
        "res://assets/ruins/abandoned_fuel_station.glb",
        "res://assets/ruins/long_hanging_vine.glb",
        "res://assets/ruins/creeping_ivy.glb",
        "res://assets/ruins/large_rubble_heap.glb",
        "res://assets/waterfront/apartment_block.glb",
        "res://assets/waterfront/korean_apartment_tower.glb",
        "res://assets/waterfront/mixed_tenant_block.glb"
    ]
    for district_asset_path in new_district_assets:
        if not ResourceLoader.exists(district_asset_path) or not (load(district_asset_path) is PackedScene):
            _fail("A newly added district GLB failed to import: " + district_asset_path)
            return
    var ruin_buildings := city_node.find_children("RuinedDistrictBuilding_*", "Node3D", true, false)
    if ruin_buildings.size() != 4:
        _fail("The post-apocalyptic district must place all four authored damaged buildings.")
        return
    var waterfront_buildings := city_node.find_children("WaterfrontBuilding_*", "Node3D", true, false)
    if waterfront_buildings.size() != 3:
        _fail("The waterfront district must place all three authored modern residential buildings.")
        return
    # The former procedural facade-detail groups were intentionally removed.
    # The authored ruin shells, vines, ivy and rubble are validated separately below.
    if city_node.find_children("WaterfrontResidentialInfill_*", "Node3D", true, false).size() != 4:
        _fail("The waterfront skyline is missing four secondary residential buildings.")
        return
    # Count both the park's generated, source-backed broadleaf GLBs and the
    # original tree objects embedded in the four Vinish district GLBs. District
    # roots may be resident or stored in PackedScenes, so count them while each
    # district is inspected above rather than relying on live SceneTree groups.
    var authored_tree_count := get_nodes_in_group("city_trees").size() + vinish_authored_tree_count
    print("Authored city tree count: %d (park=%d, Vinish districts=%d)" % [
        authored_tree_count,
        get_nodes_in_group("city_trees").size(),
        vinish_authored_tree_count
    ])
    if authored_tree_count < 30:
        _fail("The city must include at least 30 authored trees across park and original Vinish districts; found %d." % authored_tree_count)
        return
    if city_node.find_children("RuinsVine_*", "Node3D", true, false).size() != 12:
        _fail("The derelict district must place three hanging vine GLBs on each ruined landmark.")
        return
    if city_node.find_children("RuinsGroundIvy_*", "Node3D", true, false).size() != 20:
        _fail("The derelict district must place five creeping ivy patches at each landmark.")
        return
    if city_node.find_children("RuinsRubble_*", "Node3D", true, false).size() != 4:
        _fail("The derelict district must include four authored rubble heaps.")
        return
    var waterfront_root := city_node.get_node_or_null("AuthoredWaterfrontDistrict") as Node3D
    if waterfront_root == null:
        _fail("The authored waterfront GLB assembly is missing.")
        return
    var waterfront_mesh_nodes := waterfront_root.find_children("*", "MeshInstance3D", true, false)
    var waterfront_visible_mesh_count := 0
    for waterfront_mesh_node in waterfront_mesh_nodes:
        var waterfront_mesh := waterfront_mesh_node as MeshInstance3D
        if waterfront_mesh != null and waterfront_mesh.mesh != null and waterfront_mesh.mesh.get_aabb().size.length() > 0.1:
            waterfront_visible_mesh_count += 1
    if waterfront_visible_mesh_count == 0:
        _fail("The authored waterfront GLB has no visible sea, promenade or seawall mesh geometry.")
        return
    for district_building in ruin_buildings + waterfront_buildings:
        var collision_nodes := district_building.find_children("DistrictBuildingCollision", "StaticBody3D", true, false)
        if collision_nodes.size() != 1 or collision_nodes[0].find_children("*", "CollisionShape3D", true, false).size() != 1:
            _fail("An imported district building is missing its collision proxy: " + district_building.name)
            return
        var district_meshes := district_building.find_children("*", "MeshInstance3D", true, false)
        if district_meshes.is_empty():
            _fail("An imported district building has no visible mesh: " + district_building.name)
            return
        var district_min_y := INF
        for district_mesh_node in district_meshes:
            var district_mesh := district_mesh_node as MeshInstance3D
            if district_mesh == null or district_mesh.mesh == null:
                continue
            var district_bounds := district_mesh.mesh.get_aabb()
            for corner_index in range(8):
                var local_corner := district_bounds.position
                local_corner.x += district_bounds.size.x if (corner_index & 1) != 0 else 0.0
                local_corner.y += district_bounds.size.y if (corner_index & 2) != 0 else 0.0
                local_corner.z += district_bounds.size.z if (corner_index & 4) != 0 else 0.0
                var district_mesh_to_world: Transform3D = city_node.global_transform * district_building.transform * _get_relative_transform(district_building, district_mesh)
                district_min_y = minf(district_min_y, (district_mesh_to_world * local_corner).y)
        if district_min_y == INF or absf(district_min_y - (-0.15)) > 0.05:
            _fail("Imported district building is not grounded: %s bottom Y=%s." % [district_building.name, district_min_y])
            return
    # Road surfaces, lane paint, gutters and junction markings are now imported
    # from authored GLB modules and batched as MultiMesh instances. Validate the
    # GLB-backed batches rather than looking for the removed primitive lane meshes.
    var radial_road_batches := city_node.find_children("AuthoredGLBRadialRoad_*", "MultiMeshInstance3D", true, false)
    var junction_batches := city_node.find_children("AuthoredGLBRoadJunction_*", "MultiMeshInstance3D", true, false)
    if radial_road_batches.is_empty():
        _fail("Authored GLB radial road batches are missing.")
        return
    if junction_batches.is_empty():
        _fail("Authored GLB road junction batches are missing.")
        return
    for road_batch_node in radial_road_batches + junction_batches:
        var road_batch := road_batch_node as MultiMeshInstance3D
        if road_batch.multimesh == null or road_batch.multimesh.mesh == null or road_batch.multimesh.instance_count == 0:
            _fail("An authored GLB road batch is empty or has no imported mesh.")
            return

    # Node.find_children() name matching is a glob pattern, not a regular
    # expression; check each authored warehouse identifier explicitly so the
    # test remains deterministic for imported and procedural fallback sites.
    var warehouse_a := city_node.find_children("IndustrialWarehouse_A", "Node3D", true, false)
    var warehouse_b := city_node.find_children("IndustrialWarehouse_B", "Node3D", true, false)
    if warehouse_a.size() != 1 or warehouse_b.size() != 1:
        _fail("The industrial district must contain exactly one location for each warehouse.")
        return
    if city_node.find_children("IndustrialServiceDepot", "Node3D", true, false).size() != 1:
        _fail("The industrial service depot is missing.")
        return

    # The current city layout is built from the four complete Vinish district
    # scenes. The former inner radial office lot is no longer generated, so do
    # not require its retired ImportedGLBOfficeBuilding node to exist here.
    # The imported GLB itself remains covered by the mandatory asset-integrity
    # and Godot-instantiation checks earlier in the workflow.

    # The former separate bench/bin/shelter GLBs were replaced by four
    # complete authored sidewalk-and-street-furniture assemblies. Validate the
    # actual scene instances and their imported geometry, not retired filenames.
    var street_furniture_assemblies := city_node.find_children("AuthoredStreetFurniture_*", "Node3D", true, false)
    if street_furniture_assemblies.size() != 4:
        _fail("The four authored sidewalk and street-furniture assemblies were not instanced.")
        return
    for assembly_node in street_furniture_assemblies:
        if assembly_node.find_children("*", "MeshInstance3D", true, false).is_empty():
            _fail("An authored street-furniture assembly has no imported geometry: " + assembly_node.name)
            return
    # The office GLB is validated as an importable source asset above. It is
    # intentionally not placed in the city until its source pivot is repaired;
    # this prevents a known-bad imported transform from creating floating towers.
    if not ResourceLoader.exists("res://assets/kenney_city_kit/Textures/colormap.png"):
        _fail("Kenney GLB shared colormap texture is missing.")
        return
    for model_path in [
        "res://assets/kenney_city_kit/building-type-a.glb",
        "res://assets/kenney_city_kit/building-type-b.glb",
        "res://assets/kenney_city_kit/building-type-c.glb"
    ]:
        if not (load(model_path) is PackedScene):
            _fail("CC0 Kenney GLB failed to import: " + model_path)
            return
    if player == null or manager == null:
        _fail("Main scene is missing Player or BuildingInterior.")
        return

    # Verify a real rigged hero, facial assets, interchangeable outfit parts and baked locomotion clips.
    var hero := player.get_node_or_null("RiggedCharacter") as Node3D
    if hero == null or CharacterAssembler.find_skeleton(hero) == null:
        _fail("The player is not using the imported rigged human GLB.")
        return
    var hero_animation := CharacterAssembler.find_animation_player(hero)
    if hero_animation == null:
        _fail("The rigged player has no imported AnimationPlayer.")
        return
    var has_walk := false
    var has_run := false
    for animation_name in hero_animation.get_animation_list():
        has_walk = has_walk or animation_name.to_lower().contains("walk")
        has_run = has_run or animation_name.to_lower().contains("run")
    if not has_walk or not has_run:
        _fail("The rigged player is missing walk or run animation clips.")
        return
    var hero_meshes := hero.find_children("*", "MeshInstance3D", true, false)
    var hero_scene := player.get("character_model_scene") as PackedScene
    var uses_detailed_complete_model := hero_scene != null and hero_scene.resource_path.ends_with("/assets/people/casual-man.glb")
    var uses_assembled_rigged_model := hero_scene != null and hero_scene.resource_path.ends_with("/assets/character/human_base_anim.glb")
    if not uses_detailed_complete_model and not uses_assembled_rigged_model:
        _fail("The player must use a supported rigged human model with authored animation clips.")
        return
    if hero_meshes.is_empty() or int(player.get("attached_character_mesh_count")) < 1:
        _fail("The complete player character GLB has no renderable mesh.")
        return
    var loaded_people: Array = crowd_manager.get("npc_character_scenes")
    if loaded_people.size() < 8:
        _fail("The city must import all eight distinct rigged pedestrian models; loaded %d." % loaded_people.size())
        return
    for person_index in range(8):
        var person_scene := loaded_people[person_index] as PackedScene
        var person_model := person_scene.instantiate() as Node3D if person_scene != null else null
        if person_model == null or CharacterAssembler.find_skeleton(person_model) == null:
            _fail("A distinct pedestrian model is missing its humanoid skeleton at index %d." % person_index)
            return
        var person_animation := CharacterAssembler.find_animation_player(person_model)
        if person_animation == null:
            _fail("A distinct pedestrian model is missing its animation player at index %d." % person_index)
            return
        var has_person_walk := false
        var has_person_run := false
        for person_clip in person_animation.get_animation_list():
            has_person_walk = has_person_walk or person_clip.to_lower().contains("walk")
            has_person_run = has_person_run or person_clip.to_lower().contains("run")
        if not has_person_walk or not has_person_run:
            _fail("A distinct pedestrian model is missing walk/run clips at index %d." % person_index)
            return
        person_model.free()
    var first_pedestrian: Node3D = crowd_manager.get("pedestrians")[0]
    if first_pedestrian.get_node_or_null("RiggedPedestrian") == null:
        _fail("Pedestrians are not using the distinct rigged character pack.")
        return

    # All buildings actually placed in the city are checked below in world space.
    # Procedural buildings must use the same terrain datum, not merely pass the GLB check.
    var tree_model_paths := [
        "res://assets/trees/beech_tree.glb",
        "res://assets/trees/sugar_maple.glb",
        "res://assets/trees/plane_tree.glb",
        "res://assets/polyhaven/tree_small_02.glb"
    ]
    for tree_model_path in tree_model_paths:
        if not ResourceLoader.exists(tree_model_path) or not (load(tree_model_path) is PackedScene):
            _fail("Detailed broadleaf tree GLB failed to import: " + tree_model_path)
            return
    var natural_trees := city_node.find_children("NaturalBroadleafTree", "Node3D", true, false)
    if natural_trees.is_empty():
        _fail("No natural broadleaf trees were generated.")
        return
    for tree_node in natural_trees:
        var imported_tree := tree_node.get_node_or_null("ImportedTreeModel") as Node3D
        if imported_tree == null or imported_tree.find_children("*", "MeshInstance3D", true, false).is_empty():
            _fail("A park tree is missing its authored species GLB mesh: " + tree_node.name)
            return
        var tree_meshes := imported_tree.find_children("*", "MeshInstance3D", true, false)
        for tree_mesh_node in tree_meshes:
            var tree_mesh := tree_mesh_node as MeshInstance3D
            if tree_mesh == null or tree_mesh.visibility_range_end < 220.0 or tree_mesh.visibility_range_end > 260.0:
                _fail("An imported tree is missing its mobile visibility LOD: " + tree_node.name)
                return
        var canopy_nodes := tree_node.find_children("ImportedTreeCanopyFill", "MultiMeshInstance3D", true, false)
        if not canopy_nodes.is_empty():
            _fail("An authored tree has redundant procedural foliage layered over its GLB canopy: " + tree_node.name)
            return

    var procedural_buildings := city_node.find_children("DetailedProceduralBuilding", "StaticBody3D", true, false)
    # Authored GLB buildings are the preferred production path. The legacy
    # procedural shell is optional and is only expected when an authored asset
    # cannot be loaded; imported building grounding/collision is validated above.
    if procedural_buildings.is_empty() and vinish_building_count < 430:
        _fail("The city generated neither the required authored Vinish buildings nor procedural fallbacks.")
        return
    for building_root in procedural_buildings:
        # Validate the primary structural shell independently of balconies,
        # parapets and facade trim, some of which intentionally overhang.
        var shell := building_root.get_node_or_null("BuildingShell") as MeshInstance3D
        if shell == null or shell.mesh == null:
            _fail("Procedural building is missing its structural shell mesh.")
            return
        city_node.force_update_transform()
        building_root.force_update_transform()
        shell.force_update_transform()
        # Transform each local AABB corner through Node3D.to_global().
        # AABB * Transform3D produced invalid bounds for rotated building roots
        # in this engine build; point transforms give the exact world-space extent.
        var local_bounds: AABB = shell.mesh.get_aabb()
        var min_world_y := INF
        var max_world_y := -INF
        for corner_index in range(8):
            var local_corner := local_bounds.position
            local_corner.x += local_bounds.size.x if (corner_index & 1) != 0 else 0.0
            local_corner.y += local_bounds.size.y if (corner_index & 2) != 0 else 0.0
            local_corner.z += local_bounds.size.z if (corner_index & 4) != 0 else 0.0
            var world_corner: Vector3 = shell.to_global(local_corner)
            min_world_y = minf(min_world_y, world_corner.y)
            max_world_y = maxf(max_world_y, world_corner.y)
        if absf(min_world_y - (-0.15)) > 0.035:
            print("GROUND_DIAG root_local=%s root_global=%s shell_local=%s shell_global=%s city_global=%s mesh_aabb=%s world_min_y=%s world_max_y=%s" % [building_root.position, building_root.global_position, shell.position, shell.global_position, city_node.global_position, local_bounds, min_world_y, max_world_y])
            _fail("Procedural building shell is not grounded: world-space bottom Y=%s (expected -0.15)" % min_world_y)
            return

    # Physics, locomotion, save/load, adaptive quality and vehicle enter/exit regression checks.
    for frame_index in range(90):
        await physics_frame
    if not player.is_on_floor():
        _fail("Player did not settle on the city ground after gravity simulation.")
        return
    var start_player_position := player.global_position
    Input.action_press("move_forward")
    for frame_index in range(24):
        await physics_frame
    Input.action_release("move_forward")
    if player.global_position.distance_to(start_player_position) < 0.35:
        _fail("Player movement input did not move the character.")
        return

    var save_manager := world.get_node("SaveManager")
    var saved_position := Vector3(12.0, player.global_position.y, 18.0)
    player.global_position = saved_position
    city_node.set("day_phase", 0.73)
    if not save_manager.save_state(player, city_node):
        _fail("SaveManager failed to write a valid local save.")
        return
    player.global_position = Vector3(-12.0, player.global_position.y, -18.0)
    city_node.set("day_phase", 0.12)
    if not save_manager.load_state(player, city_node):
        _fail("SaveManager failed to restore the saved game.")
        return
    if player.global_position.distance_to(saved_position) > 0.05 or absf(float(city_node.get("day_phase")) - 0.73) > 0.001:
        _fail("Save/load did not restore player position and day phase.")
        return

    var city_environment_interval := float(city_node.get("environment_update_interval"))
    if city_environment_interval < 0.05 or city_environment_interval > 0.25:
        _fail("City environment updates are not throttled for mobile performance.")
        return

    sector_streamer = city_node.get_node_or_null("SectorStreamer")
    if sector_streamer == null or not sector_streamer.has_method("get_active_sector_count") or int(sector_streamer.call("get_indexed_sector_count")) < 1 or int(sector_streamer.call("get_active_sector_count")) < 1:
        _fail("City sector streaming did not index and activate nearby sectors.")
        return
    if not sector_streamer.has_method("get_packed_sector_count") or int(sector_streamer.call("get_packed_sector_count")) < 1 or int(sector_streamer.call("get_loaded_packed_sector_count")) < 1:
        _fail("Packed city sectors were not serialized and loaded into the live scene.")
        return
    var saved_player_position := player.global_position
    player.global_position = Vector3(900.0, 0.0, 900.0)
    sector_streamer.call("_update_active_sectors")
    if int(sector_streamer.call("get_active_sector_count")) != 0:
        _fail("Distant city sectors did not unload from the active scene.")
        return
    player.global_position = saved_player_position
    sector_streamer.call("_update_active_sectors")
    if int(sector_streamer.call("get_loaded_packed_sector_count")) < 1:
        _fail("City sectors did not reload when the player returned.")
        return
    var weather_controller := city_node.get_node_or_null("WeatherController")
    if weather_controller == null or not weather_controller.has_method("get_weather_name"):
        _fail("Dynamic weather controller is missing.")
        return
    var mission_manager := world.get_node_or_null("MissionManager")
    if mission_manager == null or not mission_manager.has_method("get_current_objective") or str(mission_manager.call("get_current_objective")).is_empty():
        _fail("Mission manager did not initialize a current objective.")
        return
    if str(mission_manager.call("get_current_objective")) != "Visit the market hall":
        _fail("Mission sequence starts with an already-completed spawn-area objective.")
        return
    if int(mission_manager.call("get_mission_index")) != 0:
        _fail("Mission manager did not initialize its sequence index.") 
        return

    var waterfront := city_node.get_node_or_null("WaterfrontSea") as MeshInstance3D
    var waterfront_material := waterfront.material_override as ShaderMaterial if waterfront != null else null
    if waterfront == null or waterfront.mesh == null or waterfront_material == null or waterfront_material.shader == null:
        _fail("Animated reflective water is not bound to the authored waterfront GLB mesh.")
        return
    if not waterfront_material.shader.code.contains("TIME") or not waterfront.is_in_group("animated_water"):
        _fail("Authored waterfront water material does not animate its surface.")
        return

    var quality := world.get_node("AdaptiveQuality")
    quality.set("quality_tier", 0)
    quality.call("_apply_quality")
    if not await _wait_for_traffic_count(traffic_manager, 3):
        _fail("Adaptive low-quality traffic did not settle to three vehicles.")
        return
    if not await _wait_for_crowd_size(crowd_manager, 6):
        _fail("Adaptive low-quality crowd did not settle to six pedestrians.")
        return
    var low_crowd: Array = crowd_manager.get("pedestrians")
    if traffic_manager.get_traffic_count() != 3 or low_crowd.size() != 6:
        _fail("Adaptive low quality did not apply traffic/crowd limits.")
        return
    quality.set("quality_tier", 1)
    quality.call("_apply_quality")
    if not await _wait_for_traffic_count(traffic_manager, 6):
        _fail("Adaptive medium-quality traffic did not restore six vehicles.")
        return
    if not await _wait_for_crowd_size(crowd_manager, 12):
        _fail("Adaptive medium-quality crowd did not restore twelve pedestrians.")
        return
    var medium_crowd: Array = crowd_manager.get("pedestrians")
    if traffic_manager.get_traffic_count() != 6 or medium_crowd.size() != 12:
        _fail("Adaptive medium quality did not restore traffic/crowd limits.")
        return

    var vehicle := world.get_node("Vehicle") as DriveableVehicle
    if vehicle == null:
        _fail("Driveable player vehicle is missing.")
        return
    if vehicle.get_node_or_null("FallbackVehicleVisual") != null:
        _fail("Procedural player-vehicle fallback must never be generated.")
        return
    if vehicle.get_node_or_null("PlayerVehicleGLB") == null or vehicle.imported_vehicle_mesh_count < 1:
        _fail("Player vehicle must use a renderable authored GLB; no procedural visual is permitted.")
        return
    if float(vehicle.get("lateral_grip")) <= 0.0 or float(vehicle.get("suspension_stiffness")) <= 0.0:
        _fail("Vehicle tyre grip or suspension tuning is missing.")
        return
    vehicle.enter_vehicle(player)
    if vehicle.driver != player or player.visible:
        _fail("Player could not enter the driveable vehicle cleanly.")
        return
    vehicle.exit_vehicle(player)
    if vehicle.driver != null or not player.visible or player.is_physics_processing() == false:
        _fail("Player could not exit the driveable vehicle cleanly.")
        return
    if city_node.get_node_or_null("CLINIC_Enterable") == null or city_node.get_node_or_null("AUTOWORKSHOP_Enterable") == null:
        _fail("Clinic or auto workshop exterior landmark is missing.")
        return
    for index in range(5):
        var door: Vector3 = manager.get_door_position(index)
        var original_position := door + Vector3(0.0, 1.05, -1.0)
        player.global_position = original_position
        if not manager.try_interact(player):
            _fail("Could not enter building index %d." % index)
            return
        if not manager.is_inside_building():
            _fail("Interior state did not activate for building index %d." % index)
            return
        var interior_names: Array[String] = ["CivicHouseInterior", "MarketHallInterior", "CommunityHouseInterior", "ClinicInterior", "AutoWorkshopInterior"]
        var active_interior := manager.get_node_or_null(interior_names[index]) as Node3D
        if active_interior == null:
            _fail("Authored interior scene root is missing for building index %d." % index)
            return
        var authored_interior := active_interior.get_node_or_null("AuthoredInteriorGLB") as Node3D
        if authored_interior == null or authored_interior.find_children("*", "MeshInstance3D", true, false).is_empty():
            _fail("Interior %d is not rendered from its required authored GLB." % index)
            return
        var exit_point: Vector3 = manager.get_exit_position(index)
        player.global_position = exit_point
        if not manager.try_interact(player):
            _fail("Could not exit building index %d." % index)
            return
        if manager.is_inside_building():
            _fail("Interior state did not clear for building index %d." % index)
            return
        if player.global_position.distance_to(original_position + Vector3(0.0, 0.05, 0.0)) > 0.15:
            _fail("Player return position was not restored for building index %d." % index)
            return
        # The exterior doorway must be a clear ray path at standing chest height.
        var space := player.get_world_3d().direct_space_state
        var exterior_query := PhysicsRayQueryParameters3D.create(
            door + Vector3(0.0, 1.5, -3.0),
            door + Vector3(0.0, 1.5, 3.0)
        )
        exterior_query.exclude = [player.get_rid()]
        var exterior_hit: Dictionary = space.intersect_ray(exterior_query)
        if not exterior_hit.is_empty():
            var hit_collider: Object = exterior_hit.get("collider")
            var hit_name := str(hit_collider.name) if hit_collider is Node else str(hit_collider)
            var hit_position: Vector3 = exterior_hit.get("position", Vector3.ZERO)
            _fail("Exterior doorway is obstructed for building index %d by %s at %s." % [index, hit_name, hit_position])
            return

        # The inside doorway is open; a nearby side wall must still collide.
        var origin: Vector3 = manager.get_interior_origin(index)
        var exit_query := PhysicsRayQueryParameters3D.create(
            origin + Vector3(0.0, 1.5, -7.0),
            origin + Vector3(0.0, 1.5, -3.0)
        )
        exit_query.exclude = [player.get_rid()]
        if not space.intersect_ray(exit_query).is_empty():
            _fail("Interior exit aperture is obstructed for building index %d." % index)
            return
        var wall_query := PhysicsRayQueryParameters3D.create(
            origin + Vector3(4.0, 1.5, 0.5),
            origin + Vector3(7.0, 1.5, 0.5)
        )
        wall_query.exclude = [player.get_rid()]
        if space.intersect_ray(wall_query).is_empty():
            _fail("Interior side wall has no collision for building index %d." % index)
            return

    # CC0 vehicle GLBs must be present and importable before traffic can use them.
    for vehicle_path in [
        "res://assets/vehicles/sedan.glb",
        "res://assets/vehicles/suv.glb",
        "res://assets/vehicles/sport-sedan.glb",
        "res://assets/vehicles/boxy-off-roader.glb",
        "res://assets/vehicles/rear-engine-sports-coupe.glb",
        "res://assets/vehicles/hot-hatchback.glb",
        "res://assets/vehicles/police.glb"
    ]:
        if not ResourceLoader.exists(vehicle_path) or not (load(vehicle_path) is PackedScene):
            _fail("CC0 traffic/police GLB failed to import: " + vehicle_path)
            return
    var first_traffic_car := traffic_manager.get("traffic_vehicles")[0] as Node3D
    if first_traffic_car == null or first_traffic_car.get_node_or_null("TrafficVehicleGLB") == null:
        _fail("Traffic vehicle is not using the imported GLB model.")
        return
    var quality_manager := world.get_node_or_null("AdaptiveQuality")
    if quality_manager == null or not quality_manager.has_method("get_average_fps") or not quality_manager.has_method("get_quality_tier"):
        _fail("Adaptive quality governor is missing its smoothed performance telemetry API.")
        return
    if float(quality_manager.get("sample_interval")) < 1.0:
        _fail("Adaptive quality sampling interval is too aggressive for mobile stability.")
        return

    var police_manager := world.get_node_or_null("PoliceManager")
    if police_manager == null or not police_manager.has_method("raise_wanted_level"):
        _fail("Police pursuit manager is missing its wanted-level API.")
        return
    if not police_manager.has_method("get_active_police_count") or not police_manager.has_method("clear_wanted_level"):
        _fail("Police manager is missing its active-unit inspection or clear API.")
        return
    police_manager.set("response_delay", 0.0)
    police_manager.call("raise_wanted_level", 1)
    await create_timer(0.35).timeout
    if int(police_manager.call("get_active_police_count")) != 1:
        _fail("A wanted-level event did not spawn exactly one police response unit.")
        return
    var police_unit := police_manager.get("police_units")[0] as Node3D
    if police_unit == null or police_unit.get_node_or_null("PoliceLightbar") == null:
        _fail("Police response unit is missing its visual emergency lightbar.")
        return
    var lightbar := police_unit.get_node("PoliceLightbar")
    var blue_lens := lightbar.get_node_or_null("BlueLens") as OmniLight3D
    var red_lens := lightbar.get_node_or_null("RedLens") as OmniLight3D
    if blue_lens == null or red_lens == null:
        _fail("Police lightbar must contain separate blue and red emergency light emitters.")
        return
    if blue_lens.light_color.b <= blue_lens.light_color.r or red_lens.light_color.r <= red_lens.light_color.b:
        _fail("Police emergency light emitters do not use distinct blue and red colors.")
        return
    var police_radius := Vector2(police_unit.global_position.x, police_unit.global_position.z).length()
    var nearest_road_error := INF
    for road_radius in [90.0]:
        nearest_road_error = minf(nearest_road_error, absf(police_radius - float(road_radius)))
    if nearest_road_error > 2.2:
        _fail("Police response unit did not spawn on an authored ring-road lane; measured radius %.2fm (nearest road error %.2fm)." % [police_radius, nearest_road_error])
        return
    if police_unit.get_node_or_null("PoliceVehicleGLB") == null:
        _fail("Police response unit did not instantiate the imported police vehicle GLB.")
        return
    if not police_manager.has_method("_get_road_route_direction") or not police_manager.has_method("_get_obstacle_aware_direction"):
        _fail("Police pursuit is missing its road route planner or obstacle-aware steering.")
        return
    var police_route_direction: Vector3 = police_manager.call("_get_road_route_direction", police_unit)
    if police_route_direction.length_squared() < 0.5 or absf(police_route_direction.y) > 0.001:
        _fail("Police road-route planner returned an invalid or non-planar pursuit direction.")
        return
    police_manager.call("clear_wanted_level")
    if int(police_manager.call("get_active_police_count")) != 0:
        _fail("Clearing the wanted level did not remove active police units.")
        return

    print("WORLD_TESTS_OK: GLB imports, traffic movement and lane retention, pedestrian AI hooks, five themed building interiors, mission objectives, collision, save/load, adaptive quality and police response lifecycle passed.")
    world.free()
    _test_world = null
    await process_frame
    quit(0)

func _wait_for_traffic_count(manager: Node, target_count: int, maximum_frames: int = 1200) -> bool:
    for frame_index in range(maximum_frames):
        if int(manager.call("get_traffic_count")) == target_count:
            return true
        await process_frame
    return false


func _wait_for_crowd_size(manager: Node, target_count: int, maximum_frames: int = 1200) -> bool:
    for frame_index in range(maximum_frames):
        var current_crowd: Array = manager.get("pedestrians")
        if current_crowd.size() == target_count:
            return true
        await process_frame
    return false


func _count_authored_tree_nodes(root_node: Node) -> int:
    var count := 0
    var pending: Array[Node] = [root_node]
    while not pending.is_empty():
        var current: Node = pending.pop_back()
        var node_name := str(current.name).to_lower()
        if node_name == "street_tree" or node_name.begins_with("street_tree_") \
        or node_name == "plane_tree" or node_name.begins_with("plane_tree_") \
        or node_name == "palm" or node_name.begins_with("palm_"):
            count += 1
        for child in current.get_children():
            pending.append(child)
    return count


func _count_lod_meshes(root_node: Node, minimum_range: float) -> int:
    var count := 0
    var pending: Array[Node] = [root_node]
    while not pending.is_empty():
        var current: Node = pending.pop_back()
        if current is MeshInstance3D:
            var mesh_instance := current as MeshInstance3D
            if mesh_instance.mesh != null and mesh_instance.visibility_range_end >= minimum_range:
                count += 1
        for child in current.get_children():
            pending.append(child)
    return count


func _count_nodes_named(root_node: Node, target_name: String) -> int:
    var count := 0
    var pending: Array[Node] = [root_node]
    while not pending.is_empty():
        var current: Node = pending.pop_back()
        if current.name == target_name:
            count += 1
        for child in current.get_children():
            pending.append(child)
    return count


func _count_vinish_building_nodes(root_node: Node) -> int:
    var count := 0
    var pending: Array[Node] = [root_node]
    while not pending.is_empty():
        var current: Node = pending.pop_back()
        if current != root_node and _is_vinish_building_name(str(current.name)):
            count += 1
        for child in current.get_children():
            pending.append(child)
    return count


func _is_vinish_building_name(node_name: String) -> bool:
    var lower_name := node_name.to_lower()
    return lower_name.contains("limestone_building") \
        or lower_name.contains("brick_building") \
        or lower_name.contains("row_house") \
        or lower_name.contains("corner_deli_building") \
        or lower_name.contains("limestone_block") \
        or ((lower_name.contains("tower") or lower_name.contains("skyscraper")) and not lower_name.contains("water_tower"))


func _get_relative_transform(ancestor: Node3D, node: Node3D) -> Transform3D:
    # to_global() returns an identity transform for nodes outside the active
    # SceneTree. Compose the local chain explicitly so the grounding assertion
    # remains correct for streamed/off-tree GLB nodes as well.
    var accumulated := Transform3D.IDENTITY
    var current: Node = node
    while current != null and current != ancestor:
        if current is Node3D:
            accumulated = (current as Node3D).transform * accumulated
        current = current.get_parent()
    if current != ancestor:
        push_error("Grounding validation could not find the imported building ancestor for " + str(node.get_path()))
        return Transform3D.IDENTITY
    return accumulated


func _fail(message: String) -> void:
    push_error("BUILDING_TESTS_FAILED: " + message)
    if is_instance_valid(_test_world):
        _test_world.free()
        _test_world = null
    await process_frame
    quit(1)