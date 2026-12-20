class_name StreetFurnitureBuilder
extends RefCounted

const CITY_LIMIT := WorldGenerationPlan.CITY_LIMIT
const CITY_LANES := WorldGenerationPlan.CITY_LANES
var context: WorldGenerationContext


func configure(generation_context: WorldGenerationContext) -> void:
    context = generation_context


func _box(parent: Node3D, pos: Vector3, size: Vector3, material: Material, node_name: String = "Box") -> MeshInstance3D:
    return context.box(parent, pos, size, material, node_name)


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, node_name: String) -> MeshInstance3D:
    return context.create_mesh(parent, mesh, pos, material, node_name)


func _mat(color: Color, roughness: float = 0.9, metallic: float = 0.0) -> StandardMaterial3D:
    return context.mat(color, roughness, metallic)


func _add_world_interactable(parent: Node3D, local_position: Vector3, action_id: String,
        title: String, message: String, target: Node = null) -> void:
    context.add_interactable(parent, local_position, action_id, title, message, target)


func _street_segments(crossing_half_width: float) -> Array[Vector2]:
    return WorldGenerationPlan.street_segments(crossing_half_width)


func _is_park_internal_street_segment(lane: float, segment: Vector2) -> bool:
    return WorldGenerationPlan.is_park_internal_street_segment(lane, segment)


func get_tree() -> SceneTree:
    return context.world_root.get_tree()


func add_child(node: Node) -> void:
    context.world_root.add_child(node)


func _make_noticeboard(world_position: Vector3) -> void:
    var board := Node3D.new()
    board.name = "ParkNoticeboard"
    board.add_to_group("world_streamable_root")
    board.position = world_position
    _register_level_prop(board, Vector2(1.82, 0.42), "park")
    context.world_root.add_child(board)
    var timber := _mat(Color("#684b35"), 0.9)
    var paper := _mat(Color("#dfd2b5"), 0.98)
    var iron := _mat(Color("#343c3a"), 0.55, 0.45)
    for side in [-1.0, 1.0]:
        _box(board, Vector3(side * 0.72, 0.88, 0.0), Vector3(0.12, 1.75, 0.12), timber, "NoticeboardPost")
        var foot := _mesh(board, CylinderMesh.new(), Vector3(side * 0.72, 0.12, 0.0), iron, "NoticeboardFoot")
        foot.scale = Vector3(1.2, 0.25, 1.2)
    _box(board, Vector3(0.0, 1.58, 0.0), Vector3(1.62, 0.12, 0.16), timber, "NoticeboardCap")
    _box(board, Vector3(0.0, 1.05, -0.06), Vector3(1.48, 0.92, 0.10), paper, "NoticeboardPaper")
    for sheet_x in [-0.42, 0.0, 0.40]:
        var sheet_color := Color("#eee2c7") if sheet_x != 0.0 else Color("#c9d5c4")
        _box(board, Vector3(sheet_x, 1.08, -0.125), Vector3(0.28, 0.58, 0.018),
            _mat(sheet_color, 1.0), "NoticeSheet")
        var pin := _mesh(board, SphereMesh.new(), Vector3(sheet_x, 1.34, -0.15), iron, "NoticePin")
        pin.scale = Vector3(0.045, 0.045, 0.025)
    _add_world_interactable(board, Vector3(0.0, 1.0, -0.65), "noticeboard",
        "Доска объявлений", "Рынок до 18:00; вечером у церкви будет музыка.")

func _is_near_road_or_sidewalk(position: Vector3, clearance: float = 1.0) -> bool:
    return _footprint_near_road_or_sidewalk(position, Vector2.ZERO, 0.0, clearance)

