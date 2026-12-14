extends Node3D
## Five traversable interiors assembled from authored CC0 GLB scenes.

const EXTERIOR_LANDMARKS: Array[String] = [
    "CIVICHOUSE_Enterable",
    "MARKETHALL_Enterable",
    "COMMUNITYHOUSE_Enterable",
    "CLINIC_Enterable",
    "AUTOWORKSHOP_Enterable"
]
const INTERIOR_ORIGINS: Array[Vector3] = [
    Vector3(500.0, 0.0, 500.0),
    Vector3(500.0, 0.0, 540.0),
    Vector3(500.0, 0.0, 580.0),
    Vector3(500.0, 0.0, 620.0),
    Vector3(500.0, 0.0, 660.0)
]
const INTERIOR_MODELS: Array[String] = [
    "res://assets/interiors/civic_house.glb",
    "res://assets/interiors/market_hall.glb",
    "res://assets/interiors/community_house.glb",
    "res://assets/interiors/clinic.glb",
    "res://assets/interiors/auto_workshop.glb"
]
# Uniform scales preserve the authored proportions while matching the existing
# doorway and player-clearance envelope. Depths follow each source model's bounds.
const INTERIOR_SCALES: Array[float] = [1.90, 0.78, 1.95, 1.44, 0.70]
const INTERIOR_DEPTHS: Array[float] = [8.0, 10.8, 8.0, 8.9, 10.2]
const ROOM_WIDTH := 11.8
const ROOM_HEIGHT := 5.5
const DOOR_OPENING_WIDTH := 3.6
const INTERACTION_DISTANCE := 4.2

var inside := false
var current_building_index := -1
var saved_position := Vector3.ZERO
var saved_rotation := Vector3.ZERO
var interior_root: Node3D

func _ready() -> void:
    for index in range(INTERIOR_ORIGINS.size()):
        _build_room(index)

func get_door_position(index: int) -> Vector3:
    if index < 0 or index >= EXTERIOR_LANDMARKS.size():
        return Vector3(INF, 0.0, INF)
    var city := get_parent().get_node_or_null("City") as Node3D
    if city == null:
        return Vector3(INF, 0.0, INF)
    var landmark := city.get_node_or_null(EXTERIOR_LANDMARKS[index]) as Node3D
    if landmark == null:
        return Vector3(INF, 0.0, INF)
    var door_marker := landmark.get_node_or_null("LandmarkDoor") as Marker3D
    if door_marker == null:
        return Vector3(INF, 0.0, INF)
    return door_marker.global_position

func get_exit_position(index: int) -> Vector3:
    return INTERIOR_ORIGINS[index] + Vector3(0.0, 1.05, -4.6)

func get_interior_origin(index: int) -> Vector3:
    return INTERIOR_ORIGINS[index]

func is_inside_building() -> bool:
    return inside

func try_interact(player: CharacterBody3D) -> bool:
    if not is_instance_valid(player):
        return false
    if inside:
        if player.global_position.distance_to(get_exit_position(current_building_index)) <= INTERACTION_DISTANCE:
            _leave(player)
            return true
        return false
    for index in range(EXTERIOR_LANDMARKS.size()):
        var door_position := get_door_position(index)
        if not is_finite(door_position.x) or not is_finite(door_position.z):
            continue
        if player.global_position.distance_to(door_position) <= INTERACTION_DISTANCE:
            _enter(player, index)
            return true
    return false

func _enter(player: CharacterBody3D, index: int) -> void:
    saved_position = player.global_position
    saved_rotation = player.global_rotation
    current_building_index = index
    inside = true
    player.velocity = Vector3.ZERO
    player.global_position = INTERIOR_ORIGINS[index] + Vector3(0.0, 1.05, -1.0)
    player.global_rotation = Vector3.ZERO

func _leave(player: CharacterBody3D) -> void:
    inside = false
    player.velocity = Vector3.ZERO
    player.global_position = saved_position + Vector3(0.0, 0.05, 0.0)
    player.global_rotation = saved_rotation
    current_building_index = -1

