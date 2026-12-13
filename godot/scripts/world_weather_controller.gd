extends Node3D

const RainScreenOverlayScript = preload("res://scripts/rain_screen_overlay.gd")

const WEATHER_CLEAR := 0
const WEATHER_CLOUDY := 1
const WEATHER_RAIN := 2
const WEATHER_STORM := 3

const CITY_LIMIT := 148.0
const STREET_CROSSING_HALF_WIDTH := 3.4
const STREET_LANES := [-126.0, -90.0, -54.0, -18.0, 18.0, 54.0, 90.0, 126.0]
const RIPPLE_POOL_SIZE := 8
const RAIN_MAX_COUNT := 760
const RAIN_FIELD_RADIUS := 16.0
const RAIN_FIELD_TOP := 18.0
const PUDDLE_WETNESS_RISE_PER_SECOND := 0.035
const PUDDLE_WETNESS_DRY_PER_SECOND := 0.10

var player: CharacterBody3D
var sun: DirectionalLight3D
var world_environment: Environment
var surface_library: Object
var weather_mode := WEATHER_CLEAR

var rain_instance: MultiMeshInstance3D
var rain_multimesh: MultiMesh
var _rain_positions: Array[Vector3] = []
var rain_rng := RandomNumberGenerator.new()
var rain_fall_speed := 17.0
var rain_wind := Vector3(-1.4, 0.0, -0.8)
var puddle_instance: MultiMeshInstance3D
var puddle_material: ShaderMaterial
var puddle_positions: Array[Vector3] = []
var weather_tint: ColorRect
var rain_screen_overlay: Control
var _puddle_wetness := 0.0
var _target_puddle_wetness := 0.0
var _ripple_states: Array[Dictionary] = []
var _ripple_cursor := 0
var _footstep_cooldown := 0.0
var _animation_time := 0.0
var _configured := false


func configure(
    target_player: CharacterBody3D,
    target_sun: DirectionalLight3D,
    target_environment: Environment,
    target_surface_library: Object
) -> void:
    player = target_player
    sun = target_sun
    world_environment = target_environment
    surface_library = target_surface_library
    _create_weather_tint()
    _create_rain_field()
    _create_puddles()
    _create_ripple_pool()
    _configured = true
    _apply_weather_state()


func set_weather_mode(mode: int) -> void:
    var next_mode := clampi(mode, WEATHER_CLEAR, WEATHER_STORM)
    if weather_mode == next_mode:
        return
    weather_mode = next_mode
    _apply_weather_state()


func get_weather_mode() -> int:
    return weather_mode


func get_snapshot() -> Dictionary:
    var rain_active := is_instance_valid(rain_instance) and rain_instance.visible
    var puddles_visible := is_instance_valid(puddle_instance) and puddle_instance.visible
    var active_ripples := get_active_ripple_count()
    var wetness := _puddle_wetness
    return {
        "mode": weather_mode,
        "rain_emitting": rain_active,
        "rain_amount": rain_multimesh.visible_instance_count if rain_active and is_instance_valid(rain_multimesh) else 0,
        "puddles_visible": puddles_visible,
        "puddle_count": puddle_positions.size(),
        "wetness": wetness,
        "active_ripples": active_ripples
    }


func get_puddle_positions() -> Array[Vector3]:
    return puddle_positions.duplicate()


func get_puddle_reveal_threshold(index: int) -> float:
    var seed_value: float = sin(float(index) * 12.9898) * 43758.5453
    var random_fraction: float = seed_value - floor(seed_value)
    return lerpf(0.02, 0.48, random_fraction)


func get_active_ripple_count() -> int:
    var active_count := 0
    for state in _ripple_states:
        if bool(state.get("active", false)):
            active_count += 1
    return active_count


func tick(delta: float) -> void:
    if not _configured:
        return
    _animation_time += maxf(delta, 0.0)
    _footstep_cooldown = maxf(0.0, _footstep_cooldown - delta)
    if puddle_material != null:
        puddle_material.set_shader_parameter("animation_time", _animation_time)
    _advance_puddle_wetness(delta)
    _advance_rain_field(delta)
    _advance_ripples(delta)
    _check_for_puddle_footsteps()


