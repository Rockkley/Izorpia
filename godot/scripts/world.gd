class_name WorldController
extends Node3D

const CITY_LIMIT := 148.0
const PLAYER_SPAWN_POSITION := Vector3(18.0, 1.15, 18.0)
const CITY_LANES := [-126.0, -90.0, -54.0, -18.0, 18.0, 54.0, 90.0, 126.0]
const LOT_CENTERS := [-108.0, -72.0, -36.0, 0.0, 36.0, 72.0, 108.0]
const WALL_COLORS := [Color("#b59b76"), Color("#bba482"), Color("#a2977b"), Color("#c1b197")]
const ROOF_COLORS := [Color("#713f32"), Color("#4e5b60"), Color("#8a5038"), Color("#555348")]
# Match the old renderer's lower camera elevation while reducing physical distance.
const CAMERA_OFFSET := Vector3(7.35, 7.52, 7.35)
const CAMERA_SIZE := 8.2
const CAMERA_HORIZONTAL_DISTANCE := 10.394
const MOBILE_VIEW_DISTANCE := 74.0
const INTERACTION_SCAN_INTERVAL := 0.12
const LIGHTING_UPDATE_INTERVAL := 0.35
const LAMP_LOCAL_LIGHT_BUDGET := 20
const CAMERA_PITCH_MIN := 0.0
const CAMERA_PITCH_MAX := 65.0
const CAMERA_FOLLOW_TIME := 0.14
const STATIC_CHUNK_SIZE := 54.0
const STATIC_INITIAL_RADIUS := 78.0
const STATIC_INITIAL_LOD_BUDGET := 96
const ROTATION_BASE_TIME := 0.36
const ROTATION_EXTRA_STEP_TIME := 0.05

var player: PlayerController
var camera: Camera3D
var sun: DirectionalLight3D
var lamps: Array[OmniLight3D] = []
var traffic_signal_groups: Array[Dictionary] = []
var traffic_signal_clock := 0.0
var accent_lights: Array[OmniLight3D] = []
var window_glow_materials: Array[StandardMaterial3D] = []
var sign_glow_materials: Array[StandardMaterial3D] = []
var surface_textures: Dictionary = {}
var surface_normal_textures: Dictionary = {}
var world_environment: Environment
var sky_material: ShaderMaterial
var lamp_glow_material: StandardMaterial3D
var sky_update_accumulator := 0.0
var _lighting_update_accumulator := 0.0
var pixel_art_texture: ImageTexture
var camera_pitch_degrees := 25.0
var camera_height_offset := 0.0
var camera_perspective_strength := 20.0
var camera_yaw := 0.0
var camera_yaw_steps := 0.0
var camera_yaw_from_steps := 0.0
var camera_yaw_target_steps := 0.0
var camera_yaw_elapsed := 0.0
var camera_yaw_duration := ROTATION_BASE_TIME
var camera_yaw_delay_remaining := 0.0
var camera_yaw_animating := false
var last_turn_direction := 1
var camera_anchor_offset := 0.0
var camera_idle_time := 0.0
var camera_height_current := -1.0
var world_time := 9.0
var flashlight_on := false
var daylight_level := 1.0
var glasses_enabled := true
var glasses_blur_current := 0.0
var post_effect_layer: MeshInstance3D
var post_effect_material: ShaderMaterial
var camera_attributes: CameraAttributesPractical
var diagnostics_logger: Node
var distant_city_material: StandardMaterial3D
var distant_city_building_count := 0
var distant_skyline_root: Node3D
var lamp_bulb_count := 0
var streetlamp_pool_count := 0
var streetlamp_pool_material: ShaderMaterial
var streetlamp_pool_instance: MultiMeshInstance3D
var ground_tile_count := 0

# Static environment meshes are combined into material- and location-based
# batches after generation, limiting draw calls without losing coarse culling.
var _static_mesh_instances: Array[MeshInstance3D] = []
var _material_cache: Dictionary = {}
var _surface_material_cache: Dictionary = {}
var _primitive_mesh_cache: Dictionary = {}
var _lod_mesh_cache: Dictionary = {}
var _lod_generated_meshes := 0
var _lod_generated_levels := 0
var _lod_source_triangles := 0
var _lod_reduced_triangles := 0
var _static_batch_count := 0
var _static_shadow_batch_count := 0
var _static_initial_batch_count := 0
var _static_merge_complete := false
var _static_merge_started_usec := 0
var _static_merge_total_groups := 0
var _window_material_cache: Dictionary = {}
var _sign_material_cache: Dictionary = {}
var _sconce_material_cache: Dictionary = {}
var _unit_box_mesh: BoxMesh
var loading_hud: CanvasLayer
var _world_initialized := false
var _load_started_usec := 0
var _interaction_scan_timer := 0.0
var _current_interactable: Node3D

func _ready() -> void:
    _load_started_usec = Time.get_ticks_usec()
    diagnostics_logger = (load("res://scripts/diagnostics.gd") as Script).new()
    diagnostics_logger.name = "DiagnosticsLogger"
    add_child(diagnostics_logger)
    diagnostics_logger.call("start_session", self)
    # Switch to lower polygon levels sooner on mobile; detail is restored
    # automatically as projected mesh size increases while the player moves closer.
    get_viewport().mesh_lod_threshold = 12.0
    player = get_node("Player")
    player.set_physics_process(false)

    loading_hud = (load("res://scripts/hud.gd") as Script).new()
    loading_hud.name = "HUD"
    loading_hud.layer = 2
    add_child(loading_hud)
    loading_hud.call("setup", player, self)
    _set_loading_progress("Подготовка игры...", 0.01)
    await get_tree().process_frame

    _set_loading_progress("Загрузка анимаций персонажа...", 0.04)
    await player.initialize_visuals()
    _record_load_phase("player_visuals", _load_started_usec)

    _set_loading_progress("Подготовка освещения и материалов...", 0.10)
    _make_environment()
    _create_pixel_art_texture()
    _load_surface_textures()
    await get_tree().process_frame

    var phase_started_usec := Time.get_ticks_usec()
    await _make_terrain()
    _record_load_phase("terrain", phase_started_usec)
    phase_started_usec = Time.get_ticks_usec()
    await _make_village()
    _record_load_phase("village", phase_started_usec)
    phase_started_usec = Time.get_ticks_usec()
    await _make_trees()
    _record_load_phase("trees", phase_started_usec)
    phase_started_usec = Time.get_ticks_usec()
    _make_distant_skyline()
    _record_load_phase("distant_skyline", phase_started_usec)
    phase_started_usec = Time.get_ticks_usec()
    await _make_lamps()
    _record_load_phase("lamps", phase_started_usec)
    phase_started_usec = Time.get_ticks_usec()
    await _make_traffic_lights()
    _record_load_phase("traffic_lights", phase_started_usec)

    _set_loading_progress("Расстановка объектов...", 0.88)
    _make_street_furniture()
    await get_tree().process_frame

    _set_loading_progress("Группировка одинаковых моделей...", 0.92)
    var remaining_static_groups: Dictionary = await _combine_static_geometry()

    _make_camera()
    _create_post_processing()

    # (0, 0) is occupied by the church's solid hall collision. Start in the
    # center of the open road junction at (18, 18), not inside a building.
    player.global_position = PLAYER_SPAWN_POSITION
    player.reset_physics_interpolation()
    player.velocity = Vector3.ZERO
    # Let Godot register all static collision shapes in the physics server
    # before the CharacterBody3D starts simulating gravity.
    await get_tree().physics_frame
    await get_tree().physics_frame
    player.global_position = PLAYER_SPAWN_POSITION
    player.reset_physics_interpolation()
    player.velocity = Vector3.ZERO
    _world_initialized = true
    player.set_physics_process(true)
    var load_seconds := float(Time.get_ticks_usec() - _load_started_usec) / 1000000.0
    loading_hud.call("finish_loading", load_seconds)
    print("WORLD_READY total_seconds=%.2f initial_batches=%d remaining_groups=%d scene_children=%d" % [
        load_seconds, _static_initial_batch_count, remaining_static_groups.size(), get_child_count()
    ])
    _record_diagnostic_event("WORLD_READY", {
        "load_seconds": load_seconds,
        "initial_batches": _static_initial_batch_count,
        "remaining_groups": remaining_static_groups.size(),
        "scene_children": get_child_count(),
        "source_meshes": _static_mesh_instances.size(),
        "lod_meshes": _lod_generated_meshes,
        "diagnostics_snapshot": get_diagnostics_snapshot()
    })
    if remaining_static_groups.is_empty():
        _static_merge_complete = true
    else:
        call_deferred("_finish_remaining_static_geometry", remaining_static_groups)

func _set_loading_progress(message: String, progress: float) -> void:
    if is_instance_valid(loading_hud):
        loading_hud.call("set_loading_progress", message, clampf(progress, 0.0, 1.0))
    _record_diagnostic_event("LOAD_PROGRESS", {"message": message, "progress": clampf(progress, 0.0, 1.0)})


func _record_load_phase(phase_name: String, phase_started_usec: int) -> void:
    var seconds := float(Time.get_ticks_usec() - phase_started_usec) / 1000000.0
    print("LOAD_PHASE name=%s seconds=%.2f" % [phase_name, seconds])
    _record_diagnostic_event("LOAD_PHASE", {"name": phase_name, "seconds": seconds})


func _record_diagnostic_event(event_name: String, fields: Dictionary = {}) -> void:
    if is_instance_valid(diagnostics_logger):
        diagnostics_logger.call("record_event", event_name, fields)


func copy_diagnostics_to_clipboard() -> String:
    if not is_instance_valid(diagnostics_logger):
        return ""
    var log_text: String = String(diagnostics_logger.call("get_log_text"))
    if log_text.is_empty():
        return ""
    DisplayServer.clipboard_set(log_text)
    var log_path: String = String(diagnostics_logger.call("get_log_path"))
    if DisplayServer.clipboard_get() == log_text:
        return "copied:" + log_path
    return "saved:" + log_path


func get_diagnostics_snapshot() -> Dictionary:
    var flashlight_info: Dictionary = {}
    var ground_layers := 0
    var road_layers := 0
    var ground_diffuse := -1
    var road_diffuse := -1
    var ground := get_node_or_null("Ground") as MeshInstance3D
    var road := get_node_or_null("NorthSouthRoadSegment") as MeshInstance3D
    if is_instance_valid(ground):
        ground_layers = ground.layers
        var ground_material := ground.material_override as StandardMaterial3D
        if ground_material != null:
            ground_diffuse = ground_material.diffuse_mode
    if is_instance_valid(road):
        road_layers = road.layers
        var road_material := road.material_override as StandardMaterial3D
        if road_material != null:
            road_diffuse = road_material.diffuse_mode

    if player != null and is_instance_valid(player.flashlight):
        var beam: SpotLight3D = player.flashlight
        flashlight_info = {
            "enabled": beam.visible, "energy": beam.light_energy,
            "range": beam.spot_range, "angle_deg": beam.spot_angle,
            "light_mask": beam.light_cull_mask,
            "position": str(beam.global_position),
            "direction": str(-beam.global_transform.basis.z.normalized())
        }
        if is_instance_valid(player.flashlight_ground_fill):
            var fill: SpotLight3D = player.flashlight_ground_fill
            flashlight_info["fill_enabled"] = fill.visible
            flashlight_info["fill_energy"] = fill.light_energy
            flashlight_info["fill_angle_deg"] = fill.spot_angle
            flashlight_info["fill_mask"] = fill.light_cull_mask

    var active_lamps := 0
    for lamp in lamps:
        if is_instance_valid(lamp) and lamp.light_energy > 0.01:
            active_lamps += 1
    var active_accents := 0
    for light in accent_lights:
        if is_instance_valid(light) and light.light_energy > 0.01:
            active_accents += 1
    return {
        "world_time": world_time, "daylight": daylight_level,
        "player_position": str(player.global_position) if player != null else "n/a",
        "camera_position": str(camera.global_position) if is_instance_valid(camera) else "n/a",
        "camera_projection": camera.projection if is_instance_valid(camera) else -1,
        "camera_far": camera.far if is_instance_valid(camera) else -1.0,
        "flashlight": flashlight_info, "ground_layers": ground_layers,
        "road_layers": road_layers, "ground_diffuse_mode": ground_diffuse,
        "road_diffuse_mode": road_diffuse, "active_street_lamps": active_lamps,
        "active_accent_lights": active_accents, "total_lamps": lamps.size(),
        "lamp_bulbs": lamp_bulb_count, "lamp_local_light_budget": LAMP_LOCAL_LIGHT_BUDGET,
        "lamp_ground_pools": streetlamp_pool_count,
        "total_accent_lights": accent_lights.size(), "static_batches": _static_batch_count,
        "static_shadow_batches": _static_shadow_batch_count,
        "initial_static_batches": _static_initial_batch_count,
        "merge_complete": _static_merge_complete, "merge_total_groups": _static_merge_total_groups,
        "lod_meshes": _lod_generated_meshes, "lod_levels": _lod_generated_levels,
        "interactables": get_tree().get_nodes_in_group("world_interactable").size(),
        "sun_rotation": str(sun.rotation_degrees) if is_instance_valid(sun) else "n/a",
        "sun_shadows": sun.shadow_enabled if is_instance_valid(sun) else false,
        "sun_shadow_distance": sun.directional_shadow_max_distance if is_instance_valid(sun) else -1.0,
        "fog_enabled": world_environment.fog_enabled if is_instance_valid(world_environment) else false,
        "distant_city_buildings": distant_city_building_count,
        "distant_city_material_ready": is_instance_valid(distant_city_material),
        "ground_tiles": ground_tile_count,
        "boundary_blur_start": float(post_effect_material.get_shader_parameter("depth_blur_start")) if is_instance_valid(post_effect_material) else -1.0,
        "boundary_blur_end": float(post_effect_material.get_shader_parameter("depth_blur_end")) if is_instance_valid(post_effect_material) else -1.0,
        "glasses_blur": glasses_blur_current, "scene_children": get_child_count()
    }

func _process(delta: float) -> void:
    if not _world_initialized:
        return
    world_time = fmod(world_time + delta * 0.08, 24.0)
    # Directional shadows must follow the sun every rendered frame. The slower
    # lighting tick below remains responsible for sky, local lights and signals.
    _update_sun_shadow_transform()
    _lighting_update_accumulator += delta
    if _lighting_update_accumulator >= LIGHTING_UPDATE_INTERVAL:
        var lighting_delta: float = minf(_lighting_update_accumulator, 0.5)
        _lighting_update_accumulator = 0.0
        _update_sun(lighting_delta)
    _update_camera_rotation(delta)
    camera_yaw = camera_yaw_steps * PI / 4.0
    player.set_camera_yaw_steps(camera_yaw_steps)
    _update_camera(delta)
    _update_distant_skyline()
    _interaction_scan_timer += delta
    if _interaction_scan_timer >= INTERACTION_SCAN_INTERVAL:
        _interaction_scan_timer = 0.0
        _refresh_interaction_target()
    _update_post_process_parameters(delta)

func _update_camera_rotation(delta: float) -> void:
    if not camera_yaw_animating:
        return
    if camera_yaw_delay_remaining > 0.0:
        camera_yaw_delay_remaining = maxf(0.0, camera_yaw_delay_remaining - delta)
        return

    camera_yaw_elapsed = minf(camera_yaw_duration, camera_yaw_elapsed + delta)
    var t: float = clampf(camera_yaw_elapsed / maxf(camera_yaw_duration, 0.001), 0.0, 1.0)
    var eased: float = t * t * (3.0 - 2.0 * t)
    camera_yaw_steps = lerpf(camera_yaw_from_steps, camera_yaw_target_steps, eased)
    if camera_yaw_elapsed >= camera_yaw_duration:
        camera_yaw_steps = camera_yaw_target_steps
        camera_yaw_animating = false

func _create_post_processing() -> void:
    var shader := Shader.new()
    shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform float glasses_blur = 0.0;
uniform float glasses_blur_scale = 0.42;
uniform float depth_blur_start = 12.0;
uniform float depth_blur_end = 54.0;
uniform float boundary_haze_strength = 0.18;
uniform float night_amount = 0.0;
uniform float viewport_aspect = 1.77778;

