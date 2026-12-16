extends Node3D
signal indexing_completed
## Distance-based sector streaming. Packed sectors are removed from the live
## scene tree outside the unload radius and reinstantiated when approached.
## If a generated sector cannot be packed safely, it falls back to visibility
## and collision deactivation rather than risking lost world geometry.

@export_range(48.0, 160.0, 8.0) var sector_size: float = 96.0
@export_range(100.0, 280.0, 10.0) var load_radius: float = 190.0
@export_range(140.0, 360.0, 10.0) var unload_radius: float = 230.0
@export_range(0.1, 1.0, 0.1) var update_interval: float = 0.4

var city: Node3D
var player: Node3D
var accumulator: float = 0.0
var sector_nodes: Dictionary = {}
var sector_centers: Dictionary = {}
var packed_sectors: Dictionary = {}
var active_instances: Dictionary = {}
var fallback_nodes: Dictionary = {}
var node_original_visibility: Dictionary = {}
var visibility_only_nodes: Dictionary = {}
var visibility_only_collision_nodes: Dictionary = {}
var body_collision_state: Dictionary = {}
var active_sectors: Dictionary = {}
var indexing_started: bool = false
var indexing: bool = false
var indexing_finished: bool = false

func configure(city_root: Node3D, player_node: Node3D) -> void:
    if indexing_started:
        return
    city = city_root
    player = player_node
    indexing_started = true
    indexing = true
    call_deferred("_index_city_props")

func is_indexing_complete() -> bool:
    return indexing_finished

func _process(delta: float) -> void:
    if indexing or not indexing_finished:
        return
    if not is_instance_valid(city) or not is_instance_valid(player):
        return
    accumulator += delta
    if accumulator < update_interval:
        return
    accumulator = 0.0
    _update_active_sectors()

func _index_city_props() -> void:
    if not is_instance_valid(city) or not is_instance_valid(player):
        indexing = false
        indexing_finished = true
        indexing_completed.emit()
        return
    var grouped: Dictionary = {}
    var inspected_nodes := 0
    for child in city.get_children():
        if not (child is Node3D):
            continue
        var node := child as Node3D
        if not _is_streamable_node(node):
            continue
        var key := _sector_key(node.global_position)
        if not grouped.has(key):
            grouped[key] = []
        grouped[key].append(node)
        sector_centers[key] = _sector_center(key)
        inspected_nodes += 1
        if inspected_nodes % 24 == 0:
            await get_tree().process_frame

    # Serialize one sector per rendered frame. Packing a complete imported
    # district can be CPU-heavy; yielding between sectors keeps Android responsive.
    for key_variant in grouped.keys():
        var key: Vector2i = key_variant
        var nodes: Array = grouped[key]
        var contains_large_vinish_district := false
        for node_variant in nodes:
            var candidate := node_variant as Node3D
            if candidate != null and candidate.name.begins_with("VinishDistrict_"):
                contains_large_vinish_district = true
                break

        if contains_large_vinish_district:
            # Packing one complete imported city district serializes hundreds
            # of MeshInstance3D nodes in a single main-thread operation. Keep
            # the authored source hierarchy intact and switch only visibility
            # at sector boundaries; these GLB districts contain render meshes,
            # while gameplay collision parcels are maintained by CityGenerator.
            for node_variant in nodes:
                var node := node_variant as Node3D
                if not is_instance_valid(node):
                    continue
                var node_id := node.get_instance_id()
                node_original_visibility[node_id] = node.visible
                var collision_nodes := node.find_children("*", "CollisionObject3D", true, false)
                if node is CollisionObject3D:
                    collision_nodes.push_front(node)
                var indexed_collisions: Array[CollisionObject3D] = []
                for collision_variant in collision_nodes:
                    var collision := collision_variant as CollisionObject3D
                    if collision == null:
                        continue
                    var collision_id := collision.get_instance_id()
                    body_collision_state[collision_id] = {
                        "layer": collision.collision_layer,
                        "mask": collision.collision_mask
                    }
                    collision.set_deferred("collision_layer", 0)
                    collision.set_deferred("collision_mask", 0)
                    indexed_collisions.append(collision)
                visibility_only_nodes[node_id] = true
                visibility_only_collision_nodes[node_id] = indexed_collisions
                node.visible = false
            sector_nodes[key] = nodes
            fallback_nodes[key] = true
            await get_tree().process_frame
            continue

        var sector_root := Node3D.new()
        sector_root.name = "PackedSector_%d_%d" % [key.x, key.y]
        city.add_child(sector_root)
        for node_variant in nodes:
            var node := node_variant as Node3D
            if is_instance_valid(node):
                node.reparent(sector_root, true)
        _assign_packed_owners(sector_root, sector_root)
        var packed := PackedScene.new()
        var pack_error := packed.pack(sector_root)
        if pack_error == OK:
            packed_sectors[key] = packed
            sector_nodes[key] = []
            # The packed resource now owns a serialized copy. Freeing the
            # temporary hierarchy releases its live nodes and physics bodies.
            sector_root.free()
        else:
            push_warning("Sector %s could not be packed (error %d); using safe deactivation." % [str(key), pack_error])
            for node_variant in nodes:
                var node := node_variant as Node3D
                if is_instance_valid(node):
                    node.reparent(city, true)
                    _assign_packed_owners(city, node)
                    node_original_visibility[node.get_instance_id()] = node.visible
                    _cache_collision_state(node)
                    _set_sector_node_active(node, false)
            sector_nodes[key] = nodes
            fallback_nodes[key] = true
            sector_root.free()
        await get_tree().process_frame

    indexing = false
    indexing_finished = true
    _update_active_sectors()
    print("SECTOR_STREAMING_READY: indexed=%d packed=%d active=%d" % [sector_centers.size(), packed_sectors.size(), active_sectors.size()])
    indexing_completed.emit()

