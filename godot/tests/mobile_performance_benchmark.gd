extends SceneTree


const MAX_WORLD_WAIT_FRAMES := 7200
const SAMPLE_FRAME_COUNT := 120


func _initialize() -> void:
    call_deferred("_run_benchmark")


func _run_benchmark() -> void:
    var packed_scene := load("res://scenes/main.tscn") as PackedScene
    if packed_scene == null:
        push_error("Could not load main scene for performance benchmark.")
        quit(1)
        return

    var world := packed_scene.instantiate()
    root.add_child(world)

    var waited_frames := 0
    while not bool(world.get("_world_initialized")) and waited_frames < MAX_WORLD_WAIT_FRAMES:
        await process_frame
        waited_frames += 1
    if not bool(world.get("_world_initialized")):
        push_error("World did not initialize before the performance benchmark timeout.")
        quit(1)
        return

    var frame_times_ms: Array[float] = []
    for frame_index in range(SAMPLE_FRAME_COUNT):
        var frame_started_usec := Time.get_ticks_usec()
        await process_frame
        frame_times_ms.append(float(Time.get_ticks_usec() - frame_started_usec) / 1000.0)

    var ordered_times: Array[float] = frame_times_ms.duplicate()
    ordered_times.sort()
    var p50 := _percentile(ordered_times, 0.50)
    var p95 := _percentile(ordered_times, 0.95)
    var p99 := _percentile(ordered_times, 0.99)
    var max_frame := ordered_times[ordered_times.size() - 1]
    var average_frame := 0.0
    for frame_time in frame_times_ms:
        average_frame += frame_time
    average_frame /= float(frame_times_ms.size())

    var streamer := world.get_node_or_null("WorldChunkStreamer") as WorldChunkStreamer
    var loaded_chunks := streamer.get_loaded_chunk_count() if streamer != null else 0
    var total_chunks := streamer.total_chunk_count if streamer != null else 0

    print(
        "MOBILE_PERFORMANCE_BENCHMARK_OK mode=headless_engine samples=%d "
        + "avg_ms=%.3f p50_ms=%.3f p95_ms=%.3f p99_ms=%.3f max_ms=%.3f "
        + "draw_calls=%d render_objects=%d render_primitives=%d "
        + "static_memory_mb=%.2f loaded_chunks=%d total_chunks=%d"
        % [
            frame_times_ms.size(), average_frame, p50, p95, p99, max_frame,
            int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
            int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
            int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
            float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0,
            loaded_chunks, total_chunks
        ]
    )

    if frame_times_ms.size() != SAMPLE_FRAME_COUNT or p50 <= 0.0 or p95 < p50 or p99 < p95:
        push_error("Performance benchmark returned an invalid frame-time distribution.")
        quit(1)
        return
    quit()


func _percentile(ordered_values: Array[float], percentile: float) -> float:
    if ordered_values.is_empty():
        return 0.0
    var index := clampi(
        ceili(clampf(percentile, 0.0, 1.0) * float(ordered_values.size())) - 1,
        0,
        ordered_values.size() - 1
    )
    return ordered_values[index]
