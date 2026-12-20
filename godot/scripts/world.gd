class_name WorldController
extends Node3D

const HOUSE_MESH_FACTORY = preload("res://scripts/house_mesh_factory.gd")
const WorldChunkStreamerScript = preload("res://scripts/world_chunk_streamer.gd")
const WorldChunkBuilderScript = preload("res://scripts/world_chunk_builder.gd")
const WorldGenerationContextScript = preload("res://scripts/world_generation_context.gd")
const WorldGenerationPlanScript = preload("res://scripts/world_generation_plan.gd")
const TerrainBuilderScript = preload("res://scripts/terrain_builder.gd")
const CityBlockBuilderScript = preload("res://scripts/city_block_builder.gd")
const BuildingFactoryScript = preload("res://scripts/building_factory.gd")
const VegetationBuilderScript = preload("res://scripts/vegetation_builder.gd")
const StreetFurnitureBuilderScript = preload("res://scripts/street_furniture_builder.gd")
const StreetLightingBuilderScript = preload("res://scripts/street_lighting_builder.gd")
const GRAPHICS_SETTINGS_PATH := "user://izorpia_settings.cfg"
const CITY_LIMIT := 148.0
const DEFAULT_VISIBILITY_DISTANCE := 160.0
const MIN_VISIBILITY_DISTANCE := 80.0
const MAX_VISIBILITY_DISTANCE := 240.0
const VISIBILITY_DISTANCE_STEP := 10.0
const DISTANT_SKYLINE_RADIUS_FACTOR := 0.95
const DISTANT_SKYLINE_BASE_RADIUS := 42.0
const FLASHLIGHT_UPWARD_ADJUSTMENT := deg_to_rad(6.0)
const PLAYER_SPAWN_POSITION := Vector3(18.0, 1.15, 18.0)
const CITY_LANES := [-126.0, -90.0, -54.0, -18.0, 18.0, 54.0, 90.0, 126.0]
const LOT_CENTERS := [-108.0, -72.0, -36.0, 0.0, 36.0, 72.0, 108.0]
const WALL_COLORS := [Color("#b59b76"), Color("#bba482"), Color("#a2977b"), Color("#c1b197")]
const ROOF_COLORS := [Color("#713f32"), Color("#4e5b60"), Color("#8a5038"), Color("#555348")]
# Match the old renderer's lower camera elevation while reducing physical distance.

var player: PlayerController
var camera: Camera3D
var visibility_distance := DEFAULT_VISIBILITY_DISTANCE
var camera_rig: WorldCameraRig
var interaction_service: WorldInteractionService
var static_geometry_batcher: StaticGeometryBatcher
var world_chunk_streamer: Node
var sun: DirectionalLight3D
var lamps: Array[OmniLight3D] = []
var traffic_signal_groups: Array[Dictionary] = []
var accent_lights: Array[OmniLight3D] = []
var window_glow_materials: Array[StandardMaterial3D] = []
var sign_glow_materials: Array[StandardMaterial3D] = []
var world_environment: Environment
var sky_material: ShaderMaterial
var lamp_glow_material: StandardMaterial3D
var camera_pitch_degrees: float:
    get:
        return camera_rig.pitch_degrees if is_instance_valid(camera_rig) else 25.0
    set(value):
        if is_instance_valid(camera_rig):
            camera_rig.set_pitch_degrees(value)
var camera_height_offset: float:
    get:
        return camera_rig.height_offset if is_instance_valid(camera_rig) else 0.0
    set(value):
        if is_instance_valid(camera_rig):
            camera_rig.set_height_offset(value)
var camera_perspective_strength: float:
    get:
        return camera_rig.perspective_strength if is_instance_valid(camera_rig) else 20.0
    set(value):
        if is_instance_valid(camera_rig):
            camera_rig.set_perspective_strength(value)
var camera_yaw_steps: float:
    get:
        return camera_rig.yaw_steps if is_instance_valid(camera_rig) else 0.0
var camera_yaw: float:
    get:
        return camera_yaw_steps * PI / 4.0
var _initial_world_time := 9.0
var day_night_cycle: WorldDayNightCycle
var world_time: float:
    get:
        return day_night_cycle.clock_hours if is_instance_valid(day_night_cycle) else _initial_world_time
    set(value):
        if not is_finite(value):
            return
        _initial_world_time = fposmod(value, 24.0)
        if is_instance_valid(day_night_cycle):
            day_night_cycle.set_time_hours(_initial_world_time)
var flashlight_on := false
var shadows_enabled := true
var daylight_level: float:
    get:
        return day_night_cycle.daylight_level if is_instance_valid(day_night_cycle) else 1.0
var glasses_enabled := true
var glasses_blur_current := 0.0
var post_effect_layer: MeshInstance3D
var post_effect_material: ShaderMaterial
var camera_attributes: CameraAttributesPractical
var diagnostics_logger: Node
var distant_city_material: ShaderMaterial
var distant_city_building_count := 0
var distant_skyline_radius := 0.0
var distant_skyline_root: DistantCityPanorama
var _flashlight_pitch_adjustment_ready := false
var _last_flashlight_pitch_position := Vector3.ZERO
var _last_flashlight_pitch_basis := Basis.IDENTITY
var surface_library: WorldSurfaceLibrary
var weather_controller: Node3D
var _surface_lighting_materials: Dictionary:
    get:
        return generation_context.surface_lighting_materials if is_instance_valid(generation_context) else {}
var _surface_receiver_mesh_count: int:
    get:
        return generation_context.surface_receiver_mesh_count if is_instance_valid(generation_context) else 0
var _surface_receiver_profile_errors: int:
    get:
        return generation_context.surface_receiver_profile_errors if is_instance_valid(generation_context) else 0
var _surface_receiver_texture_counts: Dictionary:
    get:
        return generation_context.surface_receiver_texture_counts if is_instance_valid(generation_context) else {}
var tree_detail_mesh_count: int:
    get:
        return generation_context.tree_detail_mesh_count if is_instance_valid(generation_context) else 0
var lamp_bulb_count := 0
var streetlamp_pool_count := 0
var streetlamp_pool_material: ShaderMaterial
var streetlamp_pool_instance: MultiMeshInstance3D
var ground_tile_count: int:
    get:
        return generation_context.ground_tile_count if is_instance_valid(generation_context) else 0

var generation_context: WorldGenerationContext
var terrain_builder: TerrainBuilder
var city_block_builder: CityBlockBuilder
var building_factory: WorldBuildingFactory
var vegetation_builder: VegetationBuilder
var street_furniture_builder: StreetFurnitureBuilder
var street_lighting_builder: StreetLightingBuilder

var _lod_generated_meshes: int:
    get:
        return static_geometry_batcher.lod_generated_meshes if is_instance_valid(static_geometry_batcher) else 0
var _lod_generated_levels: int:
    get:
        return static_geometry_batcher.lod_generated_levels if is_instance_valid(static_geometry_batcher) else 0
var _static_batch_count: int:
    get:
        return static_geometry_batcher.static_batch_count if is_instance_valid(static_geometry_batcher) else 0
var _static_shadow_batch_count: int:
    get:
        return static_geometry_batcher.static_shadow_batch_count if is_instance_valid(static_geometry_batcher) else 0
var _static_initial_batch_count: int:
    get:
        return static_geometry_batcher.initial_batch_count if is_instance_valid(static_geometry_batcher) else 0
var _static_merge_complete: bool:
    get:
        return static_geometry_batcher.merge_complete if is_instance_valid(static_geometry_batcher) else false
var _static_merge_total_groups: int:
    get:
        return static_geometry_batcher.merge_total_groups if is_instance_valid(static_geometry_batcher) else 0
 
var loading_hud: CanvasLayer
var _world_initialized := false
var _load_started_usec := 0

