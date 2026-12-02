extends Node3D
## Spatial activation streamer for prebuilt city props and building collision.
## Geometry is generated deterministically once; distant sectors are hidden and
## their physics proxies disabled, then reactivated as the player approaches.

@export_range(48.0, 160.0, 8.0) var sector_size: float = 96.0
@export_range(100.0, 280.0, 10.0) var load_radius: float = 190.0
@export_range(140.0, 360.0, 10.0) var unload_radius: float = 230.0
@export_range(0.1, 1.0, 0.1) var update_interval: float = 0.4

var city: Node3D
var player: Node3D
var accumulator: float = 0.0
var sector_nodes: Dictionary = {}
var node_original_visibility: Dictionary = {}
var body_collision_state: Dictionary = {}
var active_sectors: Dictionary = {}

func configure(city_root: Node3D, player_node: Node3D) -> void:
    city = city_root
    player = player_node
    _index_city_props()

func _ready() -> void:
    set_process(true)

func _process(delta: float) -> void:
    if not is_instance_valid(city) or not is_instance_valid(player):
        return
    accumulator += delta
    if accumulator < update_interval:
        return
    accumulator = 0.0
    _update_active_sectors()

func _index_city_props() -> void:
    if not is_instance_valid(city):
        return
    for child in city.get_children():
        if not (child is Node3D):
            continue
        var node := child as Node3D
        if not _is_streamable_node(node):
            continue
        var key := _sector_key(node.global_position)
        if not sector_nodes.has(key):
            sector_nodes[key] = []
        sector_nodes[key].append(node)
        node_original_visibility[node.get_instance_id()] = node.visible
        _cache_collision_state(node)

func _is_streamable_node(node: Node3D) -> bool:
    var node_name := node.name
    return node_name == "DetailedProceduralBuilding"         or node_name.begins_with("Imported")         or node_name.begins_with("NaturalBroadleafTree")         or node_name.begins_with("Park")         or node_name.begins_with("Plaza")         or node_name.begins_with("BusShelter")         or node_name.begins_with("Industrial")         or node_name.begins_with("PolyHavenStreetLamp")

func _sector_key(position: Vector3) -> Vector2i:
    return Vector2i(floori(position.x / sector_size), floori(position.z / sector_size))

func _cache_collision_state(root: Node) -> void:
    var stack: Array[Node] = [root]
    while not stack.is_empty():
        var node := stack.pop_back()
        if node is CollisionShape3D:
            var shape := node as CollisionShape3D
            body_collision_state[shape.get_instance_id()] = {"disabled": shape.disabled}
        elif node is CollisionPolygon3D:
            var polygon := node as CollisionPolygon3D
            body_collision_state[polygon.get_instance_id()] = {"disabled": polygon.disabled}
        elif node is CollisionObject3D:
            var body := node as CollisionObject3D
            body_collision_state[body.get_instance_id()] = {
                "layer": body.collision_layer,
                "mask": body.collision_mask
            }
        for child in node.get_children():
            stack.append(child)

func _update_active_sectors() -> void:
    var player_key := _sector_key(player.global_position)
    var new_active: Dictionary = {}
    var radius_cells := ceili(load_radius / sector_size)
    for x in range(-radius_cells, radius_cells + 1):
        for z in range(-radius_cells, radius_cells + 1):
            var key := player_key + Vector2i(x, z)
            var center := Vector3((float(key.x) + 0.5) * sector_size, 0.0, (float(key.y) + 0.5) * sector_size)
            if Vector2(center.x - player.global_position.x, center.z - player.global_position.z).length() <= load_radius + sector_size * 0.72:
                new_active[key] = true

    for key in sector_nodes.keys():
        var nodes: Array = sector_nodes[key]
        var should_be_active := new_active.has(key)
        if not should_be_active and active_sectors.has(key):
            var center := Vector3((float(key.x) + 0.5) * sector_size, 0.0, (float(key.y) + 0.5) * sector_size)
            should_be_active = Vector2(center.x - player.global_position.x, center.z - player.global_position.z).length() < unload_radius
        if active_sectors.has(key) == should_be_active:
            continue
        for node in nodes:
            if is_instance_valid(node):
                _set_sector_node_active(node, should_be_active)
        if should_be_active:
            active_sectors[key] = true
        else:
            active_sectors.erase(key)

func _set_sector_node_active(root: Node3D, active: bool) -> void:
    root.visible = bool(node_original_visibility.get(root.get_instance_id(), true)) if active else false
    var stack: Array[Node] = [root]
    while not stack.is_empty():
        var node := stack.pop_back()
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
    return sector_nodes.size()
