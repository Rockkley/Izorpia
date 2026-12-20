extends SceneTree

const MAX_WAIT_FRAMES := 18000
const MAX_MERGE_WAIT_FRAMES := 18000


func _initialize() -> void:
    call_deferred("_run")


func _mesh_world_aabb(mesh_instance: MeshInstance3D) -> AABB:
    var local_bounds := mesh_instance.get_aabb()
    var world_transform := mesh_instance.global_transform
    var world_bounds := AABB()
    var has_corner := false
    for x in range(2):
        for y in range(2):
            for z in range(2):
                var local_corner := local_bounds.position + Vector3(
                    local_bounds.size.x * float(x),
                    local_bounds.size.y * float(y),
                    local_bounds.size.z * float(z)
                )
                var world_corner: Vector3 = world_transform * local_corner
                if not has_corner:
                    world_bounds = AABB(world_corner, Vector3.ZERO)
                    has_corner = true
                else:
                    world_bounds = world_bounds.expand(world_corner)
    return world_bounds


func _verify_deferred_house_collision_activation(world: Node3D) -> bool:
    var building_factory := world.get("building_factory") as WorldBuildingFactory
    if building_factory == null:
        return false

    var hidden_chunk := Node3D.new()
    hidden_chunk.name = "DeferredCollisionProbeChunk"
    hidden_chunk.set_meta("chunk_coordinates", Vector2i(-999, -999))
    hidden_chunk.visible = false
    world.add_child(hidden_chunk)

    var house_body := StaticBody3D.new()
    hidden_chunk.add_child(house_body)
    var house_shape := CollisionShape3D.new()
    house_body.add_child(house_shape)

    var garage_body := StaticBody3D.new()
    hidden_chunk.add_child(garage_body)
    var garage_shape := CollisionShape3D.new()
    garage_body.add_child(garage_shape)

    building_factory.call("_defer_collision_until_chunk_visible", hidden_chunk, house_shape)
    building_factory.call("_defer_collision_until_chunk_visible", hidden_chunk, garage_shape)
    var both_disabled_while_hidden := house_shape.disabled and garage_shape.disabled

    hidden_chunk.visible = true
    await process_frame
    var both_enabled_after_reveal := not house_shape.disabled and not garage_shape.disabled
    hidden_chunk.queue_free()
    await process_frame
    return both_disabled_while_hidden and both_enabled_after_reveal


func _verify_streaming_scheduling_policy() -> bool:
    var candidates: Array[Dictionary] = [
        {"key": "behind_player", "distance": 30.0, "priority": WorldChunkStreamer._chunk_selection_priority(30.0, false)},
        {"key": "prefetch_ahead", "distance": 90.0, "priority": WorldChunkStreamer._chunk_selection_priority(90.0, false, true)},
        {"key": "visible_cell", "distance": 72.0, "priority": WorldChunkStreamer._chunk_selection_priority(72.0, true)},
        {"key": "player_safety", "distance": 12.0, "priority": WorldChunkStreamer._chunk_selection_priority(12.0, false)}
    ]
    WorldChunkStreamer._sort_chunk_candidates(candidates)
    var ordered := [
        String(candidates[0]["key"]),
        String(candidates[1]["key"]),
        String(candidates[2]["key"]),
        String(candidates[3]["key"])
    ]
    var twenty_fps_is_allowed := not WorldChunkStreamer._should_defer_streaming_work(1.0 / 20.0, 20.0, false)
    var twelve_fps_still_progresses := not WorldChunkStreamer._should_defer_streaming_work(1.0 / 12.0, 12.0, false)
    var critical_fps_is_deferred := WorldChunkStreamer._should_defer_streaming_work(1.0 / 6.0, 6.0, false)
    var long_frame_is_deferred := WorldChunkStreamer._should_defer_streaming_work(0.20, 25.0, false)
    var low_fps_budget_is_throttled := (
        WorldChunkStreamer._stream_load_budget_for_fps(12.0) == 1
        and WorldChunkStreamer._stream_load_budget_for_fps(30.0) == 2
    )
    var ahead_bounds := AABB(Vector3(72.0, -4.0, 0.0), Vector3(72.0, 52.0, 72.0))
    var side_bounds := AABB(Vector3(0.0, -4.0, 100.0), Vector3(72.0, 52.0, 72.0))
    var forward_prefetch_is_selected := WorldChunkStreamer._is_inside_forward_prefetch_corridor(
        ahead_bounds, Vector3.ZERO, Vector3(4.0, 0.0, 0.0)
    )
    var lateral_cell_is_not_prefetched := not WorldChunkStreamer._is_inside_forward_prefetch_corridor(
        side_bounds, Vector3.ZERO, Vector3(4.0, 0.0, 0.0)
    )
    var stationary_player_does_not_prefetch := not WorldChunkStreamer._is_inside_forward_prefetch_corridor(
        ahead_bounds, Vector3.ZERO, Vector3.ZERO
    )
    var lod_is_distance_tiered := (
        is_equal_approx(WorldChunkStreamer._chunk_lod_bias_for_distance(24.0), 1.0)
        and is_equal_approx(WorldChunkStreamer._chunk_lod_bias_for_distance(80.0), 0.8)
        and is_equal_approx(WorldChunkStreamer._chunk_lod_bias_for_distance(140.0), 0.55)
    )
    var streaming_budget_is_bounded := (
        WorldChunkStreamer.MAX_LOADS_PER_UPDATE == 2
        and WorldChunkStreamer.MAX_PENDING_GENERATION_CELLS == 3
        and WorldChunkStreamer.MAX_PENDING_CACHE_LOADS == 2
        and WorldChunkStreamer.UPDATE_INTERVAL <= 0.25
    )
    var lod_probe_streamer := WorldChunkStreamer.new()
    var lod_probe_root := Node3D.new()
    var protected_batch := MeshInstance3D.new()
    protected_batch.mesh = BoxMesh.new()
    protected_batch.add_to_group("static_merged_batch")
    protected_batch.lod_bias = 1.25
    lod_probe_root.add_child(protected_batch)
    var eligible_geometry := MeshInstance3D.new()
    eligible_geometry.mesh = BoxMesh.new()
    eligible_geometry.lod_bias = 1.0
    lod_probe_root.add_child(eligible_geometry)
    lod_probe_streamer.call("_apply_chunk_lod", lod_probe_root, 140.0)
    var authored_batch_bias_is_preserved := is_equal_approx(protected_batch.lod_bias, 1.25)
    var eligible_geometry_uses_distance_lod := is_equal_approx(eligible_geometry.lod_bias, 0.55)
    lod_probe_streamer.free()
    lod_probe_root.free()
    return (
        ordered == ["player_safety", "visible_cell", "prefetch_ahead", "behind_player"]
        and twenty_fps_is_allowed
        and twelve_fps_still_progresses
        and critical_fps_is_deferred
        and long_frame_is_deferred
        and low_fps_budget_is_throttled
        and forward_prefetch_is_selected
        and lateral_cell_is_not_prefetched
        and stationary_player_does_not_prefetch
        and lod_is_distance_tiered
        and authored_batch_bias_is_preserved
        and eligible_geometry_uses_distance_lod
        and streaming_budget_is_bounded
        and not StaticGeometryBatcher._should_yield_merge_slice(0, 3999)
        and StaticGeometryBatcher._should_yield_merge_slice(1, 4000)
        and StaticGeometryBatcher._should_yield_merge_slice(16, 0)
    )


func _verify_unloaded_chunk_collisions_are_disabled(world: Node3D, streamer: WorldChunkStreamer) -> bool:
    var probe_root := Node3D.new()
    probe_root.name = "UnloadedChunkCollisionProbe"
    var body := StaticBody3D.new()
    body.collision_layer = 3
    body.collision_mask = 7
    var shape := CollisionShape3D.new()
    shape.shape = BoxShape3D.new()
    body.add_child(shape)
    probe_root.add_child(body)
    world.add_child(probe_root)

    streamer.call("_disable_chunk_collisions", probe_root)
    var disabled_immediately := (
        shape.disabled
        and body.collision_layer == 0
        and body.collision_mask == 0
    )
    probe_root.queue_free()
    return disabled_immediately


func _verify_persistent_chunk_cache(streamer: WorldChunkStreamer) -> bool:
    var chunks: Dictionary = streamer.get("_chunks")
    for record_value in chunks.values():
        var record: Dictionary = record_value
        var loaded_root := record.get("loaded_root") as Node3D
        var cache_path := String(record.get("path", ""))
        if not is_instance_valid(loaded_root) or cache_path.is_empty():
            continue
        if not cache_path.contains("/chunk_v2_") or not FileAccess.file_exists(cache_path):
            continue
        var cached_root := WorldChunkBuilder.instantiate_chunk(cache_path)
        if cached_root == null:
            return false
        cached_root.free()
        return true
    return false


func _verify_hidden_generation_collisions_are_suspended(streamer: WorldChunkStreamer) -> bool:
    var previous_active_key := String(streamer.get("_active_generation_key"))
    streamer.set("_active_generation_key", "collision_probe")

    var hidden_chunk := Node3D.new()
    hidden_chunk.name = "WorldChunk_collision_probe"
    hidden_chunk.set_meta("chunk_coordinates", Vector2i(-998, -998))
    hidden_chunk.visible = false
    streamer.add_child(hidden_chunk)

    var body := StaticBody3D.new()
    body.collision_layer = 3
    body.collision_mask = 7
    hidden_chunk.add_child(body)
    var shape := CollisionShape3D.new()
    shape.shape = BoxShape3D.new()
    body.add_child(shape)

    var suspended_while_hidden := (
        shape.disabled
        and body.collision_layer == 0
        and body.collision_mask == 0
    )
    hidden_chunk.visible = true
    streamer.call("_restore_generation_collisions", hidden_chunk)
    var restored_after_reveal := (
        not shape.disabled
        and body.collision_layer == 3
        and body.collision_mask == 7
    )

    hidden_chunk.queue_free()
    streamer.set("_active_generation_key", previous_active_key)
    return suspended_while_hidden and restored_after_reveal


func _verify_player_shadow_ground_anchor(player: PlayerController) -> bool:
    var movement_sheets: Array = [
        player.get("walk_toward_frames"),
        player.get("run_toward_frames")
    ]
    var checked_frames := 0
    for sheet_value in movement_sheets:
        var frames: Array = sheet_value
        if frames.is_empty():
            return false
        for index in range(frames.size()):
            var frame: Dictionary = frames[index]
            if not frame.has("foot_anchor_y"):
                return false
            player.call("_set_frame", frames, index)
            var frame_height := float(frame.get("height", 0.0))
            var reference_height := float(frame.get("reference_height", frame_height))
            var pixel_size := PlayerController.SPRITE_HEIGHT / maxf(1.0, reference_height)
            var foot_anchor_y := float(frame["foot_anchor_y"])
            var expected_sprite_y := (foot_anchor_y - frame_height * 0.5) * pixel_size
            var actual_base_position: Vector3 = player.get("sprite_base_position")
            var actual_sprite_y := actual_base_position.y
            var actual_foot_world_y := actual_sprite_y + (frame_height * 0.5 - foot_anchor_y) * pixel_size
            if absf(actual_sprite_y - expected_sprite_y) > 0.001 or absf(actual_foot_world_y) > 0.001:
                return false
            checked_frames += 1
    player.call("_update_sprite", false)
    return checked_frames == movement_sheets[0].size() + movement_sheets[1].size()


func _verify_camera_obstacle_avoidance(world: Node3D) -> bool:
    var camera_rig := world.get("camera_rig") as WorldCameraRig
    var target_player := world.get_node_or_null("Player") as PlayerController
    if camera_rig == null or target_player == null:
        return false

    var collision_query := camera_rig.get("_camera_collision_query") as PhysicsShapeQueryParameters3D
    if collision_query == null or not collision_query.exclude.has(target_player.get_rid()):
        return false

    # Use an isolated high-altitude probe lane so existing city geometry cannot
    # influence the expected clear/blocked results.
    var probe_start := Vector3(1000.0, 500.0, 1000.0)
    var probe_end := Vector3(1000.0, 500.0, 1010.0)
    camera_rig.set("_camera_collision_cache_valid", false)
    camera_rig.set("_camera_collision_check_remaining", 0.0)
    var clear_before: Vector3 = camera_rig.call(
        "_resolve_obstructed_camera_position",
        probe_start,
        probe_end
    )
    if clear_before.distance_to(probe_end) > 0.01 or bool(camera_rig.get("_camera_obstruction_active")):
        return false

    var blocker := StaticBody3D.new()
    blocker.name = "CameraObstacleProbe"
    blocker.collision_layer = 1
    var blocker_shape := CollisionShape3D.new()
    var blocker_box := BoxShape3D.new()
    blocker_box.size = Vector3(3.0, 3.0, 1.0)
    blocker_shape.shape = blocker_box
    blocker.add_child(blocker_shape)
    blocker.position = Vector3(1000.0, 500.0, 1005.0)
    world.add_child(blocker)
    await physics_frame

    camera_rig.set("_camera_collision_cache_valid", false)
    camera_rig.set("_camera_collision_check_remaining", 0.0)
    var blocked_position: Vector3 = camera_rig.call(
        "_resolve_obstructed_camera_position",
        probe_start,
        probe_end
    )
    var blocked_distance := probe_start.distance_to(blocked_position)
    var obstruction_detected := (
        bool(camera_rig.get("_camera_obstruction_active"))
        and blocked_distance < 8.5
        and blocked_distance > WorldCameraRig.CAMERA_COLLISION_START_DISTANCE - 0.01
    )

    blocker.queue_free()
    await process_frame
    await physics_frame

    camera_rig.set("_camera_collision_cache_valid", false)
    camera_rig.set("_camera_collision_check_remaining", 0.0)
    var clear_after: Vector3 = camera_rig.call(
        "_resolve_obstructed_camera_position",
        probe_start,
        probe_end
    )
    var restored_after_clear := (
        clear_after.distance_to(probe_end) <= 0.01
        and not bool(camera_rig.get("_camera_obstruction_active"))
    )
    return obstruction_detected and restored_after_clear


func _measure_camera_transition_steps(
    camera_rig: WorldCameraRig,
    frame_count: int
) -> Dictionary:
    var maximum_position_step := 0.0
    var maximum_rotation_step_degrees := 0.0
    for _frame_index in range(frame_count):
        var previous_position := camera_rig.camera.global_position
        var previous_forward := -camera_rig.camera.global_transform.basis.z.normalized()
        camera_rig.tick(1.0 / 60.0)
        await process_frame
        var current_position := camera_rig.camera.global_position
        var current_forward := -camera_rig.camera.global_transform.basis.z.normalized()
        maximum_position_step = maxf(
            maximum_position_step,
            previous_position.distance_to(current_position)
        )
        maximum_rotation_step_degrees = maxf(
            maximum_rotation_step_degrees,
            rad_to_deg(previous_forward.angle_to(current_forward))
        )
    return {
        "maximum_position_step": maximum_position_step,
        "maximum_rotation_step_degrees": maximum_rotation_step_degrees
    }


func _verify_camera_direction_transition_stability(world: Node3D) -> bool:
    var camera_rig := world.get("camera_rig") as WorldCameraRig
    var target_player := world.get_node_or_null("Player") as PlayerController
    if camera_rig == null or target_player == null or camera_rig.camera == null:
        return false

    var saved_world_processing := world.is_processing()
    var saved_player_physics := target_player.is_physics_processing()
    var saved_player_transform := target_player.global_transform
    var saved_player_velocity := target_player.velocity
    var saved_player_moving := target_player.moving
    var saved_facing_backward := target_player.facing_backward
    var saved_camera_front := target_player.camera_front
    var saved_camera_transform := camera_rig.camera.global_transform
    var saved_anchor_offset := float(camera_rig.get("_camera_anchor_offset"))
    var saved_camera_height := float(camera_rig.get("_camera_height_current"))
    var saved_camera_idle_time := float(camera_rig.get("_camera_idle_time"))
    var saved_collision_fraction := float(camera_rig.get("_camera_collision_safe_fraction"))
    var saved_obstruction_active := bool(camera_rig.get("_camera_obstruction_active"))

    # Freeze the owning WorldController and player physics during this isolated,
    # fixed-step camera probe. Production camera updates are driven by world.gd.
    world.set_process(false)
    target_player.set_physics_process(false)
    target_player.global_position = Vector3(2000.0, 500.0, 2000.0)
    target_player.reset_physics_interpolation()
    target_player.velocity = Vector3.ZERO
    target_player.moving = true
    target_player.facing_backward = false
    target_player.camera_front = false

    camera_rig.set("_camera_anchor_offset", WorldCameraRig.CAMERA_FORWARD_ANCHOR)
    camera_rig.set(
        "_camera_height_current",
        WorldCameraRig.CAMERA_HORIZONTAL_DISTANCE * tan(deg_to_rad(camera_rig.pitch_degrees))
    )
    camera_rig.set("_camera_idle_time", 0.0)
    camera_rig.set("_camera_collision_cache_valid", false)
    camera_rig.set("_camera_collision_check_remaining", 0.0)
    camera_rig.set("_camera_obstruction_active", false)
    camera_rig.call("_update_camera", 10.0)

    target_player.facing_backward = true
    target_player.camera_front = true
    camera_rig.set("_camera_collision_cache_valid", false)
    camera_rig.set("_camera_collision_check_remaining", 0.0)
    var backward_transition := await _measure_camera_transition_steps(camera_rig, 90)

    target_player.facing_backward = false
    target_player.camera_front = false
    camera_rig.set("_camera_collision_cache_valid", false)
    camera_rig.set("_camera_collision_check_remaining", 0.0)
    var forward_transition := await _measure_camera_transition_steps(camera_rig, 90)

    # A stationary camera path should reuse the latest sweep result for the
    # 50 ms interval instead of issuing a physics query on every render frame.
    var fixed_query_target := target_player.global_position + Vector3(0.0, 0.8, 0.0)
    var fixed_query_destination := camera_rig.camera.global_position
    camera_rig.set("_camera_collision_cache_valid", false)
    camera_rig.set("_camera_collision_check_remaining", 0.0)
    var query_count_before := int(camera_rig.get("_camera_collision_query_count"))
    for _query_frame in range(60):
        camera_rig.call(
            "_resolve_obstructed_camera_position",
            fixed_query_target,
            fixed_query_destination,
            1.0 / 60.0
        )
        await process_frame
    var queries_for_sixty_frames := (
        int(camera_rig.get("_camera_collision_query_count")) - query_count_before
    )
    var query_throttle_is_effective := queries_for_sixty_frames >= 1 and queries_for_sixty_frames <= 22

    var direction_motion_is_smooth := (
        float(backward_transition["maximum_position_step"]) <= 0.45
        and float(forward_transition["maximum_position_step"]) <= 0.45
        and float(backward_transition["maximum_rotation_step_degrees"]) <= 3.0
        and float(forward_transition["maximum_rotation_step_degrees"]) <= 3.0
        and query_throttle_is_effective
    )

    # Put a wall between the target and desired camera position. Retraction
    # must be continuous instead of snapping to the collision fraction.
    target_player.moving = false
    camera_rig.set("_camera_anchor_offset", 0.0)
    camera_rig.set("_camera_idle_time", 0.0)
    camera_rig.call("_update_camera", 10.0)
    var collision_target := target_player.global_position + Vector3(0.0, 0.8, 0.0)
    var camera_ray := camera_rig.camera.global_position - collision_target
    var blocker := StaticBody3D.new()
    blocker.name = "CameraFollowNoSnapProbe"
    blocker.collision_layer = 1
    var blocker_shape := CollisionShape3D.new()
    var blocker_box := BoxShape3D.new()
    blocker_box.size = Vector3(4.0, 4.0, 4.0)
    blocker_shape.shape = blocker_box
    blocker.add_child(blocker_shape)
    world.add_child(blocker)
    blocker.global_position = collision_target + camera_ray.normalized() * 6.0
    await physics_frame

    camera_rig.set("_camera_collision_cache_valid", false)
    camera_rig.set("_camera_collision_check_remaining", 0.0)
    var blocked_transition := await _measure_camera_transition_steps(camera_rig, 5)
    var collision_motion_is_smooth := (
        bool(camera_rig.get("_camera_obstruction_active"))
        and float(blocked_transition["maximum_position_step"]) <= 0.90
    )

    blocker.queue_free()
    await process_frame
    await physics_frame
    camera_rig.set("_camera_collision_cache_valid", false)
    camera_rig.set("_camera_collision_check_remaining", 0.0)
    camera_rig.set("_camera_obstruction_active", false)
    var restored_transition := await _measure_camera_transition_steps(camera_rig, 5)
    var recovery_motion_is_smooth := (
        not bool(camera_rig.get("_camera_obstruction_active"))
        and float(restored_transition["maximum_position_step"]) <= 1.10
    )

    target_player.global_transform = saved_player_transform
    target_player.reset_physics_interpolation()
    target_player.velocity = saved_player_velocity
    target_player.moving = saved_player_moving
    target_player.facing_backward = saved_facing_backward
    target_player.camera_front = saved_camera_front
    camera_rig.set("_camera_anchor_offset", saved_anchor_offset)
    camera_rig.set("_camera_height_current", saved_camera_height)
    camera_rig.set("_camera_idle_time", saved_camera_idle_time)
    camera_rig.set("_camera_collision_cache_valid", false)
    camera_rig.set("_camera_collision_check_remaining", 0.0)
    camera_rig.set("_camera_collision_safe_fraction", saved_collision_fraction)
    camera_rig.set("_camera_obstruction_active", saved_obstruction_active)
    camera_rig.camera.global_transform = saved_camera_transform
    target_player.set_physics_process(saved_player_physics)
    world.set_process(saved_world_processing)

    print("CAMERA_TRANSITION_STABILITY_REPORT backward_step=%.3f forward_step=%.3f backward_rotation_deg=%.3f forward_rotation_deg=%.3f blocked_step=%.3f recovery_step=%.3f fixed_path_queries_60_frames=%d" % [
        float(backward_transition["maximum_position_step"]),
        float(forward_transition["maximum_position_step"]),
        float(backward_transition["maximum_rotation_step_degrees"]),
        float(forward_transition["maximum_rotation_step_degrees"]),
        float(blocked_transition["maximum_position_step"]),
        float(restored_transition["maximum_position_step"]),
        queries_for_sixty_frames
    ])
    return direction_motion_is_smooth and collision_motion_is_smooth and recovery_motion_is_smooth


