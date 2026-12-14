extends Node
class_name WorldChunkStreamer

const WorldChunkBuilderScript = preload("res://scripts/world_chunk_builder.gd")
const WorldGenerationPlanScript = preload("res://scripts/world_generation_plan.gd")
const CHUNK_SIZE := 72.0
const ALWAYS_KEEP_RADIUS := 24.0
const UNLOAD_HYSTERESIS_RADIUS := 14.0
const UPDATE_INTERVAL := 0.20
const MAX_LOADS_PER_UPDATE := 2

const ROOT_DISCOVERY_GROUPS := [
    "world_streamable_root", "city_house", "city_park", "city_hospital",
    "city_public_parking", "world_tree", "traffic_signal_model",
    "street_mailbox", "street_hydrant", "street_newspaper_box",
    "street_bike_rack", "street_bin", "street_planter"
]
const AUDITED_GROUPS := [
    "world_streamable_root", "city_house", "city_park", "city_hospital",
    "city_public_parking", "world_tree", "traffic_signal_model",
    "traffic_light_support", "world_interactable", "street_mailbox",
    "street_hydrant", "street_newspaper_box", "street_bike_rack",
    "street_bin", "street_planter", "park_bench", "street_bench",
    "static_merged_batch", "surface_road", "surface_sidewalk", "surface_curb",
    "surface_road_marking", "surface_crosswalk", "light_receiver_surface",
    "house_geometry", "house_roof_detail", "house_window_detail",
    "house_cornice_detail", "house_gutter_detail", "house_garage_detail",
    "world_window_glow_material", "world_sign_glow_material",
    "world_lamp_glow_material", "world_street_lamp_light", "world_accent_light"
]

var player: Node3D
var camera: Camera3D
var day_night_cycle: WorldDayNightCycle
var visibility_distance := 160.0
var build_complete := false
var total_chunk_count := 0
var total_generated_chunk_count := 0
var total_streamable_root_count := 0
var total_merged_batch_count := 0

var _world_root: Node3D
var _generation_callback: Callable
var _chunks: Dictionary = {}
var _group_counts: Dictionary = {}
var _update_accumulator := 0.0
var _force_full_load := false
var _load_failure_count := 0
var _last_streamed_wetness := -1.0
var _refresh_in_progress := false
var _refresh_pending := false
var _pending_initial_refresh := false


func configure(
    target_player: Node3D,
    target_camera: Camera3D,
    target_day_night_cycle: WorldDayNightCycle,
    view_distance: float,
    chunk_generator: Callable
) -> void:
    player = target_player
    camera = target_camera
    day_night_cycle = target_day_night_cycle
    visibility_distance = clampf(view_distance, 80.0, 240.0)
    _generation_callback = chunk_generator
    _force_full_load = DisplayServer.get_name().to_lower().contains("headless")


func build_initial_chunks() -> void:
    if build_complete or not _generation_callback.is_valid():
        return
    _world_root = get_parent() as Node3D
    _chunks.clear()
    var coordinates := WorldGenerationPlanScript.map_chunk_coordinates()
    total_chunk_count = coordinates.size()
    for coordinate in coordinates:
        var key := WorldChunkBuilderScript.chunk_key(coordinate)
        _chunks[key] = {
            "coordinates": coordinate,
            "bounds": WorldChunkBuilderScript.chunk_bounds(coordinate),
            "path": WorldChunkBuilderScript.chunk_path(coordinate),
            "loaded_root": null,
            "fallback": false,
            "generated": false
        }
    await _refresh_chunks(true)
    _apply_weather_to_loaded_chunks(true)
    if is_instance_valid(day_night_cycle):
        day_night_cycle.update_visual_state(0.0)
    build_complete = true
    print("WORLD_CHUNK_STREAMING_READY total=%d generated=%d loaded=%d unloaded=%d batches=%d roots=%d cache_failures=%d" % [
        total_chunk_count, total_generated_chunk_count, get_loaded_chunk_count(),
        get_unloaded_chunk_count(), total_merged_batch_count,
        total_streamable_root_count, _load_failure_count
    ])


