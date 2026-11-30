extends SceneTree
## Captures a frame rendered by the actual Godot game scene (not an illustration).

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

    # Allow procedural city generation, camera activation, and physics to settle.
    for frame_index in range(90):
        await process_frame
        await physics_frame

    var viewport := get_root()
    var screenshot := viewport.get_texture().get_image()
    if screenshot.is_empty():
        push_error("The game viewport returned an empty image.")
        quit(3)
        return

    screenshot.convert(Image.FORMAT_RGBA8)
    var output_path := OS.get_environment("GITHUB_WORKSPACE").path_join("build/SkyboundExplorer-World.png")
    var save_error := screenshot.save_png(output_path)
    if save_error != OK:
        push_error("Could not save rendered world screenshot: %s" % save_error)
        quit(4)
        return

    print("WORLD_SCREENSHOT_OK: %s (%dx%d)" % [output_path, screenshot.get_width(), screenshot.get_height()])
    quit()
