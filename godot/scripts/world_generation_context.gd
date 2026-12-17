class_name WorldGenerationContext
extends RefCounted

var world_root: Node3D
var surface_library: WorldSurfaceLibrary
var static_geometry_batcher: StaticGeometryBatcher
var interaction_service: WorldInteractionService
var progress_callback: Callable
var generation_cancelled_callback: Callable = Callable()
var primitive_mesh_cache: Dictionary = {}
var unit_box_mesh: BoxMesh
var ground_tile_count := 0
var tree_detail_mesh_count := 0
var surface_lighting_materials: Dictionary = {}
var surface_receiver_mesh_count := 0
var surface_receiver_profile_errors := 0
var surface_receiver_texture_counts: Dictionary = {}


func configure(root: Node3D, surfaces: WorldSurfaceLibrary, batcher: StaticGeometryBatcher,
        interactions: WorldInteractionService, progress: Callable) -> void:
    world_root = root
    surface_library = surfaces
    static_geometry_batcher = batcher
    interaction_service = interactions
    progress_callback = progress


func set_generation_cancelled_callback(callback: Callable) -> void:
    generation_cancelled_callback = callback


func is_generation_cancelled() -> bool:
    return generation_cancelled_callback.is_valid() and bool(generation_cancelled_callback.call())


func set_loading_progress(message: String, progress: float) -> void:
    if progress_callback.is_valid():
        progress_callback.call(message, clampf(progress, 0.0, 1.0))


func add_interactable(parent: Node3D, local_position: Vector3, action_id: String,
        title: String, message: String, target: Node = null) -> void:
    if is_instance_valid(interaction_service):
        interaction_service.register_interactable(parent, local_position, action_id, title, message, target)


func register_level_prop(root: Node3D, footprint: Vector2, category: String) -> void:
    root.add_to_group("map_placed_prop")
    root.set_meta("placement_footprint", footprint)
    root.set_meta("placement_category", category)


func mat(color: Color, roughness: float = 0.9, metallic: float = 0.0) -> StandardMaterial3D:
    return surface_library.make_material(color, roughness, metallic)


func roof_surface_mat(color: Color) -> StandardMaterial3D:
    return surface_library.make_roof_surface_material(color)


func surface_mat(color: Color, roughness: float, texture_name: String, metallic: float = 0.0) -> StandardMaterial3D:
    return surface_library.make_surface_material(color, roughness, texture_name, metallic)


func box(parent: Node3D, pos: Vector3, size: Vector3, material: Material, node_name: String = "Box") -> MeshInstance3D:
    if unit_box_mesh == null:
        unit_box_mesh = BoxMesh.new()
        unit_box_mesh.size = Vector3.ONE
    var instance := create_mesh(parent, unit_box_mesh, pos, material, node_name)
    instance.scale = size
    return instance


func preserve_lod_critical_mesh(instance: MeshInstance3D, group_name: String) -> void:
    instance.set_meta("preserve_runtime", true)
    instance.add_to_group(group_name)


func primitive_mesh_cache_key(mesh: Mesh) -> String:
    var parts: Array[String] = [mesh.get_class()]
    for property in mesh.get_property_list():
        var property_name: String = String(property["name"])
        if property_name in ["resource_name", "resource_local_to_scene", "material"]:
            continue
        if (int(property["usage"]) & PROPERTY_USAGE_STORAGE) == 0:
            continue
        parts.append(property_name + "=" + str(mesh.get(property_name)))
    return "shape::" + "|".join(parts)


func create_mesh(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, node_name: String) -> MeshInstance3D:
    # Canonicalize only parameterized PrimitiveMesh resources. Custom ArrayMesh
    # geometry (e.g. dimension-specific gable end walls) must remain distinct.
    if mesh is PrimitiveMesh:
        var cache_key: String = primitive_mesh_cache_key(mesh)
        var cached_mesh: Mesh = primitive_mesh_cache.get(cache_key) as Mesh
        if cached_mesh == null:
            primitive_mesh_cache[cache_key] = mesh
        else:
            mesh = cached_mesh

    var instance := MeshInstance3D.new()
    instance.name = node_name
    instance.mesh = mesh
    instance.layers = 1
    instance.position = pos
    instance.material_override = material
    if material is StandardMaterial3D:
        if material.has_meta("world_window_glow_material"):
            instance.add_to_group("world_window_glow_material")
        if material.has_meta("world_sign_glow_material"):
            instance.add_to_group("world_sign_glow_material")
        if material.has_meta("world_lamp_glow_material"):
            instance.add_to_group("world_lamp_glow_material")
    instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    instance.add_to_group("world_source_geometry")
    if node_name == "Branch" or node_name == "LeafCluster":
        tree_detail_mesh_count += 1
    if material is StandardMaterial3D and material.has_meta("light_receiver_surface"):
        instance.add_to_group("light_receiver_surface")
        surface_receiver_mesh_count += 1
        var receiver_texture := String(material.get_meta("light_receiver_texture", "unknown"))
        surface_receiver_texture_counts[receiver_texture] = int(
            surface_receiver_texture_counts.get(receiver_texture, 0)
        ) + 1
        var receiver_material := material as StandardMaterial3D
        if receiver_material.diffuse_mode != BaseMaterial3D.DIFFUSE_LAMBERT                 or receiver_material.specular_mode == BaseMaterial3D.SPECULAR_DISABLED                 or receiver_material.get_specular() < 0.10:
            surface_receiver_profile_errors += 1
    if node_name.contains("RoadSegment") or node_name == "IntersectionRoad":
        instance.add_to_group("surface_road")
    elif node_name.contains("SidewalkSegment") or node_name == "IntersectionCornerSidewalk":
        instance.add_to_group("surface_sidewalk")
    elif node_name.contains("CurbSegment") or node_name == "IntersectionCornerCurb":
        instance.add_to_group("surface_curb")
    elif node_name == "NorthSouthRoadMark" or node_name == "EastWestRoadMark":
        instance.add_to_group("surface_road_marking")
    elif node_name.begins_with("CrosswalkZebra"):
        instance.add_to_group("surface_crosswalk")

    # Mark architectural details before static batching removes their source
    # nodes from the individual house trees. The batcher carries these groups
    # onto merged meshes, so roofs/windows/gutters/garages remain auditable.
    var house_ancestor: Node = parent
    var belongs_to_house := false
    while house_ancestor != null:
        if house_ancestor.is_in_group("city_house"):
            belongs_to_house = true
            break
        house_ancestor = house_ancestor.get_parent()
    if belongs_to_house:
        instance.add_to_group("house_geometry")
        if node_name == "MasonryBody":
            instance.add_to_group("house_wall_shell")
        if node_name.contains("Roof"):
            instance.add_to_group("house_roof_detail")
        elif node_name.contains("Window"):
            instance.add_to_group("house_window_detail")
        elif node_name == "FrontCornice":
            instance.add_to_group("house_cornice_detail")
        elif node_name == "RainDownpipe":
            instance.add_to_group("house_gutter_detail")
        elif node_name == "GarageDoorLeaf":
            instance.add_to_group("house_garage_detail")

    if node_name.begins_with("ParkMain") or node_name == "ParkPerimeterWalk"             or node_name == "ParkSecondaryWalk":
        instance.add_to_group("park_walk_path")
    elif node_name == "ParkCentralPlaza":
        instance.add_to_group("park_central_plaza")
    parent.add_child(instance)
    static_geometry_batcher.register_mesh(instance)
    return instance


func release_temporary_resources() -> void:
    primitive_mesh_cache.clear()
    unit_box_mesh = null
