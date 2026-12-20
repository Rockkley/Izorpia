class_name TerrainBuilder
extends RefCounted

const CITY_LIMIT := WorldGenerationPlan.CITY_LIMIT
const CITY_LANES := WorldGenerationPlan.CITY_LANES
var context: WorldGenerationContext


func configure(generation_context: WorldGenerationContext) -> void:
    context = generation_context


func _street_segments(crossing_half_width: float) -> Array[Vector2]:
    return WorldGenerationPlan.street_segments(crossing_half_width)


func _is_park_internal_street_segment(lane: float, segment: Vector2) -> bool:
    return WorldGenerationPlan.is_park_internal_street_segment(lane, segment)


func _box(parent: Node3D, pos: Vector3, size: Vector3, material: Material, node_name: String = "Box") -> MeshInstance3D:
    return context.box(parent, pos, size, material, node_name)


func _mat(color: Color, roughness: float = 0.9, metallic: float = 0.0) -> StandardMaterial3D:
    return context.mat(color, roughness, metallic)


func _surface_mat(color: Color, roughness: float, texture_name: String, metallic: float = 0.0) -> StandardMaterial3D:
    return context.surface_mat(color, roughness, texture_name, metallic)


func _set_loading_progress(message: String, progress: float) -> void:
    context.set_loading_progress(message, progress)


func get_tree() -> SceneTree:
    return context.world_root.get_tree()


func add_child(node: Node) -> void:
    context.world_root.add_child(node)


var surface_library: WorldSurfaceLibrary:
    get:
        return context.surface_library

var ground_tile_count: int:
    get:
        return context.ground_tile_count
    set(value):
        context.ground_tile_count = value

var _surface_lighting_materials: Dictionary:
    get:
        return context.surface_lighting_materials
    set(value):
        context.surface_lighting_materials = value


