extends Node
class_name WorldChunkStreamer

const WorldChunkBuilderScript = preload("res://scripts/world_chunk_builder.gd")
const CHUNK_SIZE := 72.0
const ALWAYS_KEEP_RADIUS := 24.0
const UNLOAD_HYSTERESIS_RADIUS := 14.0
const UPDATE_INTERVAL := 0.25
const MAX_FRAME_DELTA_TO_START_STREAMING := 0.18
const MIN_FPS_TO_START_STREAMING := 7.0
const LOW_FPS_STREAM_BUDGET_THRESHOLD := 18.0
const MAX_FRAME_BUDGET_DEFERRAL_USEC := 1000000
const MAX_PENDING_GENERATION_CELLS := 3
const MIN_PREFETCH_SPEED := 2.0
const PREFETCH_DISTANCE := CHUNK_SIZE * 1.5
const PREFETCH_HALF_WIDTH := CHUNK_SIZE * 0.85
const NEAR_LOD_DISTANCE := 48.0
const MID_LOD_DISTANCE := 112.0
const MID_LOD_BIAS := 0.8
const FAR_LOD_BIAS := 0.55
const MAX_PENDING_CACHE_LOADS := 2
const MAX_RESIDENT_CHUNKS := 16
const GENERATION_FAILURE_RETRY_DELAY_MSEC := 1500
const INITIAL_LOADS_PER_UPDATE := 1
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
var total_streamable_root_count := 0
var total_merged_batch_count := 0

var _world_root: Node3D
var _chunks: Dictionary = {}
var _group_counts: Dictionary = {}
var _update_accumulator := 0.0
var _force_full_load := false
var _load_failure_count := 0
var _last_streamed_wetness := -1.0
var _chunk_generator: Callable
var _generation_queue: Array[Dictionary] = []
var _generation_busy := false
var _active_generation_key := ""
var _pending_unload_roots: Array[WeakRef] = []
var _pending_unload_refresh_scheduled := false
var peak_resident_reserved_chunks := 0
var generated_chunk_count := 0
var persistent_cache_hit_count := 0
var last_chunk_generation_ms := 0.0
var last_chunk_cache_save_ms := 0.0
var last_chunk_cache_load_ms := 0.0
var last_chunk_cache_instantiate_ms := 0.0
var generation_queue_high_water := 0
var _last_frame_delta := 0.0
var _generation_node_tracking_connected := false


func configure(
    target_player: Node3D,
    target_camera: Camera3D,
    target_day_night_cycle: WorldDayNightCycle,
    view_distance: float
) -> void:
    player = target_player
    camera = target_camera
    day_night_cycle = target_day_night_cycle
    visibility_distance = clampf(view_distance, 80.0, 240.0)
    _force_full_load = DisplayServer.get_name().to_lower().contains("headless")


func set_visibility_distance(value: float) -> void:
    visibility_distance = clampf(value, 80.0, 240.0)
    if build_complete:
        _refresh_chunks(false)


func get_stream_load_budget(startup: bool = false) -> int:
    if _force_full_load:
        return 100000
    var current_fps := float(Performance.get_monitor(Performance.TIME_FPS))
    return _stream_load_budget_for_fps(current_fps, startup)


static func _stream_load_budget_for_fps(current_fps: float, startup: bool = false) -> int:
    if startup:
        return INITIAL_LOADS_PER_UPDATE
    if current_fps > 0.0 and current_fps < LOW_FPS_STREAM_BUDGET_THRESHOLD:
        return 1
    return MAX_LOADS_PER_UPDATE


static func _should_defer_streaming_work(frame_delta: float, current_fps: float, force_full_load: bool) -> bool:
    if force_full_load:
        return false
    # Throttle low-FPS devices instead of starving the stream. At 8–13 FPS
    # only one cell is admitted per update; work is deferred only on critical
    # frames where starting another generation would compound a hard stall.
    return (
        frame_delta >= MAX_FRAME_DELTA_TO_START_STREAMING
        or (current_fps > 0.0 and current_fps < MIN_FPS_TO_START_STREAMING)
    )


static func _chunk_selection_priority(distance: float, camera_visible: bool, prefetch_ahead: bool = false) -> int:
    if distance <= ALWAYS_KEEP_RADIUS:
        return 0
    if camera_visible:
        return 1
    return 2 if prefetch_ahead else 3


static func _is_inside_forward_prefetch_corridor(
    chunk_bounds: AABB,
    player_position: Vector3,
    player_velocity: Vector3
) -> bool:
    var horizontal_velocity := Vector2(player_velocity.x, player_velocity.z)
    if horizontal_velocity.length() < MIN_PREFETCH_SPEED:
        return false
    var direction := horizontal_velocity.normalized()
    var center := chunk_bounds.get_center()
    var displacement := Vector2(center.x - player_position.x, center.z - player_position.z)
    var forward_distance := displacement.dot(direction)
    if forward_distance <= 0.0 or forward_distance > PREFETCH_DISTANCE:
        return false
    return absf(direction.cross(displacement)) <= PREFETCH_HALF_WIDTH


static func _sort_chunk_candidates(candidates: Array[Dictionary]) -> void:
    candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        var priority_a := int(a.get("priority", 0))
        var priority_b := int(b.get("priority", 0))
        if priority_a != priority_b:
            return priority_a < priority_b
        return float(a.get("distance", INF)) < float(b.get("distance", INF))
    )


func get_generation_queue_size() -> int:
    return _generation_queue.size()


func get_streaming_metrics() -> Dictionary:
    return {
        "loaded_chunks": get_loaded_chunk_count(),
        "total_chunks": total_chunk_count,
        "generation_queue": _generation_queue.size(),
        "generation_busy": _generation_busy,
        "generated_chunks": generated_chunk_count,
        "persistent_cache_hits": persistent_cache_hit_count,
        "pending_cache_loads": _get_pending_cache_load_count(),
        "last_chunk_generation_ms": last_chunk_generation_ms,
        "last_chunk_cache_save_ms": last_chunk_cache_save_ms,
        "last_chunk_cache_load_ms": last_chunk_cache_load_ms,
        "last_chunk_cache_instantiate_ms": last_chunk_cache_instantiate_ms,
        "queue_high_water": generation_queue_high_water,
        "cache_failures": _load_failure_count,
        "resident_chunk_limit": _get_resident_chunk_limit(),
        "resident_reserved_chunks": _get_resident_reservation_count(),
        "pending_unload_chunks": _get_pending_unload_count(),
        "peak_resident_reserved_chunks": peak_resident_reserved_chunks,
        "uncached_resident_chunks": get_uncached_resident_chunk_count(),
        "resident_limit_enforced": not _force_full_load
    }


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


