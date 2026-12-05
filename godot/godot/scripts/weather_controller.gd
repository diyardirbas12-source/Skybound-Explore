extends Node
## Low-cost dynamic weather: clear, overcast, rain and mist.
## Weather transitions use atmospheric fog and wet-road response; no generated particle mesh.

@export_range(90.0, 900.0, 30.0) var weather_cycle_seconds: float = 360.0
@export_range(0.1, 2.0, 0.1) var update_interval: float = 0.5
@export var enable_dynamic_weather: bool = true

var environment: Environment
var road_material: StandardMaterial3D
var player: Node3D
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

func _process(delta: float) -> void:
    if not enable_dynamic_weather or environment == null:
        return
    timer += delta
    update_timer += delta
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

func get_weather_name() -> String:
    return str(weather_targets[weather_index]["name"])
