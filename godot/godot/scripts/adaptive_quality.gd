extends Node
## Runtime quality governor for mobile: scales pedestrian count and shadow cost.

@export var enabled: bool = true
@export var sample_interval: float = 3.0
@export var low_fps_threshold: int = 34
@export var high_fps_threshold: int = 53

var sample_timer: float = 0.0
var low_samples: int = 0
var high_samples: int = 0
var quality_tier: int = 0
var city: Node
var crowd: Node
var traffic: Node

func _ready() -> void:
    # The target Infinix HOT 60i has 4 GB physical RAM; begin conservatively
    # on Android and allow the governor to raise quality after sustained headroom.
    quality_tier = 0 if OS.has_feature("mobile") else 1
    city = get_parent().get_node_or_null("City")
    crowd = get_parent().get_node_or_null("PedestrianManager")
    traffic = get_parent().get_node_or_null("TrafficManager")
    _apply_quality()

func _process(delta: float) -> void:
    if not enabled:
        return
    sample_timer += delta
    if sample_timer < sample_interval:
        return
    sample_timer = 0.0

    var fps := Engine.get_frames_per_second()
    if fps < low_fps_threshold:
        low_samples += 1
        high_samples = 0
    elif fps > high_fps_threshold:
        high_samples += 1
        low_samples = 0
    else:
        low_samples = 0
        high_samples = 0

    if low_samples >= 2 and quality_tier > 0:
        quality_tier -= 1
        low_samples = 0
        _apply_quality()
    elif high_samples >= 4 and quality_tier < 2:
        quality_tier += 1
        high_samples = 0
        _apply_quality()

func _apply_quality() -> void:
    var crowd_target := 12
    var traffic_target := 6
    var shadows_enabled := true
    var shadow_distance := 65.0

    if quality_tier == 0:
        crowd_target = 6
        traffic_target = 3
        shadows_enabled = false
        shadow_distance = 38.0
    elif quality_tier == 2:
        crowd_target = 18
        traffic_target = 9
        shadows_enabled = true
        shadow_distance = 90.0

    if is_instance_valid(crowd):
        crowd.call("set_crowd_limit", crowd_target)

    if is_instance_valid(traffic):
        traffic.call("set_traffic_limit", traffic_target)

    if is_instance_valid(city):
        var sun := city.get("sun_light") as DirectionalLight3D
        if sun != null:
            sun.shadow_enabled = shadows_enabled
            sun.directional_shadow_max_distance = shadow_distance
