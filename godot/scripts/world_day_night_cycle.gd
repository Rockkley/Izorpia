class_name WorldDayNightCycle
extends Node

const LIGHTING_UPDATE_INTERVAL := 0.35
const CHARACTER_FILL_CAMERA_OFFSET := 0.45
# Godot Mobile has separate per-mesh limits: 8 OmniLights and 8 SpotLights.
# The player flashlight uses the SpotLight budget; local world bulbs use Omni.
const MOBILE_MAX_OMNI_LIGHTS_PER_MESH := 8
const MOBILE_MAX_SPOT_LIGHTS_PER_MESH := 8
const TRAFFIC_SIGNAL_LOCAL_LIGHT_BUDGET := 1
const ACCENT_LOCAL_LIGHT_BUDGET := 1
# Nighttime local shadow maps are intentionally disabled on the Mobile renderer.
const MOBILE_LOCAL_OMNI_SHADOW_BUDGET := 0
const STREET_LAMP_ACTIVATE_RADIUS := 10.0
const STREET_LAMP_DEACTIVATE_RADIUS := 12.0
const STREET_LAMP_FULL_INTENSITY_RADIUS := 6.0
const STREET_LAMP_VIEW_RADIUS := 72.0
const STREET_LAMP_VIEW_HYSTERESIS_RADIUS := 4.0
const STREET_LAMP_VIEW_INTENSITY := 0.68
const STREET_LAMP_VIEW_FADE_DISTANCE := 24.0
const STREET_LAMP_GLOW_BOUNDS_RADIUS := 112.0
# Allocate the complete, known world Omni budget instead of globally turning
# most nearby street lamps off. The player contributes two SpotLights separately.
const LAMP_LOCAL_LIGHT_BUDGET := MOBILE_MAX_OMNI_LIGHTS_PER_MESH - TRAFFIC_SIGNAL_LOCAL_LIGHT_BUDGET - ACCENT_LOCAL_LIGHT_BUDGET

var clock_hours := 9.0
var daylight_level := 1.0
var _shadows_enabled := true

var _player: PlayerController
var _sun: DirectionalLight3D
var _camera: Camera3D
var _world_environment: Environment
var _sky_material: ShaderMaterial
var _panorama: DistantCityPanorama
var _lamps: Array[OmniLight3D] = []
var _accent_lights: Array[OmniLight3D] = []
var _window_glow_materials: Array[StandardMaterial3D] = []
var _sign_glow_materials: Array[StandardMaterial3D] = []
var _lamp_glow_material: StandardMaterial3D
var _lamp_glow_materials: Array[StandardMaterial3D] = []
var _active_lamp_ids: Dictionary = {}
var _lamp_bulb_glow_instance: MultiMeshInstance3D
var _lamp_bulb_glow_multimesh: MultiMesh
var _streetlamp_pool_material: ShaderMaterial
var _traffic_signal_groups: Array[Dictionary] = []
var _traffic_signal_clock := 0.0
var _sky_update_accumulator := 0.0
var _lighting_update_accumulator := 0.0


func configure(
    player: PlayerController,
    sun: DirectionalLight3D,
    world_environment: Environment,
    sky_material: ShaderMaterial,
    panorama: DistantCityPanorama,
    lamps: Array[OmniLight3D],
    accent_lights: Array[OmniLight3D],
    window_glow_materials: Array[StandardMaterial3D],
    sign_glow_materials: Array[StandardMaterial3D],
    lamp_glow_material: StandardMaterial3D,
    streetlamp_pool_material: ShaderMaterial,
    traffic_signal_groups: Array[Dictionary],
    initial_time_hours: float
) -> void:
    _player = player
    _sun = sun
    _world_environment = world_environment
    _sky_material = sky_material
    _panorama = panorama
    _lamps = lamps
    _accent_lights = accent_lights
    _window_glow_materials = window_glow_materials
    _sign_glow_materials = sign_glow_materials
    _lamp_glow_material = lamp_glow_material
    _lamp_glow_materials.clear()
    if is_instance_valid(lamp_glow_material):
        _lamp_glow_materials.append(lamp_glow_material)
    _streetlamp_pool_material = streetlamp_pool_material
    _traffic_signal_groups = traffic_signal_groups
    var scene_tree := get_tree()
    if not scene_tree.node_added.is_connected(_on_world_node_added):
        scene_tree.node_added.connect(_on_world_node_added)
    _configure_player_shadow_receiver()
    _apply_static_geometry_shadow_state()
    _create_lamp_bulb_glow_batch()
    clock_hours = fposmod(initial_time_hours, 24.0)
    update_sun_shadow_transform()
    update_visual_state(1.0)