func get_uncached_resident_chunk_count() -> int:
    var count := 0
    for record_value in _chunks.values():
        var record: Dictionary = record_value
        if is_instance_valid(record.get("loaded_root") as Node3D) and String(record.get("path", "")).is_empty():
            count += 1
    return count


func _get_resident_chunk_limit() -> int:
    return maxi(1, total_chunk_count) if _force_full_load else MAX_RESIDENT_CHUNKS


func _get_pending_unload_count() -> int:
    var count := 0
    for index in range(_pending_unload_roots.size() - 1, -1, -1):
        var pending_ref: WeakRef = _pending_unload_roots[index]
        if not is_instance_valid(pending_ref.get_ref()):
            _pending_unload_roots.remove_at(index)
        else:
            count += 1
    return count


func _get_pending_cache_load_count() -> int:
    var count := 0
    for record_value in _chunks.values():
        var record: Dictionary = record_value
        if bool(record.get("cache_loading", false)):
            count += 1
    return count


func _get_resident_reservation_count() -> int:
    var active_count := 1 if not _active_generation_key.is_empty() else 0
    return (
        get_loaded_chunk_count()
        + _generation_queue.size()
        + active_count
        + _get_pending_unload_count()
        + _get_pending_cache_load_count()
    )


func _is_chunk_generation_retry_suppressed(record: Dictionary) -> bool:
    return int(record.get("generation_retry_after_msec", 0)) > Time.get_ticks_msec()


func _chunk_is_in_prefetch_corridor(record: Dictionary) -> bool:
    if not is_instance_valid(player) or not (player is CharacterBody3D):
        return false
    var bounds: AABB = record.get("content_bounds", record.get("bounds", AABB()))
    return _is_inside_forward_prefetch_corridor(
        bounds,
        player.global_position,
        (player as CharacterBody3D).velocity
    )


func _get_selected_chunk_keys() -> Dictionary:
    var candidates: Array[Dictionary] = []
    for key_value in _chunks.keys():
        var key := String(key_value)
        var record: Dictionary = _chunks[key]
        var loaded := is_instance_valid(record.get("loaded_root") as Node3D)
        if not loaded and _is_chunk_generation_retry_suppressed(record):
            continue
        if _should_load_chunk(record, loaded):
            var distance := _chunk_distance_to_player(record)
            candidates.append({
                "key": key,
                "distance": distance,
                "priority": _chunk_selection_priority(
                    distance,
                    _chunk_intersects_camera(record),
                    _chunk_is_in_prefetch_corridor(record)
                )
            })
    _sort_chunk_candidates(candidates)
    var selected: Dictionary = {}
    var limit := mini(candidates.size(), _get_resident_chunk_limit())
    for index in range(limit):
        selected[String(candidates[index]["key"])] = true
    return selected


func _is_chunk_selected_for_residency(key: String) -> bool:
    return _force_full_load or _get_selected_chunk_keys().has(key)


func _is_chunk_generation_cancelled(key: String) -> bool:
    if _force_full_load:
        return false
    if key != _active_generation_key:
        return true
    var record: Dictionary = _chunks.get(key, {})
    if record.is_empty() or bool(record.get("generation_cancelled", false)):
        return true
    if not _should_load_chunk(record, false) or not _is_chunk_selected_for_residency(key):
        # Cancellation is sticky for the active run. If the player comes back
        # before the builder returns, the partial chunk is still discarded and
        # can be regenerated cleanly by the next queue pass.
        record["generation_cancelled"] = true
        _chunks[key] = record
        return true
    return false


func _record_peak_resident_reservations() -> void:
    peak_resident_reserved_chunks = maxi(
        peak_resident_reserved_chunks,
        _get_resident_reservation_count()
    )


func _disable_chunk_collisions(node: Node) -> void:
    if not is_instance_valid(node):
        return
    var collision_shape := node as CollisionShape3D
    if collision_shape != null:
        collision_shape.disabled = true
    var collision_polygon := node as CollisionPolygon3D
    if collision_polygon != null:
        collision_polygon.disabled = true
    var collision_object := node as CollisionObject3D
    if collision_object != null:
        collision_object.collision_layer = 0
        collision_object.collision_mask = 0
    var area := node as Area3D
    if area != null:
        area.monitoring = false
        area.monitorable = false
    for child in node.get_children():
        _disable_chunk_collisions(child)


func _suspend_generation_collision(node: Node) -> void:
    var collision_shape := node as CollisionShape3D
    if collision_shape != null:
        if not collision_shape.has_meta("_stream_generation_original_disabled"):
            collision_shape.set_meta("_stream_generation_original_disabled", collision_shape.disabled)
        collision_shape.disabled = true

    var collision_polygon := node as CollisionPolygon3D
    if collision_polygon != null:
        if not collision_polygon.has_meta("_stream_generation_original_disabled"):
            collision_polygon.set_meta("_stream_generation_original_disabled", collision_polygon.disabled)
        collision_polygon.disabled = true

    var collision_object := node as CollisionObject3D
    if collision_object != null:
        if not collision_object.has_meta("_stream_generation_original_layer"):
            collision_object.set_meta("_stream_generation_original_layer", collision_object.collision_layer)
            collision_object.set_meta("_stream_generation_original_mask", collision_object.collision_mask)
        collision_object.collision_layer = 0
        collision_object.collision_mask = 0

    var area := node as Area3D
    if area != null:
        if not area.has_meta("_stream_generation_original_monitoring"):
            area.set_meta("_stream_generation_original_monitoring", area.monitoring)
            area.set_meta("_stream_generation_original_monitorable", area.monitorable)
        area.monitoring = false
        area.monitorable = false


