extends Node3D

const HOUSE_DATA := [
    Vector4(-10.0, -8.0, 4.8, 4.2), Vector4(-4.2, -8.0, 3.7, 4.0),
    Vector4(4.2, -8.0, 4.5, 4.1), Vector4(10.0, -8.0, 3.8, 5.0),
    Vector4(-10.0, 8.0, 4.2, 5.1), Vector4(-4.2, 8.0, 4.7, 3.8),
    Vector4(4.2, 8.0, 3.7, 4.6), Vector4(10.0, 8.0, 4.9, 4.1),
    Vector4(-15.0, 0.0, 4.9, 4.3), Vector4(15.0, 0.0, 3.9, 5.1),
    Vector4(-10.0, -16.0, 3.5, 4.5), Vector4(10.0, 16.0, 4.6, 3.7)
]
const WALL_COLORS := [Color("#b59b76"), Color("#bba482"), Color("#a2977b"), Color("#c1b197")]
const ROOF_COLORS := [Color("#713f32"), Color("#4e5b60"), Color("#8a5038"), Color("#555348")]
const CAMERA_OFFSET := Vector3(16.0, 19.0, 16.0)

var player: Variant
var camera: Camera3D
var sun: DirectionalLight3D
var lamps: Array[OmniLight3D] = []
var camera_yaw := 0.0
var world_time := 9.0
var flashlight_on := false

func _ready() -> void:
    player = get_node("Player")
    _make_environment()
    _make_terrain()
    _make_village()
    _make_trees()
    _make_lamps()
    _make_camera()
    var hud: CanvasLayer = (load("res://scripts/hud.gd") as Script).new()
    hud.name = "HUD"
    add_child(hud)
    hud.setup(player, self)

func _process(delta: float) -> void:
    world_time = fmod(world_time + delta * 0.025, 24.0)
    _update_sun()
    _update_camera(delta)
    player.camera_yaw = camera_yaw

func rotate_view(direction: int) -> void:
    var angle := float(direction) * PI / 4.0
    camera_yaw += angle
    player.rotate_heading(angle)

func turn_around() -> void:
    camera_yaw += PI
    player.rotate_heading(PI)

func toggle_flashlight() -> void:
    flashlight_on = not flashlight_on
    player.set_flashlight(flashlight_on)

func _make_environment() -> void:
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    var sky := Sky.new()
    var sky_mat := ProceduralSkyMaterial.new()
    sky_mat.sky_top_color = Color("#35506b")
    sky_mat.sky_horizon_color = Color("#e1b58b")
    sky_mat.ground_bottom_color = Color("#20251e")
    sky_mat.ground_horizon_color = Color("#82745f")
    sky.sky_material = sky_mat
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.ambient_light_energy = 0.65
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.tonemap_exposure = 1.0
    env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
    var we := WorldEnvironment.new()
    we.environment = env
    add_child(we)

    sun = DirectionalLight3D.new()
    sun.name = "Sun"
    sun.shadow_enabled = true
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
    sun.directional_shadow_max_distance = 65.0
    sun.light_energy = 1.3
    sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
    add_child(sun)

func _make_terrain() -> void:
    var grass := _mat(Color("#536f42"), 1.0)
    _box(self, Vector3(0, -0.22, 0), Vector3(90, 0.4, 90), grass, "Ground")
    var ground_body := StaticBody3D.new()
    ground_body.position.y = -0.22
    var ground_shape := CollisionShape3D.new()
    var ground_box := BoxShape3D.new()
    ground_box.size = Vector3(90, 0.4, 90)
    ground_shape.shape = ground_box
    ground_body.add_child(ground_shape)
    add_child(ground_body)
    var road := _mat(Color("#77746a"), 0.96)
    _box(self, Vector3(0, 0.005, 0), Vector3(7.0, 0.04, 62.0), road, "MainRoad")
    _box(self, Vector3(0, 0.01, 0), Vector3(42.0, 0.045, 5.6), road, "CrossRoad")
    var verge := _mat(Color("#8c8a7b"), 1.0)
    _box(self, Vector3(-4.0, 0.015, 0), Vector3(0.25, 0.06, 62), verge)
    _box(self, Vector3(4.0, 0.015, 0), Vector3(0.25, 0.06, 62), verge)
    _box(self, Vector3(0, 0.02, -3.0), Vector3(42, 0.06, 0.22), verge)
    _box(self, Vector3(0, 0.02, 3.0), Vector3(42, 0.06, 0.22), verge)