func _verify_directional_shadow_receiver(world: Node3D) -> bool:
    var sun := world.get("sun") as DirectionalLight3D
    var player := world.get_node_or_null("Player") as PlayerController
    var cycle := world.get("day_night_cycle") as WorldDayNightCycle
    if sun == null or player == null or cycle == null or player.sprite == null:
        return false

    var sprite := player.sprite
    var receiver_layers := sun.light_cull_mask & sprite.layers
    var caster_layers := sun.shadow_caster_mask & sprite.layers
    var shadow_settings_valid := (
        sun.shadow_enabled
        and sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
        and sun.directional_shadow_max_distance >= 60.0
        and sun.directional_shadow_fade_start >= 0.85
        and sun.directional_shadow_split_1 > 0.20
        and sun.directional_shadow_split_1 < 0.40
        and sun.shadow_caster_mask == 3
    )
    var player_receiver_valid := (
        sprite.shaded
        and sprite.double_sided
        and sprite.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON
        and (receiver_layers & 1) != 0
        and receiver_layers == sprite.layers
        and (caster_layers & sprite.layers) == sprite.layers
    )
    var shadow_batch_count := 0
    var valid_shadow_batch_count := 0
    for batch_value in world.get_tree().get_nodes_in_group("static_merged_batch"):
        var batch := batch_value as GeometryInstance3D
        if batch == null:
            continue
        shadow_batch_count += 1
        if batch.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF                 and (batch.layers & sun.shadow_caster_mask) != 0:
            valid_shadow_batch_count += 1

    var saved_time := cycle.clock_hours
    var directional_shadow_survives_day_night := true
    for test_hour in [9.0, 18.0, 0.0, 6.0]:
        cycle.set_time_hours(test_hour)
        cycle.update_visual_state(0.016)
        if not sun.shadow_enabled:
            directional_shadow_survives_day_night = false
            break
    cycle.set_time_hours(saved_time)
    cycle.update_visual_state(0.016)

    print("DIRECTIONAL_SHADOW_RECEIVER_REPORT mode=%d distance=%.1f fade=%.2f split_1=%.2f light_mask=%d caster_mask=%d player_layers=%d player_shaded=%s player_double_sided=%s player_cast_shadow=%d shadow_batches=%d valid_shadow_batches=%d day_night_keeps_shadows=%s" % [
        sun.directional_shadow_mode,
        sun.directional_shadow_max_distance,
        sun.directional_shadow_fade_start,
        sun.directional_shadow_split_1,
        sun.light_cull_mask,
        sun.shadow_caster_mask,
        sprite.layers,
        str(sprite.shaded),
        str(sprite.double_sided),
        sprite.cast_shadow,
        shadow_batch_count,
        valid_shadow_batch_count,
        str(directional_shadow_survives_day_night)
    ])
    return (
        shadow_settings_valid
        and player_receiver_valid
        and shadow_batch_count > 0
        and valid_shadow_batch_count > 0
        and directional_shadow_survives_day_night
    )


func _verify_shadow_toggle_and_persistence(world: Node3D) -> bool:
    var sun := world.get("sun") as DirectionalLight3D
    var player := world.get_node_or_null("Player") as PlayerController
    var cycle := world.get("day_night_cycle") as WorldDayNightCycle
    var hud := world.get_node_or_null("HUD") as CanvasLayer
    if sun == null or player == null or cycle == null or hud == null or player.sprite == null:
        return false
    var shadow_button := hud.find_child("ToggleWorldShadows", true, false) as Button
    if shadow_button == null:
        return false

    var original_state := bool(world.get("shadows_enabled"))
    if original_state:
        shadow_button.emit_signal("pressed")
    else:
        world.call("set_shadows_enabled", false)
    cycle.update_visual_state(0.0)
    var disabled_world_state := (
        not sun.shadow_enabled
        and player.sprite.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    )
    var disabled_ui_state := shadow_button.text == "ТЕНИ ВЫКЛ"
    var existing_batches_disabled := true
    for batch_value in world.get_tree().get_nodes_in_group("static_merged_batch"):
        var batch := batch_value as GeometryInstance3D
        if batch != null and batch.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
            existing_batches_disabled = false
            break

    var late_batch := MeshInstance3D.new()
    late_batch.name = "ShadowToggleLateBatchProbe"
    late_batch.mesh = BoxMesh.new()
    late_batch.add_to_group("static_merged_batch")
    late_batch.set_meta("static_shadow_batch", true)
    world.add_child(late_batch)
    var streamed_batch_disabled := late_batch.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

    var overlay_batch := MeshInstance3D.new()
    overlay_batch.name = "ShadowToggleOverlayProbe"
    overlay_batch.mesh = BoxMesh.new()
    overlay_batch.add_to_group("static_merged_batch")
    overlay_batch.add_to_group("surface_road_marking")
    overlay_batch.set_meta("static_shadow_batch", true)
    world.add_child(overlay_batch)
    var flat_overlay_stays_unshadowed := overlay_batch.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

    var disabled_config := ConfigFile.new()
    var disabled_persisted := (
        disabled_config.load("user://izorpia_settings.cfg") == OK
        and not bool(disabled_config.get_value("graphics", "shadows_enabled", true))
    )
    var local_maps_remain_disabled := (
        cycle.get_active_shadowed_local_light_count() == 0
        and not player.flashlight.shadow_enabled
    )

    shadow_button.emit_signal("pressed")
    var enabled_ui_state := shadow_button.text == "ТЕНИ ВКЛ"
    var enabled_across_day_night := true
    for test_hour in [0.0, 12.0, 18.0]:
        cycle.set_time_hours(test_hour)
        cycle.update_visual_state(0.0)
        if not sun.shadow_enabled:
            enabled_across_day_night = false
            break
    var player_caster_enabled := player.sprite.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    var allowed_batches_enabled := true
    var all_flat_overlays_disabled := true
    for batch_value in world.get_tree().get_nodes_in_group("static_merged_batch"):
        var batch := batch_value as GeometryInstance3D
        if batch == null:
            continue
        var flat_overlay := (
            batch.is_in_group("surface_road_marking")
            or batch.is_in_group("surface_crosswalk")
            or bool(batch.get_meta("flat_paint_overlay", false))
        )
        var allowed := bool(batch.get_meta("static_shadow_batch", not flat_overlay)) and not flat_overlay
        if allowed and batch.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
            allowed_batches_enabled = false
        if flat_overlay and batch.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
            all_flat_overlays_disabled = false
    var late_batch_enabled := late_batch.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    var overlay_probe_still_disabled := overlay_batch.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var enabled_config := ConfigFile.new()
    var enabled_persisted := (
        enabled_config.load("user://izorpia_settings.cfg") == OK
        and bool(enabled_config.get_value("graphics", "shadows_enabled", false))
    )
    var local_maps_still_disabled := (
        cycle.get_active_shadowed_local_light_count() == 0
        and not player.flashlight.shadow_enabled
    )

    if not original_state:
        shadow_button.emit_signal("pressed")
    cycle.update_visual_state(0.0)
    var restored_ui_state := shadow_button.text == ("ТЕНИ ВКЛ" if original_state else "ТЕНИ ВЫКЛ")
    var restored_setting := bool(world.get("shadows_enabled")) == original_state
    late_batch.free()
    overlay_batch.free()

    return (
        disabled_world_state
        and disabled_ui_state
        and enabled_ui_state
        and existing_batches_disabled
        and streamed_batch_disabled
        and flat_overlay_stays_unshadowed
        and disabled_persisted
        and local_maps_remain_disabled
        and enabled_across_day_night
        and player_caster_enabled
        and allowed_batches_enabled
        and all_flat_overlays_disabled
        and late_batch_enabled
        and overlay_probe_still_disabled
        and enabled_persisted
        and local_maps_still_disabled
        and restored_ui_state
        and restored_setting
    )


func _verify_camera_independent_character_fill(
    world: Node3D,
    nearby_lamp: OmniLight3D
) -> bool:
    var player := world.get_node_or_null("Player") as PlayerController
    var camera := world.get("camera") as Camera3D
    var cycle := world.get("day_night_cycle") as WorldDayNightCycle
    if (
        player == null
        or player.sprite == null
        or not is_instance_valid(player.local_light_fill)
        or camera == null
        or cycle == null
        or not is_instance_valid(nearby_lamp)
    ):
        return false
    var fill := player.local_light_fill
    if fill.get_parent() != player.sprite:
        return false

    var saved_player_transform := player.global_transform
    var saved_camera_transform := camera.global_transform
    var saved_time := cycle.clock_hours
    var lamp_position := nearby_lamp.global_position
    var target_position := player.global_position
    target_position.x = lamp_position.x
    target_position.z = lamp_position.z
    player.global_position = target_position
    var original_camera_offset := saved_camera_transform.origin - player.sprite.global_position
    cycle.set_time_hours(0.0)
    cycle.update_visual_state(0.0)

    var lamp_id := nearby_lamp.get_instance_id()
    var initial_mode := String(cycle.get("_active_lamp_ids").get(lamp_id, ""))
    var baseline_energy := fill.light_energy
    var baseline_color := fill.light_color
    var stable := initial_mode == "player" and baseline_energy > 0.015
    for index in range(8):
        var yaw := TAU * float(index) / 8.0
        var orbit_offset := original_camera_offset.rotated(Vector3.UP, yaw)
        camera.global_position = player.sprite.global_position + orbit_offset
        camera.look_at(player.sprite.global_position, Vector3.UP)
        cycle.call("_update_local_lights")
        cycle.call("_update_player_local_light")
        var expected_position := (
            player.sprite.global_position
            + camera.global_transform.basis.orthonormalized().z.normalized()
            * WorldDayNightCycle.CHARACTER_FILL_CAMERA_OFFSET
        )
        var anchor_error := fill.global_position.distance_to(expected_position)
        var fill_color_stable := (
            absf(fill.light_color.r - baseline_color.r) <= 0.015
            and absf(fill.light_color.g - baseline_color.g) <= 0.015
            and absf(fill.light_color.b - baseline_color.b) <= 0.015
        )
        var fill_energy_stable := absf(fill.light_energy - baseline_energy) <= 0.02
        var lamp_stays_player_selected := String(
            cycle.get("_active_lamp_ids").get(lamp_id, "")
        ) == "player"
        if (
            anchor_error > 0.003
            or not fill_color_stable
            or not fill_energy_stable
            or not lamp_stays_player_selected
        ):
            stable = false
            break

    player.global_transform = saved_player_transform
    camera.global_transform = saved_camera_transform
    cycle.set_time_hours(saved_time)
    cycle.update_visual_state(0.0)
    return stable