func _load_graphics_settings() -> void:
    var config := ConfigFile.new()
    var load_error: Error = config.load(GRAPHICS_SETTINGS_PATH)
    if load_error == OK:
        shadows_enabled = bool(config.get_value("graphics", "shadows_enabled", true))
    elif load_error != ERR_FILE_NOT_FOUND:
        push_warning("Could not load graphics settings (error %d)." % load_error)


func _save_graphics_settings() -> void:
    var config := ConfigFile.new()
    var load_error: Error = config.load(GRAPHICS_SETTINGS_PATH)
    if load_error != OK and load_error != ERR_FILE_NOT_FOUND:
        push_warning("Could not read existing graphics settings before saving (error %d)." % load_error)
        return
    config.set_value("graphics", "shadows_enabled", shadows_enabled)
    var save_error: Error = config.save(GRAPHICS_SETTINGS_PATH)
    if save_error != OK:
        push_warning("Could not save graphics settings (error %d)." % save_error)


func set_shadows_enabled(enabled: bool) -> void:
    shadows_enabled = enabled
    if is_instance_valid(day_night_cycle):
        day_night_cycle.set_shadows_enabled(enabled)
    elif is_instance_valid(sun):
        sun.shadow_enabled = enabled
    _save_graphics_settings()


func _ready() -> void:
    _load_started_usec = Time.get_ticks_usec()
    _load_graphics_settings()
    diagnostics_logger = (load("res://scripts/diagnostics.gd") as Script).new()
    diagnostics_logger.name = "DiagnosticsLogger"
    add_child(diagnostics_logger)
    diagnostics_logger.call("start_session", self)
    # Keep textured facades and street details readable at mobile resolution.
    # A 6 px threshold selected simplified meshes too early on this camera.
    get_viewport().mesh_lod_threshold = 2.0
    player = get_node("Player")
    player.set_physics_process(false)

    loading_hud = (load("res://scripts/hud.gd") as Script).new()
    loading_hud.name = "HUD"
    loading_hud.layer = 2
    add_child(loading_hud)
    loading_hud.call("setup", player, self)

    interaction_service = WorldInteractionService.new()
    interaction_service.name = "WorldInteractionService"
    add_child(interaction_service)
    interaction_service.configure(player)
    interaction_service.interaction_availability_changed.connect(
        Callable(loading_hud, "set_interaction_available")
    )
    interaction_service.interaction_message_requested.connect(
        Callable(loading_hud, "show_interaction_message")
    )

    static_geometry_batcher = StaticGeometryBatcher.new()
    static_geometry_batcher.name = "StaticGeometryBatcher"
    add_child(static_geometry_batcher)
    static_geometry_batcher.configure(player)
    static_geometry_batcher.progress_requested.connect(
        Callable(self, "_set_loading_progress")
    )
    static_geometry_batcher.diagnostic_event_requested.connect(
        Callable(self, "_record_diagnostic_event")
    )
    _set_loading_progress("Подготовка игры...", 0.01)
    await get_tree().process_frame

    _set_loading_progress("Загрузка анимаций персонажа...", 0.04)
    await player.initialize_visuals()
    _record_load_phase("player_visuals", _load_started_usec)

    _set_loading_progress("Подготовка освещения и материалов...", 0.10)
    _make_environment()
    surface_library = WorldSurfaceLibrary.new()
    surface_library.load_textures()
    generation_context = WorldGenerationContextScript.new()
    generation_context.configure(self, surface_library, static_geometry_batcher, interaction_service,
        Callable(self, "_set_loading_progress"))
    terrain_builder = TerrainBuilderScript.new()
    terrain_builder.configure(generation_context)
    building_factory = BuildingFactoryScript.new()
    building_factory.configure(generation_context)
    vegetation_builder = VegetationBuilderScript.new()
    vegetation_builder.configure(generation_context)
    street_furniture_builder = StreetFurnitureBuilderScript.new()
    street_furniture_builder.configure(generation_context)
    street_lighting_builder = StreetLightingBuilderScript.new()
    street_lighting_builder.configure(generation_context)
    city_block_builder = CityBlockBuilderScript.new()
    city_block_builder.configure(generation_context, Callable(self, "_build_city_house_async"), {
        "church": Callable(self, "_build_church"),
        "market": Callable(self, "_build_market"),
        "hospital": Callable(self, "_build_hospital"),
        "parking": Callable(self, "_build_public_parking"),
        "park": Callable(self, "_build_park")
    })
    await get_tree().process_frame

    var phase_started_usec := Time.get_ticks_usec()
    await _make_terrain()
    _record_load_phase("terrain", phase_started_usec)

    phase_started_usec = Time.get_ticks_usec()
    _make_distant_skyline()
    _record_load_phase("distant_skyline", phase_started_usec)

    # Terrain is static and comparatively cheap. Merge it once, while the
    # expensive residential/vegetation/light content is generated only for
    # chunks that the camera can currently see.
    _set_loading_progress("Объединение дорожной сети...", 0.62)
    await static_geometry_batcher.combine_registered_into(self, true)
    static_geometry_batcher.initial_batch_count = static_geometry_batcher.static_batch_count

    _make_camera()
    _create_post_processing()

    var weather_script := load("res://scripts/world_weather_controller.gd") as Script
    weather_controller = weather_script.new() as Node3D
    weather_controller.name = "WorldWeatherController"
    add_child(weather_controller)
    weather_controller.call("configure", player, sun, world_environment, surface_library)

    # No city-wide night glow plane: only actual lamps within the player's
    # activation radius illuminate the street and the character.
    streetlamp_pool_material = null
    streetlamp_pool_instance = null
    streetlamp_pool_count = 0

    lamps = street_lighting_builder.lamps
    accent_lights = building_factory.accent_lights
    window_glow_materials = building_factory.window_glow_materials
    sign_glow_materials = building_factory.sign_glow_materials
    traffic_signal_groups = street_lighting_builder.traffic_signal_groups

    day_night_cycle = WorldDayNightCycle.new()
    day_night_cycle.name = "DayNightCycle"
    add_child(day_night_cycle)
    day_night_cycle.configure(
        player,
        sun,
        world_environment,
        sky_material,
        distant_skyline_root,
        lamps,
        accent_lights,
        window_glow_materials,
        sign_glow_materials,
        lamp_glow_material,
        streetlamp_pool_material,
        traffic_signal_groups,
        _initial_world_time
    )
    day_night_cycle.set_camera(camera)
    day_night_cycle.set_shadows_enabled(shadows_enabled)

    # (0, 0) is occupied by the church's solid hall collision. Start in the
    # center of the open road junction at (18, 1.15, 18).
    player.global_position = PLAYER_SPAWN_POSITION
    player.reset_physics_interpolation()
    player.velocity = Vector3.ZERO
    _update_distant_skyline_visibility()

    _set_loading_progress("Загрузка ближайших кварталов...", 0.72)
    await _start_world_chunk_streaming()
    static_geometry_batcher.merge_complete = true

    # Let Godot register the generated collision shapes before player physics.
    await get_tree().physics_frame
    await get_tree().physics_frame
    player.global_position = PLAYER_SPAWN_POSITION
    player.reset_physics_interpolation()
    player.velocity = Vector3.ZERO

    _world_initialized = true
    player.set_physics_process(true)
    var load_seconds := float(Time.get_ticks_usec() - _load_started_usec) / 1000000.0
    loading_hud.call("finish_loading", load_seconds)
    print("WORLD_READY total_seconds=%.2f initial_batches=%d remaining_groups=0 scene_children=%d" % [
        load_seconds, _static_initial_batch_count, get_child_count()
    ])
    _record_diagnostic_event("WORLD_READY", {
        "load_seconds": load_seconds,
        "initial_batches": _static_initial_batch_count,
        "remaining_groups": 0,
        "scene_children": get_child_count(),
        "source_meshes": static_geometry_batcher.get_registered_mesh_count(),
        "lod_meshes": _lod_generated_meshes,
        "loaded_chunks": world_chunk_streamer.call("get_loaded_chunk_count"),
        "total_chunks": world_chunk_streamer.get("total_chunk_count"),
        "diagnostics_snapshot": get_diagnostics_snapshot()
    })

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
    var road: MeshInstance3D
    for road_candidate_value in get_tree().get_nodes_in_group("surface_road"):
        var road_candidate := road_candidate_value as MeshInstance3D
        if not is_instance_valid(road_candidate):
            continue
        var road_candidate_material := road_candidate.material_override as StandardMaterial3D
        if road_candidate_material != null and String(road_candidate_material.get_meta("light_receiver_texture", "")) == "asphalt":
            road = road_candidate
            break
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
            flashlight_info["fill_range"] = fill.spot_range
            flashlight_info["fill_angle_deg"] = fill.spot_angle
            flashlight_info["fill_specular"] = fill.light_specular
            flashlight_info["fill_mask"] = fill.light_cull_mask

    var active_lamps: int = (
        day_night_cycle.get_active_lamp_count()
        if is_instance_valid(day_night_cycle) else 0
    )
    var nearest_lamp_distance: float = (
        day_night_cycle.get_nearest_lamp_distance()
        if is_instance_valid(day_night_cycle) else -1.0
    )
    if not is_finite(nearest_lamp_distance):
        nearest_lamp_distance = -1.0
    var character_fill: Dictionary = {}
    var player_sprite_state: Dictionary = {}
    if player != null and is_instance_valid(player.local_light_fill):
        character_fill = {
            "visible": player.local_light_fill.visible,
            "energy": player.local_light_fill.light_energy,
            "color": str(player.local_light_fill.light_color),
            "range": player.local_light_fill.omni_range,
            "mask": player.local_light_fill.light_cull_mask
        }
    if player != null and is_instance_valid(player.sprite):
        player_sprite_state = {
            "shaded": player.sprite.shaded,
            "cast_shadow": player.sprite.cast_shadow,
            "double_sided": player.sprite.double_sided,
            "layers": player.sprite.layers,
            "modulate": str(player.sprite.modulate)
        }
    var sun_shadow_enabled := is_instance_valid(sun) and sun.shadow_enabled
    var stream_metrics: Dictionary = {}
    if is_instance_valid(world_chunk_streamer) and world_chunk_streamer.has_method("get_streaming_metrics"):
        stream_metrics = world_chunk_streamer.call("get_streaming_metrics")
    var local_shadowed_lights: int = (
        day_night_cycle.get_active_shadowed_local_light_count()
        if is_instance_valid(day_night_cycle) else 0
    )
    var flashlight_shadow_enabled := (
        player.flashlight.shadow_enabled
        if player != null and is_instance_valid(player.flashlight) else false
    )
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
        "visibility_distance": visibility_distance,
        "flashlight": flashlight_info, "ground_layers": ground_layers,
        "road_layers": road_layers, "ground_diffuse_mode": ground_diffuse,
        "road_diffuse_mode": road_diffuse, "active_street_lamps": active_lamps,
        "nearest_street_lamp_distance": nearest_lamp_distance,
        "character_fill": character_fill,
        "player_sprite": player_sprite_state,
        "sun_shadow_enabled": sun_shadow_enabled,
        "shadows_enabled": shadows_enabled,
        "active_accent_lights": active_accents,
        "total_lamps": day_night_cycle.get_loaded_lamp_count() if is_instance_valid(day_night_cycle) else 0,
        "lamp_bulbs": lamp_bulb_count, "lamp_local_light_budget": WorldDayNightCycle.LAMP_LOCAL_LIGHT_BUDGET,
        "lamp_activate_radius": WorldDayNightCycle.STREET_LAMP_ACTIVATE_RADIUS,
        "lamp_deactivate_radius": WorldDayNightCycle.STREET_LAMP_DEACTIVATE_RADIUS,
        "active_lamp_bulb_glows": day_night_cycle.get_active_lamp_bulb_glow_count() if is_instance_valid(day_night_cycle) else 0,
        "lamp_ground_pools": streetlamp_pool_count,
        "loaded_chunks": int(stream_metrics.get("loaded_chunks", 0)),
        "total_chunks": int(stream_metrics.get("total_chunks", 0)),
        "generation_queue": int(stream_metrics.get("generation_queue", 0)),
        "generation_queue_high_water": int(stream_metrics.get("queue_high_water", 0)),
        "generation_busy": bool(stream_metrics.get("generation_busy", false)),
        "generated_chunks": int(stream_metrics.get("generated_chunks", 0)),
        "last_chunk_generation_ms": float(stream_metrics.get("last_chunk_generation_ms", 0.0)),
        "last_chunk_cache_save_ms": float(stream_metrics.get("last_chunk_cache_save_ms", 0.0)),
        "last_chunk_cache_load_ms": float(stream_metrics.get("last_chunk_cache_load_ms", 0.0)),
        "chunk_cache_failures": int(stream_metrics.get("cache_failures", 0)),
        "local_shadowed_lights": local_shadowed_lights,
        "flashlight_shadow_enabled": flashlight_shadow_enabled,
        "fps": Performance.get_monitor(Performance.TIME_FPS),
        "frame_process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
        "frame_physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
        "draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
        "render_objects": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
        "render_primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
        "static_memory_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
        "total_accent_lights": accent_lights.size(), "static_batches": _static_batch_count,
        "static_shadow_batches": _static_shadow_batch_count,
        "initial_static_batches": _static_initial_batch_count,
        "merge_complete": _static_merge_complete, "merge_total_groups": _static_merge_total_groups,
        "lod_meshes": _lod_generated_meshes, "lod_levels": _lod_generated_levels,
        "interactables": get_tree().get_nodes_in_group("world_interactable").size(),
        "sun_rotation": str(sun.rotation_degrees) if is_instance_valid(sun) else "n/a",
        "sun_shadows": sun.shadow_enabled if is_instance_valid(sun) else false,
        "sun_shadow_distance": sun.directional_shadow_max_distance if is_instance_valid(sun) else -1.0,
        "sun_shadow_mode": sun.directional_shadow_mode if is_instance_valid(sun) else -1,
        "sun_shadow_fade_start": sun.directional_shadow_fade_start if is_instance_valid(sun) else -1.0,
        "sun_shadow_split_1": sun.directional_shadow_split_1 if is_instance_valid(sun) else -1.0,
        "sun_shadow_caster_mask": sun.shadow_caster_mask if is_instance_valid(sun) else 0,
        "sun_light_cull_mask": sun.light_cull_mask if is_instance_valid(sun) else 0,
        "fog_enabled": world_environment.fog_enabled if is_instance_valid(world_environment) else false,
        "distant_city_buildings": distant_city_building_count,
        "distant_skyline_radius": distant_skyline_radius,
        "distant_city_material_ready": is_instance_valid(distant_city_material),
        "ground_tiles": ground_tile_count,
        "boundary_blur_start": float(post_effect_material.get_shader_parameter("depth_blur_start")) if is_instance_valid(post_effect_material) else -1.0,
        "boundary_blur_end": float(post_effect_material.get_shader_parameter("depth_blur_end")) if is_instance_valid(post_effect_material) else -1.0,
        "glasses_blur": glasses_blur_current, "scene_children": get_child_count(),
    }

