extends CanvasLayer

const COMPASS_DIRECTIONS: Array[String] = ["СЗ", "С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З"]
const BUTTON_RADIUS_FACTOR: float = 55.0
const BUTTON_SPACING_FACTOR: float = 126.0

class LocalMapCanvas extends Control:
    const WORLD_LIMIT := 148.0
    const LOT_CENTERS := [-108.0, -72.0, -36.0, 0.0, 36.0, 72.0, 108.0]
    const STREET_LANES := [-126.0, -90.0, -54.0, -18.0, 18.0, 54.0, 90.0, 126.0]

    var player_position := Vector3(18.0, 1.15, 18.0)
    var player_direction := Vector2(0.0, -1.0)

    func set_player_state(position: Vector3, direction: Vector2) -> void:
        player_position = position
        if direction.length_squared() > 0.0001:
            player_direction = direction.normalized()
        queue_redraw()

    func _draw() -> void:
        var map_rect := Rect2(Vector2(7.0, 7.0), size - Vector2(14.0, 14.0))
        draw_rect(map_rect, Color("#26382f"), true)

        # Building blocks between the city's 36 m street grid.
        for x_index in range(LOT_CENTERS.size()):
            for z_index in range(LOT_CENTERS.size()):
                if x_index >= 4 and x_index <= 5 and z_index >= 4 and z_index <= 5:
                    continue
                var center_x: float = LOT_CENTERS[x_index]
                var center_z: float = LOT_CENTERS[z_index]
                var block := Rect2(
                    Vector2(center_x - 14.2, center_z - 14.2),
                    Vector2(28.4, 28.4)
                )
                var shade := 0.035 if (x_index + z_index) % 2 == 0 else -0.025
                var block_color := Color("#59645a").lightened(shade) if (x_index + z_index) % 2 == 0 else Color("#505e54").darkened(-shade)
                draw_rect(_world_rect_to_canvas(block, map_rect), block_color, true)
                draw_rect(_world_rect_to_canvas(block, map_rect), Color(0.82, 0.84, 0.73, 0.24), false, 1.0)

        # The real park occupies a 60 x 60 m square centered at (54, 54).
        var park_world := Rect2(Vector2(24.0, 24.0), Vector2(60.0, 60.0))
        var park_rect := _world_rect_to_canvas(park_world, map_rect)
        draw_rect(park_rect, Color("#66834d"), true)
        draw_rect(park_rect, Color("#b3c18a"), false, 1.5)
        var park_path := Color("#c8bea3")
        var path_width := maxf(1.0, map_rect.size.x / (WORLD_LIMIT * 2.0) * 2.8)
        draw_line(_world_to_canvas(Vector2(54.0, 27.0), map_rect), _world_to_canvas(Vector2(54.0, 81.0), map_rect), park_path, path_width, true)
        draw_line(_world_to_canvas(Vector2(27.0, 54.0), map_rect), _world_to_canvas(Vector2(81.0, 54.0), map_rect), park_path, path_width, true)
        draw_line(_world_to_canvas(Vector2(27.0, 27.0), map_rect), _world_to_canvas(Vector2(81.0, 27.0), map_rect), park_path, path_width * 0.72, true)
        draw_line(_world_to_canvas(Vector2(27.0, 81.0), map_rect), _world_to_canvas(Vector2(81.0, 81.0), map_rect), park_path, path_width * 0.72, true)
        draw_circle(_world_to_canvas(Vector2(54.0, 54.0), map_rect), maxf(3.0, path_width * 1.9), Color("#d5c9a8"))
        draw_circle(_world_to_canvas(Vector2(54.0, 54.0), map_rect), maxf(1.5, path_width * 0.8), Color("#4e9baf"))

        # Major streets are shown over the blocks so junctions remain legible.
        var road_color := Color("#333e3b")
        for lane in STREET_LANES:
            draw_rect(_world_rect_to_canvas(
                Rect2(Vector2(lane - 3.4, -WORLD_LIMIT), Vector2(6.8, WORLD_LIMIT * 2.0)),
                map_rect
            ), road_color, true)
            draw_rect(_world_rect_to_canvas(
                Rect2(Vector2(-WORLD_LIMIT, lane - 3.4), Vector2(WORLD_LIMIT * 2.0, 6.8)),
                map_rect
            ), road_color, true)

        # A few recognizable landmarks make orientation easier.
        var church_point := _world_to_canvas(Vector2(0.0, 0.0), map_rect)
        draw_rect(Rect2(church_point - Vector2(3.0, 3.0), Vector2(6.0, 6.0)), Color("#dfc99a"), true)
        var hospital_point := _world_to_canvas(Vector2(-36.0, -36.0), map_rect)
        draw_rect(Rect2(hospital_point - Vector2(3.0, 3.0), Vector2(6.0, 6.0)), Color("#d7e0db"), true)
        var market_point := _world_to_canvas(Vector2(-72.0, 36.0), map_rect)
        draw_rect(Rect2(market_point - Vector2(2.5, 2.5), Vector2(5.0, 5.0)), Color("#d6a36e"), true)

        # Fixed north-up orientation. The arrow shows the player's current heading.
        var marker := _world_to_canvas(Vector2(player_position.x, player_position.z), map_rect)
        var direction := player_direction.normalized()
        var tip := marker + direction * 12.0
        var rear := marker - direction * 6.5
        var side := Vector2(-direction.y, direction.x) * 5.2
        draw_colored_polygon(
            PackedVector2Array([tip, rear + side, rear - side]),
            Color("#fff2a8")
        )
        draw_circle(marker, 7.0, Color("#17221e"))
        draw_circle(marker, 4.5, Color("#ffffff"))
        draw_rect(map_rect, Color(0.78, 0.84, 0.76, 0.72), false, 1.5)

    func _world_to_canvas(world_position: Vector2, map_rect: Rect2) -> Vector2:
        var normalized := (world_position + Vector2.ONE * WORLD_LIMIT) / (WORLD_LIMIT * 2.0)
        return map_rect.position + normalized * map_rect.size

    func _world_rect_to_canvas(world_rect: Rect2, map_rect: Rect2) -> Rect2:
        var top_left := _world_to_canvas(world_rect.position, map_rect)
        var bottom_right := _world_to_canvas(world_rect.position + world_rect.size, map_rect)
        return Rect2(top_left, bottom_right - top_left)

