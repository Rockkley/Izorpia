class_name WorldDayNightCycle
extends Node

const LIGHTING_UPDATE_INTERVAL := 0.35
# Godot Mobile has separate per-mesh limits: 8 OmniLights and 8 SpotLights.
# The player flashlight uses the SpotLight budget; local world bulbs use Omni.
const MOBILE_MAX_OMNI_LIGHTS_PER_MESH := 8
const MOBILE_MAX_SPOT_LIGHTS_PER_MESH := 8
const TRAFFIC_SIGNAL_LOCAL_LIGHT_BUDGET := 1
const ACCENT_LOCAL_LIGHT_BUDGET := 1
# Real-time Omni shadows cost considerably more than lighting alone. Keep a
# small camera-directed shadow budget; the player flashlight is a separate SpotLight.
const MOBILE_LOCAL_OMNI_SHADOW_BUDGET := 2
# Allocate the complete, known world Omni budget instead of globally turning
# most nearby street lamps off. The player contributes two SpotLights separately.
const LAMP_LOCAL_LIGHT_BUDGET := MOBILE_MAX_OMNI_LIGHTS_PER_MESH - TRAFFIC_SIGNAL_LOCAL_LIGHT_BUDGET - ACCENT_LOCAL_LIGHT_BUDGET

var clock_hours := 9.0
var daylight_level := 1.0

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
    clock_hours = fposmod(initial_time_hours, 24.0)
    update_sun_shadow_transform()
    update_visual_state(1.0)


func set_camera(target_camera: Camera3D) -> void:
    _camera = target_camera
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


func _update_local_lights() -> void:
    if _player == null:
        return
    var ranked: Array[Dictionary] = []
    for lamp in _lamps:
        if not is_instance_valid(lamp):
            continue
        var score := _lamp_screen_score(lamp)
        if is_finite(score):
            ranked.append({"light": lamp, "score": score})
    ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        return float(a["score"]) < float(b["score"])
    )
    var selected: Dictionary = {}
    for index in range(mini(LAMP_LOCAL_LIGHT_BUDGET, ranked.size())):
        selected[(ranked[index]["light"] as OmniLight3D).get_instance_id()] = true
    var night := 1.0 - daylight_level
    for lamp in _lamps:
        if not is_instance_valid(lamp):
            continue
        var active := selected.has(lamp.get_instance_id()) and night > 0.01
        lamp.visible = active
        lamp.light_energy = 2.35 * night if active else 0.0


func clear_streamed_world() -> void:
    _lamps.clear()
    _accent_lights.clear()
    _traffic_signal_groups.clear()
    _window_glow_materials.clear()
    _sign_glow_materials.clear()
    _lamp_glow_materials.clear()
    if is_instance_valid(_lamp_glow_material):
        _lamp_glow_materials.append(_lamp_glow_material)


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
            elif light.is_in_group("world_accent_light") and not _accent_lights.has(light):
                _accent_lights.append(light)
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


func unregister_streamed_root(chunk_root: Node3D) -> void:
    if not is_instance_valid(chunk_root):
        return
    var nodes: Array[Node] = [chunk_root]
    nodes.append_array(chunk_root.find_children("*", "", true, false))
    for node in nodes:
        if node is OmniLight3D:
            var light := node as OmniLight3D
            light.shadow_enabled = false
            _lamps.erase(light)
            _accent_lights.erase(light)
        if node is MeshInstance3D:
            var material := (node as MeshInstance3D).material_override as StandardMaterial3D
            if material != null:
                _window_glow_materials.erase(material)
                _sign_glow_materials.erase(material)
                _lamp_glow_materials.erase(material)
        if node.is_in_group("traffic_signal_model"):
            _unregister_traffic_signal(node)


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


