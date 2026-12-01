extends SceneTree
## Captures actual rendered views of the base city, derelict district and waterfront.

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
    if not _save_view(viewport, "SkyboundExplorer-World.png"):
        quit(3)
        return

    # Freeze the player controller after the baseline capture. The camera remains
    # parented to the player, so teleporting the body updates the real gameplay view
    # without waiting for unnecessary physics steps between static screenshots.
    player.set_physics_process(false)
    player.velocity = Vector3.ZERO

    # Face the western derelict block so its damaged shells, hanging vines and rubble
    # are visible in a separate real-game capture.
    player.global_position = Vector3(-118.0, 1.2, 0.0)
    player.rotation.y = PI * 0.5
    for frame_index in range(3):
        await process_frame
    if not _save_view(viewport, "SkyboundExplorer-Ruins.png"):
        quit(4)
        return

    # Face east from the outer road to frame the modern residential waterfront
    # with the promenade, seawall and sea behind the buildings.
    player.global_position = Vector3(190.0, 1.2, 0.0)
    player.rotation.y = -PI * 0.5
    for frame_index in range(3):
        await process_frame
    if not _save_view(viewport, "SkyboundExplorer-Waterfront.png"):
        quit(5)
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