var player: PlayerController
var world: WorldController
var root: Control
var compass: Label
var pitch_panel: PanelContainer
var pitch_slider: HSlider
var pitch_label: Label
var camera_slider_touch_index: int = -1
var active_camera_slider: HSlider
var camera_sliders: Dictionary = {}
var camera_slider_labels: Dictionary = {}
var buttons: Dictionary = {}
var touch_buttons: Dictionary = {}
var fps_panel: PanelContainer
var fps_label: Label
var diagnostics_button: Button
var time_advance_button: Button
var camera_settings_button: Button
var world_map_button: Button
var map_overlay: Control
var map_close_button: Button
var map_canvas: LocalMapCanvas
var camera_settings_overlay: Control
var camera_settings_close_button: Button
var weather_selector: OptionButton
var interaction_message: Label
var interaction_message_time: float = 0.0
var loading_overlay: Control
var loading_status: Label
var loading_bar: ProgressBar
var smoothed_fps: float = 60.0
var fps_refresh_accumulator: float = 0.0
var interaction_available := false

func setup(target_player: PlayerController, target_world: WorldController) -> void:
    player = target_player
    world = target_world
    _build_ui()

func _process(delta: float) -> void:
    if interaction_message != null and interaction_message.visible:
        interaction_message_time -= delta
        if interaction_message_time <= 0.0:
            interaction_message.visible = false
    if compass != null and player != null:
        var facing_step: int = roundi(player.heading_steps) + (4 if player.facing_backward else 0)
        compass.text = COMPASS_DIRECTIONS[posmod(facing_step, 8)] + "\n↑"
    if map_overlay != null and map_overlay.visible and map_canvas != null and player != null:
        var map_angle := (player.heading_steps + (4.0 if player.facing_backward else 0.0) - 1.0) * PI / 4.0
        var map_heading := Vector3(sin(map_angle), 0.0, -cos(map_angle))
        map_canvas.set_player_state(player.global_position, Vector2(map_heading.x, map_heading.z))
    if fps_label != null:
        var instant_fps: float = 1.0 / maxf(delta, 0.0001)
        smoothed_fps = lerpf(smoothed_fps, instant_fps, 1.0 - exp(-delta * 4.0))
        fps_refresh_accumulator += delta
        if fps_refresh_accumulator >= 0.25:
            fps_refresh_accumulator = 0.0
            fps_label.text = "FPS %d  |  %.1f ms" % [
                roundi(smoothed_fps), 1000.0 / maxf(smoothed_fps, 0.1)
            ]

func set_interaction_available(available: bool) -> void:
    interaction_available = available
    var inspect_button := buttons.get("interact") as Button
    var inspect_touch := touch_buttons.get("interact") as TouchScreenButton
    if inspect_button != null:
        inspect_button.visible = available
    if inspect_touch != null:
        inspect_touch.visible = available


func show_interaction_message(message: String) -> void:
    if interaction_message == null:
        return
    interaction_message.text = message
    interaction_message.visible = true
    interaction_message_time = 3.2


func set_loading_progress(message: String, progress: float) -> void:
    if loading_overlay == null:
        return
    if loading_status != null:
        loading_status.text = message
    if loading_bar != null:
        loading_bar.value = clampf(progress * 100.0, 0.0, 100.0)

