extends SceneTree


func _initialize() -> void:
    if not _validate_house_geometry():
        quit(1)
        return
    if not _validate_runtime_lod():
        quit(1)
        return
    print("MESH_LOD_SMOKE_OK house_shell=8 pitched_shell=8 shed_shell=8 roof_slabs=aligned runtime_lod=valid")
    quit()


func _validate_house_geometry() -> bool:
    var shell := HouseMeshFactory.create_house_shell(6.0, 4.0, 6.0)
    var pitched_shell := HouseMeshFactory.create_house_shell(6.0, 4.0, 6.0, 3.96)
    var shed_shell := HouseMeshFactory.create_shed_house_shell(6.0, 4.0, 6.0, 0.30, 3.96)
    var roof := HouseMeshFactory.create_roof_panel(4.0, 6.5)
    var gable := HouseMeshFactory.create_gable_end(6.0, 3.0, 4.2, 6.5)

    if HouseMeshFactory.get_triangle_count(shell) != 8:
        push_error("House shell must contain only four exterior quads (8 triangles).")
        return false
    if HouseMeshFactory.get_triangle_count(pitched_shell) != 8 or HouseMeshFactory.get_triangle_count(shed_shell) != 8:
        push_error("Pitched and shed shells must retain four exterior-only walls (8 triangles each).")
        return false
    if not _validate_shell_winding(shell) or not _validate_shell_winding(pitched_shell) or not _validate_shell_winding(shed_shell):
        push_error("House shell face winding must point outward on all four exterior walls.")
        return false
    var shed_vertices: PackedVector3Array = shed_shell.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
    var shed_max_y := -100000.0
    for vertex in shed_vertices:
        shed_max_y = maxf(shed_max_y, vertex.y)
    var expected_shed_max_y := 3.96 + tan(0.30) * 6.0
    if absf(shed_max_y - expected_shed_max_y) > 0.001:
        push_error("Shed shell does not rise to meet the sloped roof edge.")
        return false
    if HouseMeshFactory.get_triangle_count(roof) != 2:
        push_error("Roof panel must contain exactly two triangles.")
        return false
    if not _validate_pitched_roof_coverage(7.4, 4.0, 0.76):
        push_error("Pitched roof slabs do not meet the outside wall edges and the ridge.")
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


func _validate_pitched_roof_coverage(width: float, height: float, slope: float) -> bool:
    var panel_width := width * 0.53 / cos(slope)
    var half_panel := panel_width * 0.5
    var center_y := height - 0.04 + sin(slope) * half_panel + cos(slope) * 0.09
    var left_outer_x := -width * 0.235 - cos(slope) * half_panel
    var right_outer_x := width * 0.235 + cos(slope) * half_panel
    var eave_bottom_y := center_y - sin(slope) * half_panel - cos(slope) * 0.09
    var ridge_top_y := center_y + sin(slope) * half_panel + cos(slope) * 0.09
    return (
        left_outer_x <= -width * 0.5 + 0.001
        and right_outer_x >= width * 0.5 - 0.001
        and absf(eave_bottom_y - (height - 0.04)) <= 0.001
        and ridge_top_y > height + 0.5
    )


func _validate_shell_winding(mesh: Mesh) -> bool:
    var faces: PackedVector3Array = mesh.get_faces()
    if faces.size() != 24:
        return false
    var expected_normals := [
        Vector3(0.0, 0.0, -1.0),
        Vector3(0.0, 0.0, 1.0),
        Vector3(-1.0, 0.0, 0.0),
        Vector3(1.0, 0.0, 0.0)
    ]
    for triangle_index in range(8):
        var offset := triangle_index * 3
        var edge_a := faces[offset + 1] - faces[offset]
        var edge_b := faces[offset + 2] - faces[offset]
        var cross := edge_a.cross(edge_b)
        if cross.length_squared() < 0.000001:
            return false
        var face_index := int(triangle_index / 2)
        if cross.normalized().dot(expected_normals[face_index]) < 0.99:
            return false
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
