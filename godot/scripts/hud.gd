extends CanvasLayer

const COMPASS_DIRECTIONS: Array[String] = ["СЗ", "С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З"]
const BUTTON_RADIUS_FACTOR: float = 55.0
const BUTTON_SPACING_FACTOR: float = 126.0

var player: PlayerController
var world: WorldController
var root: Control
var compass: Label
var buttons: Dictionary = {}
var touch_buttons: Dictionary = {}

func setup(target_player: PlayerController, target_world: WorldController) -> void:
    player = target_player
    world = target_world
    _build_ui()

func _process(_delta: float) -> void:
    if compass == null or player == null:
        return
    var facing_step: int = roundi(player.heading_steps) + (4 if player.facing_backward else 0)
    compass.text = COMPASS_DIRECTIONS[posmod(facing_step, 8)] + "\n↑"

func _build_ui() -> void:
    root = Control.new()
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    root.mouse_filter = Control.MOUSE_FILTER_PASS
    add_child(root)

    _make_hold_button("walk", "ШАГ")
    _make_hold_button("run", "БЕГ")
    _make_button("left", "↶\n45°", func(): world.rotate_view(-1))
    _make_button("right", "↷\n45°", func(): world.rotate_view(1))
    _make_button("back", "НАЗАД", func(): world.toggle_facing_direction())
    _make_button("around", "↻\n180°", func(): world.turn_around())
    _make_button("light", "СВЕТ", func(): world.toggle_flashlight())

    compass = Label.new()
    compass.name = "Compass"
    compass.text = "СЗ\n↑"
    compass.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    compass.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    compass.add_theme_color_override("font_color", Color("#f4eed7"))
    compass.add_theme_font_size_override("font_size", 15)
    compass.position = Vector2(18, 290)
    compass.size = Vector2(42, 54)
    var panel := StyleBoxFlat.new()
    panel.bg_color = Color(0.07, 0.14, 0.10, 0.78)
    panel.set_corner_radius_all(22)
    compass.add_theme_stylebox_override("normal", panel)
    root.add_child(compass)
    root.resized.connect(_layout_controls)
    _layout_controls()

func _make_hold_button(key: String, label: String) -> void:
    var button := _make_button(key, label)
    var touch_button: TouchScreenButton = touch_buttons[key]

    # Desktop mouse support.
    button.button_down.connect(func(): player.set_action(key, true))
    button.button_up.connect(func(): player.set_action(key, false))

    # Android uses TouchScreenButton so several fingers can hold independent
    # movement and rotation controls at the same time.
    touch_button.pressed.connect(func(): player.set_action(key, true))
    touch_button.released.connect(func(): player.set_action(key, false))

func _make_button(key: String, label: String, callback: Callable = Callable()) -> Button:
    var button := Button.new()
    button.name = key
    button.text = label
    button.focus_mode = Control.FOCUS_NONE
    button.custom_minimum_size = Vector2(110, 110)
    button.add_theme_font_size_override("font_size", 18 if label.length() > 4 else 22)
    button.add_theme_color_override("font_color", Color("#f4eed7"))
    button.add_theme_color_override("font_hover_color", Color.WHITE)
    button.add_theme_color_override("font_pressed_color", Color("#182822"))
    button.add_theme_constant_override("outline_size", 0)

    var normal := StyleBoxFlat.new()
    normal.bg_color = Color(0.10, 0.22, 0.15, 0.92)
    normal.border_color = Color(0.83, 0.88, 0.76, 0.82)
    normal.set_border_width_all(2)
    normal.set_corner_radius_all(56)
    button.add_theme_stylebox_override("normal", normal)

    var hover := normal.duplicate()
    hover.bg_color = Color(0.16, 0.31, 0.20, 0.96)
    button.add_theme_stylebox_override("hover", hover)

    var pressed := normal.duplicate()
    pressed.bg_color = Color("#9fe597")
    button.add_theme_stylebox_override("pressed", pressed)

    root.add_child(button)
    buttons[key] = button

    # TouchScreenButton is purpose-built for multitouch. Its hit area matches
    # the circular visual button but stays invisible.
    var touch_button := TouchScreenButton.new()
    touch_button.name = key + "_touch"
    var touch_shape := CircleShape2D.new()
    touch_shape.radius = BUTTON_RADIUS_FACTOR
    touch_button.shape = touch_shape
    touch_button.shape_visible = false
    touch_button.passby_press = false
    touch_button.visibility_mode = TouchScreenButton.VISIBILITY_ALWAYS
    add_child(touch_button)
    touch_buttons[key] = touch_button

    # Keep mouse interaction on desktop; Android screen touches are handled
    # by TouchScreenButton (emulated mouse-from-touch is disabled in project.godot).
    if callback.is_valid():
        button.pressed.connect(callback)
        touch_button.pressed.connect(callback)
    return button

func _layout_controls() -> void:
    if root == null:
        return
    var viewport_size := get_viewport().get_visible_rect().size
    var d: float = viewport_size.y / 720.0
    var h: float = viewport_size.y
    var w: float = viewport_size.x
    var radius: float = minf(BUTTON_RADIUS_FACTOR * d, h * 0.16)
    var diameter: float = radius * 2.0
    var row_y: float = h - radius - 18.0 * d

    # Wider spacing keeps the three right-side action zones distinct even
    # after increasing their hit areas for thumbs and simultaneous touches.
    _place("left", Vector2(66.0 * d, row_y), diameter)
    _place("right", Vector2(192.0 * d, row_y), diameter)
    _place("back", Vector2(w - 340.0 * d, row_y), diameter)
    _place("walk", Vector2(w - 210.0 * d, row_y), diameter)
    _place("run", Vector2(w - 80.0 * d, row_y), diameter)

    var small_radius: float = minf(42.0 * d, radius * 0.78)
    var around_y: float = row_y - radius - small_radius - 14.0 * d
    _place("around", Vector2(w - 80.0 * d, around_y), small_radius * 2.0)
    _place("light", Vector2(w - 50.0 * d, 105.0 * d), 48.0 * d)

func _place(key: String, center: Vector2, diameter: float) -> void:
    var button: Button = buttons[key]
    button.size = Vector2(diameter, diameter)
    button.position = center - Vector2.ONE * (diameter * 0.5)
    button.add_theme_font_size_override("font_size", 16 if key in ["back", "around", "light"] else 19)

    var touch_button: TouchScreenButton = touch_buttons[key]
    touch_button.position = center
    var circle: CircleShape2D = touch_button.shape as CircleShape2D
    if circle != null:
        circle.radius = diameter * 0.5