func _build_room(index: int) -> void:
    var root := Node3D.new()
    root.name = ["CivicHouseInterior", "MarketHallInterior", "CommunityHouseInterior", "ClinicInterior", "AutoWorkshopInterior"][index]
    root.position = INTERIOR_ORIGINS[index]

    var packed := load(INTERIOR_MODELS[index]) as PackedScene
    if packed == null:
        push_error("Mandatory authored interior GLB failed to load: " + INTERIOR_MODELS[index])
        root.free()
        return
    var model := packed.instantiate() as Node3D
    if model == null:
        push_error("Mandatory authored interior GLB root is not Node3D: " + INTERIOR_MODELS[index])
        root.free()
        return
    var bounds := _get_local_mesh_bounds(model)
    if bounds.size.length() < 0.1:
        push_error("Mandatory authored interior GLB has no measurable mesh bounds: " + INTERIOR_MODELS[index])
        model.free()
        root.free()
        return

    var uniform_scale: float = INTERIOR_SCALES[index]
    model.name = "AuthoredInteriorGLB"
    model.scale = Vector3.ONE * uniform_scale
    model.position = Vector3(
        -bounds.get_center().x * uniform_scale,
        -bounds.position.y * uniform_scale,
        -bounds.get_center().z * uniform_scale
    )
    model.rotation.y = PI
    root.add_child(model)
    _build_physics_shell(root, INTERIOR_DEPTHS[index])

    var ceiling_light := OmniLight3D.new()
    ceiling_light.name = "InteriorCeilingLight"
    ceiling_light.position = Vector3(0.0, 4.65, 0.0)
    ceiling_light.light_color = Color(1.0, 0.84, 0.68) if index != 3 else Color(0.76, 0.88, 1.0)
    ceiling_light.light_energy = 1.0
    ceiling_light.omni_range = 13.0
    ceiling_light.shadow_enabled = false
    root.add_child(ceiling_light)
    add_child(root)

func _build_physics_shell(root: Node3D, depth: float) -> void:
    # Collision-only volumes preserve floor support, side-wall blocking and a
    # clear front doorway. No visible primitive meshes are created.
    _add_collision_box(root, "RoomFloorCollision", Vector3(ROOM_WIDTH, 0.20, depth), Vector3(0.0, -0.10, 0.0))
    _add_collision_box(root, "RoomLeftWallCollision", Vector3(0.20, ROOM_HEIGHT, depth), Vector3(-ROOM_WIDTH * 0.5, ROOM_HEIGHT * 0.5, 0.0))
    _add_collision_box(root, "RoomRightWallCollision", Vector3(0.20, ROOM_HEIGHT, depth), Vector3(ROOM_WIDTH * 0.5, ROOM_HEIGHT * 0.5, 0.0))
    _add_collision_box(root, "RoomRearWallCollision", Vector3(ROOM_WIDTH, ROOM_HEIGHT, 0.20), Vector3(0.0, ROOM_HEIGHT * 0.5, depth * 0.5))
    var side_width := (ROOM_WIDTH - DOOR_OPENING_WIDTH) * 0.5
    var front_z := -depth * 0.5
    for side in [-1.0, 1.0]:
        var x_position: float = float(side) * (DOOR_OPENING_WIDTH * 0.5 + side_width * 0.5)
        _add_collision_box(root, "RoomFrontWallCollision_%s" % str(side), Vector3(side_width, ROOM_HEIGHT, 0.20), Vector3(x_position, ROOM_HEIGHT * 0.5, front_z))

func _add_collision_box(parent: Node3D, node_name: String, dimensions: Vector3, local_position: Vector3) -> void:
    var body := StaticBody3D.new()
    body.name = node_name
    body.position = local_position
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = dimensions
    collision.shape = shape
    body.add_child(collision)
    parent.add_child(body)

func _get_local_mesh_bounds(root: Node3D) -> AABB:
    var accumulator: Dictionary = {"found": false, "bounds": AABB()}
    _collect_mesh_bounds(root, Transform3D.IDENTITY, accumulator)
    var bounds: AABB = accumulator["bounds"]
    return bounds

func _collect_mesh_bounds(node: Node, parent_transform: Transform3D, accumulator: Dictionary) -> void:
    var current_transform := parent_transform
    if node is Node3D:
        current_transform = parent_transform * (node as Node3D).transform
    if node is MeshInstance3D:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance.mesh != null:
            var transformed_bounds: AABB = mesh_instance.mesh.get_aabb() * current_transform
            if not bool(accumulator["found"]):
                accumulator["bounds"] = transformed_bounds
                accumulator["found"] = true
            else:
                var combined: AABB = accumulator["bounds"]
                accumulator["bounds"] = combined.merge(transformed_bounds)
    for child in node.get_children():
        _collect_mesh_bounds(child, current_transform, accumulator)
