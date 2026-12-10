class_name WorldController
extends Node3D

const CITY_LIMIT := 66.0
const LOT_CENTERS := [-51.0, -18.0, 18.0, 51.0]
const WALL_COLORS := [Color("#b59b76"), Color("#bba482"), Color("#a2977b"), Color("#c1b197")]
const ROOF_COLORS := [Color("#713f32"), Color("#4e5b60"), Color("#8a5038"), Color("#555348")]
# Match the old renderer's lower camera elevation while reducing physical distance.
const CAMERA_OFFSET := Vector3(10.18, 10.4, 10.18)
const CAMERA_SIZE := 12.0
const CAMERA_FOLLOW_TIME := 0.14
const STATIC_CHUNK_SIZE := 36.0
const ROTATION_BASE_TIME := 0.36
const ROTATION_EXTRA_STEP_TIME := 0.05

var player: PlayerController
var camera: Camera3D
var sun: DirectionalLight3D
var lamps: Array[OmniLight3D] = []
var camera_yaw := 0.0
var camera_yaw_steps := 0.0
var camera_yaw_from_steps := 0.0
var camera_yaw_target_steps := 0.0
var camera_yaw_elapsed := 0.0
var camera_yaw_duration := ROTATION_BASE_TIME
var camera_yaw_delay_remaining := 0.0
var camera_yaw_animating := false
var last_turn_direction := 1
var camera_anchor_offset := 0.0
var camera_idle_time := 0.0
var world_time := 9.0
var flashlight_on := false

# Static environment meshes are combined into material- and location-based
# batches after generation, limiting draw calls without losing coarse culling.
var _static_mesh_instances: Array[MeshInstance3D] = []
var _material_cache: Dictionary = {}

func _ready() -> void:
    player = get_node("Player")
    _make_environment()
    _make_terrain()
    _make_village()
    _make_trees()
    _make_lamps()
    _combine_static_geometry()
    _make_camera()
    var hud: CanvasLayer = (load("res://scripts/hud.gd") as Script).new()
    hud.name = "HUD"
    add_child(hud)
    hud.setup(player, self)

func _process(delta: float) -> void:
    world_time = fmod(world_time + delta * 0.025, 24.0)
    _update_sun()
    _update_camera_rotation(delta)
    camera_yaw = camera_yaw_steps * PI / 4.0
    player.set_camera_yaw_steps(camera_yaw_steps)
    _update_camera(delta)

func _update_camera_rotation(delta: float) -> void:
    if not camera_yaw_animating:
        return
    if camera_yaw_delay_remaining > 0.0:
        camera_yaw_delay_remaining = maxf(0.0, camera_yaw_delay_remaining - delta)
        return

    camera_yaw_elapsed = minf(camera_yaw_duration, camera_yaw_elapsed + delta)
    var t: float = clampf(camera_yaw_elapsed / maxf(camera_yaw_duration, 0.001), 0.0, 1.0)
    var eased: float = t * t * (3.0 - 2.0 * t)
    camera_yaw_steps = lerpf(camera_yaw_from_steps, camera_yaw_target_steps, eased)
    if camera_yaw_elapsed >= camera_yaw_duration:
        camera_yaw_steps = camera_yaw_target_steps
        camera_yaw_animating = false

func _start_camera_turn(amount: float, while_moving: bool) -> void:
    camera_yaw_from_steps = camera_yaw_steps
    camera_yaw_target_steps += amount
    camera_yaw_elapsed = 0.0
    var requested_steps: float = absf(camera_yaw_target_steps - camera_yaw_steps)
    camera_yaw_duration = ROTATION_BASE_TIME + ROTATION_EXTRA_STEP_TIME * maxf(0.0, requested_steps - 1.0)
    camera_yaw_delay_remaining = 0.0 if while_moving else 0.10
    camera_yaw_animating = true

func rotate_view(direction: int) -> void:
    if player.face_turn_blocks_movement:
        return
    var step: int = 1 if direction >= 0 else -1
    # In reverse-facing mode, the same button rotates the character and camera
    # in the opposite world-space direction, matching the original controls.
    var heading_direction: int = -step if player.facing_backward else step
    last_turn_direction = step
    _start_camera_turn(float(heading_direction), player.moving)
    player.rotate_heading(float(heading_direction), step)

