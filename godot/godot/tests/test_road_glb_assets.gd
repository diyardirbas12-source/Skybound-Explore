extends SceneTree

const ROAD_ASSETS: Array[String] = [
    "res://assets/roads/four_lane_city_road.glb",
    "res://assets/roads/scramble_crossing_junction.glb"
]

func _initialize() -> void:
    for asset_path in ROAD_ASSETS:
        var packed := load(asset_path) as PackedScene
        if packed == null:
            push_error("Road GLB did not import as PackedScene: " + asset_path)
            quit(1)
            return
        var root := packed.instantiate()
        if root == null:
            push_error("Road GLB failed to instantiate: " + asset_path)
            quit(1)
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
            push_error("Road GLB contains no imported mesh surfaces: " + asset_path)
            quit(1)
            return
        print("ROAD_GLB_LOAD_OK: ", asset_path, " mesh_nodes=", mesh_count)
    print("AUTHORED_ROAD_GLB_TEST_PASSED")
    quit(0)