func _footprint_near_road_or_sidewalk(
    position: Vector3,
    footprint: Vector2,
    rotation_y: float,
    clearance: float
) -> bool:
    var half_x := absf(cos(rotation_y)) * footprint.x * 0.5
    half_x += absf(sin(rotation_y)) * footprint.y * 0.5
    var half_z := absf(sin(rotation_y)) * footprint.x * 0.5
    half_z += absf(cos(rotation_y)) * footprint.y * 0.5
    var protected_half_width := 5.125 + clearance
    var road_segments := _street_segments(protected_half_width)
    for lane in WorldGenerationPlan.CITY_LANES:
        for segment in road_segments:
            if _is_park_internal_street_segment(float(lane), segment):
                continue
            var north_south_crosses := (
                absf(position.x - float(lane)) <= protected_half_width + half_x
                and position.z + half_z >= segment.x
                and position.z - half_z <= segment.y
            )
            var east_west_crosses := (
                absf(position.z - float(lane)) <= protected_half_width + half_z
                and position.x + half_x >= segment.x
                and position.x - half_x <= segment.y
            )
            if north_south_crosses or east_west_crosses:
                return true
    return false

func _intervals_overlap(a_min: float, a_max: float, b_min: float, b_max: float) -> bool:
    return a_max >= b_min and b_max >= a_min

func _park_flowerbed_centers() -> Array[Vector2]:
    var centers: Array[Vector2] = []
    for side in [-1.0, 1.0]:
        for offset in [-23.0, -19.0, -11.0, -7.0, 7.0, 11.0, 19.0, 23.0]:
            # Keep the southwest corner clear for the playground.
            if side < 0.0 and (is_equal_approx(offset, -23.0) or is_equal_approx(offset, -19.0)):
                continue
            centers.append(Vector2(side * 23.0, offset))
    centers.append(Vector2(-19.0, 7.0))
    centers.append(Vector2(19.0, -7.0))
    return centers

func _is_park_flowerbed_overlap(position: Vector3, footprint: Vector2, clearance: float = 0.10) -> bool:
    var local_x := position.x - 54.0
    var local_z := position.z - 54.0
    var half_x := footprint.x * 0.5 + clearance
    var half_z := footprint.y * 0.5 + clearance
    for bed_center in _park_flowerbed_centers():
        var overlaps_x := absf(local_x - bed_center.x) <= half_x + 1.20
        var overlaps_z := absf(local_z - bed_center.y) <= half_z + 1.90
        if overlaps_x and overlaps_z:
            return true
    return false

func _is_park_path_overlap(position: Vector3, footprint: Vector2, clearance: float = 0.12) -> bool:
    var local_x := position.x - 54.0
    var local_z := position.z - 54.0
    var half_x := footprint.x * 0.5 + clearance
    var half_z := footprint.y * 0.5 + clearance

    if local_x + half_x < -31.0 or local_x - half_x > 31.0             or local_z + half_z < -31.0 or local_z - half_z > 31.0:
        return false

    # Main cross, secondary cross, perimeter loop and the central paved plaza.
    if absf(local_x) <= 1.4 + half_x or absf(local_z) <= 1.4 + half_z:
        return true
    if _intervals_overlap(local_z - half_z, local_z + half_z, -28.0, -26.0)             or _intervals_overlap(local_z - half_z, local_z + half_z, 26.0, 28.0):
        if _intervals_overlap(local_x - half_x, local_x + half_x, -27.0, 27.0):
            return true
    if _intervals_overlap(local_x - half_x, local_x + half_x, -28.0, -26.0)             or _intervals_overlap(local_x - half_x, local_x + half_x, 26.0, 28.0):
        if _intervals_overlap(local_z - half_z, local_z + half_z, -27.0, 27.0):
            return true

    for path_offset in [-15.0, 15.0]:
        if _intervals_overlap(local_x - half_x, local_x + half_x, path_offset - 1.0, path_offset + 1.0):
            if _intervals_overlap(local_z - half_z, local_z + half_z, -27.0, 27.0):
                return true
        if _intervals_overlap(local_z - half_z, local_z + half_z, path_offset - 1.0, path_offset + 1.0):
            if _intervals_overlap(local_x - half_x, local_x + half_x, -27.0, 27.0):
                return true

    return (
        _intervals_overlap(local_x - half_x, local_x + half_x, -5.75, 5.75)
        and _intervals_overlap(local_z - half_z, local_z + half_z, -5.75, 5.75)
    )

