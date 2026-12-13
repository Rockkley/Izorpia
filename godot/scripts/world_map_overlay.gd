extends Control

signal close_requested

const MAP_LIMIT := 148.0
const STREET_LANES: Array[float] = [-126.0, -90.0, -54.0, -18.0, 18.0, 54.0, 90.0, 126.0]

var tracked_player: Node3D
var _close_button: Button


func configure(target_player: Node3D) -> void:
    tracked_player = target_player
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_STOP
    _close_button = Button.new()
    _close_button.name = "MapCloseButton"
    _close_button.text = "ЗАКРЫТЬ"
    _close_button.focus_mode = Control.FOCUS_NONE
    _close_button.custom_minimum_size = Vector2(108.0, 36.0)
    _close_button.add_theme_font_size_override("font_size", 13)
    _close_button.pressed.connect(request_close)
    add_child(_close_button)
    _layout_close_button()
    queue_redraw()


func _notification(what: int) -> void:
    if what == NOTIFICATION_RESIZED:
        _layout_close_button()


func _layout_close_button() -> void:
    if _close_button == null:
        return
    var panel_width := minf(size.x - 24.0, 640.0)
    var panel_height := minf(size.y - 36.0, 620.0)
    var panel_left := (size.x - panel_width) * 0.5
    var panel_top := (size.y - panel_height) * 0.5
    _close_button.position = Vector2(panel_left + panel_width - 124.0, panel_top + 12.0)
    _close_button.size = Vector2(108.0, 36.0)


func request_close() -> void:
    close_requested.emit()


func get_player_world_position() -> Vector2:
    if not is_instance_valid(tracked_player):
        return Vector2.ZERO
    return Vector2(tracked_player.global_position.x, tracked_player.global_position.z)


func _process(_delta: float) -> void:
    if is_instance_valid(tracked_player):
        queue_redraw()


func _draw() -> void:
    var viewport_size := size
    if viewport_size.x < 2.0 or viewport_size.y < 2.0:
        return
    draw_rect(Rect2(Vector2.ZERO, viewport_size), Color(0.015, 0.025, 0.025, 0.90), true)

    var panel_size := Vector2(minf(viewport_size.x - 24.0, 640.0), minf(viewport_size.y - 36.0, 620.0))
    var panel_rect := Rect2((viewport_size - panel_size) * 0.5, panel_size)
    draw_rect(panel_rect, Color("#17251f"), true)
    draw_rect(panel_rect, Color("#819584"), false, 2.0)
    draw_string(ThemeDB.fallback_font, panel_rect.position + Vector2(18.0, 36.0),
        "КАРТА РАЙОНА", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 18, Color("#f1ecd8"))

    var map_size := maxf(120.0, minf(panel_size.x - 32.0, panel_size.y - 106.0))
    var map_rect := Rect2(
        Vector2(panel_rect.position.x + (panel_size.x - map_size) * 0.5, panel_rect.position.y + 58.0),
        Vector2.ONE * map_size
    )
    var map_scale := map_size / (MAP_LIMIT * 2.0)
    draw_rect(map_rect, Color("#26362e"), true)

    for lane in STREET_LANES:
        var x := map_rect.position.x + (MAP_LIMIT + lane) * map_scale
        var y := map_rect.position.y + (MAP_LIMIT + lane) * map_scale
        draw_line(Vector2(x, map_rect.position.y), Vector2(x, map_rect.end.y),
            Color("#69776d"), maxf(3.0, 7.2 * map_scale), true)
        draw_line(Vector2(map_rect.position.x, y), Vector2(map_rect.end.x, y),
            Color("#69776d"), maxf(3.0, 7.2 * map_scale), true)
        draw_line(Vector2(x, map_rect.position.y), Vector2(x, map_rect.end.y),
            Color("#303b34"), maxf(1.8, 4.7 * map_scale), true)
        draw_line(Vector2(map_rect.position.x, y), Vector2(map_rect.end.x, y),
            Color("#303b34"), maxf(1.8, 4.7 * map_scale), true)

    var park_center := _world_to_map(Vector2(54.0, 54.0), map_rect, map_scale)
    var park_size := Vector2.ONE * (18.0 * map_scale)
    draw_rect(Rect2(park_center - park_size * 0.5, park_size), Color("#456d49"), true)
    draw_string(ThemeDB.fallback_font, park_center + Vector2(-13.0, 3.0),
        "ПАРК", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 9, Color("#e4edcf"))

    if is_instance_valid(tracked_player):
        var world_position := get_player_world_position()
        var marker_position := _world_to_map(world_position, map_rect, map_scale)
        var forward := -tracked_player.global_transform.basis.z
        var direction := Vector2(forward.x, forward.z).normalized()
        if direction.length_squared() < 0.01:
            direction = Vector2(0.0, -1.0)
        var side := Vector2(-direction.y, direction.x)
        var marker := PackedVector2Array([
            marker_position + direction * 10.0,
            marker_position - direction * 6.0 + side * 5.5,
            marker_position - direction * 6.0 - side * 5.5
        ])
        draw_colored_polygon(marker, Color("#ffcf62"))
        draw_circle(marker_position, 4.0, Color.WHITE)
        var coordinates := "Игрок: X %.1f м   Z %.1f м" % [
            tracked_player.global_position.x, tracked_player.global_position.z
        ]
        draw_string(ThemeDB.fallback_font,
            panel_rect.position + Vector2(18.0, panel_size.y - 18.0),
            coordinates, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, Color("#e8e4d3"))
    else:
        draw_string(ThemeDB.fallback_font,
            panel_rect.position + Vector2(18.0, panel_size.y - 18.0),
            "Положение игрока недоступно", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, Color("#e8e4d3"))


func _world_to_map(world_position: Vector2, map_rect: Rect2, map_scale: float) -> Vector2:
    return map_rect.position + Vector2(
        MAP_LIMIT + world_position.x,
        MAP_LIMIT + world_position.y
    ) * map_scale