void vertex() {
    POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
    float raw_depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
    vec2 ndc_xy = SCREEN_UV * 2.0 - 1.0;
    vec4 view_position = INV_PROJECTION_MATRIX * vec4(ndc_xy, raw_depth, 1.0);
    vec3 view_position_xyz = view_position.xyz / max(abs(view_position.w), 0.000001);
    float view_distance = length(view_position_xyz);
    float depth_valid = step(0.000001, raw_depth);

    // Radial view-space distance keeps the blur consistent across the whole frame.
    // Defocus begins inside the playable area, not only at the far clipping edge.
    float progressive_depth_blur = smoothstep(
        depth_blur_start,
        depth_blur_end,
        view_distance
    );
    progressive_depth_blur = pow(progressive_depth_blur, 1.05);
    float glasses_field = smoothstep(8.0, 22.0, view_distance);
    float glasses_amount = clamp(glasses_blur, 0.0, 1.0) * glasses_blur_scale;
    float distance_blur_mix = progressive_depth_blur * 0.97;
    float blur_mix = clamp(
        max(distance_blur_mix, glasses_field * glasses_amount * 0.86),
        0.0,
        0.98
    );
    blur_mix *= depth_valid;

    vec2 centered = (SCREEN_UV - vec2(0.5)) * 2.0;
    centered.x *= viewport_aspect / 1.77778;
    float radius = length(vec2(centered.x * 1.12, centered.y));
    float night_vignette = smoothstep(0.48, 1.22, radius) * night_amount * 0.88;

    float blur_radius = progressive_depth_blur * 58.0
        + glasses_field * glasses_amount * 20.0;
    vec2 px = blur_radius / vec2(textureSize(screen_texture, 0));
    vec3 center = texture(screen_texture, SCREEN_UV).rgb;
    vec3 softened = center * 0.20;
    softened += texture(screen_texture, SCREEN_UV + vec2(px.x, 0.0)).rgb * 0.12;
    softened += texture(screen_texture, SCREEN_UV - vec2(px.x, 0.0)).rgb * 0.12;
    softened += texture(screen_texture, SCREEN_UV + vec2(0.0, px.y)).rgb * 0.12;
    softened += texture(screen_texture, SCREEN_UV - vec2(0.0, px.y)).rgb * 0.12;
    softened += texture(screen_texture, SCREEN_UV + vec2(px.x, px.y)).rgb * 0.08;
    softened += texture(screen_texture, SCREEN_UV + vec2(px.x, -px.y)).rgb * 0.08;
    softened += texture(screen_texture, SCREEN_UV + vec2(-px.x, px.y)).rgb * 0.08;
    softened += texture(screen_texture, SCREEN_UV - vec2(px.x, px.y)).rgb * 0.08;
    vec3 scene_color = mix(center, softened, blur_mix);

    // Restrained atmospheric perspective only in the final distance band.
    // Environment fog remains disabled for the rest of the city.
    float haze_field = smoothstep(40.0, 72.0, view_distance) * depth_valid;
    vec3 haze_color = mix(vec3(0.54, 0.62, 0.58), vec3(0.025, 0.040, 0.070), night_amount);
    scene_color = mix(scene_color, haze_color, haze_field * boundary_haze_strength);
    scene_color = mix(scene_color, vec3(0.006, 0.010, 0.020), night_vignette);
    ALBEDO = scene_color;
    ALPHA = 1.0;
}
"""
    post_effect_material = ShaderMaterial.new()
    post_effect_material.shader = shader
    post_effect_material.render_priority = 127
    # Initialize uniforms explicitly: ShaderMaterial.get_shader_parameter()
    # returns null for shader defaults until a value is assigned.
    post_effect_material.set_shader_parameter("night_amount", 0.0)
    post_effect_material.set_shader_parameter("viewport_aspect", 1.77778)
    post_effect_material.set_shader_parameter("depth_blur_start", 12.0)
    post_effect_material.set_shader_parameter("depth_blur_end", 54.0)
    post_effect_material.set_shader_parameter("glasses_blur", 0.0)
    post_effect_material.set_shader_parameter("glasses_blur_scale", 0.42)
    post_effect_material.set_shader_parameter("boundary_haze_strength", 0.18)

    # CanvasItem shaders cannot sample scene depth in Godot 4. Use a fullscreen
    # spatial quad, which can read both screen and depth textures on Mobile.
    var quad_mesh := QuadMesh.new()
    quad_mesh.size = Vector2(2.0, 2.0)
    post_effect_layer = MeshInstance3D.new()
    post_effect_layer.name = "StreamingBoundaryBlur"
    post_effect_layer.mesh = quad_mesh
    post_effect_layer.material_override = post_effect_material
    post_effect_layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    post_effect_layer.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    post_effect_layer.extra_cull_margin = 1000.0
    camera.add_child(post_effect_layer)

    camera_attributes = CameraAttributesPractical.new()
    camera_attributes.dof_blur_near_enabled = false
    camera_attributes.dof_blur_far_enabled = false
    camera_attributes.dof_blur_amount = 0.0
    camera.attributes = camera_attributes

func _update_post_process_parameters(delta: float = 0.016) -> void:
    if camera == null or player == null:
        return
    var viewport_size: Vector2 = get_viewport().get_visible_rect().size
    var aspect: float = viewport_size.x / maxf(1.0, viewport_size.y)
    var target_blur: float = 0.0 if glasses_enabled else 1.0
    var blend: float = 1.0 - exp(-delta * 18.0)
    glasses_blur_current = lerpf(glasses_blur_current, target_blur, blend)

    if post_effect_material != null:
        post_effect_material.set_shader_parameter("night_amount", 1.0 - daylight_level)
        post_effect_material.set_shader_parameter("viewport_aspect", aspect)
        post_effect_material.set_shader_parameter("glasses_blur", glasses_blur_current)
        post_effect_material.set_shader_parameter("depth_blur_start", 12.0)
        post_effect_material.set_shader_parameter("depth_blur_end", 54.0)



func set_glasses_enabled(enabled: bool) -> void:
    glasses_enabled = enabled

func toggle_glasses() -> void:
    set_glasses_enabled(not glasses_enabled)

func _start_camera_turn(amount: float, while_moving: bool) -> void:
    camera_yaw_from_steps = camera_yaw_steps
    camera_yaw_target_steps += amount
    camera_yaw_elapsed = 0.0
    var requested_steps: float = absf(camera_yaw_target_steps - camera_yaw_steps)
    camera_yaw_duration = ROTATION_BASE_TIME + ROTATION_EXTRA_STEP_TIME * maxf(0.0, requested_steps - 1.0)
    camera_yaw_delay_remaining = 0.0 if while_moving else 0.10
    camera_yaw_animating = true

func rotate_view(direction: int) -> void:
    if player.face_turn_blocks_movement:
        return
    var step: int = 1 if direction >= 0 else -1
    # In reverse-facing mode, the same button rotates the character and camera
    # in the opposite world-space direction, matching the original controls.
    var heading_direction: int = -step if player.facing_backward else step
    last_turn_direction = step
    _start_camera_turn(float(heading_direction), player.moving)
    player.rotate_heading(float(heading_direction), step)

func turn_around() -> void:
    if player.face_turn_blocks_movement:
        return
    var heading_direction: int = -last_turn_direction if player.facing_backward else last_turn_direction
    var amount: float = float(heading_direction * 4)
    _start_camera_turn(amount, player.moving)
    player.turn_around(amount)

func toggle_facing_direction() -> void:
    player.toggle_facing_direction()

func set_flashlight_state(enabled: bool) -> void:
    flashlight_on = enabled
    player.set_flashlight(enabled)
    _record_diagnostic_event("FLASHLIGHT_TOGGLED", {
        "enabled": flashlight_on,
        "snapshot": get_diagnostics_snapshot()
    })

func toggle_flashlight() -> void:
    flashlight_on = not flashlight_on
    player.set_flashlight(flashlight_on)
    _record_diagnostic_event("FLASHLIGHT_TOGGLED", {
        "enabled": flashlight_on,
        "snapshot": get_diagnostics_snapshot()
    })


func advance_world_time(game_seconds: float = 1800.0) -> void:
    if not is_finite(game_seconds) or game_seconds <= 0.0:
        return
    var previous_time := world_time
    world_time = fposmod(world_time + game_seconds / 3600.0, 24.0)
    _update_sun_shadow_transform()
    sky_update_accumulator = 1.0
    _update_sun(1.0)
    _record_diagnostic_event("WORLD_TIME_ADVANCED", {
        "game_seconds": game_seconds,
        "previous_time_hours": previous_time,
        "world_time_hours": world_time
    })


func set_camera_pitch_degrees(value: float) -> void:
    camera_pitch_degrees = clampf(value, CAMERA_PITCH_MIN, CAMERA_PITCH_MAX)

func get_camera_pitch_degrees() -> float:
    return camera_pitch_degrees

func set_camera_height(value: float) -> void:
    camera_height_offset = clampf(value, -1.5, 4.0)
    if camera != null:
        _update_camera(0.016)

func get_camera_height() -> float:
    return camera_height_offset

func set_camera_perspective(value: float) -> void:
    camera_perspective_strength = clampf(value, 0.0, 100.0)
    if camera != null:
        _update_camera(0.016)

func get_camera_perspective() -> float:
    return camera_perspective_strength


func _add_world_interactable(parent: Node3D, local_position: Vector3,
        action_id: String, title: String, message: String, target: Node = null) -> void:
    var marker := Node3D.new()
    marker.name = "Interactable_" + action_id
    marker.position = local_position
    parent.add_child(marker)
    marker.add_to_group("world_interactable")
    marker.set_meta("action_id", action_id)
    marker.set_meta("title", title)
    marker.set_meta("message", message)
    if target != null:
        marker.set_meta("target", target)
    var ring_material := _mat(Color("#9ce9a4"), 0.35, 0.0) as StandardMaterial3D
    ring_material.emission_enabled = true
    ring_material.emission = Color("#7dff9a")
    ring_material.emission_energy_multiplier = 1.35
    var ring_mesh := TorusMesh.new()
    ring_mesh.inner_radius = 0.48
    ring_mesh.outer_radius = 0.58
    ring_mesh.rings = 8
    ring_mesh.ring_segments = 16
    var indicator := _mesh(parent, ring_mesh, local_position + Vector3(0.0, 0.09, 0.0), ring_material, "InteractionHighlight")
    indicator.visible = false
    indicator.set_meta("preserve_runtime", true)
    marker.set_meta("indicator", indicator)


func _find_nearby_interactable() -> Node3D:
    if player == null:
        return null
    var facing_step: float = player.heading_steps + (4.0 if player.facing_backward else 0.0)
    var facing_angle: float = (facing_step - 1.0) * PI / 4.0
    var forward := Vector3(sin(facing_angle), 0.0, -cos(facing_angle))
    var nearest: Node3D
    var nearest_distance := 3.6
    for candidate in get_tree().get_nodes_in_group("world_interactable"):
        if not (candidate is Node3D):
            continue
        var marker := candidate as Node3D
        var offset: Vector3 = marker.global_position - player.global_position
        offset.y = 0.0
        var distance := offset.length()
        if distance < 0.15 or distance > nearest_distance:
            continue
        if forward.dot(offset / distance) < 0.15:
            continue
        nearest = marker
        nearest_distance = distance
    return nearest


func _refresh_interaction_target() -> void:
    var found := _find_nearby_interactable()
    if found == _current_interactable:
        return
    if is_instance_valid(_current_interactable):
        var old_indicator := _current_interactable.get_meta("indicator", null) as MeshInstance3D
        if is_instance_valid(old_indicator):
            old_indicator.visible = false
    _current_interactable = found
    if is_instance_valid(_current_interactable):
        var new_indicator := _current_interactable.get_meta("indicator", null) as MeshInstance3D
        if is_instance_valid(new_indicator):
            new_indicator.visible = true
    if is_instance_valid(loading_hud):
        loading_hud.call("set_interaction_available", is_instance_valid(_current_interactable))


func interact_nearby() -> void:
    if player == null:
        return
    var nearest := _find_nearby_interactable()
    if nearest == null:
        return
    var action_id := str(nearest.get_meta("action_id", ""))
    var message := str(nearest.get_meta("message", ""))
    match action_id:
        "fountain":
            var target := nearest.get_meta("target", null) as Node3D
            if is_instance_valid(target):
                target.visible = not target.visible
                message = "Вы отключили струю фонтана." if not target.visible else "Вы снова включили фонтан."
        "market_stall":
            var visits := int(nearest.get_meta("visits", 0)) + 1
            nearest.set_meta("visits", visits)
            message = "Продавец предлагает сезонные фрукты. Запах цитрусов тянется до перекрёстка." if visits % 2 == 1 else "Вы оставили монету в жестяной кассе. Продавец кивает."
        "bench":
            message = "Вы присели и перевели дыхание. Шум улицы становится тише."
        "noticeboard":
            message = "На доске: рынок до 18:00; вечером во дворе церкви будет музыка."
        "church":
            message = "Дверь закрыта, но изнутри доносится тихое пение."
        "trash_bin":
            var hinge := nearest.get_meta("target", null) as Node3D
            var opened: bool = not bool(nearest.get_meta("open_state", false))
            nearest.set_meta("open_state", opened)
            if is_instance_valid(hinge):
                hinge.rotation.x = -0.92 if opened else 0.0
            message = "Вы приоткрыли крышку контейнера." if opened else "Вы закрыли контейнер."
        "mailbox":
            var visits := int(nearest.get_meta("visits", 0)) + 1
            nearest.set_meta("visits", visits)
            message = "В ящике письмо и рекламная листовка." if visits % 2 == 1 else "Сегодня больше писем нет."
        "street_lamp":
            message = "Фонарь работает. На металле видны следы старой краски."
        "planter":
            var watered: bool = not bool(nearest.get_meta("watered", false))
            nearest.set_meta("watered", watered)
            message = "Вы полили растение." if watered else "Земля у растения всё ещё влажная."
        "window":
            var visits := int(nearest.get_meta("visits", 0)) + 1
            nearest.set_meta("visits", visits)
            message = "За окном кто-то отодвинул занавеску." if visits % 2 == 1 else "В окне снова тихо."
        "hydrant":
            message = "Пожарный гидрант закрыт и исправен."
        "newspaper_box":
            var papers := int(nearest.get_meta("visits", 0)) + 1
            nearest.set_meta("visits", papers)
            message = "Вы взяли свежую газету." if papers % 2 == 1 else "В ящике остались только старые выпуски."
        "bike_rack":
            message = "Велопарковка свободна. Рядом можно оставить велосипед."
    if is_instance_valid(loading_hud):
        loading_hud.call("show_interaction_message", message)


func _make_environment() -> void:
    world_environment = Environment.new()
    var env: Environment = world_environment
    env.background_mode = Environment.BG_SKY
    var sky := Sky.new()
    var sky_shader := Shader.new()
    sky_shader.code = """
