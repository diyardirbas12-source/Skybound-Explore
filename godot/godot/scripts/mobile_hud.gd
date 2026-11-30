extends CanvasLayer
## Basic touch controls. The left-side D-pad maps to the same actions as desktop input.

func _ready() -> void:
    if not OS.has_feature("mobile"):
        return
    var layer := Control.new()
    layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(layer)
    var viewport_size := get_viewport().get_visible_rect().size
    _add_action_button(layer, "↑", "move_forward", Vector2(viewport_size.x * 0.13, viewport_size.y * 0.72), Vector2(68, 58))
    _add_action_button(layer, "↓", "move_back", Vector2(viewport_size.x * 0.13, viewport_size.y * 0.90), Vector2(68, 58))
    _add_action_button(layer, "←", "move_left", Vector2(viewport_size.x * 0.055, viewport_size.y * 0.81), Vector2(62, 58))
    _add_action_button(layer, "→", "move_right", Vector2(viewport_size.x * 0.205, viewport_size.y * 0.81), Vector2(62, 58))
    _add_action_button(layer, "RUN", "sprint", Vector2(viewport_size.x * 0.88, viewport_size.y * 0.84), Vector2(92, 58))
    _add_action_button(layer, "JUMP", "jump", Vector2(viewport_size.x * 0.79, viewport_size.y * 0.70), Vector2(88, 58))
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
