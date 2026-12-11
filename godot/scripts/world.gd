class_name WorldController
extends Node3D

const CITY_LIMIT := 66.0
const LOT_CENTERS := [-51.0, -18.0, 18.0, 51.0]
const WALL_COLORS := [Color("#b59b76"), Color("#bba482"), Color("#a2977b"), Color("#c1b197")]
const ROOF_COLORS := [Color("#713f32"), Color("#4e5b60"), Color("#8a5038"), Color("#555348")]
# Match the old renderer's lower camera elevation while reducing physical distance.
const CAMERA_OFFSET := Vector3(7.35, 7.52, 7.35)
const CAMERA_SIZE := 8.2
const CAMERA_HORIZONTAL_DISTANCE := 10.394
const CAMERA_PITCH_MIN := 0.0
const CAMERA_PITCH_MAX := 65.0
const CAMERA_FOLLOW_TIME := 0.14
const STATIC_CHUNK_SIZE := 36.0
const ROTATION_BASE_TIME := 0.36
const ROTATION_EXTRA_STEP_TIME := 0.05

var player: PlayerController
var camera: Camera3D
var sun: DirectionalLight3D
var lamps: Array[OmniLight3D] = []
var accent_lights: Array[OmniLight3D] = []
var window_glow_materials: Array[StandardMaterial3D] = []
var sign_glow_materials: Array[StandardMaterial3D] = []
var surface_textures: Dictionary = {}
var surface_normal_textures: Dictionary = {}
var world_environment: Environment
var sky_material: ProceduralSkyMaterial
var lamp_glow_material: StandardMaterial3D
var sky_update_accumulator := 0.0
var pixel_art_texture: ImageTexture
var camera_pitch_degrees := 25.0
var camera_height_offset := 0.0
var camera_perspective_strength := 20.0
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
var daylight_level := 1.0
var glasses_enabled := true
var post_effect_layer: CanvasLayer
var post_effect_material: ShaderMaterial
var camera_attributes: CameraAttributesPractical

# Static environment meshes are combined into material- and location-based
# batches after generation, limiting draw calls without losing coarse culling.
var _static_mesh_instances: Array[MeshInstance3D] = []
var _material_cache: Dictionary = {}

func _ready() -> void:
    player = get_node("Player")
    _make_environment()
    _create_pixel_art_texture()
    _load_surface_textures()
    _make_terrain()
    _make_village()
    _make_trees()
    _make_lamps()
    _make_street_furniture()
    _combine_static_geometry()
    _make_camera()
    _create_post_processing()
    var hud: CanvasLayer = (load("res://scripts/hud.gd") as Script).new()
    hud.name = "HUD"
    hud.layer = 2
    add_child(hud)
    hud.setup(player, self)

func _process(delta: float) -> void:
    world_time = fmod(world_time + delta * 0.08, 24.0)
    _update_sun(delta)
    _update_camera_rotation(delta)
    camera_yaw = camera_yaw_steps * PI / 4.0
    player.set_camera_yaw_steps(camera_yaw_steps)
    _update_camera(delta)
    _update_post_process_parameters()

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

func _create_post_processing() -> void:
    # Keep the screen overlay transparent. The previous implementation sampled
    # SCREEN_TEXTURE and wrote alpha=1 from a separate CanvasLayer; on some
    # Android drivers this produced a white full-screen rectangle. Vignette
    # now only blends its own alpha over the already-rendered 3D scene.
    post_effect_layer = CanvasLayer.new()
    post_effect_layer.name = "WorldPostProcessing"
    post_effect_layer.layer = 1
    add_child(post_effect_layer)

    var overlay := ColorRect.new()
    overlay.name = "NightVignette"
    overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE

    var shader := Shader.new()
    shader.code = """
shader_type canvas_item;
render_mode blend_mix;

uniform float night_amount = 0.0;
uniform float viewport_aspect = 1.77778;

void fragment() {
    vec2 centered = (UV - vec2(0.5)) * 2.0;
    centered.x *= viewport_aspect / 1.77778;
    float radius = length(vec2(centered.x * 1.12, centered.y));
    // Keep the edge treatment visible on bright daytime scenes too.
    // The center remains clear; the falloff is broad enough to read on phones.
    float inner_radius = mix(0.70, 0.48, night_amount);
    float outer_radius = mix(1.38, 1.22, night_amount);
    float vignette = smoothstep(inner_radius, outer_radius, radius);
    float strength = mix(0.42, 0.92, night_amount);
    vec3 day_tint = vec3(0.98, 0.91, 0.79);
    vec3 night_tint = vec3(0.006, 0.012, 0.030);
    vec3 tint = mix(day_tint, night_tint, night_amount);
    COLOR = vec4(tint, vignette * strength);
}
"""
    post_effect_material = ShaderMaterial.new()
    post_effect_material.shader = shader
    overlay.material = post_effect_material
    post_effect_layer.add_child(overlay)

    # Use Godot's native Mobile-renderer depth of field instead of sampling
    # screen/depth textures in a fullscreen shader. Focus stays on the player.
    camera_attributes = CameraAttributesPractical.new()
    camera_attributes.dof_blur_near_enabled = true
    camera_attributes.dof_blur_far_enabled = true
    camera_attributes.dof_blur_near_transition = 8.0
    camera_attributes.dof_blur_far_transition = 28.0
    camera_attributes.dof_blur_amount = 0.045
    if camera != null:
        camera.attributes = camera_attributes