func set_visibility_distance(value: float) -> void:
    visibility_distance = clampf(value, 80.0, 240.0)
    if is_instance_valid(camera):
        camera.far = visibility_distance
    if build_complete:
        call_deferred("_refresh_chunks", false)


func get_total_group_count(group_name: String) -> int:
    return int(_group_counts.get(group_name, 0))


func get_loaded_chunk_count() -> int:
    var count := 0
    for record_value in _chunks.values():
        var record: Dictionary = record_value
        if is_instance_valid(record.get("loaded_root") as Node3D):
            count += 1
    return count


func get_unloaded_chunk_count() -> int:
    return maxi(0, total_chunk_count - get_loaded_chunk_count())


func get_chunk_cache_failure_count() -> int:
    return _load_failure_count


func get_generated_chunk_count() -> int:
    return total_generated_chunk_count


func tick(delta: float) -> void:
    if not build_complete or delta <= 0.0:
        return
    _update_accumulator += delta
    if _update_accumulator < UPDATE_INTERVAL:
        return
    _update_accumulator = 0.0
    call_deferred("_refresh_chunks", false)
    _apply_weather_to_loaded_chunks(false)


func _coordinate_distance(coordinate: Vector2i) -> float:
    if not is_instance_valid(player):
        return 0.0
    var center := Vector2(
        (float(coordinate.x) + 0.5) * CHUNK_SIZE,
        (float(coordinate.y) + 0.5) * CHUNK_SIZE
    )
    return center.distance_to(Vector2(player.global_position.x, player.global_position.z))


func _chunk_distance_to_player(record: Dictionary) -> float:
    if not is_instance_valid(player):
        return 0.0
    return _horizontal_distance_to_bounds(player.global_position, record["bounds"])


func _load_chunk(key: String, record: Dictionary) -> bool:
    var root: Node3D = null
    var path := String(record.get("path", ""))
    var was_generated := false
    if not path.is_empty() and FileAccess.file_exists(path):
        root = WorldChunkBuilderScript.instantiate_chunk(path)

    if root == null:
        if not _generation_callback.is_valid():
            _load_failure_count += 1
            return false
        var generated_value = await _generation_callback.call(record["coordinates"])
        root = generated_value as Node3D
        if not is_instance_valid(root):
            push_warning("Chunk generator returned no scene for " + key)
            _load_failure_count += 1
            return false
        was_generated = true
        var save_error: Error = WorldChunkBuilderScript.save_chunk(root, path)
        if save_error == OK:
            # Avoid a second full scene instantiation during the Android startup
            # path. Headless CI still verifies the saved PackedScene immediately.
            if DisplayServer.get_name().to_lower().contains("headless"):
                var verified_root := WorldChunkBuilderScript.instantiate_chunk(path)
                if is_instance_valid(verified_root):
                    verified_root.free()
                else:
                    push_warning("Generated chunk %s could not be verified after save; retaining it in memory." % key)
                    record["fallback"] = true
                    _load_failure_count += 1
        else:
            push_warning("Generated chunk %s could not be cached (error %d); retaining it in memory." % [key, save_error])
            record["fallback"] = true
            _load_failure_count += 1

    root.name = "WorldChunk_" + key
    _restore_chunk_runtime_links(root)
    add_child(root)
    record["loaded_root"] = root
    record["generated"] = bool(record.get("generated", false)) or was_generated
    _chunks[key] = record
    total_streamable_root_count += _count_roots_in_chunk(root)
    if was_generated:
        total_generated_chunk_count += 1
    total_merged_batch_count += _count_group_in_chunk(root, "static_merged_batch")
    if is_instance_valid(day_night_cycle):
        day_night_cycle.register_streamed_root(root)
    _apply_weather_to_root(root)
    return true