func _restore_generation_collisions(node: Node) -> void:
    if not is_instance_valid(node):
        return

    var collision_shape := node as CollisionShape3D
    if collision_shape != null and collision_shape.has_meta("_stream_generation_original_disabled"):
        collision_shape.disabled = bool(collision_shape.get_meta("_stream_generation_original_disabled"))
        collision_shape.remove_meta("_stream_generation_original_disabled")

    var collision_polygon := node as CollisionPolygon3D
    if collision_polygon != null and collision_polygon.has_meta("_stream_generation_original_disabled"):
        collision_polygon.disabled = bool(collision_polygon.get_meta("_stream_generation_original_disabled"))
        collision_polygon.remove_meta("_stream_generation_original_disabled")

    var collision_object := node as CollisionObject3D
    if collision_object != null and collision_object.has_meta("_stream_generation_original_layer"):
        collision_object.collision_layer = int(collision_object.get_meta("_stream_generation_original_layer"))
        collision_object.collision_mask = int(collision_object.get_meta("_stream_generation_original_mask"))
        collision_object.remove_meta("_stream_generation_original_layer")
        collision_object.remove_meta("_stream_generation_original_mask")

    var area := node as Area3D
    if area != null and area.has_meta("_stream_generation_original_monitoring"):
        area.monitoring = bool(area.get_meta("_stream_generation_original_monitoring"))
        area.monitorable = bool(area.get_meta("_stream_generation_original_monitorable"))
        area.remove_meta("_stream_generation_original_monitoring")
        area.remove_meta("_stream_generation_original_monitorable")

    for child in node.get_children():
        _restore_generation_collisions(child)


func _on_generation_node_added(node: Node) -> void:
    if _active_generation_key.is_empty():
        return
    var generation_root := get_node_or_null("WorldChunk_" + _active_generation_key) as Node3D
    if generation_root == null or generation_root.visible or node == generation_root:
        return
    if generation_root.is_ancestor_of(node):
        _suspend_generation_collision(node)


func _connect_generation_node_tracking() -> void:
    if _generation_node_tracking_connected or not is_inside_tree():
        return
    get_tree().node_added.connect(_on_generation_node_added)
    _generation_node_tracking_connected = true


func _queue_chunk_root_for_free(root: Node3D) -> void:
    if not is_instance_valid(root) or root.is_queued_for_deletion():
        return
    _pending_unload_roots.append(weakref(root))
    # Hiding a Node3D does not disable physics. Turn off every descendant
    # collider before the deferred deletion so invisible buildings cannot
    # block the player during a long frame or the next physics tick.
    _disable_chunk_collisions(root)
    root.visible = false
    root.queue_free()
    _record_peak_resident_reservations()
    if build_complete and not _pending_unload_refresh_scheduled:
        _pending_unload_refresh_scheduled = true
        call_deferred("_refresh_after_pending_unloads")


func _refresh_after_pending_unloads() -> void:
    # queue_free() is deferred. Wait until every evicted root has actually
    # left memory before trying to reserve a replacement cell.
    await get_tree().process_frame
    while _get_pending_unload_count() > 0:
        await get_tree().process_frame
    _pending_unload_refresh_scheduled = false
    if not build_complete or not is_inside_tree():
        return
    _update_accumulator = 0.0
    _refresh_chunks(false)


func get_chunk_cache_failure_count() -> int:
    return _load_failure_count


func build_from_world(world_root: Node3D, batcher: StaticGeometryBatcher) -> void:
    if build_complete or world_root == null or batcher == null:
        return
    _world_root = world_root
    await get_tree().process_frame
    await get_tree().process_frame

    for group_name in AUDITED_GROUPS:
        _group_counts[group_name] = world_root.get_tree().get_nodes_in_group(group_name).size()

    var grouped_nodes: Dictionary = {}
    var seen_roots: Dictionary = {}
    for group_name in ROOT_DISCOVERY_GROUPS:
        for value in world_root.get_tree().get_nodes_in_group(group_name):
            var node := value as Node3D
            if not is_instance_valid(node) or node.get_parent() != world_root:
                continue
            var instance_id := node.get_instance_id()
            if seen_roots.has(instance_id):
                continue
            seen_roots[instance_id] = true
            _append_chunk_node(grouped_nodes, node)
            total_streamable_root_count += 1

    for value in batcher.get_children():
        var batch := value as MeshInstance3D
        if batch == null or not batch.is_in_group("static_merged_batch"):
            continue
        total_merged_batch_count += 1
        _append_chunk_node(grouped_nodes, batch)

    var coordinates: Array[Vector2i] = []
    for key_value in grouped_nodes.keys():
        var pair: PackedStringArray = String(key_value).split("_")
        coordinates.append(Vector2i(int(pair[0]), int(pair[1])))
    coordinates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
        return _coordinate_distance(a) < _coordinate_distance(b)
    )

    # First pass packs each chunk; the complete live world remains visible until
    # every cache file has been written successfully. Actual reload is exercised
    # when a cell is later requested, not by decoding a duplicate at write time.
    for coordinate in coordinates:
        var key := WorldChunkBuilderScript.chunk_key(coordinate)
        var chunk_root := Node3D.new()
        chunk_root.name = "WorldChunk_" + key
        add_child(chunk_root)
        for value in grouped_nodes[key]:
            var node := value as Node3D
            if is_instance_valid(node):
                node.reparent(chunk_root, true)

        var path := WorldChunkBuilderScript.chunk_path(coordinate)
        var save_error: Error = WorldChunkBuilderScript.save_chunk(chunk_root, path)
        if save_error == OK and FileAccess.file_exists(path):
            _chunks[key] = {
                "coordinates": coordinate,
                "bounds": WorldChunkBuilderScript.chunk_bounds(coordinate),
                "content_bounds": AABB(
                    Vector3(float(coordinate.x) * CHUNK_SIZE, -4.0, float(coordinate.y) * CHUNK_SIZE),
                    Vector3(CHUNK_SIZE, 52.0, CHUNK_SIZE)
                ),
                "path": path,
                "loaded_root": chunk_root,
                "fallback": false,
                "cache_loading": false
            }
        else:
            var error_code := save_error if save_error != OK else ERR_CANT_OPEN
            push_warning("World chunk %s could not be saved (error %d); keeping it loaded." % [key, error_code])
            _load_failure_count += 1
            _chunks[key] = {
                "coordinates": coordinate,
                "bounds": WorldChunkBuilderScript.chunk_bounds(coordinate),
                "content_bounds": AABB(
                    Vector3(float(coordinate.x) * CHUNK_SIZE, -4.0, float(coordinate.y) * CHUNK_SIZE),
                    Vector3(CHUNK_SIZE, 52.0, CHUNK_SIZE)
                ),
                "path": "",
                "loaded_root": chunk_root,
                "fallback": true,
                "cache_loading": false
            }

        total_chunk_count += 1
        if total_chunk_count % 2 == 0:
            await get_tree().process_frame

    if is_instance_valid(batcher):
        batcher.release_temporary_resources()
    if is_instance_valid(day_night_cycle):
        day_night_cycle.clear_streamed_world()
    if _world_root.has_method("_release_world_build_caches"):
        _world_root.call("_release_world_build_caches")

    # Commit the verified hand-off atomically: reload visible chunks in the same
    # frame that the original complete-world roots are released.
    for key_value in _chunks.keys():
        var key := String(key_value)
        var record: Dictionary = _chunks[key]
        var original_root := record.get("loaded_root") as Node3D
        if bool(record.get("fallback", false)):
            if is_instance_valid(original_root):
                _restore_chunk_runtime_links(original_root)
                if is_instance_valid(day_night_cycle):
                    day_night_cycle.register_streamed_root(original_root)
        else:
            if is_instance_valid(original_root):
                original_root.queue_free()
            record["loaded_root"] = null
            _chunks[key] = record

    _refresh_chunks(true)
    while _has_desired_unloaded_chunks():
        await get_tree().process_frame
        _refresh_chunks(true)
    if is_instance_valid(day_night_cycle):
        day_night_cycle.update_visual_state(0.0)
    _apply_weather_to_loaded_chunks(true)

    build_complete = true
    print("WORLD_CHUNK_STREAMING_READY total=%d loaded=%d unloaded=%d batches=%d roots=%d cache_failures=%d" % [
        total_chunk_count, get_loaded_chunk_count(), get_unloaded_chunk_count(),
        total_merged_batch_count, total_streamable_root_count, _load_failure_count
    ])


