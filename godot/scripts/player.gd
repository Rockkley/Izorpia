class_name PlayerController
extends CharacterBody3D

@export var walk_speed: float = 2.05
@export var run_speed: float = 4.25

const SPRITE_HEIGHT: float = 1.85
const WORLD_HALF_EXTENT: float = 148.0
const RESPAWN_EDGE_MARGIN: float = 5.0
const FALL_RECOVERY_HEIGHT: float = -4.0
const RESPAWN_POSITION := Vector3(18.0, 1.15, 18.0)
const WALK_FPS: float = 24.0
const RUN_FPS: float = 30.0
const ROTATION_BASE_TIME: float = 0.36
const ROTATION_EXTRA_STEP_TIME: float = 0.05

var actions: Dictionary = {"walk": false, "run": false}
var heading_steps: float = 0.0
var heading_from_steps: float = 0.0
var heading_target_steps: float = 0.0
var heading_elapsed: float = 0.0
var heading_duration: float = ROTATION_BASE_TIME
var heading_anim_active: bool = false
var camera_yaw_steps: float = 0.0
var facing_backward: bool = false
var camera_front: bool = false
var animation_frame: int = 0
var animation_accumulator: float = 0.0
var moving: bool = false
var flashlight: SpotLight3D
var flashlight_ground_fill: SpotLight3D
var sprite: Sprite3D
var sprite_base_position := Vector3.ZERO
var sprite_idle_offset := Vector3.ZERO
var idle_sway_phase := 0.0
var idle_sway_strength := 0.0
var shadow_proxy: MeshInstance3D
var local_light_fill: OmniLight3D
var _world_day_amount := 1.0
var flashlight_sway_phase := 0.0
var flashlight_sway_strength := 0.0
var flashlight_facing_steps := 0.0
var flashlight_facing_from_steps := 0.0
var flashlight_facing_target_steps := 0.0
var flashlight_facing_elapsed := 0.0
var flashlight_facing_duration := 0.48
var flashlight_facing_anim_active := false

var direction_frames: Array = []
var walk_away_frames: Array = []
var walk_toward_frames: Array = []
var run_away_frames: Array = []
var run_toward_frames: Array = []
var turn_frames: Array = []
var walk_turn_frames: Array = []
var run_turn_frames: Array = []
var walk_turn_front_frames: Array = []
var run_turn_front_frames: Array = []

var face_turn_active: bool = false
var face_turn_blocks_movement: bool = false
var face_turn_elapsed: float = 0.0
var face_turn_duration: float = 0.48
var face_turn_from_frame: float = 0.0
var face_turn_to_frame: float = 11.0
var face_turn_mirror: bool = false

var side_turn_active: bool = false
var side_turn_elapsed: float = 0.0
var side_turn_duration: float = 0.38
var side_turn_direction: int = 1
var side_turn_cycles: int = 1
var side_turn_uses_front_sheet: bool = false
var side_turn_uses_run_sheet: bool = false
var side_turn_uses_movement_sheet: bool = false
var last_turn_direction: int = 1

var last_animation_running: bool = false
var last_animation_front: bool = false

