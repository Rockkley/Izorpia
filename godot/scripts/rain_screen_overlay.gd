extends Control

const WEATHER_RAIN := 2
const WEATHER_STORM := 3
const RainShader := preload("res://shaders/rain_effect.gdshader")

var streak_count := 0
var _elapsed := 0.0
var _shader_material: ShaderMaterial


func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _shader_material = ShaderMaterial.new()
    _shader_material.shader = RainShader
    material = _shader_material
    visible = false


func set_weather_mode(mode: int) -> void:
    if mode == WEATHER_RAIN:
        streak_count = 165
        _shader_material.set_shader_parameter("rain_strength", 0.34)
        _shader_material.set_shader_parameter("wind_angle", -0.18)
        _shader_material.set_shader_parameter("wind_strength", 0.12)
    elif mode == WEATHER_STORM:
        streak_count = 285
        _shader_material.set_shader_parameter("rain_strength", 0.58)
        _shader_material.set_shader_parameter("wind_angle", -0.34)
        _shader_material.set_shader_parameter("wind_strength", 0.28)
    else:
        streak_count = 0
        _shader_material.set_shader_parameter("rain_strength", 0.0)
    visible = streak_count > 0
    _shader_material.set_shader_parameter("viewport_size", size)
    queue_redraw()


func _process(delta: float) -> void:
    if not visible or _shader_material == null:
        return
    _elapsed += clampf(delta, 0.0, 0.05)
    _shader_material.set_shader_parameter("animation_time", _elapsed)
    _shader_material.set_shader_parameter("viewport_size", size)


func _draw() -> void:
    if visible:
        draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE)