func _create_weather_tint() -> void:
    var tint_layer := CanvasLayer.new()
    tint_layer.name = "WeatherTintLayer"
    tint_layer.layer = 1
    add_child(tint_layer)

    weather_tint = ColorRect.new()
    weather_tint.name = "WeatherTint"
    weather_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    weather_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
    weather_tint.color = Color(0.0, 0.0, 0.0, 0.0)
    tint_layer.add_child(weather_tint)

    rain_screen_overlay = RainScreenOverlayScript.new()
    rain_screen_overlay.name = "RainScreenOverlay"
    rain_screen_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    rain_screen_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
    tint_layer.add_child(rain_screen_overlay)


func _create_rain_field() -> void:
    var rain_mesh := QuadMesh.new()
    rain_mesh.size = Vector2(0.052, 0.88)
    var rain_material := StandardMaterial3D.new()
    rain_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    rain_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    rain_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
    rain_material.albedo_color = Color(0.88, 0.94, 1.0, 1.0)
    rain_material.no_depth_test = true
    rain_mesh.material = rain_material

    rain_rng.seed = 20261213
    rain_multimesh = MultiMesh.new()
    rain_multimesh.transform_format = MultiMesh.TRANSFORM_3D
    rain_multimesh.mesh = rain_mesh
    rain_multimesh.instance_count = RAIN_MAX_COUNT
    # Populate the transform buffer before hiding the field. On Mobile the
    # zero-visible state can leave freshly allocated instance transforms unset.
    _rain_positions.clear()
    for index in range(RAIN_MAX_COUNT):
        var scale_value := rain_rng.randf_range(0.78, 1.24)
        var streak_basis := Basis.IDENTITY.scaled(Vector3(scale_value, scale_value, 1.0))
        var streak_position := Vector3(
            rain_rng.randf_range(-RAIN_FIELD_RADIUS, RAIN_FIELD_RADIUS),
            rain_rng.randf_range(2.0, RAIN_FIELD_TOP),
            rain_rng.randf_range(-RAIN_FIELD_RADIUS, RAIN_FIELD_RADIUS)
        )
        _rain_positions.append(streak_position)
        rain_multimesh.set_instance_transform(index, Transform3D(streak_basis, streak_position))
    # Keep a non-zero visible count even while the parent node is hidden in dry weather.
    # A zero count prevents the Mobile MultiMesh buffer from being read back reliably.
    rain_multimesh.visible_instance_count = 520
    rain_multimesh.custom_aabb = AABB(
        Vector3(-RAIN_FIELD_RADIUS - 2.0, -3.0, -RAIN_FIELD_RADIUS - 2.0),
        Vector3((RAIN_FIELD_RADIUS + 2.0) * 2.0, RAIN_FIELD_TOP + 8.0, (RAIN_FIELD_RADIUS + 2.0) * 2.0)
    )

    rain_instance = MultiMeshInstance3D.new()
    rain_instance.name = "RainStreaks"
    rain_instance.multimesh = rain_multimesh
    rain_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    rain_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    rain_instance.layers = 1
    rain_instance.extra_cull_margin = 32.0
    rain_instance.visible = false
    add_child(rain_instance)
    # Keep the controller's reference aligned with the resource actually bound
    # to the live MultiMeshInstance3D renderer.
    rain_multimesh = rain_instance.multimesh


func _set_rain_probe_position(index: int, position: Vector3) -> void:
    if index < 0 or index >= _rain_positions.size():
        return
    _rain_positions[index] = position
    if is_instance_valid(rain_multimesh):
        rain_multimesh.set_instance_transform(index, Transform3D(Basis.IDENTITY, position))


func _get_rain_probe_position(index: int) -> Vector3:
    if index < 0 or index >= _rain_positions.size():
        return Vector3.ZERO
    return _rain_positions[index]