func finish_loading(load_seconds: float) -> void:
    if loading_overlay != null:
        loading_overlay.queue_free()
        loading_overlay = null
    if fps_label != null:
        fps_label.text = "FPS —  |  загрузка %.1f с" % load_seconds

func _build_ui() -> void:
    root = Control.new()
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    root.mouse_filter = Control.MOUSE_FILTER_PASS
    add_child(root)

    _make_hold_button("walk", "ШАГ")
    _make_hold_button("run", "БЕГ ×3")
    _make_button("left", "↶\n45°", func(): world.rotate_view(-1))
    _make_button("right", "↷\n45°", func(): world.rotate_view(1))
    _make_button("back", "НАЗАД", func(): world.toggle_facing_direction())
    _make_button("around", "↻\n180°", func(): world.turn_around())
    var light_button := _make_button("light", "СВЕТ")
    light_button.toggle_mode = true
    light_button.button_pressed = world.flashlight_on
    light_button.pressed.connect(_on_light_button_pressed)
    var inspect_button := _make_button("interact", "ОСМОТР", func(): world.interact_nearby())
    inspect_button.visible = false
    touch_buttons["interact"].visible = false
    var glasses_button := _make_button("glasses", "ОЧКИ\nВКЛ" if world.glasses_enabled else "ОЧКИ\nВЫКЛ")
    glasses_button.toggle_mode = true
    glasses_button.button_pressed = world.glasses_enabled
    glasses_button.toggled.connect(_on_glasses_toggled)
    touch_buttons["glasses"].pressed.connect(_on_glasses_touch_pressed)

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

    interaction_message = Label.new()
    interaction_message.name = "InteractionMessage"
    interaction_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    interaction_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    interaction_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    interaction_message.add_theme_color_override("font_color", Color("#fff2d8"))
    interaction_message.add_theme_color_override("font_shadow_color", Color(0.03, 0.05, 0.04, 0.95))
    interaction_message.add_theme_constant_override("shadow_offset_x", 2)
    interaction_message.add_theme_constant_override("shadow_offset_y", 2)
    interaction_message.add_theme_font_size_override("font_size", 18)
    interaction_message.visible = false
    root.add_child(interaction_message)

    _build_fps_counter()
    _build_diagnostics_button()
    _build_time_advance_button()
    _build_world_map_button()
    _build_camera_settings_button()
    _build_camera_pitch_control()
    _build_world_map_overlay()
    root.resized.connect(_layout_controls)
    _layout_controls()
    _build_loading_overlay()

func _input(event: InputEvent) -> void:
    if event is InputEventScreenTouch:
        var touch := event as InputEventScreenTouch
        if map_overlay != null and map_overlay.visible:
            if touch.pressed and _button_hit(map_close_button, touch.position):
                _close_world_map()
            get_viewport().set_input_as_handled()
            return
        if touch.pressed:
            if camera_settings_overlay != null and camera_settings_overlay.visible:
                if _button_hit(camera_settings_close_button, touch.position):
                    _close_camera_settings()
                    get_viewport().set_input_as_handled()
                    return
                if _button_hit(weather_selector, touch.position):
                    _cycle_weather_mode()
                    get_viewport().set_input_as_handled()
                    return
                for key in ["pitch", "height", "perspective", "visibility"]:
                    var modal_slider := camera_sliders.get(key) as HSlider
                    if modal_slider != null and modal_slider.get_global_rect().grow(16.0).has_point(touch.position):
                        camera_slider_touch_index = touch.index
                        active_camera_slider = modal_slider
                        _set_camera_slider_from_touch(modal_slider, touch.position.x)
                        get_viewport().set_input_as_handled()
                        return
                if camera_settings_overlay.get_global_rect().has_point(touch.position):
                    get_viewport().set_input_as_handled()
                    return

            if _button_hit(diagnostics_button, touch.position):
                _on_copy_diagnostics_pressed()
                get_viewport().set_input_as_handled()
                return
            if _button_hit(time_advance_button, touch.position):
                _on_time_advance_pressed()
                get_viewport().set_input_as_handled()
                return
            if _button_hit(world_map_button, touch.position):
                _toggle_world_map()
                get_viewport().set_input_as_handled()
                return
            if _button_hit(camera_settings_button, touch.position):
                _toggle_camera_settings()
                get_viewport().set_input_as_handled()
                return

            var light_button := buttons.get("light") as Button
            if light_button != null and light_button.get_global_rect().has_point(touch.position):
                _on_light_button_pressed()
                get_viewport().set_input_as_handled()
                return
        elif touch.index == camera_slider_touch_index:
            camera_slider_touch_index = -1
            active_camera_slider = null
            get_viewport().set_input_as_handled()
        elif camera_settings_overlay != null and camera_settings_overlay.visible:
            get_viewport().set_input_as_handled()

    elif event is InputEventScreenDrag:
        if map_overlay != null and map_overlay.visible:
            get_viewport().set_input_as_handled()
            return
        var drag := event as InputEventScreenDrag
        if drag.index == camera_slider_touch_index and active_camera_slider != null:
            _set_camera_slider_from_touch(active_camera_slider, drag.position.x)
            get_viewport().set_input_as_handled()
        elif camera_settings_overlay != null and camera_settings_overlay.visible:
            get_viewport().set_input_as_handled()