func _update_post_process_parameters() -> void:
    if camera == null or player == null:
        return
    var viewport_size: Vector2 = get_viewport().get_visible_rect().size
    var aspect: float = viewport_size.x / maxf(1.0, viewport_size.y)
    var focus_distance: float = camera.global_position.distance_to(
        player.global_position + Vector3(0.0, 0.8, 0.0)
    )
    if post_effect_material != null:
        post_effect_material.set_shader_parameter("night_amount", 1.0 - daylight_level)
        post_effect_material.set_shader_parameter("viewport_aspect", aspect)
    if camera_attributes != null:
        # A restrained default depth of field keeps the player readable.
        # Disabling glasses makes distant and foreground geometry noticeably softer.
        camera_attributes.dof_blur_amount = 0.045 if glasses_enabled else 0.20
        camera_attributes.dof_blur_near_distance = maxf(0.1, focus_distance - 1.0)
        camera_attributes.dof_blur_far_distance = focus_distance + (
            1.2 if glasses_enabled else 0.35
        )

func set_glasses_enabled(enabled: bool) -> void:
    glasses_enabled = enabled
    _update_post_process_parameters()

func toggle_glasses() -> void:
    set_glasses_enabled(not glasses_enabled)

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

func set_camera_pitch_degrees(value: float) -> void:
    camera_pitch_degrees = clampf(value, CAMERA_PITCH_MIN, CAMERA_PITCH_MAX)

func get_camera_pitch_degrees() -> float:
    return camera_pitch_degrees

func set_camera_height(value: float) -> void:
    camera_height_offset = clampf(value, -1.5, 4.0)
    if camera != null:
        _update_camera(0.016)

func get_camera_height() -> float:
    return camera_height_offset

func set_camera_perspective(value: float) -> void:
    camera_perspective_strength = clampf(value, 0.0, 100.0)
    if camera != null:
        _update_camera(0.016)

func get_camera_perspective() -> float:
    return camera_perspective_strength

func _make_environment() -> void:
    world_environment = Environment.new()
    var env: Environment = world_environment
    env.background_mode = Environment.BG_SKY
    var sky := Sky.new()
    sky_material = ProceduralSkyMaterial.new()
    sky_material.sky_top_color = Color("#466d8b")
    sky_material.sky_horizon_color = Color("#c9a18a")
    sky_material.ground_bottom_color = Color("#29362c")
    sky_material.ground_horizon_color = Color("#6e7966")
    sky.sky_material = sky_material
    # The world clock changes slowly. Incremental low-resolution radiance
    # updates avoid rebuilding the sky's lighting cubemap every rendered frame.
    sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
    sky.radiance_size = Sky.RADIANCE_SIZE_64
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color("#b2c1ad")
    env.ambient_light_sky_contribution = 0.0
    env.ambient_light_energy = 0.68
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.tonemap_exposure = 1.0
    env.adjustment_enabled = true
    env.adjustment_saturation = 1.08
    env.adjustment_contrast = 1.04
    env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
    var we := WorldEnvironment.new()
    we.environment = env
    add_child(we)

    sun = DirectionalLight3D.new()
    sun.name = "Sun"
    # The sun lights geometry but does not invalidate the slowly changing sky.
    sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
    sun.shadow_enabled = true
    # One orthogonal shadow pass is much cheaper than four cascades on mobile.
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
    # Keep the shadow camera focused around the playable view. The previous
    # 48-unit range spread the mobile shadow map too thinly across the town.
    sun.directional_shadow_max_distance = 26.0
    sun.directional_shadow_fade_start = 0.72
    sun.shadow_blur = 1.0
    sun.light_angular_distance = 0.45
    sun.shadow_bias = 0.035
    sun.shadow_normal_bias = 0.42
    sun.shadow_opacity = 0.80
    sun.light_energy = 1.3
    sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
    add_child(sun)