func _advance_rain_field(delta: float) -> void:
    if not is_instance_valid(rain_instance) or not rain_instance.visible or rain_multimesh == null:
        return
    # Particle simulation must not depend on the player reference being valid.
    # The renderer follows the player when available; streaks still animate if
    # the player node is temporarily unavailable during scene transitions.
    if is_instance_valid(player):
        rain_instance.global_position = player.global_position
    var frame_delta := clampf(delta, 0.0, 0.05)
    var visible_count := rain_multimesh.visible_instance_count
    for index in range(visible_count):
        var streak_position: Vector3 = _rain_positions[index]
        streak_position.x += rain_wind.x * frame_delta
        streak_position.z += rain_wind.z * frame_delta
        streak_position.y -= rain_fall_speed * frame_delta
        if streak_position.y < -1.0 or absf(streak_position.x) > RAIN_FIELD_RADIUS + 1.0 or absf(streak_position.z) > RAIN_FIELD_RADIUS + 1.0:
            streak_position.x = rain_rng.randf_range(-RAIN_FIELD_RADIUS, RAIN_FIELD_RADIUS)
            streak_position.z = rain_rng.randf_range(-RAIN_FIELD_RADIUS, RAIN_FIELD_RADIUS)
            streak_position.y = rain_rng.randf_range(9.0, RAIN_FIELD_TOP)
        _rain_positions[index] = streak_position
        rain_multimesh.set_instance_transform(
            index, Transform3D(Basis.IDENTITY, streak_position)
        )


func _create_puddles() -> void:
    puddle_positions = _generate_puddle_positions()
    var puddle_mesh := PlaneMesh.new()
    puddle_mesh.size = Vector2(1.85, 1.12)
    puddle_material = _make_puddle_material()
    puddle_mesh.material = puddle_material

    var multimesh := MultiMesh.new()
    multimesh.transform_format = MultiMesh.TRANSFORM_3D
    multimesh.mesh = puddle_mesh
    multimesh.instance_count = puddle_positions.size()
    multimesh.visible_instance_count = puddle_positions.size()

    var rng := RandomNumberGenerator.new()
    rng.seed = 20261213
    for index in range(puddle_positions.size()):
        var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
        basis = basis.scaled(Vector3(
            rng.randf_range(0.82, 1.18),
            1.0,
            rng.randf_range(0.78, 1.22)
        ))
        multimesh.set_instance_transform(index, Transform3D(basis, puddle_positions[index]))

    multimesh.custom_aabb = AABB(
        Vector3(-CITY_LIMIT, -0.05, -CITY_LIMIT),
        Vector3(CITY_LIMIT * 2.0, 0.25, CITY_LIMIT * 2.0)
    )
    puddle_instance = MultiMeshInstance3D.new()
    puddle_instance.name = "RainPuddles"
    puddle_instance.multimesh = multimesh
    puddle_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    puddle_instance.layers = 1
    puddle_instance.extra_cull_margin = 8.0
    puddle_instance.visible = false
    add_child(puddle_instance)


func _generate_puddle_positions() -> Array[Vector3]:
    var segments: Array[Vector2] = []
    var cursor := -CITY_LIMIT
    for lane in STREET_LANES:
        var segment_end: float = lane - STREET_CROSSING_HALF_WIDTH
        if segment_end > cursor:
            segments.append(Vector2(cursor, segment_end))
        cursor = lane + STREET_CROSSING_HALF_WIDTH
    if cursor < CITY_LIMIT:
        segments.append(Vector2(cursor, CITY_LIMIT))

    var positions: Array[Vector3] = [
        Vector3(18.0, 0.036, 20.2),
        Vector3(16.2, 0.036, 18.8),
        Vector3(20.2, 0.036, 18.8),
        Vector3(18.0, 0.036, 15.8),
        Vector3(15.8, 0.036, 21.0),
        Vector3(20.8, 0.036, 21.0)
    ]
    var rng := RandomNumberGenerator.new()
    rng.seed = 20261213
    for lane in STREET_LANES:
        for segment in segments:
            if is_equal_approx(lane, 54.0) and segment.x >= 18.0 and segment.y <= 90.0:
                continue
            if segment.y - segment.x < 10.0:
                continue
            var along_road := rng.randf_range(segment.x + 3.0, segment.y - 3.0)
            positions.append(Vector3(
                lane + rng.randf_range(-2.35, 2.35),
                0.034,
                along_road
            ))
            if rng.randi_range(0, 2) == 0 and positions.size() < 180:
                var second_along := rng.randf_range(segment.x + 4.0, segment.y - 4.0)
                positions.append(Vector3(
                    lane + rng.randf_range(-2.35, 2.35),
                    0.034,
                    second_along
                ))

    for lane in STREET_LANES:
        for segment in segments:
            if is_equal_approx(lane, 54.0) and segment.x >= 18.0 and segment.y <= 90.0:
                continue
            if segment.y - segment.x < 10.0:
                continue
            var along_road := rng.randf_range(segment.x + 3.0, segment.y - 3.0)
            positions.append(Vector3(
                along_road,
                0.034,
                lane + rng.randf_range(-2.35, 2.35)
            ))
            if rng.randi_range(0, 2) == 0 and positions.size() < 180:
                var second_along := rng.randf_range(segment.x + 4.0, segment.y - 4.0)
                positions.append(Vector3(
                    second_along,
                    0.034,
                    lane + rng.randf_range(-2.35, 2.35)
                ))
    return positions


