class_name WorldCameraRig
extends Node

const CAMERA_OFFSET := Vector3(7.35, 7.52, 7.35)
const CAMERA_SIZE := 8.2
const CAMERA_HORIZONTAL_DISTANCE := 10.394
const MOBILE_VIEW_DISTANCE := 80.0
const CAMERA_PITCH_MIN := 0.0
const CAMERA_PITCH_MAX := 65.0
const CAMERA_FOLLOW_TIME := 0.48
const CAMERA_HEIGHT_FOLLOW_SPEED := 2.5
const CAMERA_FORWARD_ANCHOR := 0.15
const CAMERA_BACKWARD_ANCHOR := -0.15
const CAMERA_BACKWARD_PITCH_BONUS := 5.0
const CAMERA_COLLISION_RADIUS := 0.22
const CAMERA_COLLISION_MARGIN := 0.14
const CAMERA_COLLISION_START_DISTANCE := 0.45
const CAMERA_COLLISION_PULL_SPEED := 3.8
const CAMERA_COLLISION_CHECK_INTERVAL := 0.05
const ROTATION_BASE_TIME := 0.36
const ROTATION_EXTRA_STEP_TIME := 0.05

var player: PlayerController
var camera: Camera3D
var pitch_degrees := 25.0
var height_offset := 0.0
var perspective_strength := 20.0
var yaw_steps := 0.0
var last_turn_direction := 1

var _yaw_from_steps := 0.0
var _yaw_target_steps := 0.0
var _yaw_elapsed := 0.0
var _yaw_duration := ROTATION_BASE_TIME
var _yaw_delay_remaining := 0.0
var _yaw_animating := false
var _camera_anchor_offset := 0.0
var _camera_idle_time := 0.0
var _camera_height_current := -1.0
var _camera_collision_shape: SphereShape3D
var _camera_collision_query: PhysicsShapeQueryParameters3D
var _camera_collision_exclusions: Array[RID] = []
var _camera_obstruction_active := false
var _camera_collision_check_remaining := 0.0
var _camera_collision_safe_fraction := 1.0
var _camera_collision_last_target := Vector3(INF, INF, INF)
var _camera_collision_last_direction := Vector3.ZERO
var _camera_collision_last_distance := -1.0
var _camera_collision_cache_valid := false
var _camera_collision_query_count := 0


func configure(target_player: PlayerController) -> void:
    player = target_player
    _camera_collision_shape = SphereShape3D.new()
    _camera_collision_shape.radius = CAMERA_COLLISION_RADIUS
    _camera_collision_query = PhysicsShapeQueryParameters3D.new()
    _camera_collision_query.shape = _camera_collision_shape
    _camera_collision_query.collision_mask = 1
    _camera_collision_query.collide_with_bodies = true
    _camera_collision_query.collide_with_areas = false
    _camera_collision_exclusions.clear()
    _camera_collision_exclusions.append(player.get_rid())
    _camera_collision_query.exclude = _camera_collision_exclusions
    camera = Camera3D.new()
    camera.name = "WorldCamera"
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = CAMERA_SIZE
    camera.near = 0.1
    camera.far = MOBILE_VIEW_DISTANCE
    add_child(camera)
    camera.current = true
    _update_camera(1.0)


func tick(delta: float) -> void:
    if player == null or camera == null:
        return
    _update_camera_rotation(delta)
    player.set_camera_yaw_steps(yaw_steps)
    _update_camera(delta)


func rotate_view(direction: int) -> void:
    if player == null or player.face_turn_blocks_movement:
        return
    var step := 1 if direction >= 0 else -1
    var heading_direction := -step if player.facing_backward else step
    last_turn_direction = step
    _start_camera_turn(float(heading_direction), player.moving)
    player.rotate_heading(float(heading_direction), step)


func turn_around() -> void:
    if player == null or player.face_turn_blocks_movement:
        return
    var heading_direction := -last_turn_direction if player.facing_backward else last_turn_direction
    var amount := float(heading_direction * 4)
    _start_camera_turn(amount, player.moving)
    player.turn_around(amount)