func _make_terrain() -> void:
    var grass := _mat(Color("#536f42"), 1.0)
    _apply_surface_texture(grass, "grass")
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
    _apply_surface_texture(road, "asphalt")
    var sidewalk := _mat(Color("#aaa697"), 0.92)
    _apply_surface_texture(sidewalk, "plaster")
    var curb := _mat(Color("#c2bcae"), 0.9)
    _apply_surface_texture(curb, "plaster")

    var lanes: Array[float] = [-36.0, 0.0, 36.0]
    # Road strips stop at the edge of each crossing. A separate 6.8 x 6.8
    # square fills every junction, so there are no intersecting road planes.
    var road_segments: Array[Vector2] = [
        Vector2(-66.0, -39.4),
        Vector2(-32.6, -3.4),
        Vector2(3.4, 32.6),
        Vector2(39.4, 66.0)
    ]
    # Sidewalks stop at their outside edge; square corner pads join the two
    # directions without stacking two long sidewalk slabs on the same pixels.
    var sidewalk_segments: Array[Vector2] = [
        Vector2(-66.0, -41.125),
        Vector2(-30.875, -5.125),
        Vector2(5.125, 30.875),
        Vector2(41.125, 66.0)
    ]
    # Curbs are broken at the pedestrian crossing; their four corner caps are
    # separate meshes that meet the straight curb segments edge-to-edge.
    var curb_segments: Array[Vector2] = [
        Vector2(-66.0, -39.57),
        Vector2(-32.43, -3.57),
        Vector2(3.57, 32.43),
        Vector2(39.57, 66.0)
    ]

    for lane in lanes:
        for segment in road_segments:
            var z_center: float = (segment.x + segment.y) * 0.5
            var segment_length: float = segment.y - segment.x
            _box(self, Vector3(lane, 0.005, z_center),
                Vector3(6.8, 0.05, segment_length), road, "NorthSouthRoadSegment")

        for side in [-1.0, 1.0]:
            for segment in sidewalk_segments:
                var z_center: float = (segment.x + segment.y) * 0.5
                var segment_length: float = segment.y - segment.x
                _box(self, Vector3(lane + side * 4.35, 0.025, z_center),
                    Vector3(1.55, 0.12, segment_length), sidewalk, "NorthSouthSidewalkSegment")
            for segment in curb_segments:
                var z_center: float = (segment.x + segment.y) * 0.5
                var segment_length: float = segment.y - segment.x
                _box(self, Vector3(lane + side * 3.48, 0.065, z_center),
                    Vector3(0.18, 0.16, segment_length), curb, "NorthSouthCurbSegment")

        for segment in road_segments:
            var x_center: float = (segment.x + segment.y) * 0.5
            var segment_length: float = segment.y - segment.x
            _box(self, Vector3(x_center, 0.005, lane),
                Vector3(segment_length, 0.05, 6.8), road, "EastWestRoadSegment")

        for side in [-1.0, 1.0]:
            for segment in sidewalk_segments:
                var x_center: float = (segment.x + segment.y) * 0.5
                var segment_length: float = segment.y - segment.x
                _box(self, Vector3(x_center, 0.025, lane + side * 4.35),
                    Vector3(segment_length, 0.12, 1.55), sidewalk, "EastWestSidewalkSegment")
            for segment in curb_segments:
                var x_center: float = (segment.x + segment.y) * 0.5
                var segment_length: float = segment.y - segment.x
                _box(self, Vector3(x_center, 0.065, lane + side * 3.48),
                    Vector3(segment_length, 0.16, 0.18), curb, "EastWestCurbSegment")

    # One shared road square per 3x3 crossing and four corner pavement tiles.
    for lane_x in lanes:
        for lane_z in lanes:
            _box(self, Vector3(lane_x, 0.005, lane_z),
                Vector3(6.8, 0.05, 6.8), road, "IntersectionRoad")
            for side_x in [-1.0, 1.0]:
                for side_z in [-1.0, 1.0]:
                    _box(self, Vector3(lane_x + side_x * 4.35, 0.025,
                        lane_z + side_z * 4.35),
                        Vector3(1.55, 0.12, 1.55), sidewalk, "IntersectionCornerSidewalk")
                    # A small curb cap connects the two straight kerb runs.
                    _box(self, Vector3(lane_x + side_x * 3.48, 0.065,
                        lane_z + side_z * 3.48),
                        Vector3(0.18, 0.16, 0.18), curb, "IntersectionCornerCurb")

    # Dashed center markings are drawn only on the road segments, leaving the
    # square junctions clear of duplicate paint geometry.
    var marking := _mat(Color("#d8d0b5"), 0.8)
    for lane in lanes:
        for segment in road_segments:
            for offset in range(-60, 61, 12):
                if float(offset) < segment.x or float(offset) > segment.y:
                    continue
                _box(self, Vector3(lane, 0.039, float(offset)),
                    Vector3(0.16, 0.015, 4.5), marking, "NorthSouthRoadMark")
                _box(self, Vector3(float(offset), 0.039, lane),
                    Vector3(4.5, 0.015, 0.16), marking, "EastWestRoadMark")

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
    var widths := [5.8, 6.4, 5.4, 6.8, 6.0]
    var depths := [6.0, 6.8, 5.8, 7.0, 6.2]
    var heights := [2.55, 2.85, 2.4, 3.1, 2.65]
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
    _apply_surface_texture(grass, "grass")
    var path := _mat(Color("#b4aa92"), 0.95)
    _apply_surface_texture(path, "plaster")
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
            trunk.top_radius = 0.14
            trunk.bottom_radius = 0.21
            trunk.height = 2.2
            _mesh(tree, trunk, Vector3(0, 1.1, 0), _mat(Color("#604630")), "ParkTreeTrunk")
            var crown := SphereMesh.new()
            crown.radius = 1.45
            crown.height = 2.9
            _mesh(tree, crown, Vector3(0, 2.85, 0), _mat(Color("#3e663e")), "ParkTreeCrown")

