extends Node3D
## Bounded police response and pursuit. Raise the wanted level from gameplay events
## through raise_wanted_level(); the number of active police units is capped.

@export var response_delay: float = 2.0
@export_range(1, 3, 1) var max_police_units: int = 2
@export var pursuit_speed: float = 13.5
@export var spawn_radius: float = 34.0
@export var lose_radius: float = 95.0

var player: Node3D
var wanted_level: int = 0
var response_timer: float = 0.0
var scan_accumulator: float = 0.0
var police_units: Array[CharacterBody3D] = []
const SCAN_INTERVAL := 0.20

func _ready() -> void:
    player = get_parent().get_node_or_null("Player") as Node3D

func _process(delta: float) -> void:
    if not is_instance_valid(player):
        return
    scan_accumulator += delta
    if scan_accumulator < SCAN_INTERVAL:
        return
    var step := scan_accumulator
    scan_accumulator = 0.0
    if wanted_level > 0:
        var nearest := INF
        for unit in police_units:
            if is_instance_valid(unit):
                nearest = minf(nearest, unit.global_position.distance_to(player.global_position))
        if police_units.is_empty() or nearest > lose_radius:
            response_timer += step
        else:
            response_timer = 0.0
        if response_timer >= response_delay and police_units.size() < min(max_police_units, wanted_level):
            _spawn_police_unit(police_units.size())
            response_timer = 0.0
        if not police_units.is_empty() and nearest > lose_radius * 1.8:
            response_timer += step
            if response_timer > 18.0:
                clear_wanted_level()
    _update_pursuit(step)

func raise_wanted_level(levels: int = 1) -> void:
    wanted_level = clampi(wanted_level + levels, 0, 3)
    response_timer = 0.0

func clear_wanted_level() -> void:
    wanted_level = 0
    response_timer = 0.0
    for unit in police_units:
        if is_instance_valid(unit):
            unit.queue_free()
    police_units.clear()

func _spawn_police_unit(index: int) -> void:
    var angle := PI + TAU * float(index) / float(maxi(1, max_police_units))
    var unit := CharacterBody3D.new()
    unit.name = "PolicePursuit_%02d" % index
    unit.collision_layer = 2
    unit.collision_mask = 1
    unit.position = player.global_position + Vector3(cos(angle), 0.0, sin(angle)) * spawn_radius
    var collision := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(2.0, 1.4, 4.2)
    collision.shape = box
    collision.position.y = 0.7
    unit.add_child(collision)
    var path := "res://assets/vehicles/police.glb"
    var packed := load(path) as PackedScene if ResourceLoader.exists(path) else null
    if packed != null:
        var model := packed.instantiate() as Node3D
        if model != null:
            model.name = "PoliceVehicleGLB"
            model.scale = Vector3.ONE * 1.0
            unit.add_child(model)
    if unit.get_node_or_null("PoliceVehicleGLB") == null:
        push_warning("PoliceManager: police GLB missing; using minimal fallback.")
        var fallback := MeshInstance3D.new()
        var mesh := BoxMesh.new()
        mesh.size = Vector3(1.9, 0.7, 4.0)
        fallback.mesh = mesh
        fallback.position.y = 0.6
        var material := StandardMaterial3D.new()
        material.albedo_color = Color(0.06, 0.12, 0.22)
        fallback.material_override = material
        unit.add_child(fallback)
    add_child(unit)
    police_units.append(unit)

func _update_pursuit(delta: float) -> void:
    for unit in police_units:
        if not is_instance_valid(unit):
            continue
        var offset := player.global_position - unit.global_position
        offset.y = 0.0
        if offset.length_squared() < 0.1:
            continue
        var direction := offset.normalized()
        unit.velocity = direction * pursuit_speed
        unit.move_and_slide()
        unit.rotation.y = lerp_angle(unit.rotation.y, atan2(direction.x, direction.z), minf(1.0, delta * 4.5))
