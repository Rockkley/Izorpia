class_name WorldBuildingFactory
extends RefCounted

const HOUSE_MESH_FACTORY = preload("res://scripts/house_mesh_factory.gd")
const WALL_COLORS := [Color("#b59b76"), Color("#bba482"), Color("#a2977b"), Color("#c1b197")]
const ROOF_COLORS := [Color("#713f32"), Color("#4e5b60"), Color("#8a5038"), Color("#555348")]

var context: WorldGenerationContext
var accent_lights: Array[OmniLight3D] = []
var _deferred_house_collision_shapes: Dictionary = {}
var window_glow_materials: Array[StandardMaterial3D] = []
var sign_glow_materials: Array[StandardMaterial3D] = []
var _window_material_cache: Dictionary = {}
var _sign_material_cache: Dictionary = {}
var _sconce_material_cache: Dictionary = {}


func configure(generation_context: WorldGenerationContext) -> void:
    context = generation_context


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, node_name: String) -> MeshInstance3D:
    return context.create_mesh(parent, mesh, pos, material, node_name)


func _box(parent: Node3D, pos: Vector3, size: Vector3, material: Material, node_name: String = "Box") -> MeshInstance3D:
    return context.box(parent, pos, size, material, node_name)


func _mat(color: Color, roughness: float = 0.9, metallic: float = 0.0) -> StandardMaterial3D:
    return context.mat(color, roughness, metallic)


func _surface_mat(color: Color, roughness: float, texture_name: String, metallic: float = 0.0) -> StandardMaterial3D:
    return context.surface_mat(color, roughness, texture_name, metallic)


func _roof_surface_mat(color: Color) -> StandardMaterial3D:
    return context.roof_surface_mat(color)


func _add_world_interactable(parent: Node3D, local_position: Vector3, action_id: String,
        title: String, message: String, target: Node = null) -> void:
    context.add_interactable(parent, local_position, action_id, title, message, target)


func add_city_house_async(position_2d: Vector2, index: int) -> void:
    if context.is_generation_cancelled():
        return
    var widths := [5.4, 6.4, 5.8, 7.1, 6.0, 6.8, 5.6, 7.4, 6.2]
    var depths := [5.8, 6.8, 6.2, 7.2, 5.6, 6.5, 7.0, 6.0, 7.4]
    var heights := [3.0, 3.65, 4.15, 3.25, 4.6, 3.1, 3.85, 5.0, 3.45]
    var house := Node3D.new()
    house.name = "House_%02d" % index
    house.add_to_group("city_house")
    house.set_meta("footprint", Vector2(widths[index % widths.size()], depths[index % depths.size()]))
    house.set_meta("house_index", index)
    house.position = Vector3(position_2d.x, 0, position_2d.y)
    var rotations := [0.0, PI * 0.5, PI, -PI * 0.5, 0.12, -0.12, PI * 0.25, -PI * 0.25]
    house.rotation.y = rotations[index % rotations.size()]
    context.world_root.add_child(house)
    await _build_house_async(house, widths[index % widths.size()], depths[index % depths.size()], heights[index % heights.size()], index)


func _yield_house_build_slice() -> bool:
    await context.world_root.get_tree().process_frame
    return not context.is_generation_cancelled()


func _enable_deferred_house_collisions(
    chunk_root_ref: WeakRef,
    chunk_root_id: int
) -> void:
    var chunk_root := chunk_root_ref.get_ref() as Node3D
    if not is_instance_valid(chunk_root):
        _deferred_house_collision_shapes.erase(chunk_root_id)
        return
    # visibility_changed can fire for ancestor visibility changes too. Only
    # enable collisions once this chunk's own visible flag is true.
    if not chunk_root.visible:
        return
    var callback := Callable(self, "_enable_deferred_house_collisions").bind(
        chunk_root_ref, chunk_root_id
    )
    if chunk_root.visibility_changed.is_connected(callback):
        chunk_root.visibility_changed.disconnect(callback)
    var shape_refs: Array = _deferred_house_collision_shapes.get(chunk_root_id, [])
    _deferred_house_collision_shapes.erase(chunk_root_id)
    for shape_ref in shape_refs:
        var collision_shape := shape_ref.get_ref() as CollisionShape3D
        if is_instance_valid(collision_shape):
            collision_shape.disabled = false


func _discard_deferred_house_collisions(chunk_root_id: int) -> void:
    _deferred_house_collision_shapes.erase(chunk_root_id)


func _defer_collision_until_chunk_visible(
    chunk_root: Node3D,
    collision_shape: CollisionShape3D
) -> void:
    if not is_instance_valid(chunk_root) or not is_instance_valid(collision_shape):
        return
    if not chunk_root.has_meta("chunk_coordinates") or chunk_root.visible:
        return
    collision_shape.disabled = true
    _defer_house_collision_until_visible(chunk_root, collision_shape)


func _defer_house_collision_until_visible(
    chunk_root: Node3D,
    collision_shape: CollisionShape3D
) -> void:
    var chunk_root_id := chunk_root.get_instance_id()
    if not _deferred_house_collision_shapes.has(chunk_root_id):
        _deferred_house_collision_shapes[chunk_root_id] = []
        var chunk_root_ref: WeakRef = weakref(chunk_root)
        var reveal_callback := Callable(self, "_enable_deferred_house_collisions").bind(
            chunk_root_ref, chunk_root_id
        )
        if not chunk_root.visibility_changed.is_connected(reveal_callback):
            chunk_root.visibility_changed.connect(reveal_callback)
        var cleanup_callback := Callable(self, "_discard_deferred_house_collisions").bind(
            chunk_root_id
        )
        if not chunk_root.tree_exiting.is_connected(cleanup_callback):
            chunk_root.tree_exiting.connect(cleanup_callback, CONNECT_ONE_SHOT)
    var shape_refs: Array = _deferred_house_collision_shapes[chunk_root_id]
    shape_refs.append(weakref(collision_shape))
    _deferred_house_collision_shapes[chunk_root_id] = shape_refs