func _is_park_playground_overlap(position: Vector3, footprint: Vector2, clearance: float = 0.12) -> bool:
    var local_x := position.x - 54.0
    var local_z := position.z - 54.0
    var half_x := footprint.x * 0.5 + clearance
    var half_z := footprint.y * 0.5 + clearance
    return (
        _intervals_overlap(local_x - half_x, local_x + half_x, -25.5, -16.5)
        and _intervals_overlap(local_z - half_z, local_z + half_z, -25.0, -17.0)
    )

func _register_level_prop(root: Node3D, footprint: Vector2, category: String) -> void:
    root.add_to_group("map_placed_prop")
    root.set_meta("placement_footprint", footprint)
    root.set_meta("placement_category", category)

func get_level_layout_audit() -> Dictionary:
    var violations: Array[String] = []
    var category_counts: Dictionary = {"street": 0, "park": 0, "flowerbed": 0, "playground": 0}
    var prop_nodes := get_tree().get_nodes_in_group("map_placed_prop")
    for value in prop_nodes:
        var prop := value as Node3D
        if prop == null or not is_instance_valid(prop):
            continue
        var footprint: Vector2 = prop.get_meta("placement_footprint", Vector2(1.0, 1.0))
        var category := String(prop.get_meta("placement_category", "unknown"))
        if category_counts.has(category):
            category_counts[category] = int(category_counts[category]) + 1
        if absf(prop.global_position.x) > WorldGenerationPlan.CITY_LIMIT or absf(prop.global_position.z) > WorldGenerationPlan.CITY_LIMIT:
            violations.append("%s is outside the playable city bounds" % prop.name)
            continue
        if category == "street" and _footprint_near_road_or_sidewalk(
                prop.global_position, footprint, prop.global_rotation.y, 0.12):
            violations.append("%s intersects a carriageway, curb or sidewalk" % prop.name)
        elif category != "street" and category != "unknown" and _is_park_path_overlap(prop.global_position, footprint):
            violations.append("%s blocks a park path or plaza" % prop.name)
        if category == "park" and _is_park_flowerbed_overlap(prop.global_position, footprint):
            violations.append("%s overlaps a park flowerbed" % prop.name)
        if category == "park" and _is_park_playground_overlap(prop.global_position, footprint):
            violations.append("%s overlaps the playground clearance zone" % prop.name)
        if prop.is_in_group("street_bench"):
            violations.append("%s is a bench outside a designated public seating zone" % prop.name)
        if prop.is_in_group("park_bench"):
            if category != "park" or String(prop.get_meta("bench_zone", "")) != "public_park":
                violations.append("%s has no valid public-park seating designation" % prop.name)
            if prop.get_parent() == null or not prop.get_parent().is_in_group("city_park"):
                violations.append("%s is not parented to the designated public park" % prop.name)
            if absf(prop.global_position.x - 54.0) > 29.0 or absf(prop.global_position.z - 54.0) > 29.0:
                violations.append("%s is outside the public park seating area" % prop.name)
        if category == "flowerbed" and _is_park_playground_overlap(prop.global_position, footprint):
            violations.append("%s overlaps the playground" % prop.name)
        if category == "playground" and _is_park_flowerbed_overlap(prop.global_position, footprint):
            violations.append("%s overlaps a park flowerbed" % prop.name)

        if category == "street":
            for house_value in get_tree().get_nodes_in_group("city_house"):
                var house := house_value as Node3D
                if house == null or not is_instance_valid(house):
                    continue
                var house_footprint: Vector2 = house.get_meta("footprint", Vector2(6.0, 6.0))
                var local := house.to_local(prop.global_position)
                if absf(local.x) <= house_footprint.x * 0.5 + footprint.x * 0.25                         and absf(local.z) <= house_footprint.y * 0.5 + footprint.y * 0.25:
                    violations.append("%s overlaps the footprint of %s" % [prop.name, house.name])
                    break

    var vehicle_nodes := get_tree().get_nodes_in_group("map_placed_vehicle")
    for vehicle_value in vehicle_nodes:
        var vehicle := vehicle_value as Node3D
        if vehicle == null or not is_instance_valid(vehicle):
            continue
        var vehicle_parent := vehicle.get_parent()
        var local_position := vehicle.position
        var vehicle_type := String(vehicle.get_meta("vehicle_type", "car"))
        var valid_slot := false
        if vehicle_parent != null and vehicle_parent.is_in_group("city_public_parking"):
            for slot_x in [-6.0, -3.0, 0.0, 3.0, 6.0]:
                for slot_z in [-6.8, 6.8]:
                    if absf(local_position.x - slot_x) <= 0.46 and absf(local_position.z - slot_z) <= 0.70:
                        valid_slot = true
        elif vehicle_parent != null and vehicle_parent.is_in_group("city_hospital"):
            if vehicle_type == "ambulance":
                valid_slot = absf(local_position.x + 8.4) <= 1.05 and absf(local_position.z + 9.9) <= 1.20
            else:
                for slot_x in [-0.6, 4.2]:
                    if absf(local_position.x - slot_x) <= 0.19 and absf(local_position.z + 10.0) <= 0.60:
                        valid_slot = true
        if not valid_slot:
            violations.append("%s is not inside a designated parking bay or ambulance pad" % vehicle.name)

    for tree_value in get_tree().get_nodes_in_group("world_tree"):
        var tree_root := tree_value as Node3D
        if tree_root == null or not is_instance_valid(tree_root):
            continue
        var tree_position := tree_root.global_position
        if tree_position.x >= 24.0 and tree_position.x <= 84.0 \
                and tree_position.z >= 24.0 and tree_position.z <= 84.0:
            if _is_park_path_overlap(tree_position, Vector2(3.0, 3.0), 0.10):
                violations.append("%s blocks a park path or plaza" % tree_root.name)
            if _is_park_flowerbed_overlap(tree_position, Vector2(3.0, 3.0), 0.10):
                violations.append("%s overlaps a park flowerbed" % tree_root.name)
            if _is_park_playground_overlap(tree_position, Vector2(3.0, 3.0), 0.10):
                violations.append("%s overlaps the playground" % tree_root.name)

    return {
        "valid": violations.is_empty(),
        "prop_count": prop_nodes.size(),
        "vehicle_count": vehicle_nodes.size(),
        "category_counts": category_counts,
        "violations": violations
    }