func _make_village() -> void:
    for i in HOUSE_DATA.size():
        var data: Vector4 = HOUSE_DATA[i]
        var house := Node3D.new()
        house.name = "House_%02d" % i
        house.position = Vector3(data.x, 0, data.y)
        house.rotation.y = [0.02, -0.06, 0.15, -0.03, -0.16, 0.04, -0.20, 0.08, 0.24, -0.18, -0.08, 0.19][i]
        add_child(house)
        _build_house(house, data.z, data.w, [1.55, 1.25, 1.42, 1.7][i % 4], i)

func _build_house(root: Node3D, width: float, depth: float, height: float, index: int) -> void:
    var wall := _mat(WALL_COLORS[index % WALL_COLORS.size()], 0.9)
    var roof := _mat(ROOF_COLORS[index % ROOF_COLORS.size()], 0.82)
    var trim := _mat(Color("#594b3d"), 0.9)
    _box(root, Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall, "Walls")
    var collision_body := StaticBody3D.new()
    collision_body.name = "BuildingCollision"
    root.add_child(collision_body)
    var collision_shape := CollisionShape3D.new()
    var building_box := BoxShape3D.new()
    building_box.size = Vector3(width, height, depth)
    collision_shape.shape = building_box
    collision_shape.position.y = height * 0.5
    collision_body.add_child(collision_shape)
    _box(root, Vector3(0, 0.08, 0), Vector3(width + 0.18, 0.16, depth + 0.18), trim, "Foundation")
    var panel_w := width * 0.61
    var slope := 0.58
    var roof_y := height + width * 0.14
    var left := _box(root, Vector3(-width * 0.235, roof_y, 0), Vector3(panel_w, 0.18, depth + 0.55), roof, "RoofLeft")
    left.rotation.z = -slope
    var right := _box(root, Vector3(width * 0.235, roof_y, 0), Vector3(panel_w, 0.18, depth + 0.55), roof, "RoofRight")
    right.rotation.z = slope
    var door_mat := _mat(Color("#49372b"), 0.8)
    _box(root, Vector3(0, 0.62, -depth * 0.5 - 0.025), Vector3(0.72, 1.18, 0.08), door_mat, "Door")
    var glass := _mat(Color("#7fa6a5"), 0.2, 0.25)
    glass.emission_enabled = true
    glass.emission = Color("#243f48")
    for side in [-1.0, 1.0]:
        _box(root, Vector3(side * width * 0.27, height * 0.62, -depth * 0.5 - 0.035),
            Vector3(0.78, 0.62, 0.06), glass, "Window")
        _box(root, Vector3(side * width * 0.27, height * 0.62, depth * 0.5 + 0.035),
            Vector3(0.78, 0.62, 0.06), glass, "WindowBack")
    var chimney := _mat(Color("#76695c"), 1.0)
    _box(root, Vector3(width * 0.28, height + width * 0.28, depth * 0.2),
        Vector3(0.38, 0.9, 0.42), chimney, "Chimney")