func _run() -> void:
    var packed_scene := load("res://scenes/main.tscn") as PackedScene
    if packed_scene == null:
        push_error("Could not load main scene.")
        quit(1)
        return

    var world := packed_scene.instantiate()
    root.add_child(world)

    # Architectural boundary checks: extracted subsystems must remain usable
    # without reaching back into the central WorldController.
    var isolated_components := [
        "res://scripts/distant_city_panorama.gd",
        "res://scripts/world_surface_library.gd",
        "res://scripts/world_day_night_cycle.gd",
        "res://scripts/world_camera_rig.gd",
        "res://scripts/world_interaction_service.gd",
        "res://scripts/static_geometry_batcher.gd",
        "res://scripts/world_chunk_builder.gd",
        "res://scripts/world_chunk_streamer.gd",
        "res://scripts/world_generation_context.gd",
        "res://scripts/world_generation_plan.gd",
        "res://scripts/terrain_builder.gd",
        "res://scripts/city_block_builder.gd",
        "res://scripts/building_factory.gd",
        "res://scripts/vegetation_builder.gd",
        "res://scripts/street_furniture_builder.gd",
        "res://scripts/street_lighting_builder.gd"
    ]
    for component_path in isolated_components:
        var component_source := FileAccess.get_file_as_string(component_path)
        if component_source.is_empty():
            push_error("Extracted architecture component is missing: " + component_path)
            quit(1)
            return
        if component_source.contains("WorldController") or component_source.contains("world.call("):
            push_error("Extracted component depends directly on the WorldController: " + component_path)
            quit(1)
            return
    var world_source := FileAccess.get_file_as_string("res://scripts/world.gd")
    if world_source.split("\n").size() > 2500:
        push_error("WorldController exceeded the approved 2,500-line orchestration budget.")
        quit(1)
        return

    var waited_frames := 0
    while not bool(world.get("_world_initialized")) and waited_frames < MAX_WAIT_FRAMES:
        await process_frame
        waited_frames += 1

    if not bool(world.get("_world_initialized")):
        push_error("World did not reach WORLD_READY within the frame limit.")
        quit(1)
        return

    if not _verify_directional_shadow_receiver(world):
        push_error("Directional shadows must reach the player billboard and remain enabled through the day/night cycle.")
        quit(1)
        return
    if not _verify_shadow_toggle_and_persistence(world):
        push_error("The world shadow toggle must persist, update existing and streamed casters, preserve flat-overlay exclusions, and leave local mobile shadow maps disabled.")
        quit(1)
        return

    if not await _verify_camera_obstacle_avoidance(world):
        push_error("The camera must retract before solid geometry and restore its intended distance when the path clears.")
        quit(1)
        return
    if not await _verify_camera_direction_transition_stability(world):
        push_error("Camera direction changes and obstruction recovery must remain smooth without one-frame camera snaps.")
        quit(1)
        return

    var streaming_waited_frames := 0
    var streamer := world.get_node_or_null("WorldChunkStreamer") as WorldChunkStreamer
    while (streamer == null or not streamer.build_complete) and streaming_waited_frames < MAX_WAIT_FRAMES:
        await process_frame
        streaming_waited_frames += 1
        streamer = world.get_node_or_null("WorldChunkStreamer") as WorldChunkStreamer
    if streamer == null or not streamer.build_complete or streamer.total_chunk_count < 8:
        push_error("World chunk streaming did not build and verify its expected chunk set.")
        quit(1)
        return
    if streamer.get_chunk_cache_failure_count() != 0:
        push_error("One or more world chunks could not be serialized and verified safely.")
        quit(1)
        return

    if not _verify_persistent_chunk_cache(streamer):
        push_error("A generated chunk must be written to the versioned persistent cache and remain loadable.")
        quit(1)
        return

    if not await _verify_deferred_house_collision_activation(world):
        push_error("Both the main house and attached-garage colliders must remain disabled until their streamed chunk is revealed.")
        quit(1)
        return

    if not _verify_streaming_scheduling_policy():
        push_error("Low-FPS streaming must continue making bounded progress, and camera-visible cells must outrank off-screen cells.")
        quit(1)
        return
    if not _verify_unloaded_chunk_collisions_are_disabled(world, streamer):
        push_error("Chunk colliders must be disabled immediately when an invisible streamed root is released.")
        quit(1)
        return
    if not _verify_hidden_generation_collisions_are_suspended(streamer):
        push_error("New colliders inside a hidden chunk must stay disabled until the completed chunk is revealed.")
        quit(1)
        return

    var test_frustum_planes: Array[Plane] = [Plane(Vector3.RIGHT, 0.0)]
    var intersecting_test_bounds := AABB(Vector3(-1.0, -0.5, -0.5), Vector3(2.0, 1.0, 1.0))
    var outside_test_bounds := AABB(Vector3(1.0, -0.5, -0.5), Vector3(1.0, 1.0, 1.0))
    if not WorldChunkStreamer.aabb_intersects_frustum(intersecting_test_bounds, test_frustum_planes) or WorldChunkStreamer.aabb_intersects_frustum(outside_test_bounds, test_frustum_planes):
        push_error("Chunk frustum culling must retain partial AABB intersections and reject boxes wholly outside.")
        quit(1)
        return

    var geometry_batcher := world.get_node_or_null("StaticGeometryBatcher") as StaticGeometryBatcher
    if geometry_batcher == null or geometry_batcher.get_registered_mesh_count() != 0 or geometry_batcher.merge_total_groups <= 0:
        push_error("Static mesh batching is not owned by the dedicated geometry service.")
        quit(1)
        return

    var lod_meshes: int = int(world.get("_lod_generated_meshes"))
    var lod_levels: int = int(world.get("_lod_generated_levels"))
    if lod_meshes < 20 or lod_meshes > 96 or lod_levels < lod_meshes:
        push_error(
            "The currently loaded near-player cells did not generate enough geometric LOD. meshes=%d levels=%d"
            % [lod_meshes, lod_levels]
        )
        quit(1)
        return

    if absf(root.mesh_lod_threshold - 2.0) > 0.001:
        push_error("Mobile LOD threshold is too aggressive for textured house and street detail.")
        quit(1)
        return

    var batch_count: int = int(world.get("_static_batch_count"))
    if batch_count <= 0 or batch_count > 2000:
        push_error("Merged material/chunk batching exceeded the mobile draw budget. batches=%d" % batch_count)
        quit(1)
        return

    var interactables: int = world.get_tree().get_nodes_in_group("world_interactable").size()
    var street_benches: int = world.get_tree().get_nodes_in_group("street_bench").size()
    var park_benches: int = world.get_tree().get_nodes_in_group("park_bench").size()
    var bins: int = world.get_tree().get_nodes_in_group("street_bin").size()
    var mailboxes: int = world.get_tree().get_nodes_in_group("street_mailbox").size()
    var hydrants: int = world.get_tree().get_nodes_in_group("street_hydrant").size()
    var newspapers: int = world.get_tree().get_nodes_in_group("street_newspaper_box").size()
    var bike_racks: int = world.get_tree().get_nodes_in_group("street_bike_rack").size()
    if interactables < 70 or street_benches != 0 or park_benches != 8 or bins < 12 or mailboxes < 12 or hydrants < 6 or newspapers < 5 or bike_racks < 4:
        push_error("Street prop/interactable budget or park-only seating policy failed: targets=%d street_benches=%d park_benches=%d bins=%d mailboxes=%d hydrants=%d newspapers=%d bike_racks=%d" % [interactables, street_benches, park_benches, bins, mailboxes, hydrants, newspapers, bike_racks])
        quit(1)
        return

    for group_name in ["street_bin", "street_mailbox", "street_hydrant", "street_newspaper_box", "street_bike_rack"]:
        for prop in world.get_tree().get_nodes_in_group(group_name):
            if prop.get_meta("placement_category", "park") == "street"                     and world.call("_is_near_road_or_sidewalk", prop.global_position, 0.15):
                push_error("Street furniture overlaps sidewalk clearance: " + group_name)
                quit(1)
                return
    var layout_audit: Dictionary = world.call("get_level_layout_audit")
    var layout_violations: Array = layout_audit.get("violations", [])
    if not bool(layout_audit.get("valid", false)) or not layout_violations.is_empty():
        push_error("Full map placement audit found invalid objects: " + str(layout_violations.slice(0, 12)))
        quit(1)
        return
    if int(layout_audit.get("prop_count", 0)) < 35:
        push_error("The map placement audit did not include enough actual world props.")
        quit(1)
        return
    if int(layout_audit.get("vehicle_count", 0)) < 8:
        push_error("The map placement audit did not include the expected parking/ambulance vehicles.")
        quit(1)
        return
    var placement_categories: Dictionary = layout_audit.get("category_counts", {})
    if int(placement_categories.get("flowerbed", 0)) < 15 or int(placement_categories.get("playground", 0)) != 1:
        push_error("Flowerbed/playground placement registration is incomplete.")
        quit(1)
        return
    var light_supports: int = world.get_tree().get_nodes_in_group("street_light_support").size()
    var signal_supports: int = world.get_tree().get_nodes_in_group("traffic_light_support").size()
    var signal_models: Array = world.get_tree().get_nodes_in_group("traffic_signal_model")
    var signal_groups: Array = world.get("traffic_signal_groups")
    if signal_models.size() != 36 or signal_groups.size() != 36:
        push_error("All 36 traffic signal models must be generated at the nine central junctions.")
        quit(1)
        return
    var zero_phase_signal_count := 0
    var delayed_phase_signal_count := 0
    for signal_phase_model_value in signal_models:
        var signal_phase_model := signal_phase_model_value as Node3D
        var signal_phase_offset := float(signal_phase_model.get_meta("signal_phase_offset", -1.0))
        if is_equal_approx(signal_phase_offset, 0.0):
            zero_phase_signal_count += 1
        elif is_equal_approx(signal_phase_offset, 9.0):
            delayed_phase_signal_count += 1
        else:
            push_error("A traffic signal has a missing or invalid phase offset.")
            quit(1)
            return
    if zero_phase_signal_count != 18 or delayed_phase_signal_count != 18:
        push_error("The 36 traffic signals must be split into two synchronized groups of 18.")
        quit(1)
        return
    var signal_lit_lenses := 0
    for signal_model_value in signal_models:
        var signal_model := signal_model_value as Node3D
        var signal_housing := signal_model.get_node_or_null("ThreeAspectSignalHousing") as MeshInstance3D
        if signal_housing == null or not signal_housing.is_in_group("traffic_light_support"):
            push_error("A traffic signal head was consumed by static batching or is missing its housing.")
            quit(1)
            return
        for lens_name in ["RedSignalLens", "AmberSignalLens", "GreenSignalLens"]:
            var lens := signal_model.get_node_or_null(lens_name) as MeshInstance3D
            var lens_material := lens.material_override as StandardMaterial3D if lens != null else null
            if lens == null or lens_material == null or not lens_material.emission_enabled or not lens.visible:
                push_error("A traffic signal is missing a visible emissive lens: " + lens_name)
                quit(1)
                return
            if lens_material.emission_energy_multiplier > 3.0:
                signal_lit_lenses += 1
    if signal_lit_lenses < 36:
        push_error("The traffic signal cycle has not illuminated at least one lens per signal model.")
        quit(1)
        return
    if light_supports < 40 or signal_supports < 20:
        push_error("LOD-critical lamp/signal poles were not preserved. lamps=%d signals=%d" % [light_supports, signal_supports])
        quit(1)
        return

    var city_houses: Array = world.get_tree().get_nodes_in_group("city_house")
    if city_houses.size() < 100:
        push_error("The generated city is missing its expected house population.")
        quit(1)
        return
    var total_house_shell_triangles := 0
    var total_house_roof_triangles := 0
    var total_house_source_meshes_before := 0
    var total_house_source_meshes_after := 0
    var roof_style_counts := [0, 0, 0, 0, 0]
    for house in city_houses:
        var source_meshes_before := int(house.get_meta("house_source_mesh_count_before_compaction", 0))
        var source_meshes_after := int(house.get_meta("house_source_mesh_count_after_compaction", 0))
        if (
            source_meshes_before < 2
            or source_meshes_after <= 0
            or source_meshes_after * 2 >= source_meshes_before
        ):
            push_error("House mesh compaction did not reduce source nodes by at least 50%%: %s before=%d after=%d" % [
                house.name, source_meshes_before, source_meshes_after
            ])
            quit(1)
            return
        total_house_source_meshes_before += source_meshes_before
        total_house_source_meshes_after += source_meshes_after
        var shell_triangles := int(house.get_meta("house_shell_triangle_count", 0))
        var roof_triangles := int(house.get_meta("house_roof_triangle_count", 0))
        var legacy_shingle_meshes := int(house.get_meta("house_roof_shingle_mesh_count", -1))
        var roof_style := int(house.get_meta("house_roof_style", -1))
        var roof_wall_gap := float(house.get_meta("house_roof_wall_gap", 999.0))
        var shell_profile := String(house.get_meta("house_shell_profile", "missing"))
        if shell_triangles != 8 or roof_triangles < 12 or roof_triangles > 30 or legacy_shingle_meshes != 0 or not bool(house.get_meta("house_roof_mesh_visible_geometry", false)):
            push_error("House shell must retain four exterior walls with no hidden interior faces: %s shell=%d roof=%d legacy_tiles=%d" % [house.name, shell_triangles, roof_triangles, legacy_shingle_meshes])
            quit(1)
            return
        if roof_style < 0 or roof_style >= roof_style_counts.size():
            push_error("House roof profile metadata is missing or outside the five supported styles: " + house.name)
            quit(1)
            return
        roof_style_counts[roof_style] += 1
        if roof_wall_gap > 0.001:
            push_error("A residential roof leaves an exposed vertical gap above its wall shell: %s style=%d gap=%.3f" % [house.name, roof_style, roof_wall_gap])
            quit(1)
            return
        if (roof_style == 3 and shell_profile != "shed") or (roof_style != 3 and shell_profile != "rectangular"):
            push_error("The house shell profile does not match its roof geometry: " + house.name)
            quit(1)
            return
        if int(house.get_meta("house_wall_cull_mode", -1)) != BaseMaterial3D.CULL_DISABLED:
            push_error("Opaque exterior walls must render from either side without adding interior geometry: " + house.name)
            quit(1)
            return
        if int(house.get_meta("house_window_transparency", -1)) != BaseMaterial3D.TRANSPARENCY_DISABLED or int(house.get_meta("house_interior_mesh_count", -1)) != 0:
            push_error("Sealed houses must not render transparent windows or interior geometry: " + house.name)
            quit(1)
            return
        if not _validate_house_roof_geometry(house):
            push_error("A residential roof slab does not cover or meet its actual wall shell: " + house.name)
            quit(1)
            return
        # House meshes are intentionally consumed by StaticGeometryBatcher;
        # validate their chimney contact on every generated house before merging.
        var roof_error: float = float(house.get_meta("chimney_roof_contact_error", 1.0))
        var cap_gap: float = float(house.get_meta("chimney_cap_gap", 1.0))
        var opening_above_cap: bool = bool(house.get_meta("chimney_opening_above_cap", false))
        if roof_error > 0.10 or cap_gap > 0.03 or not opening_above_cap:
            push_error("House chimney geometry is disconnected: %s roof_error=%.3f cap_gap=%.3f" % [house.name, roof_error, cap_gap])
            quit(1)
            return
        total_house_shell_triangles += shell_triangles
        total_house_roof_triangles += roof_triangles
    for style_count in roof_style_counts:
        if style_count <= 0:
            push_error("The runtime world did not generate every supported residential roof style.")
            quit(1)
            return

    if total_house_shell_triangles <= 0 or total_house_roof_triangles <= 0:
        push_error("Complete house shell/roof triangle metrics were not collected.")
        quit(1)
        return
    var source_mesh_reduction_percent := 100.0 * (
        1.0 - float(total_house_source_meshes_after) / maxf(1.0, float(total_house_source_meshes_before))
    )
    print("HOUSE_MESH_COMPACTION_OK houses=%d source_meshes_before=%d after=%d reduction_percent=%.1f" % [
        city_houses.size(), total_house_source_meshes_before,
        total_house_source_meshes_after, source_mesh_reduction_percent
    ])
    print("HOUSE_FACADE_INTEGRITY_OK houses=%d shell_triangles=%d roof_triangles=%d roof_styles=%s" % [city_houses.size(), total_house_shell_triangles, total_house_roof_triangles, str(roof_style_counts)])

    var world_lamps: Array = world.get("lamps")
    if world_lamps.size() != 224 or int(world.get("lamp_bulb_count")) != world_lamps.size():
        push_error("Not all generated street lamps have a complete light source. lamps=%d bulbs=%d" % [world_lamps.size(), int(world.get("lamp_bulb_count"))])
        quit(1)
        return
    var saved_lighting_time: float = float(world.get("world_time"))
    var day_night_cycle := world.get("day_night_cycle") as WorldDayNightCycle
    var test_camera := world.get("camera") as Camera3D
    if day_night_cycle == null or test_camera == null:
        push_error("Camera-aware local lighting lost its camera or day/night controller.")
        quit(1)
        return
    day_night_cycle.set_camera(test_camera)
    # A cached glow material may be shared by two resident streamed chunks.
    # Removing one root must not unregister it while another root still uses it.
    for registry_case in [
        {"group": "world_window_glow_material", "registry": "_window_glow_materials"},
        {"group": "world_sign_glow_material", "registry": "_sign_glow_materials"},
        {"group": "world_lamp_glow_material", "registry": "_lamp_glow_materials"}
    ]:
        var registry_valid := await _verify_shared_glow_material_registry(
            world,
            day_night_cycle,
            String(registry_case["group"]),
            String(registry_case["registry"])
        )
        if not registry_valid:
            push_error("A shared streamed glow material was removed while another live root still referenced it: " + String(registry_case["group"]))
            quit(1)
            return
    var saved_lighting_player_position: Vector3 = world.get_node("Player").global_position
    var registered_lamps_for_test: Array = day_night_cycle.get("_lamps")
    if registered_lamps_for_test.is_empty():
        push_error("No streetlamp sources are registered for the lighting test.")
        quit(1)
        return
    var lamp_for_test := registered_lamps_for_test[0] as OmniLight3D
    if lamp_for_test == null or not is_instance_valid(lamp_for_test):
        push_error("The test streetlamp was freed before the proximity test.")
        quit(1)
        return
    var test_player_position: Vector3 = world.get_node("Player").global_position
    test_player_position.x = lamp_for_test.global_position.x
    test_player_position.z = lamp_for_test.global_position.z
    world.get_node("Player").global_position = test_player_position
    world.set("world_time", 0.0)
    world.call("_update_sun", 1.0)
    day_night_cycle.update_visual_state(0.0)
    if not _verify_camera_independent_character_fill(world, lamp_for_test):
        push_error("Character fill position, color or intensity changed with camera yaw while standing under the same streetlamp.")
        quit(1)
        return

    # A camera-selected lamp must remain selected while its local fade is
    # below the visibility cutoff; otherwise its previous-mode state is lost.
    var handoff_player := world.get_node("Player") as Node3D
    var saved_active_lamp_ids: Dictionary = day_night_cycle.get("_active_lamp_ids").duplicate()
    var forced_camera_lamp_ids: Dictionary = saved_active_lamp_ids.duplicate()
    forced_camera_lamp_ids[lamp_for_test.get_instance_id()] = "camera"
    day_night_cycle.set("_active_lamp_ids", forced_camera_lamp_ids)
    var handoff_position := handoff_player.global_position
    handoff_position.x = lamp_for_test.global_position.x
    handoff_position.z = lamp_for_test.global_position.z + 11.8
    handoff_player.global_position = handoff_position
    day_night_cycle.update_visual_state(0.0)
    var first_handoff_mode := String(
        day_night_cycle.get("_active_lamp_ids").get(lamp_for_test.get_instance_id(), "")
    )
    day_night_cycle.update_visual_state(0.0)
    var retained_handoff_mode := String(
        day_night_cycle.get("_active_lamp_ids").get(lamp_for_test.get_instance_id(), "")
    )
    handoff_player.global_position = test_player_position
    day_night_cycle.set("_active_lamp_ids", saved_active_lamp_ids)
    day_night_cycle.update_visual_state(0.0)
    if first_handoff_mode != "player" or retained_handoff_mode != "player":
        push_error("A previously camera-selected streetlamp lost hysteresis inside the 10–12 m handoff band.")
        quit(1)
        return

    var active_lamp_points := day_night_cycle.get_active_lamp_count()
    for lamp_value in day_night_cycle.get("_lamps"):
        var lamp := lamp_value as OmniLight3D
        if lamp == null or (lamp.light_cull_mask & 1) == 0 or absf(lamp.omni_range - 12.0) > 0.01:
            push_error("A street lamp is missing its world light configuration.")
            quit(1)
            return
        var distance_to_player := Vector2(
            lamp.global_position.x - world.get_node("Player").global_position.x,
            lamp.global_position.z - world.get_node("Player").global_position.z
        ).length()
        if lamp.light_energy > 0.01:
            var activation_mode := String(day_night_cycle.get("_active_lamp_ids").get(lamp.get_instance_id(), ""))
            if not lamp.visible:
                push_error("An active streetlamp is hidden from the Mobile renderer.")
                quit(1)
                return
            if activation_mode == "player":
                if distance_to_player > WorldDayNightCycle.STREET_LAMP_DEACTIVATE_RADIUS + 0.01:
                    push_error("A player-zone streetlamp is active outside its deactivation radius.")
                    quit(1)
                    return
            elif activation_mode == "camera":
                var camera_distance := test_camera.global_position.distance_to(lamp.global_position)
                var screen_score := float(day_night_cycle.call("_lamp_screen_score", lamp))
                if camera_distance > minf(test_camera.far, WorldDayNightCycle.STREET_LAMP_VIEW_RADIUS + WorldDayNightCycle.STREET_LAMP_VIEW_HYSTERESIS_RADIUS) + 0.01 or not is_finite(screen_score):
                    push_error("A camera-zone streetlamp is active outside the visible camera range.")
                    quit(1)
                    return
            else:
                push_error("An active streetlamp has no valid player or camera admission reason.")
                quit(1)
                return
        elif lamp.visible:
            push_error("A distant/inactive streetlamp remains visible and occupies a Mobile light slot.")
            quit(1)
            return
    if active_lamp_points <= 0 or active_lamp_points > WorldDayNightCycle.LAMP_LOCAL_LIGHT_BUDGET:
        push_error("Streetlamps must be selected by player zone or camera visibility and remain within the six-light budget. active=%d" % active_lamp_points)
        quit(1)
        return
    var nearby_bulb_glow := day_night_cycle.get_node_or_null("NearbyStreetLampBulbGlows") as MultiMeshInstance3D
    if nearby_bulb_glow == null or nearby_bulb_glow.multimesh == null:
        push_error("The bounded selected-lamp bulb MultiMesh is missing.")
        quit(1)
        return
    if not nearby_bulb_glow.multimesh.use_custom_data or nearby_bulb_glow.multimesh.instance_count != WorldDayNightCycle.LAMP_LOCAL_LIGHT_BUDGET:
        push_error("The lamp glow overlay must be one custom-data MultiMesh capped at the six-lamp budget.")
        quit(1)
        return
    if day_night_cycle.get_active_lamp_bulb_glow_count() != active_lamp_points or not nearby_bulb_glow.visible:
        push_error("The glowing bulb count must match exactly the selected active streetlights.")
        quit(1)
        return
    var active_lamp_sources_for_glow: Array[OmniLight3D] = []
    for lamp_value in day_night_cycle.get("_lamps"):
        var source_lamp := lamp_value as OmniLight3D
        if source_lamp != null and source_lamp.light_energy > 0.01:
            active_lamp_sources_for_glow.append(source_lamp)
    var active_lamp_modes: Dictionary = day_night_cycle.get("_active_lamp_ids")
    for glow_index in range(day_night_cycle.get_active_lamp_bulb_glow_count()):
        var glow_data := nearby_bulb_glow.multimesh.get_instance_custom_data(glow_index)
        var glow_origin := (nearby_bulb_glow.global_transform * nearby_bulb_glow.multimesh.get_instance_transform(glow_index)).origin
        var glow_distance := Vector2(
            glow_origin.x - world.get_node("Player").global_position.x,
            glow_origin.z - world.get_node("Player").global_position.z
        ).length()
        var glow_source := active_lamp_sources_for_glow[glow_index] if glow_index < active_lamp_sources_for_glow.size() else null
        var glow_mode := String(active_lamp_modes.get(glow_source.get_instance_id(), "")) if is_instance_valid(glow_source) else ""
        var invalid_glow := glow_data.a <= 0.01 or glow_mode.is_empty()
        if glow_mode == "player" and glow_distance > WorldDayNightCycle.STREET_LAMP_DEACTIVATE_RADIUS + 0.01:
            invalid_glow = true
        elif glow_mode == "camera" and is_instance_valid(glow_source):
            var glow_camera_distance := test_camera.global_position.distance_to(glow_source.global_position)
            var glow_screen_score := float(day_night_cycle.call("_lamp_screen_score", glow_source))
            if glow_camera_distance > minf(test_camera.far, WorldDayNightCycle.STREET_LAMP_VIEW_RADIUS + WorldDayNightCycle.STREET_LAMP_VIEW_HYSTERESIS_RADIUS) + 0.01 or not is_finite(glow_screen_score):
                invalid_glow = true
        if invalid_glow:
            var source_position := glow_source.global_position if is_instance_valid(glow_source) else Vector3.INF
            var local_instance_transform := nearby_bulb_glow.multimesh.get_instance_transform(glow_index)
            push_error("A rendered lamp bulb glow is invalid: index=%d alpha=%.5f distance=%.4f mode=%s origin=%s source=%s player=%s node_transform=%s instance_transform=%s" % [
                glow_index, glow_data.a, glow_distance, glow_mode, str(glow_origin),
                str(source_position), str(world.get_node("Player").global_position),
                str(nearby_bulb_glow.global_transform), str(local_instance_transform)
            ])
            quit(1)
            return
    if world.get_node_or_null("StreetLampGroundGlowPools") != null or int(world.get("streetlamp_pool_count")) != 0:
        push_error("The all-city ground glow pool must be removed; only nearby physical lamps may illuminate the street.")
        quit(1)
        return

    # A lamp at the outer edge of its player fade must not jump straight into
    # the distant camera mode, even while the camera is aimed directly at it.
    var edge_probe_camera_transform: Transform3D = test_camera.global_transform
    test_camera.global_position = lamp_for_test.global_position + Vector3(0.0, 5.0, 8.0)
    test_camera.look_at(lamp_for_test.global_position, Vector3.UP)
    var edge_probe_player_position := test_player_position
    edge_probe_player_position.x = lamp_for_test.global_position.x + 11.8
    edge_probe_player_position.y = lamp_for_test.global_position.y
    edge_probe_player_position.z = lamp_for_test.global_position.z
    world.get_node("Player").global_position = edge_probe_player_position
    day_night_cycle.update_visual_state(0.0)
    var edge_probe_modes: Dictionary = day_night_cycle.get("_active_lamp_ids")
    var edge_probe_mode := String(edge_probe_modes.get(lamp_for_test.get_instance_id(), ""))
    if edge_probe_mode != "player" or lamp_for_test.light_energy > 0.01:
        push_error("A previously active streetlamp must retain player mode through the outer fade without jumping to camera intensity.")
        quit(1)
        return

    # Beyond the local zone, the same source must fade smoothly into camera mode.
    edge_probe_player_position.x = lamp_for_test.global_position.x + 18.0
    world.get_node("Player").global_position = edge_probe_player_position
    day_night_cycle.update_visual_state(0.0)
    edge_probe_modes = day_night_cycle.get("_active_lamp_ids")
    var expected_camera_fade := float(day_night_cycle.call("_camera_lamp_fade", 18.0))
    if String(edge_probe_modes.get(lamp_for_test.get_instance_id(), "")) != "camera" \
            or lamp_for_test.light_energy <= 0.01 \
            or absf(expected_camera_fade - 0.34) > 0.01:
        push_error("A camera-visible streetlamp did not use the smooth 12–24 m admission fade.")
        quit(1)
        return

    world.get_node("Player").global_position = test_player_position
    test_camera.global_transform = edge_probe_camera_transform
    day_night_cycle.update_visual_state(0.0)

    # With the player outside the city but the camera aimed at a distant fixture,
    # at least one visible streetlamp should illuminate its own local area.
    var saved_player_position: Vector3 = world.get_node("Player").global_position
    var saved_camera_transform: Transform3D = test_camera.global_transform
    var far_lamp_probe: OmniLight3D = null
    var far_lamp_probe_distance := INF
    for lamp_value in registered_lamps_for_test:
        var candidate_lamp := lamp_value as OmniLight3D
        if not is_instance_valid(candidate_lamp):
            continue
        var candidate_distance := Vector2(
            candidate_lamp.global_position.x - saved_lighting_player_position.x,
            candidate_lamp.global_position.z - saved_lighting_player_position.z
        ).length()
        if candidate_distance > WorldDayNightCycle.STREET_LAMP_ACTIVATE_RADIUS + 5.0 \
                and candidate_distance < WorldDayNightCycle.STREET_LAMP_VIEW_RADIUS - 8.0 \
                and candidate_distance < far_lamp_probe_distance:
            far_lamp_probe = candidate_lamp
            far_lamp_probe_distance = candidate_distance
    if far_lamp_probe == null:
        push_error("The runtime scene has no deterministic streetlamp candidate for the camera-visible activation test.")
        quit(1)
        return

    # Keep the bulb inside the player-relative MultiMesh cull bounds, but
    # place the player outside every registered lamp's local activation zone.
    var camera_probe_player_position := Vector3.ZERO
    var best_camera_probe_clearance := -INF
    var probe_directions: Array[Vector2] = [
        Vector2(1.0, 0.0), Vector2(-1.0, 0.0),
        Vector2(0.0, 1.0), Vector2(0.0, -1.0),
        Vector2(0.7071, 0.7071), Vector2(-0.7071, 0.7071),
        Vector2(0.7071, -0.7071), Vector2(-0.7071, -0.7071)
    ]
    for direction in probe_directions:
        var candidate_player_position := far_lamp_probe.global_position + Vector3(
            direction.x * 18.0,
            saved_player_position.y - far_lamp_probe.global_position.y,
            direction.y * 18.0
        )
        var nearest_lamp_distance := INF
        for lamp_value in registered_lamps_for_test:
            var candidate_lamp := lamp_value as OmniLight3D
            if not is_instance_valid(candidate_lamp):
                continue
            var distance_to_candidate := Vector2(
                candidate_lamp.global_position.x - candidate_player_position.x,
                candidate_lamp.global_position.z - candidate_player_position.z
            ).length()
            nearest_lamp_distance = minf(nearest_lamp_distance, distance_to_candidate)
        if nearest_lamp_distance > best_camera_probe_clearance:
            best_camera_probe_clearance = nearest_lamp_distance
            camera_probe_player_position = candidate_player_position
    if best_camera_probe_clearance <= WorldDayNightCycle.STREET_LAMP_DEACTIVATE_RADIUS:
        push_error("The runtime scene has no player position outside all streetlamp local activation zones for the camera-only probe.")
        quit(1)
        return
    world.get_node("Player").global_position = camera_probe_player_position
    test_camera.global_position = far_lamp_probe.global_position + Vector3(0.0, 30.0, 40.0)
    test_camera.look_at(far_lamp_probe.global_position, Vector3.UP)
    day_night_cycle.update_visual_state(0.0)
    var camera_visible_lamps := 0
    for lamp_value in registered_lamps_for_test:
        var lamp := lamp_value as OmniLight3D
        if not is_instance_valid(lamp) or lamp.light_energy <= 0.01:
            continue
        var mode := String(day_night_cycle.get("_active_lamp_ids").get(lamp.get_instance_id(), ""))
        var camera_distance := test_camera.global_position.distance_to(lamp.global_position)
        if mode != "camera" or camera_distance > minf(test_camera.far, WorldDayNightCycle.STREET_LAMP_VIEW_RADIUS + 0.01) \
                or not is_finite(float(day_night_cycle.call("_lamp_screen_score", lamp))):
            push_error("A distant active streetlamp was not admitted strictly through the camera-visible selection path.")
            quit(1)
            return
        camera_visible_lamps += 1
    if camera_visible_lamps <= 0 or camera_visible_lamps > WorldDayNightCycle.LAMP_LOCAL_LIGHT_BUDGET:
        push_error("Camera-visible streetlamps were not activated within the bounded light budget. active=%d" % camera_visible_lamps)
        quit(1)
        return
    if day_night_cycle.get_active_lamp_bulb_glow_count() != camera_visible_lamps or not nearby_bulb_glow.visible:
        push_error("The camera-visible lamp bulbs do not match the selected distant light sources.")
        quit(1)
        return
    var glow_bounds: AABB = nearby_bulb_glow.multimesh.custom_aabb
    for far_glow_index in range(day_night_cycle.get_active_lamp_bulb_glow_count()):
        var far_glow_transform := nearby_bulb_glow.multimesh.get_instance_transform(far_glow_index)
        if not glow_bounds.has_point(far_glow_transform.origin):
            push_error("A camera-visible bulb glow lies outside the player-relative MultiMesh cull bounds.")
            quit(1)
            return
        var far_glow_data := nearby_bulb_glow.multimesh.get_instance_custom_data(far_glow_index)
        if far_glow_data.a <= 0.01:
            push_error("A selected camera-visible streetlamp has no visible bulb emission.")
            quit(1)
            return

    # The same distant city must go dark when it is no longer in the camera's
    # view and the player is outside every local activation zone.
    day_night_cycle.set_camera(null)
    day_night_cycle.update_visual_state(0.0)
    if day_night_cycle.get_active_lamp_count() != 0 or day_night_cycle.get_active_lamp_bulb_glow_count() != 0 or nearby_bulb_glow.visible:
        push_error("Streetlamps or bulb glows remain active when neither the player nor camera can see them.")
        quit(1)
        return

    world.get_node("Player").global_position = saved_player_position
    test_camera.global_transform = saved_camera_transform
    day_night_cycle.set_camera(test_camera)
    day_night_cycle.update_visual_state(0.0)

    # A fixture that was selected in the previous view must be switched off
    # when it moves behind the camera; it must not retain stale energy.
    var saved_accent_camera_transform: Transform3D = test_camera.global_transform
    var offscreen_accent_probe: OmniLight3D = null
    for accent_value in world.get("accent_lights"):
        var candidate_accent := accent_value as OmniLight3D
        if not is_instance_valid(candidate_accent):
            continue
        test_camera.global_position = candidate_accent.global_position + Vector3(0.0, 5.0, 8.0)
        test_camera.look_at(candidate_accent.global_position, Vector3.UP)
        day_night_cycle.update_visual_state(0.0)
        if candidate_accent.light_energy > 0.01 and candidate_accent.visible:
            offscreen_accent_probe = candidate_accent
            break
    if offscreen_accent_probe == null:
        push_error("The runtime scene has no selectable accent fixture for the off-screen release regression test.")
        quit(1)
        return
    var away_direction := offscreen_accent_probe.global_position - test_camera.global_position
    test_camera.look_at(test_camera.global_position - away_direction, Vector3.UP)
    var offscreen_accent_score := float(
        day_night_cycle.call("_lamp_screen_score", offscreen_accent_probe)
    )
    if is_finite(offscreen_accent_score):
        push_error("The accent release regression probe did not move behind the camera.")
        quit(1)
        return
    day_night_cycle.update_visual_state(0.0)
    if offscreen_accent_probe.light_energy > 0.01 or offscreen_accent_probe.visible:
        push_error("An accent light retained energy after moving behind the camera.")
        quit(1)
        return
    test_camera.global_transform = saved_accent_camera_transform
    day_night_cycle.set_camera(test_camera)
    day_night_cycle.update_visual_state(0.0)

    var active_accent_points := 0
    for accent_value in world.get("accent_lights"):
        var accent := accent_value as OmniLight3D
        if accent != null and accent.light_energy > 0.01:
            active_accent_points += 1
            if not accent.visible:
                push_error("An active accent light is hidden from the Mobile renderer.")
                quit(1)
                return
        elif accent != null and accent.visible:
            push_error("An inactive accent light remains visible in the Mobile light candidate list.")
            quit(1)
            return
    var active_signal_points := 0
    for signal_group in world.get("traffic_signal_groups"):
        var signal_light := signal_group.get("point_light") as OmniLight3D
        if signal_light != null and signal_light.light_energy > 0.01:
            active_signal_points += 1
            if not signal_light.visible:
                push_error("An active traffic-signal light is hidden from the Mobile renderer.")
                quit(1)
                return
        elif signal_light != null and signal_light.visible:
            push_error("An inactive traffic-signal light remains visible in the Mobile light candidate list.")
            quit(1)
            return
    if active_accent_points > WorldDayNightCycle.ACCENT_LOCAL_LIGHT_BUDGET or active_signal_points > WorldDayNightCycle.TRAFFIC_SIGNAL_LOCAL_LIGHT_BUDGET:
        push_error("Accent or traffic-signal lights exceed their explicit mobile budgets. accents=%d signals=%d" % [
            active_accent_points, active_signal_points
        ])
        quit(1)
        return
    if active_lamp_points + active_accent_points + active_signal_points > WorldDayNightCycle.MOBILE_MAX_OMNI_LIGHTS_PER_MESH:
        push_error("Active world OmniLights exceed Godot Mobile's per-mesh Omni budget. lamps=%d accents=%d signals=%d" % [
            active_lamp_points, active_accent_points, active_signal_points
        ])
        quit(1)
        return

    # Night lighting must retain one coherent directional shadow source.
    # Artificial local shadow maps stay disabled to protect mobile frame time.
    day_night_cycle.set_time_hours(0.0)
    day_night_cycle.update_visual_state(0.0)
    var moon_shadow_light := world.get("sun") as DirectionalLight3D
    if (
        WorldDayNightCycle.MOBILE_LOCAL_OMNI_SHADOW_BUDGET != 0
        or day_night_cycle.get_active_shadowed_local_light_count() != 0
        or moon_shadow_light == null
        or not moon_shadow_light.shadow_enabled
        or moon_shadow_light.light_energy < 0.05
        or moon_shadow_light.light_energy > 0.25
        or moon_shadow_light.rotation_degrees.x >= 0.0
    ):
        push_error("Night must use one low-energy above-horizon directional shadow source, with no local shadow maps.")
        quit(1)
        return
    for lamp_value in day_night_cycle.get("_lamps"):
        var no_shadow_lamp := lamp_value as OmniLight3D
        if no_shadow_lamp != null and no_shadow_lamp.shadow_enabled:
            push_error("A streetlamp has a dynamic shadow map enabled.")
            quit(1)
            return
    for accent_value in day_night_cycle.get("_accent_lights"):
        var no_shadow_accent := accent_value as OmniLight3D
        if no_shadow_accent != null and no_shadow_accent.shadow_enabled:
            push_error("A facade/sign accent light has a dynamic shadow map enabled.")
            quit(1)
            return
    for signal_group in world.get("traffic_signal_groups"):
        var no_shadow_signal := signal_group.get("point_light") as OmniLight3D
        if no_shadow_signal != null and no_shadow_signal.shadow_enabled:
            push_error("A traffic-signal local light has a dynamic shadow map enabled.")
            quit(1)
            return
    for lamp_value in world_lamps:
        var lamp := lamp_value as OmniLight3D
        if absf(lamp.omni_range - 12.0) > 0.01:
            push_error("Streetlamp illumination radius must remain local (12 m), not bridge gaps across the street grid.")
            quit(1)
            return
    var panorama_material := world.get("distant_city_material") as ShaderMaterial
    if panorama_material == null:
        push_error("Distant city panorama material is unavailable for daylight verification.")
        quit(1)
        return
    world.set("world_time", 12.0)
    world.call("_update_sun", 1.0)
    var daylight_shadow_light := world.get("sun") as DirectionalLight3D
    if (
        day_night_cycle.get_active_shadowed_local_light_count() != 0
        or daylight_shadow_light == null
        or not daylight_shadow_light.shadow_enabled
        or daylight_shadow_light.light_energy < 1.20
    ):
        push_error("Daylight must retain directional shadows while all artificial local shadow maps remain disabled.")
        quit(1)
        return
    if float(panorama_material.get_shader_parameter("night_amount")) > 0.02:
        push_error("Distant panorama remains dark during full daylight.")
        quit(1)
        return
    for lamp_value in world_lamps:
        var daylight_lamp := lamp_value as OmniLight3D
        if daylight_lamp.visible or daylight_lamp.light_energy > 0.01:
            push_error("Streetlamp OmniLights must be fully hidden during daylight.")
            quit(1)
            return
    if day_night_cycle.get_active_lamp_bulb_glow_count() != 0 or nearby_bulb_glow.visible:
        push_error("Lamp bulb glow overlays must be fully hidden during daylight.")
        quit(1)
        return
    world.set("world_time", saved_lighting_time)
    world.call("_update_sun", 1.0)
    world.get_node("Player").global_position = saved_lighting_player_position
    day_night_cycle.update_visual_state(0.0)

    var player_sprite := world.get_node("Player/OriginalPlayerSprite") as Sprite3D
    if player_sprite == null or player_sprite.layers != 3 or not player_sprite.shaded:
        push_error("Player sprite must receive world lighting on layer 1 and isolated character fill on layer 2.")
        quit(1)
        return
    if player_sprite.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
        push_error("The actual alpha-cut sprite must cast the directional daylight shadow; no capsule proxy is used.")
        quit(1)
        return
    var shadow_anchor_player := world.get_node("Player") as PlayerController
    if shadow_anchor_player == null or not _verify_player_shadow_ground_anchor(shadow_anchor_player):
        push_error("Every forward-walk/run sprite frame must keep its lowest opaque pixel on the player's ground plane.")
        quit(1)
        return
    var character_light := player_sprite.get_node_or_null("CharacterColoredLight") as OmniLight3D
    if character_light == null or character_light.light_cull_mask != 2 or (character_light.light_cull_mask & 1) != 0 or character_light.shadow_enabled:
        push_error("Character colored fill must remain isolated on layer 2, illuminate no world geometry and allocate no shadow map.")
        quit(1)
        return
    var player_sun := world.get("sun") as DirectionalLight3D
    if player_sun == null or (player_sun.light_cull_mask & player_sprite.layers) == 0:
        push_error("The player sprite cannot receive directional sunlight/shadows because its render layer misses the sun mask.")
        quit(1)
        return
    if world.get_node("Player").get_node_or_null("PlayerShadowCaster") != null:
        push_error("The fake capsule player shadow proxy must not be present.")
        quit(1)
        return
    if player_sprite.modulate != Color.WHITE:
        push_error("The character sprite must not be darkened by a night albedo tint.")
        quit(1)
        return
    world.get_node("Player").call("set_local_light", Color("#ffb52f"), 1.25)
    if character_light.light_color != Color("#ffb52f") or character_light.light_energy < 1.0:
        push_error("Colored source light is not forwarded to the player.")
        quit(1)
        return

    var flashlight := world.get_node("Player").get_node_or_null("PlayerFlashlight") as SpotLight3D
    var flashlight_fill := world.get_node("Player").get_node_or_null("PlayerFlashlightSoftFill") as SpotLight3D
    var ground := world.get_node_or_null("Ground") as MeshInstance3D
    var road: MeshInstance3D
    for road_candidate_value in world.get_tree().get_nodes_in_group("surface_road"):
        var road_candidate := road_candidate_value as MeshInstance3D
        if not is_instance_valid(road_candidate):
            continue
        var road_candidate_material := road_candidate.material_override as StandardMaterial3D
        if road_candidate_material != null and String(road_candidate_material.get_meta("light_receiver_texture", "")) == "asphalt":
            road = road_candidate
            break
    if flashlight == null or (flashlight.light_cull_mask & 1) == 0:
        push_error("Flashlight does not illuminate world render layer 1.")
        quit(1)
        return
    var shadow_test_player := world.get_node("Player") as PlayerController
    if shadow_test_player == null:
        push_error("Player controller is unavailable for local-light shadow validation.")
        quit(1)
        return
    shadow_test_player.set_world_illumination(0.0)
    shadow_test_player.set_local_light(Color.WHITE, 0.0)
    shadow_test_player.set_flashlight(true)
    if flashlight.shadow_enabled or flashlight_fill.shadow_enabled or not flashlight.visible:
        push_error("The player's flashlight and soft-fill beam must illuminate without enabling local shadow maps.")
        quit(1)
        return
    if not character_light.visible or character_light.light_energy < PlayerController.FLASHLIGHT_CHARACTER_FILL_ENERGY - 0.001 or character_light.light_cull_mask != 2:
        push_error("The flashlight must also illuminate the character sprite through its isolated fill without lighting world geometry.")
        quit(1)
        return
    shadow_test_player.set_flashlight(false)
    if flashlight.shadow_enabled or flashlight.visible:
        push_error("Disabling the flashlight must turn off its unshadowed spot source.")
        quit(1)
        return
    if character_light.visible or character_light.light_energy > 0.015:
        push_error("The character-only flashlight fill must switch off when the flashlight is disabled and no street light reaches the player.")
        quit(1)
        return
    day_night_cycle.update_visual_state(1.0)
    if flashlight_fill == null or (flashlight_fill.light_cull_mask & 1) == 0 or flashlight_fill.spot_angle <= flashlight.spot_angle:
        push_error("Soft flashlight penumbra is missing or narrower than the core beam.")
        quit(1)
        return
    var player_spotlight_count := 0
    for child in world.get_node("Player").get_children():
        if child is SpotLight3D and (child.light_cull_mask & 1) != 0:
            player_spotlight_count += 1
    if player_spotlight_count > WorldDayNightCycle.MOBILE_MAX_SPOT_LIGHTS_PER_MESH:
        push_error("Player/world SpotLights exceed Godot Mobile's separate per-mesh spot budget.")
        quit(1)
        return
    if ground == null or road == null or (ground.layers & flashlight.light_cull_mask) == 0 or (road.layers & flashlight.light_cull_mask) == 0:
        push_error("Grass ground and asphalt road are outside the flashlight light mask.")
        quit(1)
        return
    var grass_material := ground.material_override as StandardMaterial3D
    var asphalt_material := road.material_override as StandardMaterial3D
    if grass_material == null or asphalt_material == null or grass_material.diffuse_mode != BaseMaterial3D.DIFFUSE_LAMBERT or asphalt_material.diffuse_mode != BaseMaterial3D.DIFFUSE_LAMBERT:
        push_error("Ground and asphalt must retain a diffuse lighting response.")
        quit(1)
        return
    if grass_material.albedo_color.get_luminance() < 0.20:
        push_error("City grass albedo is too dark for the flashlight diffuse response.")
        quit(1)
        return
    if asphalt_material.roughness < 0.60 or asphalt_material.get_specular() > 0.55 or asphalt_material.specular_mode == BaseMaterial3D.SPECULAR_DISABLED:
        push_error("Road asphalt must keep a diffuse receiver response without an exaggerated specular boost.")
        quit(1)
        return

    var surface_lighting_report: Dictionary = world.call("get_surface_lighting_report")
    var receiver_mesh_count := int(surface_lighting_report.get("receiver_mesh_count", 0))
    var receiver_profile_errors := int(surface_lighting_report.get("receiver_profile_errors", -1))
    var receiver_texture_counts: Dictionary = surface_lighting_report.get("receiver_texture_counts", {})
    if receiver_mesh_count < 500 or receiver_profile_errors != 0:
        push_error("The complete level does not use one coherent light-receiver profile. meshes=%d errors=%d" % [
            receiver_mesh_count, receiver_profile_errors
        ])
        quit(1)
        return
    for required_texture in ["asphalt", "paving", "grass", "plaster", "terracotta"]:
        if int(receiver_texture_counts.get(required_texture, 0)) <= 0:
            push_error("A major textured surface family is missing from the receiver audit: " + required_texture)
            quit(1)
            return
    var real_mesh_counts: Dictionary = surface_lighting_report.get("mesh_counts", {})
    if int(real_mesh_counts.get("road", 0)) <= 0 or int(real_mesh_counts.get("sidewalk", 0)) <= 0:
        push_error("Merged road and sidewalk geometry batches are not registered for lighting checks.")
        quit(1)
        return
    for surface_name in ["road", "sidewalk", "curb", "marking", "crosswalk"]:
        var surface_profile: Dictionary = surface_lighting_report.get(surface_name, {})
        if surface_profile.is_empty():
            push_error("Light-receiver profile is not registered for surface: " + surface_name)
            quit(1)
            return
        if int(surface_profile.get("diffuse_mode", -1)) != BaseMaterial3D.DIFFUSE_LAMBERT or int(surface_profile.get("shading_mode", -1)) != BaseMaterial3D.SHADING_MODE_PER_PIXEL:
            push_error("Surface does not use per-pixel Lambert direct lighting: " + surface_name)
            quit(1)
            return
        if int(surface_profile.get("specular_mode", -1)) == BaseMaterial3D.SPECULAR_DISABLED or float(surface_profile.get("specular", 0.0)) < 0.10 or float(surface_profile.get("specular", 0.0)) > 0.55:
            push_error("Surface has no specular response or an excessive specular boost: " + surface_name)
            quit(1)
            return
    var road_profile: Dictionary = surface_lighting_report.get("road", {})
    var sidewalk_profile: Dictionary = surface_lighting_report.get("sidewalk", {})
    if bool(road_profile.get("normal_enabled", true)) or bool(sidewalk_profile.get("normal_enabled", true)):
        push_error("Road and sidewalk must keep flat receiver normals for stable flashlight response.")
        quit(1)
        return
    for surface_group in ["surface_road", "surface_sidewalk", "surface_curb", "surface_road_marking", "surface_crosswalk"]:
        for surface_node in world.get_tree().get_nodes_in_group(surface_group):
            var surface_mesh := surface_node as MeshInstance3D
            if surface_mesh == null or surface_mesh.layers != 1:
                push_error("A road/sidewalk mesh is outside the flashlight render layer.")
                quit(1)
                return
    if absf(flashlight.light_energy - 3.6) > 0.001 or absf(flashlight.spot_range - 12.0) > 0.001 or absf(flashlight.spot_angle - 38.0) > 0.001 or absf(flashlight.light_specular - 0.48) > 0.001:
        push_error("Player flashlight does not match the updated 3.6 / 12 m / 38 degree floor-coverage profile.")
        quit(1)
        return
    if absf(flashlight_fill.light_energy - 0.82) > 0.001 or absf(flashlight_fill.spot_range - 12.5) > 0.001 or absf(flashlight_fill.spot_angle - 56.0) > 0.001 or absf(flashlight_fill.light_specular - 0.24) > 0.001:
        push_error("Player flashlight soft fill does not match the updated 0.82 / 12.5 m / 56 degree profile.")
        quit(1)
        return
    var surface_library := world.get("surface_library") as WorldSurfaceLibrary
    if surface_library == null:
        push_error("The surface texture library is missing after level generation.")
        quit(1)
        return
    var surface_textures: Dictionary = surface_library.surface_textures
    if surface_library.pixel_art_texture == null:
        push_error("The shared pixel-art texture for architectural details was not regenerated.")
        quit(1)
        return
    var pixel_art_image := surface_library.pixel_art_texture.get_image()
    if pixel_art_image == null or not pixel_art_image.has_mipmaps():
        push_error("The shared pixel-art dither texture must contain a mipmap chain.")
        quit(1)
        return
    var generic_detail_material := surface_library.make_material(Color("#c9b99a"), 0.94)
    if (
        generic_detail_material.albedo_texture != surface_library.pixel_art_texture
        or generic_detail_material.texture_filter != BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
    ):
        push_error("Generic house trim/details must preserve nearest pixel-art filtering with mipmaps.")
        quit(1)
        return
    for required_texture in ["paving", "terracotta", "plaster", "grass", "brick", "asphalt"]:
        if not surface_textures.has(required_texture) or surface_textures[required_texture] == null:
            push_error("A required atlas-backed surface texture is missing: " + required_texture)
            quit(1)
            return
        var required_image := (surface_textures[required_texture] as Texture2D).get_image()
        if required_image == null or not required_image.has_mipmaps():
            push_error("A world surface texture is missing its mipmap chain: " + required_texture)
            quit(1)
            return
    if surface_textures["paving"] == surface_textures["terracotta"]:
        push_error("Paving and roof atlas entries resolve to the same texture resource.")
        quit(1)
        return
    var texture_sources: Dictionary = surface_library.surface_texture_sources
    if String(texture_sources.get("paving", "")) != "procedural":
        push_error("Sidewalk paving must come from the dedicated generated paver texture, not an unverified atlas quadrant.")
        quit(1)
        return
    var paving_image := (surface_textures["paving"] as Texture2D).get_image()
    var roof_image := (surface_textures["terracotta"] as Texture2D).get_image()
    if paving_image == null or roof_image == null:
        push_error("Surface texture images could not be read for texel-level material validation.")
        quit(1)
        return
    var paving_joint := paving_image.get_pixel(0, 0)
    var paving_slab := paving_image.get_pixel(4, 4)
    if paving_slab.r < 0.50 or absf(paving_slab.r - paving_slab.g) > 0.07 or absf(paving_slab.g - paving_slab.b) > 0.12:
        push_error("Paving texels are not neutral concrete-grey.")
        quit(1)
        return
    if paving_slab.r - paving_joint.r < 0.18:
        push_error("Generated paving is missing its visible slab/joint pattern.")
        quit(1)
        return
    if String(texture_sources.get("terracotta", "")) != "atlas":
        push_error("Roof material must retain its dedicated source atlas tile.")
        quit(1)
        return

    var asphalt_texture_image_data := (surface_textures["asphalt"] as Texture2D).get_image().get_data()
    var paving_texture_image_data := (surface_textures["paving"] as Texture2D).get_image().get_data()
    var merged_road_texture_verified := false
    var merged_sidewalk_texture_verified := false
    var merged_marking_verified := false
    var merged_crosswalk_verified := false
    var merged_house_detail_families := {
        "house_roof_detail": false,
        "house_window_detail": false,
        "house_cornice_detail": false,
        "house_gutter_detail": false,
        "house_garage_detail": false
    }
    for batch in world.get_tree().get_nodes_in_group("static_merged_batch"):
        var batch_mesh := batch as MeshInstance3D
        for detail_group in merged_house_detail_families.keys():
            if batch_mesh.is_in_group(String(detail_group)):
                merged_house_detail_families[detail_group] = true
        var batch_material := batch_mesh.material_override as StandardMaterial3D
        if batch_material == null:
            continue
        if batch_mesh.is_in_group("surface_road"):
            var road_batch_texture := batch_material.albedo_texture as Texture2D
            var road_batch_image := road_batch_texture.get_image() if road_batch_texture != null else null
            if String(batch_material.get_meta("light_receiver_texture", "")) != "asphalt" or road_batch_image == null or road_batch_image.get_data() != asphalt_texture_image_data:
                push_error("A merged road batch does not preserve the asphalt texture pixels.")
                quit(1)
                return
            merged_road_texture_verified = true
        if batch_mesh.is_in_group("surface_sidewalk"):
            var sidewalk_batch_texture := batch_material.albedo_texture as Texture2D
            var sidewalk_batch_image := sidewalk_batch_texture.get_image() if sidewalk_batch_texture != null else null
            if String(batch_material.get_meta("light_receiver_texture", "")) != "paving" or sidewalk_batch_image == null or sidewalk_batch_image.get_data() != paving_texture_image_data:
                push_error("A merged sidewalk batch does not preserve the paving texture pixels.")
                quit(1)
                return
            merged_sidewalk_texture_verified = true
        if batch_mesh.is_in_group("surface_road_marking"):
            if (
                batch_material.diffuse_mode != BaseMaterial3D.DIFFUSE_LAMBERT
                or batch_material.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL
                or batch_mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            ):
                push_error("Merged road markings must keep per-pixel lighting and must not cast duplicate asphalt shadows.")
                quit(1)
                return
            merged_marking_verified = true
        if batch_mesh.is_in_group("surface_crosswalk"):
            if (
                batch_material.diffuse_mode != BaseMaterial3D.DIFFUSE_LAMBERT
                or batch_material.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL
                or batch_mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            ):
                push_error("Merged crosswalks must keep per-pixel lighting and must not cast duplicate asphalt shadows.")
                quit(1)
                return
            merged_crosswalk_verified = true
    if not merged_road_texture_verified or not merged_sidewalk_texture_verified or not merged_marking_verified or not merged_crosswalk_verified:
        push_error("Post-merge road, sidewalk, lane-marking and crosswalk material provenance could not be verified.")
        quit(1)
        return
    var highest_road_top := -100000.0
    var found_road_bounds := false
    for road_value in world.get_tree().get_nodes_in_group("surface_road"):
        var road_mesh := road_value as MeshInstance3D
        if road_mesh == null or road_mesh.mesh == null:
            continue
        var road_bounds := _mesh_world_aabb(road_mesh)
        highest_road_top = maxf(highest_road_top, road_bounds.position.y + road_bounds.size.y)
        found_road_bounds = true
    var lowest_marking_bottom := 100000.0
    var found_marking_bounds := false
    for marking_value in world.get_tree().get_nodes_in_group("surface_road_marking"):
        var marking_mesh := marking_value as MeshInstance3D
        if marking_mesh == null or marking_mesh.mesh == null:
            continue
        var marking_bounds := _mesh_world_aabb(marking_mesh)
        lowest_marking_bottom = minf(lowest_marking_bottom, marking_bounds.position.y)
        found_marking_bounds = true
    if (
        not found_road_bounds
        or not found_marking_bounds
        or lowest_marking_bottom - highest_road_top < 0.005
    ):
        push_error("Merged road markings must keep at least 5 mm of clearance above asphalt to avoid z-fighting.")
        quit(1)
        return
    for detail_group in merged_house_detail_families.keys():
        if not bool(merged_house_detail_families[detail_group]):
            push_error("A house-detail family disappeared during static batching: " + String(detail_group))
            quit(1)
            return

    var grass_texture_image_data := (grass_material.albedo_texture as Texture2D).get_image().get_data()
    var grass_batches := 0
    for batch in world.get_tree().get_nodes_in_group("static_merged_batch"):
        var batch_mesh := batch as MeshInstance3D
        var batch_material := batch_mesh.material_override as StandardMaterial3D
        if batch_material == null or String(batch_material.get_meta("light_receiver_texture", "")) != "grass":
            continue
        var grass_batch_texture := batch_material.albedo_texture as Texture2D
        var grass_batch_image := grass_batch_texture.get_image() if grass_batch_texture != null else null
        if grass_batch_image != null and grass_batch_image.get_data() == grass_texture_image_data:
            if batch_mesh.layers != 1 or batch_material.diffuse_mode != BaseMaterial3D.DIFFUSE_LAMBERT:
                push_error("Merged grass geometry lost the flashlight receiving layer or diffuse response.")
                quit(1)
                return
            grass_batches += 1
    var receiver_batches := 0
    for batch in world.get_tree().get_nodes_in_group("static_merged_batch"):
        var batch_node := batch as MeshInstance3D
        var batch_material := batch_node.material_override as StandardMaterial3D
        if batch_material != null and batch_material.has_meta("light_receiver_surface"):
            if batch_node.layers != 1 or batch_material.diffuse_mode != BaseMaterial3D.DIFFUSE_LAMBERT                     or batch_material.specular_mode == BaseMaterial3D.SPECULAR_DISABLED:
                push_error("A merged textured receiver batch lost its standardized lighting profile.")
                quit(1)
                return
            receiver_batches += 1
    if grass_batches <= 0 or receiver_batches < 4:
        push_error("Merged city/park/road receiver batches are incomplete. grass=%d receivers=%d" % [
            grass_batches, receiver_batches
        ])
        quit(1)
        return
    if int(world.get("ground_tile_count")) != 36:
        push_error("City grass must be split into 36 spatial light-receiver tiles.")
        quit(1)
        return
    if ground.scale.x > 54.1 or ground.scale.z > 54.1:
        push_error("The retained diagnostic ground mesh still has an oversized world AABB.")
        quit(1)
        return

    var camera := world.get("camera") as Camera3D
    if camera == null or absf(camera.far - 160.0) > 0.01:
        push_error("Default mobile camera far plane must match the 160 m visibility setting.")
        quit(1)
        return
    if absf(float(world.get("camera_pitch_degrees")) - 25.0) > 0.001:
        push_error("The original 25-degree default camera pitch was not restored.")
        quit(1)
        return

    var boundary_walls: Array = world.get_tree().get_nodes_in_group("world_boundary_wall")
    if boundary_walls.size() != 4:
        push_error("The world perimeter must have four invisible collision walls.")
        quit(1)
        return
    for boundary in boundary_walls:
        var boundary_body := boundary as StaticBody3D
        var boundary_shape := boundary_body.get_node_or_null("BoundaryCollision") as CollisionShape3D
        if boundary_body == null or boundary_shape == null or not (boundary_shape.shape is BoxShape3D):
            push_error("An invisible world boundary wall has no box collision.")
            quit(1)
            return
        var boundary_box := boundary_shape.shape as BoxShape3D
        if boundary_box.size.y < 9.5 or boundary_body.collision_layer != 1:
            push_error("The invisible world boundary wall is too low or on the wrong collision layer.")
            quit(1)
            return
        if boundary_body.find_children("*", "MeshInstance3D", true, false).size() > 0:
            push_error("The world boundary must stay visually invisible.")
            quit(1)
            return
    var edge_ray := PhysicsRayQueryParameters3D.create(
        Vector3(146.4, 2.0, 0.0),
        Vector3(149.0, 2.0, 0.0)
    )
    var edge_hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(edge_ray)
    var edge_collider := edge_hit.get("collider") as StaticBody3D
    if edge_collider == null or not edge_collider.is_in_group("world_boundary_wall"):
        push_error("The outer edge of the map is not physically blocked.")
        quit(1)
        return

    var sun := world.get("sun") as DirectionalLight3D
    if sun == null:
        push_error("Sun was not created; environment initialization aborted.")
        quit(1)
        return
    var previous_sun_rotation: Vector3 = sun.rotation_degrees
    world.set("world_time", float(world.get("world_time")) + 0.25)
    world.call("_update_sun_shadow_transform")
    if sun.rotation_degrees == previous_sun_rotation:
        push_error("Directional sun shadow transform is not refreshed with time.")
        quit(1)
        return
    var environment := world.get("world_environment") as Environment
    if environment == null or environment.fog_enabled:
        push_error("World environment is missing or distance fog is enabled.")
        quit(1)
        return

    var visibility_camera := world.get("camera") as Camera3D
    if visibility_camera == null or absf(visibility_camera.far - 160.0) > 0.01:
        push_error("Default camera visibility distance must be 160 m.")
        quit(1)
        return
    var settings_hud := world.get_node_or_null("HUD")
    var hud_sliders: Dictionary = settings_hud.get("camera_sliders") if settings_hud != null else {}
    var visibility_slider := hud_sliders.get("visibility") as HSlider
    if visibility_slider == null or absf(visibility_slider.min_value - 80.0) > 0.01 or absf(visibility_slider.max_value - 240.0) > 0.01 or absf(visibility_slider.step - 10.0) > 0.01 or absf(visibility_slider.value - 160.0) > 0.01:
        push_error("The settings visibility slider must expose 80–240 m in 10 m steps and default to 160 m.")
        quit(1)
        return
    var visibility_skyline_root := world.get("distant_skyline_root") as DistantCityPanorama
    var initial_skyline_radius := float(world.get("distant_skyline_radius"))
    visibility_slider.value = 240.0
    if absf(visibility_camera.far - 240.0) > 0.01 or absf(float(world.get("visibility_distance")) - 240.0) > 0.01:
        push_error("Moving the visibility slider to 240 m did not update the live camera.")
        quit(1)
        return
    if float(world.get("distant_skyline_radius")) < initial_skyline_radius + 60.0:
        push_error("The distant city panorama did not move outward when view distance increased.")
        quit(1)
        return
    if visibility_skyline_root == null or absf(visibility_skyline_root.horizon_radius - 228.0) > 0.1:
        push_error("The distant skyline ring is not synchronized with the 240 m visibility limit.")
        quit(1)
        return
    for skyline_child in visibility_skyline_root.get_children():
        var skyline_multi := skyline_child as MultiMeshInstance3D
        if skyline_multi == null or skyline_multi.multimesh == null:
            continue
        for instance_index in range(skyline_multi.multimesh.instance_count):
            var instance_position: Vector3 = skyline_multi.multimesh.get_instance_transform(instance_index).origin
            if not skyline_multi.multimesh.custom_aabb.has_point(instance_position):
                push_error("The moved skyline instance is outside its updated culling bounds.")
                quit(1)
                return
    var visibility_post := world.get("post_effect_material") as ShaderMaterial
    if absf(float(visibility_post.get_shader_parameter("depth_blur_end")) - 182.4) > 0.05 or absf(float(visibility_post.get_shader_parameter("haze_end_distance")) - 225.6) > 0.05:
        push_error("Depth blur and horizon haze must scale with the selected visibility distance.")
        quit(1)
        return
    world.call("set_visibility_distance", 80.0)
    if absf(visibility_camera.far - 80.0) > 0.01 or float(world.get("distant_skyline_radius")) >= initial_skyline_radius:
        push_error("Visibility distance cannot reduce both camera and distant skyline to the 80 m minimum.")
        quit(1)
        return
    world.call("set_visibility_distance", 300.0)
    if absf(visibility_camera.far - 240.0) > 0.01:
        push_error("Visibility distance must clamp at its 240 m maximum.")
        quit(1)
        return
    world.call("set_visibility_distance", 160.0)
    visibility_slider.set_value_no_signal(160.0)

    var post_material := world.get("post_effect_material") as ShaderMaterial
    if post_material == null:
        push_error("Post-processing shader material was not created.")
        quit(1)
        return
    if absf(float(post_material.get_shader_parameter("depth_blur_start")) - 88.0) > 0.01:
        push_error("Progressive distance blur must begin at the configured near depth.")
        quit(1)
        return
    if absf(float(post_material.get_shader_parameter("depth_blur_end")) - 121.6) > 0.01:
        push_error("Progressive distance blur ends before the culling edge.")
        quit(1)
        return
    if absf(float(post_material.get_shader_parameter("haze_start_distance")) - 131.2) > 0.05 or absf(float(post_material.get_shader_parameter("haze_end_distance")) - 150.4) > 0.05:
        push_error("Horizon haze must follow the selected camera visibility distance.")
        quit(1)
        return
    if float(post_material.get_shader_parameter("boundary_haze_strength")) < 0.045 or float(post_material.get_shader_parameter("boundary_haze_strength")) > 0.065:
        push_error("Far-boundary haze is missing or too strong.")
        quit(1)
        return
    var shader_code: String = post_material.shader.code
    if not shader_code.contains("INV_PROJECTION_MATRIX"):
        push_error("Depth blur does not reconstruct view-space distance from the actual depth buffer.")
        quit(1)
        return
    if not shader_code.contains("progressive_depth_blur") or not shader_code.contains("distance_blur_mix") or not shader_code.contains("filter_linear_mipmap") or not shader_code.contains("textureLod(screen_texture, SCREEN_UV, blur_lod)") or not shader_code.contains("progressive_depth_blur * 1.15") or not shader_code.contains("length(view_position_xyz)"):
        push_error("Distance blur must use a stable, low-mip screen sample rather than multiple displaced taps.")
        quit(1)
        return
    if shader_code.contains("SCREEN_UV + vec2(px") or shader_code.contains("blur_radius"):
        push_error("The old multi-tap blur that caused strobing is still active.")
        quit(1)
        return
    if shader_code.contains("day_vignette"):
        push_error("Daytime white vignette should be completely removed.")
        quit(1)
        return
    if float(post_material.get_shader_parameter("glasses_blur_scale")) < 0.95 or float(post_material.get_shader_parameter("glasses_blur_scale")) > 1.05:
        push_error("Glasses OFF defocus strength must be strong enough to be clearly visible.")
        quit(1)
        return
    if float(post_material.get_shader_parameter("glasses_blur")) > 0.05:
        push_error("Glasses should start ON.")
        quit(1)
        return
    if not shader_code.contains("INV_VIEW_MATRIX") or not shader_code.contains("distance(world_position, player_world_position)"):
        push_error("Glasses OFF blur must use reconstructed world position and measure distance from the player, not from the camera.")
        quit(1)
        return
    if absf(float(post_material.get_shader_parameter("glasses_start_distance")) - 7.0) > 0.01:
        push_error("Glasses OFF blur must leave the immediate 7 m player area in focus.")
        quit(1)
        return
    if absf(float(post_material.get_shader_parameter("glasses_full_blur_distance")) - 34.0) > 0.01:
        push_error("Glasses OFF blur must ramp progressively to its far-field level by 34 m from the player.")
        quit(1)
        return
    if absf(float(post_material.get_shader_parameter("glasses_max_mix")) - 0.62) > 0.01:
        push_error("Glasses OFF blur strength is not bounded; the whole screen could be softened excessively.")
        quit(1)
        return
    if shader_code.contains("smoothstep(3.0, 14.0, view_distance)"):
        push_error("The old camera-distance full-screen glasses blur is still active.")
        quit(1)
        return

    var skyline_material := world.get("sky_material") as ShaderMaterial
    var skyline_code: String = skyline_material.shader.code if skyline_material != null and skyline_material.shader != null else ""
    if skyline_material == null or not skyline_code.contains("shader_type sky") or not skyline_code.contains("skyline_night"):
        push_error("The replacement sky gradient was not initialized.")
        quit(1)
        return
    if skyline_code.contains("building_top") or skyline_code.contains("window_halo_mask") or skyline_code.contains("distant_ridge"):
        push_error("The previous shader-drawn skyline has not been removed.")
        quit(1)
        return
    var skyline_root := world.get_node_or_null("DistantSkyline360") as Node3D
    if skyline_root == null or not skyline_root.is_in_group("distant_skyline") or int(world.get("distant_city_building_count")) != 144:
        push_error("The actual 3D 360-degree low-rise skyline was not instantiated.")
        quit(1)
        return
    if absf(float(world.get("distant_skyline_radius")) - 152.0) > 0.01 or absf(float(skyline_root.get_meta("horizon_radius")) - 152.0) > 0.01:
        push_error("The 3D city panorama does not follow the default visibility distance.")
        quit(1)
        return
    var skyline_bodies := skyline_root.get_node_or_null("BuildingBodies") as MultiMeshInstance3D
    var skyline_roofs := skyline_root.get_node_or_null("BuildingRoofs") as MultiMeshInstance3D
    var skyline_windows := skyline_root.get_node_or_null("BuildingWindows") as MultiMeshInstance3D
    var skyline_doors := skyline_root.get_node_or_null("BuildingDoors") as MultiMeshInstance3D
    var skyline_balconies := skyline_root.get_node_or_null("BuildingBalconies") as MultiMeshInstance3D
    var skyline_cornices := skyline_root.get_node_or_null("BuildingCornices") as MultiMeshInstance3D
    var skyline_chimneys := skyline_root.get_node_or_null("BuildingChimneys") as MultiMeshInstance3D
    var skyline_crowns := skyline_root.get_node_or_null("TreeCrowns") as MultiMeshInstance3D
    var skyline_trunks := skyline_root.get_node_or_null("TreeTrunks") as MultiMeshInstance3D
    if skyline_bodies == null or skyline_roofs == null or skyline_windows == null or skyline_doors == null or skyline_balconies == null or skyline_cornices == null or skyline_chimneys == null or skyline_crowns == null or skyline_trunks == null:
        push_error("One or more new low-rise skyline geometry batches are missing.")
        quit(1)
        return
    if float(skyline_root.get_meta("low_rise_max_height", 99.0)) > 6.36 or float(skyline_root.get_meta("low_rise_min_height", 0.0)) < 3.6:
        push_error("Distant neighbourhood buildings are not within the intended low-rise height range.")
        quit(1)
        return
    if skyline_bodies.multimesh.instance_count != 144 or skyline_roofs.multimesh.instance_count != 144 or skyline_windows.multimesh.instance_count != 576:
        push_error("Distant skyline batch counts do not contain all facade/roof/window geometry.")
        quit(1)
        return
    if skyline_doors.multimesh.instance_count != 144 or skyline_balconies.multimesh.instance_count != 72 or skyline_cornices.multimesh.instance_count != 144 or skyline_chimneys.multimesh.instance_count != 48:
        push_error("The redesigned low-rise skyline is missing facade details and architectural variety.")
        quit(1)
        return
    if skyline_crowns.multimesh.instance_count != 36 or skyline_trunks.multimesh.instance_count != 36:
        push_error("The distant skyline has no complete line of trees.")
        quit(1)
        return
    var skyline_body_material := world.get("distant_city_material") as ShaderMaterial
    var skyline_body_shader := skyline_body_material.shader.code if skyline_body_material != null and skyline_body_material.shader != null else ""
    if skyline_body_material == null or not skyline_body_shader.contains("twilight_amount") or not skyline_body_shader.contains("night_amount") or not skyline_body_shader.contains("ALBEDO"):
        push_error("Distant skyline facade materials do not respond to the day/night cycle.")
        quit(1)
        return
    var skyline_hills := skyline_root.get_node_or_null("RollingHills") as MultiMeshInstance3D
    var skyline_window_material := skyline_windows.material_override as ShaderMaterial
    if skyline_hills == null or skyline_hills.multimesh == null or skyline_hills.multimesh.instance_count != 40:
        push_error("The panorama is missing its rolling landscape layer.")
        quit(1)
        return
    if skyline_window_material == null or skyline_window_material.shader == null or not skyline_window_material.shader.code.contains("EMISSION") or not skyline_window_material.shader.code.contains("night_amount"):
        push_error("Distant city windows do not illuminate gradually after dusk.")
        quit(1)
        return
    var park_roots: Array = world.get_tree().get_nodes_in_group("city_park")
    if park_roots.size() != 1:
        push_error("The city must contain exactly one large public park.")
        quit(1)
        return
    var park := park_roots[0] as Node3D
    if park.name != "LargeTownPark" or park.get_meta("park_size") != Vector2(60.0, 60.0):
        push_error("The new park does not occupy its intended four-block, 60-by-60 footprint.")
        quit(1)
        return
    if park.find_children("LowPolyTree_*", "Node3D", true, false).size() < 24 or park.find_children("ParkPlayground", "Node3D", true, false).size() != 1:
        push_error("The park is missing its tree groves or playground.")
        quit(1)
        return
    var expected_tree_detail_meshes := world.get_tree().get_nodes_in_group("world_tree").size() * 45
    if int(world.get("tree_detail_mesh_count")) != expected_tree_detail_meshes:
        push_error("Tree branch/foliage component count is not exactly 3x the original budget. actual=%d expected=%d" % [
            int(world.get("tree_detail_mesh_count")), expected_tree_detail_meshes
        ])
        quit(1)
        return
    var playground := park.get_node_or_null("ParkPlayground") as Node3D
    if playground == null or playground.position.distance_to(Vector3(-21.0, 0.0, -21.0)) > 0.01:
        push_error("The park playground is not in its corrected, path-clear location.")
        quit(1)
        return
    var hospitals: Array = world.get_tree().get_nodes_in_group("city_hospital")
    var public_parking: Array = world.get_tree().get_nodes_in_group("city_public_parking")
    if hospitals.size() != 1 or public_parking.size() != 1:
        push_error("The hospital or public parking facility is missing from the city plan.")
        quit(1)
        return
    if (hospitals[0] as Node3D).find_children("*", "StaticBody3D", true, false).is_empty():
        push_error("The hospital does not have collision for its building volume.")
        quit(1)
        return
    if world.get_tree().get_nodes_in_group("city_parking_space").size() < 15 or world.get_tree().get_nodes_in_group("parked_vehicle").size() < 8:
        push_error("Marked parking bays or parked vehicle models are missing.")
        quit(1)
        return
    if world.get_tree().get_nodes_in_group("residential_garage").size() < city_houses.size() or world.get_tree().get_nodes_in_group("residential_driveway").size() < city_houses.size():
        push_error("Not every generated home has a garage and driveway.")
        quit(1)
        return
    var test_roof := world.call("_roof_surface_mat", Color("#785345")) as StandardMaterial3D
    var test_wall := world.call("_surface_mat", Color("#a98d73"), 0.9, "plaster") as StandardMaterial3D
    if test_roof == null or test_wall == null or test_roof.albedo_texture != surface_textures.get("terracotta") or test_wall.albedo_texture != surface_textures.get("plaster"):
        push_error("House wall/roof materials lost their intended texture resources.")
        quit(1)
        return
    if (
        test_roof.uv1_triplanar
        or test_roof.uv1_world_triplanar
        or absf(test_roof.uv1_scale.x - 0.32) > 0.001
        or not test_wall.uv1_triplanar
        or not test_wall.uv1_world_triplanar
        or test_roof.texture_filter != BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        or test_wall.texture_filter != BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        or absf(test_wall.uv1_triplanar_sharpness - 4.0) > 0.001
    ):
        push_error("House roofs and facades must use mipmapped filtering, dedicated roof UVs and soft world-triplanar facade blending.")
        quit(1)
        return
    if camera.far > 240.0:
        push_error("The real 3D skyline must remain inside the 240 m maximum visibility budget.")
        quit(1)
        return

    var hud := world.get_node_or_null("HUD")
    if hud == null:
        push_error("HUD was not created.")
        quit(1)
        return
    var copy_button := hud.find_child("CopyDiagnosticsLog", true, false) as Button
    var time_button := hud.find_child("AdvanceTime30Minutes", true, false) as Button
    var settings_button := hud.find_child("OpenCameraSettings", true, false) as Button
    var close_settings_button := hud.find_child("CloseCameraSettings", true, false) as Button
    var settings_overlay := hud.find_child("CameraSettingsOverlay", true, false) as Control
    var weather_selector := hud.find_child("WeatherModeSelector", true, false) as OptionButton
    var weather_controller := world.get_node_or_null("WorldWeatherController") as Node3D
    var sprint_button := hud.find_child("sprint", true, false) as Button
    var map_button := hud.find_child("OpenAreaMap", true, false) as Button
    if copy_button == null or time_button == null or settings_button == null or close_settings_button == null or settings_overlay == null or weather_selector == null or weather_controller == null or sprint_button == null or map_button == null:
        push_error("One or more new HUD controls are missing.")
        quit(1)
        return
    if settings_overlay.visible:
        push_error("Camera settings should be hidden until requested.")
        quit(1)
        return
    if weather_selector.item_count != 4 or weather_selector.selected != 0:
        push_error("Weather selector must expose four modes and default to clear weather.")
        quit(1)
        return

    var sprint_test_player := world.get_node("Player") as PlayerController
    var normal_run_speed := sprint_test_player.run_speed
    hud.call("_on_sprint_pressed")
    if absf(sprint_test_player.run_speed - normal_run_speed * 3.0) > 0.01 or not bool(sprint_test_player.actions.get("run", false)):
        push_error("Sprint must triple the normal run speed while held.")
        quit(1)
        return
    hud.call("_on_sprint_released")
    if absf(sprint_test_player.run_speed - normal_run_speed) > 0.01 or bool(sprint_test_player.actions.get("run", false)):
        push_error("Releasing sprint must restore speed and run state.")
        quit(1)
        return

    hud.call("_toggle_map_overlay")
    var map_overlay := hud.get("map_overlay") as Control
    if map_overlay == null or not map_overlay.visible or map_overlay.get("tracked_player") != sprint_test_player:
        push_error("Area map must open and track the current player.")
        quit(1)
        return
    var map_close_button := map_overlay.find_child("MapCloseButton", true, false) as Button
    if map_close_button == null:
        push_error("Area map close control is missing.")
        quit(1)
        return
    var map_close_touch := InputEventScreenTouch.new()
    map_close_touch.pressed = true
    map_close_touch.position = map_close_button.get_global_rect().get_center()
    hud.call("_input", map_close_touch)
    if hud.get("map_overlay") != null:
        push_error("An Android screen touch on the map close button must remove the overlay.")
        quit(1)
        return


    # Exercise the actual screen-touch route used by Android, not only the
    # world method behind the button.
    var old_world_time: float = float(world.get("world_time"))
    var time_touch := InputEventScreenTouch.new()
    time_touch.pressed = true
    time_touch.position = time_button.get_global_rect().get_center()
    hud.call("_input", time_touch)
    var expected_world_time := fposmod(old_world_time + 1800.0 / 3600.0, 24.0)
    if absf(float(world.get("world_time")) - expected_world_time) > 0.000001:
        push_error("The Android +30 minutes touch route does not advance the clock by exactly 30 in-game minutes.")
        quit(1)
        return
    if time_button.text != "ВРЕМЯ +30 МИН":
        push_error("The time-advance button label does not match its 30-minute action.")
        quit(1)
        return

    var settings_touch := InputEventScreenTouch.new()
    settings_touch.pressed = true
    settings_touch.position = settings_button.get_global_rect().get_center()
    hud.call("_input", settings_touch)
    if not settings_overlay.visible:
        push_error("The camera settings button did not open its modal window.")
        quit(1)
        return
    var weather_touch := InputEventScreenTouch.new()
    weather_touch.pressed = true
    weather_touch.position = weather_selector.get_global_rect().get_center()
    hud.call("_input", weather_touch)
    if weather_selector.selected != 1 or int(world.call("_get_weather_mode")) != 1:
        push_error("Android touch did not switch the weather selector to cloudy mode.")
        quit(1)
        return
    var close_touch := InputEventScreenTouch.new()
    close_touch.pressed = true
    close_touch.position = close_settings_button.get_global_rect().get_center()
    hud.call("_input", close_touch)
    if settings_overlay.visible:
        push_error("The camera settings close button did not close the modal window.")
        quit(1)
        return

    var road_weather_material := world.call("_surface_mat", Color("#807d73"), 0.88, "asphalt") as StandardMaterial3D
    if road_weather_material == null:
        push_error("The asphalt material required for rain wetness is missing.")
        quit(1)
        return
    var dry_road_roughness := road_weather_material.roughness
    hud.call("_on_weather_mode_selected", 2)
    var rain_start_snapshot: Dictionary = world.call("_get_weather_snapshot")
    if float(rain_start_snapshot.get("wetness", 1.0)) > 0.01:
        push_error("Puddles must begin dry and accumulate gradually after rain starts.")
        quit(1)
        return
    weather_controller.call("tick", 5.0)
    var partial_rain_snapshot: Dictionary = world.call("_get_weather_snapshot")
    if float(partial_rain_snapshot.get("wetness", 0.0)) <= 0.05 or float(partial_rain_snapshot.get("wetness", 1.0)) >= 0.50:
        push_error("Puddle coverage must increase progressively rather than appear immediately.")
        quit(1)
        return
    weather_controller.call("tick", 30.0)
    var rain_snapshot: Dictionary = world.call("_get_weather_snapshot")
    var rain_overlay := weather_controller.get_node_or_null("WeatherTintLayer/RainScreenOverlay") as Control
    if rain_overlay == null or not rain_overlay.visible or int(rain_overlay.get("streak_count")) < 150:
        push_error("Rain mode must render visible screen-space drops.")
        quit(1)
        return
    var rain_shader_material := rain_overlay.material as ShaderMaterial
    if rain_shader_material == null or rain_shader_material.shader == null:
        push_error("Rain overlay must use the layered screen-space rain shader.")
        quit(1)
        return
    var rain_shader_code := rain_shader_material.shader.code
    var rain_field_mesh := (weather_controller.get_node("RainStreaks") as MultiMeshInstance3D).multimesh.mesh as QuadMesh
    if rain_field_mesh == null or rain_field_mesh.size.x > 0.03 or not rain_shader_code.contains("fwidth"):
        push_error("Rain rendering must use thin 3D streaks and derivative-smoothed screen-space drops.")
        quit(1)
        return
    if not rain_shader_code.contains("far_rain") or not rain_shader_code.contains("mid_rain") or not rain_shader_code.contains("near_rain") or not rain_shader_code.contains("screen_texture"):
        push_error("Rain shader must combine depth layers and subtle screen refraction.")
        quit(1)
        return
    if not bool(rain_snapshot.get("rain_emitting", false)) or not bool(rain_snapshot.get("puddles_visible", false)) or int(rain_snapshot.get("puddle_count", 0)) < 50:
        push_error("Rain mode must emit rain streaks and display the generated puddle field.")
        quit(1)
        return
    var rain_field := weather_controller.get_node_or_null("RainStreaks") as MultiMeshInstance3D
    if rain_field == null or rain_field.multimesh == null or not rain_field.visible or rain_field.multimesh.visible_instance_count < 500:
        push_error("The Mobile rain field must render at least 500 visible animated streaks in rain mode.")
        quit(1)
        return
    # Pin one instance to a known in-field height so the movement assertion
    # cannot be affected by the seeded random starting height or an edge recycle.
    if rain_field.multimesh.transform_format != MultiMesh.TRANSFORM_3D:
        push_error("Rain MultiMesh must use 3D transforms.")
        quit(1)
        return
    var controller_rain_multimesh := weather_controller.get("rain_multimesh") as MultiMesh
    if controller_rain_multimesh == null:
        push_error("The weather controller lost its rain MultiMesh resource.")
        quit(1)
        return
    var same_rain_resource := controller_rain_multimesh == rain_field.multimesh
    var rain_mesh_valid := controller_rain_multimesh.mesh != null
    weather_controller.call("_set_rain_probe_position", 0, Vector3(0.0, 10.0, 0.0))
    var rain_first_position: Vector3 = weather_controller.call("_get_rain_probe_position", 0)
    var rain_first_y := rain_first_position.y
    weather_controller.call("_advance_rain_field", 0.016)
    var rain_second_position: Vector3 = weather_controller.call("_get_rain_probe_position", 0)
    var rain_second_y := rain_second_position.y
    print("RAIN_MOTION_PROBE same_resource=%s mesh_valid=%s first_y=%.4f second_y=%.4f format=%d instances=%d visible=%d" % [
        str(same_rain_resource), str(rain_mesh_valid), rain_first_y, rain_second_y,
        controller_rain_multimesh.transform_format, controller_rain_multimesh.instance_count,
        controller_rain_multimesh.visible_instance_count
    ])
    if not same_rain_resource or not rain_mesh_valid:
        push_error("Rain simulation is detached from its renderer mesh resource.")
        quit(1)
        return
    if not is_finite(rain_second_y) or rain_second_y >= rain_first_y - 0.20:
        push_error("Rain streak simulation is not advancing downward. first=%.4f simulated=%.4f" % [
            rain_first_y, rain_second_y
        ])
        quit(1)
        return
    var puddle_renderer := weather_controller.get_node_or_null("RainPuddles") as MultiMeshInstance3D
    if puddle_renderer == null or puddle_renderer.multimesh == null or not puddle_renderer.visible or puddle_renderer.multimesh.visible_instance_count != puddle_renderer.multimesh.instance_count:
        push_error("Rain mode must draw the full puddle MultiMesh instead of only toggling its state.")
        quit(1)
        return
    var first_puddle_threshold := float(weather_controller.call("get_puddle_reveal_threshold", 0))
    var second_puddle_threshold := float(weather_controller.call("get_puddle_reveal_threshold", 1))
    if is_equal_approx(first_puddle_threshold, second_puddle_threshold):
        push_error("Puddle reveal must be staggered per MultiMesh instance.")
        quit(1)
        return
    if road_weather_material.roughness >= dry_road_roughness - 0.10:
        push_error("Rain mode did not make asphalt visibly smoother/wetter.")
        quit(1)
        return
    var puddle_positions: Array = weather_controller.call("get_puddle_positions")
    if puddle_positions.is_empty():
        push_error("The rain puddle field has no interaction positions.")
        quit(1)
        return
    var weather_test_player := world.get_node("Player") as CharacterBody3D
    if weather_test_player == null:
        push_error("Player body is unavailable for the puddle interaction test.")
        quit(1)
        return
    var old_player_position: Vector3 = weather_test_player.global_position
    var nearest_puddle: Vector3 = puddle_positions[0]
    var nearest_puddle_distance := INF
    for puddle_candidate in puddle_positions:
        var candidate_position: Vector3 = puddle_candidate
        var candidate_distance := Vector2(
            old_player_position.x - candidate_position.x,
            old_player_position.z - candidate_position.z
        ).length()
        if candidate_distance < nearest_puddle_distance:
            nearest_puddle_distance = candidate_distance
            nearest_puddle = candidate_position
    if nearest_puddle_distance > 5.0:
        push_error("A visible puddle must be placed close to the initial player spawn.")
        quit(1)
        return
    weather_test_player.global_position = Vector3(nearest_puddle.x, old_player_position.y, nearest_puddle.z)
    weather_test_player.velocity = Vector3(1.0, 0.0, 0.0)
    weather_controller.call("tick", 0.016)
    if int(weather_controller.call("get_active_ripple_count")) <= 0:
        push_error("Walking through a puddle did not create a visible ripple response.")
        quit(1)
        return
    weather_test_player.global_position = old_player_position
    weather_test_player.velocity = Vector3.ZERO

    hud.call("_on_weather_mode_selected", 3)
    weather_controller.call("tick", 10.0)
    var storm_snapshot: Dictionary = world.call("_get_weather_snapshot")
    if not bool(storm_snapshot.get("rain_emitting", false)) or float(storm_snapshot.get("wetness", 0.0)) < 0.99 or int(storm_snapshot.get("rain_amount", 0)) < 200:
        push_error("Storm mode must use heavier rain and maximum surface wetness.")
        quit(1)
        return
    hud.call("_on_weather_mode_selected", 1)
    weather_controller.call("tick", 16.0)
    var cloudy_snapshot: Dictionary = world.call("_get_weather_snapshot")
    var dry_rain_overlay := weather_controller.get_node_or_null("WeatherTintLayer/RainScreenOverlay") as Control
    if bool(cloudy_snapshot.get("rain_emitting", true)) or bool(cloudy_snapshot.get("puddles_visible", true)) or float(cloudy_snapshot.get("wetness", 1.0)) > 0.01 or (dry_rain_overlay != null and dry_rain_overlay.visible):
        push_error("Cloudy mode must stop rain and restore dry surface material values.")
        quit(1)
        return
    hud.call("_on_weather_mode_selected", 0)
    if absf(road_weather_material.roughness - dry_road_roughness) > 0.001:
        push_error("Returning to clear weather did not restore the original asphalt roughness.")
        quit(1)
        return

    var streamed_weather_probe_root: Node3D
    var streamed_weather_probe_material: StandardMaterial3D
    var streamed_chunk_records: Dictionary = streamer.get("_chunks")
    for streamed_record_value in streamed_chunk_records.values():
        var streamed_record: Dictionary = streamed_record_value
        var streamed_root := streamed_record.get("loaded_root") as Node3D
        if not is_instance_valid(streamed_root):
            continue
        for streamed_mesh_value in streamed_root.find_children("*", "MeshInstance3D", true, false):
            var streamed_mesh := streamed_mesh_value as MeshInstance3D
            var streamed_material := streamed_mesh.material_override as StandardMaterial3D
            if streamed_material != null and String(streamed_material.get_meta("light_receiver_texture", "")) in ["asphalt", "paving"]:
                streamed_weather_probe_root = streamed_root
                streamed_weather_probe_material = streamed_material
                break
        if is_instance_valid(streamed_weather_probe_material):
            break
    if not is_instance_valid(streamed_weather_probe_root) or not is_instance_valid(streamed_weather_probe_material):
        push_error("A streamed asphalt/paving material was not available for the dry-weather restoration probe.")
        quit(1)
        return
    var streamed_dry_roughness := streamed_weather_probe_material.roughness
    var streamed_dry_specular := streamed_weather_probe_material.metallic_specular
    streamer.call("_set_streamed_surface_wetness", streamed_weather_probe_material, 0.8)
    if streamed_weather_probe_material.roughness >= streamed_dry_roughness - 0.05:
        push_error("The streamed weather probe did not apply wet roughness.")
        quit(1)
        return
    streamer.call("_apply_weather_to_root", streamed_weather_probe_root)
    if absf(streamed_weather_probe_material.roughness - streamed_dry_roughness) > 0.001 or absf(streamed_weather_probe_material.metallic_specular - streamed_dry_specular) > 0.001:
        push_error("Streamed chunk materials did not restore base roughness/specular values when wetness reached zero.")
        quit(1)
        return

    var logger := world.get_node_or_null("DiagnosticsLogger")
    if logger == null or String(logger.call("get_log_path")).is_empty():
        push_error("Runtime diagnostics log was not created.")
        quit(1)
        return
    var initial_log: String = String(logger.call("get_log_text"))
    if not initial_log.contains("SESSION_START") or not initial_log.contains("WORLD_READY"):
        push_error("Runtime diagnostics log is missing session or startup markers.")
        quit(1)
        return
    logger.call("_process", 1.0)
    var sampled_log: String = String(logger.call("get_log_text"))
    for memory_key in ["resident_chunks", "resident_chunk_limit", "resident_reserved_chunks", "pending_unload_chunks", "peak_resident_reserved_chunks", "uncached_resident_chunks"]:
        if not sampled_log.contains("\"" + memory_key + "\""):
            push_error("Runtime diagnostics are missing streaming-memory metric: " + memory_key)
            quit(1)
            return
    var diagnostics_snapshot: Dictionary = world.call("get_diagnostics_snapshot")
    for required_key in [
        "fps", "frame_process_ms", "draw_calls", "render_objects",
        "render_primitives", "loaded_chunks", "generation_queue",
        "generation_queue_high_water",
        "last_chunk_generation_ms", "last_chunk_cache_save_ms",
        "last_chunk_cache_load_ms", "nearest_street_lamp_distance",
        "active_street_lamps", "active_lamp_bulb_glows", "character_fill",
        "player_sprite", "sun_shadow_enabled", "sun_shadow_mode",
        "sun_shadow_fade_start", "sun_shadow_split_1", "sun_shadow_caster_mask",
        "sun_light_cull_mask", "local_shadowed_lights"
    ]:
        if not diagnostics_snapshot.has(required_key):
            push_error("Runtime diagnostics are missing performance/light metric: " + required_key)
            quit(1)
            return
    if int(diagnostics_snapshot["local_shadowed_lights"]) != 0 or bool(diagnostics_snapshot["flashlight_shadow_enabled"]):
        push_error("Runtime diagnostics report a local shadow map still enabled.")
        quit(1)
        return
    var queue_streamer := world.get("world_chunk_streamer") as WorldChunkStreamer
    if queue_streamer != null:
        var stream_metrics: Dictionary = queue_streamer.get_streaming_metrics()
        for required_metric in ["pending_cache_loads", "last_chunk_cache_instantiate_ms"]:
            if not stream_metrics.has(required_metric):
                push_error("Streaming metrics are missing cache pipeline measurement: " + required_metric)
                quit(1)
                return
    var headless_full_load_override := (
        queue_streamer != null and bool(queue_streamer.get("_force_full_load"))
    )
    # Headless smoke tests intentionally load all 36 cells at once. Their
    # queue high-water mark is not a production budget measurement; the
    # radius probe below separately verifies the one-cell mobile scheduler.
    if (
        not headless_full_load_override
        and int(diagnostics_snapshot["generation_queue_high_water"]) > WorldChunkStreamer.MAX_PENDING_GENERATION_CELLS
    ):
        push_error("The background generation queue exceeded its hard three-cell budget.")
        quit(1)
        return
    var recorded_player_sprite: Dictionary = diagnostics_snapshot["player_sprite"]
    if not bool(recorded_player_sprite.get("shaded", false)) or not bool(recorded_player_sprite.get("cast_shadow", false)):
        push_error("Runtime diagnostics show that the character sprite is not receiving light or does not cast its real daylight silhouette.")
        quit(1)
        return

    world.call("set_glasses_enabled", false)
    for i in range(8):
        world.call("_update_post_process_parameters", 0.1)
    var blur_off: float = float(post_material.get_shader_parameter("glasses_blur"))
    if blur_off < 0.95:
        push_error("Glasses OFF did not activate strong environmental blur. amount=%.3f" % blur_off)
        quit(1)
        return
    if absf(float(post_material.get_shader_parameter("glasses_blur_scale")) - 1.0) > 0.01:
        push_error("Glasses OFF did not apply the full optical blur scale.")
        quit(1)
        return

    world.call("set_glasses_enabled", true)
    for i in range(60):
        await process_frame
    var blur_on: float = float(post_material.get_shader_parameter("glasses_blur"))
    if blur_on > 0.08:
        push_error("Glasses ON did not restore the normal view. amount=%.3f" % blur_on)
        quit(1)
        return

    var player_controller := world.get_node("Player") as CharacterBody3D
    if player_controller == null or float(player_controller.get("idle_sway_phase")) <= 0.0 or float(player_controller.get("idle_sway_strength")) < 0.50:
        push_error("The stationary player sprite is missing its subtle idle sway.")
        quit(1)
        return
    player_controller.call("_update_sprite", false)
    player_controller.call("_update_idle_sway", 0.016)
    player_controller.call("_update_flashlight_aim", 0.016, false)
    var flashlight_before_adjustment := -flashlight.global_transform.basis.z.normalized()
    world.call("_apply_flashlight_pitch_adjustment")
    var flashlight_after_adjustment := -flashlight.global_transform.basis.z.normalized()
    if flashlight_after_adjustment.y <= flashlight_before_adjustment.y + 0.05 or flashlight_after_adjustment.y >= -0.10:
        push_error("The world flashlight adapter must raise the beam slightly while keeping it aimed at the ground.")
        quit(1)
        return
    var hand_side: float = -1.0 if player_sprite.flip_h else 1.0
    var sway_phase: float = float(player_controller.get("flashlight_sway_phase"))
    var sway_strength: float = float(player_controller.get("flashlight_sway_strength"))
    var view_camera := world.get("camera") as Camera3D
    var view_basis: Basis = view_camera.global_transform.basis.orthonormalized()
    var expected_hand_position: Vector3 = (
        player_sprite.global_position
        + view_basis.x.normalized() * (hand_side * 0.21 + sin(sway_phase) * sway_strength * 0.20)
        + view_basis.y.normalized() * 0.30
        + view_basis.z.normalized() * 0.055
    )
    if flashlight.global_position.distance_to(expected_hand_position) > 0.035:
        push_error("The player flashlight source is not anchored to the visible hand.")
        quit(1)
        return
    var flashlight_height: float = flashlight.global_position.y - player_controller.global_position.y
    if flashlight_height < 0.95 or flashlight_height > 1.45:
        push_error("The player flashlight is too low or detached from the hand. height=%.3f" % flashlight_height)
        quit(1)
        return
    if flashlight_fill.global_position.distance_to(flashlight.global_position) > 0.01:
        push_error("The flashlight soft-fill source is detached from the hand-mounted core beam.")
        quit(1)
        return

    var merge_waited := 0
    while not bool(world.get("_static_merge_complete")) and merge_waited < MAX_MERGE_WAIT_FRAMES:
        await process_frame
        merge_waited += 1
    if not bool(world.get("_static_merge_complete")):
        push_error("Background geometry streaming did not complete.")
        quit(1)
        return
    var final_batch_count: int = int(world.get("_static_batch_count"))
    var shadow_batch_count: int = int(world.get("_static_shadow_batch_count"))
    var actual_shadow_batch_count := 0
    var non_shadow_overlay_batch_count := 0
    for batch_value in world.get_tree().get_nodes_in_group("static_merged_batch"):
        var detail_batch := batch_value as MeshInstance3D
        if detail_batch == null or detail_batch.lod_bias < 1.20:
            push_error("A merged level batch still drops architectural detail too early.")
            quit(1)
            return
        if detail_batch.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
            actual_shadow_batch_count += 1
        elif detail_batch.is_in_group("surface_road_marking") or detail_batch.is_in_group("surface_crosswalk"):
            non_shadow_overlay_batch_count += 1
    var final_lod_meshes: int = int(world.get("_lod_generated_meshes"))
    var final_lod_levels: int = int(world.get("_lod_generated_levels"))
    if (
        final_batch_count <= 0
        or final_batch_count > 2000
        or shadow_batch_count != actual_shadow_batch_count
        or non_shadow_overlay_batch_count <= 0
    ):
        push_error("Final static batches, actual shadow casters or flat-overlay shadow exclusions are invalid. batches=%d shadows=%d actual_shadow_casters=%d overlays=%d" % [
            final_batch_count, shadow_batch_count, actual_shadow_batch_count, non_shadow_overlay_batch_count
        ])
        quit(1)
        return

    # Verify that the residential material/UV payload survives the final merge.
    var house_geometry_batches := 0
    var house_wall_shell_batches := 0
    var house_roof_detail_batches := 0
    var house_lod_batches := 0
    var house_lod_candidate_batches := 0
    var merged_roof_triangles := 0
    var house_texture_families := {"plaster": 0, "brick": 0, "terracotta": 0}
    for batch_value in world.get_tree().get_nodes_in_group("static_merged_batch"):
        var batch_mesh := batch_value as MeshInstance3D
        if batch_mesh == null or not batch_mesh.is_in_group("house_geometry"):
            continue
        house_geometry_batches += 1
        if batch_mesh.is_in_group("house_lod_safe"):
            house_lod_candidate_batches += 1
        if batch_mesh.is_in_group("house_roof_detail"):
            house_roof_detail_batches += 1
            if batch_mesh.mesh == null or batch_mesh.mesh.get_surface_count() <= 0:
                push_error("A merged residential roof batch has no renderable mesh surface.")
                quit(1)
                return
            merged_roof_triangles += int(batch_mesh.mesh.get_faces().size() / 3)
        if bool(batch_mesh.get_meta("lod_generated", true)):
            if (
                not batch_mesh.is_in_group("house_lod_safe")
                or not bool(batch_mesh.get_meta("house_lod_safe", false))
            ):
                push_error("Residential LOD was generated for small facade details instead of tagged coarse architectural geometry.")
                quit(1)
                return
            house_lod_batches += 1
        var house_material := batch_mesh.material_override as StandardMaterial3D
        if house_material == null or house_material.albedo_texture == null:
            push_error("A merged residential batch lost its albedo texture resource.")
            quit(1)
            return
        if batch_mesh.is_in_group("house_wall_shell"):
            house_wall_shell_batches += 1
            if house_material.cull_mode != BaseMaterial3D.CULL_DISABLED:
                push_error("A merged residential wall-shell batch lost its two-sided opaque render policy.")
                quit(1)
                return
        var texture_family := String(house_material.get_meta("light_receiver_texture", ""))
        if house_texture_families.has(texture_family):
            house_texture_families[texture_family] = int(house_texture_families[texture_family]) + 1
            if texture_family == "terracotta" and not house_material.uv1_triplanar:
                var roof_arrays: Array = batch_mesh.mesh.surface_get_arrays(0)
                if roof_arrays.size() <= Mesh.ARRAY_TEX_UV or roof_arrays[Mesh.ARRAY_TEX_UV] == null:
                    push_error("A merged terracotta roof lost its authored UV coordinates.")
                    quit(1)
                    return
                var roof_uvs: PackedVector2Array = roof_arrays[Mesh.ARRAY_TEX_UV]
                if roof_uvs.is_empty():
                    push_error("A merged terracotta roof has an empty UV channel.")
                    quit(1)
                    return
    if house_geometry_batches <= 0 or house_wall_shell_batches <= 0 or house_roof_detail_batches <= 0 or merged_roof_triangles <= 0 or int(house_texture_families["plaster"]) <= 0 or int(house_texture_families["brick"]) <= 0 or int(house_texture_families["terracotta"]) <= 0:
        push_error("Merged residential geometry is missing actual roof meshes, wall-shell batches or one or more textured facade/roof families.")
        quit(1)
        return
    # Per-chunk, per-material house batches can remain below the 512-triangle
    # minimum for useful simplification. In that case full detail is retained.
    # Any LOD that is generated must already have passed the safe-group check.
    print("HOUSE_SAFE_LOD_REPORT candidate_batches=%d generated_batches=%d policy_min_triangles=512" % [
        house_lod_candidate_batches, house_lod_batches
    ])

    # Confirm that actual lights reach rendered floor receivers after batching.
    # The normal spawn is intentionally in the middle of an intersection and
    # can be farther than the 10 m activation radius from every fixture. Move
    # the player to a real lamp for this isolated illumination-coverage probe.
    var floor_probe_player := world.get_node("Player") as PlayerController
    if floor_probe_player == null or world.get("lamps").is_empty():
        push_error("Streetlamp floor-coverage probe has no player or generated fixtures.")
        quit(1)
        return
    var floor_probe_saved_position: Vector3 = floor_probe_player.global_position
    var floor_probe_lamp := world.get("lamps")[0] as OmniLight3D
    if floor_probe_lamp == null:
        push_error("Streetlamp floor-coverage probe could not select a fixture.")
        quit(1)
        return
    var night_restore_time := float(world.get("world_time"))
    floor_probe_player.global_position = Vector3(
        floor_probe_lamp.global_position.x,
        floor_probe_saved_position.y,
        floor_probe_lamp.global_position.z
    )
    world.set("world_time", 0.0)
    world.call("_update_sun", 1.0)
    var floor_texture_families := ["grass", "asphalt", "paving", "road_marking", "crosswalk"]
    var active_lamp_floor_coverage := 0
    for lamp_value in world.get("lamps"):
        var lamp := lamp_value as OmniLight3D
        if lamp == null or lamp.light_energy <= 0.01:
            continue
        var lamp_covers_floor := false
        for receiver_value in world.get_tree().get_nodes_in_group("light_receiver_surface"):
            var receiver := receiver_value as MeshInstance3D
            if receiver == null or receiver.is_queued_for_deletion() or (receiver.layers & lamp.light_cull_mask) == 0:
                continue
            var receiver_material := receiver.material_override as StandardMaterial3D
            if receiver_material == null or not floor_texture_families.has(String(receiver_material.get_meta("light_receiver_texture", ""))):
                continue
            var receiver_aabb: AABB = _world_aabb(receiver)
            if _distance_to_aabb(lamp.global_position, receiver_aabb) <= lamp.omni_range:
                lamp_covers_floor = true
                break
        if lamp_covers_floor:
            active_lamp_floor_coverage += 1
    floor_probe_player.global_position = floor_probe_saved_position
    world.call("_update_sun", 1.0)
    if active_lamp_floor_coverage <= 0:
        push_error("No active streetlamp influence volume intersects a rendered floor receiver when the player is next to a fixture.")
        quit(1)
        return

    var player_controller_for_light := world.get_node("Player") as PlayerController
    if player_controller_for_light == null:
        push_error("Player controller is missing while validating the flashlight.")
        quit(1)
        return
    player_controller_for_light.set_flashlight(true)
    player_controller_for_light.call("_update_flashlight_aim", 0.016, false)
    world.call("_apply_flashlight_pitch_adjustment")
    if not flashlight.visible or not flashlight_fill.visible:
        push_error("Enabling the flashlight does not activate both the core beam and soft fill.")
        quit(1)
        return
    var flashlight_direction := -flashlight.global_transform.basis.z.normalized()
    var ground_aabb: AABB = _world_aabb(ground)
    var ground_top := ground_aabb.position.y + ground_aabb.size.y
    if flashlight_direction.y >= -0.05:
        push_error("The player flashlight points too close to horizontal to reach the ground.")
        quit(1)
        return
    var flashlight_ground_distance := (ground_top - flashlight.global_position.y) / flashlight_direction.y
    if flashlight_ground_distance <= 0.0 or flashlight_ground_distance > flashlight.spot_range:
        push_error("The player flashlight beam does not reach the ground within its configured range.")
        quit(1)
        return
    var flashlight_ground_point := flashlight.global_position + flashlight_direction * flashlight_ground_distance
    flashlight_ground_point.y = ground_top - 0.01
    if not ground_aabb.has_point(flashlight_ground_point):
        push_error("The player's flashlight centre beam misses the playable ground tile.")
        quit(1)
        return
    world.set("world_time", night_restore_time)
    world.call("_update_sun", 1.0)
    print("LIGHT_RECEIVER_COVERAGE_OK active_lamp_floor=%d flashlight_ground=%s house_batches=%d" % [active_lamp_floor_coverage, true, house_geometry_batches])

    var source_meshes := world.get_tree().get_nodes_in_group("world_source_geometry")
    for source_value in source_meshes:
        var source_mesh := source_value as MeshInstance3D
        if source_mesh != null and is_instance_valid(source_mesh)                 and not source_mesh.is_queued_for_deletion()                 and not bool(source_mesh.get_meta("preserve_runtime", false)):
            push_error("A mergeable source mesh remains in the live scene after static batching: " + source_mesh.name)
            quit(1)
            return
    var streaming_report: Dictionary = await streamer.debug_streaming_probe()
    if int(streaming_report.get("save_failures", 1)) != 0:
        push_error("Streaming probe found a chunk serialization/load error.")
        quit(1)
        return
    if int(streaming_report.get("unloaded_outside_camera", 0)) <= 0 or int(streaming_report.get("loaded_in_camera", 0)) >= int(streaming_report.get("total_chunks", 0)):
        push_error("Camera-based chunk culling did not unload content outside the view.")
        quit(1)
        return
    if int(streaming_report.get("released_root_count", 0)) <= 0:
        push_error("Off-screen chunk roots were detached but not actually freed from memory.")
        quit(1)
        return
    if int(streaming_report.get("restored_loaded", -1)) != int(streaming_report.get("total_chunks", 0)):
        push_error("World chunks were not restored after returning the camera over the whole city.")
        quit(1)
        return

    var resident_probe: Dictionary = await streamer.debug_resident_budget_probe()
    if not bool(resident_probe.get("valid", false)) \
            or not bool(resident_probe.get("all_chunks_were_eligible", false)) \
            or int(resident_probe.get("limited_loaded_chunks", 0)) > int(resident_probe.get("resident_limit", 0)) \
            or int(resident_probe.get("limited_reserved_chunks", 0)) > int(resident_probe.get("resident_limit", 0)) \
            or int(resident_probe.get("restored_loaded_chunks", 0)) != int(resident_probe.get("total_chunks", 0)):
        push_error("The runtime resident budget did not cap all eligible cells or restore the headless full-world test: " + str(resident_probe))
        quit(1)
        return

    # A cache-write failure must never pin its chunk in RAM permanently.
    var fallback_probe_key := "__failed_cache_eviction_probe__"
    var fallback_probe_root := Node3D.new()
    fallback_probe_root.name = "FailedCacheEvictionProbe"
    streamer.add_child(fallback_probe_root)
    var fallback_probe_record := {
        "path": "",
        "loaded_root": fallback_probe_root,
        "fallback": true
    }
    streamed_chunk_records[fallback_probe_key] = fallback_probe_record
    streamer.call("_unload_chunk", fallback_probe_key, fallback_probe_record)
    await process_frame
    var fallback_probe_released := not is_instance_valid(fallback_probe_root)
    streamed_chunk_records.erase(fallback_probe_key)
    if not fallback_probe_released:
        push_error("A chunk with a failed cache write was kept resident instead of being regenerated on demand.")
        quit(1)
        return

    # Verify that cache reads yield across frames and the streamer uses the
    # asynchronous load path when restoring a cached spatial cell.
    var threaded_cache_path := WorldChunkBuilder.CACHE_DIRECTORY + "/threaded_load_probe.scn"
    var threaded_cache_root := Node3D.new()
    threaded_cache_root.name = "ThreadedLoadProbeRoot"
    var threaded_cache_child := Node3D.new()
    threaded_cache_child.name = "ThreadedLoadProbeChild"
    threaded_cache_root.add_child(threaded_cache_child)
    var threaded_cache_save_error: Error = WorldChunkBuilder.save_chunk(
        threaded_cache_root, threaded_cache_path
    )
    threaded_cache_root.free()
    if threaded_cache_save_error != OK:
        push_error("Could not create the threaded chunk-cache regression probe.")
        quit(1)
        return

    var threaded_load_start_frame := Engine.get_process_frames()
    var threaded_packed: PackedScene = await WorldChunkBuilder._load_chunk_scene_async(
        threaded_cache_path
    )
    var threaded_load_frames := Engine.get_process_frames() - threaded_load_start_frame
    var threaded_instance: Node3D
    if threaded_packed != null:
        threaded_instance = threaded_packed.instantiate() as Node3D
    var threaded_scene_valid := (
        threaded_load_frames >= 1
        and is_instance_valid(threaded_instance)
        and threaded_instance.get_node_or_null("ThreadedLoadProbeChild") != null
    )
    if is_instance_valid(threaded_instance):
        threaded_instance.free()
    if not threaded_scene_valid:
        WorldChunkBuilder.discard_chunk_cache(threaded_cache_path)
        push_error("Threaded PackedScene cache loading did not yield and return a valid scene.")
        quit(1)
        return

    var cache_probe_key := ""
    var cache_probe_record: Dictionary = {}
    for key_value in streamed_chunk_records.keys():
        var candidate_key := String(key_value)
        var candidate_record: Dictionary = streamed_chunk_records[candidate_key]
        var candidate_root := candidate_record.get("loaded_root") as Node3D
        var candidate_path := String(candidate_record.get("path", ""))
        if is_instance_valid(candidate_root) and not candidate_path.is_empty() and FileAccess.file_exists(candidate_path):
            cache_probe_key = candidate_key
            cache_probe_record = candidate_record
            break
    if cache_probe_key.is_empty():
        WorldChunkBuilder.discard_chunk_cache(threaded_cache_path)
        push_error("No resident cached city cell was available for the asynchronous restore probe.")
        quit(1)
        return

    # Temporarily suppress the deferred post-unload refresh so this test can
    # explicitly exercise the cache scheduler on the same resident slot.
    var saved_build_complete := bool(streamer.get("build_complete"))
    streamer.set("build_complete", false)
    streamer.call("_unload_chunk", cache_probe_key, cache_probe_record)
    await process_frame
    var unloaded_probe_record: Dictionary = streamed_chunk_records.get(cache_probe_key, {})
    var old_root_released := not is_instance_valid(cache_probe_record.get("loaded_root") as Node3D)
    var cache_load_queued := false
    var pending_cache_loads_after_queue := 0
    if old_root_released:
        cache_load_queued = streamer.call(
            "_queue_cached_chunk_load",
            cache_probe_key,
            unloaded_probe_record
        )
        pending_cache_loads_after_queue = int(streamer.call("_get_pending_cache_load_count"))
    if cache_load_queued and pending_cache_loads_after_queue > 0:
        await streamer.call("_wait_for_pending_chunk_transitions")
    var restored_probe_record: Dictionary = streamed_chunk_records.get(cache_probe_key, {})
    var restored_probe_root := restored_probe_record.get("loaded_root") as Node3D
    var scheduled_cache_valid := (
        old_root_released
        and cache_load_queued
        and is_instance_valid(restored_probe_root)
        and not bool(restored_probe_record.get("cache_loading", true))
        and int(streamer.call("_get_pending_cache_load_count")) == 0
    )
    streamer.set("build_complete", saved_build_complete)
    WorldChunkBuilder.discard_chunk_cache(threaded_cache_path)
    if not scheduled_cache_valid:
        push_error("The streamer did not asynchronously restore a resident cached city cell.")
        quit(1)
        return
    print("WORLD_CHUNK_THREADED_CACHE_LOAD_OK frames=%d pending_after_queue=%d restored=%s" % [
        threaded_load_frames, pending_cache_loads_after_queue, cache_probe_key
    ])

    # An unreadable PackedScene cache must be invalidated for deterministic regeneration.
    var invalid_cache_path := WorldChunkBuilder.CACHE_DIRECTORY + "/streaming_cache_probe.scn"
    var cache_directory_error := DirAccess.make_dir_recursive_absolute(
        ProjectSettings.globalize_path(WorldChunkBuilder.CACHE_DIRECTORY)
    )
    var invalid_cache_file := FileAccess.open(invalid_cache_path, FileAccess.WRITE)
    if cache_directory_error != OK and cache_directory_error != ERR_ALREADY_EXISTS:
        push_error("Could not prepare the invalid-cache regression probe.")
        quit(1)
        return
    if invalid_cache_file == null:
        push_error("Could not create the invalid-cache regression probe.")
        quit(1)
        return
    invalid_cache_file.store_string("not-a-packed-scene")
    invalid_cache_file.close()
    var invalid_cache_record := {
        "path": invalid_cache_path,
        "loaded_root": null,
        "fallback": false,
        "coordinates": Vector2i.ZERO,
        "cache_loading": true
    }
    var invalid_cache_key := "__invalid_cache_regeneration_probe__"
    streamed_chunk_records[invalid_cache_key] = invalid_cache_record
    var invalid_cache_loaded: bool = await streamer.call(
        "_load_cached_chunk", invalid_cache_key, invalid_cache_path, false
    )
    var invalid_cache_rebuilt: Dictionary = streamed_chunk_records[invalid_cache_key]
    var invalid_cache_discarded := (
        not invalid_cache_loaded
        and String(invalid_cache_rebuilt.get("path", "")).is_empty()
        and not FileAccess.file_exists(invalid_cache_path)
    )
    streamed_chunk_records.erase(invalid_cache_key)
    if not invalid_cache_discarded:
        push_error("An unreadable chunk cache was not invalidated for deterministic regeneration.")
        quit(1)
        return

    var radius_probe: Dictionary = streamer.debug_visibility_radius_probe()
    if not bool(radius_probe.get("valid", false)) \
            or not bool(radius_probe.get("exactly_at_limit", false)) \
            or bool(radius_probe.get("new_chunk_outside_limit", true)) \
            or not bool(radius_probe.get("loaded_chunk_inside_hysteresis", false)) \
            or bool(radius_probe.get("loaded_chunk_outside_hysteresis", true)):
        push_error("Chunk loading did not respect the player visibility radius and unload hysteresis: " + str(radius_probe))
        quit(1)
        return
    if int(radius_probe.get("startup_budget", 0)) != 1 or int(radius_probe.get("tick_budget", 0)) != 2:
        push_error("Initial loading must stay conservative while incremental scheduling may request two cells per update.")
        quit(1)
        return
    if int(resident_probe.get("resident_limit", 0)) >= int(resident_probe.get("total_chunks", 0)):
        push_error("The production resident limit must stay strictly below the complete city size.")
        quit(1)
        return

    print("WORLD_CHUNK_STREAMING_OK total=%d loaded_visible=%d unloaded_offscreen=%d released_roots=%d restored=%d radius_budget=%d/%d" % [
        streaming_report.get("total_chunks", 0), streaming_report.get("loaded_in_camera", 0),
        streaming_report.get("unloaded_outside_camera", 0), streaming_report.get("released_root_count", 0),
        streaming_report.get("restored_loaded", 0), radius_probe.get("startup_budget", 0),
        radius_probe.get("tick_budget", 0)
    ])

    var restored_interactables := world.get_tree().get_nodes_in_group("world_interactable")
    if restored_interactables.size() != interactables:
        push_error("Interactable markers were not all restored after the chunk reload probe.")
        quit(1)
        return
    for restored_marker_value in restored_interactables:
        var restored_marker := restored_marker_value as Node3D
        var restored_indicator := restored_marker.get_meta("indicator", null) as MeshInstance3D
        if not is_instance_valid(restored_indicator) or restored_indicator.get_parent() != restored_marker.get_parent():
            push_error("An interactable marker lost its sibling highlight indicator after chunk reload.")
            quit(1)
            return

    var signal_cycle_for_streaming := world.get("day_night_cycle") as WorldDayNightCycle
    var registered_signal_groups_for_probe: Array = signal_cycle_for_streaming.get("_traffic_signal_groups")
    var saved_signal_groups_for_probe: Array = registered_signal_groups_for_probe.duplicate()
    registered_signal_groups_for_probe.clear()
    var signal_clock_before_unloaded_probe := float(signal_cycle_for_streaming.get("_traffic_signal_clock"))
    signal_cycle_for_streaming.call("_update_traffic_signals", 2.0, 1.0)
    var signal_clock_after_unloaded_probe := float(signal_cycle_for_streaming.get("_traffic_signal_clock"))
    registered_signal_groups_for_probe.append_array(saved_signal_groups_for_probe)
    if absf(fposmod(signal_clock_after_unloaded_probe - signal_clock_before_unloaded_probe, 18.0) - 2.0) > 0.001:
        push_error("Traffic signal phases must continue advancing while all signal chunks are unloaded.")
        quit(1)
        return

    print(
        "WORLD_LOD_GLASSES_RUNTIME_OK frames=%d merge_frames=%d lod_meshes=%d lod_levels=%d merged_batches=%d shadow_batches=%d initial_batches=%d interactables=%d park_benches=%d street_benches=%d bins=%d mailboxes=%d hydrants=%d newspapers=%d bike_racks=%d lamp_supports=%d signal_supports=%d blur_off=%.2f blur_on=%.2f"
        % [waited_frames, merge_waited, final_lod_meshes, final_lod_levels, final_batch_count, shadow_batch_count, int(world.get("_static_initial_batch_count")), interactables, park_benches, street_benches, bins, mailboxes, hydrants, newspapers, bike_racks, light_supports, signal_supports, blur_off, blur_on]
    )
    quit(0)