func update_sun_shadow_transform() -> void:
    if _sun == null:
        return
    var angle := (clock_hours - 6.0) / 24.0 * TAU
    var elevation := sin(angle)
    _sun.rotation_degrees = Vector3(-65.0 * elevation, -35.0 + cos(angle) * 70.0, 0.0)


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

    if is_instance_valid(_panorama):
        _panorama.set_day_night(twilight, night)
    _player.set_world_illumination(daylight)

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
    _sun.light_energy = 1.35 * daylight
    _sun.shadow_enabled = daylight > 0.035

    _update_local_lights()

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

    for material in _lamp_glow_materials:
        if is_instance_valid(material):
            material.emission_energy_multiplier = night * 3.8
    if is_instance_valid(_lamp_glow_material) and not _lamp_glow_materials.has(_lamp_glow_material):
        _lamp_glow_material.emission_energy_multiplier = night * 3.8
    if _streetlamp_pool_material != null:
        _streetlamp_pool_material.set_shader_parameter("night_amount", night)
    for material in _window_glow_materials:
        if is_instance_valid(material):
            material.emission_energy_multiplier = lerpf(0.10, 2.8, night)
    for material in _sign_glow_materials:
        if is_instance_valid(material):
            material.emission_energy_multiplier = lerpf(0.10, 3.0, night)

    _update_traffic_signals(delta, night)
    _update_player_local_light()
    _update_local_light_shadows()


func _update_player_local_light() -> void:
    var best_energy := 0.0
    var best_color := Color("#ffffff")

    for lamp in _lamps:
        if not is_instance_valid(lamp) or lamp.light_energy <= 0.01:
            continue
        var distance_to_player := lamp.global_position.distance_to(_player.global_position)
        var influence := clampf(1.0 - distance_to_player / maxf(0.1, lamp.omni_range), 0.0, 1.0)
        var strength := lamp.light_energy * influence * influence
        if strength > best_energy:
            best_energy = strength
            best_color = lamp.light_color

    for light in _accent_lights:
        if not is_instance_valid(light) or light.light_energy <= 0.01:
            continue
        var distance_to_player := light.global_position.distance_to(_player.global_position)
        var influence := clampf(1.0 - distance_to_player / maxf(0.1, light.omni_range), 0.0, 1.0)
        var strength := light.light_energy * influence * influence
        if strength > best_energy:
            best_energy = strength
            best_color = light.light_color

    for group in _traffic_signal_groups:
        var signal_light := group.get("point_light") as OmniLight3D
        if not is_instance_valid(signal_light) or signal_light.light_energy <= 0.01:
            continue
        var distance_to_player := signal_light.global_position.distance_to(_player.global_position)
        var influence := clampf(1.0 - distance_to_player / maxf(0.1, signal_light.omni_range), 0.0, 1.0)
        var strength := signal_light.light_energy * influence * influence
        if strength > best_energy:
            best_energy = strength
            best_color = signal_light.light_color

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
    var registered_lights := _get_registered_local_omni_lights()
    var night_amount := 1.0 - daylight_level
    if night_amount <= 0.01:
        for light in registered_lights:
            if light.shadow_enabled:
                light.shadow_enabled = false
        return

    var candidates: Array[Dictionary] = []
    for light in registered_lights:
        if not light.visible or light.light_energy <= 0.01:
            continue
        var score := _lamp_screen_score(light)
        if is_finite(score):
            candidates.append({"light": light, "score": score})

    candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        return float(a["score"]) < float(b["score"])
    )

    var selected_ids: Dictionary = {}
    for index in range(mini(MOBILE_LOCAL_OMNI_SHADOW_BUDGET, candidates.size())):
        var selected_light := candidates[index]["light"] as OmniLight3D
        if is_instance_valid(selected_light):
            selected_ids[selected_light.get_instance_id()] = true

    # Keep the shadow workload bounded independently from the eight-light
    # illumination budget. The chosen pair changes with the active camera.
    for light in registered_lights:
        var should_cast := (
            light.visible
            and light.light_energy > 0.01
            and selected_ids.has(light.get_instance_id())
        )
        if light.shadow_enabled != should_cast:
            light.shadow_enabled = should_cast


func get_active_shadowed_local_light_count() -> int:
    var count := 0
    for light in _get_registered_local_omni_lights():
        if is_instance_valid(light) and light.visible and light.light_energy > 0.01 and light.shadow_enabled:
            count += 1
    return count
