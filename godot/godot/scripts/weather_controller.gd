extends Node
## Low-cost weather director: clear, overcast, rain and fog with smooth transitions.
## Uses environment fog and ambient lighting; avoids expensive mobile post effects.

@export_range(90.0, 900.0, 30.0) var weather_cycle_seconds: float = 360.0
@export_range(0.1, 2.0, 0.1) var update_interval: float = 0.5
@export var enable_dynamic_weather: bool = true

var environment: Environment
var sun: DirectionalLight3D
var timer: float = 0.0
var update_timer: float = 0.0
var weather_index: int = 0
var weather_blend: float = 0.0
var weather_targets: Array[Dictionary] = [
    {"name": "Clear", "fog": 0.000, "ambient": 1.0, "sun": 1.0, "tint": Color(0.70, 0.78, 0.86)},
    {"name": "Overcast", "fog": 0.004, "ambient": 0.82, "sun": 0.72, "tint": Color(0.52, 0.59, 0.66)},
    {"name": "Rain", "fog": 0.012, "ambient": 0.62, "sun": 0.48, "tint": Color(0.40, 0.48, 0.56)},
    {"name": "Mist", "fog": 0.020, "ambient": 0.70, "sun": 0.58, "tint": Color(0.62, 0.67, 0.70)}
]

func _ready() -> void:
    var city := get_parent()
    if city != null:
        var world := city.get_node_or_null("WorldEnvironment") as WorldEnvironment
        if world != null:
            environment = world.environment
        for child in city.get_children():
            if child is DirectionalLight3D:
                sun = child as DirectionalLight3D
                break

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
    var fog_target := float(target["fog"])
    var ambient_target := float(target["ambient"])
    var sun_target := float(target["sun"])
    environment.fog_enabled = fog_target > 0.001
    environment.fog_density = lerpf(environment.fog_density, fog_target, weather_blend * 0.12)
    environment.ambient_light_energy = lerpf(environment.ambient_light_energy, ambient_target, weather_blend * 0.12)
    environment.ambient_light_color = environment.ambient_light_color.lerp(target["tint"], weather_blend * 0.12)
    if sun != null:
        sun.light_energy = lerpf(sun.light_energy, sun_target, weather_blend * 0.12)

func get_weather_name() -> String:
    return str(weather_targets[weather_index]["name"])
