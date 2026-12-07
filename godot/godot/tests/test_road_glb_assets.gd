extends SceneTree

var checked_assets := 0
var failed_assets: Array[String] = []

func _initialize() -> void:
    _scan_glb_directory("res://assets")
    if not failed_assets.is_empty():
        for failure in failed_assets:
            push_error(failure)
        print("AUTHORED_GLB_RUNTIME_IMPORT_FAILED: ", failed_assets.size(), " asset(s) failed")
        quit(1)
        return
    if checked_assets == 0:
        push_error("No authored GLB assets were found under res://assets")
        quit(1)
        return
    print("AUTHORED_GLB_RUNTIME_IMPORT_PASSED: ", checked_assets, " GLB assets loaded and instantiated with mesh surfaces")
    quit(0)

func _scan_glb_directory(directory_path: String) -> void:
    var directory := DirAccess.open(directory_path)
    if directory == null:
        failed_assets.append("Cannot open authored asset directory: " + directory_path)
        return
    directory.list_dir_begin()
    var entry := directory.get_next()
    while not entry.is_empty():
        if entry != "." and entry != "..":
            var child_path := directory_path.path_join(entry)
            if directory.current_is_dir():
                _scan_glb_directory(child_path)
            elif entry.to_lower().ends_with(".glb"):
                _verify_glb(child_path)
        entry = directory.get_next()
    directory.list_dir_end()

func _verify_glb(asset_path: String) -> void:
    var packed := ResourceLoader.load(asset_path) as PackedScene
    if packed == null:
        failed_assets.append("GLB did not import/load as PackedScene: " + asset_path)
        return
    var root := packed.instantiate()
    if root == null:
        failed_assets.append("GLB failed to instantiate: " + asset_path)
        return
    var meshes := root.find_children("*", "MeshInstance3D", true, false)
    if root is MeshInstance3D:
        meshes.push_front(root)
    var mesh_count := 0
    for node in meshes:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance != null and mesh_instance.mesh != null:
            mesh_count += 1
    root.free()
    if mesh_count == 0:
        failed_assets.append("GLB contains no imported mesh surfaces: " + asset_path)
        return
    checked_assets += 1