func _count_group_in_chunk(root: Node3D, group_name: String) -> int:
    var count := 1 if root.is_in_group(group_name) else 0
    for child in root.find_children("*", "Node", true, false):
        if child.is_in_group(group_name):
            count += 1
    return count


func _count_roots_in_chunk(root: Node3D) -> int:
    var count := 0
    for group_name in ROOT_DISCOVERY_GROUPS:
        count += _count_group_in_chunk(root, group_name)
    return count


func _unload_chunk(key: String, record: Dictionary) -> void:
    var root := record.get("loaded_root") as Node3D
    if not is_instance_valid(root) or bool(record.get("fallback", false)):
        return
    if is_instance_valid(day_night_cycle):
        day_night_cycle.unregister_streamed_root(root)
    root.queue_free()
    record["loaded_root"] = null
    _chunks[key] = record


func _refresh_chunks(initial: bool) -> void:
    if _refresh_in_progress:
        _refresh_pending = true
        _pending_initial_refresh = _pending_initial_refresh or initial
        return
    _refresh_in_progress = true
    var load_candidates: Array[Dictionary] = []
    for key_value in _chunks.keys():
        var key := String(key_value)
        var record: Dictionary = _chunks[key]
        var root := record.get("loaded_root") as Node3D
        var loaded := is_instance_valid(root)
        var desired := _should_load_chunk(record, loaded)
        if loaded and not desired:
            _unload_chunk(key, record)
        elif not loaded and desired:
            load_candidates.append({
                "key": key,
                "record": record,
                "distance": _chunk_distance_to_player(record)
            })
    load_candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        return float(a["distance"]) < float(b["distance"])
    )
    var load_limit := 100000 if initial else MAX_LOADS_PER_UPDATE
    var loaded_count := 0
    for candidate in load_candidates:
        if loaded_count >= load_limit:
            break
        var key := String(candidate["key"])
        var record: Dictionary = candidate["record"]
        if await _load_chunk(key, record):
            loaded_count += 1
    if is_instance_valid(day_night_cycle):
        day_night_cycle.update_visual_state(0.0)
    _refresh_in_progress = false
    if _refresh_pending:
        var next_initial := _pending_initial_refresh
        _refresh_pending = false
        _pending_initial_refresh = false
        call_deferred("_refresh_chunks", next_initial)


func _has_desired_unloaded_chunks() -> bool:
    for record_value in _chunks.values():
        var record: Dictionary = record_value
        if _should_load_chunk(record, false) and not is_instance_valid(record.get("loaded_root") as Node3D):
            return true
    return false


func _horizontal_distance_to_bounds(point: Vector3, bounds: AABB) -> float:
    var end := bounds.position + bounds.size
    var dx := maxf(maxf(bounds.position.x - point.x, 0.0), point.x - end.x)
    var dz := maxf(maxf(bounds.position.z - point.z, 0.0), point.z - end.z)
    return Vector2(dx, dz).length()

static func aabb_intersects_frustum(bounds: AABB, frustum_planes: Array[Plane]) -> bool:
    # Camera3D frustum planes face outwards: positive signed distance is outside.
    # Reject a box only when its nearest vertex is outside a frustum plane.
    for plane in frustum_planes:
        var minimum_distance_vertex := bounds.position
        if plane.normal.x < 0.0:
            minimum_distance_vertex.x += bounds.size.x
        if plane.normal.y < 0.0:
            minimum_distance_vertex.y += bounds.size.y
        if plane.normal.z < 0.0:
            minimum_distance_vertex.z += bounds.size.z
        if plane.distance_to(minimum_distance_vertex) > 0.0:
            return false
    return true

func _chunk_intersects_camera(record: Dictionary) -> bool:
    if not is_instance_valid(camera):
        return _chunk_distance_to_player(record) <= visibility_distance
    var bounds: AABB = record["bounds"]
    return aabb_intersects_frustum(bounds, camera.get_frustum())