func _build_house_async(root: Node3D, width: float, depth: float, height: float, index: int) -> void:
    var wall_texture: String = "brick" if index % 5 == 2 else "plaster"
    var wall_color: Color = WALL_COLORS[index % WALL_COLORS.size()]
    if index % 5 == 3:
        wall_color = wall_color.lerp(Color("#d4a37f"), 0.38)
    elif index % 5 == 4:
        wall_color = wall_color.lerp(Color("#8eaa9a"), 0.32)
    var wall := _surface_mat(wall_color, 0.92, wall_texture)
    var roof := _roof_surface_mat(ROOF_COLORS[index % ROOF_COLORS.size()])
    var roof_alt := _roof_surface_mat(ROOF_COLORS[(index + 1) % ROOF_COLORS.size()].lerp(Color("#8a5038"), 0.22))
    var roof_style: int = index % 5
    var roof_panel_width := 0.0
    var roof_slope := 0.30
    var roof_y: float = height + 0.03
    var shed_wall_eave_y: float = height - 0.04
    var pitched_eave_y: float = height - 0.04
    if roof_style == 3:
        # Match the rotated slab's actual lower plane at both wall eaves.
        var shed_center_y := shed_wall_eave_y + tan(roof_slope) * width * 0.5 + 0.09 / cos(roof_slope)
        roof_y = shed_center_y - 0.18
    elif roof_style != 1:
        roof_slope = [0.46, 0.60, 0.76][posmod(index, 3)]
        # The roof slabs reach the outside wall edges and overlap at the ridge.
        roof_panel_width = width * 0.53 / cos(roof_slope)
        roof_y = pitched_eave_y + sin(roof_slope) * roof_panel_width * 0.5 + cos(roof_slope) * 0.09

    var masonry_mesh: ArrayMesh
    if roof_style == 3:
        masonry_mesh = HOUSE_MESH_FACTORY.create_shed_house_shell(
            width, height, depth, roof_slope, shed_wall_eave_y
        )
    elif roof_style != 1:
        masonry_mesh = HOUSE_MESH_FACTORY.create_house_shell(
            width, height, depth, pitched_eave_y
        )
    else:
        masonry_mesh = HOUSE_MESH_FACTORY.create_house_shell(width, height, depth)

    # These are opaque exterior-only surfaces. Double-sided rendering guards
    # against mobile back-face/winding differences without adding hidden room
    # faces, a floor or a ceiling.
    wall.cull_mode = BaseMaterial3D.CULL_DISABLED
    roof.cull_mode = BaseMaterial3D.CULL_DISABLED
    roof_alt.cull_mode = BaseMaterial3D.CULL_DISABLED

    var trim := _mat(Color("#594b3d"), 0.92)
    var stone := _mat(Color("#c9b99a"), 0.94)
    var dark_stone := _mat(Color("#75624d"), 0.96)
    var wood := _mat(Color("#725039"), 0.9)
    var shutter := _mat(Color("#496254") if index % 2 == 0 else Color("#6b503c"), 0.9)
    var metal := _mat(Color("#343c3a"), 0.5, 0.45)

    var garage_side: float = -1.0 if index % 2 == 0 else 1.0
    # Keep all four exterior wall planes intact. Window and door frames/glass
    # remain independent meshes on the outside; no wall polygons are removed.
    var masonry_instance := _mesh(root, masonry_mesh, Vector3.ZERO, wall, "MasonryBody")
    # The exterior shell is the only residential surface allowed to receive
    # conservative distant LOD. Small facade/roof accessories remain full detail.
    masonry_instance.add_to_group("house_lod_safe")
    var shell_triangles: int = HOUSE_MESH_FACTORY.get_triangle_count(masonry_mesh)
    var roof_wall_overlap := 0.08 if roof_style == 1 else 0.04
    var shell_faces := masonry_mesh.get_faces()
    var shell_max_y := -100000.0
    for vertex in shell_faces:
        shell_max_y = maxf(shell_max_y, vertex.y)
    root.set_meta("house_shell_triangle_count", shell_triangles)
    # Capture source geometry before StaticGeometryBatcher consumes its
    # temporary MeshInstance3D nodes. Runtime audits read these measurements
    # from the house root after the meshes have been merged.
    root.set_meta("house_shell_max_y", shell_max_y)
    root.set_meta("house_roof_audit_captured", false)
    root.set_meta("house_shell_profile", "shed" if roof_style == 3 else "rectangular")
    root.set_meta("house_roof_style", roof_style)
    root.set_meta("house_roof_wall_gap", 0.0)
    root.set_meta("house_roof_overlap", roof_wall_overlap)
    root.set_meta("house_width", width)
    root.set_meta("house_height", height)
    root.set_meta("house_depth", depth)
    root.set_meta("house_roof_slope", roof_slope)
    root.set_meta("house_roof_panel_width", roof_panel_width)
    root.set_meta("house_roof_eave_y", pitched_eave_y)
    root.set_meta("house_roof_center_y", roof_y)
    root.set_meta("house_wall_cull_mode", wall.cull_mode)
    root.set_meta("house_window_transparency", BaseMaterial3D.TRANSPARENCY_DISABLED)
    root.set_meta("house_interior_mesh_count", 0)
    root.set_meta("house_roof_shingle_mesh_count", 0)
    _box(root, Vector3(0, 0.11, 0), Vector3(width + 0.22, 0.22, depth + 0.22), dark_stone, "StoneFoundation")
    _box(root, Vector3(0, 0.25, 0), Vector3(width + 0.12, 0.08, depth + 0.12), stone, "FoundationCap")

    var collision_body := StaticBody3D.new()
    collision_body.name = "BuildingCollision"
    root.add_child(collision_body)
    var collision_shape := CollisionShape3D.new()
    var building_box := BoxShape3D.new()
    building_box.size = Vector3(width, height, depth)
    collision_shape.shape = building_box
    collision_shape.position.y = height * 0.5
    collision_body.add_child(collision_shape)
    # Streamed chunk roots stay hidden until their geometry and cache are ready.
    # Keep their physical shells inactive until the root is revealed, otherwise
    # the player could collide with houses that are not yet rendered.
    _defer_collision_until_chunk_visible(context.world_root, collision_shape)
    if not await _yield_house_build_slice():
        return

    # Layered stone pilasters, corner quoins and cornices break the large flat wall planes.
    for sx in [-1.0, 1.0]:
        for sz in [-1.0, 1.0]:
            _box(root, Vector3(sx * (width * 0.5 - 0.14), height * 0.53,
                sz * (depth * 0.5 - 0.12)), Vector3(0.22, height * 0.93, 0.22),
                stone, "CornerQuoin")
            _box(root, Vector3(sx * (width * 0.5 - 0.15), height - 0.12,
                sz * (depth * 0.5 - 0.12)), Vector3(0.30, 0.16, 0.30),
                dark_stone, "CapitalBlock")

    if not await _yield_house_build_slice():
        return
    _box(root, Vector3(0, height * 0.36, -depth * 0.5 - 0.035),
        Vector3(width - 0.34, 0.075, 0.09), stone, "FrontStringCourse")
    _box(root, Vector3(0, height * 0.36, depth * 0.5 + 0.035),
        Vector3(width - 0.34, 0.075, 0.09), stone, "RearStringCourse")
    _box(root, Vector3(0, height - 0.14, -depth * 0.5 - 0.07),
        Vector3(width + 0.24, 0.22, 0.18), stone, "FrontCornice")
    _box(root, Vector3(0, height - 0.14, depth * 0.5 + 0.07),
        Vector3(width + 0.24, 0.22, 0.18), stone, "RearCornice")
    for side in [-1.0, 1.0]:
        _box(root, Vector3(side * (width * 0.5 + 0.07), height - 0.14, 0),
            Vector3(0.18, 0.22, depth + 0.16), stone, "SideCornice")

    if not await _yield_house_build_slice():
        return
    var roof_triangle_count := 0
    if roof_style == 1:
        var flat_deck := _box(root, Vector3(0, roof_y, 0), Vector3(width + 0.42, 0.22, depth + 0.42),
            roof, "FlatRoofDeck")
        roof_triangle_count = HOUSE_MESH_FACTORY.get_triangle_count(flat_deck.mesh)
        root.set_meta("house_roof_flat_position", flat_deck.position)
        root.set_meta("house_roof_flat_scale", flat_deck.scale)
        root.set_meta("house_roof_flat_box_mesh", flat_deck.mesh is BoxMesh)
        root.set_meta("house_roof_audit_captured", true)
        _box(root, Vector3(0, roof_y + 0.20, -depth * 0.5 - 0.10),
            Vector3(width + 0.48, 0.52, 0.22), stone, "FrontRoofParapet")
        _box(root, Vector3(0, roof_y + 0.20, depth * 0.5 + 0.10),
            Vector3(width + 0.48, 0.52, 0.22), stone, "RearRoofParapet")
        for side in [-1.0, 1.0]:
            _box(root, Vector3(side * (width * 0.5 + 0.10), roof_y + 0.20, 0),
                Vector3(0.22, 0.52, depth + 0.42), stone, "SideRoofParapet")
        _box(root, Vector3(width * 0.27, roof_y + 0.34, depth * 0.18),
            Vector3(0.62, 0.42, 0.62), dark_stone, "RoofVent")
    elif roof_style == 3:
        var shed := _box(root, Vector3(0, roof_y + 0.18, 0),
            Vector3(width + 0.55, 0.18, depth + 0.72), roof, "ShedRoof")
        shed.rotation.z = -roof_slope
        roof_triangle_count = HOUSE_MESH_FACTORY.get_triangle_count(shed.mesh)
        root.set_meta("house_roof_shed_position", shed.position)
        root.set_meta("house_roof_shed_scale", shed.scale)
        root.set_meta("house_roof_shed_rotation", shed.rotation.z)
        root.set_meta("house_roof_shed_box_mesh", shed.mesh is BoxMesh)
        root.set_meta("house_roof_audit_captured", true)
        _box(root, Vector3(0, roof_y - 0.20, -depth * 0.5),
            Vector3(width + 0.12, 0.30, 0.16), dark_stone, "ShedEave")
    else:
        var left := _box(root, Vector3(-width * 0.235, roof_y, 0),
            Vector3(roof_panel_width, 0.18, depth + 0.72), roof, "RoofLeft")
        left.rotation.z = roof_slope
        var right := _box(root, Vector3(width * 0.235, roof_y, 0),
            Vector3(roof_panel_width, 0.18, depth + 0.72), roof, "RoofRight")
        right.rotation.z = -roof_slope
        root.set_meta("house_roof_left_position", left.position)
        root.set_meta("house_roof_left_scale", left.scale)
        root.set_meta("house_roof_left_rotation", left.rotation.z)
        root.set_meta("house_roof_left_box_mesh", left.mesh is BoxMesh)
        root.set_meta("house_roof_right_position", right.position)
        root.set_meta("house_roof_right_scale", right.scale)
        root.set_meta("house_roof_right_rotation", right.rotation.z)
        root.set_meta("house_roof_right_box_mesh", right.mesh is BoxMesh)
        root.set_meta("house_roof_audit_captured", true)
        roof_triangle_count = (
            HOUSE_MESH_FACTORY.get_triangle_count(left.mesh)
            + HOUSE_MESH_FACTORY.get_triangle_count(right.mesh)
        )
        var eave_y: float = height - 0.04
        var ridge_y: float = roof_y + sin(roof_slope) * roof_panel_width * 0.5 + cos(roof_slope) * 0.09
        root.set_meta("house_roof_left_rotation", left.rotation.z)
        root.set_meta("house_roof_right_rotation", right.rotation.z)
        root.set_meta("house_roof_ridge_y", ridge_y)
        _box(root, Vector3(0, ridge_y + 0.08, 0),
            Vector3(0.18, 0.18, depth + 1.05), dark_stone, "RoofRidgeCap")
        _add_gable_end(root, width * 1.08, eave_y, ridge_y, depth + 0.62, wall)
        roof_triangle_count += 2

    if not await _yield_house_build_slice():
        return
    _add_detailed_door(root, Vector3(0, 1.10, -depth * 0.5 - 0.07),
        1.00, 2.02, wood, stone, metal)
    if not await _yield_house_build_slice():
        return

    root.set_meta("garage_side", garage_side)
    root.set_meta("house_roof_triangle_count", roof_triangle_count)
    root.set_meta("house_roof_mesh_visible_geometry", roof_triangle_count > 0)
    var garage_root := Node3D.new()
    garage_root.name = "AttachedGarage_%02d" % index
    garage_root.position.x = garage_side * width * 0.23
    garage_root.add_to_group("residential_garage")
    root.add_child(garage_root)
    var garage_wall := _surface_mat(wall_color.darkened(0.05), 0.94, wall_texture)
    var garage_center_z: float = -depth * 0.5 - 0.92
    _box(garage_root, Vector3(0.0, 1.22, garage_center_z),
        Vector3(2.72, 2.44, 2.45), garage_wall, "GarageMasonry")
    _box(garage_root, Vector3(0.0, 2.48, garage_center_z),
        Vector3(2.98, 0.16, 2.70), roof, "GarageRoof")
    var garage_door_mat := _mat(Color("#43504f") if index % 2 == 0 else Color("#665548"), 0.72, 0.15)
    var garage_front_z: float = garage_center_z - 1.25
    _box(garage_root, Vector3(0.0, 1.02, garage_front_z),
        Vector3(2.18, 1.92, 0.11), garage_door_mat, "GarageDoorLeaf")
    for side in [-1.0, 1.0]:
        _box(garage_root, Vector3(side * 1.17, 1.12, garage_front_z - 0.04),
            Vector3(0.15, 2.12, 0.18), stone, "GarageDoorJamb")
    _box(garage_root, Vector3(0.0, 2.10, garage_front_z - 0.04),
        Vector3(2.48, 0.18, 0.18), stone, "GarageDoorLintel")
    for slat in range(5):
        _box(garage_root, Vector3(0.0, 0.32 + float(slat) * 0.30, garage_front_z - 0.07),
            Vector3(2.05, 0.055, 0.025), _mat(Color("#a6a69a")), "GarageDoorHorizontalSlat")
    var garage_collision := StaticBody3D.new()
    var garage_shape := CollisionShape3D.new()
    var garage_box := BoxShape3D.new()
    garage_box.size = Vector3(2.65, 2.38, 2.38)
    garage_shape.shape = garage_box
    garage_shape.position = Vector3(0.0, 1.20, garage_center_z)
    garage_collision.add_child(garage_shape)
    garage_root.add_child(garage_collision)
    _defer_collision_until_chunk_visible(context.world_root, garage_shape)
    if not await _yield_house_build_slice():
        return

    var driveway := Node3D.new()
    driveway.name = "Driveway_%02d" % index
    driveway.position = Vector3(garage_side * width * 0.23, 0.0, -depth * 0.5 - 2.86)
    driveway.add_to_group("residential_driveway")
    root.add_child(driveway)
    _box(driveway, Vector3(0.0, 0.045, 0.0), Vector3(3.45, 0.08, 1.75),
        _surface_mat(Color("#8f8a7f"), 0.96, "paving"), "DrivewayPaving")
    for side in [-1.0, 1.0]:
        _box(driveway, Vector3(side * 1.42, 0.095, 0.0),
            Vector3(0.055, 0.025, 1.55), dark_stone, "DrivewayEdge")
    if not await _yield_house_build_slice():
        return

    var window_colors: Array[Color] = [
        Color("#ffd18a"), Color("#8edcff"), Color("#f49acb"),
        Color("#a9e7a0"), Color("#c3a5ff"), Color("#ffad78")
    ]
    var window_color: Color = window_colors[posmod(index, window_colors.size())]
    var glass: StandardMaterial3D = _get_window_glow_material(window_color)
    for side in [-1.0, 1.0]:
        var wx: float = side * width * 0.27
        var front_window := Vector3(wx, height * 0.66, -depth * 0.5 - 0.025)
        var rear_window := Vector3(wx, height * 0.66, depth * 0.5 + 0.025)
        if side != garage_side:
            _add_detailed_window(root, front_window, 0.96, 0.88,
                stone, glass, shutter, -1.0, index)
            if not await _yield_house_build_slice():
                return
        _add_detailed_window(root, rear_window, 0.82, 0.66,
            stone, glass, shutter, 1.0, index + 1)
        if not await _yield_house_build_slice():
            return
        if index % 3 == 0 and side < 0.0 and side != garage_side:
            _create_accent_light(root, front_window + Vector3(0.0, 0.0, -0.32),
                window_color, 0.42, 4.4)
        if index % 8 == 0 and side < 0.0:
            _add_world_interactable(root, front_window + Vector3(0.0, 0.0, -0.70),
                "window", "Окно", "За стеклом кто-то двигает занавеску.")
        if height > 3.10:
            var upper_front := Vector3(wx, height * 0.29, -depth * 0.5 - 0.025)
            var upper_rear := Vector3(wx, height * 0.29, depth * 0.5 + 0.025)
            _add_detailed_window(root, upper_front, 0.74, 0.58,
                stone, glass, shutter, -1.0, index + 2)
            if not await _yield_house_build_slice():
                return
            _add_detailed_window(root, upper_rear, 0.68, 0.54,
                stone, glass, shutter, 1.0, index + 3)
            if not await _yield_house_build_slice():
                return

    # Rain pipes, gutter outlets and an illuminated wall sconce.
    for side in [-1.0, 1.0]:
        var pipe := CylinderMesh.new()
        pipe.top_radius = 0.045
        pipe.bottom_radius = 0.055
        pipe.height = height + 0.55
        pipe.radial_segments = 10
        _mesh(root, pipe, Vector3(side * (width * 0.5 - 0.18), height * 0.5,
            -depth * 0.5 - 0.13), metal, "RainDownpipe")
        for strap_y in [0.62, height * 0.52, height - 0.22]:
            _box(root, Vector3(side * (width * 0.5 - 0.18), strap_y,
                -depth * 0.5 - 0.13), Vector3(0.14, 0.065, 0.10),
                dark_stone, "DownpipeWallStrap")
        _box(root, Vector3(side * width * 0.27, height + 0.04, -depth * 0.5 - 0.13),
            Vector3(0.36, 0.06, 0.10), metal, "GutterOutlet")
    _create_wall_sconce(root, Vector3(-0.72, 1.85, -depth * 0.5 - 0.15), metal, window_color)
    if not await _yield_house_build_slice():
        return

    if index % 3 == 0:
        _add_house_balcony(root, width, depth, height, stone, metal)
        if not await _yield_house_build_slice():
            return
    if index % 4 == 2:
        _add_flower_box(root, Vector3(width * 0.27, height * 0.66 - 0.64,
            -depth * 0.5 - 0.28), stone, shutter)
        if not await _yield_house_build_slice():
            return

    # Shopfronts get a projecting framed sign and striped awning.
    if index % 3 == 1:
        var sign_frame := _mat(Color("#493d32"), 0.8)
        var sign_colors: Array[Color] = [
            Color("#ffbd68"), Color("#65d7ff"), Color("#ff7fba"),
            Color("#a5ec83"), Color("#b59aff"), Color("#ff7c55")
        ]
        var sign_color: Color = sign_colors[posmod(index, sign_colors.size())]
        var sign_face: StandardMaterial3D = _get_sign_glow_material(sign_color)
        _create_accent_light(root, Vector3(0.0, height * 0.78, -depth * 0.52 - 0.46),
            sign_color, 0.98, 7.6)
        _box(root, Vector3(0, height * 0.78, -depth * 0.5 - 0.15),
            Vector3(width * 0.66, 0.56, 0.20), sign_frame, "ShopSignFrame")
        _box(root, Vector3(0, height * 0.78, -depth * 0.5 - 0.27),
            Vector3(width * 0.56, 0.36, 0.035), sign_face, "ShopSignFace")
        for stripe_x in range(5):
            var sx: float = -width * 0.23 + float(stripe_x) * width * 0.115
            _box(root, Vector3(sx, height * 0.78 - 0.25, -depth * 0.5 - 0.31),
                Vector3(width * 0.11, 0.045, 0.035),
                _mat(Color("#f3dfb9") if stripe_x % 2 == 0 else sign_color), "SignLetteringBlock")
        for stripe in range(6):
            var sx: float = -width * 0.30 + float(stripe) * width * 0.12
            var canopy_color: Color = Color("#f1d7aa") if stripe % 2 == 0 else sign_color
            _box(root, Vector3(sx, height * 0.53, -depth * 0.5 - 0.43),
                Vector3(width * 0.12, 0.12, 0.78), _mat(canopy_color), "StripedAwning")
        _box(root, Vector3(0, height * 0.53 - 0.07, -depth * 0.5 - 0.80),
            Vector3(width * 0.73, 0.09, 0.10), sign_frame, "AwningFrontBar")
        if not await _yield_house_build_slice():
            return

    # Place the chimney directly on the actual roof surface. The previous
    # cap formula scaled with the house width independently of the stack,
    # leaving a visible unsupported section on wider models.
    var chimney_x: float = width * 0.28
    var chimney_z: float = depth * 0.20
    var chimney_roof_y: float = roof_y + 0.11
    if roof_style == 3:
        chimney_x = -width * 0.20
        chimney_roof_y = roof_y + 0.18 - tan(roof_slope) * chimney_x + 0.09 / cos(roof_slope)
    elif roof_style != 1:
        var chimney_panel_dx: float = chimney_x - width * 0.235
        chimney_roof_y = roof_y - tan(roof_slope) * chimney_panel_dx + 0.09 / cos(roof_slope)

    var chimney_stack_height := 0.76
    var chimney_base_y: float = chimney_roof_y - 0.035
    var chimney_stack_top: float = chimney_base_y + chimney_stack_height
    var chimney_mat := _mat(Color("#76695c"), 1.0)
    var chimney_stack := _box(root,
        Vector3(chimney_x, chimney_base_y + chimney_stack_height * 0.5, chimney_z),
        Vector3(0.44, chimney_stack_height, 0.46), chimney_mat, "ChimneyStack")
    var chimney_cap := _box(root,
        Vector3(chimney_x, chimney_stack_top + 0.07, chimney_z),
        Vector3(0.62, 0.14, 0.64), dark_stone, "ChimneyCap")
    var chimney_opening := _box(root,
        Vector3(chimney_x, chimney_stack_top + 0.154, chimney_z),
        Vector3(0.18, 0.018, 0.18), _mat(Color("#272827")), "ChimneyOpening")
    root.set_meta("chimney_roof_contact_error",
        absf((chimney_stack.position.y - chimney_stack.scale.y * 0.5) - chimney_roof_y))
    root.set_meta("chimney_cap_gap",
        absf((chimney_cap.position.y - chimney_cap.scale.y * 0.5) - chimney_stack_top))
    root.set_meta("chimney_opening_above_cap",
        chimney_opening.position.y >= chimney_cap.position.y + chimney_cap.scale.y * 0.5)
    if not await _yield_house_build_slice():
        return
    _compact_house_source_geometry(root)


