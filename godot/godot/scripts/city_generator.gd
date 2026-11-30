extends Node3D
## Deterministic radial city blockout. Replace proxy meshes with licensed GLB kits in production.

@export var city_radius := 230.0
@export var ring_radii: Array[float] = [42.0, 88.0, 145.0, 205.0]
@export var radial_roads := 8
@export var seed_value := 73421

var rng := RandomNumberGenerator.new()
var ground_material := StandardMaterial3D.new()
var road_material := StandardMaterial3D.new()
var sidewalk_material := StandardMaterial3D.new()
var park_material := StandardMaterial3D.new()

func _ready() -> void:
    rng.seed = seed_value
    _setup_materials()
    _build_ground()
    _build_ring_roads()
    _build_radial_roads()
    _build_district_blocks()
    _build_central_plaza()
    _build_lighting()

func _setup_materials() -> void:
    ground_material.albedo_color = Color(0.19, 0.25, 0.20)
    road_material.albedo_color = Color(0.105, 0.115, 0.12)
    sidewalk_material.albedo_color = Color(0.48, 0.47, 0.42)
    park_material.albedo_color = Color(0.17, 0.34, 0.20)
    for material in [ground_material, road_material, sidewalk_material, park_material]:
        material.roughness = 0.92

func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, collision := false) -> StaticBody3D:
    var body := StaticBody3D.new()
    body.position = pos
    var mesh_instance := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    mesh_instance.mesh = mesh
    mesh_instance.material_override = material
    body.add_child(mesh_instance)
    if collision:
        var shape_node := CollisionShape3D.new()
        var shape := BoxShape3D.new()
        shape.size = size
        shape_node.shape = shape
        body.add_child(shape_node)
    parent.add_child(body)
    return body

func _build_ground() -> void:
    _box(self, Vector3(city_radius * 2.5, 1.0, city_radius * 2.5), Vector3(0, -0.65, 0), ground_material, true)

func _build_ring_roads() -> void:
    for radius in ring_radii:
        var segments := 96
        var road_width := 9.0
        for i in range(segments):
            var a0 := TAU * float(i) / segments
            var a1 := TAU * float(i + 1) / segments
            var mid := (a0 + a1) * 0.5
            var length := 2.0 * radius * sin(PI / segments) + 0.7
            var piece := _box(self, Vector3(road_width, 0.12, length), Vector3(cos(mid) * radius, -0.05, sin(mid) * radius), road_material)
            piece.rotation.y = -mid

func _build_radial_roads() -> void:
    for ray in range(radial_roads):
        var angle := TAU * float(ray) / radial_roads
        var length := city_radius * 2.0
        var road := _box(self, Vector3(8.0, 0.14, length), Vector3(cos(angle) * city_radius * 0.5, 0.0, sin(angle) * city_radius * 0.5), road_material)
        road.rotation.y = -angle
        var sidewalk_l := _box(self, Vector3(1.6, 0.18, length), Vector3(cos(angle) * city_radius * 0.5 + sin(angle) * 5.0, 0.04, sin(angle) * city_radius * 0.5 - cos(angle) * 5.0), sidewalk_material)
        sidewalk_l.rotation.y = -angle
        var sidewalk_r := _box(self, Vector3(1.6, 0.18, length), Vector3(cos(angle) * city_radius * 0.5 - sin(angle) * 5.0, 0.04, sin(angle) * city_radius * 0.5 + cos(angle) * 5.0), sidewalk_material)
        sidewalk_r.rotation.y = -angle

func _build_district_blocks() -> void:
    var radii := [58.0, 112.0, 173.0]
    for ring_index in range(radii.size()):
        var base_radius: float = radii[ring_index]
        var count := 48 if ring_index == 0 else 72
        for i in range(count):
            var angle := TAU * (float(i) + 0.5) / count
            var radius := base_radius + rng.randf_range(-7.0, 7.0)
            var sector_angle := fposmod(angle, TAU / radial_roads)
            if sector_angle < 0.10 or sector_angle > TAU / radial_roads - 0.10:
                continue
            var x := cos(angle) * radius
            var z := sin(angle) * radius
            var is_park := rng.randf() < (0.20 if ring_index == 2 else 0.08)
            if is_park:
                _box(self, Vector3(13, 0.22, 17), Vector3(x, 0.08, z), park_material)
            else:
                var height := rng.randf_range(9.0, 26.0) if ring_index == 0 else (rng.randf_range(6.0, 17.0) if ring_index == 1 else rng.randf_range(4.0, 10.0))
                var width := rng.randf_range(8.0, 13.0)
                var depth := rng.randf_range(8.0, 15.0)
                var facade := StandardMaterial3D.new()
                facade.albedo_color = [Color(0.55,0.51,0.44), Color(0.42,0.48,0.50), Color(0.62,0.58,0.50), Color(0.36,0.39,0.37)][rng.randi_range(0,3)]
                facade.roughness = 0.82
                _box(self, Vector3(width, height, depth), Vector3(x, height * 0.5, z), facade, true)

func _build_central_plaza() -> void:
    _box(self, Vector3(46, 0.25, 46), Vector3.ZERO, sidewalk_material)
    _box(self, Vector3(18, 0.3, 18), Vector3(0, 0.18, 0), park_material)

func _build_lighting() -> void:
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-48, -32, 0)
    sun.light_energy = 1.15
    sun.shadow_enabled = true
    add_child(sun)
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    env.sky = Sky.new()
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color(0.55, 0.62, 0.72)
    env.ambient_light_energy = 0.55
    var world := WorldEnvironment.new()
    world.environment = env
    add_child(world)