func _ready() -> void:
    set_physics_process(false)
    var collider := CollisionShape3D.new()
    var capsule := CapsuleShape3D.new()
    capsule.radius = 0.24
    capsule.height = 1.75
    collider.shape = capsule
    collider.position.y = 0.9
    add_child(collider)

    sprite = Sprite3D.new()
    sprite.name = "OriginalPlayerSprite"
    sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
    sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
    # The original Android renderer drew the sprites without 3D lighting.
    sprite.shaded = true
    # Layer 1 receives world lighting/shadows; layer 2 is reserved for character fill.
    sprite.layers = 3
    sprite.centered = true
    # The sprite's tall billboard shadow was visibly displaced by the sun.
    # A small ground-plane shadow below the feet gives a stable contact cue.
    sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(sprite)
    local_light_fill = OmniLight3D.new()
    local_light_fill.name = "CharacterColoredLight"
    local_light_fill.position = Vector3(0.0, 0.0, 0.45)
    local_light_fill.light_cull_mask = 2
    local_light_fill.light_color = Color.WHITE
    local_light_fill.light_energy = 0.0
    local_light_fill.omni_range = 2.8
    local_light_fill.omni_attenuation = 1.0
    local_light_fill.light_specular = 0.0
    local_light_fill.shadow_enabled = false
    sprite.add_child(local_light_fill)
    _create_shadow_proxy()

    flashlight = SpotLight3D.new()
    flashlight.name = "PlayerFlashlight"
    flashlight.position = Vector3(0.21, 1.20, 0.055)
    flashlight.rotation = Vector3(-0.58, 0.0, 0.0)
    flashlight.light_energy = 3.6
    flashlight.spot_range = 12.0
    flashlight.spot_angle = 38.0
    flashlight.spot_attenuation = 0.90
    flashlight.light_specular = 0.48
    flashlight.light_cull_mask = 1
    flashlight.visible = false
    flashlight.shadow_enabled = false
    add_child(flashlight)

    # A low-energy wider penumbra fills beam edges while the 26-degree core
    # remains the visually dominant cone.
    flashlight_ground_fill = SpotLight3D.new()
    flashlight_ground_fill.name = "PlayerFlashlightSoftFill"
    flashlight_ground_fill.position = flashlight.position
    flashlight_ground_fill.rotation = flashlight.rotation
    flashlight_ground_fill.light_energy = 0.82
    flashlight_ground_fill.spot_range = 12.5
    flashlight_ground_fill.spot_angle = 56.0
    flashlight_ground_fill.spot_attenuation = 1.05
    flashlight_ground_fill.light_specular = 0.24
    flashlight_ground_fill.light_cull_mask = 1
    flashlight_ground_fill.shadow_enabled = false
    flashlight_ground_fill.visible = false
    add_child(flashlight_ground_fill)

func initialize_visuals() -> void:
    # Physics stays disabled until WorldController has built terrain collision.
    await _load_original_sheets()
    _update_sprite(false)

func _create_shadow_proxy() -> void:
    # The old flattened sphere sat almost entirely inside the pavement and
    # barely changed the sun's shadow map. A full-height shadow-only capsule
    # gives the directional light a useful silhouette while remaining invisible.
    var shadow_mesh := CapsuleMesh.new()
    shadow_mesh.radius = 0.22
    shadow_mesh.height = 1.72
    shadow_mesh.radial_segments = 8
    shadow_mesh.rings = 4

    shadow_proxy = MeshInstance3D.new()
    shadow_proxy.name = "PlayerShadowCaster"
    shadow_proxy.mesh = shadow_mesh
    # Capsule bottom is ~0.04 m above the character origin, avoiding z-fighting
    # with both road (0.03 m) and sidewalk (0.085 m) top surfaces after grounding.
    shadow_proxy.position = Vector3(0.0, 0.90, 0.0)
    shadow_proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
    shadow_proxy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    add_child(shadow_proxy)

func _load_original_sheets() -> void:
    direction_frames = await _load_sheet("res://assets/characters/human_iso_walk_8dir.png", 8, 4)
    # Keep the same per-pose torso stabilization for the away atlases.
    walk_away_frames = await _load_sheet("res://assets/characters/walk_away_24.png", 6, 4, true)
    walk_toward_frames = await _load_sheet("res://assets/characters/walk_toward_24.png", 6, 4, false)
    run_away_frames = await _load_sheet("res://assets/characters/run_away_24.png", 6, 4, true)
    run_toward_frames = await _load_sheet("res://assets/characters/run_toward_24.png", 6, 4, false)
    turn_frames = await _load_sheet("res://assets/characters/turn_180_12.png", 4, 3)
    walk_turn_frames = await _load_sheet("res://assets/characters/turn_walk_12.png", 4, 3)
    run_turn_frames = await _load_sheet("res://assets/characters/turn_run_12.png", 4, 3)
    walk_turn_front_frames = await _load_sheet("res://assets/characters/turn_walk_toward_12.png", 4, 3)
    run_turn_front_frames = await _load_sheet("res://assets/characters/turn_run_toward_12.png", 4, 3)