func _process(delta: float) -> void:
    if not _world_initialized:
        return
    if is_instance_valid(day_night_cycle):
        day_night_cycle.tick(delta)
    if is_instance_valid(camera_rig):
        camera_rig.tick(delta)
    if is_instance_valid(world_chunk_streamer):
        world_chunk_streamer.call("tick", delta)
    _apply_flashlight_pitch_adjustment()
    _update_distant_skyline()
    if is_instance_valid(interaction_service):
        interaction_service.tick(delta)
    _update_post_process_parameters(delta)
    if is_instance_valid(weather_controller):
        weather_controller.call("tick", delta)

func _create_post_processing() -> void:
    var shader := Shader.new()
    shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform float glasses_blur = 0.0;
uniform float glasses_blur_scale = 0.42;
uniform vec3 player_world_position = vec3(0.0);
uniform float glasses_start_distance = 7.0;
uniform float glasses_full_blur_distance = 34.0;
uniform float glasses_max_mix = 0.62;
uniform float depth_blur_start = 48.0;
uniform float depth_blur_end = 75.0;
uniform float boundary_haze_strength = 0.055;
uniform float haze_start_distance = 98.4;
uniform float haze_end_distance = 112.8;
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
    vec4 world_position_h = INV_VIEW_MATRIX * vec4(view_position_xyz, 1.0);
    vec3 world_position = world_position_h.xyz / max(abs(world_position_h.w), 0.000001);
    float view_distance = length(view_position_xyz);
    float player_distance = distance(world_position, player_world_position);
    float depth_valid = step(0.000001, raw_depth);

    // Radial view-space distance keeps the horizon treatment stable across the frame.
    // A shallow mip sample creates conventional soft blur without displaced taps.
    float progressive_depth_blur = smoothstep(
        depth_blur_start,
        depth_blur_end,
        view_distance
    );
    progressive_depth_blur = pow(progressive_depth_blur, 1.0);
    // Glasses OFF uses distance from the player, not from the camera.
    // The character and nearby ground stay sharp; blur ramps up gradually
    // as world geometry gets farther from the player.
    float glasses_field = smoothstep(
        glasses_start_distance,
        glasses_full_blur_distance,
        player_distance
    );
    float glasses_amount = clamp(glasses_blur, 0.0, 1.0) * glasses_blur_scale;
    float distance_blur_mix = progressive_depth_blur * 0.34;
    float glasses_distance_mix = glasses_field * glasses_amount * glasses_max_mix;
    float blur_mix = clamp(max(distance_blur_mix, glasses_distance_mix), 0.0, 0.70);
    blur_mix *= depth_valid;

    vec2 centered = (SCREEN_UV - vec2(0.5)) * 2.0;
    centered.x *= viewport_aspect / 1.77778;
    float radius = length(vec2(centered.x * 1.12, centered.y));
    float night_vignette = smoothstep(0.48, 1.22, radius) * night_amount * 0.88;

    // Sample the screen's generated mip chain once. This is a stable low-pass
    // blur; directional offset taps caused temporal shimmering and strobing.
    float blur_lod = clamp(
        max(progressive_depth_blur * 1.15, glasses_field * glasses_amount * 1.85),
        0.0,
        1.85
    );
    vec3 center = textureLod(screen_texture, SCREEN_UV, 0.0).rgb;
    vec3 softened = textureLod(screen_texture, SCREEN_UV, blur_lod).rgb;
    vec3 scene_color = mix(center, softened, blur_mix);

    // Keep atmospheric perspective faint and confined to the last part of the horizon.
    float haze_field = smoothstep(haze_start_distance, haze_end_distance, view_distance) * depth_valid;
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
    post_effect_material.set_shader_parameter("player_world_position", Vector3.ZERO)
    post_effect_material.set_shader_parameter("glasses_start_distance", 7.0)
    post_effect_material.set_shader_parameter("glasses_full_blur_distance", 34.0)
    post_effect_material.set_shader_parameter("glasses_max_mix", 0.62)
    post_effect_material.set_shader_parameter("depth_blur_start", DEFAULT_VISIBILITY_DISTANCE * 0.55)
    post_effect_material.set_shader_parameter("depth_blur_end", DEFAULT_VISIBILITY_DISTANCE * 0.76)
    post_effect_material.set_shader_parameter("haze_start_distance", DEFAULT_VISIBILITY_DISTANCE * 0.82)
    post_effect_material.set_shader_parameter("haze_end_distance", DEFAULT_VISIBILITY_DISTANCE * 0.94)
    post_effect_material.set_shader_parameter("glasses_blur", 0.0)
    post_effect_material.set_shader_parameter("glasses_blur_scale", 1.0)
    post_effect_material.set_shader_parameter("boundary_haze_strength", 0.055)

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
        post_effect_material.set_shader_parameter("player_world_position", player.global_position)
        post_effect_material.set_shader_parameter("depth_blur_start", visibility_distance * 0.55)
        post_effect_material.set_shader_parameter("depth_blur_end", visibility_distance * 0.76)
        post_effect_material.set_shader_parameter("haze_start_distance", visibility_distance * 0.82)
        post_effect_material.set_shader_parameter("haze_end_distance", visibility_distance * 0.94)