func _make_puddle_material() -> ShaderMaterial:
    var shader := Shader.new()
    shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_prepass_alpha, cull_disabled;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float animation_time = 0.0;
uniform float wetness = 0.0;

varying float puddle_reveal_threshold;

void vertex() {
    float seed = sin(float(INSTANCE_ID) * 12.9898) * 43758.5453;
    float random_fraction = fract(seed);
    puddle_reveal_threshold = mix(0.02, 0.48, random_fraction);
}

void fragment() {
    vec2 wave = vec2(
        sin(UV.x * 22.0 + animation_time * 1.45) + cos(UV.y * 17.0 - animation_time * 1.2),
        cos(UV.y * 20.0 + animation_time * 1.35) + sin(UV.x * 19.0 - animation_time * 1.1)
    ) * 0.0022;
    vec2 reflection_uv = clamp(SCREEN_UV + wave, vec2(0.002), vec2(0.998));
    vec3 reflected_scene = texture(screen_texture, reflection_uv).rgb;
    vec3 water_tint = vec3(0.055, 0.105, 0.13);
    ALBEDO = mix(water_tint, reflected_scene, 0.78);
    float puddle_reveal = smoothstep(puddle_reveal_threshold, puddle_reveal_threshold + 0.14, wetness);
    ALPHA = 0.90 * wetness * puddle_reveal;
}
"""
    var material := ShaderMaterial.new()
    material.shader = shader
    material.render_priority = 1
    material.set_shader_parameter("wetness", 0.0)
    return material


func _create_ripple_pool() -> void:
    var shader := Shader.new()
    shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled;

uniform float opacity = 0.0;

void fragment() {
    ALBEDO = vec3(0.48, 0.76, 0.91);
    ALPHA = opacity;
}
"""
    for index in range(RIPPLE_POOL_SIZE):
        var ring_mesh := TorusMesh.new()
        ring_mesh.inner_radius = 0.43
        ring_mesh.outer_radius = 0.5
        ring_mesh.rings = 4
        ring_mesh.ring_segments = 16

        var ring_material := ShaderMaterial.new()
        ring_material.shader = shader
        ring_material.set_shader_parameter("opacity", 0.0)

        var ring := MeshInstance3D.new()
        ring.name = "PuddleRipple_%02d" % index
        ring.mesh = ring_mesh
        ring.material_override = ring_material
        ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        ring.visible = false
        add_child(ring)
        _ripple_states.append({
            "node": ring,
            "material": ring_material,
            "progress": 1.0,
            "active": false
        })


func _apply_weather_state() -> void:
    var rain_active := weather_mode == WEATHER_RAIN or weather_mode == WEATHER_STORM
    var wetness := 0.0
    var tint_color := Color(0.0, 0.0, 0.0, 0.0)

    match weather_mode:
        WEATHER_CLOUDY:
            tint_color = Color(0.14, 0.17, 0.20, 0.12)
        WEATHER_RAIN:
            wetness = 0.72
            tint_color = Color(0.10, 0.14, 0.19, 0.08)
        WEATHER_STORM:
            wetness = 1.0
            tint_color = Color(0.035, 0.055, 0.085, 0.20)

    _target_puddle_wetness = wetness
    if is_instance_valid(rain_instance) and rain_multimesh != null:
        rain_multimesh.visible_instance_count = RAIN_MAX_COUNT if weather_mode == WEATHER_STORM else 520
        rain_instance.visible = rain_active
    rain_fall_speed = 23.0 if weather_mode == WEATHER_STORM else 17.0
    rain_wind = Vector3(-4.0, 0.0, -2.2) if weather_mode == WEATHER_STORM else Vector3(-1.4, 0.0, -0.8)
    if is_instance_valid(puddle_instance):
        puddle_instance.visible = rain_active or _puddle_wetness > 0.005
    if puddle_material != null:
        puddle_material.set_shader_parameter("wetness", _puddle_wetness)
    if surface_library != null and is_instance_valid(surface_library):
        surface_library.call("_set_weather_wetness", _puddle_wetness)
    if rain_screen_overlay != null:
        rain_screen_overlay.call("set_weather_mode", weather_mode)
        rain_screen_overlay.set_meta("wind_vector", rain_wind)
    if is_instance_valid(weather_tint):
        weather_tint.color = tint_color
    if not rain_active:
        _hide_all_ripples()