func _is_inside_other_house(position: Vector3, excluded_house: Node3D, padding: float) -> bool:
    for candidate in get_tree().get_nodes_in_group("city_house"):
        if candidate == excluded_house or not (candidate is Node3D):
            continue
        var house := candidate as Node3D
        var footprint: Vector2 = house.get_meta("footprint", Vector2(6.0, 6.0))
        var local_position: Vector3 = house.to_local(position)
        if absf(local_position.x) <= footprint.x * 0.5 + padding \
                and absf(local_position.z) <= footprint.y * 0.5 + padding:
            return true
    return false

func build() -> void:
    await _build_park_props()
    await _make_residential_frontage_props()


func build_region(region_root: Node3D, bounds: AABB) -> void:
    if bounds.has_point(Vector3(54.0, 0.0, 54.0)):
        await _build_park_props()
    await _make_residential_frontage_props(region_root)


func _build_park_props() -> void:
    var metal := _mat(Color("#394746"), 0.48, 0.55)
    var stone := _mat(Color("#888477"), 0.95)
    var soil := _mat(Color("#493d30"), 1.0)
    var leaves := [_mat(Color("#476c3c")), _mat(Color("#5c8045")), _mat(Color("#718d4d"))]
    var park_center := Vector2(54.0, 54.0)

    var planter_positions: Array[Vector3] = [
        Vector3(park_center.x + 8.2, 0.0, park_center.y + 3.0),
        Vector3(park_center.x - 8.2, 0.0, park_center.y - 3.0),
        Vector3(park_center.x - 3.0, 0.0, park_center.y + 8.2),
        Vector3(park_center.x + 3.0, 0.0, park_center.y - 8.2)
    ]
    for prop_position in planter_positions:
        if not _is_near_road_or_sidewalk(prop_position, 1.0):
            _make_planter(prop_position, stone, soil, leaves)
        await get_tree().process_frame

    var bin_positions: Array[Vector3] = [
        Vector3(park_center.x + 2.8, 0.0, park_center.y + 8.2),
        Vector3(park_center.x - 2.8, 0.0, park_center.y - 8.2),
        Vector3(park_center.x + 8.2, 0.0, park_center.y - 2.8),
        Vector3(park_center.x - 8.2, 0.0, park_center.y + 2.8)
    ]
    for prop_position in bin_positions:
        if not _is_near_road_or_sidewalk(prop_position, 1.0):
            _make_trash_bin(prop_position, metal, stone)
        await get_tree().process_frame

    var board_position := Vector3(park_center.x - 8.6, 0.0, park_center.y - 8.6)
    if not _is_near_road_or_sidewalk(board_position, 1.0):
        _make_noticeboard(board_position)
    await get_tree().process_frame


