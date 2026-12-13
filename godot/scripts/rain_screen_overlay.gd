extends Control

const WEATHER_RAIN := 2
const WEATHER_STORM := 3

var streak_count := 0
var _elapsed := 0.0
var _wind_speed := 42.0
var _fall_speed := 470.0
var _streak_alpha := 0.68


func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    visible = false


func set_weather_mode(mode: int) -> void:
    if mode == WEATHER_RAIN:
        streak_count = 165
        _wind_speed = 34.0
        _fall_speed = 430.0
        _streak_alpha = 0.64
    elif mode == WEATHER_STORM:
        streak_count = 285
        _wind_speed = 82.0
        _fall_speed = 690.0
        _streak_alpha = 0.78
    else:
        streak_count = 0
    visible = streak_count > 0
    queue_redraw()


func _process(delta: float) -> void:
    if not visible:
        return
    _elapsed += clampf(delta, 0.0, 0.05)
    queue_redraw()


func _draw() -> void:
    var viewport_size := size
    if viewport_size.x < 2.0 or viewport_size.y < 2.0:
        return
    var storm := streak_count > 200
    var segments := PackedVector2Array()
    for index in range(streak_count):
        var seed := float(index)
        var variation := 0.78 + fposmod(seed * 0.6180339, 0.34)
        var x := fposmod(
            seed * 83.31 + sin(seed * 12.9898) * 27.0 + _elapsed * _wind_speed,
            viewport_size.x
        )
        var y := fposmod(
            seed * 137.17 + cos(seed * 4.13) * 19.0 + _elapsed * _fall_speed * variation,
            viewport_size.y
        )
        var streak_length := 17.0 if storm else 12.0
        var slant := 7.0 if storm else 3.5
        segments.append(Vector2(x, y))
        segments.append(Vector2(x - slant, y + streak_length))
    draw_multiline(segments, Color(0.69, 0.84, 1.0, _streak_alpha), 1.3, true)
