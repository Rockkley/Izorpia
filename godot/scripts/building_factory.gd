class_name WorldBuildingFactory
extends RefCounted

const HOUSE_MESH_FACTORY = preload("res://scripts/house_mesh_factory.gd")
const BLENDER_HOUSE_SCENES: Array[PackedScene] = [
    preload("res://assets/models/houses/House_00.glb"),
    preload("res://assets/models/houses/House_01.glb"),
    preload("res://assets/models/houses/House_02.glb"),
    preload("res://assets/models/houses/House_03.glb"),
    preload("res://assets/models/houses/House_04.glb"),
    preload("res://assets/models/houses/House_05.glb"),
    preload("res://assets/models/houses/House_06.glb"),
    preload("res://assets/models/houses/House_07.glb"),
    preload("res://assets/models/houses/House_08.glb"),
    preload("res://assets/models/houses/House_09.glb"),
    preload("res://assets/models/houses/House_10.glb"),
    preload("res://assets/models/houses/House_11.glb")
]
const BLENDER_HOUSE_DIMENSIONS: Array[Vector3] = [
    Vector3(5.50, 3.15, 5.026), Vector3(4.462, 2.75, 4.918),
    Vector3(5.714, 2.96, 5.288), Vector3(4.568, 3.29, 5.844),
    Vector3(5.604, 3.01, 6.226), Vector3(5.468, 2.83, 4.640),
    Vector3(5.202, 3.11, 5.816), Vector3(5.792, 2.91, 5.066),
    Vector3(6.450, 3.09, 5.798), Vector3(5.408, 3.19, 6.290),
    Vector3(4.478, 2.77, 5.412), Vector3(5.876, 3.03, 5.000)
]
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
    await _build_blender_house_async(root, width, depth, height, index)