func _compact_house_source_geometry(root: Node3D) -> void:
    if not is_instance_valid(root) or context == null:
        return

    var source_meshes: Array[MeshInstance3D] = []
    var material_groups: Dictionary = {}
    for node in root.find_children("*", "MeshInstance3D", true, false):
        var source := node as MeshInstance3D
        if (
            not is_instance_valid(source)
            or source.mesh == null
            or bool(source.get_meta("preserve_runtime", false))
            or not source.is_in_group("world_source_geometry")
        ):
            continue
        var material := source.material_override
        if material == null:
            continue
        source_meshes.append(source)
        var lod_safe_names := [
            "MasonryBody", "StoneFoundation", "FoundationCap",
            "CornerQuoin", "CapitalBlock", "FrontStringCourse",
            "RearStringCourse", "FrontCornice", "RearCornice",
            "SideCornice", "FlatRoofDeck", "ShedRoof", "RoofLeft",
            "RoofRight", "RoofRidgeCap", "ClosedGableEnd",
            "GarageMasonry", "GarageRoof", "GarageDoorLeaf",
            "DrivewayPaving"
        ]
        var lod_safe := (
            source.is_in_group("house_lod_safe")
            or String(source.name) in lod_safe_names
        )
        var material_key := "%d:%s" % [
            material.get_instance_id(), "lod_safe" if lod_safe else "full_detail"
        ]
        if not material_groups.has(material_key):
            material_groups[material_key] = {
                "material": material,
                "instances": [],
                "semantic_groups": {},
                "lod_safe": lod_safe
            }
        var group: Dictionary = material_groups[material_key]
        var instances: Array = group["instances"]
        instances.append(source)
        group["instances"] = instances
        var semantic_groups: Dictionary = group["semantic_groups"]
        for group_name in source.get_groups():
            var name := String(group_name)
            if name != "world_source_geometry":
                semantic_groups[name] = true
        if lod_safe:
            semantic_groups["house_lod_safe"] = true
        group["semantic_groups"] = semantic_groups
        material_groups[material_key] = group

    root.set_meta("house_source_mesh_count_before_compaction", source_meshes.size())
    if source_meshes.size() <= 1:
        root.set_meta("house_source_mesh_count_after_compaction", source_meshes.size())
        return

    var inverse_house_transform := root.global_transform.affine_inverse()
    var compacted_sources: Array[MeshInstance3D] = []
    var compacted_mesh_count := 0
    for group_value in material_groups.values():
        var group: Dictionary = group_value
        var material: Material = group["material"]
        var instances: Array = group["instances"]
        var builder := SurfaceTool.new()
        builder.begin(Mesh.PRIMITIVE_TRIANGLES)
        builder.set_material(material)
        var group_sources: Array[MeshInstance3D] = []
        for source_value in instances:
            var source := source_value as MeshInstance3D
            if not is_instance_valid(source) or source.mesh == null:
                continue
            var local_transform := inverse_house_transform * source.global_transform
            for surface_index in source.mesh.get_surface_count():
                # All residential source meshes are triangle primitives
                # (BoxMesh, CylinderMesh, SphereMesh and generated ArrayMesh).
                builder.append_from(source.mesh, surface_index, local_transform)
            group_sources.append(source)
        if group_sources.size() <= 1:
            continue

        var merged_mesh := builder.commit()
        if merged_mesh == null or merged_mesh.get_surface_count() <= 0:
            continue

        var combined := context.create_mesh(
            root, merged_mesh, Vector3.ZERO, material, "HouseCombinedGeometry"
        )
        var semantic_groups: Dictionary = group["semantic_groups"]
        for group_name in semantic_groups.keys():
            var semantic_name := String(group_name)
            if semantic_name != "house_geometry":
                combined.add_to_group(semantic_name)
        combined.set_meta("house_compacted_source_count", group_sources.size())
        compacted_sources.append_array(group_sources)
        compacted_mesh_count += 1

    if compacted_sources.is_empty():
        root.set_meta("house_source_mesh_count_after_compaction", source_meshes.size())
        return

    # Remove superseded sources from the batcher's registry before freeing
    # their nodes. This avoids walking dead references during the global merge.
    if is_instance_valid(context.static_geometry_batcher):
        context.static_geometry_batcher.unregister_meshes(compacted_sources)
    for source in compacted_sources:
        if is_instance_valid(source):
            source.free()

    root.set_meta(
        "house_source_mesh_count_after_compaction",
        source_meshes.size() - compacted_sources.size() + compacted_mesh_count
    )


