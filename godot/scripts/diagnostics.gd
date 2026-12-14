extends Node

const SAMPLE_INTERVAL := 1.0
const SLOW_FRAME_THRESHOLD := 0.050
const SEVERE_FRAME_THRESHOLD := 0.100

var _world: Node
var _file: FileAccess
var _log_path := ""
var _log_lines: Array[String] = []
var _session_start_usec := 0
var _sample_elapsed := 0.0
var _sample_frame_count := 0
var _sample_frame_sum := 0.0
var _sample_frame_max := 0.0
var _sample_frame_min := INF
var _sample_frame_times_ms: Array[float] = []
var _sample_slow_frames := 0
var _sample_frames_over_16_7 := 0
var _sample_frames_over_33_3 := 0
var _last_severe_log_msec := -1000


func start_session(world: Node) -> void:
    _world = world
    _session_start_usec = Time.get_ticks_usec()
    var directory := ProjectSettings.globalize_path("user://diagnostics")
    var mkdir_error := DirAccess.make_dir_recursive_absolute(directory)
    if mkdir_error != OK and mkdir_error != ERR_ALREADY_EXISTS:
        push_warning("Could not create diagnostics directory: %s" % error_string(mkdir_error))
        return

    var timestamp := Time.get_datetime_string_from_system().replace(":", "-")
    _log_path = "user://diagnostics/izorpia_%s_%d.log" % [timestamp, _session_start_usec]
    _file = FileAccess.open(_log_path, FileAccess.WRITE)
    if _file == null:
        push_warning("Could not open diagnostics log: %s" % error_string(FileAccess.get_open_error()))
        _log_path = ""
        return
    _write_record("SESSION_START", {
        "os": OS.get_name(),
        "engine": Engine.get_version_info().get("string", "unknown"),
        "log_path": _log_path,
        "sample_interval_s": SAMPLE_INTERVAL,
        "slow_frame_threshold_ms": SLOW_FRAME_THRESHOLD * 1000.0
    }, true)
    set_process(true)


func _process(delta: float) -> void:
    if _file == null:
        return
    _sample_elapsed += delta
    _sample_frame_count += 1
    _sample_frame_sum += delta
    _sample_frame_max = maxf(_sample_frame_max, delta)
    _sample_frame_min = minf(_sample_frame_min, delta)
    var frame_ms := delta * 1000.0
    _sample_frame_times_ms.append(frame_ms)
    if frame_ms > 16.7:
        _sample_frames_over_16_7 += 1
    if frame_ms > 33.3:
        _sample_frames_over_33_3 += 1
    if delta >= SLOW_FRAME_THRESHOLD:
        _sample_slow_frames += 1
    if delta >= SEVERE_FRAME_THRESHOLD:
        var now_msec := Time.get_ticks_msec()
        if now_msec - _last_severe_log_msec >= 250:
            _last_severe_log_msec = now_msec
            _write_record("FRAME_SPIKE", {"frame_ms": delta * 1000.0, "severity": "severe"}, true)

    if _sample_elapsed < SAMPLE_INTERVAL:
        return
    var average_frame_ms := (_sample_frame_sum / maxf(1.0, float(_sample_frame_count))) * 1000.0
    var fields := {
        "sample_duration_s": _sample_elapsed,
        "frames": _sample_frame_count,
        "average_frame_ms": average_frame_ms,
        "min_frame_ms": _sample_frame_min * 1000.0,
        "max_frame_ms": _sample_frame_max * 1000.0,
        "p50_frame_ms": _frame_time_percentile(0.50),
        "p95_frame_ms": _frame_time_percentile(0.95),
        "p99_frame_ms": _frame_time_percentile(0.99),
        "fps_from_p50": 1000.0 / maxf(0.001, _frame_time_percentile(0.50)),
        "frames_over_16_7ms": _sample_frames_over_16_7,
        "frames_over_33_3ms": _sample_frames_over_33_3,
        "slow_frames_over_50ms": _sample_slow_frames,
        "fps_monitor": Performance.get_monitor(Performance.TIME_FPS),
        "process_ms_monitor": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
        "physics_ms_monitor": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
        "draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
        "render_objects": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
        "render_primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
        "memory_static_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
    }
    if is_instance_valid(_world) and _world.has_method("get_diagnostics_snapshot"):
        var snapshot: Dictionary = _world.call("get_diagnostics_snapshot")
        for key in snapshot:
            fields[key] = snapshot[key]
    _write_record("SAMPLE", fields, true)
    _sample_elapsed = 0.0
    _sample_frame_count = 0
    _sample_frame_sum = 0.0
    _sample_frame_max = 0.0
    _sample_frame_min = INF
    _sample_frame_times_ms.clear()
    _sample_slow_frames = 0
    _sample_frames_over_16_7 = 0
    _sample_frames_over_33_3 = 0


func _frame_time_percentile(percentile: float) -> float:
    if _sample_frame_times_ms.is_empty():
        return 0.0
    var ordered: Array[float] = _sample_frame_times_ms.duplicate()
    ordered.sort()
    var clamped_percentile := clampf(percentile, 0.0, 1.0)
    var index := clampi(ceili(clamped_percentile * float(ordered.size())) - 1, 0, ordered.size() - 1)
    return ordered[index]


func record_event(event_name: String, fields: Dictionary = {}) -> void:
    if _file != null:
        _write_record(event_name, fields, true)


func _write_record(event_name: String, fields: Dictionary, flush_after: bool = false) -> void:
    if _file == null:
        return
    var record := {
        "event": event_name,
        "elapsed_s": float(Time.get_ticks_usec() - _session_start_usec) / 1000000.0,
        "timestamp": Time.get_datetime_string_from_system()
    }
    for key in fields:
        record[key] = fields[key]
    var encoded_record := JSON.stringify(record)
    _log_lines.append(encoded_record)
    # Keep a bounded in-memory copy as a fallback for Android clipboard and
    # private-file access. Normal retrieval still prefers the full disk log.
    if _log_lines.size() > 18000:
        _log_lines.pop_front()
    _file.store_line(encoded_record)
    if flush_after:
        _file.flush()


func get_log_path() -> String:
    return _log_path


func get_log_text() -> String:
    if _file == null or _log_path.is_empty():
        return ""
    _file.flush()
    var disk_text := FileAccess.get_file_as_string(_log_path)
    if not disk_text.is_empty():
        return disk_text
    if _log_lines.is_empty():
        return ""
    return "\n".join(_log_lines) + "\n"


func _exit_tree() -> void:
    if _file != null:
        _write_record("SESSION_END", {})
        _file.flush()
        _file.close()
        _file = null