func _button_hit(button: Control, point: Vector2) -> bool:
    return button != null and button.visible and button.get_global_rect().has_point(point)


func _set_camera_slider_from_touch(slider: HSlider, screen_x: float) -> void:
    var slider_rect := slider.get_global_rect()
    var left_edge: float = slider_rect.position.x + 12.0
    var usable_width: float = maxf(1.0, slider_rect.size.x - 24.0)
    var ratio: float = clampf((screen_x - left_edge) / usable_width, 0.0, 1.0)
    slider.value = lerpf(slider.min_value, slider.max_value, ratio)

func _set_pitch_from_touch(screen_x: float) -> void:
    var slider_rect := pitch_slider.get_global_rect()
    var left_edge: float = slider_rect.position.x + 12.0
    var usable_width: float = maxf(1.0, slider_rect.size.x - 24.0)
    var ratio: float = clampf((screen_x - left_edge) / usable_width, 0.0, 1.0)
    pitch_slider.value = lerpf(
        pitch_slider.min_value,
        pitch_slider.max_value,
        ratio
    )

func _on_light_button_pressed() -> void:
    if world == null:
        return
    world.set_flashlight_state(not world.flashlight_on)
    var light_button := buttons.get("light") as Button
    if light_button != null:
        light_button.set_pressed_no_signal(world.flashlight_on)

func _on_glasses_toggled(enabled: bool) -> void:
    if world != null:
        world.set_glasses_enabled(enabled)
        _sync_glasses_button()

func _on_glasses_touch_pressed() -> void:
    if world == null:
        return
    world.toggle_glasses()
    _sync_glasses_button()

func _sync_glasses_button() -> void:
    var glasses_button := buttons.get("glasses") as Button
    if glasses_button != null and world != null:
        glasses_button.set_pressed_no_signal(world.glasses_enabled)
        glasses_button.text = "ОЧКИ\nВКЛ" if world.glasses_enabled else "ОЧКИ\nВЫКЛ"

func _build_fps_counter() -> void:
    fps_panel = PanelContainer.new()
    fps_panel.name = "PerformanceCounter"
    var style := StyleBoxFlat.new()
    style.bg_color = Color(0.035, 0.075, 0.065, 0.88)
    style.border_color = Color(0.68, 0.78, 0.66, 0.62)
    style.set_border_width_all(1)
    style.set_corner_radius_all(8)
    style.content_margin_left = 8.0
    style.content_margin_right = 8.0
    style.content_margin_top = 4.0
    style.content_margin_bottom = 4.0
    fps_panel.add_theme_stylebox_override("panel", style)
    fps_label = Label.new()
    fps_label.text = "FPS 60  |  16.7 ms"
    fps_label.add_theme_color_override("font_color", Color("#f4eed7"))
    fps_label.add_theme_font_size_override("font_size", 12)
    fps_panel.add_child(fps_label)
    root.add_child(fps_panel)

func _build_loading_overlay() -> void:
    loading_overlay = Control.new()
    loading_overlay.name = "LoadingOverlay"
    loading_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    loading_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
    root.add_child(loading_overlay)

    var shade := ColorRect.new()
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    shade.color = Color(0.025, 0.04, 0.04, 0.97)
    shade.mouse_filter = Control.MOUSE_FILTER_STOP
    loading_overlay.add_child(shade)

    var center := CenterContainer.new()
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    loading_overlay.add_child(center)

    var panel := PanelContainer.new()
    panel.custom_minimum_size = Vector2(300.0, 118.0)
    var panel_style := StyleBoxFlat.new()
    panel_style.bg_color = Color(0.07, 0.13, 0.11, 0.98)
    panel_style.border_color = Color(0.65, 0.75, 0.62, 0.75)
    panel_style.set_border_width_all(1)
    panel_style.set_corner_radius_all(12)
    panel_style.content_margin_left = 18.0
    panel_style.content_margin_right = 18.0
    panel_style.content_margin_top = 14.0
    panel_style.content_margin_bottom = 14.0
    panel.add_theme_stylebox_override("panel", panel_style)
    center.add_child(panel)

    var stack := VBoxContainer.new()
    stack.add_theme_constant_override("separation", 12)
    panel.add_child(stack)

    loading_status = Label.new()
    loading_status.text = "Подготовка игры..."
    loading_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    loading_status.add_theme_color_override("font_color", Color("#f4eed7"))
    loading_status.add_theme_font_size_override("font_size", 15)
    stack.add_child(loading_status)

    loading_bar = ProgressBar.new()
    loading_bar.min_value = 0.0
    loading_bar.max_value = 100.0
    loading_bar.value = 1.0
    loading_bar.show_percentage = false
    loading_bar.custom_minimum_size = Vector2(250.0, 18.0)
    stack.add_child(loading_bar)