func _get_window_glow_material(glow_color: Color) -> StandardMaterial3D:
    var key: String = glow_color.to_html(true)
    if _window_material_cache.has(key):
        return _window_material_cache[key] as StandardMaterial3D
    var material := (_mat(Color("#7fa6a5"), 0.18, 0.22) as StandardMaterial3D).duplicate() as StandardMaterial3D
    # Windows are opaque stylized glass panels. The buildings are sealed
    # scenery; no interior objects or surfaces may be visible through them.
    material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
    material.albedo_color = Color("#719fa4", 1.0)
    material.roughness = 0.82
    material.metallic = 0.04
    material.cull_mode = BaseMaterial3D.CULL_BACK
    material.set_meta("house_window_opaque", true)
    material.set_meta("world_window_glow_material", true)
    material.emission_enabled = true
    material.emission = glow_color
    material.emission_energy_multiplier = 0.95
    _window_material_cache[key] = material
    window_glow_materials.append(material)
    return material

func _get_sign_glow_material(glow_color: Color) -> StandardMaterial3D:
    var key: String = glow_color.to_html(true)
    if _sign_material_cache.has(key):
        return _sign_material_cache[key] as StandardMaterial3D
    var material := (_mat(Color("#d8c49a"), 0.82) as StandardMaterial3D).duplicate() as StandardMaterial3D
    material.set_meta("world_sign_glow_material", true)
    material.emission_enabled = true
    material.emission = glow_color
    material.emission_energy_multiplier = 0.95
    _sign_material_cache[key] = material
    sign_glow_materials.append(material)
    return material

