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
    var blender_house_variants := []
    for variant_index in range(12):
        blender_house_variants.append(0)
    for house in city_houses:
        var source_meshes_before := int(house.get_meta("house_source_mesh_count_before_compaction", 0))
        var source_meshes_after := int(house.get_meta("house_source_mesh_count_after_compaction", 0))
        var variant := int(house.get_meta("blender_house_variant", -1))
        var blender_mesh_count := int(house.get_meta("blender_house_mesh_count", 0))
        if (
            String(house.get_meta("house_model_source", "")) != "Blender"
            or variant < 0 or variant >= blender_house_variants.size()
            or blender_mesh_count != 28
            or house.get_node_or_null("BlenderHouseModel") == null
        ):
            push_error("A generated residential building is not using one of the Blender-authored house models: " + house.name)
            quit(1)
            return
        if (
            source_meshes_before < 28
            or source_meshes_after <= 0
            or source_meshes_after * 2 >= source_meshes_before
        ):
            push_error("Blender house geometry was not compacted by at least 50%%: %s before=%d after=%d" % [
                house.name, source_meshes_before, source_meshes_after
            ])
            quit(1)
            return
        var collision_body := house.get_node_or_null("BuildingCollision") as StaticBody3D
        var collision_shape := collision_body.get_node_or_null("BuildingCollisionShape") as CollisionShape3D if collision_body != null else null
        if collision_shape == null or not (collision_shape.shape is BoxShape3D):
            push_error("A Blender house lost its building collision volume: " + house.name)
            quit(1)
            return
        var shell_triangles := int(house.get_meta("house_shell_triangle_count", 0))
        var roof_triangles := int(house.get_meta("house_roof_triangle_count", 0))
        if shell_triangles <= 0 or roof_triangles <= 0 or not bool(house.get_meta("house_roof_mesh_visible_geometry", false)):
            push_error("A Blender house is missing visible wall or roof geometry: " + house.name)
            quit(1)
            return
        if (
            int(house.get_meta("house_wall_cull_mode", -1)) != BaseMaterial3D.CULL_DISABLED
            or int(house.get_meta("house_window_transparency", -1)) != BaseMaterial3D.TRANSPARENCY_DISABLED
            or int(house.get_meta("house_interior_mesh_count", -1)) != 0
        ):
            push_error("Blender houses must keep opaque exterior surfaces and no interior geometry: " + house.name)
            quit(1)
            return
        blender_house_variants[variant] = int(blender_house_variants[variant]) + 1
        total_house_shell_triangles += shell_triangles
        total_house_roof_triangles += roof_triangles
        total_house_source_meshes_before += source_meshes_before
        total_house_source_meshes_after += source_meshes_after
    for variant_count in blender_house_variants:
        if variant_count <= 0:
            push_error("The generated world did not instantiate all 12 Blender house variants.")
            quit(1)
            return
    if total_house_shell_triangles <= 0 or total_house_roof_triangles <= 0:
        push_error("Blender house shell/roof geometry metrics were not collected.")
        quit(1)
        return
    var source_mesh_reduction_percent := 100.0 * (
        1.0 - float(total_house_source_meshes_after) / maxf(1.0, float(total_house_source_meshes_before))
    )
    print("BLENDER_HOUSE_IMPORT_OK houses=%d variants=%s source_meshes_before=%d after=%d reduction_percent=%.1f" % [
        city_houses.size(), str(blender_house_variants), total_house_source_meshes_before,
        total_house_source_meshes_after, source_mesh_reduction_percent
    ])
    print("BLENDER_HOUSE_GEOMETRY_OK houses=%d wall_triangles=%d roof_triangles=%d" % [
        city_houses.size(), total_house_shell_triangles, total_house_roof_triangles
    ])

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

    # Verify that Blender-authored house geometry survives static batching and LOD.
    var house_geometry_batches := 0
    var house_wall_shell_batches := 0
    var house_roof_detail_batches := 0
    var house_lod_batches := 0
    var house_lod_candidate_batches := 0
    var merged_roof_triangles := 0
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
                push_error("A merged Blender residential roof batch has no renderable mesh surface.")
                quit(1)
                return
            merged_roof_triangles += int(batch_mesh.mesh.get_faces().size() / 3)
        if bool(batch_mesh.get_meta("lod_generated", true)):
            if (
                not batch_mesh.is_in_group("house_lod_safe")
                or not bool(batch_mesh.get_meta("house_lod_safe", false))
            ):
                push_error("Residential LOD was generated for Blender facade details instead of tagged coarse geometry.")
                quit(1)
                return
            house_lod_batches += 1
        var house_material := batch_mesh.material_override as StandardMaterial3D
        if house_material == null or house_material.albedo_color.a <= 0.0:
            push_error("A merged Blender residential batch lost its opaque PBR material.")
            quit(1)
            return
        if batch_mesh.is_in_group("house_wall_shell"):
            house_wall_shell_batches += 1
            if house_material.cull_mode != BaseMaterial3D.CULL_DISABLED:
                push_error("A merged Blender wall-shell batch lost its two-sided opaque render policy.")
                quit(1)
                return
    if (
        house_geometry_batches <= 0
        or house_wall_shell_batches <= 0
        or house_roof_detail_batches <= 0
        or merged_roof_triangles <= 0
        or house_lod_candidate_batches <= 0
    ):
        push_error("Merged Blender residential geometry is missing wall shells, roofs or safe LOD candidates.")
        quit(1)
        return
    print("BLENDER_HOUSE_SAFE_LOD_REPORT candidate_batches=%d generated_batches=%d" % [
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