shader_type sky;
uniform vec4 sky_top_color : source_color = vec4(0.20, 0.36, 0.48, 1.0);
uniform vec4 sky_horizon_color : source_color = vec4(0.78, 0.61, 0.48, 1.0);
uniform float sky_energy_multiplier = 1.0;
uniform float skyline_night = 0.0;
void sky() {
    float elevation = clamp(EYEDIR.y * 0.5 + 0.5, 0.0, 1.0);
    float horizon_blend = smoothstep(0.02, 0.82, elevation);
    vec3 day_color = mix(sky_horizon_color.rgb, sky_top_color.rgb, horizon_blend);
    float warm_horizon = exp(-pow((elevation - 0.48) * 7.0, 2.0));
    day_color += vec3(0.075, 0.035, 0.012) * warm_horizon;
    float cloud_band = sin(SKY_COORDS.x * 58.0 + sin(SKY_COORDS.y * 16.0) * 2.3);
    float cloud_mask = smoothstep(0.35, 0.92, cloud_band) * smoothstep(0.28, 0.78, elevation);
    day_color = mix(day_color, day_color * vec3(1.08, 1.06, 1.02), cloud_mask * 0.12);
    vec3 night_color = mix(vec3(0.010, 0.018, 0.040), vec3(0.055, 0.075, 0.095), horizon_blend);
    COLOR = mix(day_color, night_color, clamp(skyline_night, 0.0, 1.0)) * sky_energy_multiplier;
}
"""
    sky_material = ShaderMaterial.new()
    sky_material.shader = sky_shader
    sky_material.set_shader_parameter("sky_top_color", Color("#466d8b"))
    sky_material.set_shader_parameter("sky_horizon_color", Color("#c9a18a"))
    sky_material.set_shader_parameter("sky_energy_multiplier", 1.0)
    sky_material.set_shader_parameter("skyline_night", 0.0)
    distant_city_material = null
    distant_city_building_count = 0
    sky.sky_material = sky_material
    # The world clock changes slowly. Incremental low-resolution radiance
    # updates avoid rebuilding the sky's lighting cubemap every rendered frame.
    sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
    sky.radiance_size = Sky.RADIANCE_SIZE_64
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color("#b2c1ad")
    env.ambient_light_sky_contribution = 0.0
    env.ambient_light_energy = 0.68
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.tonemap_exposure = 1.0
    env.adjustment_enabled = true
    env.adjustment_saturation = 1.08
    env.adjustment_contrast = 1.04
    env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
    # No distance fog: distant detail is handled by mesh LOD and optical blur.
    env.fog_enabled = false
    var we := WorldEnvironment.new()
    we.environment = env
    add_child(we)

    sun = DirectionalLight3D.new()
    sun.name = "Sun"
    # The sun lights geometry but does not invalidate the slowly changing sky.
    sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
    sun.shadow_enabled = true
    # Player sprite uses render layer 2 and receives the sun as well as ambient fill.
    sun.light_cull_mask = 3
    # Restore the pre-fog directional shadow setup from the original scene.
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
    # Keep the shadow camera focused around the playable view. The previous
    # 48-unit range spread the mobile shadow map too thinly across the town.
    sun.directional_shadow_max_distance = 28.0
    sun.directional_shadow_fade_start = 0.72
    sun.shadow_blur = 0.45
    sun.light_angular_distance = 0.45
    sun.shadow_bias = 0.035
    sun.shadow_normal_bias = 0.42
    sun.shadow_opacity = 0.90
    sun.light_energy = 1.3
    sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
    add_child(sun)

func _street_segments(crossing_half_width: float) -> Array[Vector2]:
    var segments: Array[Vector2] = []
    var cursor: float = -CITY_LIMIT
    for lane in CITY_LANES:
        var segment_end: float = lane - crossing_half_width
        if segment_end > cursor:
            segments.append(Vector2(cursor, segment_end))
        cursor = lane + crossing_half_width
    if cursor < CITY_LIMIT:
        segments.append(Vector2(cursor, CITY_LIMIT))
    return segments

func _make_terrain() -> void:
    # Match the brighter park lawn so the city grass shows a readable
    # diffuse response to the player's flashlight.
    var grass := _surface_mat(Color("#66804a"), 1.0, "grass")
    grass.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
    grass.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
    grass.normal_scale = 0.04
    # Keep collision continuous, but split the render surface into spatial
    # chunks. The single 296 m mesh had an enormous AABB and unreliable local
    # spotlight coverage on mobile.
    var ground_edges: Array[float] = [
        -CITY_LIMIT, -108.0, -54.0, 0.0, 54.0, 108.0, CITY_LIMIT
    ]
    ground_tile_count = 0
    for x_index in range(ground_edges.size() - 1):
        for z_index in range(ground_edges.size() - 1):
            var x0: float = ground_edges[x_index]
            var x1: float = ground_edges[x_index + 1]
            var z0: float = ground_edges[z_index]
            var z1: float = ground_edges[z_index + 1]
            var tile_name := "Ground" if x_index == 3 and z_index == 3 else "GroundTile_%d_%d" % [x_index, z_index]
            var ground_tile := _box(
                self,
                Vector3((x0 + x1) * 0.5, -0.22, (z0 + z1) * 0.5),
                Vector3(x1 - x0, 0.4, z1 - z0),
                grass,
                tile_name
            )
            ground_tile.layers = 1
            ground_tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            ground_tile.set_meta("ground_tile", true)
            # Keep only the tile beneath the initial player location for stable
            # diagnostics; the other tiles are merged into their local chunks.
            if tile_name == "Ground":
                ground_tile.set_meta("preserve_runtime", true)
            ground_tile_count += 1

    var ground_body := StaticBody3D.new()
    ground_body.position.y = -0.22
    var ground_shape := CollisionShape3D.new()
    var ground_box := BoxShape3D.new()
    ground_box.size = Vector3(CITY_LIMIT * 2.0, 0.4, CITY_LIMIT * 2.0)
    ground_shape.shape = ground_box
    ground_body.add_child(ground_shape)
    add_child(ground_body)
    _make_invisible_boundary_walls()

    var road := _surface_mat(Color("#807d73"), 0.88, "asphalt")
    # Asphalt uses a continuous diffuse response instead of the global toon
    # threshold. This lets the player's flashlight visibly light the road.
    road.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
    road.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
    road.roughness = 0.88
    road.normal_scale = 0.08
    var sidewalk := _surface_mat(Color("#aaa697"), 0.92, "paving")
    var curb := _surface_mat(Color("#b1aa9b"), 0.94, "paving")

    var lanes: Array = CITY_LANES
    var road_segments: Array[Vector2] = _street_segments(3.4)
    var sidewalk_segments: Array[Vector2] = _street_segments(5.125)
    var curb_segments: Array[Vector2] = _street_segments(3.57)

    for lane in lanes:
        for segment in road_segments:
            if _is_park_internal_street_segment(lane, segment):
                continue
            var z_center: float = (segment.x + segment.y) * 0.5
            var segment_length: float = segment.y - segment.x
            _box(self, Vector3(lane, 0.005, z_center),
                Vector3(6.8, 0.05, segment_length), road, "NorthSouthRoadSegment")

        for side in [-1.0, 1.0]:
            for segment in sidewalk_segments:
                if _is_park_internal_street_segment(lane, segment):
                    continue
                var z_center: float = (segment.x + segment.y) * 0.5
                var segment_length: float = segment.y - segment.x
                _box(self, Vector3(lane + side * 4.35, 0.025, z_center),
                    Vector3(1.55, 0.12, segment_length), sidewalk, "NorthSouthSidewalkSegment")
            for segment in curb_segments:
                if _is_park_internal_street_segment(lane, segment):
                    continue
                var z_center: float = (segment.x + segment.y) * 0.5
                var segment_length: float = segment.y - segment.x
                _box(self, Vector3(lane + side * 3.48, 0.065, z_center),
                    Vector3(0.18, 0.16, segment_length), curb, "NorthSouthCurbSegment")

        for segment in road_segments:
            if _is_park_internal_street_segment(lane, segment):
                continue
            var x_center: float = (segment.x + segment.y) * 0.5
            var segment_length: float = segment.y - segment.x
            _box(self, Vector3(x_center, 0.005, lane),
                Vector3(segment_length, 0.05, 6.8), road, "EastWestRoadSegment")

        for side in [-1.0, 1.0]:
            for segment in sidewalk_segments:
                if _is_park_internal_street_segment(lane, segment):
                    continue
                var x_center: float = (segment.x + segment.y) * 0.5
                var segment_length: float = segment.y - segment.x
                _box(self, Vector3(x_center, 0.025, lane + side * 4.35),
                    Vector3(segment_length, 0.12, 1.55), sidewalk, "EastWestSidewalkSegment")
            for segment in curb_segments:
                if _is_park_internal_street_segment(lane, segment):
                    continue
                var x_center: float = (segment.x + segment.y) * 0.5
                var segment_length: float = segment.y - segment.x
                _box(self, Vector3(x_center, 0.065, lane + side * 3.48),
                    Vector3(segment_length, 0.16, 0.18), curb, "EastWestCurbSegment")
        await get_tree().process_frame
        _set_loading_progress("Прокладка улиц и тротуаров...", 0.10 + 0.04 * float(lanes.find(lane) + 1) / float(lanes.size()))

    # One shared road square per 3x3 crossing and four corner pavement tiles.
    for lane_x in lanes:
        for lane_z in lanes:
            if is_equal_approx(lane_x, 54.0) and is_equal_approx(lane_z, 54.0):
                continue
            _box(self, Vector3(lane_x, 0.005, lane_z),
                Vector3(6.8, 0.05, 6.8), road, "IntersectionRoad")
            for side_x in [-1.0, 1.0]:
                for side_z in [-1.0, 1.0]:
                    if is_equal_approx(lane_x, 54.0) and is_equal_approx(lane_z, 54.0):
                        continue
                    _box(self, Vector3(lane_x + side_x * 4.35, 0.025,
                        lane_z + side_z * 4.35),
                        Vector3(1.55, 0.12, 1.55), sidewalk, "IntersectionCornerSidewalk")
                    # A small curb cap connects the two straight kerb runs.
                    _box(self, Vector3(lane_x + side_x * 3.48, 0.065,
                        lane_z + side_z * 3.48),
                        Vector3(0.18, 0.16, 0.18), curb, "IntersectionCornerCurb")
        await get_tree().process_frame

    # Dashed center markings are drawn only on the road segments, leaving the
    # square junctions clear of duplicate paint geometry.
    var marking := _mat(Color("#d8d0b5"), 0.8)
    for lane in lanes:
        for segment in road_segments:
            if _is_park_internal_street_segment(lane, segment):
                continue
            for offset in range(-60, 61, 12):
                if float(offset) < segment.x or float(offset) > segment.y:
                    continue
                _box(self, Vector3(lane, 0.039, float(offset)),
                    Vector3(0.16, 0.015, 4.5), marking, "NorthSouthRoadMark")
                _box(self, Vector3(float(offset), 0.039, lane),
                    Vector3(4.5, 0.015, 0.16), marking, "EastWestRoadMark")
        await get_tree().process_frame

    var crosswalk_material := _mat(Color("#e6e2d5"), 0.86)
    # Six wide bars form each zebra crossing on all four approaches.
    for lane_x in lanes:
        for lane_z in lanes:
            if is_equal_approx(lane_x, 54.0) and is_equal_approx(lane_z, 54.0):
                continue
            for side in [-1.0, 1.0]:
                var cross_center_z: float = lane_z + side * 4.70
                var cross_center_x: float = lane_x + side * 4.70
                for stripe in range(6):
                    var stripe_offset: float = (float(stripe) - 2.5) * 0.62
                    _box(self, Vector3(lane_x, 0.052, cross_center_z + stripe_offset),
                        Vector3(5.75, 0.014, 0.36), crosswalk_material, "CrosswalkZebraNorthSouth")
                    _box(self, Vector3(cross_center_x + stripe_offset, 0.052, lane_z),
                        Vector3(0.36, 0.014, 5.75), crosswalk_material, "CrosswalkZebraEastWest")
        await get_tree().process_frame


func _is_park_internal_street_segment(lane: float, segment: Vector2) -> bool:
    return is_equal_approx(lane, 54.0) and segment.x >= 18.0 and segment.y <= 90.0


func _make_invisible_boundary_walls() -> void:
    # Collision-only perimeter: the player cannot walk or fall beyond the map.
    # Walls start slightly inside the ground edge and extend well above the player.
    var wall_center := CITY_LIMIT - 0.42
    var wall_height := 10.0
    var wall_thickness := 0.84
    var wall_specs: Array[Dictionary] = [
        {"name": "WorldBoundary_North", "position": Vector3(0.0, 4.8, -wall_center),
            "size": Vector3(CITY_LIMIT * 2.0 + 2.0, wall_height, wall_thickness)},
        {"name": "WorldBoundary_South", "position": Vector3(0.0, 4.8, wall_center),
            "size": Vector3(CITY_LIMIT * 2.0 + 2.0, wall_height, wall_thickness)},
        {"name": "WorldBoundary_West", "position": Vector3(-wall_center, 4.8, 0.0),
            "size": Vector3(wall_thickness, wall_height, CITY_LIMIT * 2.0 + 2.0)},
        {"name": "WorldBoundary_East", "position": Vector3(wall_center, 4.8, 0.0),
            "size": Vector3(wall_thickness, wall_height, CITY_LIMIT * 2.0 + 2.0)}
    ]
    for spec in wall_specs:
        var wall := StaticBody3D.new()
        wall.name = String(spec["name"])
        wall.position = spec["position"]
        wall.collision_layer = 1
        wall.collision_mask = 1
        wall.add_to_group("world_boundary_wall")
        var shape := CollisionShape3D.new()
        shape.name = "BoundaryCollision"
        var box := BoxShape3D.new()
        box.size = spec["size"]
        shape.shape = box
        wall.add_child(shape)
        add_child(wall)


func _make_village() -> void:
    var index := 0
    var block_count: int = LOT_CENTERS.size() * LOT_CENTERS.size()
    for block_index in range(block_count):
        var x_index: int = floori(float(block_index) / float(LOT_CENTERS.size()))
        var z_index: int = block_index % LOT_CENTERS.size()
        var center := Vector2(LOT_CENTERS[x_index], LOT_CENTERS[z_index])
        var park_cell := x_index >= 4 and x_index <= 5 and z_index >= 4 and z_index <= 5
        if x_index == 3 and z_index == 3:
            _build_church(center)
        elif x_index == 1 and z_index == 4:
            _build_market(center)
        elif x_index == 2 and z_index == 2:
            _build_hospital(center)
        elif x_index == 5 and z_index == 2:
            _build_public_parking(center)
        elif not park_cell:
            _add_city_house(center + Vector2(-7.2, -7.2), index)
            index += 1
            _add_city_house(center + Vector2(7.2, 7.2), index)
            index += 1
            _add_city_house(center + Vector2(-7.2, 7.2), index)
            index += 1
            if (x_index + z_index) % 2 == 0:
                _add_city_house(center + Vector2(7.2, -7.2), index)
                index += 1
        _set_loading_progress("Застройка города и общественных зон...", 0.16 + 0.34 * float(block_index + 1) / float(block_count))
        await get_tree().process_frame
    _build_park(Vector2(54.0, 54.0))


func _add_city_house(position_2d: Vector2, index: int) -> void:
    var widths := [5.4, 6.4, 5.8, 7.1, 6.0, 6.8, 5.6, 7.4, 6.2]
    var depths := [5.8, 6.8, 6.2, 7.2, 5.6, 6.5, 7.0, 6.0, 7.4]
    var heights := [3.0, 3.65, 4.15, 3.25, 4.6, 3.1, 3.85, 5.0, 3.45]
    var house := Node3D.new()
    house.name = "House_%02d" % index
    house.add_to_group("city_house")
    house.set_meta("footprint", Vector2(widths[index % widths.size()], depths[index % depths.size()]))
    house.position = Vector3(position_2d.x, 0, position_2d.y)
    var rotations := [0.0, PI * 0.5, PI, -PI * 0.5, 0.12, -0.12, PI * 0.25, -PI * 0.25]
    house.rotation.y = rotations[index % rotations.size()]
    add_child(house)
    _build_house(house, widths[index % widths.size()], depths[index % depths.size()], heights[index % heights.size()], index)

func _build_church(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "OldChurch"
    root.position = Vector3(center.x, 0, center.y)
    add_child(root)
    var stone := _mat(Color("#c1b79f"), 0.9)
    var roof := _surface_mat(Color("#514d4a"), 0.84, "terracotta")
    var dark := _mat(Color("#49382c"), 0.85)
    var glass := _mat(Color("#668b91"), 0.25)
    _box(root, Vector3(0, 2.6, 0), Vector3(9.5, 5.2, 12.0), stone, "ChurchHall")
    var hall_collision := StaticBody3D.new()
    var hall_shape := CollisionShape3D.new()
    var hall_box := BoxShape3D.new()
    hall_box.size = Vector3(9.5, 5.2, 12.0)
    hall_shape.shape = hall_box
    hall_shape.position.y = 2.6
    hall_collision.add_child(hall_shape)
    root.add_child(hall_collision)
    var left := _box(root, Vector3(-2.25, 5.65, 0), Vector3(5.7, 0.2, 12.5), roof, "ChurchRoofLeft")
    left.rotation.z = -0.55
    var right := _box(root, Vector3(2.25, 5.65, 0), Vector3(5.7, 0.2, 12.5), roof, "ChurchRoofRight")
    right.rotation.z = 0.55
    _add_detailed_door(root, Vector3(0, 1.25, -6.18), 1.55, 2.42, dark, stone,
        _mat(Color("#b28e52"), 0.4, 0.6))
    for side in [-1.0, 1.0]:
        var window_pos := Vector3(side * 3.0, 3.2, -6.15)
        _box(root, window_pos, Vector3(1.0, 1.7, 0.13), glass, "ChurchStainedGlass")
        _box(root, window_pos + Vector3(0, 0.88, -0.10),
            Vector3(1.18, 0.12, 0.20), stone, "ChurchWindowLintel")
        _box(root, window_pos + Vector3(0, -0.88, -0.10),
            Vector3(1.18, 0.12, 0.20), stone, "ChurchWindowSill")
        _box(root, window_pos + Vector3(0, 0, -0.12),
            Vector3(0.08, 1.56, 0.08), dark, "ChurchWindowMullion")
    for side in [-1.0, 1.0]:
        _box(root, Vector3(side * 4.45, 2.7, -6.10),
            Vector3(0.34, 5.0, 0.40), stone, "ChurchFacadePilaster")
        _box(root, Vector3(side * 4.45, 5.25, -6.14),
            Vector3(0.62, 0.22, 0.52), dark, "ChurchPilasterCapital")
    _box(root, Vector3(0, 2.65, -6.30), Vector3(2.25, 0.20, 0.36),
        stone, "ChurchDoorCanopy")
    _box(root, Vector3(0, 7.2, -3.7), Vector3(3.1, 4.0, 3.1), stone, "BellTower")
    var tower_roof := CylinderMesh.new()
    tower_roof.bottom_radius = 2.15
    tower_roof.top_radius = 0.0
    tower_roof.height = 3.0
    _mesh(root, tower_roof, Vector3(0, 10.7, -3.7), roof, "BellTowerRoof")
    _box(root, Vector3(0, 12.9, -3.7), Vector3(0.22, 1.4, 0.22), dark, "ChurchCrossVertical")
    _box(root, Vector3(0, 13.15, -3.7), Vector3(0.85, 0.20, 0.22), dark, "ChurchCrossHorizontal")
    _add_world_interactable(root, Vector3(0.0, 1.0, -7.2), "church",
        "Дверь церкви", "Дверь закрыта, но внутри слышны голоса.")

func _build_park(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "LargeTownPark"
    root.position = Vector3(center.x, 0.0, center.y)
    root.add_to_group("city_park")
    root.set_meta("park_size", Vector2(60.0, 60.0))
    add_child(root)
    var grass := _surface_mat(Color("#66804a"), 1.0, "grass")
    grass.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
    grass.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
    var path := _surface_mat(Color("#b9ad95"), 0.95, "paving")
    var stone := _mat(Color("#827f75"), 0.9)
    var water := _mat(Color("#5c9b9e"), 0.2)
    var soil := _mat(Color("#463a2c"), 1.0)
    _box(root, Vector3(0.0, 0.045, 0.0), Vector3(60.0, 0.12, 60.0), grass, "ParkLawn")
    _box(root, Vector3(0.0, 0.13, 0.0), Vector3(2.8, 0.10, 58.0), path, "ParkMainNorthSouthWalk")
    _box(root, Vector3(0.0, 0.135, 0.0), Vector3(58.0, 0.10, 2.8), path, "ParkMainEastWestWalk")
    for side in [-1.0, 1.0]:
        _box(root, Vector3(0.0, 0.12, side * 27.0), Vector3(54.0, 0.09, 2.0), path, "ParkPerimeterWalk")
        _box(root, Vector3(side * 27.0, 0.12, 0.0), Vector3(2.0, 0.09, 54.0), path, "ParkPerimeterWalk")
        for offset in [-15.0, 15.0]:
            _box(root, Vector3(offset, 0.12, side * 15.0), Vector3(2.0, 0.08, 22.0), path, "ParkSecondaryWalk")
            _box(root, Vector3(side * 15.0, 0.12, offset), Vector3(22.0, 0.08, 2.0), path, "ParkSecondaryWalk")
    _box(root, Vector3(0.0, 0.20, 0.0), Vector3(11.5, 0.16, 11.5), path, "ParkCentralPlaza")
    _box(root, Vector3(0.0, 0.30, 0.0), Vector3(5.2, 0.42, 5.2), stone, "FountainBase")
    var basin := CylinderMesh.new()
    basin.top_radius = 2.2
    basin.bottom_radius = 2.35
    basin.height = 0.44
    basin.radial_segments = 16
    _mesh(root, basin, Vector3(0.0, 0.75, 0.0), stone, "FountainBasin")
    var pool := CylinderMesh.new()
    pool.top_radius = 1.94
    pool.bottom_radius = 1.94
    pool.height = 0.04
    pool.radial_segments = 16
    _mesh(root, pool, Vector3(0.0, 0.99, 0.0), water, "FountainWater")
    var pedestal := CylinderMesh.new()
    pedestal.top_radius = 0.24
    pedestal.bottom_radius = 0.42
    pedestal.height = 0.78
    _mesh(root, pedestal, Vector3(0.0, 1.38, 0.0), stone, "FountainPedestal")
    var jet := CylinderMesh.new()
    jet.top_radius = 0.045
    jet.bottom_radius = 0.08
    jet.height = 1.10
    var fountain_jet := _mesh(root, jet, Vector3(0.0, 2.12, 0.0), water, "FountainJet")
    fountain_jet.set_meta("preserve_runtime", true)
    _add_world_interactable(root, Vector3(2.8, 0.7, 0.0), "fountain", "Фонтан", "Фонтан работает.")

    var tree_index := 200
    for x in [-23.0, -16.0, -9.0, 9.0, 16.0, 23.0]:
        for z in [-23.0, -16.0, -9.0, 9.0, 16.0, 23.0]:
            if x < -11.0 and z < -11.0:
                continue
            if absf(x) == 9.0 and absf(z) == 9.0:
                continue
            _create_tree_model(root, Vector3(x, 0.0, z), tree_index)
            tree_index += 1
    var border_stone := _mat(Color("#888477"), 0.95)
    var flower_colors: Array[Color] = [Color("#c36e78"), Color("#e2b56c"), Color("#a6b77a"), Color("#8e9dbb")]
    for side in [-1.0, 1.0]:
        for offset in [-20.0, -10.0, 10.0, 20.0]:
            var bed := Vector3(side * 25.0, 0.0, offset)
            _box(root, bed + Vector3(0.0, 0.20, 0.0), Vector3(2.4, 0.38, 3.8), border_stone, "ParkFlowerBedBorder")
            _box(root, bed + Vector3(0.0, 0.42, 0.0), Vector3(2.15, 0.12, 3.5), soil, "ParkFlowerBedSoil")
            for k in range(7):
                var flower := SphereMesh.new()
                flower.radius = 0.14
                flower.height = 0.18
                _mesh(root, flower, bed + Vector3(0.0, 0.70, -1.35 + float(k) * 0.45),
                    _mat(flower_colors[k % flower_colors.size()]), "ParkFlower")
    var bench_wood := _mat(Color("#765238"), 0.86)
    var bench_dark_wood := _mat(Color("#503b2d"), 0.9)
    var bench_metal := _mat(Color("#394746"), 0.48, 0.55)
    for side in [-1.0, 1.0]:
        for offset in [-20.0, -8.0, 8.0, 20.0]:
            _make_bench(Vector3(offset, 0.0, side * 5.4), 0.0, bench_wood, bench_dark_wood, bench_metal)
            _make_bench(Vector3(side * 5.4, 0.0, offset), PI * 0.5, bench_wood, bench_dark_wood, bench_metal)
    var playground := Node3D.new()
    playground.name = "ParkPlayground"
    playground.position = Vector3(-17.0, 0.0, -17.0)
    playground.add_to_group("park_playground")
    root.add_child(playground)
    _box(playground, Vector3(0.0, 0.10, 0.0), Vector3(9.0, 0.16, 8.0), _mat(Color("#8d806c")), "PlaygroundRubberFloor")
    var play_metal := _mat(Color("#435b5a"), 0.5, 0.45)
    var play_color := _mat(Color("#d58e45"), 0.82)
    for side in [-1.0, 1.0]:
        _box(playground, Vector3(side * 2.9, 1.4, -1.8), Vector3(0.14, 2.8, 0.14), play_metal, "PlaygroundFramePost")
        _box(playground, Vector3(side * 2.9, 2.78, -1.8), Vector3(0.18, 0.18, 0.18), play_color, "PlaygroundPostCap")
    _box(playground, Vector3(0.0, 2.75, -1.8), Vector3(5.9, 0.18, 0.18), play_metal, "PlaygroundTopBar")
    var slide := _box(playground, Vector3(2.4, 1.05, 1.1), Vector3(1.0, 0.14, 3.0), play_color, "PlaygroundSlide")
    slide.rotation.x = -0.48
    _box(playground, Vector3(2.4, 1.65, -0.55), Vector3(1.3, 0.18, 0.18), play_metal, "PlaygroundPlatform")
    for swing_x in [-1.5, 0.0, 1.5]:
        _box(playground, Vector3(swing_x, 1.25, -1.55), Vector3(0.06, 2.6, 0.06), play_metal, "SwingChain")
        _box(playground, Vector3(swing_x, 0.60, -1.55), Vector3(0.62, 0.12, 0.28), play_color, "SwingSeat")
    _box(root, Vector3(0.0, 2.25, -28.1), Vector3(8.0, 0.34, 0.48), border_stone, "ParkEntranceSign")
    _add_world_interactable(root, Vector3(7.0, 0.4, 0.0), "park_bench",
        "Скамейка в парке", "На скамейке видны следы от недавно оставленной книги.")


func _build_hospital(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "CityHospital"
    root.position = Vector3(center.x, 0.0, center.y)
    root.add_to_group("city_hospital")
    add_child(root)
    var wall := _surface_mat(Color("#c9c5b5"), 0.92, "plaster")
    var white := _mat(Color("#e2dfd2"), 0.88)
    var concrete := _mat(Color("#797d78"), 0.92)
    var glass := _mat(Color("#77aab0"), 0.22, 0.12)
    var red := _mat(Color("#b83e3c"), 0.82)
    var green := _mat(Color("#4c8278"), 0.82)
    var metal := _mat(Color("#384747"), 0.48, 0.55)
    var hospital_glass := _get_window_glow_material(Color("#b3e6df"))
    _box(root, Vector3(0.0, 0.16, 0.0), Vector3(16.0, 0.30, 15.0), concrete, "HospitalFoundation")
    _box(root, Vector3(0.0, 3.75, 0.0), Vector3(13.8, 7.5, 11.8), wall, "HospitalMainBuilding")
    _box(root, Vector3(5.8, 2.55, 0.5), Vector3(3.8, 5.1, 8.2), white, "HospitalEastWing")
    _box(root, Vector3(0.0, 7.62, 0.0), Vector3(14.4, 0.24, 12.4), concrete, "HospitalRoof")
    var collision := StaticBody3D.new()
    var main_shape := CollisionShape3D.new()
    var main_box := BoxShape3D.new()
    main_box.size = Vector3(13.8, 7.5, 11.8)
    main_shape.shape = main_box
    main_shape.position.y = 3.75
    collision.add_child(main_shape)
    var wing_shape := CollisionShape3D.new()
    var wing_box := BoxShape3D.new()
    wing_box.size = Vector3(3.8, 5.1, 8.2)
    wing_shape.shape = wing_box
    wing_shape.position = Vector3(5.8, 2.55, 0.5)
    collision.add_child(wing_shape)
    root.add_child(collision)
    for floor_y in [2.8, 5.7]:
        for x in [-4.7, -1.8, 1.8, 4.7]:
            _add_detailed_window(root, Vector3(x, floor_y, -5.96), 1.18, 1.10,
                white, hospital_glass, green, -1.0, int(floor_y * 10.0 + x * 3.0))
    for side in [-1.0, 1.0]:
        for z in [-3.4, 0.0, 3.4]:
            _add_detailed_window(root, Vector3(side * 6.98, 4.8, z), 1.05, 1.0,
                white, hospital_glass, green, side, int(z * 10.0 + side * 4.0))
    _box(root, Vector3(0.0, 1.25, -6.02), Vector3(2.7, 2.5, 0.18), glass, "HospitalEntranceGlass")
    _box(root, Vector3(0.0, 2.62, -6.20), Vector3(4.2, 0.22, 1.65), white, "HospitalEntranceCanopy")
    for x in [-1.8, 1.8]:
        _box(root, Vector3(x, 1.28, -6.78), Vector3(0.18, 2.55, 0.18), metal, "HospitalCanopyPost")
    for step in range(3):
        _box(root, Vector3(0.0, 0.12 + float(step) * 0.14, -7.0 - float(step) * 0.36),
            Vector3(4.0, 0.22, 0.42), concrete, "HospitalEntranceStep")
    _box(root, Vector3(0.0, 6.85, -6.08), Vector3(7.8, 1.05, 0.24), green, "HospitalSignBoard")
    _box(root, Vector3(-2.8, 6.85, -6.25), Vector3(0.92, 0.18, 0.10), red, "HospitalRedCrossHorizontal")
    _box(root, Vector3(-2.8, 6.85, -6.26), Vector3(0.18, 0.92, 0.10), red, "HospitalRedCrossVertical")
    var label := Label3D.new()
    label.text = "HOSPITAL"
    label.font_size = 64
    label.outline_size = 8
    label.pixel_size = 0.006
    label.position = Vector3(0.95, 6.67, -6.27)
    label.modulate = Color("#f3eee1")
    root.add_child(label)
    var asphalt := _surface_mat(Color("#696d6a"), 0.96, "asphalt")
    _box(root, Vector3(-8.4, 0.055, -9.4), Vector3(4.0, 0.10, 6.4), asphalt, "AmbulanceAccessPad")
    _box(root, Vector3(-8.4, 3.0, -8.4), Vector3(4.0, 0.20, 4.6), white, "AmbulanceCanopy")
    for x in [-10.0, -6.8]:
        _box(root, Vector3(x, 1.5, -8.4), Vector3(0.16, 3.0, 0.16), metal, "AmbulanceCanopyPost")
    _box(root, Vector3(-8.4, 0.06, -12.9), Vector3(4.0, 0.08, 1.0), red, "AmbulanceBayMarking")
    _build_parked_vehicle(root, Vector3(-8.4, 0.0, -9.9), Color("#e7e5db"), 3, true)
    var parking_line := _mat(Color("#ded9c8"), 0.8)
    _box(root, Vector3(1.8, 0.055, -10.0), Vector3(11.8, 0.10, 5.8), asphalt, "HospitalVisitorParking")
    for i in range(5):
        var x := -3.0 + float(i) * 2.4
        _add_city_parking_bay(root, Vector3(x, 0.11, -10.0), Vector2(2.25, 5.2), parking_line)
        if i == 1 or i == 3:
            _build_parked_vehicle(root, Vector3(x, 0.0, -10.0), Color("#80918f"), i)
    _add_world_interactable(root, Vector3(0.0, 1.0, -7.2), "hospital",
        "Больница", "У входа работает приёмное отделение.")


func _build_public_parking(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "MunicipalParkingLot"
    root.position = Vector3(center.x, 0.0, center.y)
    root.add_to_group("city_public_parking")
    add_child(root)
    var asphalt := _surface_mat(Color("#626966"), 0.96, "asphalt")
    var lines := _mat(Color("#e2decc"), 0.82)
    var curb := _mat(Color("#b8b1a1"), 0.94)
    var soil := _mat(Color("#473d2e"), 1.0)
    _box(root, Vector3(0.0, 0.05, 0.0), Vector3(22.0, 0.10, 22.0), asphalt, "PublicParkingAsphalt")
    _box(root, Vector3(0.0, 0.12, 0.0), Vector3(22.0, 0.12, 0.25), curb, "ParkingAisleDivider")
    var car_colors: Array[Color] = [Color("#9caa9e"), Color("#b67f5b"), Color("#7f8fa4"), Color("#d0c7b4")]
    var slot := 0
    for row in [-1.0, 1.0]:
        for column in range(5):
            var x := -6.0 + float(column) * 3.0
            var z := row * 6.8
            _add_city_parking_bay(root, Vector3(x, 0.11, z), Vector2(2.8, 5.4), lines)
            if slot % 3 != 1:
                _build_parked_vehicle(root, Vector3(x, 0.0, z), car_colors[slot % car_colors.size()], slot)
            slot += 1
    _box(root, Vector3(0.0, 0.06, -10.6), Vector3(9.0, 0.10, 2.6), asphalt, "ParkingEntranceApron")
    for x in [-4.1, 4.1]:
        _box(root, Vector3(x, 0.55, -10.3), Vector3(0.24, 1.1, 0.24), curb, "ParkingEntryBollard")
    for x in [-9.0, 9.0]:
        _box(root, Vector3(x, 0.12, 0.0), Vector3(2.0, 0.22, 6.8), curb, "ParkingIslandBorder")
        _box(root, Vector3(x, 0.25, 0.0), Vector3(1.7, 0.12, 6.4), soil, "ParkingIslandSoil")
        var shrub := SphereMesh.new()
        shrub.radius = 0.82
        shrub.height = 1.2
        _mesh(root, shrub, Vector3(x, 0.95, 0.0), _mat(Color("#55784a")), "ParkingIslandShrub")


func _add_city_parking_bay(parent: Node3D, center: Vector3, size: Vector2, line_material: Material) -> void:
    var bay := Node3D.new()
    bay.name = "ParkingBay_%02d" % get_tree().get_nodes_in_group("city_parking_space").size()
    bay.position = center
    bay.add_to_group("city_parking_space")
    parent.add_child(bay)
    var line_width := 0.10
    _box(bay, Vector3(-size.x * 0.5 + line_width * 0.5, 0.015, 0.0), Vector3(line_width, 0.025, size.y), line_material, "ParkingBayLeftLine")
    _box(bay, Vector3(size.x * 0.5 - line_width * 0.5, 0.015, 0.0), Vector3(line_width, 0.025, size.y), line_material, "ParkingBayRightLine")
    _box(bay, Vector3(0.0, 0.015, -size.y * 0.5 + line_width * 0.5), Vector3(size.x, 0.025, line_width), line_material, "ParkingBayStopLine")


func _build_parked_vehicle(parent: Node3D, position: Vector3, body_color: Color, variant: int, ambulance: bool = false) -> void:
    var car := Node3D.new()
    car.name = "ParkedVehicle_%02d" % variant
    car.position = position
    car.add_to_group("parked_vehicle")
    parent.add_child(car)
    var paint := _mat(body_color, 0.42, 0.22)
    var glass := _mat(Color("#38545a"), 0.20, 0.10)
    var trim := _mat(Color("#303638"), 0.55, 0.35)
    var headlamp := _mat(Color("#f2dca8"), 0.35, 0.08)
    var tail_lamp := _mat(Color("#a8473e"), 0.48)
    _box(car, Vector3(0.0, 0.72, 0.0), Vector3(1.88, 0.68, 4.0), paint, "CarBody")
    _box(car, Vector3(0.0, 1.22, -0.28), Vector3(1.55, 0.62, 2.05), glass, "CarCabin")
    _box(car, Vector3(0.0, 1.55, -0.28), Vector3(1.50, 0.09, 1.95), paint, "CarRoof")
    for side in [-1.0, 1.0]:
        for axle in [-1.0, 1.0]:
            var wheel := CylinderMesh.new()
            wheel.top_radius = 0.30
            wheel.bottom_radius = 0.30
            wheel.height = 0.20
            wheel.radial_segments = 10
            var node := _mesh(car, wheel, Vector3(side * 0.92, 0.39, axle * 1.25), trim, "CarWheel")
            node.rotation.z = PI * 0.5
        _box(car, Vector3(side * 0.73, 0.78, -2.02), Vector3(0.12, 0.18, 0.05), headlamp, "CarHeadlight")
        _box(car, Vector3(side * 0.73, 0.78, 2.02), Vector3(0.12, 0.18, 0.05), tail_lamp, "CarTailLight")
    if ambulance:
        _box(car, Vector3(0.0, 1.58, -0.28), Vector3(0.18, 0.12, 1.6), tail_lamp, "AmbulanceBeacon")
        _box(car, Vector3(0.0, 0.85, -2.035), Vector3(0.82, 0.40, 0.07), tail_lamp, "AmbulanceCrossHorizontal")
        _box(car, Vector3(0.0, 0.85, -2.04), Vector3(0.18, 0.72, 0.08), tail_lamp, "AmbulanceCrossVertical")
    var collision := StaticBody3D.new()
    var shape := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(1.9, 1.5, 4.0)
    shape.shape = box
    shape.position.y = 0.75
    collision.add_child(shape)
    car.add_child(collision)


func _build_market(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "MarketSquare"
    root.position = Vector3(center.x, 0, center.y)
    add_child(root)
    var wall := _surface_mat(Color("#bca27c"), 0.9, "plaster")
    var roof := _surface_mat(Color("#6f4435"), 0.85, "terracotta")
    var awning := _surface_mat(Color("#b34f3c"), 0.96, "fabric")
    var wood := _mat(Color("#6a4d35"), 0.9)
    _box(root, Vector3(0, 1.8, 0), Vector3(12, 3.6, 8), wall, "MarketHall")
    _box(root, Vector3(0, 3.75, 0), Vector3(12.8, 0.35, 8.8), roof, "MarketRoof")
    _box(root, Vector3(0, 2.65, -4.15), Vector3(13.0, 0.18, 1.2), awning, "MarketAwning")
    var market_sign := _get_sign_glow_material(Color("#ffbd68"))
    _box(root, Vector3(0, 4.25, -4.0), Vector3(3.2, 0.6, 0.16), market_sign, "MarketSign")
    _create_accent_light(root, Vector3(0.0, 4.15, -4.55), Color("#ffbd68"), 1.05, 8.2)
    for x in [-4.0, 0.0, 4.0]:
        _box(root, Vector3(x, 0.8, -5.8), Vector3(2.7, 1.3, 1.1), wood, "MarketStall")
        _box(root, Vector3(x, 1.55, -5.8), Vector3(3.0, 0.16, 1.4), awning, "MarketStallCanopy")
        for item_x in [-0.55, 0.0, 0.55]:
            var crate := _box(root, Vector3(x + item_x, 1.55, -5.78), Vector3(0.35, 0.28, 0.35), _mat(Color("#8c754c")), "ProduceCrate")
        _add_world_interactable(root, Vector3(x, 0.65, -6.85), "market_stall",
            "Прилавок", "Продавец перебирает ящики с сезонными фруктами.")
    var collision := StaticBody3D.new()
    var shape := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(12, 3.6, 8)
    shape.shape = box
    shape.position.y = 1.8
    collision.add_child(shape)
    root.add_child(collision)

func _build_house(root: Node3D, width: float, depth: float, height: float, index: int) -> void:
    var wall_texture: String = "brick" if index % 5 == 2 else "plaster"
    var wall_color: Color = WALL_COLORS[index % WALL_COLORS.size()]
    if index % 5 == 3:
        wall_color = wall_color.lerp(Color("#d4a37f"), 0.38)
    elif index % 5 == 4:
        wall_color = wall_color.lerp(Color("#8eaa9a"), 0.32)
    var wall := _surface_mat(wall_color, 0.92, wall_texture)
    var roof := _roof_surface_mat(ROOF_COLORS[index % ROOF_COLORS.size()])
    var roof_alt := _roof_surface_mat(ROOF_COLORS[(index + 1) % ROOF_COLORS.size()].lerp(Color("#8a5038"), 0.22))

    var trim := _mat(Color("#594b3d"), 0.92)
    var stone := _mat(Color("#c9b99a"), 0.94)
    var dark_stone := _mat(Color("#75624d"), 0.96)
    var wood := _mat(Color("#725039"), 0.9)
    var shutter := _mat(Color("#496254") if index % 2 == 0 else Color("#6b503c"), 0.9)
    var metal := _mat(Color("#343c3a"), 0.5, 0.45)

    _box(root, Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall, "MasonryBody")
    _box(root, Vector3(0, 0.11, 0), Vector3(width + 0.22, 0.22, depth + 0.22), dark_stone, "StoneFoundation")
    _box(root, Vector3(0, 0.25, 0), Vector3(width + 0.12, 0.08, depth + 0.12), stone, "FoundationCap")

    var collision_body := StaticBody3D.new()
    collision_body.name = "BuildingCollision"
    root.add_child(collision_body)
    var collision_shape := CollisionShape3D.new()
    var building_box := BoxShape3D.new()
    building_box.size = Vector3(width, height, depth)
    collision_shape.shape = building_box
    collision_shape.position.y = height * 0.5
    collision_body.add_child(collision_shape)

    # Layered stone pilasters, corner quoins and cornices break the large flat wall planes.
    for sx in [-1.0, 1.0]:
        for sz in [-1.0, 1.0]:
            _box(root, Vector3(sx * (width * 0.5 - 0.14), height * 0.53,
                sz * (depth * 0.5 - 0.12)), Vector3(0.22, height * 0.93, 0.22),
                stone, "CornerQuoin")
            _box(root, Vector3(sx * (width * 0.5 - 0.15), height - 0.12,
                sz * (depth * 0.5 - 0.12)), Vector3(0.30, 0.16, 0.30),
                dark_stone, "CapitalBlock")

    _box(root, Vector3(0, height * 0.36, -depth * 0.5 - 0.035),
        Vector3(width - 0.34, 0.075, 0.09), stone, "FrontStringCourse")
    _box(root, Vector3(0, height * 0.36, depth * 0.5 + 0.035),
        Vector3(width - 0.34, 0.075, 0.09), stone, "RearStringCourse")
    _box(root, Vector3(0, height - 0.14, -depth * 0.5 - 0.07),
        Vector3(width + 0.24, 0.22, 0.18), stone, "FrontCornice")
    _box(root, Vector3(0, height - 0.14, depth * 0.5 + 0.07),
        Vector3(width + 0.24, 0.22, 0.18), stone, "RearCornice")
    for side in [-1.0, 1.0]:
        _box(root, Vector3(side * (width * 0.5 + 0.07), height - 0.14, 0),
            Vector3(0.18, 0.22, depth + 0.16), stone, "SideCornice")

    var roof_y: float = height + width * 0.14
    var roof_style: int = index % 5
    if roof_style == 1:
        _box(root, Vector3(0, roof_y, 0), Vector3(width + 0.42, 0.22, depth + 0.42),
            roof, "FlatRoofDeck")
        _box(root, Vector3(0, roof_y + 0.20, -depth * 0.5 - 0.10),
            Vector3(width + 0.48, 0.52, 0.22), stone, "FrontRoofParapet")
        _box(root, Vector3(0, roof_y + 0.20, depth * 0.5 + 0.10),
            Vector3(width + 0.48, 0.52, 0.22), stone, "RearRoofParapet")
        for side in [-1.0, 1.0]:
            _box(root, Vector3(side * (width * 0.5 + 0.10), roof_y + 0.20, 0),
                Vector3(0.22, 0.52, depth + 0.42), stone, "SideRoofParapet")
        _box(root, Vector3(width * 0.27, roof_y + 0.34, depth * 0.18),
            Vector3(0.62, 0.42, 0.62), dark_stone, "RoofVent")
    elif roof_style == 3:
        var shed := _box(root, Vector3(0, roof_y + 0.18, 0),
            Vector3(width + 0.55, 0.18, depth + 0.72), roof, "ShedRoof")
        shed.rotation.z = -0.30
        _box(root, Vector3(0, roof_y - 0.20, -depth * 0.5),
            Vector3(width + 0.12, 0.30, 0.16), dark_stone, "ShedEave")
    else:
        var panel_w: float = width * (0.61 if index % 3 == 0 else 0.68)
        var slope: float = [0.46, 0.60, 0.76][posmod(index, 3)]
        var left := _box(root, Vector3(-width * 0.235, roof_y, 0),
            Vector3(panel_w, 0.18, depth + 0.72), roof, "RoofLeft")
        left.rotation.z = slope
        var right := _box(root, Vector3(width * 0.235, roof_y, 0),
            Vector3(panel_w, 0.18, depth + 0.72), roof, "RoofRight")
        right.rotation.z = -slope
        _add_roof_shingles(root, width, depth, panel_w, roof_y, slope, roof, roof_alt, index)
        var ridge_y: float = roof_y + sin(slope) * panel_w * 0.5
        _box(root, Vector3(0, ridge_y + 0.08, 0),
            Vector3(0.18, 0.18, depth + 1.05), dark_stone, "RoofRidgeCap")
        var eave_y: float = roof_y - sin(slope) * panel_w * 0.5
        _add_gable_end(root, width * 1.08, eave_y, ridge_y, depth + 0.62, wall)

    _add_detailed_door(root, Vector3(0, 1.10, -depth * 0.5 - 0.07),
        1.00, 2.02, wood, stone, metal)

    var garage_side: float = -1.0 if index % 2 == 0 else 1.0
    root.set_meta("garage_side", garage_side)
    var garage_root := Node3D.new()
    garage_root.name = "AttachedGarage_%02d" % index
    garage_root.position.x = garage_side * width * 0.23
    garage_root.add_to_group("residential_garage")
    root.add_child(garage_root)
    var garage_wall := _surface_mat(wall_color.darkened(0.05), 0.94, wall_texture)
    var garage_center_z: float = -depth * 0.5 - 0.92
    _box(garage_root, Vector3(0.0, 1.22, garage_center_z),
        Vector3(2.72, 2.44, 2.45), garage_wall, "GarageMasonry")
    _box(garage_root, Vector3(0.0, 2.48, garage_center_z),
        Vector3(2.98, 0.16, 2.70), roof, "GarageRoof")
    var garage_door_mat := _mat(Color("#43504f") if index % 2 == 0 else Color("#665548"), 0.72, 0.15)
    var garage_front_z: float = garage_center_z - 1.25
    _box(garage_root, Vector3(0.0, 1.02, garage_front_z),
        Vector3(2.18, 1.92, 0.11), garage_door_mat, "GarageDoorLeaf")
    for side in [-1.0, 1.0]:
        _box(garage_root, Vector3(side * 1.17, 1.12, garage_front_z - 0.04),
            Vector3(0.15, 2.12, 0.18), stone, "GarageDoorJamb")
    _box(garage_root, Vector3(0.0, 2.10, garage_front_z - 0.04),
        Vector3(2.48, 0.18, 0.18), stone, "GarageDoorLintel")
    for slat in range(5):
        _box(garage_root, Vector3(0.0, 0.32 + float(slat) * 0.30, garage_front_z - 0.07),
            Vector3(2.05, 0.055, 0.025), _mat(Color("#a6a69a")), "GarageDoorHorizontalSlat")
    var garage_collision := StaticBody3D.new()
    var garage_shape := CollisionShape3D.new()
    var garage_box := BoxShape3D.new()
    garage_box.size = Vector3(2.65, 2.38, 2.38)
    garage_shape.shape = garage_box
    garage_shape.position = Vector3(0.0, 1.20, garage_center_z)
    garage_collision.add_child(garage_shape)
    garage_root.add_child(garage_collision)

    var driveway := Node3D.new()
    driveway.name = "Driveway_%02d" % index
    driveway.position = Vector3(garage_side * width * 0.23, 0.0, -depth * 0.5 - 2.86)
    driveway.add_to_group("residential_driveway")
    root.add_child(driveway)
    _box(driveway, Vector3(0.0, 0.045, 0.0), Vector3(3.45, 0.08, 1.75),
        _surface_mat(Color("#8f8a7f"), 0.96, "paving"), "DrivewayPaving")
    for side in [-1.0, 1.0]:
        _box(driveway, Vector3(side * 1.42, 0.095, 0.0),
            Vector3(0.055, 0.025, 1.55), dark_stone, "DrivewayEdge")

    var window_colors: Array[Color] = [
        Color("#ffd18a"), Color("#8edcff"), Color("#f49acb"),
        Color("#a9e7a0"), Color("#c3a5ff"), Color("#ffad78")
    ]
    var window_color: Color = window_colors[posmod(index, window_colors.size())]
    var glass: StandardMaterial3D = _get_window_glow_material(window_color)
    for side in [-1.0, 1.0]:
        var wx: float = side * width * 0.27
        var front_window := Vector3(wx, height * 0.66, -depth * 0.5 - 0.025)
        var rear_window := Vector3(wx, height * 0.66, depth * 0.5 + 0.025)
        if side != garage_side:
            _add_detailed_window(root, front_window, 0.96, 0.88,
                stone, glass, shutter, -1.0, index)
        _add_detailed_window(root, rear_window, 0.82, 0.66,
            stone, glass, shutter, 1.0, index + 1)
        if index % 3 == 0 and side < 0.0 and side != garage_side:
            _create_accent_light(root, front_window + Vector3(0.0, 0.0, -0.32),
                window_color, 0.42, 4.4)
        if index % 8 == 0 and side < 0.0:
            _add_world_interactable(root, front_window + Vector3(0.0, 0.0, -0.70),
                "window", "Окно", "За стеклом кто-то двигает занавеску.")
        if height > 3.10:
            var upper_front := Vector3(wx, height * 0.29, -depth * 0.5 - 0.025)
            var upper_rear := Vector3(wx, height * 0.29, depth * 0.5 + 0.025)
            _add_detailed_window(root, upper_front, 0.74, 0.58,
                stone, glass, shutter, -1.0, index + 2)
            _add_detailed_window(root, upper_rear, 0.68, 0.54,
                stone, glass, shutter, 1.0, index + 3)

    # Rain pipes, gutter outlets and an illuminated wall sconce.
    for side in [-1.0, 1.0]:
        var pipe := CylinderMesh.new()
        pipe.top_radius = 0.045
        pipe.bottom_radius = 0.055
        pipe.height = height + 0.55
        pipe.radial_segments = 10
        _mesh(root, pipe, Vector3(side * (width * 0.5 - 0.18), height * 0.5,
            -depth * 0.5 - 0.13), metal, "RainDownpipe")
        for strap_y in [0.62, height * 0.52, height - 0.22]:
            _box(root, Vector3(side * (width * 0.5 - 0.18), strap_y,
                -depth * 0.5 - 0.13), Vector3(0.14, 0.065, 0.10),
                dark_stone, "DownpipeWallStrap")
        _box(root, Vector3(side * width * 0.27, height + 0.04, -depth * 0.5 - 0.13),
            Vector3(0.36, 0.06, 0.10), metal, "GutterOutlet")
    _create_wall_sconce(root, Vector3(-0.72, 1.85, -depth * 0.5 - 0.15), metal, window_color)

    if index % 3 == 0:
        _add_house_balcony(root, width, depth, height, stone, metal)
    if index % 4 == 2:
        _add_flower_box(root, Vector3(width * 0.27, height * 0.66 - 0.64,
            -depth * 0.5 - 0.28), stone, shutter)

    # Shopfronts get a projecting framed sign and striped awning.
    if index % 3 == 1:
        var sign_frame := _mat(Color("#493d32"), 0.8)
        var sign_colors: Array[Color] = [
            Color("#ffbd68"), Color("#65d7ff"), Color("#ff7fba"),
            Color("#a5ec83"), Color("#b59aff"), Color("#ff7c55")
        ]
        var sign_color: Color = sign_colors[posmod(index, sign_colors.size())]
        var sign_face: StandardMaterial3D = _get_sign_glow_material(sign_color)
        _create_accent_light(root, Vector3(0.0, height * 0.78, -depth * 0.52 - 0.46),
            sign_color, 0.98, 7.6)
        _box(root, Vector3(0, height * 0.78, -depth * 0.5 - 0.15),
            Vector3(width * 0.66, 0.56, 0.20), sign_frame, "ShopSignFrame")
        _box(root, Vector3(0, height * 0.78, -depth * 0.5 - 0.27),
            Vector3(width * 0.56, 0.36, 0.035), sign_face, "ShopSignFace")
        for stripe_x in range(5):
            var sx: float = -width * 0.23 + float(stripe_x) * width * 0.115
            _box(root, Vector3(sx, height * 0.78 - 0.25, -depth * 0.5 - 0.31),
                Vector3(width * 0.11, 0.045, 0.035),
                _mat(Color("#f3dfb9") if stripe_x % 2 == 0 else sign_color), "SignLetteringBlock")
        for stripe in range(6):
            var sx: float = -width * 0.30 + float(stripe) * width * 0.12
            var canopy_color: Color = Color("#f1d7aa") if stripe % 2 == 0 else sign_color
            _box(root, Vector3(sx, height * 0.53, -depth * 0.5 - 0.43),
                Vector3(width * 0.12, 0.12, 0.78), _mat(canopy_color), "StripedAwning")
        _box(root, Vector3(0, height * 0.53 - 0.07, -depth * 0.5 - 0.80),
            Vector3(width * 0.73, 0.09, 0.10), sign_frame, "AwningFrontBar")

    # Place the chimney directly on the actual roof surface. The previous
    # cap formula scaled with the house width independently of the stack,
    # leaving a visible unsupported section on wider models.
    var chimney_x: float = width * 0.28
    var chimney_z: float = depth * 0.20
    var chimney_roof_y: float = roof_y + 0.11
    if roof_style == 3:
        chimney_x = -width * 0.20
        chimney_roof_y = roof_y + 0.18 + 0.09 * cos(0.30) - sin(0.30) * chimney_x
    elif roof_style != 1:
        var chimney_slope: float = [0.46, 0.60, 0.76][posmod(index, 3)]
        var chimney_panel_dx: float = chimney_x - width * 0.235
        chimney_roof_y = roof_y + 0.09 * cos(chimney_slope) - sin(chimney_slope) * chimney_panel_dx

    var chimney_stack_height := 0.76
    var chimney_base_y: float = chimney_roof_y - 0.035
    var chimney_stack_top: float = chimney_base_y + chimney_stack_height
    var chimney_mat := _mat(Color("#76695c"), 1.0)
    var chimney_stack := _box(root,
        Vector3(chimney_x, chimney_base_y + chimney_stack_height * 0.5, chimney_z),
        Vector3(0.44, chimney_stack_height, 0.46), chimney_mat, "ChimneyStack")
    var chimney_cap := _box(root,
        Vector3(chimney_x, chimney_stack_top + 0.07, chimney_z),
        Vector3(0.62, 0.14, 0.64), dark_stone, "ChimneyCap")
    var chimney_opening := _box(root,
        Vector3(chimney_x, chimney_stack_top + 0.154, chimney_z),
        Vector3(0.18, 0.018, 0.18), _mat(Color("#272827")), "ChimneyOpening")
    root.set_meta("chimney_roof_contact_error",
        absf((chimney_stack.position.y - chimney_stack.scale.y * 0.5) - chimney_roof_y))
    root.set_meta("chimney_cap_gap",
        absf((chimney_cap.position.y - chimney_cap.scale.y * 0.5) - chimney_stack_top))
    root.set_meta("chimney_opening_above_cap",
        chimney_opening.position.y >= chimney_cap.position.y + chimney_cap.scale.y * 0.5)

func _get_window_glow_material(glow_color: Color) -> StandardMaterial3D:
    var key: String = glow_color.to_html(true)
    if _window_material_cache.has(key):
        return _window_material_cache[key] as StandardMaterial3D
    var material := (_mat(Color("#7fa6a5"), 0.18, 0.22) as StandardMaterial3D).duplicate() as StandardMaterial3D
    material.emission_enabled = true
    material.emission = glow_color
    material.emission_energy_multiplier = 0.95
    _window_material_cache[key] = material
    window_glow_materials.append(material)
    return material


func _get_sign_glow_material(glow_color: Color) -> StandardMaterial3D:
    var key: String = glow_color.to_html(true)
    if _sign_material_cache.has(key):
        return _sign_material_cache[key] as StandardMaterial3D
    var material := (_mat(Color("#d8c49a"), 0.82) as StandardMaterial3D).duplicate() as StandardMaterial3D
    material.emission_enabled = true
    material.emission = glow_color
    material.emission_energy_multiplier = 0.95
    _sign_material_cache[key] = material
    sign_glow_materials.append(material)
    return material


func _get_sconce_glow_material(glow_color: Color) -> StandardMaterial3D:
    var key: String = glow_color.to_html(true)
    if _sconce_material_cache.has(key):
        return _sconce_material_cache[key] as StandardMaterial3D
    var material := (_mat(glow_color, 0.35) as StandardMaterial3D).duplicate() as StandardMaterial3D
    material.emission_enabled = true
    material.emission = glow_color
    material.emission_energy_multiplier = 1.1
    _sconce_material_cache[key] = material
    return material


func _create_accent_light(parent: Node3D, local_position: Vector3, color: Color,
        night_energy: float, light_range: float) -> void:
    var light := OmniLight3D.new()
    light.name = "WindowOrSignLight"
    light.position = local_position
    light.light_color = color
    light.light_energy = 0.0
    light.omni_range = light_range
    light.omni_attenuation = 1.45
    light.light_specular = 0.22
    light.shadow_enabled = false
    light.set_meta("night_energy", night_energy)
    parent.add_child(light)
    accent_lights.append(light)

func _add_gable_end(parent: Node3D, width: float, base_y: float,
        peak_y: float, depth: float, material: Material) -> void:
    var half_w: float = width * 0.5
    var half_d: float = depth * 0.5
    var lf := Vector3(-half_w, base_y, -half_d)
    var rf := Vector3(half_w, base_y, -half_d)
    var pf := Vector3(0.0, peak_y, -half_d)
    var lb := Vector3(-half_w, base_y, half_d)
    var rb := Vector3(half_w, base_y, half_d)
    var pb := Vector3(0.0, peak_y, half_d)
    var vertices: Array[Vector3] = [
        lf, rf, pf, rb, lb, pb,
        lb, lf, pf, lb, pf, pb,
        rf, rb, pb, rf, pb, pf,
        lf, lb, rb, lf, rb, rf
    ]
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    for vertex in vertices:
        surface.add_vertex(vertex)
    surface.generate_normals()
    var mesh: ArrayMesh = surface.commit()
    _mesh(parent, mesh, Vector3.ZERO, material, "ClosedGableEnd")

func _add_roof_shingles(parent: Node3D, width: float, depth: float,
        panel_width: float, roof_y: float, slope: float, tile_material: Material,
        alternate_material: Material, variant: int) -> void:
    var columns: int = 5
    var rows: int = 5
    var tile_width: float = panel_width / float(columns)
    var tile_depth: float = (depth + 0.55) / float(rows)
    for side in [-1.0, 1.0]:
        var angle: float = slope if side < 0.0 else -slope
        var panel_center_x: float = side * width * 0.235
        for column in range(columns):
            var local_x: float = -panel_width * 0.5 + (float(column) + 0.5) * tile_width
            for row in range(rows):
                var local_z: float = -(depth + 0.55) * 0.5 + (float(row) + 0.5) * tile_depth
                var material: Material = alternate_material if (column + row + variant) % 4 == 0 else tile_material
                var tile := _box(parent,
                    Vector3(panel_center_x + local_x, roof_y + sin(angle) * local_x + 0.13, local_z),
                    Vector3(tile_width - 0.045, 0.045, tile_depth - 0.045),
                    material, "RoofShingle")
                tile.rotation.z = angle

func _add_detailed_window(parent: Node3D, center: Vector3, width: float, height: float,
        frame: Material, glass: Material, shutter: Material, outward: float,
        variant: int) -> void:
    var face_offset: float = outward * 0.075
    _box(parent, center + Vector3(0, 0, outward * 0.045),
        Vector3(width - 0.10, height - 0.10, 0.055), glass, "WindowGlass")
    _box(parent, center + Vector3(0, height * 0.5 + 0.065, face_offset),
        Vector3(width + 0.20, 0.13, 0.16), frame, "WindowLintel")
    _box(parent, center + Vector3(0, -height * 0.5 - 0.065, face_offset),
        Vector3(width + 0.26, 0.14, 0.24), frame, "WindowSill")
    for sx in [-1.0, 1.0]:
        _box(parent, center + Vector3(sx * (width * 0.5 + 0.035), 0, face_offset),
            Vector3(0.13, height + 0.08, 0.16), frame, "WindowJamb")
        var shutter_center := center + Vector3(sx * (width * 0.5 + 0.13), 0, outward * 0.14)
        _box(parent, shutter_center, Vector3(0.15, height * 0.88, 0.10), shutter, "WoodenShutter")
        for slat in range(4):
            var sy: float = -height * 0.32 + float(slat) * height * 0.21
            _box(parent, shutter_center + Vector3(0, sy, outward * 0.065),
                Vector3(0.18, 0.045, 0.035), frame, "ShutterLouvre")
        _box(parent, center + Vector3(sx * (width * 0.5 + 0.13), -height * 0.48,
            outward * 0.15), Vector3(0.20, 0.10, 0.18), frame, "ShutterHinge")
    _box(parent, center + Vector3(0, 0, outward * 0.11),
        Vector3(0.055, height - 0.12, 0.055), frame, "WindowMullion")
    _box(parent, center + Vector3(0, height * 0.06, outward * 0.12),
        Vector3(width - 0.12, 0.055, 0.055), frame, "WindowCrossbar")
    var latch := SphereMesh.new()
    latch.radius = 0.035
    latch.height = 0.07
    _mesh(parent, latch, center + Vector3(0.045, -0.02, outward * 0.16),
        _mat(Color("#c8a66a"), 0.48, 0.65), "WindowLatch")
    if variant % 3 == 0 and outward < 0.0:
        _box(parent, center + Vector3(0, -height * 0.62, outward * 0.22),
            Vector3(width + 0.22, 0.12, 0.42), frame, "WindowFlowerShelf")

func _add_detailed_door(parent: Node3D, center: Vector3, width: float, height: float,
        wood: Material, frame: Material, metal: Material) -> void:
    _box(parent, center, Vector3(width, height, 0.12), wood, "DoorLeaf")
    for sx in [-1.0, 1.0]:
        _box(parent, center + Vector3(sx * (width * 0.5 + 0.07), 0, -0.02),
            Vector3(0.14, height + 0.16, 0.18), frame, "DoorJamb")
    _box(parent, center + Vector3(0, height * 0.5 + 0.08, -0.02),
        Vector3(width + 0.28, 0.16, 0.18), frame, "DoorLintel")
    _box(parent, center + Vector3(0, -height * 0.5 - 0.08, -0.04),
        Vector3(width + 0.30, 0.14, 0.24), frame, "DoorThreshold")
    for panel_y in [-0.48, 0.34]:
        _box(parent, center + Vector3(0, panel_y, -0.08),
            Vector3(width * 0.64, 0.57, 0.045), _mat(Color("#513923")), "DoorInset")
        _box(parent, center + Vector3(0, panel_y, -0.108),
            Vector3(width * 0.53, 0.45, 0.025), wood, "DoorRaisedPanel")
    var handle := SphereMesh.new()
    handle.radius = 0.055
    handle.height = 0.11
    _mesh(parent, handle, center + Vector3(width * 0.32, -0.02, -0.15), metal, "DoorHandle")
    var keyhole := SphereMesh.new()
    keyhole.radius = 0.025
    keyhole.height = 0.05
    _mesh(parent, keyhole, center + Vector3(width * 0.32, -0.18, -0.15),
        _mat(Color("#171d1b")), "DoorKeyhole")

func _add_house_balcony(parent: Node3D, width: float, depth: float, height: float,
        stone: Material, metal: Material) -> void:
    var balcony_y: float = minf(height * 0.48, 1.42)
    var balcony_z: float = -depth * 0.5 - 0.62
    _box(parent, Vector3(0, balcony_y - 0.08, balcony_z),
        Vector3(width * 0.72, 0.18, 0.86), stone, "BalconySlab")
    for sx in [-1.0, 1.0]:
        _box(parent, Vector3(sx * width * 0.29, balcony_y - 0.28, -depth * 0.5 - 0.27),
            Vector3(0.15, 0.48, 0.30), stone, "BalconyBracket")
    var rail_width: float = width * 0.68
    var rail_z: float = balcony_z - 0.30
    _box(parent, Vector3(0, balcony_y + 0.48, rail_z),
        Vector3(rail_width, 0.09, 0.09), metal, "BalconyTopRail")
    _box(parent, Vector3(0, balcony_y + 0.10, rail_z),
        Vector3(rail_width, 0.07, 0.07), metal, "BalconyLowerRail")
    for i in range(7):
        var x: float = -rail_width * 0.46 + float(i) * rail_width * 0.153
        var baluster := CylinderMesh.new()
        baluster.top_radius = 0.026
        baluster.bottom_radius = 0.036
        baluster.height = 0.38
        _mesh(parent, baluster, Vector3(x, balcony_y + 0.28, rail_z), metal, "BalconyBaluster")

func _add_flower_box(parent: Node3D, center: Vector3, stone: Material, wood: Material) -> void:
    _box(parent, center, Vector3(1.18, 0.24, 0.34), stone, "WindowFlowerBox")
    _box(parent, center + Vector3(0, 0.13, 0),
        Vector3(1.04, 0.08, 0.24), _mat(Color("#443b2e")), "WindowFlowerSoil")
    var colors: Array[Color] = [Color("#b85e75"), Color("#e0b76a"), Color("#8b9f72")]
    for i in range(5):
        var x: float = -0.42 + float(i) * 0.21
        var stem := CylinderMesh.new()
        stem.top_radius = 0.012
        stem.bottom_radius = 0.018
        stem.height = 0.28
        _mesh(parent, stem, center + Vector3(x, 0.28, 0), _mat(Color("#53704a")), "FlowerStem")
        var bloom := SphereMesh.new()
        bloom.radius = 0.09
        bloom.height = 0.14
        var bloom_node := _mesh(parent, bloom, center + Vector3(x, 0.45, 0),
            _mat(colors[i % colors.size()]), "FlowerBloom")
        bloom_node.scale = Vector3(1.0, 0.7, 1.0)

func _create_wall_sconce(parent: Node3D, position: Vector3,
        metal: Material, glow_color: Color) -> void:
    _box(parent, position + Vector3(0, -0.08, 0.06),
        Vector3(0.10, 0.14, 0.28), metal, "WallLightBracket")
    var shade := CylinderMesh.new()
    shade.top_radius = 0.08
    shade.bottom_radius = 0.17
    shade.height = 0.18
    _mesh(parent, shade, position + Vector3(0, -0.18, -0.04), metal, "WallLightShade")
    var bulb_material: StandardMaterial3D = _get_sconce_glow_material(glow_color)
    var bulb := SphereMesh.new()
    bulb.radius = 0.085
    bulb.height = 0.17
    _mesh(parent, bulb, position + Vector3(0, -0.14, -0.14), bulb_material, "WallLightBulb")

func _create_tree_model(parent: Node3D, position: Vector3, variant: int) -> void:
    var root := Node3D.new()
    root.name = "LowPolyTree_%02d" % variant
    root.position = position
    root.add_to_group("world_tree")
    parent.add_child(root)
    var bark := _mat(Color("#5c402d") if variant % 2 == 0 else Color("#6e5038"), 1.0)
    var branch_bark := _mat(Color("#745638"), 1.0)

    var trunk := CylinderMesh.new()
    trunk.top_radius = 0.12
    trunk.bottom_radius = 0.23
    trunk.height = 2.65
    trunk.radial_segments = 7
    _mesh(root, trunk, Vector3(0, 1.32, 0), bark, "FacetedTrunk")

    for branch_index in range(6):
        var angle: float = float(branch_index) * TAU / 6.0 + float(variant % 5) * 0.18
        var branch := CylinderMesh.new()
        branch.top_radius = 0.045
        branch.bottom_radius = 0.095
        branch.height = 1.05
        branch.radial_segments = 8
        var branch_node := _mesh(root, branch,
            Vector3(cos(angle) * 0.36, 2.10, sin(angle) * 0.36),
            branch_bark, "Branch")
        branch_node.rotation.z = cos(angle) * 0.68
        branch_node.rotation.x = sin(angle) * 0.68

    var leaf_palette: Array[Color] = [
        Color("#31573b"), Color("#406b43"), Color("#557a48"),
        Color("#6b874d"), Color("#3a6247")
    ]
    for cluster in range(9):
        var angle: float = float(cluster) * TAU / 8.0 + float(variant % 3) * 0.22
        var radius: float = 0.64 if cluster < 8 else 0.0
        var crown_y: float = 2.72 + (0.42 if cluster % 3 == 0 else 0.0)
        var leaves := SphereMesh.new()
        leaves.radius = 0.78 if cluster == 8 else 0.56
        leaves.height = 1.22 if cluster == 8 else 0.94
        leaves.radial_segments = 10
        leaves.rings = 6
        var crown := _mesh(root, leaves,
            Vector3(cos(angle) * radius, crown_y, sin(angle) * radius),
            _mat(leaf_palette[(variant + cluster) % leaf_palette.size()]), "LeafCluster")
        crown.scale = Vector3(1.0 + float((variant + cluster) % 3) * 0.08,
            1.0, 0.92 + float(cluster % 2) * 0.10)

    if variant % 4 == 1:
        for fruit_index in range(4):
            var fruit_angle: float = float(fruit_index) * TAU / 4.0
            var fruit := SphereMesh.new()
            fruit.radius = 0.085
            fruit.height = 0.13
            _mesh(root, fruit,
                Vector3(cos(fruit_angle) * 0.82, 2.65 + float(fruit_index % 2) * 0.35,
                    sin(fruit_angle) * 0.82),
                _mat(Color("#ba8650")), "TreeFruit")

func _make_trees() -> void:
    var positions: Array[Vector2] = []
    var edge: float = CITY_LIMIT - 3.0
    for x in range(-140, 141, 14):
        positions.append(Vector2(float(x), -edge))
        positions.append(Vector2(float(x), edge))
    for z in range(-140, 141, 14):
        positions.append(Vector2(-edge, float(z)))
        positions.append(Vector2(edge, float(z)))
    for center in LOT_CENTERS:
        for side in [-1.0, 1.0]:
            positions.append(Vector2(center + side * 11.0, -edge + 28.0))
            positions.append(Vector2(center + side * 11.0, edge - 28.0))
    for i in positions.size():
        _create_tree_model(self, Vector3(positions[i].x, 0.0, positions[i].y), i)
        if (i + 1) % 3 == 0 or i == positions.size() - 1:
            _set_loading_progress("Посадка деревьев...", 0.50 + 0.10 * float(i + 1) / float(positions.size()))
            await get_tree().process_frame


func _make_distant_skyline() -> void:
    const BUILDING_COUNT := 144
    const TREE_COUNT := 36
    const HORIZON_RADIUS := 55.0
    distant_skyline_root = Node3D.new()
    distant_skyline_root.name = "DistantSkyline360"
    distant_skyline_root.add_to_group("distant_skyline")
    distant_skyline_root.position = Vector3(player.global_position.x, 0.0, player.global_position.z)
    add_child(distant_skyline_root)
    var body_mesh := BoxMesh.new()
    body_mesh.size = Vector3.ONE
    var bodies := MultiMesh.new()
    bodies.transform_format = MultiMesh.TRANSFORM_3D
    bodies.use_colors = true
    bodies.mesh = body_mesh
    bodies.instance_count = BUILDING_COUNT
    var body_material := StandardMaterial3D.new()
    body_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    body_material.vertex_color_use_as_albedo = true
    body_material.roughness = 1.0
    body_material.cull_mode = BaseMaterial3D.CULL_DISABLED
    distant_city_material = body_material
    var roof_mesh := BoxMesh.new()
    roof_mesh.size = Vector3.ONE
    var roofs := MultiMesh.new()
    roofs.transform_format = MultiMesh.TRANSFORM_3D
    roofs.use_colors = true
    roofs.mesh = roof_mesh
    roofs.instance_count = BUILDING_COUNT
    var roof_material := StandardMaterial3D.new()
    roof_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    roof_material.vertex_color_use_as_albedo = true
    roof_material.roughness = 1.0
    roof_material.cull_mode = BaseMaterial3D.CULL_DISABLED
    var window_mesh := BoxMesh.new()
    window_mesh.size = Vector3.ONE
    var windows := MultiMesh.new()
    windows.transform_format = MultiMesh.TRANSFORM_3D
    windows.use_colors = true
    windows.mesh = window_mesh
    windows.instance_count = BUILDING_COUNT * 4
    var window_material := StandardMaterial3D.new()
    window_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    window_material.vertex_color_use_as_albedo = true
    window_material.emission_enabled = true
    window_material.emission = Color("#b47b4b")
    window_material.emission_energy_multiplier = 0.42
    var facades: Array[Color] = [Color("#907b68"), Color("#a28b71"), Color("#887d6f"),
        Color("#8f6c57"), Color("#768577"), Color("#b09a7b"), Color("#7c7b72"), Color("#a17b66")]
    var roof_colors: Array[Color] = [Color("#493a32"), Color("#5a493d"), Color("#625b50"),
        Color("#69483a"), Color("#4d5551")]
    for i in range(BUILDING_COUNT):
        var angle := TAU * float(i) / float(BUILDING_COUNT)
        var random_value := fract(absf(sin(float(i) * 12.9898) * 43758.5453))
        var width := 3.3 + random_value * 2.0
        var depth := 2.4 + absf(sin(float(i) * 5.381)) * 1.8
        var height := 6.0 + absf(cos(float(i) * 7.13)) * 5.6
        var radius := HORIZON_RADIUS + sin(float(i) * 2.17) * 2.5
        var yaw := PI * 0.5 - angle
        var rotation_basis := Basis(Vector3.UP, yaw)
        var building_position := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
        bodies.set_instance_transform(i, Transform3D(rotation_basis.scaled(Vector3(width, height, depth)),
            building_position + Vector3(0.0, height * 0.5, 0.0)))
        bodies.set_instance_color(i, facades[i % facades.size()])
        roofs.set_instance_transform(i, Transform3D(rotation_basis.scaled(Vector3(width + 0.34, 0.36, depth + 0.34)),
            building_position + Vector3(0.0, height + 0.18, 0.0)))
        roofs.set_instance_color(i, roof_colors[(i * 3) % roof_colors.size()])
        for row in range(2):
            for column in range(2):
                var local_x := (float(column) - 0.5) * width * 0.48
                var local_y := height * (0.34 if row == 0 else 0.72)
                var local_pos := Vector3(local_x, local_y, -depth * 0.5 - 0.055)
                var window_index := i * 4 + row * 2 + column
                windows.set_instance_transform(window_index, Transform3D(
                    rotation_basis.scaled(Vector3(0.46, 0.56, 0.07)),
                    building_position + rotation_basis * local_pos))
                var lit := (i + row * 3 + column * 7) % 5 == 0
                windows.set_instance_color(window_index, Color("#f0bd78") if lit else Color("#30434a"))
    var bounds := AABB(Vector3(-78.0, -2.0, -78.0), Vector3(156.0, 28.0, 156.0))
    bodies.custom_aabb = bounds
    roofs.custom_aabb = bounds
    windows.custom_aabb = bounds
    _add_skyline_multimesh(distant_skyline_root, "BuildingBodies", bodies, body_material)
    _add_skyline_multimesh(distant_skyline_root, "BuildingRoofs", roofs, roof_material)
    _add_skyline_multimesh(distant_skyline_root, "BuildingWindows", windows, window_material)
    var crown_mesh := SphereMesh.new()
    crown_mesh.radius = 0.85
    crown_mesh.height = 1.65
    crown_mesh.radial_segments = 8
    crown_mesh.rings = 5
    var crowns := MultiMesh.new()
    crowns.transform_format = MultiMesh.TRANSFORM_3D
    crowns.use_colors = true
    crowns.mesh = crown_mesh
    crowns.instance_count = TREE_COUNT
    var crown_material := StandardMaterial3D.new()
    crown_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    crown_material.vertex_color_use_as_albedo = true
    crown_material.cull_mode = BaseMaterial3D.CULL_DISABLED
    var trunk_mesh := CylinderMesh.new()
    trunk_mesh.top_radius = 0.10
    trunk_mesh.bottom_radius = 0.17
    trunk_mesh.height = 1.0
    trunk_mesh.radial_segments = 6
    var trunks := MultiMesh.new()
    trunks.transform_format = MultiMesh.TRANSFORM_3D
    trunks.use_colors = true
    trunks.mesh = trunk_mesh
    trunks.instance_count = TREE_COUNT
    var trunk_material := StandardMaterial3D.new()
    trunk_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    trunk_material.vertex_color_use_as_albedo = true
    var tree_colors: Array[Color] = [Color("#35583b"), Color("#466b42"), Color("#5c7749"), Color("#334e3d")]
    for i in range(TREE_COUNT):
        var angle := TAU * (float(i) + 0.45) / float(TREE_COUNT)
        var radius := HORIZON_RADIUS + 2.6 + sin(float(i) * 3.91) * 1.2
        var position := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
        crowns.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(2.3, 2.6 + float(i % 3) * 0.25, 2.1)),
            position + Vector3(0.0, 3.5, 0.0)))
        crowns.set_instance_color(i, tree_colors[i % tree_colors.size()])
        trunks.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, 2.8, 1.0)),
            position + Vector3(0.0, 1.4, 0.0)))
        trunks.set_instance_color(i, Color("#5c4430"))
    crowns.custom_aabb = bounds
    trunks.custom_aabb = bounds
    _add_skyline_multimesh(distant_skyline_root, "TreeCrowns", crowns, crown_material)
    _add_skyline_multimesh(distant_skyline_root, "TreeTrunks", trunks, trunk_material)
    distant_city_building_count = BUILDING_COUNT
    print("DISTANT_SKYLINE_360 buildings=%d trees=%d ring_radius=%.1f" % [BUILDING_COUNT, TREE_COUNT, HORIZON_RADIUS])


func _add_skyline_multimesh(parent: Node3D, node_name: String, multi: MultiMesh, material: Material) -> void:
    var instance := MultiMeshInstance3D.new()
    instance.name = node_name
    instance.multimesh = multi
    instance.material_override = material
    instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    instance.layers = 1
    instance.extra_cull_margin = 80.0
    parent.add_child(instance)


func _update_distant_skyline() -> void:
    if not is_instance_valid(distant_skyline_root) or player == null:
        return
    var target := Vector3(player.global_position.x, 0.0, player.global_position.z)
    if distant_skyline_root.position.distance_to(target) > 0.15:
        distant_skyline_root.position = target




func _make_lamps() -> void:
    var metal := _mat(Color("#303938"), 0.42, 0.55)
    var metal_edge := _mat(Color("#66706a"), 0.50, 0.45)
    var glass := _mat(Color("#f1c987"), 0.26)
    glass.emission_enabled = true
    glass.emission = Color("#ffbf70")
    glass.emission_energy_multiplier = 1.35
    lamp_glow_material = glass

    var lamp_specs: Array[Dictionary] = []
    for lane in CITY_LANES:
        for side in [-1.0, 1.0]:
            for block_center in LOT_CENTERS:
                var yaw_x: float = 0.0 if side < 0.0 else PI
                var yaw_z: float = -PI * 0.5 if side < 0.0 else PI * 0.5
                lamp_specs.append({"position": Vector2(lane + side * 5.42, block_center), "yaw": yaw_x})
                lamp_specs.append({"position": Vector2(block_center, lane + side * 5.42), "yaw": yaw_z})

    for i in lamp_specs.size():
        var spec: Dictionary = lamp_specs[i]
        var p: Vector2 = spec["position"]
        var post := Node3D.new()
        post.name = "DetailedStreetLamp_%02d" % i
        post.position = Vector3(p.x, 0.0, p.y)
        post.rotation.y = float(spec["yaw"])
        add_child(post)

        var plinth := CylinderMesh.new()
        plinth.top_radius = 0.16
        plinth.bottom_radius = 0.23
        plinth.height = 0.28
        plinth.radial_segments = 8
        _preserve_lod_critical_mesh(_mesh(post, plinth, Vector3(0, 0.14, 0), metal_edge, "LampFoot"), "street_light_support")

        var pole := CylinderMesh.new()
        pole.top_radius = 0.055
        pole.bottom_radius = 0.105
        pole.height = 2.65
        pole.radial_segments = 10
        _preserve_lod_critical_mesh(_mesh(post, pole, Vector3(0, 1.62, 0), metal, "LampPole"), "street_light_support")

        var arm := CylinderMesh.new()
        arm.top_radius = 0.045
        arm.bottom_radius = 0.065
        arm.height = 0.78
        arm.radial_segments = 8
        var arm_node := _mesh(post, arm, Vector3(0.28, 3.05, 0), metal, "LampArm")
        _preserve_lod_critical_mesh(arm_node, "street_light_support")
        arm_node.rotation.z = -PI * 0.5

        # A diagonal steel brace, collars and a framed lantern make the pole read
        # as a complete street fixture rather than a bare cylinder.
        var arm_brace := CylinderMesh.new()
        arm_brace.top_radius = 0.025
        arm_brace.bottom_radius = 0.040
        arm_brace.height = 0.62
        arm_brace.radial_segments = 8
        var brace_node := _mesh(post, arm_brace, Vector3(0.29, 2.86, 0.0), metal_edge, "LampArmBrace")
        brace_node.rotation.z = -0.72

        var lower_collar := CylinderMesh.new()
        lower_collar.top_radius = 0.13
        lower_collar.bottom_radius = 0.13
        lower_collar.height = 0.09
        lower_collar.radial_segments = 10
        _mesh(post, lower_collar, Vector3(0.0, 0.34, 0.0),
            metal_edge, "LampBaseCollar")
        var upper_collar := CylinderMesh.new()
        upper_collar.top_radius = 0.085
        upper_collar.bottom_radius = 0.085
        upper_collar.height = 0.07
        upper_collar.radial_segments = 10
        _mesh(post, upper_collar, Vector3(0.0, 2.84, 0.0),
            metal_edge, "LampNeckCollar")

        var lantern := _box(post, Vector3(0.64, 3.02, 0), Vector3(0.30, 0.36, 0.28), glass, "LanternGlass")
        lantern.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        for sx in [-1.0, 1.0]:
            for sz in [-1.0, 1.0]:
                _box(post, Vector3(0.64 + sx * 0.145, 3.02, sz * 0.135),
                    Vector3(0.035, 0.37, 0.035), metal_edge, "LanternCornerFrame")
        _box(post, Vector3(0.64, 2.83, 0),
            Vector3(0.38, 0.055, 0.34), metal_edge, "LanternLowerFrame")
        _box(post, Vector3(0.64, 3.22, 0),
            Vector3(0.40, 0.065, 0.36), metal_edge, "LanternUpperFrame")
        var bulb_core := SphereMesh.new()
        bulb_core.radius = 0.085
        bulb_core.height = 0.17
        bulb_core.radial_segments = 10
        bulb_core.rings = 6
        _mesh(post, bulb_core, Vector3(0.64, 3.02, 0.0),
            glass, "LanternBulbCore")

        var canopy := CylinderMesh.new()
        canopy.top_radius = 0.02
        canopy.bottom_radius = 0.24
        canopy.height = 0.16
        canopy.radial_segments = 10
        _preserve_lod_critical_mesh(_mesh(post, canopy, Vector3(0.64, 3.28, 0), metal_edge, "LanternCap"), "street_light_support")
        var finial := SphereMesh.new()
        finial.radius = 0.055
        finial.height = 0.11
        _mesh(post, finial, Vector3(0.64, 3.39, 0),
            metal_edge, "LanternFinial")

        var light := OmniLight3D.new()
        light.position = Vector3(0.64, 3.02, 0.0)
        light.light_color = Color("#ffd19a")
        light.light_energy = 0.0
        light.light_cull_mask = 1
        light.omni_range = 10.0
        light.omni_attenuation = 1.28
        light.light_specular = 0.24
        light.shadow_enabled = false
        post.add_child(light)
        lamps.append(light)
        lamp_bulb_count += 1

        if i % 12 == 0:
            _add_world_interactable(post, Vector3(0.64, 2.72, -0.34),
                "street_lamp", "Уличный фонарь", "Фонарь исправен, стекло ещё тёплое.", light)

        if (i + 1) % 12 == 0 or i == lamp_specs.size() - 1:
            _set_loading_progress("Установка уличного освещения...", 0.60 + 0.13 * float(i + 1) / float(lamp_specs.size()))
            await get_tree().process_frame

    _create_streetlamp_ground_pools(lamp_specs)


func _create_streetlamp_ground_pools(lamp_specs: Array[Dictionary]) -> void:
    # One additive MultiMesh projects a soft night pool beneath every lamp.
    # This lights all streets without submitting 224 real-time OmniLights.
    var pool_shader := Shader.new()
    pool_shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;

uniform float night_amount = 0.0;

void fragment() {
    vec2 centered_uv = UV * 2.0 - vec2(1.0);
    float radial_distance = length(centered_uv);
    float core = 1.0 - smoothstep(0.02, 0.48, radial_distance);
    float spill = 1.0 - smoothstep(0.18, 1.0, radial_distance);
    float radial_falloff = clamp(core * 0.10 + spill * 0.13, 0.0, 0.23);
    ALBEDO = vec3(1.0, 0.62, 0.34);
    ALPHA = radial_falloff * night_amount;
}
"""
    streetlamp_pool_material = ShaderMaterial.new()
    streetlamp_pool_material.shader = pool_shader
    streetlamp_pool_material.set_shader_parameter("night_amount", 0.0)

    var pool_mesh := PlaneMesh.new()
    pool_mesh.size = Vector2(7.2, 7.2)
    var multi := MultiMesh.new()
    multi.transform_format = MultiMesh.TRANSFORM_3D
    multi.mesh = pool_mesh
    multi.instance_count = lamp_specs.size()
    for i in lamp_specs.size():
        var p: Vector2 = lamp_specs[i]["position"]
        multi.set_instance_transform(i, Transform3D(
            Basis.IDENTITY,
            Vector3(p.x, 0.155, p.y)
        ))

    streetlamp_pool_instance = MultiMeshInstance3D.new()
    streetlamp_pool_instance.name = "StreetLampGroundGlowPools"
    streetlamp_pool_instance.multimesh = multi
    streetlamp_pool_instance.material_override = streetlamp_pool_material
    streetlamp_pool_instance.layers = 1
    streetlamp_pool_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    streetlamp_pool_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    streetlamp_pool_instance.extra_cull_margin = 4.0
    add_child(streetlamp_pool_instance)
    streetlamp_pool_count = multi.instance_count