func _get_sconce_glow_material(glow_color: Color) -> StandardMaterial3D:
    var key: String = glow_color.to_html(true)
    if _sconce_material_cache.has(key):
        return _sconce_material_cache[key] as StandardMaterial3D
    var material := (_mat(glow_color, 0.35) as StandardMaterial3D).duplicate() as StandardMaterial3D
    material.emission_enabled = true
    material.emission = glow_color
    material.emission_energy_multiplier = 1.1
    _sconce_material_cache[key] = material
    return material

func _create_accent_light(parent: Node3D, local_position: Vector3, color: Color,
        night_energy: float, light_range: float) -> void:
    var light := OmniLight3D.new()
    light.name = "WindowOrSignLight"
    light.add_to_group("world_accent_light")
    light.position = local_position
    light.light_color = color
    light.light_energy = 0.0
    light.visible = false
    light.omni_range = light_range
    light.omni_attenuation = 1.45
    light.light_specular = 0.22
    light.shadow_enabled = false
    light.set_meta("night_energy", night_energy)
    parent.add_child(light)
    accent_lights.append(light)

func _add_gable_end(parent: Node3D, width: float, base_y: float,
        peak_y: float, depth: float, material: Material) -> void:
    var mesh: ArrayMesh = HOUSE_MESH_FACTORY.create_gable_end(width, base_y, peak_y, depth)
    _mesh(parent, mesh, Vector3.ZERO, material, "ClosedGableEnd")