func _assign_packed_owners(root: Node, current: Node) -> void:
    for child in current.get_children():
        child.owner = root
        _assign_packed_owners(root, child)

func _is_streamable_node(node: Node3D) -> bool:
    var node_name := node.name
    # Keep the authored central park, waterfront, landmark buildings, tree
    # groups and globally batched road/terrain/lamp meshes resident. Stream
    # individual imported city buildings, street-furniture assemblies and the
    # industrial district by their actual authored scene-node names.
    return node_name.begins_with("ImportedCityBuilding_") \
        or node_name.begins_with("AuthoredStreetFurniture_") \
        or node_name.begins_with("Industrial") \
        or node_name.begins_with("VinishDistrict_")

func _sector_key(position: Vector3) -> Vector2i:
    return Vector2i(floori(position.x / sector_size), floori(position.z / sector_size))

func _sector_center(key: Vector2i) -> Vector3:
    return Vector3((float(key.x) + 0.5) * sector_size, 0.0, (float(key.y) + 0.5) * sector_size)

func _update_active_sectors() -> void:
    if not is_instance_valid(player):
        return
    for key_variant in sector_centers.keys():
        var key: Vector2i = key_variant
        var center: Vector3 = sector_centers[key]
        var distance := Vector2(center.x - player.global_position.x, center.z - player.global_position.z).length()
        var should_be_active := distance <= load_radius
        if active_sectors.has(key) and distance <= unload_radius:
            should_be_active = true
        if should_be_active and not active_sectors.has(key):
            _load_sector(key)
        elif not should_be_active and active_sectors.has(key):
            _unload_sector(key)

func _load_sector(key: Vector2i) -> void:
    if packed_sectors.has(key):
        var packed := packed_sectors[key] as PackedScene
        var instance := packed.instantiate() as Node3D if packed != null else null
        if instance == null:
            push_error("Could not instantiate packed city sector %s." % str(key))
            return
        city.add_child(instance)
        active_instances[key] = instance
    else:
        for node_variant in sector_nodes.get(key, []):
            var node := node_variant as Node3D
            if is_instance_valid(node):
                _set_sector_node_active(node, true)
    active_sectors[key] = true

