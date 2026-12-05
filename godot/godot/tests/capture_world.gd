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
    var viewport := get_root()

    for frame_index in range(24):
        await process_frame
        await physics_frame

    # The gameplay streamer intentionally keeps distant sectors unloaded around
    # the player. For the diagnostic overhead image, load the complete city so
    # the screenshot represents the authored world rather than the active bubble.
    var city := game_root.get_node_or_null("City") as Node3D
    var streamer := city.get_node_or_null("SectorStreamer") if city != null else null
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
    capture_camera.global_position = Vector3(112.0, 29.0, -100.0)
    capture_camera.look_at(Vector3(232.0, 12.0, 0.0), Vector3.UP)
    for frame_index in range(5):
        await process_frame
    if not _save_view(viewport, "SkyboundExplorer-Waterfront.png"):
        quit(5)
        return

    # Inspect the newly authored outer residential street instead of relying
    # only on distant skyline views. This is where the imported real-scale
    # family houses, cottages, townhouses and villas are placed.
    capture_camera.global_position = Vector3(108.0, 28.0, 242.0)
    capture_camera.look_at(Vector3(165.0, 7.0, 220.0), Vector3.UP)
    for frame_index in range(5):
        await process_frame
    if not _save_view(viewport, "SkyboundExplorer-Residential.png"):
        quit(6)
        return

    # Dedicated close-up captures verify the actual imported human and vehicle
    # meshes instead of judging them only at distant gameplay-camera scale.
    capture_camera.global_position = Vector3(2.4, 2.15, 93.6)
    capture_camera.look_at(Vector3(0.0, 1.0, 88.0), Vector3.UP)
    for frame_index in range(5):
        await process_frame
    if not _save_view(viewport, "SkyboundExplorer-Character.png"):
        quit(7)
        return

    capture_camera.global_position = Vector3(8.0, 3.2, -26.0)
    capture_camera.look_at(Vector3(4.0, 0.9, -20.0), Vector3.UP)
    for frame_index in range(5):
        await process_frame
    if not _save_view(viewport, "SkyboundExplorer-Vehicle.png"):
        quit(8)
        return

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
