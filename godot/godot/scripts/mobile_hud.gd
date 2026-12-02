extends CanvasLayer

var mission_manager: Node
var mission_label: Label
var mission_refresh_timer: float = 0.0
## Shared HUD: compact circular city radar plus touch controls on Android.

class RadarWidget extends Control:
    var player: Node3D

    func _process(_delta: float) -> void:
        queue_redraw()

    func _draw() -> void:
        var center := size * 0.5
        var radius := minf(size.x, size.y) * 0.46
        draw_circle(center, radius + 4.0, Color(0.025, 0.035, 0.045, 0.88))
        draw_circle(center, radius, Color(0.10, 0.14, 0.16, 0.92))
        for ring_radius in [0.34, 0.66, 0.98]:
            draw_arc(center, radius * ring_radius, 0.0, TAU, 64, Color(0.50, 0.62, 0.62, 0.45), 1.2, true)
        var heading := 0.0
        if is_instance_valid(player):
            heading = player.rotation.y
        for ray in range(8):
            var angle := TAU * float(ray) / 8.0 - heading
            var end := center + Vector2(cos(angle), sin(angle)) * radius * 0.98
            draw_line(center, end, Color(0.62, 0.68, 0.65, 0.36), 1.2, true)
        # Schematic building blocks around the radial street network.
        for ring in range(3):
            var count := 16 + ring * 8
            for index in range(count):
                var angle := TAU * float(index) / count - heading
                var distance := radius * (0.25 + float(ring) * 0.27)
                var point := center + Vector2(cos(angle), sin(angle)) * distance
                draw_rect(Rect2(point - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color(0.72, 0.70, 0.60, 0.72))
        var player_points := PackedVector2Array([
            center + Vector2(0, -9).rotated(-heading),
            center + Vector2(6, 7).rotated(-heading),
            center + Vector2(-6, 7).rotated(-heading)
        ])
        draw_colored_polygon(player_points, Color(0.25, 0.92, 0.72))
        draw_arc(center, radius, 0.0, TAU, 72, Color(0.70, 0.82, 0.78, 0.9), 2.0, true)

func _ready() -> void:
    var viewport_size := get_viewport().get_visible_rect().size
    var player := get_parent().get_node_or_null("Player") as Node3D
    mission_manager = get_parent().get_node_or_null("MissionManager")
    var radar := RadarWidget.new()
    radar.name = "CityRadar"
    radar.player = player
    radar.position = Vector2(viewport_size.x - 174.0, 18.0)
    radar.size = Vector2(154.0, 154.0)
    radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(radar)

    # Poly Haven's live asset API requires a clear in-product source credit.
    var asset_credit := Label.new()
    asset_credit.name = "AssetCredits"
    asset_credit.text = "Assets: Poly Haven (CC0), tevy (CC0), vinish.dev (CC BY 4.0)"
    asset_credit.position = Vector2(14.0, viewport_size.y - 44.0)
    asset_credit.size = Vector2(680.0, 36.0)
    asset_credit.add_theme_font_size_override("font_size", 12)
    asset_credit.add_theme_color_override("font_color", Color(0.82, 0.86, 0.88, 0.72))
    asset_credit.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(asset_credit)

    mission_label = Label.new()
    mission_label.name = "MissionObjective"
    mission_label.position = Vector2(16.0, 76.0)
    mission_label.size = Vector2(minf(520.0, viewport_size.x * 0.62), 64.0)
    mission_label.add_theme_font_size_override("font_size", 16)
    mission_label.add_theme_color_override("font_color", Color(0.94, 0.92, 0.82))
    mission_label.add_theme_color_override("font_outline_color", Color(0.02, 0.025, 0.03, 0.92))
    mission_label.add_theme_constant_override("outline_size", 3)
    mission_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(mission_label)
    _refresh_mission_label()

    if not OS.has_feature("mobile"):
        return

    var layer := Control.new()
    layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(layer)
    _add_action_button(layer, "↑", "move_forward", Vector2(viewport_size.x * 0.13, viewport_size.y * 0.72), Vector2(68, 58))
    _add_action_button(layer, "↓", "move_back", Vector2(viewport_size.x * 0.13, viewport_size.y * 0.90), Vector2(68, 58))
    _add_action_button(layer, "←", "move_left", Vector2(viewport_size.x * 0.055, viewport_size.y * 0.81), Vector2(62, 58))
    _add_action_button(layer, "→", "move_right", Vector2(viewport_size.x * 0.205, viewport_size.y * 0.81), Vector2(62, 58))
    _add_action_button(layer, "RUN", "sprint", Vector2(viewport_size.x * 0.88, viewport_size.y * 0.84), Vector2(92, 58))
    _add_action_button(layer, "JUMP", "jump", Vector2(viewport_size.x * 0.79, viewport_size.y * 0.70), Vector2(88, 58))
    _add_action_button(layer, "ENTER / EXIT", "interact", Vector2(viewport_size.x * 0.88, viewport_size.y * 0.68), Vector2(116, 52))
    _add_action_button(layer, "SAVE", "save_game", Vector2(viewport_size.x * 0.88, viewport_size.y * 0.12), Vector2(82, 48))
    _add_action_button(layer, "LOAD", "load_game", Vector2(viewport_size.x * 0.77, viewport_size.y * 0.12), Vector2(82, 48))
    var hint := Label.new()
    hint.text = "اسحب يمين الشاشة لتحريك الكاميرا"
    hint.position = Vector2(16, 16)
    hint.add_theme_font_size_override("font_size", 18)
    layer.add_child(hint)

func _add_action_button(parent: Control, caption: String, action: String, center: Vector2, dimensions: Vector2) -> void:
    var button := TouchScreenButton.new()
    button.position = center
    button.action = action
    button.visibility_mode = TouchScreenButton.VISIBILITY_TOUCHSCREEN_ONLY
    var shape := RectangleShape2D.new()
    shape.size = dimensions
    button.shape = shape
    parent.add_child(button)
    var label := Label.new()
    label.text = caption
    label.position = center - dimensions * 0.5
    label.size = dimensions
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    parent.add_child(label)

func _process(delta: float) -> void:
    mission_refresh_timer += delta
    if mission_refresh_timer < 0.25:
        return
    mission_refresh_timer = 0.0
    _refresh_mission_label()

func _refresh_mission_label() -> void:
    if mission_label == null:
        return
    if mission_manager != null and mission_manager.has_method("get_current_objective"):
        mission_label.text = "OBJECTIVE  •  " + str(mission_manager.call("get_current_objective")) + "\n" + str(mission_manager.call("get_progress_text"))
    else:
        mission_label.text = "OBJECTIVE  •  Explore the city"
