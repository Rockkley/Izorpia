extends SceneTree

const HouseMeshFactory = preload("res://scripts/house_mesh_factory.gd")


func _initialize() -> void:
    call_deferred("_run")


func _run() -> void:
    var shell := HouseMeshFactory.create_house_shell(6.0, 4.0, 6.0)
    var shell_arrays: Array = shell.surface_get_arrays(0)
    var shell_normals: PackedVector3Array = shell_arrays[Mesh.ARRAY_NORMAL]
    var directions := {"left": false, "right": false, "front": false, "back": false}
    for normal in shell_normals:
        if normal.dot(Vector3.LEFT) > 0.99:
            directions["left"] = true
        elif normal.dot(Vector3.RIGHT) > 0.99:
            directions["right"] = true
        elif normal.dot(Vector3.FORWARD) > 0.99:
            directions["front"] = true
        elif normal.dot(Vector3.BACK) > 0.99:
            directions["back"] = true
    if HouseMeshFactory.get_triangle_count(shell) != 8 or not directions.values().all(func(value): return value):
        push_error("The opaque exterior shell must contain four correctly oriented walls and no interior surfaces.")
        quit(1)
        return

    var roof_panel := HouseMeshFactory.create_roof_panel(4.0, 6.0)
    var roof_arrays: Array = roof_panel.surface_get_arrays(0)
    var roof_normals: PackedVector3Array = roof_arrays[Mesh.ARRAY_NORMAL]
    if roof_normals.is_empty():
        push_error("Pitched roof panel has no normals.")
        quit(1)
        return
    for normal in roof_normals:
        if normal.dot(Vector3.UP) < 0.99:
            push_error("Roof panel winding must face outward/up.")
            quit(1)
            return

    var surfaces := WorldSurfaceLibrary.new()
    surfaces.load_textures()
    var world_root := Node3D.new()
    world_root.name = "HouseShellTestChunk"
    world_root.add_to_group("world_chunk")
    root.add_child(world_root)

    var batcher := StaticGeometryBatcher.new()
    batcher.name = "StaticGeometryBatcherTest"
    root.add_child(batcher)
    batcher.configure(null)

    var context := WorldGenerationContext.new()
    context.configure(world_root, surfaces, batcher, null, Callable())
    var factory := WorldBuildingFactory.new()
    factory.configure(context)

    for index in range(5):
        factory.add_city_house(Vector2(float(index % 3) * 12.0 - 12.0,
            float(index / 3) * 14.0 - 7.0), index)

    var houses := world_root.find_children("*", "Node3D", true, false).filter(
        func(node): return node.is_in_group("city_house")
    )
    if houses.size() != 5:
        push_error("The test did not construct all five roof styles.")
        quit(1)
        return

    var verified_styles := {}
    for house_value in houses:
        var house := house_value as Node3D
        var style := int(house.get_meta("house_roof_style", -1))
        if style < 0 or style > 4 or verified_styles.has(style):
            push_error("House roof-style distribution is invalid.")
            quit(1)
            return
        verified_styles[style] = true
        if not bool(house.get_meta("house_exterior_only", false)):
            push_error("House must explicitly advertise exterior-only geometry.")
            quit(1)
            return
        if int(house.get_meta("house_interior_mesh_count", -1)) != 0:
            push_error("House contains forbidden interior meshes.")
            quit(1)
            return
        var wall_node := house.get_node_or_null("MasonryBody") as MeshInstance3D
        var wall_material := wall_node.material_override as StandardMaterial3D if wall_node != null else null
        if wall_material == null or wall_material.cull_mode != BaseMaterial3D.CULL_BACK:
            push_error("Exterior masonry must use outward-face back-face culling.")
            quit(1)
            return

        var expected_roof_name := "FlatRoofDeck" if style == 1 else "ShedRoof" if style == 3 else "RoofLeft"
        var roof_node := house.find_child(expected_roof_name, true, false) as MeshInstance3D
        if roof_node == null or roof_node.mesh == null:
            push_error("A roof mesh is missing for style %d." % style)
            quit(1)
            return
        var roof_material := roof_node.material_override as StandardMaterial3D
        if roof_material == null or roof_material.cull_mode != BaseMaterial3D.CULL_BACK:
            push_error("Roof material culling is invalid for style %d." % style)
            quit(1)
            return

        if style != 1 and style != 3:
            var left_arrays: Array = roof_node.mesh.surface_get_arrays(0)
            var left_normals: PackedVector3Array = left_arrays[Mesh.ARRAY_NORMAL]
            if left_normals.is_empty():
                push_error("Pitched roof panel has no normals.")
                quit(1)
                return
            for normal in left_normals:
                if normal.dot(Vector3.UP) < 0.99:
                    push_error("Pitched roof panel does not face outward.")
                    quit(1)
                    return

    if verified_styles.size() != 5:
        push_error("Not all five roof styles were verified.")
        quit(1)
        return
    if not world_root.find_children("*", "Node", true, false).filter(
        func(node): return node.is_in_group("house_interior_geometry")
    ).is_empty():
        push_error("A forbidden interior geometry node was found.")
        quit(1)
        return

    await batcher.combine_chunk(world_root)
    await process_frame
    if batcher.get_registered_mesh_count() != 0:
        push_error("Chunk static batching retained source geometry registrations.")
        quit(1)
        return
    var roof_batches := world_root.find_children("*", "MeshInstance3D", true, false).filter(
        func(node): return node.is_in_group("house_roof_detail") and node.is_in_group("static_merged_batch")
    )
    if roof_batches.is_empty():
        push_error("Roof geometry groups did not survive chunk-local batching.")
        quit(1)
        return

    print("HOUSE_SHELL_ROOF_OK styles=%d exterior_faces=4 interior_meshes=0 roof_batches=%d" % [
        verified_styles.size(), roof_batches.size()
    ])
    quit(0)