func set_glasses_enabled(enabled: bool) -> void:
    glasses_enabled = enabled
    # Push the state to the post-process material immediately; the regular
    # frame update continues to animate transitions after the button press.
    glasses_blur_current = 0.0 if enabled else 1.0
    if is_instance_valid(post_effect_material):
        post_effect_material.set_shader_parameter("glasses_blur", glasses_blur_current)

func toggle_glasses() -> void:
    set_glasses_enabled(not glasses_enabled)

func rotate_view(direction: int) -> void:
    if is_instance_valid(camera_rig):
        camera_rig.rotate_view(direction)


func turn_around() -> void:
    if is_instance_valid(camera_rig):
        camera_rig.turn_around()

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
    if not is_instance_valid(day_night_cycle):
        return
    if not is_finite(game_seconds) or game_seconds <= 0.0:
        return
    var previous_time := world_time
    day_night_cycle.advance_game_seconds(game_seconds)
    _record_diagnostic_event("WORLD_TIME_ADVANCED", {
        "game_seconds": game_seconds,
        "previous_time_hours": previous_time,
        "world_time_hours": world_time
    })

func set_visibility_distance(value: float) -> void:
    if not is_finite(value):
        return
    var stepped_value := roundf(value / VISIBILITY_DISTANCE_STEP) * VISIBILITY_DISTANCE_STEP
    visibility_distance = clampf(stepped_value, MIN_VISIBILITY_DISTANCE, MAX_VISIBILITY_DISTANCE)
    if is_instance_valid(camera):
        camera.far = visibility_distance
    if is_instance_valid(world_chunk_streamer):
        world_chunk_streamer.call("set_visibility_distance", visibility_distance)
    _update_distant_skyline_visibility()
    if is_instance_valid(post_effect_material):
        _update_post_process_parameters(0.016)


func get_visibility_distance() -> float:
    return visibility_distance


func _apply_flashlight_pitch_adjustment() -> void:
    if player == null or not is_instance_valid(player.flashlight):
        _flashlight_pitch_adjustment_ready = false
        return
    var beam := player.flashlight
    var source_transform := beam.global_transform
    if _flashlight_pitch_adjustment_ready:
        var same_position := source_transform.origin.distance_squared_to(_last_flashlight_pitch_position) < 0.000001
        var same_x := source_transform.basis.x.distance_squared_to(_last_flashlight_pitch_basis.x) < 0.000001
        var same_y := source_transform.basis.y.distance_squared_to(_last_flashlight_pitch_basis.y) < 0.000001
        var same_z := source_transform.basis.z.distance_squared_to(_last_flashlight_pitch_basis.z) < 0.000001
        if same_position and same_x and same_y and same_z:
            return
    var direction := -source_transform.basis.z.normalized()
    var right_axis := source_transform.basis.x.normalized()
    var raised_direction := direction.rotated(right_axis, FLASHLIGHT_UPWARD_ADJUSTMENT).normalized()
    beam.look_at(source_transform.origin + raised_direction, Vector3.UP)
    if is_instance_valid(player.flashlight_ground_fill):
        player.flashlight_ground_fill.global_transform = beam.global_transform
    var adjusted_transform := beam.global_transform
    _last_flashlight_pitch_position = adjusted_transform.origin
    _last_flashlight_pitch_basis = adjusted_transform.basis
    _flashlight_pitch_adjustment_ready = true


