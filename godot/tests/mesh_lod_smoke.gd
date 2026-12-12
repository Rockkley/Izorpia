extends SceneTree


func _initialize() -> void:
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
        quit(1)
        return

    var lod_mesh: ArrayMesh = import_mesh.get_mesh()
    if lod_mesh == null:
        push_error("ImporterMesh.get_mesh() returned null after LOD generation.")
        quit(1)
        return

    print(
        "MESH_LOD_SMOKE_OK source_triangles=%d lowest_triangles=%d levels=%d"
        % [source_triangles, lowest_triangles, lod_levels]
    )
    quit()
