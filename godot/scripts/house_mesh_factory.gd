extends RefCounted
class_name HouseMeshFactory


static func create_house_shell(width: float, height: float, depth: float,
        front_openings: Array[Rect2], rear_openings: Array[Rect2]) -> ArrayMesh:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    _add_facade(surface, width, height, -depth * 0.5, front_openings, true)
    _add_facade(surface, width, height, depth * 0.5, rear_openings, false)

    var half_width := width * 0.5
    var half_depth := depth * 0.5
    _add_quad(surface,
        Vector3(-half_width, 0.0, -half_depth),
        Vector3(-half_width, 0.0, half_depth),
        Vector3(-half_width, height, half_depth),
        Vector3(-half_width, height, -half_depth))
    _add_quad(surface,
        Vector3(half_width, 0.0, half_depth),
        Vector3(half_width, 0.0, -half_depth),
        Vector3(half_width, height, -half_depth),
        Vector3(half_width, height, half_depth))
    surface.generate_normals()
    return surface.commit()


static func _add_facade(surface: SurfaceTool, width: float, height: float,
        z: float, openings: Array[Rect2], front: bool) -> void:
    var half_width := width * 0.5
    var x_cuts: Array[float] = [-half_width, half_width]
    var y_cuts: Array[float] = [0.0, height]
    for opening in openings:
        var left := clampf(opening.position.x, -half_width, half_width)
        var right := clampf(opening.end.x, -half_width, half_width)
        var bottom := clampf(opening.position.y, 0.0, height)
        var top := clampf(opening.end.y, 0.0, height)
        if right - left < 0.01 or top - bottom < 0.01:
            continue
        x_cuts.append(left)
        x_cuts.append(right)
        y_cuts.append(bottom)
        y_cuts.append(top)
    x_cuts.sort()
    y_cuts.sort()

    for xi in range(x_cuts.size() - 1):
        var x0 := x_cuts[xi]
        var x1 := x_cuts[xi + 1]
        if x1 - x0 < 0.001:
            continue
        for yi in range(y_cuts.size() - 1):
            var y0 := y_cuts[yi]
            var y1 := y_cuts[yi + 1]
            if y1 - y0 < 0.001:
                continue
            var center := Vector2((x0 + x1) * 0.5, (y0 + y1) * 0.5)
            var inside_opening := false
            for opening in openings:
                if opening.has_point(center):
                    inside_opening = true
                    break
            if inside_opening:
                continue
            var lb := Vector3(x0, y0, z)
            var lt := Vector3(x0, y1, z)
            var rt := Vector3(x1, y1, z)
            var rb := Vector3(x1, y0, z)
            if front:
                _add_quad(surface, lb, lt, rt, rb)
            else:
                _add_quad(surface, lb, rb, rt, lt)


static func create_roof_panel(width: float, depth: float) -> ArrayMesh:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var half_width := width * 0.5
    var half_depth := depth * 0.5
    var lb := Vector3(-half_width, 0.0, -half_depth)
    var rb := Vector3(half_width, 0.0, -half_depth)
    var rt := Vector3(half_width, 0.0, half_depth)
    var lt := Vector3(-half_width, 0.0, half_depth)
    surface.set_uv(Vector2(0.0, 0.0))
    surface.add_vertex(lb)
    surface.set_uv(Vector2(0.0, depth * 0.32))
    surface.add_vertex(lt)
    surface.set_uv(Vector2(width * 0.32, depth * 0.32))
    surface.add_vertex(rt)
    surface.set_uv(Vector2(0.0, 0.0))
    surface.add_vertex(lb)
    surface.set_uv(Vector2(width * 0.32, depth * 0.32))
    surface.add_vertex(rt)
    surface.set_uv(Vector2(width * 0.32, 0.0))
    surface.add_vertex(rb)
    surface.generate_normals()
    return surface.commit()


static func create_gable_end(width: float, base_y: float,
        peak_y: float, depth: float) -> ArrayMesh:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var half_width := width * 0.5
    var half_depth := depth * 0.5
    var left_front := Vector3(-half_width, base_y, -half_depth)
    var right_front := Vector3(half_width, base_y, -half_depth)
    var peak_front := Vector3(0.0, peak_y, -half_depth)
    var left_back := Vector3(-half_width, base_y, half_depth)
    var right_back := Vector3(half_width, base_y, half_depth)
    var peak_back := Vector3(0.0, peak_y, half_depth)
    surface.add_vertex(left_front)
    surface.add_vertex(peak_front)
    surface.add_vertex(right_front)
    surface.add_vertex(left_back)
    surface.add_vertex(right_back)
    surface.add_vertex(peak_back)
    surface.generate_normals()
    return surface.commit()


static func get_triangle_count(mesh: Mesh) -> int:
    if mesh == null:
        return 0
    var triangle_count := 0
    for surface_index in range(mesh.get_surface_count()):
        var arrays := mesh.surface_get_arrays(surface_index)
        if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
            var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
                triangle_count += int(arrays[Mesh.ARRAY_INDEX].size() / 3)
            else:
                triangle_count += int(vertices.size() / 3)
    return triangle_count


static func _add_quad(surface: SurfaceTool, a: Vector3, b: Vector3,
        c: Vector3, d: Vector3) -> void:
    var side_face := is_equal_approx(a.x, b.x) and is_equal_approx(b.x, c.x) and is_equal_approx(c.x, d.x)
    var uv_a := Vector2(a.z, a.y) if side_face else Vector2(a.x, a.y)
    var uv_b := Vector2(b.z, b.y) if side_face else Vector2(b.x, b.y)
    var uv_c := Vector2(c.z, c.y) if side_face else Vector2(c.x, c.y)
    var uv_d := Vector2(d.z, d.y) if side_face else Vector2(d.x, d.y)
    surface.set_uv(uv_a * 0.25)
    surface.add_vertex(a)
    surface.set_uv(uv_b * 0.25)
    surface.add_vertex(b)
    surface.set_uv(uv_c * 0.25)
    surface.add_vertex(c)
    surface.set_uv(uv_a * 0.25)
    surface.add_vertex(a)
    surface.set_uv(uv_c * 0.25)
    surface.add_vertex(c)
    surface.set_uv(uv_d * 0.25)
    surface.add_vertex(d)