func _load_sheet(path: String, columns: int, rows: int, stabilize_torso: bool = false) -> Array:
    var result: Array = []
    var texture := load(path) as Texture2D
    if texture == null:
        push_error("Missing original sprite sheet: " + path)
        return result

    var image := texture.get_image()
    var width: int = image.get_width()
    var height: int = image.get_height()
    var cells: Array[Dictionary] = []
    var common_bounds := Rect2i()
    var has_bounds := false

    # Every pose in one atlas must share an identical canvas and anchor.
    # Cropping each frame independently makes Sprite3D bounds and center jump
    # as arms and legs move, which reads as visible shaking.
    for row in range(rows):
        var top: int = roundi(float(row * height) / float(rows))
        var bottom: int = roundi(float((row + 1) * height) / float(rows))
        for column in range(columns):
            var left: int = roundi(float(column * width) / float(columns))
            var right: int = roundi(float((column + 1) * width) / float(columns))
            var cell := image.get_region(Rect2i(left, top, right - left, bottom - top))
            var used: Rect2i = _alpha_bounds(cell)
            if used.size.x <= 0 or used.size.y <= 0:
                used = Rect2i(0, 0, cell.get_width(), cell.get_height())

            common_bounds = used if not has_bounds else common_bounds.merge(used)
            has_bounds = true
            # Estimate the torso center independently of swinging hands/feet.
            # The shared atlas rectangle prevents size changes; this per-pose
            # anchor also prevents the visible body from sliding inside it.
            var anchor_x: float = _torso_anchor_x(cell, used) if stabilize_torso else -1.0
            cells.append({
                "left": left,
                "top": top,
                "anchor_x": anchor_x
            })
        await get_tree().process_frame

    if not has_bounds:
        return result

    var reference_height: float = float(common_bounds.size.y)
    for cell_info in cells:
        var atlas_frame := AtlasTexture.new()
        atlas_frame.atlas = texture
        atlas_frame.region = Rect2(
            float(cell_info["left"]) + float(common_bounds.position.x),
            float(cell_info["top"]) + float(common_bounds.position.y),
            float(common_bounds.size.x),
            float(common_bounds.size.y)
        )
        atlas_frame.filter_clip = true
        result.append({
            "texture": atlas_frame,
            "height": common_bounds.size.y,
            "width": common_bounds.size.x,
            "reference_height": reference_height,
            "anchor_x": (
                float(cell_info["anchor_x"]) - float(common_bounds.position.x)
                if stabilize_torso
                else float(common_bounds.size.x) * 0.5
            )
        })
    return result

func _torso_anchor_x(image: Image, bounds: Rect2i) -> float:
    var top: int = bounds.position.y + roundi(float(bounds.size.y) * 0.32)
    var bottom: int = bounds.position.y + roundi(float(bounds.size.y) * 0.76)
    var center_x: float = float(bounds.position.x) + float(bounds.size.x) * 0.5
    var half_width: float = maxf(3.0, float(bounds.size.x) * 0.24)
    var left: int = maxi(bounds.position.x, floori(center_x - half_width))
    var right: int = mini(bounds.position.x + bounds.size.x, ceili(center_x + half_width))
    var weighted_x := 0.0
    var total_weight := 0.0

    # Sample the middle body band, excluding most of the arm swing and feet.
    for y in range(top, bottom, 2):
        for x in range(left, right, 2):
            var alpha: float = image.get_pixel(x, y).a
            if alpha > 0.12:
                weighted_x += (float(x) + 0.5) * alpha
                total_weight += alpha

    if total_weight <= 0.001:
        return center_x
    return weighted_x / total_weight

func _alpha_bounds(image: Image) -> Rect2i:
    # Image.get_used_rect() is native code and avoids a costly GDScript pixel scan.
    return image.get_used_rect()

func _is_outside_world() -> bool:
    return (
        global_position.y < FALL_RECOVERY_HEIGHT
        or absf(global_position.x) > WORLD_HALF_EXTENT + RESPAWN_EDGE_MARGIN
        or absf(global_position.z) > WORLD_HALF_EXTENT + RESPAWN_EDGE_MARGIN
    )

func _recover_to_start() -> void:
    global_position = RESPAWN_POSITION
    reset_physics_interpolation()
    velocity = Vector3.ZERO
    moving = false
    actions["walk"] = false
    actions["run"] = false
    heading_from_steps = 0.0
    heading_steps = 0.0
    heading_target_steps = 0.0
    heading_elapsed = 0.0
    heading_anim_active = false
    face_turn_active = false
    face_turn_blocks_movement = false
    side_turn_active = false
    side_turn_uses_movement_sheet = false
    animation_frame = 0
    animation_accumulator = 0.0
    if sprite != null and not direction_frames.is_empty():
        _update_sprite(false)
    push_warning("Player fell outside the playable area; moved back to the starting point.")

