extends SceneTree
## Captures actual rendered views of the base city, overhead map, derelict district and waterfront.

func _initialize() -> void:
    call_deferred("_capture_world")

func _capture_world() -> void:
    var packed_scene := load("res://scenes/main.tscn") as PackedScene
    if packed_scene == null:
        push_error("Could not load the real main scene.")
        quit(2)
        return

    var game_root := packed_scene.instantiate()
    get_root().add_child(game_root)
    var player := game_root.get_node("Player") as CharacterBody3D
    var vehicle := game_root.get_node("Vehicle") as CharacterBody3D
    var viewport := get_root()
    var city := game_root.get_node_or_null("City") as Node3D
    if city == null or not city.has_signal("world_ready"):
        push_error("The main scene has no city initialization completion signal.")
        game_root.free()
        quit(2)
        return

    # Never capture an intermediate build state. Terrain generation yields
    # across many frames; fixed frame-count sleeps raced the city builder and
    # produced empty waterfront/residential captures.
    print("WAITING_FOR_WORLD_INIT_COMPLETE")
    await city.world_ready
    print("CAPTURE_WORLD_READY")
    for district_name in [
        "VinishDistrict_NewYorkMidtown",
        "VinishDistrict_NewYorkBrownstones",
        "VinishDistrict_ParisBoulevard",
        "VinishDistrict_DubaiMarina"
    ]:
        if city.get_node_or_null(district_name) == null:
            push_error("Cannot capture an incomplete city; missing authored district: " + district_name)
            game_root.free()
            quit(2)
            return
    await process_frame # run the deferred SectorStreamer.configure call

    # The gameplay streamer keeps distant sectors unloaded around the player.
    # Expand only the diagnostic capture session so all authored areas are visible.
    var streamer := city.get_node_or_null("SectorStreamer")
    if streamer != null:
        streamer.set("load_radius", 1200.0)
        streamer.set("unload_radius", 1250.0)
        streamer.call("_update_active_sectors")
        for frame_index in range(8):
            await process_frame
            await physics_frame

    if not _save_view(viewport, "SkyboundExplorer-World.png"):
        quit(3)
        return

    # Freeze gameplay actors and use a dedicated capture camera. Keeping the
    # camera independent from the player spring arm prevents the controller from
    # overwriting scripted viewpoints during automated screenshots.
    player.set_physics_process(false)
    player.set_process(false)
    player.velocity = Vector3.ZERO
    vehicle.set_physics_process(false)
    vehicle.set_process(false)
    vehicle.velocity = Vector3.ZERO
    var capture_camera := Camera3D.new()
    capture_camera.name = "AutomatedDistrictCaptureCamera"
    capture_camera.fov = 64.0
    capture_camera.near = 0.1
    capture_camera.far = 1800.0
    game_root.add_child(capture_camera)
    capture_camera.make_current()

    # True overhead orthographic view of the complete city footprint.
    # A negative-Z up vector keeps the X/Z ground plane correctly oriented.
    capture_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    capture_camera.size = 1020.0
    capture_camera.global_position = Vector3(0.0, 900.0, 0.0)
    capture_camera.look_at(Vector3.ZERO, Vector3(0.0, 0.0, -1.0))
    for frame_index in range(8):
        await process_frame
    if not _save_view(viewport, "SkyboundExplorer-Overhead.png"):
        quit(9)
        return

    capture_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
    capture_camera.fov = 64.0

    # Look across the entire derelict block from outside its western edge.
    capture_camera.global_position = Vector3(-220.0, 27.0, -82.0)
    capture_camera.look_at(Vector3(-158.0, 9.0, 0.0), Vector3.UP)
    for frame_index in range(5):
        await process_frame
    if not _save_view(viewport, "SkyboundExplorer-Ruins.png"):
        quit(4)
        return

    # Frame the imported residential buildings, promenade, seawall and sea.
    # The waterfront GLB tile and its authored apartments occupy the east
    # shore around X=252..350, not the previous empty intermediate camera target.
    capture_camera.fov = 56.0
    capture_camera.global_position = Vector3(132.0, 38.0, -132.0)
    capture_camera.look_at(Vector3(292.0, 10.0, 0.0), Vector3.UP)
    for frame_index in range(7):
        await process_frame
    await RenderingServer.frame_post_draw
    if not _save_view(viewport, "SkyboundExplorer-Waterfront.png"):
        quit(5)
        return

    # Inspect the newly authored outer residential street instead of relying
    # only on distant skyline views. This is where the imported real-scale
    # family houses, cottages, townhouses and villas are placed.
    # Capture the actual imported New York Brownstones residential block.
    # The former camera target at (165, 220) was not occupied by the Brownstones
    # model and could show empty ground when the optional infill street was absent.
    capture_camera.fov = 58.0
    capture_camera.global_position = Vector3(-382.0, 42.0, 328.0)
    capture_camera.look_at(Vector3(-220.0, 12.0, 220.0), Vector3.UP)
    for frame_index in range(7):
        await process_frame
    await RenderingServer.frame_post_draw
    if not _save_view(viewport, "SkyboundExplorer-Residential.png"):
        quit(6)
        return

    # Dedicated close-up captures verify the actual imported human and vehicle
    # meshes instead of judging them only at distant gameplay-camera scale.
    var player_target := player.global_position + Vector3(0.0, 0.9, 0.0)
    capture_camera.fov = 52.0
    capture_camera.global_position = player.global_position + Vector3(2.4, 1.55, 5.6)
    capture_camera.look_at(player_target, Vector3.UP)
    for frame_index in range(7):
        await process_frame
    await RenderingServer.frame_post_draw
    if not _save_view(viewport, "SkyboundExplorer-Character.png"):
        quit(7)
        return

    var vehicle_visual := vehicle.get("vehicle_visual_root") as Node3D
    var vehicle_mesh_count := int(vehicle.get("imported_vehicle_mesh_count"))
    if vehicle_visual == null or vehicle_mesh_count < 1:
        push_error("Vehicle capture rejected: the real player SUV GLB has no imported renderable meshes.")
        game_root.free()
        quit(8)
        return
    print("VEHICLE_CAPTURE_SOURCE_OK: meshes=%d position=%s" % [vehicle_mesh_count, vehicle.global_position])
    var vehicle_target := vehicle.global_position + Vector3(0.0, 0.92, 0.0)
    capture_camera.fov = 48.0
    capture_camera.global_position = vehicle.global_position + Vector3(4.5, 2.7, -6.5)
    capture_camera.look_at(vehicle_target, Vector3.UP)
    for frame_index in range(7):
        await process_frame
    await RenderingServer.frame_post_draw
    if not _save_view(viewport, "SkyboundExplorer-Vehicle.png"):
        game_root.free()
        quit(8)
        return

    game_root.free()
    await process_frame
    quit(0)


func _save_view(viewport: Viewport, filename: String) -> bool:
    var screenshot := viewport.get_texture().get_image()
    if screenshot.is_empty():
        push_error("The game viewport returned an empty image for " + filename)
        return false
    screenshot.convert(Image.FORMAT_RGBA8)
    var output_path := OS.get_environment("GITHUB_WORKSPACE").path_join("build").path_join(filename)
    var save_error := screenshot.save_png(output_path)
    if save_error != OK:
        push_error("Could not save rendered world screenshot %s: %s" % [filename, save_error])
        return false
    print("WORLD_SCREENSHOT_OK: %s (%dx%d)" % [output_path, screenshot.get_width(), screenshot.get_height()])
    return true
