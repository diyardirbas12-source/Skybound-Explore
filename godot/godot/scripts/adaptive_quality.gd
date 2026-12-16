extends Node
## Hysteretic mobile quality governor. Uses smoothed frame time to avoid
## quality oscillation and keeps the low-memory Android preset conservative.

@export var enabled: bool = true
@export_range(1.0, 8.0, 0.5) var sample_interval: float = 3.0
@export_range(20.0, 50.0, 1.0) var low_fps_threshold: float = 30.0
@export_range(35.0, 60.0, 1.0) var high_fps_threshold: float = 48.0
@export_range(1, 5, 1) var low_samples_to_drop: int = 2
@export_range(2, 8, 1) var high_samples_to_raise: int = 5

var sample_timer: float = 0.0
var frame_time_sum: float = 0.0
var frame_count: int = 0
var low_samples: int = 0
var high_samples: int = 0
var quality_tier: int = 0
var city: Node
var crowd: Node
var traffic: Node
var last_average_fps: float = 0.0

func _ready() -> void:
    # The target phone has 4 GB physical RAM. Virtual RAM is not treated as
    # equivalent to physical memory, so Android starts at the low preset.
    quality_tier = 0 if OS.has_feature("mobile") else 1
    city = get_parent().get_node_or_null("City")
    crowd = get_parent().get_node_or_null("PedestrianManager")
    traffic = get_parent().get_node_or_null("TrafficManager")
    _apply_quality()

func _process(delta: float) -> void:
    if not enabled or delta <= 0.0:
        return
    sample_timer += delta
    frame_time_sum += delta
    frame_count += 1
    if sample_timer < sample_interval:
        return

    last_average_fps = float(frame_count) / maxf(frame_time_sum, 0.001)
    sample_timer = 0.0
    frame_time_sum = 0.0
    frame_count = 0

    if last_average_fps < low_fps_threshold:
        low_samples += 1
        high_samples = 0
    elif last_average_fps > high_fps_threshold:
        high_samples += 1
        low_samples = 0
    else:
        low_samples = 0
        high_samples = 0

    if low_samples >= low_samples_to_drop and quality_tier > 0:
        quality_tier -= 1
        low_samples = 0
        _apply_quality()
    elif high_samples >= high_samples_to_raise and quality_tier < 2:
        quality_tier += 1
        high_samples = 0
        _apply_quality()

func get_quality_tier() -> int:
    return quality_tier

func get_average_fps() -> float:
    return last_average_fps

func _apply_quality() -> void:
    var crowd_target := 12
    var traffic_target := 6
    var crowd_ai_interval := 0.10
    var shadows_enabled := true
    var shadow_distance := 58.0

    if quality_tier == 0:
        crowd_target = 6
        traffic_target = 3
        crowd_ai_interval = 0.16
        shadows_enabled = false
        shadow_distance = 32.0
    elif quality_tier == 2:
        crowd_target = 18
        traffic_target = 9
        crowd_ai_interval = 0.08
        shadows_enabled = true
        shadow_distance = 82.0

    if is_instance_valid(crowd):
        if crowd.has_method("set_crowd_limit"):
            crowd.call("set_crowd_limit", crowd_target)
        # Lower-frequency crowd steering on the low-memory preset reduces
        # repeated separation and obstacle queries; higher tiers restore detail.
        crowd.set("ai_tick_interval", crowd_ai_interval)
    if is_instance_valid(traffic) and traffic.has_method("set_traffic_limit"):
        traffic.call("set_traffic_limit", traffic_target)

    var camera := get_viewport().get_camera_3d()
    if camera != null:
        var camera_attributes := camera.attributes as CameraAttributesPractical
        if camera_attributes != null:
            camera_attributes.dof_blur_far_enabled = quality_tier >= 2 and not OS.has_feature("mobile")

    if is_instance_valid(city):
        var sun := city.get("sun_light") as DirectionalLight3D
        if sun != null:
            sun.shadow_enabled = shadows_enabled
            sun.directional_shadow_max_distance = shadow_distance
        var world_environment := city.get("world_environment") as WorldEnvironment
        if world_environment != null and world_environment.environment != null:
            world_environment.environment.glow_enabled = quality_tier >= 1 and not OS.has_feature("mobile")