func _physics_process(delta: float) -> void:
    if _is_outside_world():
        _recover_to_start()
    _update_heading_animation(delta)
    _update_turn_animations(delta)
    _update_flashlight_facing_animation(delta)

    var running: bool = bool(actions.get("run", false)) or Input.is_key_pressed(KEY_SHIFT)
    var walking: bool = bool(actions.get("walk", false)) or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
    var movement_requested: bool = (walking or running) and not face_turn_blocks_movement
    var speed: float = run_speed if running else walk_speed
    var movement_angle: float = (heading_steps + (4.0 if facing_backward else 0.0) - 1.0) * PI / 4.0
    var direction := Vector3(sin(movement_angle), 0.0, -cos(movement_angle))

    velocity.x = direction.x * speed if movement_requested else 0.0
    velocity.z = direction.z * speed if movement_requested else 0.0
    if not is_on_floor():
        velocity.y -= 9.8 * delta
    else:
        velocity.y = -0.1
    var was_moving: bool = moving
    move_and_slide()
    # Animate and follow only when the body actually translated. Holding a
    # direction against a wall must not keep the walk cycle running.
    var actual_velocity: Vector3 = get_real_velocity()
    moving = Vector2(actual_velocity.x, actual_velocity.z).length() > 0.10
    if moving:
        if not was_moving or last_animation_running != running or last_animation_front != camera_front:
            animation_frame = 0
            animation_accumulator = 0.0
        var fps: float = RUN_FPS if running else WALK_FPS
        animation_accumulator += delta * fps
        var advance: int = int(animation_accumulator)
        if advance > 0:
            animation_accumulator -= float(advance)
            animation_frame = (animation_frame + advance) % 24
        last_animation_running = running
        last_animation_front = camera_front
    else:
        animation_frame = 0
        animation_accumulator = 0.0

    _update_sprite(running)
    _update_idle_sway(delta)
    _update_flashlight_aim(delta, running)

func _update_idle_sway(delta: float) -> void:
    if sprite == null:
        return
    idle_sway_phase = fposmod(idle_sway_phase + delta * 1.7, TAU)
    var target_strength := 1.0 if not moving and not face_turn_active and not side_turn_active else 0.0
    idle_sway_strength = lerpf(
        idle_sway_strength,
        target_strength,
        1.0 - exp(-delta * 3.2)
    )
    # A restrained breathing-like shift keeps the idle sprite from looking frozen.
    sprite_idle_offset = Vector3(
        sin(idle_sway_phase) * 0.012,
        sin(idle_sway_phase * 2.0 + 0.45) * 0.008,
        0.0
    ) * idle_sway_strength
    sprite.position = sprite_base_position + sprite_idle_offset