func _make_trees() -> void:
    var trunk_mat := _mat(Color("#604630"), 1.0)
    var leaf_mats := [_mat(Color("#34583a"), 1.0), _mat(Color("#496e43"), 1.0), _mat(Color("#627b48"), 1.0)]
    var positions := [Vector2(-7,-18), Vector2(7,-18), Vector2(-18,-8), Vector2(18,8),
        Vector2(-17,12), Vector2(17,-13), Vector2(-7,19), Vector2(7,19),
        Vector2(-21,0), Vector2(21,0), Vector2(-13,-20), Vector2(14,20)]
    for i in positions.size():
        var p: Vector2 = positions[i]
        var tree := Node3D.new()
        tree.position = Vector3(p.x, 0, p.y)
        add_child(tree)
        var trunk := CylinderMesh.new()
        trunk.top_radius = 0.12
        trunk.bottom_radius = 0.19
        trunk.height = 1.8
        _mesh(tree, trunk, Vector3(0, 0.9, 0), trunk_mat, "Trunk")
        var crown := SphereMesh.new()
        crown.radius = 1.0
        crown.height = 2.0
        var crown_node := _mesh(tree, crown, Vector3(0, 2.05, 0), leaf_mats[i % 3], "Crown")
        crown_node.scale = Vector3(1.0, 1.1, 0.95)
        var crown2 := _mesh(tree, crown, Vector3(0.55, 2.35, 0.2), leaf_mats[(i+1) % 3], "CrownDetail")
        crown2.scale = Vector3(0.65, 0.7, 0.7)

func _make_lamps() -> void:
    var metal := _mat(Color("#333b3a"), 0.45, 0.7)
    var glow := _mat(Color("#ffe0a0"), 0.25)
    glow.emission_enabled = true
    glow.emission = Color("#ffbf70")
    var coords := [Vector2(-2.8,0), Vector2(2.8,0), Vector2(0,-3.0), Vector2(0,3.0),
        Vector2(-6.1,-13), Vector2(6.1,-13), Vector2(-6.1,13), Vector2(6.1,13)]
    for i in coords.size():
        var p: Vector2 = coords[i]
        var post := Node3D.new()
        post.position = Vector3(p.x, 0, p.y)
        add_child(post)
        var pole := CylinderMesh.new()
        pole.top_radius = 0.045
        pole.bottom_radius = 0.075
        pole.height = 2.45
        _mesh(post, pole, Vector3(0, 1.22, 0), metal, "Pole")
        var bulb := SphereMesh.new()
        bulb.radius = 0.18
        bulb.height = 0.36
        _mesh(post, bulb, Vector3(0, 2.48, 0), glow, "Bulb")
        var light := OmniLight3D.new()
        light.position.y = 2.45
        light.light_color = Color("#ffd19a")
        light.light_energy = 1.4
        light.omni_range = 8.5
        light.shadow_enabled = i < 2
        post.add_child(light)
        lamps.append(light)

func _make_camera() -> void:
    camera = Camera3D.new()
    camera.name = "WorldCamera"
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = 27.0
    camera.near = 0.1
    camera.far = 120.0
    add_child(camera)
    camera.current = true
    _update_camera(1.0)

func _update_camera(delta: float) -> void:
    if camera == null or player == null:
        return
    var offset := CAMERA_OFFSET.rotated(Vector3.UP, camera_yaw)
    var target: Vector3 = player.global_position + Vector3(0, 0.8, 0)
    camera.global_position = camera.global_position.lerp(target + offset, 1.0 - exp(-5.5 * delta))
    camera.look_at(target, Vector3.UP)

func _update_sun() -> void:
    var angle := (world_time - 6.0) / 24.0 * TAU
    var elevation := sin(angle)
    sun.rotation_degrees = Vector3(-65.0 * elevation, -35.0 + cos(angle) * 70.0, 0)
    sun.light_energy = lerpf(0.12, 1.35, clampf(elevation * 0.75 + 0.35, 0.08, 1.0))
    sun.shadow_enabled = elevation > -0.15

func _box(parent: Node3D, pos: Vector3, size: Vector3, material: Material, node_name := "Box") -> MeshInstance3D:
    var mesh := BoxMesh.new()
    mesh.size = size
    return _mesh(parent, mesh, pos, material, node_name)

func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, node_name: String) -> MeshInstance3D:
    var instance := MeshInstance3D.new()
    instance.name = node_name
    instance.mesh = mesh
    instance.position = pos
    instance.material_override = material
    instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    parent.add_child(instance)
    return instance

func _mat(color: Color, roughness := 0.9, metallic := 0.0) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = roughness
    material.metallic = metallic
    return material
