extends CanvasLayer
## Lightweight touch HUD. Desktop controls remain available for editor testing.

func _ready() -> void:
    if not OS.has_feature("mobile"):
        return
    var layer := Control.new()
    layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(layer)
    _add_action_button(layer, "RUN", "sprint", Vector2(0.91, 0.82), Vector2(92, 58))
    _add_action_button(layer, "JUMP", "jump", Vector2(0.82, 0.70), Vector2(88, 58))
    var hint := Label.new()
    hint.text = "اسحب يمين الشاشة لتحريك الكاميرا"
    hint.position = Vector2(16, 16)
    hint.add_theme_font_size_override("font_size", 18)
    layer.add_child(hint)

func _add_action_button(parent: Control, caption: String, action: String, anchor: Vector2, dimensions: Vector2) -> void:
    var button := TouchScreenButton.new()
    button.position = get_viewport().get_visible_rect().size * anchor
    button.action = action
    button.visibility_mode = TouchScreenButton.VISIBILITY_TOUCHSCREEN_ONLY
    var shape := RectangleShape2D.new()
    shape.size = dimensions
    button.shape = shape
    parent.add_child(button)
    var label := Label.new()
    label.text = caption
    label.position = button.position - dimensions * 0.5
    label.size = dimensions
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    parent.add_child(label)