func _update_flashlight_aim(delta: float, running: bool) -> void:
    if flashlight == null:
        return

    var target_sway := 0.0
    if moving:
        flashlight_sway_phase = fposmod(
            flashlight_sway_phase + delta * (10.5 if running else 7.2),
            TAU
        )
        target_sway = 0.17 if running else 0.11
    elif flashlight.visible:
        # A slow breathing rhythm keeps the enabled flashlight gently moving
        # even when the character is standing still.
        flashlight_sway_phase = fposmod(
            flashlight_sway_phase + delta * 1.65,
            TAU
        )
        target_sway = 0.045
    else:
        flashlight_sway_phase = fposmod(flashlight_sway_phase + delta * 0.7, TAU)

    flashlight_sway_strength = lerpf(
        flashlight_sway_strength,
        target_sway,
        1.0 - exp(-delta * (8.0 if moving else 3.5))
    )

    var facing_step: float = heading_steps + flashlight_facing_steps
    var facing_angle: float = (facing_step - 1.0) * PI / 4.0
    
    var sway_yaw: float = sin(flashlight_sway_phase) * flashlight_sway_strength
    var sway_pitch: float = cos(flashlight_sway_phase * 2.0) * flashlight_sway_strength * 0.48
    var sway_side: float = sin(flashlight_sway_phase) * flashlight_sway_strength * 0.20
    var body_bob: float = (
        absf(cos(flashlight_sway_phase * 2.0)) * flashlight_sway_strength * 0.22
        if moving else 0.0
    )

    # Resolve the light origin from the sprite's hand-side anchor. Because the
    # sprite is camera-facing, this keeps the source attached to the visible hand
    # instead of placing it at a fixed point on the CharacterBody3D capsule.
    var hand_side: float = -1.0 if sprite.flip_h else 1.0
    var view_right := Vector3.RIGHT
    var view_up := Vector3.UP
    var view_toward_camera := Vector3.BACK
    var active_camera := get_viewport().get_camera_3d()
    if active_camera != null:
        var camera_basis: Basis = active_camera.global_transform.basis.orthonormalized()
        view_right = camera_basis.x.normalized()
        view_up = camera_basis.y.normalized()
        view_toward_camera = camera_basis.z.normalized()
    # The Sprite3D origin is at torso center. The raised camera-up offset puts
    # both spotlight origins at the visible hand height instead of near the feet.
    var hand_offset := (
        view_right * (hand_side * 0.21 + sway_side)
        + view_up * (0.30 + body_bob)
        + view_toward_camera * 0.055
    )
    flashlight.global_position = sprite.global_position + hand_offset
    flashlight.global_rotation = Vector3(-0.92 + sway_pitch, -facing_angle + sway_yaw, 0.0)
    if flashlight_ground_fill != null:
        flashlight_ground_fill.global_position = flashlight.global_position
        flashlight_ground_fill.global_rotation = flashlight.global_rotation

func _update_flashlight_facing_animation(delta: float) -> void:
    if not flashlight_facing_anim_active:
        return
    flashlight_facing_elapsed = minf(
        flashlight_facing_duration,
        flashlight_facing_elapsed + delta
    )
    var t: float = clampf(
        flashlight_facing_elapsed / maxf(flashlight_facing_duration, 0.001),
        0.0,
        1.0
    )
    var eased: float = t * t * (3.0 - 2.0 * t)
    flashlight_facing_steps = lerpf(
        flashlight_facing_from_steps,
        flashlight_facing_target_steps,
        eased
    )
    if flashlight_facing_elapsed >= flashlight_facing_duration:
        flashlight_facing_steps = fposmod(flashlight_facing_target_steps, 8.0)
        flashlight_facing_anim_active = false

func _update_heading_animation(delta: float) -> void:
    if not heading_anim_active:
        return
    heading_elapsed = minf(heading_duration, heading_elapsed + delta)
    var t: float = clampf(heading_elapsed / maxf(heading_duration, 0.001), 0.0, 1.0)
    var eased: float = t * t * (3.0 - 2.0 * t)
    heading_steps = lerpf(heading_from_steps, heading_target_steps, eased)
    if heading_elapsed >= heading_duration:
        heading_steps = heading_target_steps
        heading_anim_active = false

func _update_turn_animations(delta: float) -> void:
    if face_turn_active:
        face_turn_elapsed = minf(face_turn_duration, face_turn_elapsed + delta)
        if face_turn_elapsed >= face_turn_duration:
            face_turn_active = false
            face_turn_blocks_movement = false

    if side_turn_active:
        side_turn_elapsed = minf(side_turn_duration, side_turn_elapsed + delta)
        if side_turn_elapsed >= side_turn_duration:
            side_turn_active = false
            side_turn_uses_movement_sheet = false