func _build_market(center: Vector2) -> void:
    var root := Node3D.new()
    root.name = "MarketSquare"
    root.position = Vector3(center.x, 0, center.y)
    add_child(root)
    var wall := _mat(Color("#bca27c"), 0.9)
    _apply_surface_texture(wall, "plaster")
    var roof := _mat(Color("#6f4435"), 0.85)
    _apply_surface_texture(roof, "terracotta")
    var awning := _mat(Color("#b34f3c"), 0.8)
    _apply_surface_texture(awning, "terracotta")
    var wood := _mat(Color("#6a4d35"), 0.9)
    _box(root, Vector3(0, 1.8, 0), Vector3(12, 3.6, 8), wall, "MarketHall")
    _box(root, Vector3(0, 3.75, 0), Vector3(12.8, 0.35, 8.8), roof, "MarketRoof")
    _box(root, Vector3(0, 2.65, -4.15), Vector3(13.0, 0.18, 1.2), awning, "MarketAwning")
    var market_sign := (_mat(Color("#d9bb7c"), 0.82) as StandardMaterial3D).duplicate()
    market_sign.emission_enabled = true
    market_sign.emission = Color("#ffbd68")
    market_sign.emission_energy_multiplier = 0.8
    sign_glow_materials.append(market_sign)
    _box(root, Vector3(0, 4.25, -4.0), Vector3(3.2, 0.6, 0.16), market_sign, "MarketSign")
    _create_accent_light(root, Vector3(0.0, 4.15, -4.55), Color("#ffbd68"), 0.52, 6.0)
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
    _apply_surface_texture(wall, "plaster")
    var roof := _mat(ROOF_COLORS[index % ROOF_COLORS.size()], 0.82)
    _apply_surface_texture(roof, "terracotta")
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
    _box(root, Vector3(0, 0.98, -depth * 0.5 - 0.025), Vector3(0.92, 1.92, 0.08), door_mat, "Door")
    var window_colors: Array[Color] = [
        Color("#ffd18a"), Color("#8edcff"), Color("#f49acb"),
        Color("#a9e7a0"), Color("#c3a5ff"), Color("#ffad78")
    ]
    var window_color: Color = window_colors[posmod(index, window_colors.size())]
    var glass: StandardMaterial3D = (_mat(Color("#7fa6a5"), 0.2, 0.25) as StandardMaterial3D).duplicate()
    glass.emission_enabled = true
    glass.emission = window_color
    glass.emission_energy_multiplier = 0.85
    window_glow_materials.append(glass)
    _create_accent_light(root, Vector3(0.0, height * 0.62, -depth * 0.5 - 0.28),
        window_color, 0.34, 4.8)
    _create_accent_light(root, Vector3(0.0, height * 0.62, depth * 0.5 + 0.28),
        window_color, 0.34, 4.8)
    for side in [-1.0, 1.0]:
        _box(root, Vector3(side * width * 0.27, height * 0.62, -depth * 0.5 - 0.035),
            Vector3(0.98, 0.88, 0.06), glass, "Window")
        _box(root, Vector3(side * width * 0.27, height * 0.62, depth * 0.5 + 0.035),
            Vector3(0.78, 0.62, 0.06), glass, "WindowBack")
    var chimney := _mat(Color("#76695c"), 1.0)
    _box(root, Vector3(width * 0.28, height + width * 0.28, depth * 0.2),
        Vector3(0.38, 0.9, 0.42), chimney, "Chimney")

    # Every third facade becomes a small shopfront with a projecting signboard.
    if index % 3 == 1:
        var sign_frame := _mat(Color("#493d32"), 0.8)
        var sign_colors: Array[Color] = [
            Color("#ffbd68"), Color("#65d7ff"), Color("#ff7fba"),
            Color("#a5ec83"), Color("#b59aff"), Color("#ff7c55")
        ]
        var sign_face: StandardMaterial3D = (_mat(Color("#d8c49a"), 0.82) as StandardMaterial3D).duplicate()
        sign_face.emission_enabled = true
        sign_face.emission = sign_colors[posmod(index, sign_colors.size())]
        sign_face.emission_energy_multiplier = 0.8
        sign_glow_materials.append(sign_face)
        _create_accent_light(root, Vector3(0.0, height * 0.76, -depth * 0.52 - 0.42),
            sign_colors[posmod(index, sign_colors.size())], 0.46, 5.2)
        _box(root, Vector3(0, height * 0.76, -depth * 0.5 - 0.12),
            Vector3(width * 0.62, 0.48, 0.14), sign_frame, "ShopSignFrame")
        _box(root, Vector3(0, height * 0.76, -depth * 0.5 - 0.205),
            Vector3(width * 0.53, 0.31, 0.035), sign_face, "ShopSignFace")
        _box(root, Vector3(0, height * 0.76 + 0.13, -depth * 0.5 - 0.23),
            Vector3(width * 0.40, 0.035, 0.025), roof, "ShopSignStripe")