func _add_detailed_window(parent: Node3D, center: Vector3, width: float, height: float,
        frame: Material, glass: Material, shutter: Material, outward: float,
        variant: int) -> void:
    var face_offset: float = outward * 0.075
    _box(parent, center + Vector3(0, 0, outward * 0.045),
        Vector3(width - 0.10, height - 0.10, 0.055), glass, "WindowGlass")
    _box(parent, center + Vector3(0, height * 0.5 + 0.065, face_offset),
        Vector3(width + 0.20, 0.13, 0.16), frame, "WindowLintel")
    _box(parent, center + Vector3(0, -height * 0.5 - 0.065, face_offset),
        Vector3(width + 0.26, 0.14, 0.24), frame, "WindowSill")
    for sx in [-1.0, 1.0]:
        _box(parent, center + Vector3(sx * (width * 0.5 + 0.035), 0, face_offset),
            Vector3(0.13, height + 0.08, 0.16), frame, "WindowJamb")
        var shutter_center := center + Vector3(sx * (width * 0.5 + 0.13), 0, outward * 0.14)
        _box(parent, shutter_center, Vector3(0.15, height * 0.88, 0.10), shutter, "WoodenShutter")
        for slat in range(4):
            var sy: float = -height * 0.32 + float(slat) * height * 0.21
            _box(parent, shutter_center + Vector3(0, sy, outward * 0.065),
                Vector3(0.18, 0.045, 0.035), frame, "ShutterLouvre")
        _box(parent, center + Vector3(sx * (width * 0.5 + 0.13), -height * 0.48,
            outward * 0.15), Vector3(0.20, 0.10, 0.18), frame, "ShutterHinge")
    _box(parent, center + Vector3(0, 0, outward * 0.11),
        Vector3(0.055, height - 0.12, 0.055), frame, "WindowMullion")
    _box(parent, center + Vector3(0, height * 0.06, outward * 0.12),
        Vector3(width - 0.12, 0.055, 0.055), frame, "WindowCrossbar")
    var latch := SphereMesh.new()
    latch.radius = 0.035
    latch.height = 0.07
    _mesh(parent, latch, center + Vector3(0.045, -0.02, outward * 0.16),
        _mat(Color("#c8a66a"), 0.48, 0.65), "WindowLatch")
    if variant % 3 == 0 and outward < 0.0:
        _box(parent, center + Vector3(0, -height * 0.62, outward * 0.22),
            Vector3(width + 0.22, 0.12, 0.42), frame, "WindowFlowerShelf")

