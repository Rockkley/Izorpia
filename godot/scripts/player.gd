extends CharacterBody3D

@export var walk_speed := 2.05
@export var run_speed := 4.25
const SPRITE_HEIGHT := 1.85
const WALK_FPS := 24.0
const RUN_FPS := 30.0

var actions := {"walk": false, "run": false}
var heading_steps := 0.0
var heading_target_steps := 0.0
var camera_yaw_steps := 0.0
var facing_backward := false
var camera_front := false
var animation_frame := 0
var animation_accumulator := 0.0
var moving := false
var flashlight: SpotLight3D
var sprite: Sprite3D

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
var turn_back_walk_frames: Array = []
var turn_back_run_frames: Array = []
var turn_forward_walk_frames: Array = []
var turn_forward_run_frames: Array = []

var face_turn_active := false
var face_turn_elapsed := 0.0
var face_turn_duration := 0.48
var face_turn_frames: Array = []
var side_turn_active := false
var side_turn_elapsed := 0.0
var side_turn_duration := 0.38
var side_turn_direction := 1
var side_turn_cycles := 1
var turn_around_active := false
var last_turn_direction := 1

func _ready() -> void:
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
    sprite.shaded = true
    sprite.centered = true
    sprite.position.y = SPRITE_HEIGHT * 0.5
    add_child(sprite)

    _load_original_sheets()

    flashlight = SpotLight3D.new()
    flashlight.position = Vector3(0, 1.35, 0.28)
    flashlight.rotation = Vector3(-0.18, PI, 0)
    flashlight.light_energy = 3.0
    flashlight.spot_range = 13.0
    flashlight.spot_angle = 34.0
    flashlight.visible = false
    add_child(flashlight)
    _set_frame(direction_frames, 0)

func _load_original_sheets() -> void:
    direction_frames = _load_sheet("res://assets/characters/human_iso_walk_8dir.png", 8, 4)
    walk_away_frames = _load_sheet("res://assets/characters/walk_away_24.png", 6, 4)
    walk_toward_frames = _load_sheet("res://assets/characters/walk_toward_24.png", 6, 4)
    run_away_frames = _load_sheet("res://assets/characters/run_away_24.png", 6, 4)
    run_toward_frames = _load_sheet("res://assets/characters/run_toward_24.png", 6, 4)
    turn_frames = _load_sheet("res://assets/characters/turn_180_12.png", 4, 3)
    walk_turn_frames = _load_sheet("res://assets/characters/turn_walk_12.png", 4, 3)
    run_turn_frames = _load_sheet("res://assets/characters/turn_run_12.png", 4, 3)
    walk_turn_front_frames = _load_sheet("res://assets/characters/turn_walk_toward_12.png", 4, 3)
    run_turn_front_frames = _load_sheet("res://assets/characters/turn_run_toward_12.png", 4, 3)
    turn_back_walk_frames = _load_sheet("res://assets/characters/turn_back_walk_12.png", 4, 3)
    turn_back_run_frames = _load_sheet("res://assets/characters/turn_back_run_12.png", 4, 3)
    turn_forward_walk_frames = _load_sheet("res://assets/characters/turn_forward_walk_12.png", 4, 3)
    turn_forward_run_frames = _load_sheet("res://assets/characters/turn_forward_run_12_alpha.png", 4, 3)

func _load_sheet(path: String, columns: int, rows: int) -> Array:
    var result: Array = []
    var texture := load(path) as Texture2D
    if texture == null:
        push_error("Missing original sprite sheet: " + path)
        return result
    var image := texture.get_image()
    var width := image.get_width()
    var height := image.get_height()
    for row in range(rows):
        var top := roundi(float(row * height) / float(rows))
        var bottom := roundi(float((row + 1) * height) / float(rows))
        for column in range(columns):
            var left := roundi(float(column * width) / float(columns))
            var right := roundi(float((column + 1) * width) / float(columns))
            var cell := image.get_region(Rect2i(left, top, right - left, bottom - top))
            var used := _alpha_bounds(cell)
            if used.size.x <= 0 or used.size.y <= 0:
                used = Rect2i(0, 0, cell.get_width(), cell.get_height())
            var cropped := cell.get_region(used)
            var frame_texture := ImageTexture.create_from_image(cropped)
            result.append({"texture": frame_texture, "height": cropped.get_height()})
    return result

func _alpha_bounds(image: Image) -> Rect2i:
    var min_x := image.get_width()
    var min_y := image.get_height()
    var max_x := -1
    var max_y := -1
    for y in range(image.get_height()):
        for x in range(image.get_width()):
            if image.get_pixel(x, y).a > 0.095:
                min_x = mini(min_x, x)
                min_y = mini(min_y, y)
                max_x = maxi(max_x, x)
                max_y = maxi(max_y, y)
    if max_x < min_x or max_y < min_y:
        return Rect2i(0, 0, 0, 0)
    return Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1)

