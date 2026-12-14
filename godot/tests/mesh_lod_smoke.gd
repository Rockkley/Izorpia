extends SceneTree


func _initialize() -> void:
    if not _validate_house_geometry():
        quit(1)
        return
    if not _validate_runtime_lod():
        quit(1)
        return
    print("MESH_LOD_SMOKE_OK house_shell=8 roof_panel=2 runtime_lod=valid")
    quit()


func _validate_house_geometry() -> bool:
    var shell := HouseMeshFactory.create_house_shell(6.0, 4.0, 6.0)
    var roof := HouseMeshFactory.create_roof_panel(4.0, 6.5)
    var gable := HouseMeshFactory.create_gable_end(6.0, 3.0, 4.2, 6.5)

    if HouseMeshFactory.get_triangle_count(shell) != 8:
        push_error("House shell must contain only four exterior quads (8 triangles).")
        return false
    if HouseMeshFactory.get_triangle_count(roof) != 2:
        push_error("Roof panel must contain exactly two triangles.")
        return false
    if HouseMeshFactory.get_triangle_count(gable) != 2:
        push_error("Gable end must contain exactly two triangles.")
        return false

    var roof_arrays := roof.surface_get_arrays(0)
    var roof_normals: PackedVector3Array = roof_arrays[Mesh.ARRAY_NORMAL]
    if roof_normals.is_empty():
        push_error("Roof panel has no generated normals.")
        return false
    for normal in roof_normals:
        # SurfaceTool may orient a generated normal to either side depending
        # on triangle winding. The roof is double-sided; verify the panel is
        # planar/horizontal before its slope rotation, not its signed direction.
        if absf(normal.y) < 0.99:
            push_error("Roof panel normals must be perpendicular to the roof plane.")
            return false

    # Exactly eight shell triangles means there is no interior wall, floor,
    # ceiling, or other hidden room geometry in the generated house shell.
    return true


func _validate_runtime_lod() -> bool:
    var source_mesh := SphereMesh.new()
    source_mesh.radial_segments = 32
    source_mesh.rings = 16

    var source_triangles: int = int(source_mesh.get_faces().size() / 3)
    var import_mesh := ImporterMesh.new()
    for surface_index in source_mesh.get_surface_count():
        import_mesh.add_surface(
            Mesh.PRIMITIVE_TRIANGLES,
            source_mesh.surface_get_arrays(surface_index),
            [],
            {},
            source_mesh.surface_get_material(surface_index)
        )
    import_mesh.generate_lods(25.0, 60.0, [])

    var lod_levels := 0
    var lowest_triangles := source_triangles
    for surface_index in import_mesh.get_surface_count():
        var surface_lod_count: int = import_mesh.get_surface_lod_count(surface_index)
        lod_levels += surface_lod_count
        if surface_lod_count > 0:
            var lowest_indices := import_mesh.get_surface_lod_indices(
                surface_index, surface_lod_count - 1
            )
            lowest_triangles = mini(lowest_triangles, int(lowest_indices.size() / 3))

    if lod_levels <= 0 or lowest_triangles >= source_triangles:
        push_error(
            "LOD generator produced no triangle reduction. source=%d lowest=%d levels=%d"
            % [source_triangles, lowest_triangles, lod_levels]
        )
        return false

    var lod_mesh: Mesh = import_mesh.get_mesh()
    if lod_mesh == null:
        push_error("ImporterMesh.get_mesh() returned null after LOD generation.")
        return false
    return true
