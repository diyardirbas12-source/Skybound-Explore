extends SceneTree

const MAIN_SCENE := preload("res://scenes/main.tscn")

func _initialize() -> void:
    call_deferred("_run_tests")

func _run_tests() -> void:
    var world := MAIN_SCENE.instantiate()
    root.add_child(world)
    await process_frame
    await physics_frame
    await physics_frame

    var player := world.get_node("Player") as CharacterBody3D
    var manager := world.get_node("BuildingInterior")
    var crowd_manager := world.get_node("PedestrianManager")
    if crowd_manager == null or not crowd_manager.has_method("set_crowd_limit"):
        _fail("PedestrianManager script did not load cleanly.")
        return
    var office_model := load("res://assets/town_midrise_office.glb") as PackedScene
    if office_model == null:
        _fail("Realistic CC0 office GLB did not import as a PackedScene.")
        return
    var city_node := world.get_node("City")
    var glb_instances := city_node.find_children("CC0_GLTF_Building", "Node3D", true, false)
    if glb_instances.is_empty():
        _fail("No imported GLB building instance was placed in the generated city.")
        return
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

    for index in range(3):
        var door: Vector3 = manager.get_door_position(index)
        var original_position := door + Vector3(0.0, 1.05, -1.0)
        player.global_position = original_position
        if not manager.try_interact(player):
            _fail("Could not enter building index %d." % index)
            return
        if not manager.is_inside_building():
            _fail("Interior state did not activate for building index %d." % index)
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
        if not space.intersect_ray(exterior_query).is_empty():
            _fail("Exterior doorway is obstructed for building index %d." % index)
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

    print("BUILDING_TESTS_OK: imported CC0 GLBs placed in city, pedestrian script loaded, 3 interiors, 3 entry/exit cycles, return positions, open doorways and solid walls.")
    quit(0)

func _fail(message: String) -> void:
    push_error("BUILDING_TESTS_FAILED: " + message)
    quit(1)