func build_dynamic_world(world_root: Node3D, generator: Callable) -> void:
    if build_complete or not is_instance_valid(world_root) or not generator.is_valid():
        return
    _world_root = world_root
    _chunk_generator = generator
    _connect_generation_node_tracking()
    _chunks.clear()
    _generation_queue.clear()
    total_chunk_count = 0

    var min_coordinate := floori(-148.0 / CHUNK_SIZE)
    var max_coordinate := floori(148.0 / CHUNK_SIZE)
    for chunk_x in range(min_coordinate, max_coordinate + 1):
        for chunk_z in range(min_coordinate, max_coordinate + 1):
            var coordinates := Vector2i(chunk_x, chunk_z)
            var key := WorldChunkBuilderScript.chunk_key(coordinates)
            var persistent_cache_path := WorldChunkBuilderScript.chunk_path(coordinates)
            _chunks[key] = {
                "coordinates": coordinates,
                "bounds": WorldChunkBuilderScript.chunk_bounds(coordinates),
                "content_bounds": AABB(
                    Vector3(float(coordinates.x) * CHUNK_SIZE, -4.0, float(coordinates.y) * CHUNK_SIZE),
                    Vector3(CHUNK_SIZE, 52.0, CHUNK_SIZE)
                ),
                # Reuse a version-matched cache from a previous app session.
                # Legacy chunk files are ignored by the versioned path.
                "path": persistent_cache_path if FileAccess.file_exists(persistent_cache_path) else "",
                "loaded_root": null,
                "fallback": false,
                "queued": false,
                "cache_loading": false
            }
            total_chunk_count += 1

    # Generate only cells that currently intersect the camera frustum or the
    # near-player safety radius. Remaining cells have metadata only until the
    # camera moves close enough to request them.
    # Android starts with only the nearest cell. Other visible cells are
    # generated incrementally by tick(), so world initialization does not
    # synchronously enqueue the whole camera frustum.
    _refresh_chunks(true, true)
    while (
        _generation_busy
        or not _generation_queue.is_empty()
        or _get_pending_cache_load_count() > 0
    ):
        await get_tree().process_frame

    if is_instance_valid(day_night_cycle):
        day_night_cycle.update_visual_state(0.0)
    _apply_weather_to_loaded_chunks(true)
    build_complete = true
    print("WORLD_CHUNK_STREAMING_READY mode=procedural total=%d loaded=%d unloaded=%d startup_budget=%d tick_budget=%d cache_hits=%d cache_failures=%d" % [
        total_chunk_count, get_loaded_chunk_count(), get_unloaded_chunk_count(),
        get_stream_load_budget(true), get_stream_load_budget(false), persistent_cache_hit_count, _load_failure_count
    ])


func _count_generated_groups(root: Node3D) -> void:
    if not is_instance_valid(root):
        return
    var nodes: Array[Node] = [root]
    nodes.append_array(root.find_children("*", "", true, false))
    for group_name in AUDITED_GROUPS:
        for node in nodes:
            if node.is_in_group(group_name):
                _group_counts[group_name] = int(_group_counts.get(group_name, 0)) + 1


func _queue_generated_chunk(key: String, record: Dictionary) -> void:
    # The queue flag is cleared as soon as an item is dequeued. Keep the active
    # key reserved too, otherwise a 0.5 s tick can enqueue the same cell again
    # while its asynchronous generator is still yielding across frames.
    if key == _active_generation_key or bool(record.get("queued", false)) or not _chunk_generator.is_valid():
        return
    if not _force_full_load:
        if _generation_queue.size() >= MAX_PENDING_GENERATION_CELLS:
            return
        if _get_resident_reservation_count() >= MAX_RESIDENT_CHUNKS:
            return
    record["queued"] = true
    _chunks[key] = record
    _generation_queue.append({"key": key, "record": record})
    generation_queue_high_water = maxi(generation_queue_high_water, _generation_queue.size())
    _record_peak_resident_reservations()
    if not _generation_busy:
        call_deferred("_process_generation_queue")