func _make_utility_button(button_name: String, label_text: String,
        button_width: float = 138.0) -> Button:
    var button := Button.new()
    button.name = button_name
    button.text = label_text
    button.focus_mode = Control.FOCUS_NONE
    button.custom_minimum_size = Vector2(button_width, 32.0)
    button.add_theme_font_size_override("font_size", 11)
    button.add_theme_color_override("font_color", Color("#f4eed7"))
    button.add_theme_color_override("font_hover_color", Color.WHITE)
    var normal := StyleBoxFlat.new()
    normal.bg_color = Color(0.035, 0.075, 0.065, 0.94)
    normal.border_color = Color(0.68, 0.78, 0.66, 0.72)
    normal.set_border_width_all(1)
    normal.set_corner_radius_all(7)
    button.add_theme_stylebox_override("normal", normal)
    var hover := normal.duplicate()
    hover.bg_color = Color(0.10, 0.20, 0.14, 0.98)
    button.add_theme_stylebox_override("hover", hover)
    var pressed := normal.duplicate()
    pressed.bg_color = Color("#365b3a")
    button.add_theme_stylebox_override("pressed", pressed)
    root.add_child(button)
    return button


func _build_diagnostics_button() -> void:
    diagnostics_button = _make_utility_button("CopyDiagnosticsLog", "КОПИРОВАТЬ ЛОГ", 138.0)
    diagnostics_button.pressed.connect(_on_copy_diagnostics_pressed)


func _build_time_advance_button() -> void:
    time_advance_button = _make_utility_button("AdvanceTime30Minutes", "ВРЕМЯ +30 МИН", 126.0)
    time_advance_button.pressed.connect(_on_time_advance_pressed)


func _build_camera_settings_button() -> void:
    camera_settings_button = _make_utility_button("OpenCameraSettings", "НАСТРОЙКИ КАМЕРЫ", 138.0)
    camera_settings_button.pressed.connect(_toggle_camera_settings)


func _build_world_map_button() -> void:
    world_map_button = _make_utility_button("OpenWorldMap", "КАРТА", 88.0)
    world_map_button.pressed.connect(_toggle_world_map)


func _build_world_map_overlay() -> void:
    map_overlay = Control.new()
    map_overlay.name = "WorldMapOverlay"
    map_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    map_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
    map_overlay.visible = false
    root.add_child(map_overlay)

    var shade := ColorRect.new()
    shade.name = "WorldMapDimmer"
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    shade.color = Color(0.012, 0.022, 0.020, 0.84)
    shade.mouse_filter = Control.MOUSE_FILTER_STOP
    map_overlay.add_child(shade)

    var center := CenterContainer.new()
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    center.mouse_filter = Control.MOUSE_FILTER_PASS
    map_overlay.add_child(center)

    var map_panel := PanelContainer.new()
    map_panel.name = "WorldMapPanel"
    map_panel.custom_minimum_size = Vector2(326.0, 346.0)
    map_panel.mouse_filter = Control.MOUSE_FILTER_STOP
    var panel_style := StyleBoxFlat.new()
    panel_style.bg_color = Color(0.055, 0.10, 0.085, 0.99)
    panel_style.border_color = Color(0.72, 0.78, 0.66, 0.88)
    panel_style.set_border_width_all(1)
    panel_style.set_corner_radius_all(12)
    panel_style.content_margin_left = 10.0
    panel_style.content_margin_right = 10.0
    panel_style.content_margin_top = 9.0
    panel_style.content_margin_bottom = 9.0
    map_panel.add_theme_stylebox_override("panel", panel_style)
    center.add_child(map_panel)

    var stack := VBoxContainer.new()
    stack.add_theme_constant_override("separation", 7)
    map_panel.add_child(stack)

    var header := HBoxContainer.new()
    header.add_theme_constant_override("separation", 8)
    stack.add_child(header)

    var heading := Label.new()
    heading.name = "WorldMapTitle"
    heading.text = "КАРТА · СЕВЕР ↑"
    heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    heading.add_theme_color_override("font_color", Color("#f4eed7"))
    heading.add_theme_font_size_override("font_size", 14)
    header.add_child(heading)

    map_close_button = Button.new()
    map_close_button.name = "CloseWorldMap"
    map_close_button.text = "×"
    map_close_button.custom_minimum_size = Vector2(34.0, 30.0)
    map_close_button.focus_mode = Control.FOCUS_NONE
    map_close_button.add_theme_font_size_override("font_size", 22)
    map_close_button.add_theme_color_override("font_color", Color("#f4eed7"))
    map_close_button.pressed.connect(_close_world_map)
    header.add_child(map_close_button)

    map_canvas = LocalMapCanvas.new()
    map_canvas.name = "WorldMapCanvas"
    map_canvas.custom_minimum_size = Vector2(292.0, 292.0)
    map_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    map_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
    stack.add_child(map_canvas)