func set_pitch_degrees(value: float) -> void:
    pitch_degrees = clampf(value, CAMERA_PITCH_MIN, CAMERA_PITCH_MAX)


func set_height_offset(value: float) -> void:
    height_offset = clampf(value, -1.5, 4.0)
    _update_camera(0.016)


func set_perspective_strength(value: float) -> void:
    perspective_strength = clampf(value, 0.0, 100.0)
    _update_camera(0.016)


func _start_camera_turn(amount: float, while_moving: bool) -> void:
    _yaw_from_steps = yaw_steps
    _yaw_target_steps += amount
    _yaw_elapsed = 0.0
    var requested_steps := absf(_yaw_target_steps - yaw_steps)
    _yaw_duration = ROTATION_BASE_TIME + ROTATION_EXTRA_STEP_TIME * maxf(0.0, requested_steps - 1.0)
    _yaw_delay_remaining = 0.0 if while_moving else 0.10
    _yaw_animating = true


func _update_camera_rotation(delta: float) -> void:
    if not _yaw_animating:
        return
    if _yaw_delay_remaining > 0.0:
        _yaw_delay_remaining = maxf(0.0, _yaw_delay_remaining - delta)
        return

    _yaw_elapsed = minf(_yaw_duration, _yaw_elapsed + delta)
    var t := clampf(_yaw_elapsed / maxf(_yaw_duration, 0.001), 0.0, 1.0)
    var eased := t * t * (3.0 - 2.0 * t)
    yaw_steps = lerpf(_yaw_from_steps, _yaw_target_steps, eased)
    if _yaw_elapsed >= _yaw_duration:
        yaw_steps = _yaw_target_steps
        _yaw_animating = false


func _update_camera(delta: float) -> void:
    if camera == null or player == null:
        return
    if player.moving:
        _camera_idle_time = 0.0
        var desired_anchor := CAMERA_BACKWARD_ANCHOR if player.facing_backward else CAMERA_FORWARD_ANCHOR
        _camera_anchor_offset = lerpf(
            _camera_anchor_offset,
            desired_anchor,
            1.0 - exp(-delta / CAMERA_FOLLOW_TIME)
        )
    else:
        _camera_idle_time += delta
        if _camera_idle_time >= 3.0:
            _camera_anchor_offset = lerpf(
                _camera_anchor_offset,
                0.0,
                1.0 - exp(-delta / CAMERA_FOLLOW_TIME)
            )

    var horizontal_offset := Vector3(CAMERA_OFFSET.x, 0.0, CAMERA_OFFSET.z)
    horizontal_offset = horizontal_offset.rotated(Vector3.UP, -yaw_steps * PI / 4.0)
    var offset := Vector3(
        horizontal_offset.x,
        CAMERA_HORIZONTAL_DISTANCE * tan(deg_to_rad(pitch_degrees)),
        horizontal_offset.z
    )
    var effective_pitch := (
        pitch_degrees + CAMERA_BACKWARD_PITCH_BONUS
        if player.moving and player.facing_backward
        else pitch_degrees
    )
    var desired_camera_height := (
        CAMERA_HORIZONTAL_DISTANCE * tan(deg_to_rad(effective_pitch)) + height_offset
    )
    if _camera_height_current < 0.0:
        _camera_height_current = desired_camera_height
    else:
        _camera_height_current = lerpf(
            _camera_height_current,
            desired_camera_height,
            1.0 - exp(-delta * CAMERA_HEIGHT_FOLLOW_SPEED)
        )
    offset.y = _camera_height_current

    var perspective_amount := clampf(perspective_strength / 100.0, 0.0, 1.0)
    if perspective_amount <= 0.001:
        camera.projection = Camera3D.PROJECTION_ORTHOGONAL
        camera.size = CAMERA_SIZE
    else:
        var base_fov := rad_to_deg(2.0 * atan(
            (CAMERA_SIZE * 0.5) / maxf(offset.length(), 0.01)
        ))
        var perspective_fov := minf(70.0, base_fov + 24.0 * perspective_amount)
        var distance_scale := tan(deg_to_rad(base_fov * 0.5)) / maxf(
            tan(deg_to_rad(perspective_fov * 0.5)), 0.001
        )
        offset *= distance_scale
        camera.projection = Camera3D.PROJECTION_PERSPECTIVE
        camera.fov = perspective_fov

    var base_target := player.global_position + Vector3(0.0, 0.8, 0.0)
    # Derive screen-up from the desired orientation, not the previous frame's
    # camera basis. This removes feedback during rapid direction changes.
    var desired_camera_direction := -offset.normalized()
    var screen_up := Basis.looking_at(desired_camera_direction, Vector3.UP).y.normalized()
    var target := base_target + screen_up * _camera_anchor_offset * CAMERA_SIZE
    var desired_position := target + offset
    var safe_position := _resolve_obstructed_camera_position(target, desired_position, delta)
    var follow_speed := CAMERA_COLLISION_PULL_SPEED if _camera_obstruction_active else 5.5
    # Keep collision response continuous. A one-frame snap turns small changes
    # in target, yaw or obstruction state into visible camera teleports.
    camera.global_position = camera.global_position.lerp(
        safe_position,
        1.0 - exp(-follow_speed * delta)
    )
    camera.look_at(target, Vector3.UP)