func _process_generation_queue() -> void:
    if _generation_busy or _generation_queue.is_empty():
        return
    _generation_busy = true
    while not _generation_queue.is_empty():
        await _wait_for_generation_frame_budget()
        var item: Dictionary = _generation_queue.pop_front()
        var key := String(item["key"])
        _active_generation_key = key
        _record_peak_resident_reservations()
        var record: Dictionary = _chunks.get(key, {})
        record["queued"] = false
        record.erase("generation_cancelled")
        if not _force_full_load and (
            not _should_load_chunk(record, false)
            or not _is_chunk_selected_for_residency(key)
        ):
            _chunks[key] = record
            _active_generation_key = ""
            # Dropping a stale queued cell releases its resident reservation.
            # Re-rank immediately so a newly visible candidate can use the slot
            # instead of waiting for the next 0.5-second tick.
            _update_accumulator = 0.0
            _refresh_chunks(false)
            continue

        var coordinates: Vector2i = record["coordinates"]
        var generation_started_usec := Time.get_ticks_usec()
        var cancellation_checker := Callable(self, "_is_chunk_generation_cancelled").bind(key)
        var generated_value
        if _chunk_generator.get_argument_count() >= 2:
            generated_value = await _chunk_generator.call(coordinates, cancellation_checker)
        else:
            generated_value = await _chunk_generator.call(coordinates)
        last_chunk_generation_ms = float(Time.get_ticks_usec() - generation_started_usec) / 1000.0
        record = _chunks.get(key, record)
        var generation_cancelled := bool(record.get("generation_cancelled", false))
        record.erase("generation_cancelled")
        var root := generated_value as Node3D
        if not is_instance_valid(root):
            _active_generation_key = ""
            record["queued"] = false
            if generation_cancelled:
                _chunks[key] = record
                _update_accumulator = 0.0
                _refresh_chunks(false)
                continue
            push_warning("Procedural generator returned no root for chunk " + key)
            _load_failure_count += 1
            record["generation_retry_after_msec"] = Time.get_ticks_msec() + GENERATION_FAILURE_RETRY_DELAY_MSEC
            _chunks[key] = record
            # A failed generation releases its resident reservation too.
            # Re-rank immediately so another desired cell can use the slot.
            _update_accumulator = 0.0
            _refresh_chunks(false)
            continue
        # The builder may return a partial root after its cancellation
        # callback fires. Let the streamer own its deferred free so resident
        # reservations remain correct.
        if generation_cancelled or bool(root.get_meta("chunk_generation_cancelled", false)):
            # Builder registries share arrays with the day/night controller.
            # Remove partial lights/signals/materials before their root is freed.
            if is_instance_valid(day_night_cycle):
                day_night_cycle.unregister_streamed_root(root)
            _active_generation_key = ""
            _queue_chunk_root_for_free(root)
            record["loaded_root"] = null
            record["queued"] = false
            _chunks[key] = record
            _update_accumulator = 0.0
            _refresh_chunks(false)
            continue
        # The player may have crossed the load boundary while this cell was
        # being generated. Do not retain a now-irrelevant scene in memory.
        if not _force_full_load and (
            not _should_load_chunk(record, false)
            or not _is_chunk_selected_for_residency(key)
        ):
            if is_instance_valid(day_night_cycle):
                day_night_cycle.register_streamed_root(root)
                day_night_cycle.unregister_streamed_root(root)
            _active_generation_key = ""
            _queue_chunk_root_for_free(root)
            record["loaded_root"] = null
            record["queued"] = false
            _chunks[key] = record
            await get_tree().process_frame
            continue
        if root.get_parent() != self:
            if root.get_parent() != null:
                root.reparent(self, true)
            else:
                add_child(root)

        # Let the frame recover after geometry generation before packing the
        # scene cache. The wait is bounded so a permanently slow device does not
        # starve streaming forever; it simply progresses at a reduced cadence.
        await _wait_for_generation_frame_budget()
        # The builder's cancellation callback may have marked this active
        # record during the frame wait; refresh it before committing.
        record = _chunks.get(key, record)
        var cancelled_after_wait := bool(record.get("generation_cancelled", false))
        record.erase("generation_cancelled")
        # The frame-budget wait can span several frames. Re-evaluate the
        # top-16 ranking after that yield, before serializing and installing
        # a chunk that may no longer be among the selected cells.
        if cancelled_after_wait or (not _force_full_load and (
            not _should_load_chunk(record, false)
            or not _is_chunk_selected_for_residency(key)
        )):
            if is_instance_valid(day_night_cycle):
                day_night_cycle.register_streamed_root(root)
                day_night_cycle.unregister_streamed_root(root)
            _active_generation_key = ""
            _queue_chunk_root_for_free(root)
            record["loaded_root"] = null
            record["queued"] = false
            _chunks[key] = record
            _update_accumulator = 0.0
            _refresh_chunks(false)
            continue
        # The completed root is now visually revealed. Restore every collision
        # component that was suspended while the hidden chunk was generated.
        # This happens after the final frame-budget wait and before cache packing.
        _restore_generation_collisions(root)
        var path := WorldChunkBuilderScript.chunk_path(coordinates)
        var cache_started_usec := Time.get_ticks_usec()
        var save_error: Error = WorldChunkBuilderScript.save_chunk(root, path)
        last_chunk_cache_save_ms = float(Time.get_ticks_usec() - cache_started_usec) / 1000.0
        # Packing the full cell is still expensive on a mobile CPU. If the
        # cache write fails, keep this cell only while it is in the selected
        # active set, then regenerate it from its deterministic spatial seed.
        # A cache error must never pin the cell in RAM permanently.
        _restore_chunk_runtime_links(root)
        if save_error == OK and FileAccess.file_exists(path):
            record["path"] = path
            record["fallback"] = false
        else:
            var error_code := save_error if save_error != OK else ERR_CANT_OPEN
            push_warning("Generated chunk %s could not be cached (error %d); it will be regenerated after unload." % [key, error_code])
            _load_failure_count += 1
            record["path"] = ""
            record["fallback"] = false

        record["loaded_root"] = root
        record.erase("generation_retry_after_msec")
        record.erase("generation_cancelled")
        _chunks[key] = record
        _active_generation_key = ""
        _record_peak_resident_reservations()
        generated_chunk_count += 1
        _count_generated_groups(root)
        total_streamable_root_count += root.find_children("*", "Node3D", true, false).size()
        total_merged_batch_count += root.get_tree().get_nodes_in_group("static_merged_batch").filter(
            func(node: Node) -> bool: return root.is_ancestor_of(node)
        ).size()
        _apply_chunk_lod(root, _chunk_distance_to_player(record))
        if is_instance_valid(day_night_cycle):
            day_night_cycle.register_streamed_root(root)
        _apply_weather_to_root(root)
        if is_instance_valid(day_night_cycle):
            day_night_cycle.update_visual_state(0.0)
        await get_tree().process_frame
    _active_generation_key = ""
    _generation_busy = false