func _validate_house_roof_geometry(house: Node3D) -> bool:
    var width := float(house.get_meta("house_width", 0.0))
    var height := float(house.get_meta("house_height", 0.0))
    var slope := float(house.get_meta("house_roof_slope", 0.0))
    var roof_style := int(house.get_meta("house_roof_style", -1))
    if width <= 0.0 or height <= 0.0 or not bool(house.get_meta("house_roof_audit_captured", false)):
        return false
    if not house.has_meta("house_shell_max_y"):
        return false

    # StaticGeometryBatcher intentionally removes source MeshInstance3D nodes
    # after merging them. Validate the exact captured source transforms rather
    # than looking up temporary child nodes that no longer exist.
    if roof_style == 1:
        if not bool(house.get_meta("house_roof_flat_box_mesh", false)):
            return false
        var flat_position: Vector3 = house.get_meta("house_roof_flat_position", Vector3.ZERO)
        var flat_scale: Vector3 = house.get_meta("house_roof_flat_scale", Vector3.ZERO)
        var bottom_y := flat_position.y - flat_scale.y * 0.5
        return flat_scale.x >= width and bottom_y < height - 0.05

    var shell_max_y := float(house.get_meta("house_shell_max_y", -100000.0))
    if roof_style == 3:
        if not bool(house.get_meta("house_roof_shed_box_mesh", false)):
            return false
        var roof_position: Vector3 = house.get_meta("house_roof_shed_position", Vector3.ZERO)
        var roof_scale: Vector3 = house.get_meta("house_roof_shed_scale", Vector3.ZERO)
        var roof_rotation := float(house.get_meta("house_roof_shed_rotation", 999.0))
        if absf(roof_rotation + slope) > 0.001:
            return false
        var lower_eave_y := roof_position.y - tan(slope) * width * 0.5 - roof_scale.y * 0.5 / cos(slope)
        var upper_eave_y := roof_position.y + tan(slope) * width * 0.5 - roof_scale.y * 0.5 / cos(slope)
        return (
            absf(lower_eave_y - (height - 0.04)) < 0.01
            and absf(shell_max_y - upper_eave_y) < 0.01
        )

    if roof_style < 0 or roof_style >= 5:
        return false
    if not bool(house.get_meta("house_roof_left_box_mesh", false)) or not bool(house.get_meta("house_roof_right_box_mesh", false)):
        return false
    var left_position: Vector3 = house.get_meta("house_roof_left_position", Vector3.ZERO)
    var left_scale: Vector3 = house.get_meta("house_roof_left_scale", Vector3.ZERO)
    var left_rotation := float(house.get_meta("house_roof_left_rotation", 999.0))
    var right_position: Vector3 = house.get_meta("house_roof_right_position", Vector3.ZERO)
    var right_scale: Vector3 = house.get_meta("house_roof_right_scale", Vector3.ZERO)
    var right_rotation := float(house.get_meta("house_roof_right_rotation", 999.0))
    if absf(left_rotation - slope) > 0.001 or absf(right_rotation + slope) > 0.001:
        return false

    var left_half_panel := left_scale.x * 0.5
    var right_half_panel := right_scale.x * 0.5
    var left_outer_x := left_position.x - cos(slope) * left_half_panel
    var right_outer_x := right_position.x + cos(slope) * right_half_panel
    var left_eave_bottom := left_position.y - sin(slope) * left_half_panel - cos(slope) * left_scale.y * 0.5
    var right_eave_bottom := right_position.y - sin(slope) * right_half_panel - cos(slope) * right_scale.y * 0.5
    var left_ridge_top := left_position.y + sin(slope) * left_half_panel + cos(slope) * left_scale.y * 0.5
    var right_ridge_top := right_position.y + sin(slope) * right_half_panel + cos(slope) * right_scale.y * 0.5
    var roof_valid := (
        left_outer_x <= -width * 0.5 + 0.001
        and right_outer_x >= width * 0.5 - 0.001
        and absf(left_eave_bottom - (height - 0.04)) < 0.01
        and absf(right_eave_bottom - (height - 0.04)) < 0.01
        and absf(left_ridge_top - right_ridge_top) < 0.01
    )
    if not roof_valid:
        print("HOUSE_ROOF_DEBUG name=%s style=%d width=%.4f height=%.4f slope=%.4f left_pos=%s left_scale=%s left_rotation=%.4f right_pos=%s right_scale=%s right_rotation=%.4f outer_x=[%.4f,%.4f] eave_y=[%.4f,%.4f] ridge_y=[%.4f,%.4f] shell_max_y=%.4f" % [
            house.name, roof_style, width, height, slope,
            str(left_position), str(left_scale), left_rotation,
            str(right_position), str(right_scale), right_rotation,
            left_outer_x, right_outer_x, left_eave_bottom, right_eave_bottom,
            left_ridge_top, right_ridge_top, shell_max_y
        ])
    return roof_valid