func _make_traffic_lights() -> void:
    var pole_material := _mat(Color("#303a39"), 0.42, 0.55)
    var housing_material := _mat(Color("#202827"), 0.46, 0.30)
    var trim_material := _mat(Color("#66716c"), 0.48, 0.45)
    var lanes: Array = CITY_LANES.slice(3, 6)
    var signal_material_sets: Dictionary = {}
    for phase_key in [0.0, 9.0]:
        signal_material_sets[phase_key] = [
            _make_signal_emission_material(Color("#ff3434")),
            _make_signal_emission_material(Color("#ffb52f")),
            _make_signal_emission_material(Color("#48f08a"))
        ]
    var signal_count := 0
    var total_signals: int = lanes.size() * lanes.size() * 4

    for lane_x in lanes:
        for lane_z in lanes:
            for sx in [-1.0, 1.0]:
                for sz in [-1.0, 1.0]:
                    var root := Node3D.new()
                    root.name = "TrafficSignal_%d_%d_%d_%d" % [
                        int(lane_x), int(lane_z), int(sx), int(sz)
                    ]
                    root.position = Vector3(lane_x + sx * 5.35, 0.0, lane_z + sz * 5.35)

                    var face_yaw: float
                    var phase_offset: float
                    if sx == sz:
                        face_yaw = PI * 0.5 if sx < 0.0 else -PI * 0.5
                        phase_offset = 0.0
                    else:
                        face_yaw = 0.0 if sz < 0.0 else PI
                        phase_offset = 9.0
                    root.rotation.y = face_yaw
                    add_child(root)

                    var base := CylinderMesh.new()
                    base.top_radius = 0.10
                    base.bottom_radius = 0.18
                    base.height = 0.24
                    base.radial_segments = 9
                    _preserve_lod_critical_mesh(_mesh(root, base, Vector3(0, 0.12, 0), trim_material, "SignalBase"), "traffic_light_support")

                    var pole := CylinderMesh.new()
                    pole.top_radius = 0.055
                    pole.bottom_radius = 0.085
                    pole.height = 2.65
                    pole.radial_segments = 8
                    _preserve_lod_critical_mesh(_mesh(root, pole, Vector3(0, 1.45, 0), pole_material, "SignalPost"), "traffic_light_support")

                    _box(root, Vector3(0, 2.72, 0), Vector3(0.52, 1.24, 0.38),
                        housing_material, "ThreeAspectSignalHousing")
                    _box(root, Vector3(0, 3.36, -0.02), Vector3(0.60, 0.10, 0.48),
                        pole_material, "SignalTopCap")
                    _box(root, Vector3(0, 2.08, -0.02), Vector3(0.60, 0.10, 0.48),
                        pole_material, "SignalBottomCap")

                    var signal_materials: Array = signal_material_sets[phase_offset]
                    var red_material: StandardMaterial3D = signal_materials[0]
                    var amber_material: StandardMaterial3D = signal_materials[1]
                    var green_material: StandardMaterial3D = signal_materials[2]
                    var red_bulb := _make_signal_bulb(root, Vector3(0, 3.12, -0.235), red_material, "RedSignalLens")
                    var amber_bulb := _make_signal_bulb(root, Vector3(0, 2.72, -0.235), amber_material, "AmberSignalLens")
                    var green_bulb := _make_signal_bulb(root, Vector3(0, 2.32, -0.235), green_material, "GreenSignalLens")

                    for hood_y in [3.12, 2.72, 2.32]:
                        _box(root, Vector3(0, hood_y + 0.14, -0.27),
                            Vector3(0.39, 0.045, 0.16), housing_material, "SignalLensVisor")

                    var point_light := OmniLight3D.new()
                    point_light.position = Vector3(0, 2.72, -0.42)
                    point_light.light_energy = 0.0
                    point_light.omni_range = 4.2
                    point_light.omni_attenuation = 1.25
                    point_light.light_specular = 0.30
                    point_light.shadow_enabled = false
                    root.add_child(point_light)

                    traffic_signal_groups.append({
                        "red_material": red_material,
                        "amber_material": amber_material,
                        "green_material": green_material,
                        "bulbs": [red_bulb, amber_bulb, green_bulb],
                        "point_light": point_light,
                        "position": root.global_position,
                        "phase_offset": phase_offset
                    })
                    signal_count += 1
                    if signal_count % 8 == 0 or signal_count == total_signals:
                        _set_loading_progress("Установка светофоров...", 0.73 + 0.14 * float(signal_count) / float(total_signals))
                        await get_tree().process_frame