func tick(delta: float) -> void:
    _last_frame_delta = delta
    if not build_complete or delta <= 0.0:
        return
    _update_accumulator = minf(_update_accumulator + delta, UPDATE_INTERVAL)
    if _update_accumulator < UPDATE_INTERVAL:
        return
    if not _force_full_load:
        var current_fps := float(Performance.get_monitor(Performance.TIME_FPS))
        # Do not start another whole 72 m cell when the last frame was already
        # slow. Keep the accumulator so loading resumes on a healthier frame.
        if _should_defer_streaming_work(delta, current_fps, _force_full_load):
            return
    _update_accumulator = 0.0
    _refresh_chunks(false)
    _apply_weather_to_loaded_chunks(false)


func _wait_for_generation_frame_budget() -> void:
    if _force_full_load:
        return
    var wait_started_usec := Time.get_ticks_usec()
    while Time.get_ticks_usec() - wait_started_usec < MAX_FRAME_BUDGET_DEFERRAL_USEC:
        var current_fps := float(Performance.get_monitor(Performance.TIME_FPS))
        if not _should_defer_streaming_work(_last_frame_delta, current_fps, false):
            return
        await get_tree().process_frame


func _append_chunk_node(grouped_nodes: Dictionary, node: Node3D) -> void:
    var coordinate: Vector2i = WorldChunkBuilderScript.chunk_coordinates(node.global_position)
    var key := WorldChunkBuilderScript.chunk_key(coordinate)
    if not grouped_nodes.has(key):
        grouped_nodes[key] = []
    var nodes: Array = grouped_nodes[key]
    nodes.append(node)
    grouped_nodes[key] = nodes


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
    # Use the owned 72 m cell, not its expanded culling AABB. The latter
    # includes an 18 m neighbour margin to protect overhanging geometry and
    # must not silently extend the user's configured visibility radius.
    var content_bounds: AABB = record.get("content_bounds", record["bounds"])
    return _horizontal_distance_to_bounds(player.global_position, content_bounds)


static func _horizontal_distance_to_bounds(point: Vector3, bounds: AABB) -> float:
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
    # Apply a small hysteresis only to already resident cells. New cells must
    # enter the configured radius; resident cells are released only after
    # crossing radius + hysteresis, preventing boundary thrashing.
    var allowed_distance := load_limit + (UNLOAD_HYSTERESIS_RADIUS if already_loaded else 0.0)
    if distance > allowed_distance:
        return false
    if already_loaded and distance > load_limit:
        return true
    if distance <= ALWAYS_KEEP_RADIUS:
        return true
    return _chunk_intersects_camera(record) or _chunk_is_in_prefetch_corridor(record)


static func _chunk_lod_bias_for_distance(distance: float) -> float:
    # GeometryInstance3D values below 1.0 trigger lower-detail meshes sooner.
    if distance <= NEAR_LOD_DISTANCE:
        return 1.0
    if distance <= MID_LOD_DISTANCE:
        return MID_LOD_BIAS
    return FAR_LOD_BIAS


func _apply_chunk_lod(root: Node3D, distance: float) -> void:
    if not is_instance_valid(root):
        return
    var target_bias := _chunk_lod_bias_for_distance(distance)
    if root.has_meta("_stream_lod_bias") and is_equal_approx(
        float(root.get_meta("_stream_lod_bias")), target_bias
    ):
        return
    var pending: Array[Node] = [root]
    while not pending.is_empty():
        var node: Node = pending.pop_back() as Node
        var geometry := node as GeometryInstance3D
        if geometry != null:
            # Static merged batches carry an explicit 1.25 bias so tiny facade,
            # roof and level details survive longer distances. Keep that
            # authored policy; only lower-detail eligible geometry is distance
            # adjusted by the chunk streamer.
            var original_bias := float(
                geometry.get_meta("_stream_base_lod_bias", geometry.lod_bias)
            )
            if not geometry.has_meta("_stream_base_lod_bias"):
                geometry.set_meta("_stream_base_lod_bias", original_bias)
            if geometry.is_in_group("static_merged_batch") or original_bias >= 1.20:
                geometry.lod_bias = original_bias
            else:
                geometry.lod_bias = minf(original_bias, target_bias)
        for child in node.get_children():
            pending.append(child)
    root.set_meta("_stream_lod_bias", target_bias)


func _load_chunk(key: String, record: Dictionary) -> bool:
    var path := String(record.get("path", ""))
    if path.is_empty():
        return false
    var cache_load_started_usec := Time.get_ticks_usec()
    var root := WorldChunkBuilderScript.instantiate_chunk(path)
    last_chunk_cache_load_ms = float(Time.get_ticks_usec() - cache_load_started_usec) / 1000.0
    if root == null:
        var discard_error: Error = WorldChunkBuilderScript.discard_chunk_cache(path)
        if discard_error != OK:
            push_warning("Could not discard invalid world chunk cache %s (error %d)." % [key, discard_error])
        push_warning("Could not load cached world chunk; it will be regenerated: " + key)
        _load_failure_count += 1
        record["path"] = ""
        record["fallback"] = false
        _chunks[key] = record
        return false
    root.name = "WorldChunk_" + key
    persistent_cache_hit_count += 1
    _restore_chunk_runtime_links(root)
    add_child(root)
    _apply_chunk_lod(root, _chunk_distance_to_player(record))
    record["loaded_root"] = root
    _chunks[key] = record
    if is_instance_valid(day_night_cycle):
        day_night_cycle.register_streamed_root(root)
    _apply_weather_to_root(root)
    return true