func _world_aabb(instance: VisualInstance3D) -> AABB:
    var local_aabb: AABB = instance.get_aabb()
    var transform: Transform3D = instance.global_transform
    var min_corner: Vector3 = local_aabb.position
    var max_corner: Vector3 = local_aabb.position + local_aabb.size
    var corners: Array[Vector3] = [
        transform * Vector3(min_corner.x, min_corner.y, min_corner.z),
        transform * Vector3(max_corner.x, min_corner.y, min_corner.z),
        transform * Vector3(min_corner.x, max_corner.y, min_corner.z),
        transform * Vector3(min_corner.x, min_corner.y, max_corner.z),
        transform * Vector3(max_corner.x, max_corner.y, min_corner.z),
        transform * Vector3(max_corner.x, min_corner.y, max_corner.z),
        transform * Vector3(min_corner.x, max_corner.y, max_corner.z),
        transform * Vector3(max_corner.x, max_corner.y, max_corner.z)
    ]
    var world_bounds := AABB(corners[0], Vector3.ZERO)
    for corner_index in range(1, corners.size()):
        world_bounds = world_bounds.expand(corners[corner_index])
    return world_bounds


func _distance_to_aabb(point: Vector3, bounds: AABB) -> float:
    var closest_point := Vector3(
        clampf(point.x, bounds.position.x, bounds.position.x + bounds.size.x),
        clampf(point.y, bounds.position.y, bounds.position.y + bounds.size.y),
        clampf(point.z, bounds.position.z, bounds.position.z + bounds.size.z)
    )
    return point.distance_to(closest_point)