func _make_signal_emission_material(color: Color) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color.darkened(0.42)
    material.roughness = 0.28
    material.metallic = 0.05
    material.emission_enabled = true
    material.emission = color
    material.emission_energy_multiplier = 0.10
    return material

func _make_signal_bulb(parent: Node3D, position: Vector3,
        material: StandardMaterial3D, node_name: String) -> MeshInstance3D:
    var bulb_mesh: SphereMesh = _primitive_mesh_cache.get("traffic_signal_lens") as SphereMesh
    if bulb_mesh == null:
        bulb_mesh = SphereMesh.new()
        bulb_mesh.radius = 0.125
        bulb_mesh.height = 0.25
        bulb_mesh.radial_segments = 10
        bulb_mesh.rings = 6
        _primitive_mesh_cache["traffic_signal_lens"] = bulb_mesh
    var bulb := MeshInstance3D.new()
    bulb.name = node_name
    bulb.mesh = bulb_mesh
    bulb.position = position
    bulb.material_override = material
    bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(bulb)
    return bulb


func _make_noticeboard(world_position: Vector3) -> void:
    var board := Node3D.new()
    board.name = "ParkNoticeboard"
    board.position = world_position
    add_child(board)
    var timber := _mat(Color("#684b35"), 0.9)
    var paper := _mat(Color("#dfd2b5"), 0.98)
    var iron := _mat(Color("#343c3a"), 0.55, 0.45)
    for side in [-1.0, 1.0]:
        _box(board, Vector3(side * 0.72, 0.88, 0.0), Vector3(0.12, 1.75, 0.12), timber, "NoticeboardPost")
        var foot := _mesh(board, CylinderMesh.new(), Vector3(side * 0.72, 0.12, 0.0), iron, "NoticeboardFoot")
        foot.scale = Vector3(1.2, 0.25, 1.2)
    _box(board, Vector3(0.0, 1.58, 0.0), Vector3(1.62, 0.12, 0.16), timber, "NoticeboardCap")
    _box(board, Vector3(0.0, 1.05, -0.06), Vector3(1.48, 0.92, 0.10), paper, "NoticeboardPaper")
    for sheet_x in [-0.42, 0.0, 0.40]:
        var sheet_color := Color("#eee2c7") if sheet_x != 0.0 else Color("#c9d5c4")
        _box(board, Vector3(sheet_x, 1.08, -0.125), Vector3(0.28, 0.58, 0.018),
            _mat(sheet_color, 1.0), "NoticeSheet")
        var pin := _mesh(board, SphereMesh.new(), Vector3(sheet_x, 1.34, -0.15), iron, "NoticePin")
        pin.scale = Vector3(0.045, 0.045, 0.025)
    _add_world_interactable(board, Vector3(0.0, 1.0, -0.65), "noticeboard",
        "Доска объявлений", "Рынок до 18:00; вечером у церкви будет музыка.")