func _advance_puddle_wetness(delta: float) -> void:
    var frame_delta := maxf(delta, 0.0)
    var rising := _target_puddle_wetness > _puddle_wetness
    var rate := PUDDLE_WETNESS_RISE_PER_SECOND if rising else PUDDLE_WETNESS_DRY_PER_SECOND
    var old_wetness := _puddle_wetness
    _puddle_wetness = move_toward(_puddle_wetness, _target_puddle_wetness, rate * frame_delta)
    if is_instance_valid(puddle_instance):
        puddle_instance.visible = _target_puddle_wetness > 0.0 or _puddle_wetness > 0.005
    if absf(_puddle_wetness - old_wetness) >= 0.0005:
        if puddle_material != null:
            puddle_material.set_shader_parameter("wetness", _puddle_wetness)
        if surface_library != null and is_instance_valid(surface_library):
            surface_library.call("_set_weather_wetness", _puddle_wetness)


func _check_for_puddle_footsteps() -> void:
    if weather_mode != WEATHER_RAIN and weather_mode != WEATHER_STORM:
        return
    if not is_instance_valid(player):
        return
    if _footstep_cooldown > 0.0:
        return
    var horizontal_speed := Vector2(player.velocity.x, player.velocity.z).length()
    if horizontal_speed < 0.45:
        return

    var player_position := player.global_position
    for puddle_position in puddle_positions:
        var distance := Vector2(
            player_position.x - puddle_position.x,
            player_position.z - puddle_position.z
        ).length()
        if distance <= 1.25:
            _emit_ripple(puddle_position)
            _footstep_cooldown = 0.34
            return


func _emit_ripple(position: Vector3) -> void:
    if _ripple_states.is_empty():
        return
    var state: Dictionary = _ripple_states[_ripple_cursor]
    var ring := state["node"] as MeshInstance3D
    var material := state["material"] as ShaderMaterial
    ring.global_position = position + Vector3(0.0, 0.043, 0.0)
    ring.scale = Vector3.ONE * 0.22
    ring.visible = true
    material.set_shader_parameter("opacity", 0.76)
    state["progress"] = 0.0
    state["active"] = true
    _ripple_states[_ripple_cursor] = state
    _ripple_cursor = posmod(_ripple_cursor + 1, _ripple_states.size())


func _advance_ripples(delta: float) -> void:
    for index in range(_ripple_states.size()):
        var state: Dictionary = _ripple_states[index]
        if not bool(state.get("active", false)):
            continue
        var progress := minf(1.0, float(state["progress"]) + delta / 0.62)
        state["progress"] = progress
        var ring := state["node"] as MeshInstance3D
        var material := state["material"] as ShaderMaterial
        var scale_value := lerpf(0.22, 1.35, progress)
        ring.scale = Vector3.ONE * scale_value
        material.set_shader_parameter("opacity", 0.76 * (1.0 - progress))
        if progress >= 1.0:
            ring.visible = false
            state["active"] = false
        _ripple_states[index] = state


func _hide_all_ripples() -> void:
    for index in range(_ripple_states.size()):
        var state: Dictionary = _ripple_states[index]
        var ring := state["node"] as MeshInstance3D
        var material := state["material"] as ShaderMaterial
        ring.visible = false
        material.set_shader_parameter("opacity", 0.0)
        state["active"] = false
        state["progress"] = 1.0
        _ripple_states[index] = state
