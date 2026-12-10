extends CharacterBody3D

@export var walk_speed := 4.2
@export var run_speed := 7.0
var camera_yaw := 0.0
var heading := 0.0
var actions := {"forward": false, "back": false, "run": false}
var animation_time := 0.0
var flashlight: SpotLight3D
var torso: MeshInstance3D
var head: MeshInstance3D
var left_arm: Node3D
var right_arm: Node3D
var left_leg: Node3D
var right_leg: Node3D

func _ready() -> void:
    var collider := CollisionShape3D.new()
    var capsule := CapsuleShape3D.new()
    capsule.radius = 0.34
    capsule.height = 1.75
    collider.shape = capsule
    collider.position.y = 0.9
    add_child(collider)
    _build_character()

func _physics_process(delta: float) -> void:
    var forward: bool = bool(actions.get("forward", false)) or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
    var backward: bool = bool(actions.get("back", false)) or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
    var running: bool = bool(actions.get("run", false)) or Input.is_key_pressed(KEY_SHIFT)
    var turn := Input.get_axis("ui_left", "ui_right")
    heading += turn * delta * 2.0
    var move_axis := float(forward) - float(backward)
    var direction := Vector3(sin(camera_yaw), 0, cos(camera_yaw))
    velocity.x = direction.x * move_axis * (run_speed if running else walk_speed)
    velocity.z = direction.z * move_axis * (run_speed if running else walk_speed)
    if not is_on_floor():
        velocity.y -= 9.8 * delta
    else:
        velocity.y = -0.1
    move_and_slide()
    if absf(move_axis) > 0.01:
        var target_heading := atan2(velocity.x, velocity.z)
        rotation.y = lerp_angle(rotation.y, target_heading, 1.0 - exp(-12.0 * delta))
    animation_time += delta * (9.0 if running else 6.0) if absf(move_axis) > 0.01 else delta * 1.2
    _animate(absf(move_axis) > 0.01, running)

func set_action(action: String, pressed: bool) -> void:
    if actions.has(action):
        actions[action] = pressed

func rotate_heading(amount: float) -> void:
    heading += amount
    rotation.y += amount

func set_flashlight(enabled: bool) -> void:
    if flashlight:
        flashlight.visible = enabled

func _build_character() -> void:
    var skin := _material(Color("#d8a47e"))
    var shirt := _material(Color("#334b58"))
    var pants := _material(Color("#30363b"))
    var shoes := _material(Color("#242321"))
    var body_mesh := CapsuleMesh.new()
    body_mesh.radius = 0.32
    body_mesh.height = 0.92
    torso = MeshInstance3D.new()
    torso.mesh = body_mesh
    torso.position.y = 1.05
    torso.material_override = shirt
    add_child(torso)
    var head_mesh := SphereMesh.new()
    head_mesh.radius = 0.22
    head_mesh.height = 0.44
    head = MeshInstance3D.new()
    head.mesh = head_mesh
    head.position.y = 1.72
    head.material_override = skin
    add_child(head)
    left_arm = _limb(Vector3(-0.39, 1.12, 0), 0.15, 0.74, skin, shirt)
    right_arm = _limb(Vector3(0.39, 1.12, 0), 0.15, 0.74, skin, shirt)
    left_leg = _limb(Vector3(-0.17, 0.52, 0), 0.19, 0.75, pants, pants)
    right_leg = _limb(Vector3(0.17, 0.52, 0), 0.19, 0.75, pants, pants)
    flashlight = SpotLight3D.new()
    flashlight.position = Vector3(0, 1.4, 0.35)
    flashlight.rotation = Vector3(-0.18, PI, 0)
    flashlight.light_energy = 3.0
    flashlight.spot_range = 13.0
    flashlight.spot_angle = 34.0
    flashlight.visible = false
    add_child(flashlight)

func _limb(pos: Vector3, radius: float, length: float, lower_mat: Material, upper_mat: Material) -> Node3D:
    var pivot := Node3D.new()
    pivot.position = pos
    add_child(pivot)
    var mesh := CapsuleMesh.new()
    mesh.radius = radius
    mesh.height = length
    var instance := MeshInstance3D.new()
    instance.mesh = mesh
    instance.position.y = -length * 0.43
    instance.material_override = upper_mat
    pivot.add_child(instance)
    return pivot

func _animate(moving: bool, running: bool) -> void:
    var amplitude := 0.0
    if moving:
        amplitude = 0.72 if running else 0.48
    var swing := sin(animation_time) * amplitude
    left_arm.rotation.x = swing
    right_arm.rotation.x = -swing
    left_leg.rotation.x = -swing
    right_leg.rotation.x = swing
    torso.position.y = 1.05 + (absf(sin(animation_time * 2.0)) * 0.045 if moving else 0.0)
    head.position.y = 1.72 + (absf(sin(animation_time * 2.0)) * 0.025 if moving else 0.0)

func _material(color: Color) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = 0.82
    return material