func _add_detailed_door(parent: Node3D, center: Vector3, width: float, height: float,
        wood: Material, frame: Material, metal: Material) -> void:
    _box(parent, center, Vector3(width, height, 0.12), wood, "DoorLeaf")
    for sx in [-1.0, 1.0]:
        _box(parent, center + Vector3(sx * (width * 0.5 + 0.07), 0, -0.02),
            Vector3(0.14, height + 0.16, 0.18), frame, "DoorJamb")
    _box(parent, center + Vector3(0, height * 0.5 + 0.08, -0.02),
        Vector3(width + 0.28, 0.16, 0.18), frame, "DoorLintel")
    _box(parent, center + Vector3(0, -height * 0.5 - 0.08, -0.04),
        Vector3(width + 0.30, 0.14, 0.24), frame, "DoorThreshold")
    for panel_y in [-0.48, 0.34]:
        _box(parent, center + Vector3(0, panel_y, -0.08),
            Vector3(width * 0.64, 0.57, 0.045), _mat(Color("#513923")), "DoorInset")
        _box(parent, center + Vector3(0, panel_y, -0.108),
            Vector3(width * 0.53, 0.45, 0.025), wood, "DoorRaisedPanel")
    var handle := SphereMesh.new()
    handle.radius = 0.055
    handle.height = 0.11
    _mesh(parent, handle, center + Vector3(width * 0.32, -0.02, -0.15), metal, "DoorHandle")
    var keyhole := SphereMesh.new()
    keyhole.radius = 0.025
    keyhole.height = 0.05
    _mesh(parent, keyhole, center + Vector3(width * 0.32, -0.18, -0.15),
        _mat(Color("#171d1b")), "DoorKeyhole")