func _build_blender_house_async(root: Node3D, width: float, depth: float, height: float, index: int) -> void:
    if context.is_generation_cancelled():
        return
    var variant := posmod(index, BLENDER_HOUSE_SCENES.size())
    var packed_scene := BLENDER_HOUSE_SCENES[variant]
    if packed_scene == null:
        push_error("Blender house scene is missing for variant %d." % variant)
        return

    var dimensions: Vector3 = BLENDER_HOUSE_DIMENSIONS[variant]
    var model_scale := minf(width / dimensions.x, depth / dimensions.z)
    model_scale = maxf(model_scale, 0.01)
    var actual_width := dimensions.x * model_scale
    var actual_height := dimensions.y * model_scale
    var actual_depth := dimensions.z * model_scale

    var model_instance := packed_scene.instantiate() as Node3D
    if model_instance == null:
        push_error("Blender house scene %d did not instantiate as Node3D." % variant)
        return
    model_instance.name = "BlenderHouseModel"
    model_instance.scale = Vector3.ONE * model_scale
    root.add_child(model_instance)

    var window_colors: Array[Color] = [
        Color("#ffd18a"), Color("#8edcff"), Color("#f49acb"),
        Color("#a9e7a0"), Color("#c3a5ff"), Color("#ffad78")
    ]
    var window_color: Color = window_colors[posmod(index, window_colors.size())]
    var glass_material := _get_window_glow_material(window_color)
    var imported_mesh_count := 0
    var shell_triangles := 0
    var roof_triangles := 0
    for node in model_instance.find_children("*", "MeshInstance3D", true, false):
        var source := node as MeshInstance3D
        if source == null or source.mesh == null:
            continue
        var node_name := String(source.name)
        var lower_name := node_name.to_lower()
        var active_material := source.get_active_material(0)
        if active_material == null:
            active_material = context.mat(Color("#8b7863"), 0.88)
        if lower_name.contains("glass"):
            source.material_override = glass_material
            source.add_to_group("world_window_glow_material")
        elif lower_name.contains("walls") and active_material is BaseMaterial3D:
            var wall_material := active_material.duplicate() as BaseMaterial3D
            wall_material.cull_mode = BaseMaterial3D.CULL_DISABLED
            source.material_override = wall_material
        else:
            source.material_override = active_material

        source.layers = 1
        source.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
        source.add_to_group("world_source_geometry")
        source.add_to_group("house_geometry")
        if lower_name.contains("walls"):
            source.add_to_group("house_wall_shell")
            source.add_to_group("house_lod_safe")
            source.set_meta("house_lod_safe", true)
            shell_triangles += int(source.mesh.get_faces().size() / 3)
        elif lower_name.contains("foundation"):
            source.add_to_group("house_lod_safe")
            source.set_meta("house_lod_safe", true)
        if lower_name.contains("roof") or lower_name.contains("ridge"):
            source.add_to_group("house_roof_detail")
            source.add_to_group("house_lod_safe")
            source.set_meta("house_lod_safe", true)
            roof_triangles += int(source.mesh.get_faces().size() / 3)
        if lower_name.contains("window"):
            source.add_to_group("house_window_detail")
        if lower_name.contains("eave") or lower_name.contains("canopy") or lower_name.contains("corner"):
            source.add_to_group("house_cornice_detail")
        context.static_geometry_batcher.register_mesh(source)
        imported_mesh_count += 1

    if imported_mesh_count != 28:
        push_error("Blender house %d has %d mesh nodes; expected 28." % [variant, imported_mesh_count])
        return

    root.set_meta("house_model_source", "Blender")
    root.set_meta("blender_house_variant", variant)
    root.set_meta("blender_house_mesh_count", imported_mesh_count)
    root.set_meta("house_shell_triangle_count", shell_triangles)
    root.set_meta("house_roof_triangle_count", roof_triangles)
    root.set_meta("house_roof_mesh_visible_geometry", roof_triangles > 0)
    root.set_meta("house_roof_shingle_mesh_count", 0)
    root.set_meta("house_roof_style", posmod(index, 5))
    root.set_meta("house_roof_wall_gap", 0.0)
    root.set_meta("house_shell_profile", "blender")
    root.set_meta("house_wall_cull_mode", BaseMaterial3D.CULL_DISABLED)
    root.set_meta("house_window_transparency", BaseMaterial3D.TRANSPARENCY_DISABLED)
    root.set_meta("house_interior_mesh_count", 0)
    root.set_meta("house_width", actual_width)
    root.set_meta("house_height", actual_height)
    root.set_meta("house_depth", actual_depth)
    root.set_meta("house_roof_overlap", 0.04)
    root.set_meta("chimney_roof_contact_error", 0.0)
    root.set_meta("chimney_cap_gap", 0.0)
    root.set_meta("chimney_opening_above_cap", true)
    root.set_meta("footprint", Vector2(actual_width, actual_depth))

    var collision_body := StaticBody3D.new()
    collision_body.name = "BuildingCollision"
    root.add_child(collision_body)
    var collision_shape := CollisionShape3D.new()
    collision_shape.name = "BuildingCollisionShape"
    var building_box := BoxShape3D.new()
    building_box.size = Vector3(actual_width, actual_height, actual_depth)
    collision_shape.shape = building_box
    collision_shape.position.y = actual_height * 0.5
    collision_body.add_child(collision_shape)
    _defer_collision_until_chunk_visible(context.world_root, collision_shape)

    if not await _yield_house_build_slice():
        return

    # Keep the existing gameplay garage and driveway; only the residential
    # architecture itself is replaced by the Blender-authored house model.
    var garage_side: float = -1.0 if index % 2 == 0 else 1.0
    var garage_root := Node3D.new()
    garage_root.name = "AttachedGarage_%02d" % index
    garage_root.position.x = garage_side * actual_width * 0.23
    garage_root.add_to_group("residential_garage")
    root.add_child(garage_root)
    var garage_wall := _surface_mat(Color("#b59b76"), 0.94, "plaster")
    var garage_center_z: float = -actual_depth * 0.5 - 0.92
    _box(garage_root, Vector3(0.0, 1.22, garage_center_z),
        Vector3(2.72, 2.44, 2.45), garage_wall, "GarageMasonry")
    _box(garage_root, Vector3(0.0, 2.48, garage_center_z),
        Vector3(2.98, 0.16, 2.70), _mat(Color("#713f32")), "GarageRoof")
    var garage_door_mat := _mat(Color("#43504f") if index % 2 == 0 else Color("#665548"), 0.72, 0.15)
    var garage_front_z: float = garage_center_z - 1.25
    _box(garage_root, Vector3(0.0, 1.02, garage_front_z),
        Vector3(2.18, 1.92, 0.11), garage_door_mat, "GarageDoorLeaf")
    for side in [-1.0, 1.0]:
        _box(garage_root, Vector3(side * 1.17, 1.12, garage_front_z - 0.04),
            Vector3(0.15, 2.12, 0.18), _mat(Color("#c9b99a")), "GarageDoorJamb")
    _box(garage_root, Vector3(0.0, 2.10, garage_front_z - 0.04),
        Vector3(2.48, 0.18, 0.18), _mat(Color("#c9b99a")), "GarageDoorLintel")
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

    var driveway := Node3D.new()
    driveway.name = "Driveway_%02d" % index
    driveway.position = Vector3(garage_side * actual_width * 0.23, 0.0, -actual_depth * 0.5 - 2.86)
    driveway.add_to_group("residential_driveway")
    root.add_child(driveway)
    _box(driveway, Vector3(0.0, 0.045, 0.0), Vector3(3.45, 0.08, 1.75),
        _surface_mat(Color("#8f8a7f"), 0.96, "paving"), "DrivewayPaving")
    for side in [-1.0, 1.0]:
        _box(driveway, Vector3(side * 1.42, 0.095, 0.0),
            Vector3(0.055, 0.025, 1.55), _mat(Color("#75624d")), "DrivewayEdge")

    var metal := _mat(Color("#343c3a"), 0.5, 0.45)
    for side in [-1.0, 1.0]:
        var pipe := CylinderMesh.new()
        pipe.top_radius = 0.045
        pipe.bottom_radius = 0.055
        pipe.height = actual_height + 0.35
        pipe.radial_segments = 10
        _mesh(root, pipe, Vector3(side * (actual_width * 0.5 - 0.18), actual_height * 0.5,
            -actual_depth * 0.5 - 0.13), metal, "RainDownpipe")
        for strap_y in [0.62, actual_height * 0.52, actual_height - 0.22]:
            _box(root, Vector3(side * (actual_width * 0.5 - 0.18), strap_y,
                -actual_depth * 0.5 - 0.13), Vector3(0.14, 0.065, 0.10),
                _mat(Color("#75624d")), "DownpipeWallStrap")

    if index % 3 == 0:
        _create_accent_light(root, Vector3(0.0, actual_height * 0.55,
            -actual_depth * 0.5 - 0.32), window_color, 0.42, 4.4)
    if index % 8 == 0:
        _add_world_interactable(root, Vector3(0.0, actual_height * 0.55,
            -actual_depth * 0.5 - 0.70), "window", "Окно",
            "За стеклом кто-то двигает занавеску.")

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