func _create_accent_light(parent: Node3D, local_position: Vector3, color: Color,
        night_energy: float, light_range: float) -> void:
    var light := OmniLight3D.new()
    light.name = "WindowOrSignLight"
    light.position = local_position
    light.light_color = color
    light.light_energy = 0.0
    light.omni_range = light_range
    light.omni_attenuation = 1.45
    light.light_specular = 0.22
    light.shadow_enabled = false
    light.set_meta("night_energy", night_energy)
    parent.add_child(light)
    accent_lights.append(light)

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
        trunk.top_radius = 0.14
        trunk.bottom_radius = 0.21
        trunk.height = 2.2
        _mesh(tree, trunk, Vector3(0, 1.1, 0), trunk_mat, "Trunk")
        var crown := SphereMesh.new()
        crown.radius = 1.3
        crown.height = 2.6
        var crown_node := _mesh(tree, crown, Vector3(0, 2.8, 0), leaf_mats[i % 3], "Crown")
        crown_node.scale = Vector3(1.0, 1.1, 0.95)
        var crown2 := _mesh(tree, crown, Vector3(0.62, 3.05, 0.22), leaf_mats[(i+1) % 3], "CrownDetail")
        crown2.scale = Vector3(0.70, 0.75, 0.75)

func _make_lamps() -> void:
    var metal := _mat(Color("#333b3a"), 0.45, 0.7)
    var glow := _mat(Color("#ffe0a0"), 0.25)
    glow.emission_enabled = true
    glow.emission = Color("#ffbf70")
    lamp_glow_material = glow

    # 48 lamps on sidewalk midpoints. No post is placed on a carriageway
    # or in the clear area at the center of an intersection.
    var lanes: Array[float] = [-36.0, 0.0, 36.0]
    var block_centers: Array[float] = [-51.0, -18.0, 18.0, 51.0]
    var coords: Array[Vector2] = []
    for lane in lanes:
        for side in [-1.0, 1.0]:
            for block_center in block_centers:
                coords.append(Vector2(lane + side * 4.55, block_center))
                coords.append(Vector2(block_center, lane + side * 4.55))

    for i in coords.size():
        var p: Vector2 = coords[i]
        var post := Node3D.new()
        post.name = "StreetLamp_%02d" % i
        post.position = Vector3(p.x, 0.0, p.y)
        add_child(post)

        var pole := CylinderMesh.new()
        pole.top_radius = 0.055
        pole.bottom_radius = 0.09
        pole.height = 3.2
        _mesh(post, pole, Vector3(0, 1.6, 0), metal, "Pole")

        var arm := BoxMesh.new()
        arm.size = Vector3(0.62, 0.075, 0.075)
        _mesh(post, arm, Vector3(0.28, 3.12, 0), metal, "Arm")

        var bulb := SphereMesh.new()
        bulb.radius = 0.23
        bulb.height = 0.46
        _mesh(post, bulb, Vector3(0.52, 3.14, 0), glow, "Bulb")

        var light := OmniLight3D.new()
        light.position = Vector3(0.52, 3.12, 0.0)
        light.light_color = Color("#ffd19a")
        light.light_energy = 0.0
        light.omni_range = 8.8
        light.omni_attenuation = 1.35
        light.light_specular = 0.28
        light.shadow_enabled = false
        post.add_child(light)
        lamps.append(light)

func _make_street_furniture() -> void:
    var wood := _mat(Color("#765238"), 0.86)
    var dark_wood := _mat(Color("#503b2d"), 0.9)
    var metal := _mat(Color("#394746"), 0.48, 0.55)
    var stone := _mat(Color("#888477"), 0.95)
    var soil := _mat(Color("#493d30"), 1.0)
    var leaves := [_mat(Color("#476c3c")), _mat(Color("#5c8045")), _mat(Color("#718d4d"))]
    var sign_face := _mat(Color("#d8c49a"), 0.82)
    var sign_color := _mat(Color("#41665f"), 0.78)

    # Benches are placed along the widened sidewalks, clear of lamp posts.
    _make_bench(Vector3(-4.35, 0, -15), PI * 0.5, wood, dark_wood, metal)
    _make_bench(Vector3(4.35, 0, 15), PI * 0.5, wood, dark_wood, metal)
    _make_bench(Vector3(-15, 0, 4.35), 0.0, wood, dark_wood, metal)
    _make_bench(Vector3(15, 0, -4.35), 0.0, wood, dark_wood, metal)

    # Raised flower beds add color at the corners of the central blocks.
    _make_planter(Vector3(4.35, 0, -13), stone, soil, leaves)
    _make_planter(Vector3(-4.35, 0, 13), stone, soil, leaves)
    _make_planter(Vector3(-13, 0, -4.35), stone, soil, leaves)
    _make_planter(Vector3(13, 0, 4.35), stone, soil, leaves)

    # Waste bins are near crossings, but not on the road's clear walking line.
    _make_trash_bin(Vector3(-4.35, 0, -7.0), metal, stone)
    _make_trash_bin(Vector3(4.35, 0, 7.0), metal, stone)
    _make_trash_bin(Vector3(-7.0, 0, 4.35), metal, stone)
    _make_trash_bin(Vector3(7.0, 0, -4.35), metal, stone)

    # Direction boards mark the approaches to the town center.
    _make_wayfinding_sign(Vector3(-4.35, 0, -29), sign_color, sign_face, metal)
    _make_wayfinding_sign(Vector3(4.35, 0, 29), sign_color, sign_face, metal)
    _make_wayfinding_sign(Vector3(-29, 0, 4.35), sign_color, sign_face, metal)
    _make_wayfinding_sign(Vector3(29, 0, -4.35), sign_color, sign_face, metal)