func set_camera(target_camera: Camera3D) -> void:
    _camera = target_camera
    _update_player_local_light_anchor()
    _update_local_lights()
    _update_local_light_shadows()


func _lamp_screen_score(lamp: OmniLight3D) -> float:
    if not is_instance_valid(_camera):
        return lamp.global_position.distance_to(_player.global_position) + 20.0
    var to_lamp := lamp.global_position - _camera.global_position
    var distance := to_lamp.length()
    if distance <= 0.001 or _camera.is_position_behind(lamp.global_position):
        return INF
    var screen_position := _camera.unproject_position(lamp.global_position)
    if not _camera.get_viewport().get_visible_rect().grow(48.0).has_point(screen_position):
        return INF
    var forward := -_camera.global_transform.basis.z.normalized()
    var facing := clampf(forward.dot(to_lamp / distance), -1.0, 1.0)
    var player_distance := lamp.global_position.distance_to(_player.global_position)
    return distance + (1.0 - facing) * 18.0 + player_distance * 0.08


func _camera_lamp_fade(player_distance: float) -> float:
    return STREET_LAMP_VIEW_INTENSITY * smoothstep(
        STREET_LAMP_DEACTIVATE_RADIUS,
        STREET_LAMP_VIEW_FADE_DISTANCE,
        player_distance
    )


func _create_lamp_bulb_glow_batch() -> void:
    if is_instance_valid(_lamp_bulb_glow_instance):
        return
    var bulb_mesh := SphereMesh.new()
    bulb_mesh.radius = 0.11
    bulb_mesh.height = 0.22
    bulb_mesh.radial_segments = 8
    bulb_mesh.rings = 5

    _lamp_bulb_glow_multimesh = MultiMesh.new()
    _lamp_bulb_glow_multimesh.transform_format = MultiMesh.TRANSFORM_3D
    _lamp_bulb_glow_multimesh.use_custom_data = true
    _lamp_bulb_glow_multimesh.mesh = bulb_mesh
    _lamp_bulb_glow_multimesh.instance_count = LAMP_LOCAL_LIGHT_BUDGET
    _lamp_bulb_glow_multimesh.visible_instance_count = 0
    # The overlay follows the player, but camera-visible lamps can be much
    # farther away than the local illumination radius. Keep the single bounded
    # MultiMesh cull region wide enough for the camera-visible admission range.
    _lamp_bulb_glow_multimesh.custom_aabb = AABB(
        Vector3(-STREET_LAMP_GLOW_BOUNDS_RADIUS, -6.0, -STREET_LAMP_GLOW_BOUNDS_RADIUS),
        Vector3(STREET_LAMP_GLOW_BOUNDS_RADIUS * 2.0, 24.0, STREET_LAMP_GLOW_BOUNDS_RADIUS * 2.0)
    )

    var glow_shader := Shader.new()
    glow_shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;

varying vec4 bulb_color_energy;

void vertex() {
    bulb_color_energy = INSTANCE_CUSTOM;
}