func _set_weather_mode(mode: int) -> void:
    if is_instance_valid(weather_controller):
        weather_controller.call("set_weather_mode", mode)


func _get_weather_mode() -> int:
    if is_instance_valid(weather_controller):
        return int(weather_controller.call("get_weather_mode"))
    return 0


func _get_weather_snapshot() -> Dictionary:
    if is_instance_valid(weather_controller):
        return weather_controller.call("get_snapshot") as Dictionary
    return {}


func set_camera_pitch_degrees(value: float) -> void:
    if is_instance_valid(camera_rig):
        camera_rig.set_pitch_degrees(value)


func get_camera_pitch_degrees() -> float:
    return camera_pitch_degrees


func set_camera_height(value: float) -> void:
    if is_instance_valid(camera_rig):
        camera_rig.set_height_offset(value)


func get_camera_height() -> float:
    return camera_height_offset


func set_camera_perspective(value: float) -> void:
    if is_instance_valid(camera_rig):
        camera_rig.set_perspective_strength(value)


func get_camera_perspective() -> float:
    return camera_perspective_strength

func _add_world_interactable(
    parent: Node3D,
    local_position: Vector3,
    action_id: String,
    title: String,
    message: String,
    target: Node = null
) -> void:
    if is_instance_valid(interaction_service):
        interaction_service.register_interactable(
            parent, local_position, action_id, title, message, target
        )


func interact_nearby() -> void:
    if is_instance_valid(interaction_service):
        interaction_service.interact_nearby()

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
    # One sun lights both world geometry (layer 1) and the player billboard
    # (layer 1 + character fill layer 2). Keep its caster mask explicit too.
    sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
    sun.shadow_enabled = shadows_enabled
    sun.light_cull_mask = 3
    sun.shadow_caster_mask = 3
    # Two cascades preserve detail around the player while extending building
    # shadows far beyond the previous 28 m orthogonal shadow map.
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
    sun.directional_shadow_max_distance = 64.0
    sun.directional_shadow_split_1 = 0.28
    sun.directional_shadow_fade_start = 0.88
    sun.directional_shadow_blend_splits = false
    sun.shadow_blur = 0.35
    sun.light_angular_distance = 0.45
    sun.shadow_bias = 0.035
    sun.shadow_normal_bias = 0.42
    sun.shadow_opacity = 0.90
    sun.light_energy = 1.3
    sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
    add_child(sun)

func _street_segments(crossing_half_width: float) -> Array[Vector2]:
    return WorldGenerationPlanScript.street_segments(crossing_half_width)

func _make_terrain() -> void:
    await terrain_builder.build()

func get_surface_lighting_report() -> Dictionary:
    var report: Dictionary = {}
    for surface_name in _surface_lighting_materials:
        var material := _surface_lighting_materials[surface_name] as StandardMaterial3D
        if material == null:
            continue
        report[String(surface_name)] = {
            "roughness": material.roughness,
            "specular": material.get_specular(),
            "specular_mode": material.specular_mode,
            "diffuse_mode": material.diffuse_mode,
            "shading_mode": material.shading_mode,
            "normal_enabled": material.normal_enabled,
            "normal_scale": material.normal_scale
        }
    report["mesh_counts"] = {
        "road": get_tree().get_nodes_in_group("surface_road").size(),
        "sidewalk": get_tree().get_nodes_in_group("surface_sidewalk").size(),
        "curb": get_tree().get_nodes_in_group("surface_curb").size(),
        "marking": get_tree().get_nodes_in_group("surface_road_marking").size(),
        "crosswalk": get_tree().get_nodes_in_group("surface_crosswalk").size()
    }
    report["receiver_mesh_count"] = _surface_receiver_mesh_count
    report["receiver_profile_errors"] = _surface_receiver_profile_errors
    report["receiver_texture_counts"] = _surface_receiver_texture_counts.duplicate()
    report["texture_sources"] = surface_library.surface_texture_sources.duplicate() if is_instance_valid(surface_library) else {}
    return report


func _is_park_internal_street_segment(lane: float, segment: Vector2) -> bool:
    return WorldGenerationPlanScript.is_park_internal_street_segment(lane, segment)

func _make_invisible_boundary_walls() -> void:
    terrain_builder.build_boundary_walls()

func _make_village() -> void:
    await city_block_builder.build()
    window_glow_materials = building_factory.window_glow_materials
    sign_glow_materials = building_factory.sign_glow_materials
    accent_lights = building_factory.accent_lights

func _add_city_house(position_2d: Vector2, index: int) -> void:
    building_factory.add_city_house(position_2d, index)

