extends Node
## Low-cost dynamic weather: clear, overcast, rain and mist.
## Rain uses a capped CPU particle emitter; no screen-space post-processing.

@export_range(90.0, 900.0, 30.0) var weather_cycle_seconds: float = 360.0
@export_range(0.1, 2.0, 0.1) var update_interval: float = 0.5
@export var enable_dynamic_weather: bool = true

var environment: Environment
var road_material: StandardMaterial3D
var player: Node3D
var rain_particles: CPUParticles3D
var timer: float = 0.0
var update_timer: float = 0.0
var weather_index: int = 0
var weather_blend: float = 0.0
var weather_targets: Array[Dictionary] = [
    {"name": "Clear", "fog": 0.00045, "wetness": 0.98, "metallic": 0.0, "tint": Color(0.62, 0.70, 0.75)},
    {"name": "Overcast", "fog": 0.0025, "wetness": 0.80, "metallic": 0.025, "tint": Color(0.52, 0.60, 0.67)},
    {"name": "Rain", "fog": 0.0065, "wetness": 0.62, "metallic": 0.10, "tint": Color(0.39, 0.49, 0.58)},
    {"name": "Mist", "fog": 0.018, "wetness": 0.92, "metallic": 0.015, "tint": Color(0.65, 0.70, 0.72)}
]

func _ready() -> void:
    var city := get_parent()
    if city == null:
        return
    var world := city.get_node_or_null("WorldEnvironment") as WorldEnvironment
    if world != null:
        environment = world.environment
    road_material = city.get("road_mat") as StandardMaterial3D
    player = city.get_parent().get_node_or_null("Player") as Node3D
    _create_rain_emitter()

func _create_rain_emitter() -> void:
    rain_particles = CPUParticles3D.new()
    rain_particles.name = "RainParticles"
    rain_particles.amount = 160
    rain_particles.lifetime = 1.1
    rain_particles.emitting = false
    rain_particles.local_coords = true
    rain_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
    rain_particles.emission_box_extents = Vector3(18.0, 7.0, 18.0)
    rain_particles.direction = Vector3(0.0, -1.0, 0.0)
    rain_particles.spread = 4.0
    rain_particles.gravity = Vector3(0.0, -18.0, 0.0)
    rain_particles.initial_velocity_min = 13.0
    rain_particles.initial_velocity_max = 18.0
    rain_particles.fixed_fps = 30
    rain_particles.fract_delta = true
    var drop_mesh := BoxMesh.new()
    drop_mesh.size = Vector3(0.018, 0.42, 0.018)
    rain_particles.mesh = drop_mesh
    var drop_material := StandardMaterial3D.new()
    drop_material.albedo_color = Color(0.48, 0.63, 0.72, 0.72)
    drop_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    drop_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    rain_particles.material_override = drop_material
    add_child(rain_particles)

func _process(delta: float) -> void:
    if not enable_dynamic_weather or environment == null:
        return
    timer += delta
    update_timer += delta
    if is_instance_valid(player) and rain_particles != null:
        rain_particles.global_position = player.global_position + Vector3(0.0, 7.0, 0.0)
    if update_timer < update_interval:
        return
    var step := update_timer
    update_timer = 0.0
    var cycle_position := fposmod(timer, weather_cycle_seconds) / weather_cycle_seconds
    var next_index := int(floor(cycle_position * float(weather_targets.size())))
    if next_index != weather_index:
        weather_index = next_index
        weather_blend = 0.0
    weather_blend = minf(1.0, weather_blend + step / 18.0)
    var target: Dictionary = weather_targets[weather_index]
    environment.fog_enabled = weather_index != 0
    environment.fog_density = lerpf(environment.fog_density, float(target["fog"]), weather_blend * 0.14)
    environment.fog_light_color = environment.fog_light_color.lerp(target["tint"], weather_blend * 0.14)
    if road_material != null:
        road_material.roughness = lerpf(road_material.roughness, float(target["wetness"]), weather_blend * 0.14)
        road_material.metallic = lerpf(road_material.metallic, float(target["metallic"]), weather_blend * 0.14)
    if rain_particles != null:
        rain_particles.emitting = weather_index == 2

func get_weather_name() -> String:
    return str(weather_targets[weather_index]["name"])