void fragment() {
    vec3 bulb_color = bulb_color_energy.rgb;
    float glow_energy = clamp(bulb_color_energy.a, 0.0, 1.0);
    ALBEDO = bulb_color;
    EMISSION = bulb_color * glow_energy * 2.2;
    ALPHA = glow_energy * 0.82;
}
"""
    var glow_material := ShaderMaterial.new()
    glow_material.shader = glow_shader

    _lamp_bulb_glow_instance = MultiMeshInstance3D.new()
    _lamp_bulb_glow_instance.name = "NearbyStreetLampBulbGlows"
    _lamp_bulb_glow_instance.multimesh = _lamp_bulb_glow_multimesh
    _lamp_bulb_glow_instance.material_override = glow_material
    _lamp_bulb_glow_instance.layers = 1
    _lamp_bulb_glow_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _lamp_bulb_glow_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    _lamp_bulb_glow_instance.visible = false
    add_child(_lamp_bulb_glow_instance)


func _update_lamp_bulb_glows(selected_lamp_ids: Dictionary, night_amount: float) -> void:
    if not is_instance_valid(_lamp_bulb_glow_instance) or _lamp_bulb_glow_multimesh == null:
        return
    var count := 0
    if _player != null:
        # Keep the MultiMesh origin at the player and store every bulb offset
        # relative to that origin. This avoids stale/world-root transforms when
        # streamed streetlights are reparented into their owning chunk.
        _lamp_bulb_glow_instance.global_position = _player.global_position
    if night_amount > 0.01 and _player != null:
        for lamp in _lamps:
            if count >= LAMP_LOCAL_LIGHT_BUDGET:
                break
            if not is_instance_valid(lamp) or lamp.light_energy <= 0.01:
                continue
            if not selected_lamp_ids.has(lamp.get_instance_id()):
                continue
            var distance := Vector2(
                lamp.global_position.x - _player.global_position.x,
                lamp.global_position.z - _player.global_position.z
            ).length()
            var activation_mode := String(selected_lamp_ids.get(lamp.get_instance_id(), ""))
            var fade := (
                1.0 - smoothstep(STREET_LAMP_FULL_INTENSITY_RADIUS, STREET_LAMP_DEACTIVATE_RADIUS, distance)
                if activation_mode == "player"
                else _camera_lamp_fade(distance)
            )
            var local_bulb_position := lamp.global_position - _lamp_bulb_glow_instance.global_position
            var instance_transform := Transform3D(
                Basis.IDENTITY.scaled(Vector3.ONE * 1.45),
                local_bulb_position
            )
            _lamp_bulb_glow_multimesh.set_instance_transform(count, instance_transform)
            _lamp_bulb_glow_multimesh.set_instance_custom_data(
                count,
                Color(lamp.light_color.r, lamp.light_color.g, lamp.light_color.b, night_amount * fade)
            )
            count += 1
    _lamp_bulb_glow_multimesh.visible_instance_count = count
    _lamp_bulb_glow_instance.visible = count > 0


func get_active_lamp_bulb_glow_count() -> int:
    if _lamp_bulb_glow_multimesh == null:
        return 0
    return _lamp_bulb_glow_multimesh.visible_instance_count


func _update_local_lights() -> void:
    if _player == null:
        return

    var ranked: Array[Dictionary] = []
    for lamp in _lamps:
        if not is_instance_valid(lamp):
            continue
        var instance_id := lamp.get_instance_id()
        var player_distance := Vector2(
            lamp.global_position.x - _player.global_position.x,
            lamp.global_position.z - _player.global_position.z
        ).length()
        var previous_mode := String(_active_lamp_ids.get(instance_id, ""))
        var was_active := not previous_mode.is_empty()
        # Previously selected camera lamps enter the local fade at its outer
        # edge, overlapping the camera fade instead of leaving a dark handoff.
        var player_radius := STREET_LAMP_DEACTIVATE_RADIUS if was_active else STREET_LAMP_ACTIVATE_RADIUS

        if player_distance <= STREET_LAMP_DEACTIVATE_RADIUS:
            if player_distance <= player_radius:
                var player_fade := 1.0 - smoothstep(
                    STREET_LAMP_FULL_INTENSITY_RADIUS,
                    STREET_LAMP_DEACTIVATE_RADIUS,
                    player_distance
                )
                # Retain a previously selected lamp while its local fade is
                # below the visibility cutoff. Dropping it here loses its previous
                # mode on the next frame and collapses hysteresis to 10 m.
                if player_fade > 0.012 or was_active:
                    # Player-near fixtures always outrank distant camera-visible bulbs.
                    ranked.append({
                        "light": lamp,
                        "score": player_distance,
                        "mode": "player"
                    })
            # Do not let a near lamp jump into the distant camera mode when
            # its local 6–12 m fade reaches zero.
            continue

        if not is_instance_valid(_camera):
            continue
        var camera_distance := _camera.global_position.distance_to(lamp.global_position)
        var view_radius := STREET_LAMP_VIEW_RADIUS
        if was_active:
            view_radius += STREET_LAMP_VIEW_HYSTERESIS_RADIUS
        view_radius = minf(view_radius, _camera.far)
        var screen_score := _lamp_screen_score(lamp)
        var camera_fade := _camera_lamp_fade(player_distance)
        if camera_distance <= view_radius and is_finite(screen_score) and camera_fade > 0.012:
            ranked.append({
                "light": lamp,
                "score": 1000.0 + screen_score,
                "mode": "camera"
            })

    ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        return float(a["score"]) < float(b["score"])
    )
    var selected: Dictionary = {}
    for index in range(mini(LAMP_LOCAL_LIGHT_BUDGET, ranked.size())):
        var selected_light := ranked[index]["light"] as OmniLight3D
        selected[selected_light.get_instance_id()] = String(ranked[index]["mode"])
    _active_lamp_ids = selected

    var night := 1.0 - daylight_level
    for lamp in _lamps:
        if not is_instance_valid(lamp):
            continue
        var instance_id := lamp.get_instance_id()
        var distance := Vector2(
            lamp.global_position.x - _player.global_position.x,
            lamp.global_position.z - _player.global_position.z
        ).length()
        var activation_mode := String(selected.get(instance_id, ""))
        var fade := 0.0
        if activation_mode == "player":
            fade = 1.0 - smoothstep(STREET_LAMP_FULL_INTENSITY_RADIUS, STREET_LAMP_DEACTIVATE_RADIUS, distance)
        elif activation_mode == "camera":
            fade = _camera_lamp_fade(distance)
        var energy := 2.35 * night * fade
        # Only the bounded selected set is visible to the Mobile renderer.
        # Camera-visible bulbs keep a subdued emission; near bulbs retain their
        # distance fade so street illumination blends smoothly around the player.
        var active := (
            not activation_mode.is_empty()
            and night > 0.01
            and energy > 0.01
            and night * fade > 0.012
        )
        lamp.visible = active
        lamp.light_energy = energy if active else 0.0
    _update_lamp_bulb_glows(selected, night)


func clear_streamed_world() -> void:
    _lamps.clear()
    _accent_lights.clear()
    _traffic_signal_groups.clear()
    _window_glow_materials.clear()
    _sign_glow_materials.clear()
    _lamp_glow_materials.clear()
    _active_lamp_ids.clear()
    if _lamp_bulb_glow_multimesh != null:
        _lamp_bulb_glow_multimesh.visible_instance_count = 0
    if is_instance_valid(_lamp_bulb_glow_instance):
        _lamp_bulb_glow_instance.visible = false


func register_streamed_root(chunk_root: Node3D) -> void:
    if not is_instance_valid(chunk_root):
        return
    var nodes: Array[Node] = [chunk_root]
    nodes.append_array(chunk_root.find_children("*", "", true, false))
    for node in nodes:
        if node is OmniLight3D:
            var light := node as OmniLight3D
            if light.is_in_group("world_street_lamp_light") and not _lamps.has(light):
                _lamps.append(light)
                light.shadow_enabled = false
            elif light.is_in_group("world_accent_light") and not _accent_lights.has(light):
                _accent_lights.append(light)
                light.shadow_enabled = false
        if node is MeshInstance3D:
            var mesh_node := node as MeshInstance3D
            var material := mesh_node.material_override as StandardMaterial3D
            if material != null:
                if (material.has_meta("world_window_glow_material") or mesh_node.is_in_group("world_window_glow_material")) and not _window_glow_materials.has(material):
                    _window_glow_materials.append(material)
                if (material.has_meta("world_sign_glow_material") or mesh_node.is_in_group("world_sign_glow_material")) and not _sign_glow_materials.has(material):
                    _sign_glow_materials.append(material)
                if (material.has_meta("world_lamp_glow_material") or mesh_node.is_in_group("world_lamp_glow_material")) and not _lamp_glow_materials.has(material):
                    _lamp_glow_materials.append(material)
        if node.is_in_group("traffic_signal_model"):
            _register_traffic_signal(node as Node3D)


func _get_glow_material_ids_outside_root(chunk_root: Node3D, group_name: String) -> Dictionary:
    var material_ids: Dictionary = {}
    if not is_inside_tree():
        return material_ids
    for node in get_tree().get_nodes_in_group(group_name):
        if not is_instance_valid(node) or node == chunk_root or chunk_root.is_ancestor_of(node):
            continue
        var mesh_node := node as MeshInstance3D
        if mesh_node == null:
            continue
        var material := mesh_node.material_override as StandardMaterial3D
        if material != null:
            material_ids[material.get_instance_id()] = true
    return material_ids


func unregister_streamed_root(chunk_root: Node3D) -> void:
    if not is_instance_valid(chunk_root):
        return
    # Glow materials are cached by color and can be shared by several resident
    # chunks. Remove a material from the controller only when no mesh outside
    # the root being released still references it.
    var retained_window_materials := _get_glow_material_ids_outside_root(
        chunk_root, "world_window_glow_material"
    )
    var retained_sign_materials := _get_glow_material_ids_outside_root(
        chunk_root, "world_sign_glow_material"
    )
    var retained_lamp_materials := _get_glow_material_ids_outside_root(
        chunk_root, "world_lamp_glow_material"
    )
    var nodes: Array[Node] = [chunk_root]
    nodes.append_array(chunk_root.find_children("*", "", true, false))
    for node in nodes:
        if node is OmniLight3D:
            var light := node as OmniLight3D
            light.shadow_enabled = false
            light.light_energy = 0.0
            light.visible = false
            var instance_id := light.get_instance_id()
            _active_lamp_ids.erase(instance_id)
            _lamps.erase(light)
            _accent_lights.erase(light)
        if node is MeshInstance3D:
            var material := (node as MeshInstance3D).material_override as StandardMaterial3D
            if material != null:
                var material_id := material.get_instance_id()
                if not retained_window_materials.has(material_id):
                    _window_glow_materials.erase(material)
                if not retained_sign_materials.has(material_id):
                    _sign_glow_materials.erase(material)
                if not retained_lamp_materials.has(material_id):
                    _lamp_glow_materials.erase(material)
        if node.is_in_group("traffic_signal_model"):
            _unregister_traffic_signal(node)
    _update_local_lights()
    _update_player_local_light()


func get_loaded_lamp_count() -> int:
    return _lamps.size()


func get_active_lamp_count() -> int:
    var count := 0
    for lamp in _lamps:
        if is_instance_valid(lamp) and lamp.visible and lamp.light_energy > 0.01:
            count += 1
    return count


func get_loaded_signal_count() -> int:
    return _traffic_signal_groups.size()


func _register_traffic_signal(signal_root: Node3D) -> void:
    if not is_instance_valid(signal_root):
        return
    for existing in _traffic_signal_groups:
        if existing.get("root") == signal_root:
            return
    var red_bulb := signal_root.get_node_or_null("RedSignalLens") as MeshInstance3D
    var amber_bulb := signal_root.get_node_or_null("AmberSignalLens") as MeshInstance3D
    var green_bulb := signal_root.get_node_or_null("GreenSignalLens") as MeshInstance3D
    var point_light := signal_root.get_node_or_null("SignalPointLight") as OmniLight3D
    if red_bulb == null or amber_bulb == null or green_bulb == null or point_light == null:
        return
    var red_material := red_bulb.material_override as StandardMaterial3D
    var amber_material := amber_bulb.material_override as StandardMaterial3D
    var green_material := green_bulb.material_override as StandardMaterial3D
    if red_material == null or amber_material == null or green_material == null:
        return
    _traffic_signal_groups.append({
        "root": signal_root,
        "red_material": red_material,
        "amber_material": amber_material,
        "green_material": green_material,
        "bulbs": [red_bulb, amber_bulb, green_bulb],
        "point_light": point_light,
        "position": signal_root.global_position,
        "phase_offset": float(signal_root.get_meta("signal_phase_offset", 0.0))
    })


func _unregister_traffic_signal(signal_root: Node) -> void:
    for index in range(_traffic_signal_groups.size() - 1, -1, -1):
        if _traffic_signal_groups[index].get("root") == signal_root:
            _traffic_signal_groups.remove_at(index)


func tick(delta: float) -> void:
    _update_player_local_light_anchor()
    if not is_finite(delta) or delta <= 0.0:
        return
    clock_hours = fposmod(clock_hours + delta * 0.08, 24.0)
    update_sun_shadow_transform()
    _lighting_update_accumulator += delta
    if _lighting_update_accumulator >= LIGHTING_UPDATE_INTERVAL:
        var lighting_delta := minf(_lighting_update_accumulator, 0.5)
        _lighting_update_accumulator = 0.0
        update_visual_state(lighting_delta)


func set_time_hours(value: float) -> void:
    if not is_finite(value):
        return
    clock_hours = fposmod(value, 24.0)
    update_sun_shadow_transform()


func advance_game_seconds(game_seconds: float) -> void:
    if not is_finite(game_seconds) or game_seconds <= 0.0:
        return
    set_time_hours(clock_hours + game_seconds / 3600.0)
    _sky_update_accumulator = 1.0
    update_visual_state(1.0)


func set_shadows_enabled(enabled: bool) -> void:
    _shadows_enabled = enabled
    if is_instance_valid(_sun):
        _sun.shadow_enabled = enabled
    _configure_player_shadow_receiver()
    _apply_static_geometry_shadow_state()
    # Local Omni/Spot maps intentionally remain disabled on Mobile in both
    # states. The setting controls only the shared directional world shadows.
    _update_local_light_shadows()


func _apply_static_batch_shadow_state(batch: GeometryInstance3D) -> void:
    if not is_instance_valid(batch):
        return
    var flat_overlay := (
        batch.is_in_group("surface_road_marking")
        or batch.is_in_group("surface_crosswalk")
        or bool(batch.get_meta("flat_paint_overlay", false))
    )
    var shadow_allowed := bool(batch.get_meta("static_shadow_batch", not flat_overlay))
    if flat_overlay:
        shadow_allowed = false
    batch.cast_shadow = (
        GeometryInstance3D.SHADOW_CASTING_SETTING_ON
        if _shadows_enabled and shadow_allowed
        else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    )


func _apply_static_geometry_shadow_state() -> void:
    for value in get_tree().get_nodes_in_group("static_merged_batch"):
        var batch := value as GeometryInstance3D
        if batch != null:
            _apply_static_batch_shadow_state(batch)


func _on_world_node_added(node: Node) -> void:
    var batch := node as GeometryInstance3D
    if batch == null or not batch.is_in_group("static_merged_batch"):
        return
    _apply_static_batch_shadow_state(batch)


func update_sun_shadow_transform() -> void:
    if _sun == null:
        return
    _sun.shadow_enabled = _shadows_enabled
    var angle := (clock_hours - 6.0) / 24.0 * TAU
    var elevation := sin(angle)
    # Reuse the one directional shadow map as moonlight after sunset. Point
    # the source back above the horizon instead of leaving the light below it;
    # local Omni/Spot shadow maps remain disabled for the Mobile renderer.
    var source_angle := angle
    var source_elevation := elevation
    if elevation < 0.0:
        source_angle += PI
        source_elevation = absf(elevation)
    _sun.rotation_degrees = Vector3(
        -65.0 * source_elevation,
        -35.0 + cos(source_angle) * 70.0,
        0.0
    )


func update_visual_state(delta: float) -> void:
    if _player == null or _sun == null or _world_environment == null or _sky_material == null:
        return

    var angle := (clock_hours - 6.0) / 24.0 * TAU
    var elevation := sin(angle)
    var daylight := clampf((elevation + 0.12) / 0.52, 0.0, 1.0)
    daylight = daylight * daylight * (3.0 - 2.0 * daylight)
    daylight_level = daylight
    var twilight := 1.0 - clampf(absf(elevation) / 0.48, 0.0, 1.0)
    var night := 1.0 - daylight
    update_sun_shadow_transform()

    if is_instance_valid(_panorama):
        _panorama.set_day_night(twilight, night)
    _player.set_world_illumination(daylight)
    _configure_player_shadow_receiver()

    var day_top := Color("#466d8b")
    var dusk_top := Color("#263553")
    var night_top := Color("#080f20")
    var day_horizon := Color("#c9a18a")
    var dusk_horizon := Color("#c17862")
    var night_horizon := Color("#172137")

    _world_environment.ambient_light_color = (
        Color("#182237").lerp(Color("#66504c"), twilight).lerp(Color("#b2c1ad"), daylight)
    )
    _world_environment.ambient_light_energy = lerpf(0.08, 0.68, daylight)

    _sky_update_accumulator += maxf(delta, 0.0)
    if _sky_update_accumulator >= 1.0:
        _sky_update_accumulator = fmod(_sky_update_accumulator, 1.0)
        _sky_material.set_shader_parameter(
            "sky_top_color",
            night_top.lerp(dusk_top, twilight).lerp(day_top, daylight)
        )
        _sky_material.set_shader_parameter(
            "sky_horizon_color",
            night_horizon.lerp(dusk_horizon, twilight).lerp(day_horizon, daylight)
        )
        _sky_material.set_shader_parameter("sky_energy_multiplier", lerpf(0.24, 1.0, daylight))
        _sky_material.set_shader_parameter("skyline_night", night)

    _world_environment.tonemap_exposure = lerpf(0.76, 1.0, daylight)
    _world_environment.adjustment_saturation = lerpf(0.84, 1.08, daylight)

    _sun.light_color = (
        Color("#9ab7e8").lerp(Color("#e98d68"), twilight).lerp(Color("#fff0d0"), daylight)
    )
    # Keep one low-energy directional source through the night so world
    # geometry and the real alpha-cut player sprite retain coherent shadows.
    # Local lights continue to use no shadow maps, preserving the mobile budget.
    _sun.light_energy = lerpf(0.14, 1.35, daylight)
    _sun.shadow_enabled = _shadows_enabled

    _update_local_lights()

    # Clear every previous accent selection before ranking. A light that
    # moved behind/outside the camera receives an infinite screen score and
    # is omitted from ranked_accents; without this reset it would keep its
    # previous energy and violate the one-light Mobile budget.
    for light in _accent_lights:
        if is_instance_valid(light):
            light.visible = false
            light.light_energy = 0.0

    var ranked_accents: Array[Dictionary] = []
    for light in _accent_lights:
        if is_instance_valid(light):
            var score := _lamp_screen_score(light)
            if is_finite(score):
                ranked_accents.append({"light": light, "distance": score})
    ranked_accents.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        return float(a["distance"]) < float(b["distance"])
    )
    for accent_index in range(ranked_accents.size()):
        var light := ranked_accents[accent_index]["light"] as OmniLight3D
        var source_energy := float(light.get_meta("night_energy", 0.0))
        var accent_is_active: bool = accent_index < ACCENT_LOCAL_LIGHT_BUDGET and night > 0.01
        light.visible = accent_is_active
        light.light_energy = source_energy * night if accent_is_active else 0.0

    # Bulb emission is toggled per fixture by _update_local_lights().
    # No city-wide emissive pool or global lamp material is enabled at night.
    if _streetlamp_pool_material != null:
        _streetlamp_pool_material.set_shader_parameter("night_amount", 0.0)
    for material in _window_glow_materials:
        if is_instance_valid(material):
            material.emission_energy_multiplier = lerpf(0.10, 2.8, night)
    for material in _sign_glow_materials:
        if is_instance_valid(material):
            material.emission_energy_multiplier = lerpf(0.10, 3.0, night)

    _update_traffic_signals(delta, night)
    _update_player_local_light()
    _update_local_light_shadows()


func _configure_player_shadow_receiver() -> void:
    if _player == null or not is_instance_valid(_player.sprite):
        return
    # The camera-facing alpha-cut billboard must remain lit by the world sun,
    # receive its directional shadows, and keep a two-sided silhouette.
    _player.sprite.shaded = true
    _player.sprite.double_sided = true
    _player.sprite.layers = _player.sprite.layers | 1
    _player.sprite.cast_shadow = (
        GeometryInstance3D.SHADOW_CASTING_SETTING_ON
        if _shadows_enabled
        else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    )


func _update_player_local_light_anchor() -> void:
    if (
        _player == null
        or not is_instance_valid(_player.sprite)
        or not is_instance_valid(_player.local_light_fill)
    ):
        return
    # Sprite3D billboard rotation is applied to the rendered quad, not as a
    # stable parent transform for child lights. Keep the isolated fill source
    # on the camera-facing side of the visible alpha-cut plane explicitly.
    var toward_camera := Vector3.BACK
    if is_instance_valid(_camera):
        var camera_basis: Basis = _camera.global_transform.basis.orthonormalized()
        toward_camera = camera_basis.z.normalized()
    _player.local_light_fill.global_position = (
        _player.sprite.global_position + toward_camera * CHARACTER_FILL_CAMERA_OFFSET
    )


func _update_player_local_light() -> void:
    if _player == null:
        return
    _update_player_local_light_anchor()
    var best_energy := 0.0
    var best_color := Color("#ffffff")
    var night := 1.0 - daylight_level

    # World-light admission is camera-aware to stay inside Mobile's per-mesh
    # light budget. Character fill is different: its source must be determined
    # from player-space proximity, or rotating the camera changes the actor's
    # apparent illumination while the actor itself remains stationary.
    for lamp in _lamps:
        if not is_instance_valid(lamp):
            continue
        var player_distance := Vector2(
            lamp.global_position.x - _player.global_position.x,
            lamp.global_position.z - _player.global_position.z
        ).length()
        if player_distance > STREET_LAMP_DEACTIVATE_RADIUS:
            continue
        var player_fade := 1.0 - smoothstep(
            STREET_LAMP_FULL_INTENSITY_RADIUS,
            STREET_LAMP_DEACTIVATE_RADIUS,
            player_distance
        )
        var source_energy := 2.35 * night * player_fade
        var distance_to_player := lamp.global_position.distance_to(_player.global_position)
        var influence := clampf(
            1.0 - distance_to_player / maxf(0.1, lamp.omni_range),
            0.0,
            1.0
        )
        var strength := source_energy * influence
        if strength > best_energy:
            best_energy = strength
            best_color = lamp.light_color

    # Accent fixtures also retain a player-distance contribution independent
    # of whether their world light was admitted by the current camera view.
    for light in _accent_lights:
        if not is_instance_valid(light):
            continue
        var source_energy := float(light.get_meta("night_energy", 0.0)) * night
        var distance_to_player := light.global_position.distance_to(_player.global_position)
        var influence := clampf(
            1.0 - distance_to_player / maxf(0.1, light.omni_range),
            0.0,
            1.0
        )
        var strength := source_energy * influence
        if strength > best_energy:
            best_energy = strength
            best_color = light.light_color

    # Traffic signals keep their phase colour for character fill even when
    # their world OmniLight is culled because the camera is facing elsewhere.
    for group in _traffic_signal_groups:
        var signal_light := group.get("point_light") as OmniLight3D
        if not is_instance_valid(signal_light):
            continue
        var phase := fposmod(
            _traffic_signal_clock + float(group.get("phase_offset", 0.0)),
            18.0
        )
        var signal_color := (
            Color("#48f08a") if phase < 7.0
            else Color("#ffb52f") if phase < 9.0
            else Color("#ff3434")
        )
        var source_energy := 0.72 * maxf(night, 0.28)
        var distance_to_player := signal_light.global_position.distance_to(_player.global_position)
        var influence := clampf(
            1.0 - distance_to_player / maxf(0.1, signal_light.omni_range),
            0.0,
            1.0
        )
        var strength := source_energy * influence
        if strength > best_energy:
            best_energy = strength
            best_color = signal_color

    _player.set_local_light(best_color, clampf(best_energy * 1.25, 0.0, 1.8))


func _update_traffic_signals(delta: float, night: float) -> void:
    _traffic_signal_clock = fposmod(_traffic_signal_clock + maxf(delta, 0.0), 18.0)
    if _traffic_signal_groups.is_empty():
        return

    var ranked_signals: Array[Dictionary] = []
    for group in _traffic_signal_groups:
        var signal_position: Vector3 = group["position"]
        var signal_light := group.get("point_light") as OmniLight3D
        if not is_instance_valid(signal_light):
            continue
        var signal_score := _lamp_screen_score(signal_light)
        if is_finite(signal_score):
            ranked_signals.append({
                "group": group,
                "distance": signal_score
            })
    ranked_signals.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        return float(a["distance"]) < float(b["distance"])
    )
    var active_signal_ids: Dictionary = {}
    for signal_index in range(mini(TRAFFIC_SIGNAL_LOCAL_LIGHT_BUDGET, ranked_signals.size())):
        var selected_group: Dictionary = ranked_signals[signal_index]["group"]
        var selected_light := selected_group.get("point_light") as OmniLight3D
        if is_instance_valid(selected_light):
            active_signal_ids[selected_light.get_instance_id()] = true

    for group in _traffic_signal_groups:
        var phase := fposmod(_traffic_signal_clock + float(group["phase_offset"]), 18.0)
        var red_on := phase >= 9.0
        var amber_on := phase >= 7.0 and phase < 9.0
        var green_on := phase < 7.0

        var red_material := group["red_material"] as StandardMaterial3D
        var amber_material := group["amber_material"] as StandardMaterial3D
        var green_material := group["green_material"] as StandardMaterial3D
        if red_material != null:
            red_material.emission_energy_multiplier = 3.4 if red_on else 0.10
        if amber_material != null:
            amber_material.emission_energy_multiplier = 3.4 if amber_on else 0.10
        if green_material != null:
            green_material.emission_energy_multiplier = 3.4 if green_on else 0.10

        var point_light := group["point_light"] as OmniLight3D
        var signal_position: Vector3 = group["position"]
        var is_near := is_instance_valid(point_light) and active_signal_ids.has(point_light.get_instance_id())
        if is_instance_valid(point_light):
            point_light.visible = is_near
            if is_near:
                point_light.light_color = (
                    Color("#48f08a") if green_on
                    else Color("#ffb52f") if amber_on
                    else Color("#ff3434")
                )
                point_light.light_energy = 0.72 * maxf(night, 0.28)
            else:
                point_light.light_energy = 0.0



func _get_registered_local_omni_lights() -> Array[OmniLight3D]:
    var result: Array[OmniLight3D] = []
    for lamp in _lamps:
        if is_instance_valid(lamp) and not result.has(lamp):
            result.append(lamp)
    for light in _accent_lights:
        if is_instance_valid(light) and not result.has(light):
            result.append(light)
    for group in _traffic_signal_groups:
        var signal_light := group.get("point_light") as OmniLight3D
        if is_instance_valid(signal_light) and not result.has(signal_light):
            result.append(signal_light)
    return result


func _update_local_light_shadows() -> void:
    # Local Omni and player SpotLight shadow maps caused detached-looking
    # night silhouettes and unstable mobile frame times. Keep local sources
    # unshadowed; directional sunlight remains the only world shadow source.
    for light in _get_registered_local_omni_lights():
        if is_instance_valid(light):
            light.shadow_enabled = false
    if _player != null and is_instance_valid(_player.flashlight):
        _player.flashlight.shadow_enabled = false


func get_active_shadowed_local_light_count() -> int:
    return 0


func get_nearest_lamp_distance() -> float:
    if _player == null:
        return INF
    var nearest := INF
    for lamp in _lamps:
        if is_instance_valid(lamp):
            var distance := Vector2(
                lamp.global_position.x - _player.global_position.x,
                lamp.global_position.z - _player.global_position.z
            ).length()
            nearest = minf(nearest, distance)
    return nearest