func _update_sprite(running: bool) -> void:
    if face_turn_active and not turn_frames.is_empty():
        var face_t: float = clampf(face_turn_elapsed / face_turn_duration, 0.0, 1.0)
        face_t = face_t * face_t * (3.0 - 2.0 * face_t)
        var frame_position: float = lerpf(face_turn_from_frame, face_turn_to_frame, face_t)
        _set_frame(turn_frames, roundi(frame_position), face_turn_mirror)
        return

    if side_turn_active:
        var turn_t: float = clampf(side_turn_elapsed / side_turn_duration, 0.0, 1.0)
        if side_turn_uses_movement_sheet:
            var movement_turn_frames: Array = _get_movement_turn_frames()
            if not movement_turn_frames.is_empty():
                _set_frame(movement_turn_frames, mini(2, roundi(turn_t * 2.0)), side_turn_direction < 0)
                return

        # Match the legacy renderer: one smooth swing from the starting view
        # to the intermediate pose and back. A 180-degree button turn changes
        # the heading by four steps but does not repeat this pose four times.
        var cycle_position: float = minf(float(side_turn_cycles) - 0.0001, turn_t * float(side_turn_cycles))
        var cycle_progress: float = cycle_position - floor(cycle_position)
        var phase: float = cycle_progress * 2.0 if cycle_progress < 0.5 else (1.0 - cycle_progress) * 2.0
        var start_frame: float = 11.0 if side_turn_uses_front_sheet else 0.0
        var middle_frame: float = 9.0 if side_turn_uses_front_sheet else 2.0
        var stationary_frame: int = roundi(lerpf(start_frame, middle_frame, phase))
        _set_frame(turn_frames, stationary_frame, side_turn_direction < 0)
        return

    if moving:
        var movement_frames: Array
        if camera_front:
            movement_frames = run_toward_frames if running else walk_toward_frames
        else:
            movement_frames = run_away_frames if running else walk_away_frames
        if not movement_frames.is_empty():
            _set_frame(movement_frames, animation_frame)
            return

        if not direction_frames.is_empty():
            var direction_step: int = roundi(heading_steps + (4.0 if facing_backward else 0.0) - camera_yaw_steps)
            var direction_row: int = floori(float(animation_frame) / 6.0)
            _set_frame(direction_frames, direction_row * 8 + posmod(direction_step, 8))
            return

    # The previous version rendered a walking direction while the character
    # was idle. The original app used the first/last pose of the 180-degree
    # turn atlas for the two idle views.
    if not turn_frames.is_empty():
        _set_frame(turn_frames, 11 if camera_front else 0)
        return

    if not direction_frames.is_empty():
        var relative_direction: int = roundi(heading_steps + (4.0 if facing_backward else 0.0) - camera_yaw_steps)
        _set_frame(direction_frames, posmod(relative_direction, 8))

func _get_movement_turn_frames() -> Array:
    if side_turn_uses_front_sheet:
        return run_turn_front_frames if side_turn_uses_run_sheet else walk_turn_front_frames
    return run_turn_frames if side_turn_uses_run_sheet else walk_turn_frames

func _set_frame(frames: Array, index: int, mirror: bool = false) -> void:
    if frames.is_empty():
        return
    var frame: Dictionary = frames[posmod(index, frames.size())]
    var frame_height: float = float(frame.get("height", 1.0))
    var frame_width: float = float(frame.get("width", 1.0))
    var reference_height: float = float(frame.get("reference_height", frame_height))
    var pixel_size: float = SPRITE_HEIGHT / maxf(1.0, reference_height)

    sprite.texture = frame.get("texture") as Texture2D
    sprite.pixel_size = pixel_size
    sprite_base_position = Vector3(0.0, frame_height * pixel_size * 0.5, 0.0)
    sprite.position = sprite_base_position + sprite_idle_offset
    sprite.offset = Vector2(frame_width * 0.5 - float(frame.get("anchor_x", frame_width * 0.5)), 0.0)
    sprite.flip_h = mirror

func set_action(action: String, pressed: bool) -> void:
    if actions.has(action):
        actions[action] = pressed

func rotate_heading(amount: float, visual_direction: int = 0) -> void:
    if face_turn_blocks_movement:
        return

    heading_from_steps = heading_steps
    heading_target_steps += amount
    heading_elapsed = 0.0
    var requested_steps: float = absf(heading_target_steps - heading_steps)
    heading_duration = ROTATION_BASE_TIME + ROTATION_EXTRA_STEP_TIME * maxf(0.0, requested_steps - 1.0)
    heading_anim_active = true

    var animation_direction: int = visual_direction
    if animation_direction == 0:
        animation_direction = 1 if amount >= 0.0 else -1
    side_turn_direction = animation_direction
    last_turn_direction = animation_direction
    _begin_side_turn(absf(amount) > 1.0)