func turn_around() -> void:
    if player.face_turn_blocks_movement:
        return
    var heading_direction: int = -last_turn_direction if player.facing_backward else last_turn_direction
    var amount: float = float(heading_direction * 4)
    _start_camera_turn(amount, player.moving)
    player.turn_around(amount)

func toggle_facing_direction() -> void:
    player.toggle_facing_direction()

func set_flashlight_state(enabled: bool) -> void:
    flashlight_on = enabled
    player.set_flashlight(enabled)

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
    # One orthogonal shadow pass is much cheaper than four cascades on mobile.
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
    sun.directional_shadow_max_distance = 48.0
    sun.light_energy = 1.3
    sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
    add_child(sun)

func _make_terrain() -> void:
    var grass := _mat(Color("#536f42"), 1.0)
    _box(self, Vector3(0, -0.22, 0), Vector3(138, 0.4, 138), grass, "Ground")
    var ground_body := StaticBody3D.new()
    ground_body.position.y = -0.22
    var ground_shape := CollisionShape3D.new()
    var ground_box := BoxShape3D.new()
    ground_box.size = Vector3(138, 0.4, 138)
    ground_shape.shape = ground_box
    ground_body.add_child(ground_shape)
    add_child(ground_body)

    var road := _mat(Color("#77746a"), 0.96)
    var sidewalk := _mat(Color("#aaa697"), 0.92)
    var curb := _mat(Color("#c2bcae"), 0.9)
    for lane in [-36.0, 0.0, 36.0]:
        _box(self, Vector3(lane, 0.005, 0), Vector3(6.8, 0.05, 132), road, "NorthSouthRoad")
        _box(self, Vector3(0, 0.008, lane), Vector3(132, 0.05, 6.8), road, "EastWestRoad")
        for side in [-1.0, 1.0]:
            _box(self, Vector3(lane + side * 3.65, 0.025, 0), Vector3(0.42, 0.10, 132), sidewalk, "Sidewalk")
            _box(self, Vector3(0, 0.025, lane + side * 3.65), Vector3(132, 0.10, 0.42), sidewalk, "Sidewalk")
            _box(self, Vector3(lane + side * 3.42, 0.055, 0), Vector3(0.12, 0.13, 132), curb, "Curb")
            _box(self, Vector3(0, 0.055, lane + side * 3.42), Vector3(132, 0.13, 0.12), curb, "Curb")

    var marking := _mat(Color("#d8d0b5"), 0.8)
    for offset in range(-60, 61, 12):
        _box(self, Vector3(0, 0.039, float(offset)), Vector3(0.16, 0.015, 4.5), marking, "RoadMark")
        _box(self, Vector3(float(offset), 0.039, 0), Vector3(4.5, 0.015, 0.16), marking, "RoadMark")

func _make_village() -> void:
    var index := 0
    for x_index in range(LOT_CENTERS.size()):
        for z_index in range(LOT_CENTERS.size()):
            var center := Vector2(LOT_CENTERS[x_index], LOT_CENTERS[z_index])
            if x_index == 1 and z_index == 1:
                _build_church(center)
                continue
            if x_index == 2 and z_index == 2:
                _build_park(center)
                continue
            if x_index == 0 and z_index == 2:
                _build_market(center)
                continue
            _add_city_house(center + Vector2(-7.2, -7.2), index)
            index += 1
            _add_city_house(center + Vector2(7.2, 7.2), index)
            index += 1
            if (x_index + z_index) % 2 == 0:
                _add_city_house(center + Vector2(-7.2, 7.2), index)
                index += 1