func _verify_shared_glow_material_registry(
    world: Node3D,
    day_night_cycle: WorldDayNightCycle,
    group_name: String,
    registry_name: String
) -> bool:
    var shared_material := StandardMaterial3D.new()
    shared_material.set_meta(group_name, true)

    var first_root := Node3D.new()
    first_root.name = "SharedGlowMaterialFirstRoot"
    var first_mesh := MeshInstance3D.new()
    first_mesh.material_override = shared_material
    first_mesh.add_to_group(group_name)
    first_root.add_child(first_mesh)
    world.add_child(first_root)

    var second_root := Node3D.new()
    second_root.name = "SharedGlowMaterialSecondRoot"
    var second_mesh := MeshInstance3D.new()
    second_mesh.material_override = shared_material
    second_mesh.add_to_group(group_name)
    second_root.add_child(second_mesh)
    world.add_child(second_root)

    day_night_cycle.register_streamed_root(first_root)
    day_night_cycle.register_streamed_root(second_root)
    var registry: Array = day_night_cycle.get(registry_name)
    var valid := registry.has(shared_material)

    day_night_cycle.unregister_streamed_root(first_root)
    valid = valid and registry.has(shared_material)
    first_root.queue_free()
    await world.get_tree().process_frame

    day_night_cycle.unregister_streamed_root(second_root)
    valid = valid and not registry.has(shared_material)
    second_root.queue_free()
    await world.get_tree().process_frame
    return valid