func _queue_cached_chunk_load(key: String, record: Dictionary) -> bool:
    var path := String(record.get("path", ""))
    if path.is_empty() or bool(record.get("cache_loading", false)):
        return false
    if _get_pending_cache_load_count() >= MAX_PENDING_CACHE_LOADS:
        return false
    record["cache_loading"] = true
    _chunks[key] = record
    call_deferred("_load_cached_chunk", key, path, true)
    _record_peak_resident_reservations()
    return true


func _load_cached_chunk(
    key: String,
    path: String,
    regenerate_on_failure: bool = true
) -> bool:
    var load_started_usec := Time.get_ticks_usec()
    var packed_scene: PackedScene = await WorldChunkBuilderScript._load_chunk_scene_async(path)
    last_chunk_cache_load_ms = float(Time.get_ticks_usec() - load_started_usec) / 1000.0
    if not _chunks.has(key):
        return false
    var record: Dictionary = _chunks[key]
    if String(record.get("path", "")) != path:
        record["cache_loading"] = false
        _chunks[key] = record
        return false
    record["cache_loading"] = false
    if not is_inside_tree():
        _chunks[key] = record
        return false
    if packed_scene == null:
        var discard_error: Error = WorldChunkBuilderScript.discard_chunk_cache(path)
        if discard_error != OK:
            push_warning("Could not discard invalid world chunk cache %s (error %s)." % [key, error_string(discard_error)])
        push_warning("Could not load cached world chunk; it will be regenerated: " + key)
        _load_failure_count += 1
        record["path"] = ""
        record["fallback"] = false
        _chunks[key] = record
        if regenerate_on_failure:
            _update_accumulator = 0.0
            _refresh_chunks(false)
        return false
    if not _force_full_load and (
        not _should_load_chunk(record, false)
        or not _is_chunk_selected_for_residency(key)
    ):
        _chunks[key] = record
        _update_accumulator = 0.0
        _refresh_chunks(false)
        return false
    var instantiate_started_usec := Time.get_ticks_usec()
    var root := packed_scene.instantiate() as Node3D
    last_chunk_cache_instantiate_ms = float(Time.get_ticks_usec() - instantiate_started_usec) / 1000.0
    last_chunk_cache_load_ms = float(Time.get_ticks_usec() - load_started_usec) / 1000.0
    if root == null:
        var discard_error: Error = WorldChunkBuilderScript.discard_chunk_cache(path)
        if discard_error != OK:
            push_warning("Could not discard invalid world chunk cache %s (error %s)." % [key, error_string(discard_error)])
        push_warning("Could not instantiate cached world chunk; it will be regenerated: " + key)
        _load_failure_count += 1
        record["path"] = ""
        record["fallback"] = false
        _chunks[key] = record
        if regenerate_on_failure:
            _update_accumulator = 0.0
            _refresh_chunks(false)
        return false
    root.name = "WorldChunk_" + key
    persistent_cache_hit_count += 1
    _restore_chunk_runtime_links(root)
    add_child(root)
    _apply_chunk_lod(root, _chunk_distance_to_player(record))
    record["loaded_root"] = root
    _chunks[key] = record
    if is_instance_valid(day_night_cycle):
        day_night_cycle.register_streamed_root(root)
    _apply_weather_to_root(root)
    _record_peak_resident_reservations()
    _update_accumulator = 0.0
    _refresh_chunks(false)
    return true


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


func _unload_chunk(key: String, record: Dictionary) -> void:
    var root := record.get("loaded_root") as Node3D
    if not is_instance_valid(root):
        return
    if is_instance_valid(day_night_cycle):
        day_night_cycle.unregister_streamed_root(root)
    # Remove the root from the loaded count before reserving it as a deferred
    # free, so the same object occupies exactly one resident slot.
    record["loaded_root"] = null
    _chunks[key] = record
    _queue_chunk_root_for_free(root)


func _refresh_chunks(initial: bool, startup_budget: bool = false) -> void:
    if _chunks.is_empty():
        return

    # Rank all desired cells, including those already loaded. Otherwise old
    # resident cells can occupy every slot while nearer visible cells wait.
    var desired_chunks: Array[Dictionary] = []
    for key_value in _chunks.keys():
        var key := String(key_value)
        var record: Dictionary = _chunks[key]
        var root := record.get("loaded_root") as Node3D
        var loaded := is_instance_valid(root)
        if not loaded and _is_chunk_generation_retry_suppressed(record):
            continue
        if _should_load_chunk(record, loaded):
            var distance := _chunk_distance_to_player(record)
            desired_chunks.append({
                "key": key,
                "record": record,
                "distance": distance,
                "priority": _chunk_selection_priority(
                    distance,
                    _chunk_intersects_camera(record),
                    _chunk_is_in_prefetch_corridor(record)
                )
            })
        elif loaded:
            _unload_chunk(key, record)

    _sort_chunk_candidates(desired_chunks)

    var resident_limit := _get_resident_chunk_limit()
    var load_limit := get_stream_load_budget(startup_budget)
    var scheduled_loads := 0
    var selected_count := 0
    for candidate in desired_chunks:
        var key := String(candidate["key"])
        var record: Dictionary = _chunks.get(key, candidate["record"])
        var loaded_root := record.get("loaded_root") as Node3D
        var loaded := is_instance_valid(loaded_root)

        if selected_count >= resident_limit:
            if loaded:
                _unload_chunk(key, record)
            continue
        selected_count += 1
        if loaded:
            _apply_chunk_lod(loaded_root, float(candidate["distance"]))
            continue
        # A failed cell remains eligible, but must not be retried from the
        # immediate refresh inside the queue processor. Leave room for other
        # selected cells and retry this one on a later streaming tick.
        if int(record.get("generation_retry_after_msec", 0)) > Time.get_ticks_msec():
            continue
        if scheduled_loads >= load_limit:
            continue
        if bool(record.get("cache_loading", false)):
            continue
        if _get_pending_cache_load_count() >= MAX_PENDING_CACHE_LOADS:
            continue
        if _get_resident_reservation_count() >= resident_limit:
            continue

        if String(record.get("path", "")).is_empty():
            if _chunk_generator.is_valid():
                var queued_before := bool(record.get("queued", false))
                _queue_generated_chunk(key, record)
                var queued_after: Dictionary = _chunks.get(key, record)
                if not queued_before and bool(queued_after.get("queued", false)):
                    scheduled_loads += 1
        elif _queue_cached_chunk_load(key, record):
            scheduled_loads += 1

    _record_peak_resident_reservations()
    if not _generation_busy and not _generation_queue.is_empty():
        call_deferred("_process_generation_queue")
    if is_instance_valid(day_night_cycle):
        day_night_cycle.update_visual_state(0.0)