func _make_residential_frontage_props(region_root: Node3D = null) -> void:
    var houses: Array[Node] = []
    if is_instance_valid(region_root):
        for house_value in get_tree().get_nodes_in_group("city_house"):
            if region_root.is_ancestor_of(house_value):
                houses.append(house_value)
    else:
        houses = get_tree().get_nodes_in_group("city_house")
    houses.sort_custom(func(a: Node, b: Node) -> bool:
        return int(a.get_meta("house_index", 0)) < int(b.get_meta("house_index", 0))
    )
    var mailbox_count := 0
    var bin_count := 0
    var hydrant_count := 0
    var newspaper_count := 0
    var bike_rack_count := 0
    var metal := _mat(Color("#394746"), 0.48, 0.55)
    var stone := _mat(Color("#888477"), 0.95)

    var fallback_index := 0
    for house_value in houses:
        var house := house_value as Node3D
        if not is_instance_valid(house):
            continue
        var index := int(house.get_meta("house_index", fallback_index))
        fallback_index += 1
        var footprint: Vector2 = house.get_meta("footprint", Vector2(6.0, 6.0))
        var front_wall := house.to_global(Vector3(0.0, 0.0, -footprint.y * 0.5 - 0.05))
        var outward := -house.global_transform.basis.z.normalized()
        var right := house.global_transform.basis.x.normalized()
        var rotation_y: float = house.rotation.y
        var free_side: float = -float(house.get_meta("garage_side", -1.0))

        # Keep the full sidewalk clear, but use the narrow frontage strip
        # between the pavement edge and the building instead of hiding props
        # deep inside residential lots.
        if index % 5 == 0:
            var mailbox_position: Vector3 = front_wall + outward * 0.95 + right * footprint.x * 0.30 * free_side
            mailbox_position.y = 0.0
            if not _footprint_near_road_or_sidewalk(mailbox_position, Vector2(0.72, 0.62), rotation_y, 0.12) and not _is_inside_other_house(mailbox_position, house, 0.25):
                _make_mailbox(mailbox_position, rotation_y, metal)
                mailbox_count += 1
        if index % 7 == 2:
            var bin_position: Vector3 = front_wall + outward * 1.05 - right * footprint.x * 0.28 * free_side
            bin_position.y = 0.0
            if not _footprint_near_road_or_sidewalk(bin_position, Vector2(0.80, 0.80), rotation_y, 0.12) and not _is_inside_other_house(bin_position, house, 0.30):
                _make_trash_bin(bin_position, metal, stone)
                bin_count += 1
        if index % 11 == 6:
            var hydrant_position: Vector3 = front_wall + outward * 1.10 + right * footprint.x * 0.12
            hydrant_position.y = 0.0
            if not _footprint_near_road_or_sidewalk(hydrant_position, Vector2(0.55, 0.55), rotation_y, 0.12) and not _is_inside_other_house(hydrant_position, house, 0.20):
                _make_hydrant(hydrant_position, rotation_y, metal)
                hydrant_count += 1
        if index % 13 == 8:
            var newspaper_position: Vector3 = front_wall + outward * 1.00 - right * footprint.x * 0.10
            newspaper_position.y = 0.0
            if not _footprint_near_road_or_sidewalk(newspaper_position, Vector2(0.72, 0.58), rotation_y, 0.12) and not _is_inside_other_house(newspaper_position, house, 0.20):
                _make_newspaper_box(newspaper_position, rotation_y, metal)
                newspaper_count += 1
        if index % 17 == 10:
            var rack_position: Vector3 = front_wall + outward * 1.35 + right * footprint.x * 0.28
            rack_position.y = 0.0
            if not _footprint_near_road_or_sidewalk(rack_position, Vector2(1.60, 0.52), rotation_y, 0.12) and not _is_inside_other_house(rack_position, house, 0.25):
                _make_bike_rack(rack_position, rotation_y, metal)
                bike_rack_count += 1
        await get_tree().process_frame

    print("STREET_FURNITURE mailboxes=%d bins=%d hydrants=%d newspapers=%d bike_racks=%d" % [
        mailbox_count, bin_count, hydrant_count, newspaper_count, bike_rack_count
    ])