func _unload_sector(key: Vector2i) -> void:
    if active_instances.has(key):
        var instance := active_instances[key] as Node3D
        if is_instance_valid(instance):
            instance.queue_free()
        active_instances.erase(key)
    elif fallback_nodes.has(key):
        for node_variant in sector_nodes.get(key, []):
            var node := node_variant as Node3D
            if is_instance_valid(node):
                _set_sector_node_active(node, false)
    active_sectors.erase(key)

func _cache_collision_state(root: Node) -> void:
    var stack: Array[Node] = [root]
    while not stack.is_empty():
        var node: Node = stack.pop_back()
        if node is CollisionShape3D:
            var shape := node as CollisionShape3D
            body_collision_state[shape.get_instance_id()] = {"disabled": shape.disabled}
        elif node is CollisionPolygon3D:
            var polygon := node as CollisionPolygon3D
            body_collision_state[polygon.get_instance_id()] = {"disabled": polygon.disabled}
        elif node is CollisionObject3D:
            var body := node as CollisionObject3D
            body_collision_state[body.get_instance_id()] = {"layer": body.collision_layer, "mask": body.collision_mask}
        for child in node.get_children():
            stack.append(child)

func _set_sector_node_active(root: Node3D, active: bool) -> void:
    var root_id := root.get_instance_id()
    root.visible = bool(node_original_visibility.get(root_id, true)) if active else false
    if visibility_only_nodes.has(root_id):
        var collision_nodes: Array = visibility_only_collision_nodes.get(root_id, [])
        for collision_variant in collision_nodes:
            var collision := collision_variant as CollisionObject3D
            if not is_instance_valid(collision):
                continue
            var collision_state: Dictionary = body_collision_state.get(collision.get_instance_id(), {})
            if collision_state.has("layer"):
                collision.set_deferred("collision_layer", int(collision_state["layer"]) if active else 0)
                collision.set_deferred("collision_mask", int(collision_state["mask"]) if active else 0)
        return
    var stack: Array[Node] = [root]
    while not stack.is_empty():
        var node: Node = stack.pop_back()
        if node is CollisionShape3D:
            var shape := node as CollisionShape3D
            var state: Dictionary = body_collision_state.get(shape.get_instance_id(), {})
            if state.has("disabled"):
                shape.set_deferred("disabled", bool(state["disabled"]) if active else true)
        elif node is CollisionPolygon3D:
            var polygon := node as CollisionPolygon3D
            var state: Dictionary = body_collision_state.get(polygon.get_instance_id(), {})
            if state.has("disabled"):
                polygon.set_deferred("disabled", bool(state["disabled"]) if active else true)
        elif node is CollisionObject3D:
            var body := node as CollisionObject3D
            var state: Dictionary = body_collision_state.get(body.get_instance_id(), {})
            if state.has("layer"):
                body.set_deferred("collision_layer", int(state["layer"]) if active else 0)
                body.set_deferred("collision_mask", int(state["mask"]) if active else 0)
        for child in node.get_children():
            stack.append(child)

func get_active_sector_count() -> int:
    return active_sectors.size()

func get_indexed_sector_count() -> int:
    return sector_centers.size()

func get_packed_sector_count() -> int:
    return packed_sectors.size()

func get_loaded_packed_sector_count() -> int:
    return active_instances.size()

func get_inactive_packed_sectors() -> Array[PackedScene]:
    var result: Array[PackedScene] = []
    for key_variant in packed_sectors.keys():
        var key: Vector2i = key_variant
        if active_instances.has(key):
            continue
        var packed := packed_sectors[key] as PackedScene
        if packed != null:
            result.append(packed)
    return result

func get_all_packed_sectors() -> Array[PackedScene]:
    var result: Array[PackedScene] = []
    for packed_variant in packed_sectors.values():
        var packed := packed_variant as PackedScene
        if packed != null:
            result.append(packed)
    return result