func _has_desired_unloaded_chunks() -> bool:
    for key_value in _chunks.keys():
        var key := String(key_value)
        var record: Dictionary = _chunks[key]
        if bool(record.get("cache_loading", false)) and (
            _should_load_chunk(record, false)
            and _is_chunk_selected_for_residency(key)
        ):
            return true
    if _get_resident_reservation_count() >= _get_resident_chunk_limit():
        return false
    for record_value in _chunks.values():
        var record: Dictionary = record_value
        if _is_chunk_generation_retry_suppressed(record):
            continue
        if _should_load_chunk(record, false) and not is_instance_valid(record.get("loaded_root") as Node3D):
            return true
    return false


func _wait_for_pending_chunk_transitions() -> void:
    await get_tree().process_frame
    while _get_pending_cache_load_count() > 0 or _get_pending_unload_count() > 0:
        await get_tree().process_frame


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
    var roots_before_cull: Array[Node3D] = []
    for record_value in _chunks.values():
        var record: Dictionary = record_value
        var loaded_root := record.get("loaded_root") as Node3D
        if is_instance_valid(loaded_root):
            roots_before_cull.append(loaded_root)

    _force_full_load = false
    _refresh_chunks(true)
    await _wait_for_pending_chunk_transitions()
    var visible_loaded := get_loaded_chunk_count()
    var unloaded_after_cull := get_unloaded_chunk_count()
    var released_root_count := 0
    for previous_root in roots_before_cull:
        if not is_instance_valid(previous_root):
            released_root_count += 1

    _force_full_load = old_force_full_load
    _refresh_chunks(true)
    await _wait_for_pending_chunk_transitions()
    return {
        "total_chunks": total_chunk_count,
        "loaded_in_camera": visible_loaded,
        "unloaded_outside_camera": unloaded_after_cull,
        "released_root_count": released_root_count,
        "restored_loaded": get_loaded_chunk_count(),
        "save_failures": _load_failure_count
    }


func debug_resident_budget_probe() -> Dictionary:
    var old_force_full_load := _force_full_load
    var old_camera := camera
    var old_visibility_distance := visibility_distance

    # Headless CI initially loads every cell for whole-city assertions. Disable
    # that test-only override and make every cell eligible to test the production cap.
    _force_full_load = false
    camera = null
    visibility_distance = 10000.0
    _refresh_chunks(true)
    await _wait_for_pending_chunk_transitions()

    var limited_loaded := get_loaded_chunk_count()
    var limited_reserved := _get_resident_reservation_count()
    var limit := MAX_RESIDENT_CHUNKS
    var all_chunks_were_eligible := limited_loaded < total_chunk_count

    _force_full_load = old_force_full_load
    camera = old_camera
    visibility_distance = old_visibility_distance
    _refresh_chunks(true)
    await _wait_for_pending_chunk_transitions()

    return {
        "valid": total_chunk_count > MAX_RESIDENT_CHUNKS,
        "total_chunks": total_chunk_count,
        "limited_loaded_chunks": limited_loaded,
        "limited_reserved_chunks": limited_reserved,
        "resident_limit": limit,
        "all_chunks_were_eligible": all_chunks_were_eligible,
        "restored_loaded_chunks": get_loaded_chunk_count()
    }


func debug_visibility_radius_probe() -> Dictionary:
    if not is_instance_valid(player):
        return {"valid": false}

    var old_position := player.global_position
    var old_camera := camera
    var old_visibility := visibility_distance
    var old_force_full_load := _force_full_load
    _force_full_load = false
    camera = null
    visibility_distance = 80.0

    var coordinates := Vector2i.ZERO
    var content_bounds := AABB(Vector3(0.0, -4.0, 0.0), Vector3(CHUNK_SIZE, 52.0, CHUNK_SIZE))
    var record := {
        "coordinates": coordinates,
        "bounds": WorldChunkBuilderScript.chunk_bounds(coordinates),
        "content_bounds": content_bounds
    }

    player.global_position = Vector3(72.0 + 80.0, old_position.y, 36.0)
    var exactly_at_limit := _should_load_chunk(record, false)
    player.global_position = Vector3(72.0 + 81.0, old_position.y, 36.0)
    var new_chunk_outside_limit := _should_load_chunk(record, false)
    var loaded_chunk_inside_hysteresis := _should_load_chunk(record, true)
    player.global_position = Vector3(72.0 + 95.0, old_position.y, 36.0)
    var loaded_chunk_outside_hysteresis := _should_load_chunk(record, true)

    player.global_position = old_position
    camera = old_camera
    visibility_distance = old_visibility
    _force_full_load = old_force_full_load

    return {
        "valid": true,
        "exactly_at_limit": exactly_at_limit,
        "new_chunk_outside_limit": new_chunk_outside_limit,
        "loaded_chunk_inside_hysteresis": loaded_chunk_inside_hysteresis,
        "loaded_chunk_outside_hysteresis": loaded_chunk_outside_hysteresis,
        "startup_budget": INITIAL_LOADS_PER_UPDATE,
        "tick_budget": MAX_LOADS_PER_UPDATE
    }