func _add_house_balcony(parent: Node3D, width: float, depth: float, height: float,
        stone: Material, metal: Material) -> void:
    var balcony_y: float = minf(height * 0.48, 1.42)
    var balcony_z: float = -depth * 0.5 - 0.62
    _box(parent, Vector3(0, balcony_y - 0.08, balcony_z),
        Vector3(width * 0.72, 0.18, 0.86), stone, "BalconySlab")
    for sx in [-1.0, 1.0]:
        _box(parent, Vector3(sx * width * 0.29, balcony_y - 0.28, -depth * 0.5 - 0.27),
            Vector3(0.15, 0.48, 0.30), stone, "BalconyBracket")
    var rail_width: float = width * 0.68
    var rail_z: float = balcony_z - 0.30
    _box(parent, Vector3(0, balcony_y + 0.48, rail_z),
        Vector3(rail_width, 0.09, 0.09), metal, "BalconyTopRail")
    _box(parent, Vector3(0, balcony_y + 0.10, rail_z),
        Vector3(rail_width, 0.07, 0.07), metal, "BalconyLowerRail")
    for i in range(7):
        var x: float = -rail_width * 0.46 + float(i) * rail_width * 0.153
        var baluster := CylinderMesh.new()
        baluster.top_radius = 0.026
        baluster.bottom_radius = 0.036
        baluster.height = 0.38
        _mesh(parent, baluster, Vector3(x, balcony_y + 0.28, rail_z), metal, "BalconyBaluster")

func _add_flower_box(parent: Node3D, center: Vector3, stone: Material, wood: Material) -> void:
    _box(parent, center, Vector3(1.18, 0.24, 0.34), stone, "WindowFlowerBox")
    _box(parent, center + Vector3(0, 0.13, 0),
        Vector3(1.04, 0.08, 0.24), _mat(Color("#443b2e")), "WindowFlowerSoil")
    var colors: Array[Color] = [Color("#b85e75"), Color("#e0b76a"), Color("#8b9f72")]
    for i in range(5):
        var x: float = -0.42 + float(i) * 0.21
        var stem := CylinderMesh.new()
        stem.top_radius = 0.012
        stem.bottom_radius = 0.018
        stem.height = 0.28
        _mesh(parent, stem, center + Vector3(x, 0.28, 0), _mat(Color("#53704a")), "FlowerStem")
        var bloom := SphereMesh.new()
        bloom.radius = 0.09
        bloom.height = 0.14
        var bloom_node := _mesh(parent, bloom, center + Vector3(x, 0.45, 0),
            _mat(colors[i % colors.size()]), "FlowerBloom")
        bloom_node.scale = Vector3(1.0, 0.7, 1.0)

func _create_wall_sconce(parent: Node3D, position: Vector3,
        metal: Material, glow_color: Color) -> void:
    _box(parent, position + Vector3(0, -0.08, 0.06),
        Vector3(0.10, 0.14, 0.28), metal, "WallLightBracket")
    var shade := CylinderMesh.new()
    shade.top_radius = 0.08
    shade.bottom_radius = 0.17
    shade.height = 0.18
    _mesh(parent, shade, position + Vector3(0, -0.18, -0.04), metal, "WallLightShade")
    var bulb_material: StandardMaterial3D = _get_sconce_glow_material(glow_color)
    var bulb := SphereMesh.new()
    bulb.radius = 0.085
    bulb.height = 0.17
    _mesh(parent, bulb, position + Vector3(0, -0.14, -0.14), bulb_material, "WallLightBulb")


func clear_material_caches() -> void:
    _window_material_cache.clear()
    _sign_material_cache.clear()
    _sconce_material_cache.clear()