func _build_church(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "OldChurch"
    root.add_to_group("world_streamable_root")
    root.position = Vector3(center.x, 0, center.y)
    generation_context.world_root.add_child(root)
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
    await get_tree().process_frame
    for side in [-1.0, 1.0]:
        var window_pos := Vector3(side * 3.0, 3.2, -6.15)
        _box(root, window_pos, Vector3(1.0, 1.7, 0.13), glass, "ChurchStainedGlass")
        _box(root, window_pos + Vector3(0, 0.88, -0.10),
            Vector3(1.18, 0.12, 0.20), stone, "ChurchWindowLintel")
        _box(root, window_pos + Vector3(0, -0.88, -0.10),
            Vector3(1.18, 0.12, 0.20), stone, "ChurchWindowSill")
        _box(root, window_pos + Vector3(0, 0, -0.12),
            Vector3(0.08, 1.56, 0.08), dark, "ChurchWindowMullion")
        await get_tree().process_frame
    for side in [-1.0, 1.0]:
        _box(root, Vector3(side * 4.45, 2.7, -6.10),
            Vector3(0.34, 5.0, 0.40), stone, "ChurchFacadePilaster")
        _box(root, Vector3(side * 4.45, 5.25, -6.14),
            Vector3(0.62, 0.22, 0.52), dark, "ChurchPilasterCapital")
        await get_tree().process_frame
    _box(root, Vector3(0, 2.65, -6.30), Vector3(2.25, 0.20, 0.36),
        stone, "ChurchDoorCanopy")
    _box(root, Vector3(0, 7.2, -3.7), Vector3(3.1, 4.0, 3.1), stone, "BellTower")
    var tower_roof := CylinderMesh.new()
    tower_roof.bottom_radius = 2.15
    tower_roof.top_radius = 0.0
    tower_roof.height = 3.0
    _mesh(root, tower_roof, Vector3(0, 10.7, -3.7), roof, "BellTowerRoof")
    _box(root, Vector3(0, 12.9, -3.7), Vector3(0.22, 1.4, 0.22), dark, "ChurchCrossVertical")
    await get_tree().process_frame
    _box(root, Vector3(0, 13.15, -3.7), Vector3(0.85, 0.20, 0.22), dark, "ChurchCrossHorizontal")
    _add_world_interactable(root, Vector3(0.0, 1.0, -7.2), "church",
        "Дверь церкви", "Дверь закрыта, но внутри слышны голоса.")

func _build_park(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "LargeTownPark"
    root.position = Vector3(center.x, 0.0, center.y)
    root.add_to_group("city_park")
    root.set_meta("park_size", Vector2(60.0, 60.0))
    generation_context.world_root.add_child(root)
    var grass := _surface_mat(Color("#66804a"), 1.0, "grass")
    surface_library.apply_light_receiver_profile(grass, 0.92, 0.22)
    grass.normal_enabled = false
    grass.normal_scale = 0.0
    var path := _surface_mat(Color("#b9ad95"), 0.95, "paving")
    surface_library.apply_light_receiver_profile(path, 0.84, 0.30)
    path.normal_enabled = false
    path.roughness = 0.84
    path.set_specular(0.30)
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
        await get_tree().process_frame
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
    for x in [-23.0, -19.0, -9.0, 9.0, 19.0, 23.0]:
        for z in [-23.0, -19.0, -9.0, 9.0, 19.0, 23.0]:
            if x < -11.0 and z < -11.0:
                continue
            if absf(x) == 9.0 and absf(z) == 9.0:
                continue
            var tree_world_position := Vector3(center.x + x, 0.0, center.y + z)
            if _is_park_path_overlap(tree_world_position, Vector2(3.0, 3.0), 0.10):
                continue
            if _is_park_flowerbed_overlap(tree_world_position, Vector2(3.0, 3.0), 0.10):
                continue
            await _create_tree_model(root, Vector3(x, 0.0, z), tree_index)
            tree_index += 1
    for extra_position in [
        Vector2(-8.0, -22.0), Vector2(8.0, -22.0),
        Vector2(-8.0, 22.0), Vector2(8.0, 22.0),
        Vector2(-12.0, -23.0), Vector2(12.0, -23.0),
        Vector2(-12.0, 23.0), Vector2(12.0, 23.0)
    ]:
        await _create_tree_model(root, Vector3(extra_position.x, 0.0, extra_position.y), tree_index)
        tree_index += 1
    var border_stone := _mat(Color("#888477"), 0.95)
    var flower_colors: Array[Color] = [Color("#c36e78"), Color("#e2b56c"), Color("#a6b77a"), Color("#8e9dbb")]
    for bed_index in range(_park_flowerbed_centers().size()):
        var bed_center := _park_flowerbed_centers()[bed_index]
        var bed_root := Node3D.new()
        bed_root.name = "ParkFlowerBed_%02d" % bed_index
        bed_root.position = Vector3(bed_center.x, 0.0, bed_center.y)
        _register_level_prop(bed_root, Vector2(2.4, 3.8), "flowerbed")
        root.add_child(bed_root)
        _box(bed_root, Vector3(0.0, 0.20, 0.0), Vector3(2.4, 0.38, 3.8), border_stone, "ParkFlowerBedBorder")
        _box(bed_root, Vector3(0.0, 0.42, 0.0), Vector3(2.15, 0.12, 3.5), soil, "ParkFlowerBedSoil")
        for k in range(7):
            var flower := SphereMesh.new()
            flower.radius = 0.14
            flower.height = 0.18
            _mesh(bed_root, flower, Vector3(0.0, 0.70, -1.35 + float(k) * 0.45),
                _mat(flower_colors[k % flower_colors.size()]), "ParkFlower")
            if k % 3 == 2:
                await get_tree().process_frame
        await get_tree().process_frame
    var bench_wood := _mat(Color("#765238"), 0.86)
    var bench_dark_wood := _mat(Color("#503b2d"), 0.9)
    var bench_metal := _mat(Color("#394746"), 0.48, 0.55)
    # Eight benches sit in open grass pockets beside the inner walks. Their
    # footprints clear the central plaza, secondary paths, planted beds and playground.
    for side in [-1.0, 1.0]:
        for offset in [-11.0, -9.0, 9.0, 11.0]:
            _make_bench(root, Vector3(side * 10.0, 0.0, offset), PI * 0.5,
                bench_wood, bench_dark_wood, bench_metal)
            await get_tree().process_frame
    var playground := Node3D.new()
    playground.name = "ParkPlayground"
    playground.position = Vector3(-21.0, 0.0, -21.0)
    playground.add_to_group("park_playground")
    _register_level_prop(playground, Vector2(9.0, 8.0), "playground")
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


func _build_hospital(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "CityHospital"
    root.position = Vector3(center.x, 0.0, center.y)
    root.add_to_group("city_hospital")
    generation_context.world_root.add_child(root)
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
            await get_tree().process_frame
    for side in [-1.0, 1.0]:
        for z in [-3.4, 0.0, 3.4]:
            _add_detailed_window(root, Vector3(side * 6.98, 4.8, z), 1.05, 1.0,
                white, hospital_glass, green, side, int(z * 10.0 + side * 4.0))
            await get_tree().process_frame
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
        await get_tree().process_frame
    _add_world_interactable(root, Vector3(0.0, 1.0, -7.2), "hospital",
        "Больница", "У входа работает приёмное отделение.")


func _build_public_parking(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "MunicipalParkingLot"
    root.position = Vector3(center.x, 0.0, center.y)
    root.add_to_group("city_public_parking")
    generation_context.world_root.add_child(root)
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
            var z: float = float(row) * 6.8
            _add_city_parking_bay(root, Vector3(x, 0.11, z), Vector2(2.8, 5.4), lines)
            if slot % 3 != 1:
                _build_parked_vehicle(root, Vector3(x, 0.0, z), car_colors[slot % car_colors.size()], slot)
            slot += 1
            await get_tree().process_frame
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
    car.add_to_group("map_placed_vehicle")
    car.set_meta("vehicle_footprint", Vector2(1.88, 4.0))
    car.set_meta("vehicle_type", "ambulance" if ambulance else "car")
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
    root.add_to_group("world_streamable_root")
    root.position = Vector3(center.x, 0, center.y)
    generation_context.world_root.add_child(root)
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
        await get_tree().process_frame
    var collision := StaticBody3D.new()
    var shape := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(12, 3.6, 8)
    shape.shape = box
    shape.position.y = 1.8
    collision.add_child(shape)
    root.add_child(collision)

func _build_house(root: Node3D, width: float, depth: float, height: float, index: int) -> void:
    building_factory._build_house(root, width, depth, height, index)

func _get_window_glow_material(glow_color: Color) -> StandardMaterial3D:
    return building_factory._get_window_glow_material(glow_color)

func _get_sign_glow_material(glow_color: Color) -> StandardMaterial3D:
    return building_factory._get_sign_glow_material(glow_color)

func _get_sconce_glow_material(glow_color: Color) -> StandardMaterial3D:
    return building_factory._get_sconce_glow_material(glow_color)

func _create_accent_light(parent: Node3D, local_position: Vector3, color: Color, night_energy: float, light_range: float) -> void:
    building_factory._create_accent_light(parent, local_position, color, night_energy, light_range)

func _add_gable_end(parent: Node3D, width: float, base_y: float, peak_y: float, depth: float, material: Material) -> void:
    building_factory._add_gable_end(parent, width, base_y, peak_y, depth, material)

func _add_detailed_window(parent: Node3D, center: Vector3, width: float, height: float, frame: Material, glass: Material, shutter: Material, outward: float, variant: int) -> void:
    building_factory._add_detailed_window(parent, center, width, height, frame, glass, shutter, outward, variant)

func _add_detailed_door(parent: Node3D, center: Vector3, width: float, height: float, door_material: Material, frame_material: Material, handle_material: Material) -> void:
    building_factory._add_detailed_door(parent, center, width, height, door_material, frame_material, handle_material)

func _add_house_balcony(parent: Node3D, width: float, depth: float, height: float, stone: Material, metal: Material) -> void:
    building_factory._add_house_balcony(parent, width, depth, height, stone, metal)

func _add_flower_box(parent: Node3D, center: Vector3, stone: Material, wood: Material) -> void:
    building_factory._add_flower_box(parent, center, stone, wood)

func _create_wall_sconce(parent: Node3D, position: Vector3, metal: Material, glow_color: Color) -> void:
    building_factory._create_wall_sconce(parent, position, metal, glow_color)

func _create_tree_model(parent: Node3D, position: Vector3, variant: int) -> void:
    await vegetation_builder.create_tree_model(parent, position, variant)

func _make_trees() -> void:
    await vegetation_builder.build()

func _make_distant_skyline() -> void:
    distant_skyline_root = DistantCityPanorama.new()
    distant_skyline_root.build(player.global_position, 45.0)
    add_child(distant_skyline_root)
    _update_distant_skyline_visibility()
    distant_skyline_root.set_day_night(0.0, 0.0)
    distant_city_material = distant_skyline_root.get_palette_material()
    distant_city_building_count = distant_skyline_root.building_count
    distant_skyline_radius = distant_skyline_root.horizon_radius
    print("DISTANT_SKYLINE_360 buildings=%d trees=%d hills=%d ring_radius=%.1f" % [
        distant_skyline_root.building_count,
        distant_skyline_root.tree_count,
        distant_skyline_root.hill_count,
        distant_skyline_root.horizon_radius
    ])


func _update_distant_skyline() -> void:
    if is_instance_valid(distant_skyline_root) and player != null:
        distant_skyline_root.follow_player(player.global_position)


func _update_distant_skyline_visibility() -> void:
    if not is_instance_valid(distant_skyline_root):
        return
    var target_radius := visibility_distance * DISTANT_SKYLINE_RADIUS_FACTOR
    var current_scale := float(distant_skyline_root.get_meta("visibility_scale", 1.0))
    var target_scale := target_radius / DISTANT_SKYLINE_BASE_RADIUS
    var scale_delta := target_scale / maxf(current_scale, 0.001)
    var maximum_extent := 0.0
    for child in distant_skyline_root.get_children():
        var multi_instance := child as MultiMeshInstance3D
        if multi_instance == null or multi_instance.multimesh == null:
            continue
        var multi := multi_instance.multimesh
        for index in range(multi.instance_count):
            var instance_transform := multi.get_instance_transform(index)
            var instance_position := instance_transform.origin
            instance_position.x *= scale_delta
            instance_position.z *= scale_delta
            instance_transform.origin = instance_position
            multi.set_instance_transform(index, instance_transform)
            maximum_extent = maxf(maximum_extent, maxf(absf(instance_position.x), absf(instance_position.z)))
        var bounds_radius := maximum_extent + 28.0
        multi.custom_aabb = AABB(
            Vector3(-bounds_radius, -2.0, -bounds_radius),
            Vector3(bounds_radius * 2.0, 40.0, bounds_radius * 2.0)
        )
        multi_instance.extra_cull_margin = maxf(80.0, bounds_radius * 0.12)
    distant_skyline_root.set_meta("visibility_scale", target_scale)
    distant_skyline_root.set_meta("horizon_radius", target_radius)
    distant_skyline_root.horizon_radius = target_radius
    distant_skyline_radius = target_radius


func _make_lamps() -> void:
    await street_lighting_builder.build_street_lamps()
    lamps = street_lighting_builder.lamps
    lamp_glow_material = street_lighting_builder.lamp_glow_material
    lamp_bulb_count = street_lighting_builder.lamp_bulb_count

func _make_traffic_lights() -> void:
    await street_lighting_builder.build_traffic_lights()
    traffic_signal_groups = street_lighting_builder.traffic_signal_groups

func _make_signal_emission_material(color: Color) -> StandardMaterial3D:
    return street_lighting_builder._make_signal_emission_material(color)

func _make_signal_bulb(parent: Node3D, position: Vector3, material: StandardMaterial3D, node_name: String) -> MeshInstance3D:
    return street_lighting_builder._make_signal_bulb(parent, position, material, node_name)

func _make_noticeboard(world_position: Vector3) -> void:
    street_furniture_builder._make_noticeboard(world_position)

func _is_near_road_or_sidewalk(position: Vector3, clearance: float = 1.0) -> bool:
    return street_furniture_builder._is_near_road_or_sidewalk(position, clearance)

func _footprint_near_road_or_sidewalk(position: Vector3, footprint: Vector2, rotation_y: float, clearance: float) -> bool:
    return street_furniture_builder._footprint_near_road_or_sidewalk(position, footprint, rotation_y, clearance)

func _intervals_overlap(a_min: float, a_max: float, b_min: float, b_max: float) -> bool:
    return street_furniture_builder._intervals_overlap(a_min, a_max, b_min, b_max)

func _park_flowerbed_centers() -> Array[Vector2]:
    return street_furniture_builder._park_flowerbed_centers()

func _is_park_flowerbed_overlap(position: Vector3, footprint: Vector2, clearance: float = 0.10) -> bool:
    return street_furniture_builder._is_park_flowerbed_overlap(position, footprint, clearance)

func _is_park_path_overlap(position: Vector3, footprint: Vector2, clearance: float = 0.12) -> bool:
    return street_furniture_builder._is_park_path_overlap(position, footprint, clearance)

func _is_park_playground_overlap(position: Vector3, footprint: Vector2, clearance: float = 0.12) -> bool:
    return street_furniture_builder._is_park_playground_overlap(position, footprint, clearance)

func _register_level_prop(root: Node3D, footprint: Vector2, category: String) -> void:
    generation_context.register_level_prop(root, footprint, category)

func get_level_layout_audit() -> Dictionary:
    return street_furniture_builder.get_level_layout_audit()

func _is_inside_other_house(position: Vector3, excluded_house: Node3D, padding: float) -> bool:
    return street_furniture_builder._is_inside_other_house(position, excluded_house, padding)

func _make_street_furniture() -> void:
    await street_furniture_builder.build()

func _make_residential_frontage_props() -> void:
    await street_furniture_builder._make_residential_frontage_props()

func _make_mailbox(position: Vector3, rotation_y: float, metal: Material) -> void:
    street_furniture_builder._make_mailbox(position, rotation_y, metal)

func _make_hydrant(position: Vector3, rotation_y: float, metal: Material) -> void:
    street_furniture_builder._make_hydrant(position, rotation_y, metal)

func _make_newspaper_box(position: Vector3, rotation_y: float, metal: Material) -> void:
    street_furniture_builder._make_newspaper_box(position, rotation_y, metal)

func _make_bike_rack(position: Vector3, rotation_y: float, metal: Material) -> void:
    street_furniture_builder._make_bike_rack(position, rotation_y, metal)

func _add_prop_collision(parent: Node3D, local_position: Vector3, size: Vector3) -> void:
    street_furniture_builder._add_prop_collision(parent, local_position, size)

func _make_bench(parent: Node3D, position: Vector3, rotation_y: float, wood: Material, dark_wood: Material, metal: Material) -> void:
    street_furniture_builder.make_bench(parent, position, rotation_y, wood, dark_wood, metal)

func _make_planter(position: Vector3, stone: Material, soil: Material, leaves: Array) -> Node3D:
    return street_furniture_builder._make_planter(position, stone, soil, leaves)

func _make_trash_bin(position: Vector3, metal: Material, stone: Material) -> Node3D:
    return street_furniture_builder._make_trash_bin(position, metal, stone)

func _make_wayfinding_sign(position: Vector3, board_material: Material, face_material: Material, metal: Material) -> void:
    street_furniture_builder._make_wayfinding_sign(position, board_material, face_material, metal)

func _make_camera() -> void:
    camera_rig = WorldCameraRig.new()
    camera_rig.name = "WorldCameraRig"
    add_child(camera_rig)
    camera_rig.configure(player)
    camera = camera_rig.camera
    # The camera rig remains frozen; WorldController applies the approved
    # visibility policy to its public Camera3D instance.
    camera.far = visibility_distance

func _update_sun_shadow_transform() -> void:
    if is_instance_valid(day_night_cycle):
        day_night_cycle.update_sun_shadow_transform()


func _update_sun(delta: float) -> void:
    if is_instance_valid(day_night_cycle):
        day_night_cycle.update_visual_state(delta)

func _box(parent: Node3D, pos: Vector3, size: Vector3, material: Material, node_name := "Box") -> MeshInstance3D:
    return generation_context.box(parent, pos, size, material, node_name)

func _primitive_mesh_cache_key(mesh: Mesh) -> String:
    return generation_context.primitive_mesh_cache_key(mesh)

func _preserve_lod_critical_mesh(instance: MeshInstance3D, group_name: String) -> void:
    generation_context.preserve_lod_critical_mesh(instance, group_name)

func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, node_name: String) -> MeshInstance3D:
    return generation_context.create_mesh(parent, mesh, pos, material, node_name)

func _mat(color: Color, roughness := 0.9, metallic := 0.0) -> StandardMaterial3D:
    return generation_context.mat(color, roughness, metallic)

func _roof_surface_mat(color: Color) -> StandardMaterial3D:
    return generation_context.roof_surface_mat(color)

func _surface_mat(color: Color, roughness: float, texture_name: String, metallic: float = 0.0) -> StandardMaterial3D:
    return generation_context.surface_mat(color, roughness, texture_name, metallic)

func _combine_static_geometry() -> Dictionary:
    if not is_instance_valid(static_geometry_batcher):
        return {}
    return await static_geometry_batcher.combine_initial()


func _finish_remaining_static_geometry(remaining_groups: Dictionary) -> void:
    if is_instance_valid(static_geometry_batcher):
        await static_geometry_batcher.finish_remaining(remaining_groups)
    _start_world_chunk_streaming()


func _build_city_house_async(position: Vector2, index: int) -> void:
    if not is_instance_valid(building_factory):
        return
    if building_factory.has_method("add_city_house_async"):
        await building_factory.call("add_city_house_async", position, index)
    else:
        # Compatibility path until the provider-side async builder is added.
        building_factory.call("add_city_house", position, index)
        await get_tree().process_frame


func _start_world_chunk_streaming() -> void:
    if is_instance_valid(world_chunk_streamer) or not is_instance_valid(static_geometry_batcher):
        return
    world_chunk_streamer = WorldChunkStreamerScript.new()
    world_chunk_streamer.name = "WorldChunkStreamer"
    add_child(world_chunk_streamer)
    world_chunk_streamer.call("configure", player, camera, day_night_cycle, visibility_distance)
    await world_chunk_streamer.build_dynamic_world(
        self,
        Callable(self, "_generate_world_chunk")
    )


func _generate_world_chunk(
    coordinates: Vector2i,
    cancellation_checker: Callable = Callable()
) -> Node3D:
    var chunk_root := Node3D.new()
    chunk_root.name = "WorldChunk_" + WorldChunkBuilderScript.chunk_key(coordinates)
    chunk_root.visible = false
    world_chunk_streamer.add_child(chunk_root)
    chunk_root.set_meta("chunk_coordinates", coordinates)

    var region := AABB(
        Vector3(float(coordinates.x) * WorldChunkBuilderScript.CHUNK_SIZE, -4.0,
            float(coordinates.y) * WorldChunkBuilderScript.CHUNK_SIZE),
        Vector3(WorldChunkBuilderScript.CHUNK_SIZE, 52.0, WorldChunkBuilderScript.CHUNK_SIZE)
    )
    generation_context.configure(
        chunk_root, surface_library, static_geometry_batcher, interaction_service,
        Callable(self, "_set_loading_progress")
    )
    generation_context.set_generation_cancelled_callback(cancellation_checker)

    var chunk_key := WorldChunkBuilderScript.chunk_key(coordinates)
    var chunk_generation_started_usec := Time.get_ticks_usec()
    var stage_started_usec := chunk_generation_started_usec
    var stage_timings_ms: Dictionary = {}

    await city_block_builder.build_region(region)
    if generation_context.is_generation_cancelled():
        return _discard_incomplete_world_chunk(chunk_root)
    stage_timings_ms["city_blocks"] = float(Time.get_ticks_usec() - stage_started_usec) / 1000.0

    stage_started_usec = Time.get_ticks_usec()
    await vegetation_builder.build_region(region)
    if generation_context.is_generation_cancelled():
        return _discard_incomplete_world_chunk(chunk_root)
    stage_timings_ms["vegetation"] = float(Time.get_ticks_usec() - stage_started_usec) / 1000.0

    stage_started_usec = Time.get_ticks_usec()
    await street_lighting_builder.build_street_lamps(region)
    if generation_context.is_generation_cancelled():
        return _discard_incomplete_world_chunk(chunk_root)
    stage_timings_ms["street_lamps"] = float(Time.get_ticks_usec() - stage_started_usec) / 1000.0
    lamp_glow_material = street_lighting_builder.lamp_glow_material

    stage_started_usec = Time.get_ticks_usec()
    await street_lighting_builder.build_traffic_lights(region)
    if generation_context.is_generation_cancelled():
        return _discard_incomplete_world_chunk(chunk_root)
    stage_timings_ms["traffic_lights"] = float(Time.get_ticks_usec() - stage_started_usec) / 1000.0

    stage_started_usec = Time.get_ticks_usec()
    await street_furniture_builder.build_region(chunk_root, region)
    if generation_context.is_generation_cancelled():
        return _discard_incomplete_world_chunk(chunk_root)
    stage_timings_ms["street_furniture"] = float(Time.get_ticks_usec() - stage_started_usec) / 1000.0

    stage_started_usec = Time.get_ticks_usec()
    await static_geometry_batcher.combine_registered_into(chunk_root, true)
    if generation_context.is_generation_cancelled():
        return _discard_incomplete_world_chunk(chunk_root)
    stage_timings_ms["static_batching"] = float(Time.get_ticks_usec() - stage_started_usec) / 1000.0

    # DiagnosticsLogger flushes each event synchronously. Keep all six stage
    # measurements, but persist them as one record per completed chunk.
    _record_diagnostic_event("CHUNK_GENERATION_STAGES", {
        "chunk": chunk_key,
        "stage_elapsed_ms": stage_timings_ms,
        "total_elapsed_ms": float(Time.get_ticks_usec() - chunk_generation_started_usec) / 1000.0
    })
    # Source meshes are queued for deletion by the batcher. Let Godot flush
    # those deletions before packing the chunk, otherwise source and merged
    # copies can both be serialized into the cache.
    await get_tree().process_frame
    if generation_context.is_generation_cancelled():
        return _discard_incomplete_world_chunk(chunk_root)
    chunk_root.visible = true
    static_geometry_batcher.release_temporary_resources()

    lamps = street_lighting_builder.lamps
    accent_lights = building_factory.accent_lights
    window_glow_materials = building_factory.window_glow_materials
    sign_glow_materials = building_factory.sign_glow_materials
    traffic_signal_groups = street_lighting_builder.traffic_signal_groups
    lamp_bulb_count = street_lighting_builder.lamp_bulb_count

    generation_context.set_generation_cancelled_callback(Callable())
    generation_context.configure(
        self, surface_library, static_geometry_batcher, interaction_service,
        Callable(self, "_set_loading_progress")
    )
    return chunk_root


func _discard_incomplete_world_chunk(chunk_root: Node3D) -> Node3D:
    if is_instance_valid(static_geometry_batcher):
        static_geometry_batcher.release_temporary_resources()
    if is_instance_valid(generation_context):
        generation_context.set_generation_cancelled_callback(Callable())
        generation_context.configure(
            self, surface_library, static_geometry_batcher, interaction_service,
            Callable(self, "_set_loading_progress")
        )
    if is_instance_valid(chunk_root):
        chunk_root.visible = false
        chunk_root.set_meta("chunk_generation_cancelled", true)
    return chunk_root


func _release_world_build_caches() -> void:
    if is_instance_valid(generation_context):
        generation_context.release_temporary_resources()
    if is_instance_valid(building_factory):
        building_factory.clear_material_caches()
    for references in [window_glow_materials, sign_glow_materials, lamps, accent_lights, traffic_signal_groups]:
        references.clear()