func _toggle_world_map() -> void:
    if map_overlay == null:
        return
    map_overlay.visible = not map_overlay.visible
    if map_overlay.visible:
        if player != null:
            player.set_action("walk", false)
            player.set_action("run", false)
        _update_world_map()


func _close_world_map() -> void:
    if map_overlay != null:
        map_overlay.visible = false


func _update_world_map() -> void:
    if map_canvas == null or player == null:
        return
    var map_angle := (player.heading_steps + (4.0 if player.facing_backward else 0.0) - 1.0) * PI / 4.0
    var map_heading := Vector3(sin(map_angle), 0.0, -cos(map_angle))
    map_canvas.set_player_state(player.global_position, Vector2(map_heading.x, map_heading.z))


func _on_time_advance_pressed() -> void:
    if world == null:
        return
    world.advance_world_time(1800.0)
    show_interaction_message("Время перемотано на 30 игровых минут.")


func _toggle_camera_settings() -> void:
    if camera_settings_overlay == null:
        return
    camera_settings_overlay.visible = not camera_settings_overlay.visible
    camera_slider_touch_index = -1
    active_camera_slider = null


func _close_camera_settings() -> void:
    if camera_settings_overlay != null:
        camera_settings_overlay.visible = false
    camera_slider_touch_index = -1
    active_camera_slider = null


func _on_copy_diagnostics_pressed() -> void:
    if world == null:
        return
    var copy_result: String = world.copy_diagnostics_to_clipboard()
    if copy_result.begins_with("copied:"):
        show_interaction_message("Лог скопирован. Вставь его сообщением в чат.")
    elif copy_result.begins_with("saved:"):
        show_interaction_message("Лог сохранён в памяти игры, но буфер обмена недоступен.")
    else:
        show_interaction_message("Не удалось прочитать диагностический лог.")


func _build_camera_pitch_control() -> void:
    camera_settings_overlay = Control.new()
    camera_settings_overlay.name = "CameraSettingsOverlay"
    camera_settings_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    camera_settings_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
    camera_settings_overlay.visible = false
    root.add_child(camera_settings_overlay)

    var shade := ColorRect.new()
    shade.name = "CameraSettingsDimmer"
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    shade.color = Color(0.015, 0.025, 0.022, 0.78)
    shade.mouse_filter = Control.MOUSE_FILTER_STOP
    camera_settings_overlay.add_child(shade)

    var center := CenterContainer.new()
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    center.mouse_filter = Control.MOUSE_FILTER_PASS
    camera_settings_overlay.add_child(center)

    pitch_panel = PanelContainer.new()
    pitch_panel.name = "CameraSettingsPanel"
    pitch_panel.mouse_filter = Control.MOUSE_FILTER_STOP
    pitch_panel.custom_minimum_size = Vector2(340.0, 286.0)
    var panel_style := StyleBoxFlat.new()
    panel_style.bg_color = Color(0.055, 0.10, 0.085, 0.98)
    panel_style.border_color = Color(0.72, 0.78, 0.66, 0.82)
    panel_style.set_border_width_all(1)
    panel_style.set_corner_radius_all(12)
    panel_style.content_margin_left = 12.0
    panel_style.content_margin_right = 12.0
    panel_style.content_margin_top = 10.0
    panel_style.content_margin_bottom = 10.0
    pitch_panel.add_theme_stylebox_override("panel", panel_style)
    center.add_child(pitch_panel)

    var stack := VBoxContainer.new()
    stack.add_theme_constant_override("separation", 5)
    pitch_panel.add_child(stack)

    var header := HBoxContainer.new()
    header.add_theme_constant_override("separation", 8)
    stack.add_child(header)

    var heading := Label.new()
    heading.text = "НАСТРОЙКИ"
    heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    heading.add_theme_color_override("font_color", Color("#f4eed7"))
    heading.add_theme_font_size_override("font_size", 15)
    header.add_child(heading)

    camera_settings_close_button = Button.new()
    camera_settings_close_button.name = "CloseCameraSettings"
    camera_settings_close_button.text = "×"
    camera_settings_close_button.custom_minimum_size = Vector2(34.0, 30.0)
    camera_settings_close_button.focus_mode = Control.FOCUS_NONE
    camera_settings_close_button.add_theme_font_size_override("font_size", 22)
    camera_settings_close_button.add_theme_color_override("font_color", Color("#f4eed7"))
    camera_settings_close_button.pressed.connect(_close_camera_settings)
    header.add_child(camera_settings_close_button)

    var slider_layout := VBoxContainer.new()
    slider_layout.add_theme_constant_override("separation", 3)
    stack.add_child(slider_layout)
    _add_camera_slider(slider_layout, "pitch", "НАКЛОН", 0.0, 65.0, 1.0,
        world.get_camera_pitch_degrees())
    _add_camera_slider(slider_layout, "height", "ВЫСОТА", -1.5, 4.0, 0.1,
        world.get_camera_height())
    _add_camera_slider(slider_layout, "perspective", "ПЕРСПЕКТ.", 0.0, 100.0, 1.0,
        world.get_camera_perspective())
    _add_camera_slider(slider_layout, "visibility", "ВИДИМОСТЬ", 80.0, 240.0, 10.0,
        world.get_visibility_distance())
    _add_weather_selector(stack)


