extends RefCounted
class_name CharacterAssembler
## Attaches separately exported, identically rigged MakeHuman GLB parts to one shared skeleton.

static func find_skeleton(root_node: Node) -> Skeleton3D:
    if root_node is Skeleton3D:
        return root_node as Skeleton3D
    for child in root_node.get_children():
        var found := find_skeleton(child)
        if found != null:
            return found
    return null

static func find_animation_player(root_node: Node) -> AnimationPlayer:
    if root_node is AnimationPlayer:
        return root_node as AnimationPlayer
    for child in root_node.get_children():
        var found := find_animation_player(child)
        if found != null:
            return found
    return null

static func attach_skinned_parts(character_root: Node3D, paths: PackedStringArray) -> int:
    var target_skeleton := find_skeleton(character_root)
    if target_skeleton == null:
        push_warning("CharacterAssembler: target character has no Skeleton3D.")
        return 0

    var attached_mesh_count := 0
    for asset_path in paths:
        var packed := load(asset_path) as PackedScene
        if packed == null:
            push_warning("CharacterAssembler: missing skinned part: " + asset_path)
            continue
        var part_root := packed.instantiate() as Node3D
        if part_root == null:
            push_warning("CharacterAssembler: GLB root is not Node3D: " + asset_path)
            continue
        character_root.add_child(part_root)
        var mesh_nodes := part_root.find_children("*", "MeshInstance3D", true, false)
        if part_root is MeshInstance3D:
            mesh_nodes.push_front(part_root)
        var moved_meshes: Array[MeshInstance3D] = []
        for mesh_node in mesh_nodes:
            var mesh_instance := mesh_node as MeshInstance3D
            if mesh_instance == null or mesh_instance.mesh == null or mesh_instance.skin == null:
                continue
            mesh_instance.reparent(character_root, true)
            mesh_instance.skeleton = mesh_instance.get_path_to(target_skeleton)
            moved_meshes.append(mesh_instance)
            attached_mesh_count += 1
        part_root.queue_free()
        if moved_meshes.is_empty():
            push_warning("CharacterAssembler: no skinned MeshInstance3D found in " + asset_path)
    return attached_mesh_count