func build() -> void:
    # Match the brighter park lawn so the city grass shows a readable
    # diffuse response to the player's flashlight.
    var grass := _surface_mat(Color("#66804a"), 1.0, "grass")
    surface_library.apply_light_receiver_profile(grass, 0.92, 0.22)
    # Large horizontal grass receivers use their real flat surface normal;
    # the texture remains visible, but synthetic micro-normals cannot turn
    # a broad area dark when a small moving light crosses it.
    grass.normal_enabled = false
    grass.normal_scale = 0.0
    # Keep collision continuous, but split the render surface into spatial
    # chunks. The single 296 m mesh had an enormous AABB and unreliable local
    # spotlight coverage on mobile.
    var ground_edges: Array[float] = [
        -CITY_LIMIT, -108.0, -54.0, 0.0, 54.0, 108.0, CITY_LIMIT
    ]
    ground_tile_count = 0
    for x_index in range(ground_edges.size() - 1):
        for z_index in range(ground_edges.size() - 1):
            var x0: float = ground_edges[x_index]
            var x1: float = ground_edges[x_index + 1]
            var z0: float = ground_edges[z_index]
            var z1: float = ground_edges[z_index + 1]
            var tile_name := "Ground" if x_index == 3 and z_index == 3 else "GroundTile_%d_%d" % [x_index, z_index]
            var ground_tile := _box(
                context.world_root,
                Vector3((x0 + x1) * 0.5, -0.22, (z0 + z1) * 0.5),
                Vector3(x1 - x0, 0.4, z1 - z0),
                grass,
                tile_name
            )
            ground_tile.layers = 1
            ground_tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            ground_tile.set_meta("ground_tile", true)
            # Keep only the tile beneath the initial player location for stable
            # diagnostics; the other tiles are merged into their local chunks.
            if tile_name == "Ground":
                ground_tile.set_meta("preserve_runtime", true)
            ground_tile_count += 1

    var ground_body := StaticBody3D.new()
    ground_body.position.y = -0.22
    var ground_shape := CollisionShape3D.new()
    var ground_box := BoxShape3D.new()
    ground_box.size = Vector3(CITY_LIMIT * 2.0, 0.4, CITY_LIMIT * 2.0)
    ground_shape.shape = ground_box
    ground_body.add_child(ground_shape)
    context.world_root.add_child(ground_body)
    build_boundary_walls()

    var road := _surface_mat(Color("#807d73"), 0.88, "asphalt")
    # All walkable hard surfaces use an explicit light-receiver profile. The
    # generic stylized material remains non-specular for props and architecture.
    surface_library.apply_light_receiver_profile(road, 0.68, 0.42)
    road.albedo_color = Color("#969287")
    road.normal_enabled = false
    road.roughness = 0.68
    road.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
    road.set_specular(0.42)
    var sidewalk := _surface_mat(Color("#aaa697"), 0.92, "paving")
    surface_library.apply_light_receiver_profile(sidewalk, 0.84, 0.30)
    # Preserve the paver albedo and slab joints while keeping horizontal
    # receiver normals stable for direct light from the player and street lamps.
    sidewalk.normal_enabled = false
    sidewalk.roughness = 0.84
    sidewalk.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
    sidewalk.set_specular(0.30)
    var curb := _surface_mat(Color("#b1aa9b"), 0.94, "paving")
    surface_library.apply_light_receiver_profile(curb, 0.78, 0.32)
    curb.normal_enabled = false
    curb.roughness = 0.78
    curb.set_specular(0.32)

    var lanes: Array = CITY_LANES
    var road_segments: Array[Vector2] = _street_segments(3.4)
    var sidewalk_segments: Array[Vector2] = _street_segments(5.125)
    var curb_segments: Array[Vector2] = _street_segments(3.57)

    for lane in lanes:
        for segment in road_segments:
            if _is_park_internal_street_segment(lane, segment):
                continue
            var z_center: float = (segment.x + segment.y) * 0.5
            var segment_length: float = segment.y - segment.x
            _box(context.world_root, Vector3(lane, 0.005, z_center),
                Vector3(6.8, 0.05, segment_length), road, "NorthSouthRoadSegment")

        for side in [-1.0, 1.0]:
            for segment in sidewalk_segments:
                if _is_park_internal_street_segment(lane, segment):
                    continue
                var z_center: float = (segment.x + segment.y) * 0.5
                var segment_length: float = segment.y - segment.x
                _box(context.world_root, Vector3(lane + side * 4.35, 0.025, z_center),
                    Vector3(1.55, 0.12, segment_length), sidewalk, "NorthSouthSidewalkSegment")
            for segment in curb_segments:
                if _is_park_internal_street_segment(lane, segment):
                    continue
                var z_center: float = (segment.x + segment.y) * 0.5
                var segment_length: float = segment.y - segment.x
                _box(context.world_root, Vector3(lane + side * 3.48, 0.065, z_center),
                    Vector3(0.18, 0.16, segment_length), curb, "NorthSouthCurbSegment")

        for segment in road_segments:
            if _is_park_internal_street_segment(lane, segment):
                continue
            var x_center: float = (segment.x + segment.y) * 0.5
            var segment_length: float = segment.y - segment.x
            _box(context.world_root, Vector3(x_center, 0.005, lane),
                Vector3(segment_length, 0.05, 6.8), road, "EastWestRoadSegment")

        for side in [-1.0, 1.0]:
            for segment in sidewalk_segments:
                if _is_park_internal_street_segment(lane, segment):
                    continue
                var x_center: float = (segment.x + segment.y) * 0.5
                var segment_length: float = segment.y - segment.x
                _box(context.world_root, Vector3(x_center, 0.025, lane + side * 4.35),
                    Vector3(segment_length, 0.12, 1.55), sidewalk, "EastWestSidewalkSegment")
            for segment in curb_segments:
                if _is_park_internal_street_segment(lane, segment):
                    continue
                var x_center: float = (segment.x + segment.y) * 0.5
                var segment_length: float = segment.y - segment.x
                _box(context.world_root, Vector3(x_center, 0.065, lane + side * 3.48),
                    Vector3(segment_length, 0.16, 0.18), curb, "EastWestCurbSegment")
        await get_tree().process_frame
        _set_loading_progress("Прокладка улиц и тротуаров...", 0.10 + 0.04 * float(lanes.find(lane) + 1) / float(lanes.size()))

    # One shared road square per 3x3 crossing and four corner pavement tiles.
    for lane_x in lanes:
        for lane_z in lanes:
            if is_equal_approx(lane_x, 54.0) and is_equal_approx(lane_z, 54.0):
                continue
            _box(context.world_root, Vector3(lane_x, 0.005, lane_z),
                Vector3(6.8, 0.05, 6.8), road, "IntersectionRoad")
            for side_x in [-1.0, 1.0]:
                for side_z in [-1.0, 1.0]:
                    if is_equal_approx(lane_x, 54.0) and is_equal_approx(lane_z, 54.0):
                        continue
                    _box(context.world_root, Vector3(lane_x + side_x * 4.35, 0.025,
                        lane_z + side_z * 4.35),
                        Vector3(1.55, 0.12, 1.55), sidewalk, "IntersectionCornerSidewalk")
                    # A small curb cap connects the two straight kerb runs.
                    _box(context.world_root, Vector3(lane_x + side_x * 3.48, 0.065,
                        lane_z + side_z * 3.48),
                        Vector3(0.18, 0.16, 0.18), curb, "IntersectionCornerCurb")
        await get_tree().process_frame

    # Dashed center markings are drawn only on the road segments, leaving the
    # square junctions clear of duplicate paint geometry.
    var marking := _mat(Color("#d8d0b5"), 0.8).duplicate() as StandardMaterial3D
    surface_library.apply_light_receiver_profile(marking, 0.86, 0.34)
    marking.set_meta("light_receiver_surface", true)
    marking.set_meta("light_receiver_texture", "road_marking")
    for lane in lanes:
        for segment in road_segments:
            if _is_park_internal_street_segment(lane, segment):
                continue
            for offset in range(-60, 61, 12):
                if float(offset) < segment.x or float(offset) > segment.y:
                    continue
                _box(context.world_root, Vector3(lane, 0.045, float(offset)),
                    Vector3(0.16, 0.015, 4.5), marking, "NorthSouthRoadMark")
                _box(context.world_root, Vector3(float(offset), 0.045, lane),
                    Vector3(4.5, 0.015, 0.16), marking, "EastWestRoadMark")
        await get_tree().process_frame

    var crosswalk_material := _mat(Color("#e6e2d5"), 0.86).duplicate() as StandardMaterial3D
    surface_library.apply_light_receiver_profile(crosswalk_material, 0.88, 0.30)
    crosswalk_material.set_meta("light_receiver_surface", true)
    crosswalk_material.set_meta("light_receiver_texture", "crosswalk")
    _surface_lighting_materials = {
        "road": road,
        "sidewalk": sidewalk,
        "curb": curb,
        "marking": marking,
        "crosswalk": crosswalk_material
    }
    # Six wide bars form each zebra crossing on all four approaches.
    for lane_x in lanes:
        for lane_z in lanes:
            if is_equal_approx(lane_x, 54.0) and is_equal_approx(lane_z, 54.0):
                continue
            for side in [-1.0, 1.0]:
                var cross_center_z: float = lane_z + side * 4.70
                var cross_center_x: float = lane_x + side * 4.70
                for stripe in range(6):
                    var stripe_offset: float = (float(stripe) - 2.5) * 0.62
                    _box(context.world_root, Vector3(lane_x, 0.052, cross_center_z + stripe_offset),
                        Vector3(5.75, 0.014, 0.36), crosswalk_material, "CrosswalkZebraNorthSouth")
                    _box(context.world_root, Vector3(cross_center_x + stripe_offset, 0.052, lane_z),
                        Vector3(0.36, 0.014, 5.75), crosswalk_material, "CrosswalkZebraEastWest")
        await get_tree().process_frame