func _should_load_chunk(record: Dictionary, already_loaded: bool) -> bool:
    if _force_full_load:
        return true
    var distance := _chunk_distance_to_player(record)
    var load_limit := minf(
        visibility_distance,
        camera.far if is_instance_valid(camera) else visibility_distance
    )
    if distance > load_limit:
        return false
    if already_loaded and distance <= UNLOAD_HYSTERESIS_RADIUS:
        return true
    if distance <= ALWAYS_KEEP_RADIUS:
        return true
    return _chunk_intersects_camera(record)

func _restore_chunk_runtime_links(node: Node) -> void:
    if node.is_in_group("world_interactable"):
        if node.has_meta("stream_target_path"):
            var target_path := NodePath(str(node.get_meta("stream_target_path")))
            var target := node.get_node_or_null(target_path)
            if target != null:
                node.set_meta("target", target)
            node.remove_meta("stream_target_path")
        if node.has_meta("stream_indicator_path"):
            var indicator_path := NodePath(str(node.get_meta("stream_indicator_path")))
            var indicator := node.get_node_or_null(indicator_path)
            if indicator != null:
                node.set_meta("indicator", indicator)
            node.remove_meta("stream_indicator_path")
    for child in node.get_children():
        _restore_chunk_runtime_links(child)

func _get_current_wetness() -> float:
    if is_instance_valid(_world_root) and _world_root.has_method("_get_weather_snapshot"):
        var snapshot: Dictionary = _world_root.call("_get_weather_snapshot")
        return clampf(float(snapshot.get("wetness", 0.0)), 0.0, 1.0)
    return 0.0

func _apply_weather_to_root(root: Node3D) -> void:
    if not is_instance_valid(root):
        return
    var wetness := _get_current_wetness()
    var nodes: Array[Node] = [root]
    nodes.append_array(root.find_children("*", "MeshInstance3D", true, false))
    for node in nodes:
        var instance := node as MeshInstance3D
        if not is_instance_valid(instance):
            continue
        var material := instance.material_override as StandardMaterial3D
        if material == null:
            continue
        var surface_name := String(material.get_meta("light_receiver_texture", ""))
        if surface_name not in ["asphalt", "paving"]:
            continue
        _set_streamed_surface_wetness(material, wetness)

func _set_streamed_surface_wetness(material: StandardMaterial3D, wetness: float) -> void:
    if not material.has_meta("weather_base_roughness"):
        material.set_meta("weather_base_roughness", material.roughness)
        material.set_meta("weather_base_specular", material.metallic_specular)
    var base_roughness := float(material.get_meta("weather_base_roughness"))
    var base_specular := float(material.get_meta("weather_base_specular"))
    var wet_roughness := 0.13 if String(material.get_meta("light_receiver_texture", "")) == "asphalt" else 0.19
    material.roughness = lerpf(base_roughness, wet_roughness, wetness)
    material.metallic_specular = lerpf(base_specular, minf(1.0, base_specular + 0.42), wetness)

func _apply_weather_to_loaded_chunks(force: bool) -> void:
    var wetness := _get_current_wetness()
    if not force and absf(wetness - _last_streamed_wetness) < 0.002:
        return
    _last_streamed_wetness = wetness
    for record_value in _chunks.values():
        var record: Dictionary = record_value
        var root := record.get("loaded_root") as Node3D
        if is_instance_valid(root):
            _apply_weather_to_root(root)


func debug_streaming_probe() -> Dictionary:
    var old_force_full_load := _force_full_load
    _force_full_load = false
    await _refresh_chunks(true)
    await get_tree().process_frame
    var visible_loaded := get_loaded_chunk_count()
    var unloaded_after_cull := get_unloaded_chunk_count()
    _force_full_load = old_force_full_load
    await _refresh_chunks(true)
    await get_tree().process_frame
    return {
        "total_chunks": total_chunk_count,
        "loaded_in_camera": visible_loaded,
        "unloaded_outside_camera": unloaded_after_cull,
        "restored_loaded": get_loaded_chunk_count(),
        "generated_chunks": total_generated_chunk_count,
        "save_failures": _load_failure_count
    }