func _add_weather_selector(layout: VBoxContainer) -> void:
    var row := HBoxContainer.new()
    row.name = "WeatherSettingsRow"
    row.custom_minimum_size.y = 34.0
    row.add_theme_constant_override("separation", 8)
    layout.add_child(row)

    var label := Label.new()
    label.name = "WeatherSettingsLabel"
    label.text = "ПОГОДА"
    label.custom_minimum_size.x = 112.0
    label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    label.add_theme_color_override("font_color", Color("#f4eed7"))
    label.add_theme_font_size_override("font_size", 12)
    row.add_child(label)

    weather_selector = OptionButton.new()
    weather_selector.name = "WeatherModeSelector"
    weather_selector.add_item("ЯСНО", 0)
    weather_selector.add_item("ОБЛАЧНО", 1)
    weather_selector.add_item("ДОЖДЬ", 2)
    weather_selector.add_item("ГРОЗА", 3)
    weather_selector.focus_mode = Control.FOCUS_NONE
    weather_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    weather_selector.custom_minimum_size = Vector2(180.0, 32.0)
    var selected_mode := int(world.call("_get_weather_mode")) if world != null else 0
    weather_selector.select(clampi(selected_mode, 0, weather_selector.item_count - 1))
    weather_selector.item_selected.connect(_on_weather_mode_selected)
    row.add_child(weather_selector)


func _on_weather_mode_selected(index: int) -> void:
    if world != null:
        world.call("_set_weather_mode", index)


func _cycle_weather_mode() -> void:
    if weather_selector == null or weather_selector.item_count <= 0:
        return
    var next_index := posmod(weather_selector.selected + 1, weather_selector.item_count)
    weather_selector.select(next_index)
    _on_weather_mode_selected(next_index)


func _add_camera_slider(layout: VBoxContainer, key: String, caption: String,
        minimum: float, maximum: float, step: float, initial_value: float) -> void:
    var row := HBoxContainer.new()
    row.name = "CameraSlider_" + key
    row.custom_minimum_size.y = 28.0
    row.add_theme_constant_override("separation", 8)
    layout.add_child(row)

    var value_label := Label.new()
    value_label.name = "Label_" + key
    value_label.custom_minimum_size.x = 112.0
    value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    value_label.add_theme_color_override("font_color", Color("#f4eed7"))
    value_label.add_theme_font_size_override("font_size", 12)
    row.add_child(value_label)
    camera_slider_labels[key] = value_label

    var slider := HSlider.new()
    slider.name = "Slider_" + key
    slider.min_value = minimum
    slider.max_value = maximum
    slider.step = step
    slider.value = initial_value
    slider.focus_mode = Control.FOCUS_NONE
    slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    slider.custom_minimum_size = Vector2(180.0, 26.0)
    row.add_child(slider)
    camera_sliders[key] = slider

    if key == "pitch":
        pitch_slider = slider
        slider.value_changed.connect(_on_camera_pitch_changed)
        _on_camera_pitch_changed(slider.value)
    elif key == "height":
        slider.value_changed.connect(_on_camera_height_changed)
        _on_camera_height_changed(slider.value)
    elif key == "perspective":
        slider.value_changed.connect(_on_camera_perspective_changed)
        _on_camera_perspective_changed(slider.value)
    elif key == "visibility":
        slider.value_changed.connect(_on_visibility_changed)
        _on_visibility_changed(slider.value)

func _on_camera_pitch_changed(value: float) -> void:
    if world != null:
        world.set_camera_pitch_degrees(value)
    var label := camera_slider_labels.get("pitch") as Label
    if label != null:
        label.text = "НАКЛОН: %d°" % roundi(value)

func _on_camera_height_changed(value: float) -> void:
    if world != null:
        world.set_camera_height(value)
    var label := camera_slider_labels.get("height") as Label
    if label != null:
        label.text = "ВЫСОТА: %.1f м" % value