func _resolve_obstructed_camera_position(
    target: Vector3,
    desired_position: Vector3,
    delta: float = 0.016
) -> Vector3:
    if player == null or camera == null or _camera_collision_query == null:
        _camera_obstruction_active = false
        _camera_collision_cache_valid = false
        return desired_position

    var world_3d := camera.get_world_3d()
    if world_3d == null:
        _camera_obstruction_active = false
        _camera_collision_cache_valid = false
        return desired_position

    var camera_vector := desired_position - target
    var camera_distance := camera_vector.length()
    if camera_distance <= CAMERA_COLLISION_START_DISTANCE + 0.01:
        _camera_collision_safe_fraction = 1.0
        _camera_obstruction_active = false
        _camera_collision_cache_valid = false
        return desired_position

    var direction := camera_vector / camera_distance
    _camera_collision_check_remaining = maxf(
        0.0,
        _camera_collision_check_remaining - maxf(delta, 0.0)
    )
    var target_shifted := (
        not _camera_collision_cache_valid
        or target.distance_to(_camera_collision_last_target) >= 0.45
    )
    var direction_changed := (
        not _camera_collision_cache_valid
        or direction.dot(_camera_collision_last_direction) < 0.999
    )
    var distance_changed := (
        not _camera_collision_cache_valid
        or absf(camera_distance - _camera_collision_last_distance) >= 0.5
    )
    var should_refresh := (
        not _camera_collision_cache_valid
        or _camera_collision_check_remaining <= 0.0
        or target_shifted
        or direction_changed
        or distance_changed
    )

    if should_refresh:
        _camera_collision_query_count += 1
        var start_position := target + direction * CAMERA_COLLISION_START_DISTANCE
        var motion := direction * (camera_distance - CAMERA_COLLISION_START_DISTANCE)
        _camera_collision_query.transform = Transform3D(Basis.IDENTITY, start_position)
        _camera_collision_query.motion = motion

        var fractions: PackedFloat32Array = world_3d.direct_space_state.cast_motion(
            _camera_collision_query
        )
        _camera_collision_safe_fraction = (
            clampf(fractions[0], 0.0, 1.0)
            if fractions.size() >= 2 else 1.0
        )
        _camera_collision_last_target = target
        _camera_collision_last_direction = direction
        _camera_collision_last_distance = camera_distance
        _camera_collision_check_remaining = CAMERA_COLLISION_CHECK_INTERVAL
        _camera_collision_cache_valid = true

    _camera_obstruction_active = _camera_collision_safe_fraction < 0.999
    if not _camera_obstruction_active:
        return desired_position

    var safe_motion_distance := maxf(
        0.0,
        (camera_distance - CAMERA_COLLISION_START_DISTANCE)
            * _camera_collision_safe_fraction
            - CAMERA_COLLISION_MARGIN
    )
    return target + direction * (CAMERA_COLLISION_START_DISTANCE + safe_motion_distance)