func _add_prop_collision(parent: Node3D, local_position: Vector3, size: Vector3) -> void:
    var body := StaticBody3D.new()
    body.name = "PropCollision"
    var shape := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = size
    shape.shape = box
    shape.position = local_position
    body.add_child(shape)
    parent.add_child(body)

func _make_bench(position: Vector3, rotation_y: float, wood: Material,
        dark_wood: Material, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "StreetBench"
    root.position = position
    root.rotation.y = rotation_y
    add_child(root)
    _box(root, Vector3(0, 0.48, 0), Vector3(1.85, 0.14, 0.52), wood, "Seat")
    _box(root, Vector3(0, 0.91, 0.20), Vector3(1.85, 0.62, 0.12), dark_wood, "Backrest")
    for x in [-0.68, 0.68]:
        _box(root, Vector3(x, 0.22, 0), Vector3(0.12, 0.46, 0.42), metal, "Leg")
        _box(root, Vector3(x, 0.69, 0.18), Vector3(0.12, 0.48, 0.10), metal, "BackSupport")
    _add_prop_collision(root, Vector3(0, 0.50, 0), Vector3(1.95, 1.10, 0.72))

func _make_planter(position: Vector3, stone: Material, soil: Material,
        leaves: Array) -> void:
    var root := Node3D.new()
    root.name = "FlowerPlanter"
    root.position = position
    add_child(root)
    _box(root, Vector3(0, 0.36, 0), Vector3(1.20, 0.72, 0.92), stone, "PlanterBody")
    _box(root, Vector3(0, 0.75, 0), Vector3(1.08, 0.08, 0.80), soil, "PlanterSoil")
    for i in range(5):
        var x := -0.40 + float(i) * 0.20
        var flower := SphereMesh.new()
        flower.radius = 0.20
        flower.height = 0.38
        _mesh(root, flower, Vector3(x, 0.96 + float(i % 2) * 0.08, 0.0), leaves[i % leaves.size()], "PlanterPlant")
        var bloom := SphereMesh.new()
        bloom.radius = 0.075
        bloom.height = 0.12
        _mesh(root, bloom, Vector3(x, 1.15 + float(i % 2) * 0.08, 0.0), _mat(Color("#d49b83") if i % 2 == 0 else Color("#e2c27b")), "Flower")
    _add_prop_collision(root, Vector3(0, 0.42, 0), Vector3(1.30, 0.90, 1.02))

func _make_trash_bin(position: Vector3, metal: Material, stone: Material) -> void:
    var root := Node3D.new()
    root.name = "StreetWasteBin"
    root.position = position
    add_child(root)
    _box(root, Vector3(0, 0.48, 0), Vector3(0.52, 0.92, 0.52), metal, "BinBody")
    _box(root, Vector3(0, 0.97, 0), Vector3(0.62, 0.12, 0.62), stone, "BinLid")
    _box(root, Vector3(0, 0.78, -0.267), Vector3(0.22, 0.08, 0.025), stone, "BinSlot")
    _add_prop_collision(root, Vector3(0, 0.50, 0), Vector3(0.68, 1.08, 0.68))

func _make_wayfinding_sign(position: Vector3, board_material: Material,
        face_material: Material, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "StreetDirectionSign"
    root.position = position
    add_child(root)
    var post := CylinderMesh.new()
    post.top_radius = 0.055
    post.bottom_radius = 0.075
    post.height = 2.10
    _mesh(root, post, Vector3(0, 1.05, 0), metal, "SignPost")
    _box(root, Vector3(0, 1.63, 0), Vector3(1.05, 0.72, 0.14), board_material, "SignBoard")
    _box(root, Vector3(0, 1.63, -0.085), Vector3(0.90, 0.56, 0.035), face_material, "SignFace")
    _box(root, Vector3(0, 1.80, -0.11), Vector3(0.54, 0.045, 0.02), board_material, "SignLine")
    _box(root, Vector3(-0.12, 1.65, -0.11), Vector3(0.42, 0.035, 0.02), board_material, "SignLine")
    _add_prop_collision(root, Vector3(0, 0.92, 0), Vector3(1.12, 1.92, 0.28))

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
        camera_anchor_offset = lerpf(camera_anchor_offset, desired_anchor,
            1.0 - exp(-delta / CAMERA_FOLLOW_TIME))
    else:
        camera_idle_time += delta
        if camera_idle_time >= 3.0:
            camera_anchor_offset = lerpf(camera_anchor_offset, 0.0,
                1.0 - exp(-delta / CAMERA_FOLLOW_TIME))

    var horizontal_offset := Vector3(CAMERA_OFFSET.x, 0.0, CAMERA_OFFSET.z)
    horizontal_offset = horizontal_offset.rotated(Vector3.UP, -camera_yaw)
    var offset := Vector3(horizontal_offset.x,
        CAMERA_HORIZONTAL_DISTANCE * tan(deg_to_rad(camera_pitch_degrees)),
        horizontal_offset.z)

    var perspective_amount: float = clampf(camera_perspective_strength / 100.0, 0.0, 1.0)
    if perspective_amount <= 0.001:
        camera.projection = Camera3D.PROJECTION_ORTHOGONAL
        camera.size = CAMERA_SIZE
    else:
        var base_fov: float = rad_to_deg(2.0 * atan(
            (CAMERA_SIZE * 0.5) / maxf(offset.length(), 0.01)
        ))
        var perspective_fov: float = minf(70.0, base_fov + 24.0 * perspective_amount)
        var distance_scale: float = tan(deg_to_rad(base_fov * 0.5)) / maxf(
            tan(deg_to_rad(perspective_fov * 0.5)), 0.001
        )
        offset *= distance_scale
        camera.projection = Camera3D.PROJECTION_PERSPECTIVE
        camera.fov = perspective_fov

    offset.y += camera_height_offset

    var base_target: Vector3 = player.global_position + Vector3(0.0, 0.8, 0.0)
    camera.look_at(base_target, Vector3.UP)
    var screen_up := camera.global_transform.basis.y.normalized()
    var target: Vector3 = base_target + screen_up * camera_anchor_offset * CAMERA_SIZE
    var desired_position: Vector3 = target + offset
    camera.global_position = camera.global_position.lerp(
        desired_position, 1.0 - exp(-5.5 * delta)
    )
    camera.look_at(target, Vector3.UP)

func _update_sun(delta: float) -> void:
    var angle := (world_time - 6.0) / 24.0 * TAU
    var elevation: float = sin(angle)

    # Fade daylight over the horizon instead of leaving a constant bright sky
    # and ambient fill after the direct sun has disappeared.
    var daylight: float = clampf((elevation + 0.12) / 0.52, 0.0, 1.0)
    daylight = daylight * daylight * (3.0 - 2.0 * daylight)
    daylight_level = daylight
    var twilight: float = 1.0 - clampf(absf(elevation) / 0.48, 0.0, 1.0)
    var night: float = 1.0 - daylight
    player.set_world_illumination(daylight)

    var day_top := Color("#466d8b")
    var dusk_top := Color("#263553")
    var night_top := Color("#080f20")
    var day_horizon := Color("#c9a18a")
    var dusk_horizon := Color("#c17862")
    var night_horizon := Color("#172137")
    var day_ground := Color("#29362c")
    var dusk_ground := Color("#2a1d25")
    var night_ground := Color("#080d16")
    var day_ground_horizon := Color("#6e7966")
    var dusk_ground_horizon := Color("#624050")
    var night_ground_horizon := Color("#111929")

    # Ambient color and energy can change smoothly every frame without
    # requiring the sky's reflection/radiance cubemap to be regenerated.
    world_environment.ambient_light_color = Color("#182237").lerp(Color("#66504c"), twilight).lerp(Color("#b2c1ad"), daylight)
    world_environment.ambient_light_energy = lerpf(0.08, 0.68, daylight)

    # Update the visible sky and its low-resolution radiance map once per
    # second. The sun itself is excluded from sky rendering above.
    sky_update_accumulator += delta
    if sky_update_accumulator >= 1.0:
        sky_update_accumulator = fmod(sky_update_accumulator, 1.0)
        sky_material.sky_top_color = night_top.lerp(dusk_top, twilight).lerp(day_top, daylight)
        sky_material.sky_horizon_color = night_horizon.lerp(dusk_horizon, twilight).lerp(day_horizon, daylight)
        sky_material.ground_bottom_color = night_ground.lerp(dusk_ground, twilight).lerp(day_ground, daylight)
        sky_material.ground_horizon_color = night_ground_horizon.lerp(dusk_ground_horizon, twilight).lerp(day_ground_horizon, daylight)
        sky_material.sky_energy_multiplier = lerpf(0.24, 1.0, daylight)
        sky_material.ground_energy_multiplier = lerpf(0.16, 1.0, daylight)
    world_environment.tonemap_exposure = lerpf(0.76, 1.0, daylight)
    world_environment.adjustment_saturation = lerpf(0.84, 1.08, daylight)

    sun.rotation_degrees = Vector3(-65.0 * elevation, -35.0 + cos(angle) * 70.0, 0)
    sun.light_color = Color("#9ab7e8").lerp(Color("#e98d68"), twilight).lerp(Color("#fff0d0"), daylight)
    sun.light_energy = 1.35 * daylight
    sun.shadow_enabled = daylight > 0.035

    # Keep a bounded lighting budget for mobile GPUs: twelve nearby street
    # lamps and six nearby window/sign lights illuminate the visible block.
    var lamp_distances: Array[float] = []
    for lamp in lamps:
        lamp_distances.append(lamp.global_position.distance_to(player.global_position))
    lamp_distances.sort()
    var active_lamp_distance := 0.0
    if not lamp_distances.is_empty():
        active_lamp_distance = lamp_distances[mini(11, lamp_distances.size() - 1)]
    for lamp in lamps:
        var distance_to_player: float = lamp.global_position.distance_to(player.global_position)
        lamp.light_energy = 0.48 * night if distance_to_player <= active_lamp_distance + 0.01 else 0.0

    var accent_distances: Array[float] = []
    for light in accent_lights:
        accent_distances.append(light.global_position.distance_to(player.global_position))
    accent_distances.sort()
    var active_accent_distance := 0.0
    if not accent_distances.is_empty():
        active_accent_distance = accent_distances[mini(5, accent_distances.size() - 1)]
    for light in accent_lights:
        var distance_to_player: float = light.global_position.distance_to(player.global_position)
        var source_energy: float = float(light.get_meta("night_energy", 0.0))
        light.light_energy = source_energy * night if distance_to_player <= active_accent_distance + 0.01 else 0.0
    if lamp_glow_material != null:
        lamp_glow_material.emission_energy_multiplier = night * 1.8
    for window_material in window_glow_materials:
        window_material.emission_energy_multiplier = lerpf(0.08, 1.9, night)
    for sign_material in sign_glow_materials:
        sign_material.emission_energy_multiplier = lerpf(0.10, 2.25, night)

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

func _load_surface_textures() -> void:
    var atlas_texture := load("res://assets/textures/world_surface_atlas.png") as Texture2D
    if atlas_texture == null:
        push_warning("World surface atlas not found; using procedural fallback materials.")
        return
    var atlas_image: Image = atlas_texture.get_image()
    if atlas_image == null or atlas_image.get_width() < 128 or atlas_image.get_height() < 128:
        push_warning("World surface atlas has invalid dimensions.")
        return

    _create_surface_texture(atlas_image, Rect2i(0, 0, 64, 64), "plaster", 0.72)
    _create_surface_texture(atlas_image, Rect2i(64, 0, 64, 64), "asphalt", 0.34)
    _create_surface_texture(atlas_image, Rect2i(0, 64, 64, 64), "grass", 0.68)
    _create_surface_texture(atlas_image, Rect2i(64, 64, 64, 64), "terracotta", 0.82)

func _create_surface_texture(atlas_image: Image, region: Rect2i,
        texture_name: String, bump_scale: float) -> void:
    var tile: Image = atlas_image.get_region(region)
    tile.generate_mipmaps()
    surface_textures[texture_name] = ImageTexture.create_from_image(tile)

    var bump := tile.duplicate()
    bump.convert(Image.FORMAT_L8)
    bump.bump_map_to_normal_map(bump_scale)
    bump.generate_mipmaps()
    surface_normal_textures[texture_name] = ImageTexture.create_from_image(bump)

func _apply_surface_texture(material: StandardMaterial3D, texture_name: String) -> void:
    if not surface_textures.has(texture_name):
        return
    material.albedo_texture = surface_textures[texture_name] as Texture2D
    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
    material.texture_repeat = true
    material.uv1_triplanar = true
    material.uv1_world_triplanar = true
    material.uv1_triplanar_sharpness = 12.0
    material.uv1_scale = Vector3(0.28, 0.28, 0.28)
    if surface_normal_textures.has(texture_name):
        material.normal_enabled = true
        material.normal_texture = surface_normal_textures[texture_name] as Texture2D
        material.normal_scale = 0.24

func _create_pixel_art_texture() -> void:
    # A tiny seamless ordered-dither tile gives every procedural surface a
    # restrained, nearest-filtered pixel texture without adding image assets.
    var bayer := [
        [0, 48, 12, 60, 3, 51, 15, 63],
        [32, 16, 44, 28, 35, 19, 47, 31],
        [8, 56, 4, 52, 11, 59, 7, 55],
        [40, 24, 36, 20, 43, 27, 39, 23],
        [2, 50, 14, 62, 1, 49, 13, 61],
        [34, 18, 46, 30, 33, 17, 45, 29],
        [10, 58, 6, 54, 9, 57, 5, 53],
        [42, 26, 38, 22, 41, 25, 37, 21]
    ]
    var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
    for y in range(8):
        for x in range(8):
            # Expand each Bayer cell into a 2x2 block. The stronger four-tone
            # ramp reads as deliberate pixel-art dithering, not fine grey noise.
            var source_x: int = x >> 1
            var source_y: int = y >> 1
            var threshold: float = float(bayer[source_y][source_x]) / 63.0
            var shade: float = 0.76 + 0.24 * threshold
            image.set_pixel(x, y, Color(shade, shade, shade, 1.0))
    pixel_art_texture = ImageTexture.create_from_image(image)

func _mat(color: Color, roughness := 0.9, metallic := 0.0) -> StandardMaterial3D:
    var key: String = "%s|%.3f|%.3f" % [color.to_html(true), roughness, metallic]
    if _material_cache.has(key):
        return _material_cache[key] as StandardMaterial3D

    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = roughness
    material.metallic = metallic
    material.albedo_texture = pixel_art_texture
    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
    material.texture_repeat = true
    # Larger texel blocks make the procedural surfaces read as pixel-art
    # material rather than high-frequency dithering.
    material.uv1_scale = Vector3(2.0, 2.0, 2.0)
    # Toon diffuse shading and a restrained rim keep the 3D environment within
    # the same illustrated visual language as the untouched pixel-art sprites.
    material.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
    material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
    material.rim_enabled = true
    material.rim = 0.10
    material.rim_tint = 0.18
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