func _physics_process(delta: float) -> void:
    var running := bool(actions.get("run", false)) or Input.is_key_pressed(KEY_SHIFT)
    var walking := bool(actions.get("walk", false)) or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
    var move_requested := walking or running
    heading_steps = lerp_angle(heading_steps * PI / 4.0, heading_target_steps * PI / 4.0,
        1.0 - exp(-12.0 * delta)) * 4.0 / PI

    var speed := run_speed if running else walk_speed
    var angle := (heading_steps + (4.0 if facing_backward else 0.0) - 1.0) * PI / 4.0
    var direction := Vector3(sin(angle), 0.0, -cos(angle))
    velocity.x = direction.x * (speed if move_requested else 0.0)
    velocity.z = direction.z * (speed if move_requested else 0.0)
    if not is_on_floor():
        velocity.y -= 9.8 * delta
    else:
        velocity.y = -0.1
    move_and_slide()

    moving = Vector2(velocity.x, velocity.z).length() > 0.10
    if moving:
        var fps := RUN_FPS if running else WALK_FPS
        animation_accumulator += delta * fps
        var advance := int(animation_accumulator)
        if advance > 0:
            animation_accumulator -= float(advance)
            animation_frame = (animation_frame + advance) % 24
    else:
        animation_frame = 0
        animation_accumulator = 0.0

    if face_turn_active:
        face_turn_elapsed = minf(face_turn_duration, face_turn_elapsed + delta)
        if face_turn_elapsed >= face_turn_duration:
            face_turn_active = false
    if side_turn_active:
        side_turn_elapsed = minf(side_turn_duration, side_turn_elapsed + delta)
        if side_turn_elapsed >= side_turn_duration:
            side_turn_active = false
            turn_around_active = false

    _update_sprite(running)

func _update_sprite(running: bool) -> void:
    if face_turn_active and not face_turn_frames.is_empty():
        var t := clampf(face_turn_elapsed / face_turn_duration, 0.0, 1.0)
        _set_frame(face_turn_frames, roundi(t * float(face_turn_frames.size() - 1)))
        return

    if side_turn_active:
        var t := clampf(side_turn_elapsed / side_turn_duration, 0.0, 1.0)
        if turn_around_active:
            var cycle_position := minf(3.999, t * 4.0)
            var cycle_progress := cycle_position - floor(cycle_position)
            var phase := cycle_progress * 2.0 if cycle_progress < 0.5 else (1.0 - cycle_progress) * 2.0
            var start_frame := 11.0 if camera_front else 0.0
            var middle_frame := 9.0 if camera_front else 2.0
            _set_frame(turn_frames, roundi(lerpf(start_frame, middle_frame, phase)))
        elif moving:
            var frames := run_turn_front_frames if camera_front and running else walk_turn_front_frames if camera_front else run_turn_frames if running else walk_turn_frames
            _set_frame(frames, mini(2, roundi(t * 2.0)), side_turn_direction < 0)
        else:
            var start := 11.0 if camera_front else 0.0
            var middle := 9.0 if camera_front else 2.0
            var phase := t * 2.0 if t < 0.5 else (1.0 - t) * 2.0
            _set_frame(turn_frames, roundi(lerpf(start, middle, phase)), side_turn_direction < 0)
        return

    if moving:
        var frames := run_toward_frames if camera_front and running else walk_toward_frames if camera_front else run_away_frames if running else walk_away_frames
        _set_frame(frames, animation_frame)
    else:
        var relative := roundi(heading_steps + (4.0 if facing_backward else 0.0) - camera_yaw_steps)
        var column := posmod(relative, 8)
        _set_frame(direction_frames, column)

func _set_frame(frames: Array, index: int, mirror := false) -> void:
    if frames.is_empty():
        return
    var frame: Dictionary = frames[posmod(index, frames.size())]
    sprite.texture = frame.texture
    var frame_height: float = float(frame.height)
    sprite.pixel_size = SPRITE_HEIGHT / maxf(1.0, frame_height)
    sprite.position.y = SPRITE_HEIGHT * 0.5
    sprite.flip_h = mirror

func set_action(action: String, pressed: bool) -> void:
    if actions.has(action):
        actions[action] = pressed

func rotate_heading(amount: float, around := false) -> void:
    heading_target_steps += amount
    side_turn_direction = 1 if amount >= 0.0 else -1
    last_turn_direction = side_turn_direction
    side_turn_elapsed = 0.0
    side_turn_duration = 0.36 + 0.05 * maxf(0.0, absf(amount) - 1.0)
    side_turn_active = true
    turn_around_active = around
    side_turn_cycles = 1

func turn_around(amount: float) -> void:
    heading_target_steps += amount
    side_turn_direction = 1 if amount >= 0.0 else -1
    last_turn_direction = side_turn_direction
    side_turn_elapsed = 0.0
    side_turn_duration = 0.56
    side_turn_active = true
    turn_around_active = true

func toggle_facing_direction() -> void:
    facing_backward = not facing_backward
    camera_front = not camera_front
    var use_run := bool(actions.get("run", false))
    if camera_front:
        face_turn_frames = turn_back_run_frames if use_run else turn_back_walk_frames
    else:
        face_turn_frames = turn_forward_run_frames if use_run else turn_forward_walk_frames
    face_turn_elapsed = 0.0
    face_turn_active = not face_turn_frames.is_empty()
    side_turn_active = false
    turn_around_active = false

func set_camera_yaw_steps(value: float) -> void:
    camera_yaw_steps = value

func set_flashlight(enabled: bool) -> void:
    if flashlight:
        flashlight.visible = enabled
