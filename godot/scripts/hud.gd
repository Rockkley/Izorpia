extends CanvasLayer

var player: CharacterBody3D
var world: Node3D

func setup(target_player: CharacterBody3D, target_world: Node3D) -> void:
    player = target_player
    world = target_world
    _build_ui()

func _build_ui() -> void:
    var root := Control.new()
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(root)

    var left := HBoxContainer.new()
    left.anchor_left = 0.02
    left.anchor_top = 0.78
    left.anchor_bottom = 0.98
    left.offset_right = 430
    left.add_theme_constant_override("separation", 8)
    root.add_child(left)
    _hold_button(left, "◀", "back")
    _hold_button(left, "▲", "forward")
    _hold_button(left, "RUN", "run")

    var right := HBoxContainer.new()
    right.anchor_left = 0.69
    right.anchor_top = 0.78
    right.anchor_right = 0.99
    right.anchor_bottom = 0.98
    right.alignment = BoxContainer.ALIGNMENT_END
    right.add_theme_constant_override("separation", 8)
    root.add_child(right)
    _tap_button(right, "↶", func(): world.rotate_view(-1))
    _tap_button(right, "↷", func(): world.rotate_view(1))
    _tap_button(right, "180°", func(): world.turn_around())
    _tap_button(right, "LIGHT", func(): world.toggle_flashlight())

func _hold_button(parent: Container, label: String, action: String) -> void:
    var button := _button(label)
    parent.add_child(button)
    button.button_down.connect(func(): player.set_action(action, true))
    button.button_up.connect(func(): player.set_action(action, false))

func _tap_button(parent: Container, label: String, callback: Callable) -> void:
    var button := _button(label)
    parent.add_child(button)
    button.pressed.connect(callback)

func _button(label: String) -> Button:
    var button := Button.new()
    button.text = label
    button.custom_minimum_size = Vector2(92, 76)
    button.add_theme_font_size_override("font_size", 22)
    button.add_theme_color_override("font_color", Color("#f6f1e5"))
    button.add_theme_color_override("font_hover_color", Color.WHITE)
    var normal := StyleBoxFlat.new()
    normal.bg_color = Color(0.08, 0.11, 0.10, 0.82)
    normal.border_color = Color(0.72, 0.72, 0.63, 0.8)
    normal.set_border_width_all(2)
    normal.set_corner_radius_all(12)
    button.add_theme_stylebox_override("normal", normal)
    var pressed := normal.duplicate()
    pressed.bg_color = Color(0.22, 0.31, 0.24, 0.96)
    button.add_theme_stylebox_override("pressed", pressed)
    return button