func build_boundary_walls() -> void:
    # Collision-only perimeter: the player cannot walk or fall beyond the map.
    # Walls start slightly inside the ground edge and extend well above the player.
    var wall_center := CITY_LIMIT - 0.42
    var wall_height := 10.0
    var wall_thickness := 0.84
    var wall_specs: Array[Dictionary] = [
        {"name": "WorldBoundary_North", "position": Vector3(0.0, 4.8, -wall_center),
            "size": Vector3(CITY_LIMIT * 2.0 + 2.0, wall_height, wall_thickness)},
        {"name": "WorldBoundary_South", "position": Vector3(0.0, 4.8, wall_center),
            "size": Vector3(CITY_LIMIT * 2.0 + 2.0, wall_height, wall_thickness)},
        {"name": "WorldBoundary_West", "position": Vector3(-wall_center, 4.8, 0.0),
            "size": Vector3(wall_thickness, wall_height, CITY_LIMIT * 2.0 + 2.0)},
        {"name": "WorldBoundary_East", "position": Vector3(wall_center, 4.8, 0.0),
            "size": Vector3(wall_thickness, wall_height, CITY_LIMIT * 2.0 + 2.0)}
    ]
    for spec in wall_specs:
        var wall := StaticBody3D.new()
        wall.name = String(spec["name"])
        wall.position = spec["position"]
        wall.collision_layer = 1
        wall.collision_mask = 1
        wall.add_to_group("world_boundary_wall")
        var shape := CollisionShape3D.new()
        shape.name = "BoundaryCollision"
        var box := BoxShape3D.new()
        box.size = spec["size"]
        shape.shape = box
        wall.add_child(shape)
        context.world_root.add_child(wall)