func _is_near_road_or_sidewalk(position: Vector3, clearance: float = 1.0) -> bool:
    # Keep the full 1.55 m sidewalk, kerb, and carriageway corridor clear.
    var protected_half_width: float = 5.125 + clearance
    for lane in CITY_LANES:
        if absf(position.x - float(lane)) <= protected_half_width:
            return true
        if absf(position.z - float(lane)) <= protected_half_width:
            return true
    return false


func _is_inside_other_house(position: Vector3, excluded_house: Node3D, padding: float) -> bool:
    for candidate in get_tree().get_nodes_in_group("city_house"):
        if candidate == excluded_house or not (candidate is Node3D):
            continue
        var house := candidate as Node3D
        var footprint: Vector2 = house.get_meta("footprint", Vector2(6.0, 6.0))
        var local_position: Vector3 = house.to_local(position)
        if absf(local_position.x) <= footprint.x * 0.5 + padding \
                and absf(local_position.z) <= footprint.y * 0.5 + padding:
            return true
    return false


func _make_street_furniture() -> void:
    var metal := _mat(Color("#394746"), 0.48, 0.55)
    var stone := _mat(Color("#888477"), 0.95)
    var soil := _mat(Color("#493d30"), 1.0)
    var leaves := [_mat(Color("#476c3c")), _mat(Color("#5c8045")), _mat(Color("#718d4d"))]
    var park_center := Vector2(54.0, 54.0)

    # Park planters and bins remain on the lawn, away from the crossing paths.
    var planter_positions: Array[Vector3] = [
        Vector3(park_center.x + 8.2, 0.0, park_center.y + 3.0),
        Vector3(park_center.x - 8.2, 0.0, park_center.y - 3.0),
        Vector3(park_center.x - 3.0, 0.0, park_center.y + 8.2),
        Vector3(park_center.x + 3.0, 0.0, park_center.y - 8.2)
    ]
    for prop_position in planter_positions:
        if not _is_near_road_or_sidewalk(prop_position, 1.0):
            _make_planter(prop_position, stone, soil, leaves)

    var bin_positions: Array[Vector3] = [
        Vector3(park_center.x + 2.8, 0.0, park_center.y + 8.2),
        Vector3(park_center.x - 2.8, 0.0, park_center.y - 8.2),
        Vector3(park_center.x + 8.2, 0.0, park_center.y - 2.8),
        Vector3(park_center.x - 8.2, 0.0, park_center.y + 2.8)
    ]
    for prop_position in bin_positions:
        if not _is_near_road_or_sidewalk(prop_position, 1.0):
            _make_trash_bin(prop_position, metal, stone)

    var board_position := Vector3(park_center.x - 8.6, 0.0, park_center.y)
    if not _is_near_road_or_sidewalk(board_position, 1.0):
        _make_noticeboard(board_position)

    _make_residential_frontage_props()


func _make_residential_frontage_props() -> void:
    var houses := get_tree().get_nodes_in_group("city_house")
    var mailbox_count := 0
    var bin_count := 0
    var bench_count := 0
    var hydrant_count := 0
    var newspaper_count := 0
    var bike_rack_count := 0
    var metal := _mat(Color("#394746"), 0.48, 0.55)
    var wood := _mat(Color("#765238"), 0.86)
    var dark_wood := _mat(Color("#503b2d"), 0.90)
    var stone := _mat(Color("#888477"), 0.95)

    for index in houses.size():
        var house := houses[index] as Node3D
        if not is_instance_valid(house):
            continue
        var footprint: Vector2 = house.get_meta("footprint", Vector2(6.0, 6.0))
        var front_wall := house.to_global(Vector3(0.0, 0.0, -footprint.y * 0.5 - 0.05))
        var outward := -house.global_transform.basis.z.normalized()
        var right := house.global_transform.basis.x.normalized()
        var rotation_y: float = house.rotation.y
        var free_side: float = -float(house.get_meta("garage_side", -1.0))

        # Keep the full sidewalk clear, but use the narrow frontage strip
        # between the pavement edge and the building instead of hiding props
        # deep inside residential lots.
        if index % 5 == 0:
            var mailbox_position: Vector3 = front_wall + outward * 0.95 + right * footprint.x * 0.30 * free_side
            mailbox_position.y = 0.0
            if not _is_near_road_or_sidewalk(mailbox_position, 0.20) and not _is_inside_other_house(mailbox_position, house, 0.25):
                _make_mailbox(mailbox_position, rotation_y, metal)
                mailbox_count += 1
        if index % 7 == 2:
            var bin_position: Vector3 = front_wall + outward * 1.05 - right * footprint.x * 0.28 * free_side
            bin_position.y = 0.0
            if not _is_near_road_or_sidewalk(bin_position, 0.20) and not _is_inside_other_house(bin_position, house, 0.30):
                _make_trash_bin(bin_position, metal, stone)
                bin_count += 1
        if index % 9 == 4:
            var bench_position: Vector3 = front_wall + outward * 1.25
            bench_position.y = 0.0
            if not _is_near_road_or_sidewalk(bench_position, 0.20) and not _is_inside_other_house(bench_position, house, 0.50):
                _make_bench(bench_position, rotation_y, wood, dark_wood, metal)
                bench_count += 1
        if index % 11 == 6:
            var hydrant_position: Vector3 = front_wall + outward * 1.10 + right * footprint.x * 0.12
            hydrant_position.y = 0.0
            if not _is_near_road_or_sidewalk(hydrant_position, 0.20) and not _is_inside_other_house(hydrant_position, house, 0.20):
                _make_hydrant(hydrant_position, rotation_y, metal)
                hydrant_count += 1
        if index % 13 == 8:
            var newspaper_position: Vector3 = front_wall + outward * 1.00 - right * footprint.x * 0.10
            newspaper_position.y = 0.0
            if not _is_near_road_or_sidewalk(newspaper_position, 0.20) and not _is_inside_other_house(newspaper_position, house, 0.20):
                _make_newspaper_box(newspaper_position, rotation_y, metal)
                newspaper_count += 1
        if index % 17 == 10:
            var rack_position: Vector3 = front_wall + outward * 1.35 + right * footprint.x * 0.28
            rack_position.y = 0.0
            if not _is_near_road_or_sidewalk(rack_position, 0.20) and not _is_inside_other_house(rack_position, house, 0.25):
                _make_bike_rack(rack_position, rotation_y, metal)
                bike_rack_count += 1

    print("STREET_FURNITURE mailboxes=%d bins=%d benches=%d hydrants=%d newspapers=%d bike_racks=%d" % [
        mailbox_count, bin_count, bench_count, hydrant_count, newspaper_count, bike_rack_count
    ])