func _add_city_house(position_2d: Vector2, index: int) -> void:
    var widths := [4.6, 5.2, 4.1, 5.8, 4.8]
    var depths := [4.8, 5.5, 4.4, 6.0, 5.0]
    var heights := [1.45, 1.65, 1.35, 1.8, 1.55]
    var house := Node3D.new()
    house.name = "House_%02d" % index
    house.position = Vector3(position_2d.x, 0, position_2d.y)
    var rotations := [0.0, PI * 0.5, PI, -PI * 0.5, 0.12, -0.12]
    house.rotation.y = rotations[index % rotations.size()]
    add_child(house)
    _build_house(house, widths[index % widths.size()], depths[index % depths.size()], heights[index % heights.size()], index)

func _build_church(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "OldChurch"
    root.position = Vector3(center.x, 0, center.y)
    add_child(root)
    var stone := _mat(Color("#c1b79f"), 0.9)
    var roof := _mat(Color("#514d4a"), 0.84)
    var dark := _mat(Color("#49382c"), 0.85)
    var glass := _mat(Color("#668b91"), 0.25)
    _box(root, Vector3(0, 2.6, 0), Vector3(9.5, 5.2, 12.0), stone, "ChurchHall")
    var hall_collision := StaticBody3D.new()
    var hall_shape := CollisionShape3D.new()
    var hall_box := BoxShape3D.new()
    hall_box.size = Vector3(9.5, 5.2, 12.0)
    hall_shape.shape = hall_box
    hall_shape.position.y = 2.6
    hall_collision.add_child(hall_shape)
    root.add_child(hall_collision)
    var left := _box(root, Vector3(-2.25, 5.65, 0), Vector3(5.7, 0.2, 12.5), roof, "ChurchRoofLeft")
    left.rotation.z = -0.55
    var right := _box(root, Vector3(2.25, 5.65, 0), Vector3(5.7, 0.2, 12.5), roof, "ChurchRoofRight")
    right.rotation.z = 0.55
    _box(root, Vector3(0, 1.2, -6.08), Vector3(1.55, 2.4, 0.14), dark, "ChurchDoor")
    for side in [-1.0, 1.0]:
        _box(root, Vector3(side * 3.0, 3.2, -6.12), Vector3(1.0, 1.7, 0.12), glass, "ChurchWindow")
    _box(root, Vector3(0, 7.2, -3.7), Vector3(3.1, 4.0, 3.1), stone, "BellTower")
    var tower_roof := CylinderMesh.new()
    tower_roof.bottom_radius = 2.15
    tower_roof.top_radius = 0.0
    tower_roof.height = 3.0
    _mesh(root, tower_roof, Vector3(0, 10.7, -3.7), roof, "BellTowerRoof")
    _box(root, Vector3(0, 12.9, -3.7), Vector3(0.22, 1.4, 0.22), dark, "ChurchCrossVertical")
    _box(root, Vector3(0, 13.15, -3.7), Vector3(0.85, 0.20, 0.22), dark, "ChurchCrossHorizontal")

func _build_park(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "TownPark"
    root.position = Vector3(center.x, 0, center.y)
    add_child(root)
    var grass := _mat(Color("#66804a"), 1.0)
    var path := _mat(Color("#b4aa92"), 0.95)
    var stone := _mat(Color("#827f75"), 0.9)
    var water := _mat(Color("#5c9b9e"), 0.2)
    water.metallic = 0.15
    _box(root, Vector3(0, 0.05, 0), Vector3(20, 0.12, 20), grass, "ParkLawn")
    _box(root, Vector3(0, 0.13, 0), Vector3(2.2, 0.08, 20), path, "ParkPathNorthSouth")
    _box(root, Vector3(0, 0.14, 0), Vector3(20, 0.08, 2.2), path, "ParkPathEastWest")
    _box(root, Vector3(0, 0.32, 0), Vector3(4.4, 0.45, 4.4), stone, "FountainBase")
    var basin := CylinderMesh.new()
    basin.top_radius = 1.85
    basin.bottom_radius = 1.95
    basin.height = 0.38
    _mesh(root, basin, Vector3(0, 0.72, 0), stone, "FountainBasin")
    var pool := CylinderMesh.new()
    pool.top_radius = 1.62
    pool.bottom_radius = 1.62
    pool.height = 0.035
    _mesh(root, pool, Vector3(0, 0.93, 0), water, "FountainWater")
    var jet := CylinderMesh.new()
    jet.top_radius = 0.06
    jet.bottom_radius = 0.11
    jet.height = 1.3
    _mesh(root, jet, Vector3(0, 1.55, 0), water, "FountainJet")
    for side in [-1.0, 1.0]:
        for axis in [-1.0, 1.0]:
            var bench := _box(root, Vector3(side * 6.8, 0.55, axis * 5.2), Vector3(2.5, 0.22, 0.65), _mat(Color("#70513a"), 0.8), "ParkBench")
            bench.rotation.y = 0.4 if side == axis else -0.4
    for x in [-8.0, 8.0]:
        for z in [-8.0, 8.0]:
            var tree := Node3D.new()
            tree.position = Vector3(x, 0, z)
            root.add_child(tree)
            var trunk := CylinderMesh.new()
            trunk.top_radius = 0.12
            trunk.bottom_radius = 0.18
            trunk.height = 1.8
            _mesh(tree, trunk, Vector3(0, 0.9, 0), _mat(Color("#604630")), "ParkTreeTrunk")
            var crown := SphereMesh.new()
            crown.radius = 1.25
            crown.height = 2.5
            _mesh(tree, crown, Vector3(0, 2.2, 0), _mat(Color("#3e663e")), "ParkTreeCrown")

func _build_market(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "MarketSquare"
    root.position = Vector3(center.x, 0, center.y)
    add_child(root)
    var wall := _mat(Color("#bca27c"), 0.9)
    var roof := _mat(Color("#6f4435"), 0.85)
    var awning := _mat(Color("#b34f3c"), 0.8)
    var wood := _mat(Color("#6a4d35"), 0.9)
    _box(root, Vector3(0, 1.8, 0), Vector3(12, 3.6, 8), wall, "MarketHall")
    _box(root, Vector3(0, 3.75, 0), Vector3(12.8, 0.35, 8.8), roof, "MarketRoof")
    _box(root, Vector3(0, 2.65, -4.15), Vector3(13.0, 0.18, 1.2), awning, "MarketAwning")
    _box(root, Vector3(0, 4.25, -4.0), Vector3(3.2, 0.6, 0.16), roof, "MarketSign")
    for x in [-4.0, 0.0, 4.0]:
        _box(root, Vector3(x, 0.8, -5.8), Vector3(2.7, 1.3, 1.1), wood, "MarketStall")
        _box(root, Vector3(x, 1.55, -5.8), Vector3(3.0, 0.16, 1.4), awning, "MarketStallCanopy")
        for item_x in [-0.55, 0.0, 0.55]:
            var crate := _box(root, Vector3(x + item_x, 1.55, -5.78), Vector3(0.35, 0.28, 0.35), _mat(Color("#8c754c")), "ProduceCrate")
    var collision := StaticBody3D.new()
    var shape := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(12, 3.6, 8)
    shape.shape = box
    shape.position.y = 1.8
    collision.add_child(shape)
    root.add_child(collision)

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
    var positions: Array[Vector2] = []
    for x in range(-60, 61, 15):
        positions.append(Vector2(float(x), -63.0))
        positions.append(Vector2(float(x), 63.0))
    for z in range(-48, 49, 16):
        positions.append(Vector2(-63.0, float(z)))
        positions.append(Vector2(63.0, float(z)))
    for z in [-48.0, -16.0, 16.0, 48.0]:
        positions.append(Vector2(-8.0, z))
        positions.append(Vector2(8.0, z))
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
    var coords := [Vector2(-4.2,-48), Vector2(4.2,-48), Vector2(-4.2,-24),
        Vector2(4.2,-24), Vector2(-4.2,0), Vector2(4.2,0), Vector2(-4.2,24),
        Vector2(4.2,24), Vector2(-4.2,48), Vector2(4.2,48),
        Vector2(-40.0,4.2), Vector2(40.0,-4.2)]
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
        # Six unshadowed point lights preserve the night-time look without
        # the cost of twelve per-pixel lights and two additional shadow maps.
        if i % 2 == 0:
            var light := OmniLight3D.new()
            light.position.y = 2.45
            light.light_color = Color("#ffd19a")
            light.light_energy = 1.0
            light.omni_range = 7.5
            light.shadow_enabled = false
            post.add_child(light)
            lamps.append(light)

func _make_camera() -> void:
    camera = Camera3D.new()
    camera.name = "WorldCamera"
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = CAMERA_SIZE
    camera.near = 0.1
    camera.far = 120.0
    add_child(camera)
    camera.current = true
    _update_camera(1.0)

func _update_camera(delta: float) -> void:
    if camera == null or player == null:
        return
    if player.moving:
        camera_idle_time = 0.0
        var desired_anchor := -0.30 if player.facing_backward else 0.40
        camera_anchor_offset = lerpf(camera_anchor_offset, desired_anchor, 1.0 - exp(-delta / CAMERA_FOLLOW_TIME))
    else:
        camera_idle_time += delta
        if camera_idle_time >= 3.0:
            camera_anchor_offset = lerpf(camera_anchor_offset, 0.0, 1.0 - exp(-delta / CAMERA_FOLLOW_TIME))

    var offset := CAMERA_OFFSET.rotated(Vector3.UP, -camera_yaw)
    var base_target: Vector3 = player.global_position + Vector3(0.0, 0.8, 0.0)
    camera.look_at(base_target, Vector3.UP)
    var screen_up := camera.global_transform.basis.y.normalized()
    var target: Vector3 = base_target + screen_up * camera_anchor_offset * camera.size
    var desired_position: Vector3 = target + offset
    camera.global_position = camera.global_position.lerp(desired_position, 1.0 - exp(-5.5 * delta))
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
    _static_mesh_instances.append(instance)
    return instance

func _mat(color: Color, roughness := 0.9, metallic := 0.0) -> StandardMaterial3D:
    var key: String = "%s|%.3f|%.3f" % [color.to_html(true), roughness, metallic]
    if _material_cache.has(key):
        return _material_cache[key] as StandardMaterial3D

    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = roughness
    material.metallic = metallic
    _material_cache[key] = material
    return material

func _combine_static_geometry() -> void:
    var batches: Dictionary = {}
    var batch_materials: Dictionary = {}
    var batch_origins: Dictionary = {}

    for instance in _static_mesh_instances:
        if not is_instance_valid(instance) or instance.mesh == null:
            continue

        var material: Material = instance.material_override
        if material == null:
            continue

        var chunk_x: int = floori(instance.global_position.x / STATIC_CHUNK_SIZE)
        var chunk_z: int = floori(instance.global_position.z / STATIC_CHUNK_SIZE)
        var key: String = "%d:%d:%d" % [material.get_instance_id(), chunk_x, chunk_z]

        if not batches.has(key):
            var surface_tool := SurfaceTool.new()
            surface_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
            batches[key] = surface_tool
            batch_materials[key] = material
            batch_origins[key] = Vector3(
                float(chunk_x) * STATIC_CHUNK_SIZE,
                0.0,
                float(chunk_z) * STATIC_CHUNK_SIZE
            )

        var source_mesh: Mesh = instance.mesh
        var chunk_origin: Vector3 = batch_origins[key]
        var chunk_transform := Transform3D(Basis(), chunk_origin)
        var local_transform: Transform3D = chunk_transform.affine_inverse() * instance.global_transform
        var surface_tool: SurfaceTool = batches[key]
        for surface_index in range(source_mesh.get_surface_count()):
            surface_tool.append_from(source_mesh, surface_index, local_transform)

        instance.queue_free()

    _static_mesh_instances.clear()

    for key in batches.keys():
        var surface_tool: SurfaceTool = batches[key]
        surface_tool.set_material(batch_materials[key])
        var combined_mesh: ArrayMesh = surface_tool.commit()
        if combined_mesh == null or combined_mesh.get_surface_count() == 0:
            continue

        var batch := MeshInstance3D.new()
        batch.name = "StaticBatch_%s" % key
        batch.mesh = combined_mesh
        batch.material_override = batch_materials[key]
        batch.position = batch_origins[key]
        batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
        add_child(batch)
