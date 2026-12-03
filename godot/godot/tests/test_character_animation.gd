extends SceneTree
## Verifies the hero GLB has a rig and authored locomotion clips that animate bones.

func _initialize() -> void:
    call_deferred("_verify_character")

func _verify_character() -> void:
    var packed := load("res://assets/people/casual-man.glb") as PackedScene
    if packed == null:
        push_error("CHARACTER_ANIMATION_FAIL: casual-man.glb could not be loaded.")
        quit(2)
        return

    var character := packed.instantiate()
    get_root().add_child(character)
    await process_frame

    var skeleton := _find_node_of_type(character, "Skeleton3D") as Skeleton3D
    var player := _find_node_of_type(character, "AnimationPlayer") as AnimationPlayer
    if skeleton == null:
        push_error("CHARACTER_ANIMATION_FAIL: hero GLB has no Skeleton3D.")
        quit(3)
        return
    if player == null:
        push_error("CHARACTER_ANIMATION_FAIL: hero GLB has no AnimationPlayer.")
        quit(4)
        return

    var names := player.get_animation_list()
    var idle := _find_clip(names, ["idle", "stand"])
    var walk := _find_clip(names, ["walk"])
    var run := _find_clip(names, ["run", "sprint"])
    print("CHARACTER_ANIMATION_CLIPS: ", names)
    print("CHARACTER_SKELETON_BONES: ", skeleton.get_bone_count())

    if idle == &"" or walk == &"" or run == &"":
        push_error("CHARACTER_ANIMATION_FAIL: idle, walk and run clips are all required.")
        quit(5)
        return

    for clip_name in [walk, run]:
        var clip := player.get_animation(clip_name)
        var bone_tracks := 0
        for track_index in range(clip.get_track_count()):
            var track_path := String(clip.track_get_path(track_index))
            if track_path.contains(":") or track_path.contains("Skeleton3D"):
                bone_tracks += 1
        print("CHARACTER_BONE_TRACKS: ", clip_name, " = ", bone_tracks)
        if bone_tracks < 4:
            push_error("CHARACTER_ANIMATION_FAIL: locomotion clip has too few skeleton/bone tracks: " + String(clip_name))
            quit(6)
            return

    print("CHARACTER_ANIMATION_OK: rig, idle, walk, run and skeletal tracks verified.")
    quit(0)

func _find_node_of_type(root: Node, type_name: String) -> Node:
    if root.is_class(type_name):
        return root
    for child in root.get_children():
        var found := _find_node_of_type(child, type_name)
        if found != null:
            return found
    return null

func _find_clip(names: PackedStringArray, keywords: Array[String]) -> StringName:
    for keyword in keywords:
        for clip_name in names:
            if clip_name.to_lower().contains(keyword):
                return StringName(clip_name)
    return &""