func turn_around(amount: float) -> void:
    if face_turn_blocks_movement:
        return
    heading_from_steps = heading_steps
    heading_target_steps += amount
    heading_elapsed = 0.0
    var requested_steps: float = absf(heading_target_steps - heading_steps)
    heading_duration = ROTATION_BASE_TIME + ROTATION_EXTRA_STEP_TIME * maxf(0.0, requested_steps - 1.0)
    heading_anim_active = true

    side_turn_direction = 1 if amount >= 0.0 else -1
    # Preserve the user's last explicit 45-degree turn direction.
    _begin_side_turn(true)

func _begin_side_turn(long_turn: bool) -> void:
    side_turn_elapsed = 0.0
    side_turn_cycles = 1
    side_turn_uses_front_sheet = camera_front
    side_turn_uses_run_sheet = bool(actions.get("run", false)) or Input.is_key_pressed(KEY_SHIFT)
    var is_moving: bool = bool(actions.get("walk", false)) or bool(actions.get("run", false))
    var movement_frames: Array = _get_movement_turn_frames()
    side_turn_uses_movement_sheet = is_moving and not movement_frames.is_empty()
    if long_turn:
        side_turn_duration = heading_duration
    elif side_turn_uses_movement_sheet:
        side_turn_duration = 0.34 if side_turn_uses_run_sheet else 0.38
    else:
        side_turn_duration = 0.38
    side_turn_active = not turn_frames.is_empty() or side_turn_uses_movement_sheet

func toggle_facing_direction() -> void:
    var current_frame: float = 11.0 if camera_front else 0.0
    if face_turn_active:
        var progress: float = clampf(face_turn_elapsed / face_turn_duration, 0.0, 1.0)
        progress = progress * progress * (3.0 - 2.0 * progress)
        current_frame = lerpf(face_turn_from_frame, face_turn_to_frame, progress)

    facing_backward = not facing_backward
    camera_front = not camera_front
    flashlight_facing_from_steps = flashlight_facing_steps
    flashlight_facing_target_steps = flashlight_facing_from_steps + 4.0
    flashlight_facing_elapsed = 0.0
    flashlight_facing_anim_active = true
    face_turn_from_frame = current_frame
    face_turn_to_frame = 11.0 if camera_front else 0.0
    # Mirror the exit animation so release keeps the same clockwise visual turn.
    face_turn_mirror = not facing_backward
    face_turn_elapsed = 0.0
    face_turn_active = absf(face_turn_to_frame - face_turn_from_frame) > 0.25 and not turn_frames.is_empty()
    face_turn_blocks_movement = face_turn_active
    side_turn_active = false
    side_turn_uses_movement_sheet = false

func set_camera_yaw_steps(value: float) -> void:
    camera_yaw_steps = value

func set_world_illumination(daylight: float) -> void:
    _world_day_amount = clampf(daylight, 0.0, 1.0)
    if sprite == null:
        _update_shadow_proxy_visibility()
        return
    var day_amount: float = smoothstep(0.0, 0.78, _world_day_amount)
    # Sprite3D receives real 3D lighting (including building and local-light
    # shadows). The cool night tint changes albedo, not the lighting response.
    sprite.modulate = Color("#596780").lerp(Color.WHITE, day_amount)
    _update_shadow_proxy_visibility()


func _update_shadow_proxy_visibility() -> void:
    if shadow_proxy == null:
        return
    var daylight_source_active := _world_day_amount > 0.025
    var nearby_world_light_active := (
        local_light_fill != null
        and local_light_fill.visible
        and local_light_fill.light_energy > 0.015
    )
    var flashlight_active := flashlight != null and flashlight.visible
    shadow_proxy.visible = daylight_source_active or nearby_world_light_active or flashlight_active


func set_local_light(color: Color, energy: float) -> void:
    if local_light_fill == null:
        return
    local_light_fill.light_color = color
    local_light_fill.light_energy = clampf(energy, 0.0, 1.8)
    local_light_fill.visible = local_light_fill.light_energy > 0.015
    _update_shadow_proxy_visibility()


func set_flashlight(enabled: bool) -> void:
    if flashlight:
        flashlight.visible = enabled
        flashlight.shadow_enabled = enabled
    if flashlight_ground_fill:
        flashlight_ground_fill.visible = enabled
    _update_shadow_proxy_visibility()