func _make_mailbox(position: Vector3, rotation_y: float, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "ResidentialMailbox"
    root.add_to_group("world_streamable_root")
    root.position = position
    root.rotation.y = rotation_y
    root.add_to_group("street_mailbox")
    _register_level_prop(root, Vector2(0.72, 0.62), "street")
    context.world_root.add_child(root)

    var post := CylinderMesh.new()
    post.top_radius = 0.045
    post.bottom_radius = 0.07
    post.height = 0.92
    post.radial_segments = 6
    _mesh(root, post, Vector3(0.0, 0.46, 0.0), metal, "MailboxPost")
    _box(root, Vector3(0.0, 1.12, 0.0), Vector3(0.58, 0.48, 0.44),
        metal, "MailboxBody")
    _box(root, Vector3(0.0, 1.17, -0.235), Vector3(0.34, 0.055, 0.025),
        _mat(Color("#171d1b")), "MailboxSlot")
    _box(root, Vector3(0.0, 1.42, 0.0), Vector3(0.62, 0.07, 0.48),
        _mat(Color("#66716c"), 0.48, 0.45), "MailboxCap")
    _add_world_interactable(root, Vector3(0.0, 1.12, -0.42), "mailbox",
        "Почтовый ящик", "В почтовом ящике что-то лежит.")

func _make_hydrant(position: Vector3, rotation_y: float, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "StreetFireHydrant"
    root.add_to_group("world_streamable_root")
    root.position = position
    root.rotation.y = rotation_y
    root.add_to_group("street_hydrant")
    _register_level_prop(root, Vector2(0.55, 0.55), "street")
    context.world_root.add_child(root)
    var red := _mat(Color("#a43f32"), 0.72)
    var dark := _mat(Color("#303a39"), 0.55, 0.35)
    var body := CylinderMesh.new()
    body.top_radius = 0.13
    body.bottom_radius = 0.18
    body.height = 0.58
    body.radial_segments = 8
    _mesh(root, body, Vector3(0.0, 0.36, 0.0), red, "HydrantBody")
    var cap := CylinderMesh.new()
    cap.top_radius = 0.13
    cap.bottom_radius = 0.13
    cap.height = 0.12
    cap.radial_segments = 8
    _mesh(root, cap, Vector3(0.0, 0.68, 0.0), red, "HydrantCap")
    _box(root, Vector3(0.0, 0.30, 0.0), Vector3(0.40, 0.10, 0.40), dark, "HydrantFoot")
    for side in [-1.0, 1.0]:
        var outlet := CylinderMesh.new()
        outlet.top_radius = 0.07
        outlet.bottom_radius = 0.09
        outlet.height = 0.18
        outlet.radial_segments = 7
        var outlet_node := _mesh(root, outlet, Vector3(side * 0.18, 0.43, 0.0), red, "HydrantOutlet")
        outlet_node.rotation.z = PI * 0.5
    _add_world_interactable(root, Vector3(0.0, 0.75, -0.32), "hydrant",
        "Гидрант", "Пожарный гидрант исправен.")

func _make_newspaper_box(position: Vector3, rotation_y: float, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "StreetNewspaperBox"
    root.add_to_group("world_streamable_root")
    root.position = position
    root.rotation.y = rotation_y
    root.add_to_group("street_newspaper_box")
    _register_level_prop(root, Vector2(0.72, 0.58), "street")
    context.world_root.add_child(root)
    var body := _mat(Color("#bd4938"), 0.78)
    var paper := _mat(Color("#e6d7b7"), 0.95)
    _box(root, Vector3(0.0, 0.58, 0.0), Vector3(0.56, 0.78, 0.42), body, "NewspaperCabinet")
    _box(root, Vector3(0.0, 1.00, 0.0), Vector3(0.62, 0.10, 0.48), metal, "NewspaperCap")
    _box(root, Vector3(0.0, 0.70, -0.218), Vector3(0.30, 0.045, 0.025), paper, "NewspaperSlot")
    _add_world_interactable(root, Vector3(0.0, 0.62, -0.34), "newspaper_box",
        "Газетный киоск", "В ящике лежит свежая газета.")

func _make_bike_rack(position: Vector3, rotation_y: float, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "StreetBikeRack"
    root.add_to_group("world_streamable_root")
    root.position = position
    root.rotation.y = rotation_y
    root.add_to_group("street_bike_rack")
    _register_level_prop(root, Vector2(1.60, 0.52), "street")
    context.world_root.add_child(root)
    for x in [-0.55, 0.0, 0.55]:
        var hoop := TorusMesh.new()
        hoop.inner_radius = 0.16
        hoop.outer_radius = 0.22
        hoop.rings = 5
        hoop.ring_segments = 8
        var hoop_node := _mesh(root, hoop, Vector3(x, 0.34, 0.0), metal, "BikeRackHoop")
        hoop_node.rotation.x = PI * 0.5
    _box(root, Vector3(0.0, 0.08, 0.0), Vector3(1.45, 0.10, 0.16), metal, "BikeRackBase")
    _add_world_interactable(root, Vector3(0.0, 0.48, -0.30), "bike_rack",
        "Велопарковка", "Здесь можно пристегнуть велосипед.")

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

func make_bench(parent: Node3D, position: Vector3, rotation_y: float, wood: Material,
        dark_wood: Material, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "SlattedCastIronBench"
    root.position = position
    root.rotation.y = rotation_y
    root.add_to_group("park_bench")
    root.set_meta("bench_zone", "public_park")
    _register_level_prop(root, Vector2(2.05, 0.90), "park")
    parent.add_child(root)

    _box(root, Vector3(0.0, 0.52, 0.0), Vector3(1.90, 0.14, 0.58),
        wood, "BenchSeat")
    _box(root, Vector3(0.0, 0.92, 0.23), Vector3(1.90, 0.74, 0.13),
        dark_wood, "BenchBack")
    for x in [-0.72, 0.72]:
        _box(root, Vector3(x, 0.29, 0.0), Vector3(0.13, 0.48, 0.48),
            metal, "BenchSupport")
        _box(root, Vector3(x, 0.07, 0.0), Vector3(0.34, 0.08, 0.64),
            metal, "BenchFoot")
    _box(root, Vector3(0.0, 0.42, -0.02), Vector3(1.44, 0.08, 0.08),
        metal, "BenchBrace")
    _add_prop_collision(root, Vector3(0.0, 0.54, 0.03), Vector3(2.0, 1.12, 0.72))
    _add_world_interactable(root, Vector3(0.0, 0.24, -0.88),
        "bench", "Скамейка", "Вы присели и перевели дыхание.")

func _make_planter(position: Vector3, stone: Material, soil: Material,
        leaves: Array) -> Node3D:
    var root := Node3D.new()
    root.name = "FlowerPlanter"
    root.add_to_group("world_streamable_root")
    root.position = position
    root.add_to_group("street_planter")
    _register_level_prop(root, Vector2(1.30, 1.02), "park")
    context.world_root.add_child(root)
    _box(root, Vector3(0, 0.36, 0), Vector3(1.20, 0.72, 0.92), stone, "PlanterBody")
    _box(root, Vector3(0, 0.75, 0), Vector3(1.08, 0.08, 0.80), soil, "PlanterSoil")
    for i in range(5):
        var x := -0.40 + float(i) * 0.20
        var flower := SphereMesh.new()
        flower.radius = 0.20
        flower.height = 0.38
        var plant := _mesh(root, flower,
            Vector3(x, 0.96 + float(i % 2) * 0.08, 0.0),
            leaves[i % leaves.size()], "PlanterPlant")
        plant.set_meta("preserve_runtime", true)
    _add_prop_collision(root, Vector3(0, 0.42, 0), Vector3(1.30, 0.90, 1.02))
    _add_world_interactable(root, Vector3(0.0, 0.80, -0.54),
        "planter", "Цветочный горшок", "Земля в горшке немного подсохла.", root)
    return root

func _make_trash_bin(position: Vector3, metal: Material, stone: Material) -> Node3D:
    var root := Node3D.new()
    root.name = "RibbedStreetBin"
    root.add_to_group("world_streamable_root")
    root.position = position
    root.add_to_group("street_bin")
    var is_park_bin := position.x >= 24.0 and position.x <= 84.0         and position.z >= 24.0 and position.z <= 84.0
    _register_level_prop(root, Vector2(0.80, 0.80), "park" if is_park_bin else "street")
    context.world_root.add_child(root)

    var body := CylinderMesh.new()
    body.top_radius = 0.27
    body.bottom_radius = 0.31
    body.height = 0.92
    body.radial_segments = 9
    _mesh(root, body, Vector3(0, 0.50, 0), metal, "BinCanister")

    var rim := TorusMesh.new()
    rim.inner_radius = 0.25
    rim.outer_radius = 0.32
    rim.rings = 5
    rim.ring_segments = 9
    _mesh(root, rim, Vector3(0, 0.98, 0), stone, "BinRim")

    var hinge := Node3D.new()
    hinge.name = "BinLidHinge"
    hinge.position = Vector3(0.0, 1.0, -0.20)
    root.add_child(hinge)
    _box(hinge, Vector3(0.0, 0.0, 0.20), Vector3(0.62, 0.09, 0.52),
        stone, "BinLid")
    _box(root, Vector3(0.0, 0.77, -0.292), Vector3(0.24, 0.11, 0.035),
        _mat(Color("#1b2221")), "WasteOpening")
    _box(root, Vector3(0, 0.05, 0), Vector3(0.55, 0.10, 0.55), metal, "BinFoot")
    _add_prop_collision(root, Vector3(0, 0.52, 0), Vector3(0.68, 1.16, 0.68))
    _add_world_interactable(root, Vector3(0.0, 0.92, -0.42),
        "trash_bin", "Мусорный контейнер", "Крышка контейнера закрыта.", hinge)
    return root

func _make_wayfinding_sign(position: Vector3, board_material: Material,
        face_material: Material, metal: Material) -> void:
    var root := Node3D.new()
    root.name = "StreetDirectionSign"
    root.add_to_group("world_streamable_root")
    root.position = position
    context.world_root.add_child(root)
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