func _make_mailbox(position: Vector3, rotation_y: float, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "ResidentialMailbox"
    root.position = position
    root.rotation.y = rotation_y
    root.add_to_group("street_mailbox")
    add_child(root)

    var post := CylinderMesh.new()
    post.top_radius = 0.045
    post.bottom_radius = 0.07
    post.height = 0.92
    post.radial_segments = 6
    _mesh(root, post, Vector3(0.0, 0.46, 0.0), metal, "MailboxPost")
    _box(root, Vector3(0.0, 1.12, 0.0), Vector3(0.58, 0.48, 0.44),
        metal, "MailboxBody")
    _box(root, Vector3(0.0, 1.17, -0.235), Vector3(0.34, 0.055, 0.025),
        _mat(Color("#171d1b")), "MailboxSlot")
    _box(root, Vector3(0.0, 1.42, 0.0), Vector3(0.62, 0.07, 0.48),
        _mat(Color("#66716c"), 0.48, 0.45), "MailboxCap")
    _add_world_interactable(root, Vector3(0.0, 1.12, -0.42), "mailbox",
        "Почтовый ящик", "В почтовом ящике что-то лежит.")




func _make_hydrant(position: Vector3, rotation_y: float, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "StreetFireHydrant"
    root.position = position
    root.rotation.y = rotation_y
    root.add_to_group("street_hydrant")
    add_child(root)
    var red := _mat(Color("#a43f32"), 0.72)
    var dark := _mat(Color("#303a39"), 0.55, 0.35)
    var body := CylinderMesh.new()
    body.top_radius = 0.13
    body.bottom_radius = 0.18
    body.height = 0.58
    body.radial_segments = 8
    _mesh(root, body, Vector3(0.0, 0.36, 0.0), red, "HydrantBody")
    var cap := CylinderMesh.new()
    cap.top_radius = 0.13
    cap.bottom_radius = 0.13
    cap.height = 0.12
    cap.radial_segments = 8
    _mesh(root, cap, Vector3(0.0, 0.68, 0.0), red, "HydrantCap")
    _box(root, Vector3(0.0, 0.30, 0.0), Vector3(0.40, 0.10, 0.40), dark, "HydrantFoot")
    for side in [-1.0, 1.0]:
        var outlet := CylinderMesh.new()
        outlet.top_radius = 0.07
        outlet.bottom_radius = 0.09
        outlet.height = 0.18
        outlet.radial_segments = 7
        var outlet_node := _mesh(root, outlet, Vector3(side * 0.18, 0.43, 0.0), red, "HydrantOutlet")
        outlet_node.rotation.z = PI * 0.5
    _add_world_interactable(root, Vector3(0.0, 0.75, -0.32), "hydrant",
        "Гидрант", "Пожарный гидрант исправен.")


func _make_newspaper_box(position: Vector3, rotation_y: float, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "StreetNewspaperBox"
    root.position = position
    root.rotation.y = rotation_y
    root.add_to_group("street_newspaper_box")
    add_child(root)
    var body := _mat(Color("#bd4938"), 0.78)
    var paper := _mat(Color("#e6d7b7"), 0.95)
    _box(root, Vector3(0.0, 0.58, 0.0), Vector3(0.56, 0.78, 0.42), body, "NewspaperCabinet")
    _box(root, Vector3(0.0, 1.00, 0.0), Vector3(0.62, 0.10, 0.48), metal, "NewspaperCap")
    _box(root, Vector3(0.0, 0.70, -0.218), Vector3(0.30, 0.045, 0.025), paper, "NewspaperSlot")
    _add_world_interactable(root, Vector3(0.0, 0.62, -0.34), "newspaper_box",
        "Газетный киоск", "В ящике лежит свежая газета.")


func _make_bike_rack(position: Vector3, rotation_y: float, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "StreetBikeRack"
    root.position = position
    root.rotation.y = rotation_y
    root.add_to_group("street_bike_rack")
    add_child(root)
    for x in [-0.55, 0.0, 0.55]:
        var hoop := TorusMesh.new()
        hoop.inner_radius = 0.16
        hoop.outer_radius = 0.22
        hoop.rings = 5
        hoop.ring_segments = 8
        var hoop_node := _mesh(root, hoop, Vector3(x, 0.34, 0.0), metal, "BikeRackHoop")
        hoop_node.rotation.x = PI * 0.5
    _box(root, Vector3(0.0, 0.08, 0.0), Vector3(1.45, 0.10, 0.16), metal, "BikeRackBase")
    _add_world_interactable(root, Vector3(0.0, 0.48, -0.30), "bike_rack",
        "Велопарковка", "Здесь можно пристегнуть велосипед.")


func _add_prop_collision(parent: Node3D, local_position: Vector3, size: Vector3) -> void:
    var body := StaticBody3D.new()
    body.name = "PropCollision"
    var shape := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = size
    shape.shape = box
    shape.position = local_position
    body.add_child(shape)
    parent.add_child(body)

func _make_bench(position: Vector3, rotation_y: float, wood: Material,
        dark_wood: Material, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "SlattedCastIronBench"
    root.position = position
    root.rotation.y = rotation_y
    root.add_to_group("street_bench")
    add_child(root)

    _box(root, Vector3(0.0, 0.52, 0.0), Vector3(1.90, 0.14, 0.58),
        wood, "BenchSeat")
    _box(root, Vector3(0.0, 0.92, 0.23), Vector3(1.90, 0.74, 0.13),
        dark_wood, "BenchBack")
    for x in [-0.72, 0.72]:
        _box(root, Vector3(x, 0.29, 0.0), Vector3(0.13, 0.48, 0.48),
            metal, "BenchSupport")
        _box(root, Vector3(x, 0.07, 0.0), Vector3(0.34, 0.08, 0.64),
            metal, "BenchFoot")
    _box(root, Vector3(0.0, 0.42, -0.02), Vector3(1.44, 0.08, 0.08),
        metal, "BenchBrace")
    _add_prop_collision(root, Vector3(0.0, 0.54, 0.03), Vector3(2.0, 1.12, 0.72))
    _add_world_interactable(root, Vector3(0.0, 0.24, -0.88),
        "bench", "Скамейка", "Вы присели и перевели дыхание.")




func _make_planter(position: Vector3, stone: Material, soil: Material,
        leaves: Array) -> Node3D:
    var root := Node3D.new()
    root.name = "FlowerPlanter"
    root.position = position
    root.add_to_group("street_planter")
    add_child(root)
    _box(root, Vector3(0, 0.36, 0), Vector3(1.20, 0.72, 0.92), stone, "PlanterBody")
    _box(root, Vector3(0, 0.75, 0), Vector3(1.08, 0.08, 0.80), soil, "PlanterSoil")
    for i in range(5):
        var x := -0.40 + float(i) * 0.20
        var flower := SphereMesh.new()
        flower.radius = 0.20
        flower.height = 0.38
        var plant := _mesh(root, flower,
            Vector3(x, 0.96 + float(i % 2) * 0.08, 0.0),
            leaves[i % leaves.size()], "PlanterPlant")
        plant.set_meta("preserve_runtime", true)
    _add_prop_collision(root, Vector3(0, 0.42, 0), Vector3(1.30, 0.90, 1.02))
    _add_world_interactable(root, Vector3(0.0, 0.80, -0.54),
        "planter", "Цветочный горшок", "Земля в горшке немного подсохла.", root)
    return root




func _make_trash_bin(position: Vector3, metal: Material, stone: Material) -> Node3D:
    var root := Node3D.new()
    root.name = "RibbedStreetBin"
    root.position = position
    root.add_to_group("street_bin")
    add_child(root)

    var body := CylinderMesh.new()
    body.top_radius = 0.27
    body.bottom_radius = 0.31
    body.height = 0.92
    body.radial_segments = 9
    _mesh(root, body, Vector3(0, 0.50, 0), metal, "BinCanister")

    var rim := TorusMesh.new()
    rim.inner_radius = 0.25
    rim.outer_radius = 0.32
    rim.rings = 5
    rim.ring_segments = 9
    _mesh(root, rim, Vector3(0, 0.98, 0), stone, "BinRim")

    var hinge := Node3D.new()
    hinge.name = "BinLidHinge"
    hinge.position = Vector3(0.0, 1.0, -0.20)
    root.add_child(hinge)
    _box(hinge, Vector3(0.0, 0.0, 0.20), Vector3(0.62, 0.09, 0.52),
        stone, "BinLid")
    _box(root, Vector3(0.0, 0.77, -0.292), Vector3(0.24, 0.11, 0.035),
        _mat(Color("#1b2221")), "WasteOpening")
    _box(root, Vector3(0, 0.05, 0), Vector3(0.55, 0.10, 0.55), metal, "BinFoot")
    _add_prop_collision(root, Vector3(0, 0.52, 0), Vector3(0.68, 1.16, 0.68))
    _add_world_interactable(root, Vector3(0.0, 0.92, -0.42),
        "trash_bin", "Мусорный контейнер", "Крышка контейнера закрыта.", hinge)
    return root




func _make_wayfinding_sign(position: Vector3, board_material: Material,
        face_material: Material, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "StreetDirectionSign"
    root.position = position
    add_child(root)
    var post := CylinderMesh.new()
    post.top_radius = 0.055
    post.bottom_radius = 0.075
    post.height = 2.10
    _mesh(root, post, Vector3(0, 1.05, 0), metal, "SignPost")
    _box(root, Vector3(0, 1.63, 0), Vector3(1.05, 0.72, 0.14), board_material, "SignBoard")
    _box(root, Vector3(0, 1.63, -0.085), Vector3(0.90, 0.56, 0.035), face_material, "SignFace")
    _box(root, Vector3(0, 1.80, -0.11), Vector3(0.54, 0.045, 0.02), board_material, "SignLine")
    _box(root, Vector3(-0.12, 1.65, -0.11), Vector3(0.42, 0.035, 0.02), board_material, "SignLine")
    _add_prop_collision(root, Vector3(0, 0.92, 0), Vector3(1.12, 1.92, 0.28))

func _make_camera() -> void:
    camera = Camera3D.new()
    camera.name = "WorldCamera"
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = CAMERA_SIZE
    camera.near = 0.1
    camera.far = MOBILE_VIEW_DISTANCE
    add_child(camera)
    camera.current = true
    _update_camera(1.0)

func _update_camera(delta: float) -> void:
    if camera == null or player == null:
        return
    if player.moving:
        camera_idle_time = 0.0
        var desired_anchor := -0.30 if player.facing_backward else 0.40
        camera_anchor_offset = lerpf(camera_anchor_offset, desired_anchor,
            1.0 - exp(-delta / CAMERA_FOLLOW_TIME))
    else:
        camera_idle_time += delta
        if camera_idle_time >= 3.0:
            camera_anchor_offset = lerpf(camera_anchor_offset, 0.0,
                1.0 - exp(-delta / CAMERA_FOLLOW_TIME))

    var horizontal_offset := Vector3(CAMERA_OFFSET.x, 0.0, CAMERA_OFFSET.z)
    horizontal_offset = horizontal_offset.rotated(Vector3.UP, -camera_yaw)
    var offset := Vector3(horizontal_offset.x,
        CAMERA_HORIZONTAL_DISTANCE * tan(deg_to_rad(camera_pitch_degrees)),
        horizontal_offset.z)
    var effective_pitch: float = 35.0 if player.moving and player.facing_backward else camera_pitch_degrees
    var desired_camera_height: float = CAMERA_HORIZONTAL_DISTANCE * tan(deg_to_rad(effective_pitch)) + camera_height_offset
    if camera_height_current < 0.0:
        camera_height_current = desired_camera_height
    else:
        camera_height_current = lerpf(
            camera_height_current,
            desired_camera_height,
            1.0 - exp(-delta * 7.0)
        )
    offset.y = camera_height_current

    var perspective_amount: float = clampf(camera_perspective_strength / 100.0, 0.0, 1.0)
    if perspective_amount <= 0.001:
        camera.projection = Camera3D.PROJECTION_ORTHOGONAL
        camera.size = CAMERA_SIZE
    else:
        var base_fov: float = rad_to_deg(2.0 * atan(
            (CAMERA_SIZE * 0.5) / maxf(offset.length(), 0.01)
        ))
        var perspective_fov: float = minf(70.0, base_fov + 24.0 * perspective_amount)
        var distance_scale: float = tan(deg_to_rad(base_fov * 0.5)) / maxf(
            tan(deg_to_rad(perspective_fov * 0.5)), 0.001
        )
        offset *= distance_scale
        camera.projection = Camera3D.PROJECTION_PERSPECTIVE
        camera.fov = perspective_fov


    var base_target: Vector3 = player.global_position + Vector3(0.0, 0.8, 0.0)
    camera.look_at(base_target, Vector3.UP)
    var screen_up := camera.global_transform.basis.y.normalized()
    var target: Vector3 = base_target + screen_up * camera_anchor_offset * CAMERA_SIZE
    var desired_position: Vector3 = target + offset
    camera.global_position = camera.global_position.lerp(
        desired_position, 1.0 - exp(-5.5 * delta)
    )
    camera.look_at(target, Vector3.UP)

func _update_sun_shadow_transform() -> void:
    if sun == null:
        return
    var angle := (world_time - 6.0) / 24.0 * TAU
    var elevation: float = sin(angle)
    sun.rotation_degrees = Vector3(-65.0 * elevation, -35.0 + cos(angle) * 70.0, 0)


func _update_sun(delta: float) -> void:
    var angle := (world_time - 6.0) / 24.0 * TAU
    var elevation: float = sin(angle)

    # Fade daylight over the horizon instead of leaving a constant bright sky
    # and ambient fill after the direct sun has disappeared.
    var daylight: float = clampf((elevation + 0.12) / 0.52, 0.0, 1.0)
    daylight = daylight * daylight * (3.0 - 2.0 * daylight)
    daylight_level = daylight
    var twilight: float = 1.0 - clampf(absf(elevation) / 0.48, 0.0, 1.0)
    var night: float = 1.0 - daylight
    player.set_world_illumination(daylight)

    var day_top := Color("#466d8b")
    var dusk_top := Color("#263553")
    var night_top := Color("#080f20")
    var day_horizon := Color("#c9a18a")
    var dusk_horizon := Color("#c17862")
    var night_horizon := Color("#172137")
    var day_ground := Color("#29362c")
    var dusk_ground := Color("#2a1d25")
    var night_ground := Color("#080d16")
    var day_ground_horizon := Color("#566c57")
    var dusk_ground_horizon := Color("#624050")
    var night_ground_horizon := Color("#121e25")

    # Ambient color and energy can change smoothly every frame without
    # requiring the sky's reflection/radiance cubemap to be regenerated.
    world_environment.ambient_light_color = Color("#182237").lerp(Color("#66504c"), twilight).lerp(Color("#b2c1ad"), daylight)
    world_environment.ambient_light_energy = lerpf(0.08, 0.68, daylight)

    # Update the visible sky and its low-resolution radiance map once per
    # second. The sun itself is excluded from sky rendering above.
    sky_update_accumulator += delta
    if sky_update_accumulator >= 1.0:
        sky_update_accumulator = fmod(sky_update_accumulator, 1.0)
        sky_material.set_shader_parameter(
            "sky_top_color",
            night_top.lerp(dusk_top, twilight).lerp(day_top, daylight)
        )
        sky_material.set_shader_parameter(
            "sky_horizon_color",
            night_horizon.lerp(dusk_horizon, twilight).lerp(day_horizon, daylight)
        )
        sky_material.set_shader_parameter(
            "ground_bottom_color",
            night_ground.lerp(dusk_ground, twilight).lerp(day_ground, daylight)
        )
        sky_material.set_shader_parameter(
            "ground_horizon_color",
            night_ground_horizon.lerp(dusk_ground_horizon, twilight).lerp(day_ground_horizon, daylight)
        )
        sky_material.set_shader_parameter("sky_energy_multiplier", lerpf(0.24, 1.0, daylight))
        sky_material.set_shader_parameter("ground_energy_multiplier", lerpf(0.16, 1.0, daylight))
        sky_material.set_shader_parameter("skyline_night", night)
    world_environment.tonemap_exposure = lerpf(0.76, 1.0, daylight)
    world_environment.adjustment_saturation = lerpf(0.84, 1.08, daylight)

    sun.light_color = Color("#9ab7e8").lerp(Color("#e98d68"), twilight).lerp(Color("#fff0d0"), daylight)
    sun.light_energy = 1.35 * daylight
    sun.shadow_enabled = daylight > 0.035

    # Every lamp's glass is driven by the shared night-emission material below,
    # so all 224 lanterns visibly switch on together. Real OmniLights are limited
    # to the nearest twenty to keep the mobile renderer inside its light budget.
    var ranked_lamps: Array[Dictionary] = []
    for lamp in lamps:
        ranked_lamps.append({
            "light": lamp,
            "distance": lamp.global_position.distance_to(player.global_position)
        })
    ranked_lamps.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        return float(a["distance"]) < float(b["distance"])
    )
    for lamp_index in range(ranked_lamps.size()):
        var lamp: OmniLight3D = ranked_lamps[lamp_index]["light"] as OmniLight3D
        lamp.light_energy = 1.65 * night if lamp_index < LAMP_LOCAL_LIGHT_BUDGET else 0.0

    var accent_distances: Array[float] = []
    for light in accent_lights:
        accent_distances.append(light.global_position.distance_to(player.global_position))
    accent_distances.sort()
    var active_accent_distance := 0.0
    if not accent_distances.is_empty():
        active_accent_distance = accent_distances[mini(2, accent_distances.size() - 1)]
    for light in accent_lights:
        var distance_to_player: float = light.global_position.distance_to(player.global_position)
        var source_energy: float = float(light.get_meta("night_energy", 0.0))
        light.light_energy = source_energy * night if distance_to_player <= active_accent_distance + 0.01 else 0.0
    if lamp_glow_material != null:
        lamp_glow_material.emission_energy_multiplier = night * 3.8
    if streetlamp_pool_material != null:
        streetlamp_pool_material.set_shader_parameter("night_amount", night)
    for window_material in window_glow_materials:
        window_material.emission_energy_multiplier = lerpf(0.10, 2.8, night)
    for sign_material in sign_glow_materials:
        sign_material.emission_energy_multiplier = lerpf(0.10, 3.0, night)

    _update_traffic_signals(delta, night)
    _update_player_local_light()

func _update_player_local_light() -> void:
    if player == null:
        return
    var best_energy := 0.0
    var best_color := Color("#ffffff")

    for lamp in lamps:
        if lamp.light_energy <= 0.01:
            continue
        var distance_to_player: float = lamp.global_position.distance_to(player.global_position)
        var influence: float = clampf(1.0 - distance_to_player / maxf(0.1, lamp.omni_range), 0.0, 1.0)
        var strength: float = lamp.light_energy * influence * influence
        if strength > best_energy:
            best_energy = strength
            best_color = lamp.light_color

    for light in accent_lights:
        if light.light_energy <= 0.01:
            continue
        var distance_to_player: float = light.global_position.distance_to(player.global_position)
        var influence: float = clampf(1.0 - distance_to_player / maxf(0.1, light.omni_range), 0.0, 1.0)
        var strength: float = light.light_energy * influence * influence
        if strength > best_energy:
            best_energy = strength
            best_color = light.light_color

    for group in traffic_signal_groups:
        var signal_light: OmniLight3D = group["point_light"]
        if signal_light.light_energy <= 0.01:
            continue
        var distance_to_player: float = signal_light.global_position.distance_to(player.global_position)
        var influence: float = clampf(1.0 - distance_to_player / maxf(0.1, signal_light.omni_range), 0.0, 1.0)
        var strength: float = signal_light.light_energy * influence * influence
        if strength > best_energy:
            best_energy = strength
            best_color = signal_light.light_color

    player.set_local_light(best_color, clampf(best_energy * 1.25, 0.0, 1.8))


func _update_traffic_signals(delta: float, night: float) -> void:
    if traffic_signal_groups.is_empty():
        return
    traffic_signal_clock = fposmod(traffic_signal_clock + delta, 18.0)

    var distances: Array[float] = []
    for group in traffic_signal_groups:
        var signal_position: Vector3 = group["position"]
        distances.append(signal_position.distance_to(player.global_position))
    distances.sort()
    var active_distance := 0.0
    if not distances.is_empty():
        active_distance = distances[mini(1, distances.size() - 1)]

    for group in traffic_signal_groups:
        var phase: float = fposmod(
            traffic_signal_clock + float(group["phase_offset"]), 18.0
        )
        var green_on: bool = phase < 7.0
        var amber_on: bool = phase >= 7.0 and phase < 9.0
        var red_on: bool = phase >= 9.0

        var red_material: StandardMaterial3D = group["red_material"]
        var amber_material: StandardMaterial3D = group["amber_material"]
        var green_material: StandardMaterial3D = group["green_material"]
        red_material.emission_energy_multiplier = 3.4 if red_on else 0.10
        amber_material.emission_energy_multiplier = 3.4 if amber_on else 0.10
        green_material.emission_energy_multiplier = 3.4 if green_on else 0.10

        var point_light: OmniLight3D = group["point_light"]
        var signal_position: Vector3 = group["position"]
        var is_near: bool = signal_position.distance_to(player.global_position) <= active_distance + 0.01
        if is_near:
            point_light.light_color = (
                Color("#48f08a") if green_on
                else Color("#ffb52f") if amber_on
                else Color("#ff3434")
            )
            point_light.light_energy = 0.72 * maxf(night, 0.28)
        else:
            point_light.light_energy = 0.0

func _box(parent: Node3D, pos: Vector3, size: Vector3, material: Material, node_name := "Box") -> MeshInstance3D:
    if _unit_box_mesh == null:
        _unit_box_mesh = BoxMesh.new()
        _unit_box_mesh.size = Vector3.ONE
    var instance := _mesh(parent, _unit_box_mesh, pos, material, node_name)
    instance.scale = size
    return instance

func _primitive_mesh_cache_key(mesh: Mesh) -> String:
    var parts: Array[String] = [mesh.get_class()]
    for property in mesh.get_property_list():
        var property_name: String = String(property["name"])
        if property_name in ["resource_name", "resource_local_to_scene", "material"]:
            continue
        if (int(property["usage"]) & PROPERTY_USAGE_STORAGE) == 0:
            continue
        parts.append(property_name + "=" + str(mesh.get(property_name)))
    return "shape::" + "|".join(parts)

func _preserve_lod_critical_mesh(instance: MeshInstance3D, group_name: String) -> void:
    instance.set_meta("preserve_runtime", true)
    instance.add_to_group(group_name)


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, node_name: String) -> MeshInstance3D:
    # Canonicalize only parameterized PrimitiveMesh resources. Custom ArrayMesh
    # geometry (e.g. dimension-specific gable end walls) must remain distinct.
    if mesh is PrimitiveMesh:
        var cache_key: String = _primitive_mesh_cache_key(mesh)
        var cached_mesh: Mesh = _primitive_mesh_cache.get(cache_key) as Mesh
        if cached_mesh == null:
            _primitive_mesh_cache[cache_key] = mesh
        else:
            mesh = cached_mesh

    var instance := MeshInstance3D.new()
    instance.name = node_name
    instance.mesh = mesh
    instance.layers = 1
    instance.position = pos
    instance.material_override = material
    instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    parent.add_child(instance)
    _static_mesh_instances.append(instance)
    return instance

func _load_surface_textures() -> void:
    var atlas_texture := load("res://assets/textures/world_surface_atlas.png") as Texture2D
    if atlas_texture == null:
        push_warning("World surface atlas not found; using procedural fallback materials.")
        _create_generated_surface_textures()
        return
    var atlas_image: Image = atlas_texture.get_image()
    if atlas_image == null or atlas_image.get_width() < 128 or atlas_image.get_height() < 128:
        push_warning("World surface atlas has invalid dimensions.")
        _create_generated_surface_textures()
        return

    # Atlas quadrants: plaster / terracotta roof / grass / grey paving.
    # The previous mapping used red roof tiles as asphalt and grey paving as roofs.
    _create_surface_texture(atlas_image, Rect2i(0, 0, 64, 64), "plaster", 0.48)
    _create_surface_texture(atlas_image, Rect2i(64, 0, 64, 64), "terracotta", 0.82)
    _create_surface_texture(atlas_image, Rect2i(0, 64, 64, 64), "grass", 0.68)
    _create_surface_texture(atlas_image, Rect2i(64, 64, 64, 64), "paving", 0.42)
    _create_generated_surface_textures()

func _create_surface_texture(atlas_image: Image, region: Rect2i,
        texture_name: String, bump_scale: float) -> void:
    _store_surface_image(atlas_image.get_region(region), texture_name, bump_scale)


func _store_surface_image(tile: Image, texture_name: String, bump_scale: float) -> void:
    tile.generate_mipmaps()
    surface_textures[texture_name] = ImageTexture.create_from_image(tile)
    var bump := tile.duplicate()
    bump.convert(Image.FORMAT_L8)
    bump.bump_map_to_normal_map(bump_scale)
    bump.generate_mipmaps()
    surface_normal_textures[texture_name] = ImageTexture.create_from_image(bump)


func _create_generated_surface_textures() -> void:
    # Seamless lime plaster with subtle, repeating pigment variation.
    var plaster := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    for y in range(64):
        for x in range(64):
            var xf := float(x) * TAU / 64.0
            var yf := float(y) * TAU / 64.0
            var grain := sin(xf * 7.0 + yf * 3.0) * 0.025
            grain += cos(xf * 11.0 - yf * 5.0) * 0.016
            grain += sin(xf * 17.0 + yf * 13.0) * 0.008
            var value := clampf(0.78 + grain, 0.70, 0.86)
            plaster.set_pixel(x, y, Color(value, value * 0.985, value * 0.95, 1.0))
    _store_surface_image(plaster, "plaster", 0.10)

    # Seamless staggered terracotta roof tiles, with real mortar joints.
    var terracotta := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    for y in range(64):
        var row := floori(float(y) / 16.0)
        var offset := 16 if row % 2 == 1 else 0
        for x in range(64):
            var local_x := posmod(x + offset, 32)
            var local_y := posmod(y, 16)
            var joint := local_x <= 1 or local_x >= 30 or local_y <= 1 or local_y >= 14
            var tile_seed := posmod(row * 7 + floori(float(x) / 32) * 5, 4)
            var colors: Array[Color] = [Color("#844b3a"), Color("#985943"), Color("#a3664b"), Color("#754236")]
            terracotta.set_pixel(x, y, Color("#473a34") if joint else colors[tile_seed])
    _store_surface_image(terracotta, "terracotta", 0.16)

    # Periodic deterministic tiles: asphalt grain, staggered paving slabs and
    # subtle canvas weave. This adds no external assets or runtime draw calls.
    var asphalt := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    for y in range(64):
        for x in range(64):
            var xf := float(x) * TAU / 64.0
            var yf := float(y) * TAU / 64.0
            var grain := sin(xf * 11.0 + yf * 7.0) * 0.035
            grain += cos(xf * 17.0 - yf * 13.0) * 0.022
            grain += sin(xf * 23.0 + yf * 19.0) * 0.012
            var value := clampf(0.62 + grain, 0.48, 0.74)
            asphalt.set_pixel(x, y, Color(value * 0.96, value * 0.98, value * 0.94, 1.0))
    _store_surface_image(asphalt, "asphalt", 0.18)

    var paving := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    for y in range(64):
        var row := floori(float(y) / 16.0)
        var row_offset := 8 if row % 2 == 1 else 0
        for x in range(64):
            var shifted_x := posmod(x + row_offset, 64)
            var column := floori(float(shifted_x) / 16.0)
            var local_x := posmod(shifted_x, 16)
            var local_y := posmod(y, 16)
            var joint := local_x <= 1 or local_x >= 14 or local_y <= 1 or local_y >= 14
            var variation := sin(float(x) * TAU / 64.0 * 9.0 + float(y) * TAU / 64.0 * 5.0) * 0.025
            var tone := 0.68 + float(posmod(row * 7 + column * 11, 5)) * 0.025 + variation
            var pixel := Color(0.27, 0.27, 0.25, 1.0) if joint else Color(tone, tone * 0.98, tone * 0.93, 1.0)
            paving.set_pixel(x, y, pixel)
    _store_surface_image(paving, "paving", 0.34)

    var fabric := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    for y in range(64):
        for x in range(64):
            var weave := sin(float(x) * TAU / 4.0) * 0.025
            weave += cos(float(y) * TAU / 4.0) * 0.025
            weave += sin(float(x + y) * TAU / 16.0) * 0.012
            var value := clampf(0.82 + weave, 0.72, 0.92)
            fabric.set_pixel(x, y, Color(value, value, value, 1.0))
    _store_surface_image(fabric, "fabric", 0.10)

    var brick := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    for y in range(64):
        for x in range(64):
            var row := floori(float(y) / 8.0)
            var offset := 16 if row % 2 == 1 else 0
            var local_x := posmod(x + offset, 32)
            var local_y := posmod(y, 8)
            var mortar := local_y <= 1 or local_x <= 1
            var base := Color("#9a6650") if posmod(row + floori(float(x) / 32), 2) == 0 else Color("#ad775b")
            brick.set_pixel(x, y, Color("#d2c1ad") if mortar else base)
    _store_surface_image(brick, "brick", 0.22)

func _apply_surface_texture(material: StandardMaterial3D, texture_name: String) -> void:
    if not surface_textures.has(texture_name):
        return
    material.albedo_texture = surface_textures[texture_name] as Texture2D
    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
    material.texture_repeat = true
    material.uv1_triplanar = true
    material.uv1_world_triplanar = true
    material.uv1_triplanar_sharpness = 12.0
    match texture_name:
        "asphalt":
            material.uv1_scale = Vector3(0.44, 0.44, 0.44)
        "paving":
            material.uv1_scale = Vector3(0.52, 0.52, 0.52)
        "terracotta":
            material.uv1_scale = Vector3(0.78, 0.78, 0.78)
        "plaster":
            material.uv1_scale = Vector3(0.64, 0.64, 0.64)
        "fabric":
            material.uv1_scale = Vector3(0.58, 0.58, 0.58)
        "brick":
            material.uv1_scale = Vector3(0.76, 0.76, 0.76)
        _:
            material.uv1_scale = Vector3(0.42, 0.42, 0.42)
    if surface_normal_textures.has(texture_name):
        material.normal_enabled = true
        material.normal_texture = surface_normal_textures[texture_name] as Texture2D
        material.normal_scale = 0.18 if texture_name == "asphalt" else 0.24

func _create_pixel_art_texture() -> void:
    # A tiny seamless ordered-dither tile gives every procedural surface a
    # restrained, nearest-filtered pixel texture without adding image assets.
    var bayer := [
        [0, 48, 12, 60, 3, 51, 15, 63],
        [32, 16, 44, 28, 35, 19, 47, 31],
        [8, 56, 4, 52, 11, 59, 7, 55],
        [40, 24, 36, 20, 43, 27, 39, 23],
        [2, 50, 14, 62, 1, 49, 13, 61],
        [34, 18, 46, 30, 33, 17, 45, 29],
        [10, 58, 6, 54, 9, 57, 5, 53],
        [42, 26, 38, 22, 41, 25, 37, 21]
    ]
    var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
    for y in range(8):
        for x in range(8):
            # Expand each Bayer cell into a 2x2 block. The stronger four-tone
            # ramp reads as deliberate pixel-art dithering, not fine grey noise.
            var source_x: int = x >> 1
            var source_y: int = y >> 1
            var threshold: float = float(bayer[source_y][source_x]) / 63.0
            var shade: float = 0.76 + 0.24 * threshold
            image.set_pixel(x, y, Color(shade, shade, shade, 1.0))
    pixel_art_texture = ImageTexture.create_from_image(image)

func _mat(color: Color, roughness := 0.9, metallic := 0.0) -> StandardMaterial3D:
    var key: String = "%s|%.3f|%.3f" % [color.to_html(true), roughness, metallic]
    if _material_cache.has(key):
        return _material_cache[key] as StandardMaterial3D

    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = roughness
    material.metallic = metallic
    material.albedo_texture = pixel_art_texture
    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
    material.texture_repeat = true
    material.uv1_scale = Vector3(2.0, 2.0, 2.0)
    material.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
    material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
    material.rim_enabled = true
    material.rim = 0.10
    material.rim_tint = 0.18
    _material_cache[key] = material
    return material


func _roof_surface_mat(color: Color) -> StandardMaterial3D:
    var key := "roof_uv|%s" % color.to_html(true)
    if _surface_material_cache.has(key):
        return _surface_material_cache[key] as StandardMaterial3D
    var material := _mat(color, 0.88) as StandardMaterial3D
    material.albedo_texture = surface_textures.get("terracotta") as Texture2D
    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
    material.texture_repeat = true
    material.uv1_triplanar = true
    material.uv1_world_triplanar = true
    material.uv1_triplanar_sharpness = 10.0
    material.uv1_scale = Vector3(0.78, 0.78, 0.78)
    _surface_material_cache[key] = material
    return material


func _surface_mat(color: Color, roughness: float, texture_name: String,
        metallic: float = 0.0) -> StandardMaterial3D:
    var key := "%s|%.3f|%.3f|%s" % [color.to_html(true), roughness, metallic, texture_name]
    if _surface_material_cache.has(key):
        return _surface_material_cache[key] as StandardMaterial3D
    var material := _mat(color, roughness, metallic).duplicate() as StandardMaterial3D
    _apply_surface_texture(material, texture_name)
    _surface_material_cache[key] = material
    return material

func _mesh_triangle_count(source_mesh: Mesh) -> int:
    var triangle_count := 0
    for surface_index in source_mesh.get_surface_count():
        var arrays: Array = source_mesh.surface_get_arrays(surface_index)
        if arrays.is_empty():
            continue
        var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
        if not indices.is_empty():
            triangle_count += int(indices.size() / 3)
        else:
            var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            triangle_count += int(vertices.size() / 3)
    return triangle_count


func _mesh_with_generated_lods(source_mesh: Mesh) -> Mesh:
    var cache_key: int = source_mesh.get_instance_id()
    if _lod_mesh_cache.has(cache_key):
        return _lod_mesh_cache[cache_key] as Mesh

    # Count indices/vertices directly; get_faces() allocates a second, flattened
    # vertex array for every one of the 1,899 merged city meshes.
    var source_triangles: int = _mesh_triangle_count(source_mesh)
    # Simplifying small merged chunks costs more CPU than the saved triangles.
    # Keep LOD for medium/large geometry; the startup pass also has a hard cap.
    if source_triangles < 512:
        _lod_mesh_cache[cache_key] = source_mesh
        return source_mesh

    var import_mesh := ImporterMesh.new()
    for surface_index in source_mesh.get_surface_count():
        import_mesh.add_surface(
            Mesh.PRIMITIVE_TRIANGLES,
            source_mesh.surface_get_arrays(surface_index),
            [],
            {},
            source_mesh.surface_get_material(surface_index)
        )
    import_mesh.generate_lods(25.0, 60.0, [])

    var generated_levels := 0
    var reduced_triangles := 0
    for surface_index in import_mesh.get_surface_count():
        var surface_lod_count: int = import_mesh.get_surface_lod_count(surface_index)
        generated_levels += surface_lod_count
        if surface_lod_count > 0:
            var lowest_lod := import_mesh.get_surface_lod_indices(
                surface_index, surface_lod_count - 1
            )
            reduced_triangles += int(lowest_lod.size() / 3)

    if generated_levels == 0:
        _lod_mesh_cache[cache_key] = source_mesh
        return source_mesh

    var lod_mesh: Mesh = import_mesh.get_mesh()
    _lod_mesh_cache[cache_key] = lod_mesh
    _lod_generated_meshes += 1
    _lod_generated_levels += generated_levels
    _lod_source_triangles += source_triangles
    _lod_reduced_triangles += reduced_triangles
    return lod_mesh


func _chunk_distance_to_player(group: Dictionary) -> float:
    var origin: Vector3 = group["origin"]
    var half_extent: float = STATIC_CHUNK_SIZE * 0.5
    var dx: float = maxf(absf(player.global_position.x - origin.x) - half_extent, 0.0)
    var dz: float = maxf(absf(player.global_position.z - origin.z) - half_extent, 0.0)
    return Vector2(dx, dz).length()


func _merge_static_group(key: String, group: Dictionary, generate_lod: bool = true) -> void:
    var builder := SurfaceTool.new()
    builder.begin(Mesh.PRIMITIVE_TRIANGLES)
    var material: Material = group["material"]
    builder.set_material(material)
    var origin: Vector3 = group["origin"]
    var inverse_origin := Transform3D(Basis(), origin).affine_inverse()
    var source_instances: Array = group["instances"]

    for instance in source_instances:
        if not is_instance_valid(instance) or instance.mesh == null:
            continue
        var source_mesh: Mesh = instance.mesh
        var local_transform: Transform3D = inverse_origin * instance.global_transform
        for surface_index in source_mesh.get_surface_count():
            builder.append_from(source_mesh, surface_index, local_transform)
        instance.queue_free()

    var merged_mesh: ArrayMesh = builder.commit()
    if merged_mesh == null or merged_mesh.get_surface_count() == 0:
        return
    var optimized_mesh: Mesh = _mesh_with_generated_lods(merged_mesh) if generate_lod else merged_mesh
    var batch := MeshInstance3D.new()
    batch.name = "StaticMergedBatch_%s" % key
    batch.mesh = optimized_mesh
    batch.layers = 1
    batch.add_to_group("static_merged_batch")
    batch.material_override = material
    batch.set_meta("background_lod_deferred", not generate_lod)
    batch.position = origin
    # Static building, tree and prop silhouettes must cast the directional shadows.
    batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    batch.visibility_range_end = 0.0
    batch.visibility_range_end_margin = 0.0
    batch.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
    batch.lod_bias = 0.75
    batch.set_meta("static_shadow_batch", true)
    add_child(batch)
    _static_batch_count += 1
    _static_shadow_batch_count += 1


func _combine_static_geometry() -> Dictionary:
    _static_merge_started_usec = Time.get_ticks_usec()
    _static_batch_count = 0
    _static_shadow_batch_count = 0
    var groups: Dictionary = {}
    var processed_meshes := 0
    var total_meshes: int = _static_mesh_instances.size()

    # Collect references cheaply first. Only the near-field chunks are merged
    # before the player is released; distant chunks are finished in the background.
    for instance in _static_mesh_instances:
        if not is_instance_valid(instance) or instance.mesh == null:
            continue
        if instance.has_meta("preserve_runtime") and bool(instance.get_meta("preserve_runtime")):
            continue
        var material: Material = instance.material_override
        if material == null:
            continue

        var chunk_x: int = floori(instance.global_position.x / STATIC_CHUNK_SIZE)
        var chunk_z: int = floori(instance.global_position.z / STATIC_CHUNK_SIZE)
        var key: String = "%d:%d:%d" % [material.get_instance_id(), chunk_x, chunk_z]
        var origin := Vector3(
            float(chunk_x) * STATIC_CHUNK_SIZE + STATIC_CHUNK_SIZE * 0.5,
            0.0,
            float(chunk_z) * STATIC_CHUNK_SIZE + STATIC_CHUNK_SIZE * 0.5
        )
        if not groups.has(key):
            groups[key] = {
                "instances": [],
                "origin": origin,
                "material": material
            }
        var group: Dictionary = groups[key]
        var instances: Array = group["instances"]
        instances.append(instance)
        group["instances"] = instances
        processed_meshes += 1
        if processed_meshes % 1024 == 0:
            await get_tree().process_frame

    _static_mesh_instances.clear()
    _static_merge_total_groups = groups.size()
    var sorted_groups: Array = []
    for group_key in groups.keys():
        var group: Dictionary = groups[group_key]
        sorted_groups.append({
            "key": String(group_key),
            "distance": _chunk_distance_to_player(group)
        })
    sorted_groups.sort_custom(func(a, b): return float(a["distance"]) < float(b["distance"]))

    var remaining_groups: Dictionary = {}
    var initial_group_count := 0
    for entry in sorted_groups:
        var group_key: String = String(entry["key"])
        var group: Dictionary = groups[group_key]
        if float(entry["distance"]) <= STATIC_INITIAL_RADIUS:
            # Spend the startup simplification budget only on the nearest
            # substantial batches. Remaining meshes keep their complete geometry.
            var generate_initial_lod: bool = _lod_generated_meshes < STATIC_INITIAL_LOD_BUDGET
            _merge_static_group(group_key, group, generate_initial_lod)
            initial_group_count += 1
            if initial_group_count % 8 == 0:
                _set_loading_progress("Подготовка ближайших кварталов...", 0.95)
                await get_tree().process_frame
        else:
            remaining_groups[group_key] = group

    _static_initial_batch_count = _static_batch_count
    print("STATIC_INITIAL_READY batches=%d total_groups=%d remaining_groups=%d source_meshes=%d lod_meshes=%d lod_budget=%d" % [
        _static_initial_batch_count, _static_merge_total_groups, remaining_groups.size(), total_meshes,
        _lod_generated_meshes, STATIC_INITIAL_LOD_BUDGET
    ])
    _record_diagnostic_event("STATIC_INITIAL_READY", {
        "batches": _static_initial_batch_count, "total_groups": _static_merge_total_groups,
        "remaining_groups": remaining_groups.size(), "source_meshes": total_meshes,
        "lod_meshes": _lod_generated_meshes, "lod_budget": STATIC_INITIAL_LOD_BUDGET
    })
    if remaining_groups.is_empty():
        _static_merge_complete = true
    return remaining_groups


func _finish_remaining_static_geometry(remaining_groups: Dictionary) -> void:
    var sorted_groups: Array = []
    for group_key in remaining_groups.keys():
        var group: Dictionary = remaining_groups[group_key]
        sorted_groups.append({
            "key": String(group_key),
            "distance": _chunk_distance_to_player(group)
        })
    sorted_groups.sort_custom(func(a, b): return float(a["distance"]) < float(b["distance"]))

    var completed := 0
    for entry in sorted_groups:
        var group_key: String = String(entry["key"])
        # Distant groups are outside the playable view when startup ends.
        # Merge their surfaces without synchronous LOD simplification; that
        # avoids a long CPU/GPU hitch while preserving every world object.
        _merge_static_group(group_key, remaining_groups[group_key], false)
        completed += 1
        if completed % 2 == 0:
            await get_tree().process_frame

    _static_merge_complete = true
    var elapsed: float = float(Time.get_ticks_usec() - _static_merge_started_usec) / 1000000.0
    print("STATIC_MERGE_COMPLETE batches=%d shadow_batches=%d lod_meshes=%d lod_levels=%d seconds=%.2f" % [
        _static_batch_count, _static_shadow_batch_count, _lod_generated_meshes,
        _lod_generated_levels, elapsed
    ])
    _record_diagnostic_event("STATIC_MERGE_COMPLETE", {
        "batches": _static_batch_count, "shadow_batches": _static_shadow_batch_count,
        "lod_meshes": _lod_generated_meshes, "lod_levels": _lod_generated_levels,
        "seconds": elapsed
    })