func _on_camera_perspective_changed(value: float) -> void:
    if world != null:
        world.set_camera_perspective(value)
    var label := camera_slider_labels.get("perspective") as Label
    if label != null:
        label.text = "ПЕРСПЕКТ.: %d%%" % roundi(value)

func _on_visibility_changed(value: float) -> void:
    if world != null:
        world.set_visibility_distance(value)
    var label := camera_slider_labels.get("visibility") as Label
    if label != null:
        label.text = "ВИДИМОСТЬ: %d м" % roundi(value)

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
    var h: float = viewport_size.y
    var w: float = viewport_size.x
    var scale_factor: float = h / 720.0
    var margin: float = maxf(10.0, 18.0 * scale_factor)
    var gap: float = maxf(7.0, 12.0 * scale_factor)
    var cluster_gap: float = maxf(12.0, 20.0 * scale_factor)
    var available: float = w - margin * 2.0 - gap * 4.0 - cluster_gap
    var diameter: float = minf(132.0 * scale_factor, h * 0.18)
    diameter = maxf(40.0, minf(diameter, available / 5.0))
    var radius: float = diameter * 0.5
    var row_y: float = h - margin - radius

    # Left pair and right triple are independently anchored to screen edges.
    # Diameter is constrained by both viewport dimensions, preventing visual
    # circles and multitouch hit areas from overlapping or leaving the screen.
    var left_x: float = margin + radius
    var left_right_x: float = left_x + diameter + gap
    var right_run_x: float = w - margin - radius
    var right_walk_x: float = right_run_x - diameter - gap
    var right_back_x: float = right_walk_x - diameter - gap
    _place("left", Vector2(left_x, row_y), diameter)
    _place("right", Vector2(left_right_x, row_y), diameter)
    _place("back", Vector2(right_back_x, row_y), diameter)
    _place("walk", Vector2(right_walk_x, row_y), diameter)
    _place("run", Vector2(right_run_x, row_y), diameter)

    var around_diameter: float = diameter * 0.88
    var around_y: float = row_y - radius - around_diameter * 0.5 - gap
    _place("around", Vector2(right_run_x, around_y), around_diameter)
    _place("interact", Vector2(w * 0.5, h * 0.42), diameter * 0.64)
    if interaction_message != null:
        interaction_message.position = Vector2(margin, h * 0.34)
        interaction_message.size = Vector2(w - margin * 2.0, 48.0 * scale_factor)
    var light_diameter: float = diameter * 0.82
    _place("light", Vector2(w - margin - light_diameter * 0.5,
        margin + light_diameter * 0.5), light_diameter)
    _place("glasses", Vector2(margin + light_diameter * 0.5,
        margin + light_diameter * 0.5), light_diameter)

    compass.position = Vector2(margin, h * 0.44)
    if fps_panel != null:
        fps_panel.position = Vector2(margin, margin + light_diameter + 8.0)
        fps_panel.size = Vector2(126.0, 30.0)
    if diagnostics_button != null:
        diagnostics_button.position = Vector2(margin, margin + light_diameter + 43.0)
        diagnostics_button.size = Vector2(138.0, 32.0)
    if camera_settings_button != null:
        camera_settings_button.position = Vector2(margin, margin + light_diameter + 80.0)
        camera_settings_button.size = Vector2(138.0, 32.0)
    if time_advance_button != null:
        time_advance_button.position = Vector2(w - margin - 126.0,
            margin + light_diameter + 8.0)
        time_advance_button.size = Vector2(126.0, 32.0)
    if world_map_button != null:
        world_map_button.position = Vector2(w - margin - 88.0,
            margin + light_diameter + 43.0)
        world_map_button.size = Vector2(88.0, 32.0)

    if pitch_panel != null:
        var panel_width: float = minf(360.0, maxf(250.0, w - margin * 2.0))
        pitch_panel.custom_minimum_size = Vector2(panel_width, 190.0 * scale_factor)
        if pitch_slider != null:
            pitch_slider.custom_minimum_size.x = maxf(170.0, panel_width - 150.0)

func _place(key: String, center: Vector2, diameter: float) -> void:
    var button: Button = buttons[key]
    button.custom_minimum_size = Vector2(diameter, diameter)
    button.size = Vector2(diameter, diameter)
    button.position = center - Vector2.ONE * (diameter * 0.5)
    var compact_label: bool = key in ["back", "around", "light"]
    button.add_theme_font_size_override("font_size",
        maxi(11, roundi(diameter * (0.135 if compact_label else 0.16))))

    var touch_button: TouchScreenButton = touch_buttons[key]
    touch_button.position = center
    var circle: CircleShape2D = touch_button.shape as CircleShape2D
    if circle != null:
        circle.radius = diameter * 0.5
