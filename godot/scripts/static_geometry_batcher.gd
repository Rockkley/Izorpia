class_name StaticGeometryBatcher
extends Node3D

signal progress_requested(message: String, progress: float)
signal diagnostic_event_requested(event_name: String, data: Dictionary)

const CHUNK_SIZE := 72.0
const INITIAL_RADIUS := 78.0
const INITIAL_LOD_BUDGET := 96
const MERGE_SOURCE_MESHES_PER_SLICE := 16
const MERGE_SLICE_BUDGET_USEC := 4000
const MAX_SOURCE_MESHES_PER_BATCH := 64

var player: PlayerController
var static_batch_count := 0
var static_shadow_batch_count := 0
var initial_batch_count := 0
var merge_complete := false
var merge_total_groups := 0
var merge_started_usec := 0
var lod_generated_meshes := 0
var lod_generated_levels := 0
var lod_source_triangles := 0
var lod_reduced_triangles := 0

var _registered_meshes: Array[MeshInstance3D] = []
var _lod_mesh_cache: Dictionary = {}


func configure(target_player: PlayerController) -> void:
    player = target_player


func register_mesh(instance: MeshInstance3D) -> void:
    if is_instance_valid(instance):
        _registered_meshes.append(instance)


func get_registered_mesh_count() -> int:
    return _registered_meshes.size()


func unregister_meshes(instances: Array[MeshInstance3D]) -> void:
    if instances.is_empty():
        return
    var removed_ids: Dictionary = {}
    for instance in instances:
        if is_instance_valid(instance):
            removed_ids[instance.get_instance_id()] = true
    if removed_ids.is_empty():
        return

    var retained: Array[MeshInstance3D] = []
    for registered in _registered_meshes:
        if not is_instance_valid(registered):
            continue
        if not removed_ids.has(registered.get_instance_id()):
            retained.append(registered)
    _registered_meshes = retained


static func _should_yield_merge_slice(processed_instances: int, elapsed_usec: int) -> bool:
    return (
        processed_instances >= MERGE_SOURCE_MESHES_PER_SLICE
        or elapsed_usec >= MERGE_SLICE_BUDGET_USEC
    )


func _split_static_group(group: Dictionary) -> Array[Dictionary]:
    var source_instances: Array = group.get("instances", [])
    var batches: Array[Dictionary] = []
    if source_instances.size() <= MAX_SOURCE_MESHES_PER_BATCH:
        batches.append(group)
        return batches

    var start := 0
    while start < source_instances.size():
        var batch_instances: Array = []
        var end := mini(start + MAX_SOURCE_MESHES_PER_BATCH, source_instances.size())
        for index in range(start, end):
            batch_instances.append(source_instances[index])
        batches.append({
            "instances": batch_instances,
            "origin": group["origin"],
            "material": group["material"]
        })
        start = end
    return batches


func combine_registered_into(target_root: Node3D, generate_lod: bool = true) -> int:
    if not is_instance_valid(target_root):
        return 0
    var groups: Dictionary = {}
    var processed := 0
    for instance in _registered_meshes:
        if not is_instance_valid(instance) or instance.mesh == null:
            continue
        if bool(instance.get_meta("preserve_runtime", false)):
            continue
        var material: Material = instance.material_override
        if material == null:
            continue
        var key: String
        var origin: Vector3
        if target_root.has_meta("chunk_coordinates"):
            # A procedural target root is already one 72 m spatial cell.
            # Group once per material inside that root rather than splitting
            # it again at global grid boundaries; this removes duplicate
            # draw submissions for houses/props that straddle cell edges.
            var coordinates: Vector2i = target_root.get_meta("chunk_coordinates")
            key = str(material.get_instance_id())
            origin = Vector3(
                (float(coordinates.x) + 0.5) * CHUNK_SIZE,
                0.0,
                (float(coordinates.y) + 0.5) * CHUNK_SIZE
            )
        else:
            # The full-map terrain root is not itself a spatial cell, so keep
            # the original world-grid subdivision for its broad surfaces.
            var chunk_x := floori(instance.global_position.x / CHUNK_SIZE)
            var chunk_z := floori(instance.global_position.z / CHUNK_SIZE)
            key = "%d:%d:%d" % [material.get_instance_id(), chunk_x, chunk_z]
            origin = Vector3(
                float(chunk_x) * CHUNK_SIZE + CHUNK_SIZE * 0.5,
                0.0,
                float(chunk_z) * CHUNK_SIZE + CHUNK_SIZE * 0.5
            )
        if not groups.has(key):
            groups[key] = {"instances": [], "origin": origin, "material": material}
        var group: Dictionary = groups[key]
        var instances: Array = group["instances"]
        instances.append(instance)
        group["instances"] = instances
        processed += 1
        if processed % 128 == 0:
            await get_tree().process_frame
    _registered_meshes.clear()

    var keys: Array = groups.keys()
    keys.sort()
    var slow_slice_diagnostics: Dictionary = {}
    var expensive_operation_diagnostics: Dictionary = {}
    for key_value in keys:
        var group_key := String(key_value)
        var source_batches := _split_static_group(groups[key_value])
        for batch_index in range(source_batches.size()):
            var allow_lod := generate_lod and lod_generated_meshes < INITIAL_LOD_BUDGET
            var batch_key := group_key if source_batches.size() == 1 else "%s:%02d" % [group_key, batch_index]
            await _merge_static_group(batch_key, source_batches[batch_index], allow_lod, target_root, slow_slice_diagnostics, expensive_operation_diagnostics)
    _emit_slow_slice_diagnostics(slow_slice_diagnostics)
    _emit_expensive_operation_diagnostics(expensive_operation_diagnostics)
    merge_total_groups += keys.size()
    return keys.size()


func combine_initial() -> Dictionary:
    merge_started_usec = Time.get_ticks_usec()
    static_batch_count = 0
    static_shadow_batch_count = 0
    var groups: Dictionary = {}
    var processed_meshes := 0
    var total_meshes := _registered_meshes.size()

    for instance in _registered_meshes:
        if not is_instance_valid(instance) or instance.mesh == null:
            continue
        if instance.has_meta("preserve_runtime") and bool(instance.get_meta("preserve_runtime")):
            continue
        var material: Material = instance.material_override
        if material == null:
            continue

        var chunk_x := floori(instance.global_position.x / CHUNK_SIZE)
        var chunk_z := floori(instance.global_position.z / CHUNK_SIZE)
        var key := "%d:%d:%d" % [material.get_instance_id(), chunk_x, chunk_z]
        var origin := Vector3(
            float(chunk_x) * CHUNK_SIZE + CHUNK_SIZE * 0.5,
            0.0,
            float(chunk_z) * CHUNK_SIZE + CHUNK_SIZE * 0.5
        )
        if not groups.has(key):
            groups[key] = {
                "instances": [],
                "origin": origin,
                "material": material
            }
        var group: Dictionary = groups[key]
        var instances: Array = group["instances"]
        instances.append(instance)
        group["instances"] = instances
        processed_meshes += 1
        if processed_meshes % 128 == 0:
            await get_tree().process_frame

    _registered_meshes.clear()
    merge_total_groups = groups.size()
    var sorted_groups: Array = []
    for group_key in groups.keys():
        var group: Dictionary = groups[group_key]
        sorted_groups.append({
            "key": String(group_key),
            "distance": _chunk_distance_to_player(group)
        })
    sorted_groups.sort_custom(
        func(a: Dictionary, b: Dictionary) -> bool:
            return float(a["distance"]) < float(b["distance"])
    )

    var remaining_groups: Dictionary = {}
    var slow_slice_diagnostics: Dictionary = {}
    var expensive_operation_diagnostics: Dictionary = {}
    var initial_group_count := 0
    for entry in sorted_groups:
        var group_key := String(entry["key"])
        var group: Dictionary = groups[group_key]
        if float(entry["distance"]) <= INITIAL_RADIUS:
            var source_batches := _split_static_group(group)
            for batch_index in range(source_batches.size()):
                var generate_initial_lod := lod_generated_meshes < INITIAL_LOD_BUDGET
                var batch_key := group_key if source_batches.size() == 1 else "%s:%02d" % [group_key, batch_index]
                await _merge_static_group(batch_key, source_batches[batch_index], generate_initial_lod, null, slow_slice_diagnostics, expensive_operation_diagnostics)
            initial_group_count += 1
            if initial_group_count % 2 == 0:
                progress_requested.emit("Подготовка ближайших кварталов...", 0.95)
                await get_tree().process_frame
        else:
            remaining_groups[group_key] = group

    _emit_slow_slice_diagnostics(slow_slice_diagnostics)
    _emit_expensive_operation_diagnostics(expensive_operation_diagnostics)
    initial_batch_count = static_batch_count
    print("STATIC_INITIAL_READY batches=%d total_groups=%d remaining_groups=%d source_meshes=%d lod_meshes=%d lod_budget=%d" % [
        initial_batch_count, merge_total_groups, remaining_groups.size(), total_meshes,
        lod_generated_meshes, INITIAL_LOD_BUDGET
    ])
    diagnostic_event_requested.emit("STATIC_INITIAL_READY", {
        "batches": initial_batch_count,
        "total_groups": merge_total_groups,
        "remaining_groups": remaining_groups.size(),
        "source_meshes": total_meshes,
        "lod_meshes": lod_generated_meshes,
        "lod_budget": INITIAL_LOD_BUDGET
    })
    if remaining_groups.is_empty():
        merge_complete = true
    return remaining_groups


func finish_remaining(remaining_groups: Dictionary) -> void:
    var sorted_groups: Array = []
    for group_key in remaining_groups.keys():
        var group: Dictionary = remaining_groups[group_key]
        sorted_groups.append({
            "key": String(group_key),
            "distance": _chunk_distance_to_player(group)
        })
    sorted_groups.sort_custom(
        func(a: Dictionary, b: Dictionary) -> bool:
            return float(a["distance"]) < float(b["distance"])
    )

    var completed := 0
    var slow_slice_diagnostics: Dictionary = {}
    var expensive_operation_diagnostics: Dictionary = {}
    for entry in sorted_groups:
        var group_key := String(entry["key"])
        var source_batches := _split_static_group(remaining_groups[group_key])
        for batch_index in range(source_batches.size()):
            var batch_key := group_key if source_batches.size() == 1 else "%s:%02d" % [group_key, batch_index]
            await _merge_static_group(batch_key, source_batches[batch_index], false, null, slow_slice_diagnostics, expensive_operation_diagnostics)
        completed += 1
        await get_tree().process_frame

    _emit_slow_slice_diagnostics(slow_slice_diagnostics)
    _emit_expensive_operation_diagnostics(expensive_operation_diagnostics)
    merge_complete = true
    var elapsed := float(Time.get_ticks_usec() - merge_started_usec) / 1000000.0
    print("STATIC_MERGE_COMPLETE batches=%d shadow_batches=%d lod_meshes=%d lod_levels=%d seconds=%.2f" % [
        static_batch_count, static_shadow_batch_count, lod_generated_meshes,
        lod_generated_levels, elapsed
    ])
    diagnostic_event_requested.emit("STATIC_MERGE_COMPLETE", {
        "batches": static_batch_count,
        "shadow_batches": static_shadow_batch_count,
        "lod_meshes": lod_generated_meshes,
        "lod_levels": lod_generated_levels,
        "seconds": elapsed
    })


func _mesh_triangle_count(source_mesh: Mesh) -> int:
    var triangle_count := 0
    for surface_index in source_mesh.get_surface_count():
        var arrays: Array = source_mesh.surface_get_arrays(surface_index)
        if arrays.is_empty():
            continue
        var indices_value = null
        if arrays.size() > Mesh.ARRAY_INDEX:
            indices_value = arrays[Mesh.ARRAY_INDEX]
        if indices_value != null and indices_value is PackedInt32Array:
            var indices := indices_value as PackedInt32Array
            if not indices.is_empty():
                triangle_count += int(indices.size() / 3)
            elif arrays.size() > Mesh.ARRAY_VERTEX:
                var vertices := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
                triangle_count += int(vertices.size() / 3)
        elif arrays.size() > Mesh.ARRAY_VERTEX:
            var vertices := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
            triangle_count += int(vertices.size() / 3)
    return triangle_count


func _mesh_with_generated_lods(source_mesh: Mesh, minimum_triangles: int = 512) -> Mesh:
    var cache_key := source_mesh.get_instance_id()
    if _lod_mesh_cache.has(cache_key):
        return _lod_mesh_cache[cache_key] as Mesh

    var source_triangles := _mesh_triangle_count(source_mesh)
    if source_triangles < minimum_triangles:
        _lod_mesh_cache[cache_key] = source_mesh
        return source_mesh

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

    var generated_levels := 0
    var reduced_triangles := 0
    for surface_index in import_mesh.get_surface_count():
        var surface_lod_count := import_mesh.get_surface_lod_count(surface_index)
        generated_levels += surface_lod_count
        if surface_lod_count > 0:
            var lowest_lod := import_mesh.get_surface_lod_indices(
                surface_index, surface_lod_count - 1
            )
            reduced_triangles += int(lowest_lod.size() / 3)

    if generated_levels == 0:
        _lod_mesh_cache[cache_key] = source_mesh
        return source_mesh

    var lod_mesh: Mesh = import_mesh.get_mesh()
    _lod_mesh_cache[cache_key] = lod_mesh
    lod_generated_meshes += 1
    lod_generated_levels += generated_levels
    lod_source_triangles += source_triangles
    lod_reduced_triangles += reduced_triangles
    return lod_mesh


func _chunk_distance_to_player(group: Dictionary) -> float:
    var origin: Vector3 = group["origin"]
    var half_extent := CHUNK_SIZE * 0.5
    var dx := maxf(absf(player.global_position.x - origin.x) - half_extent, 0.0)
    var dz := maxf(absf(player.global_position.z - origin.z) - half_extent, 0.0)
    return Vector2(dx, dz).length()


func _emit_slow_slice_diagnostics(aggregate: Dictionary) -> void:
    var slow_slice_count := int(aggregate.get("slow_slice_count", 0))
    if slow_slice_count <= 0:
        return
    # DiagnosticsLogger flushes synchronously. Emit one aggregate per complete
    # merge pass/chunk, not one event per 16-mesh slice or 64-mesh sub-batch.
    diagnostic_event_requested.emit("STATIC_MERGE_SLOW_SLICES", {
        "slow_group_count": int(aggregate.get("slow_group_count", 0)),
        "slow_slice_count": slow_slice_count,
        "slow_slice_total_ms": float(aggregate.get("slow_slice_total_ms", 0.0)),
        "slow_slice_max_ms": float(aggregate.get("slow_slice_max_ms", 0.0))
    })


func _emit_expensive_operation_diagnostics(aggregate: Dictionary) -> void:
    var expensive_group_count := int(aggregate.get("expensive_group_count", 0))
    if expensive_group_count <= 0:
        return
    # DiagnosticsLogger flushes synchronously. Emit once per complete merge
    # pass/chunk rather than once for every material group.
    diagnostic_event_requested.emit("STATIC_MERGE_EXPENSIVE_OPERATIONS", {
        "expensive_group_count": expensive_group_count,
        "source_meshes": int(aggregate.get("source_meshes", 0)),
        "triangles": int(aggregate.get("triangles", 0)),
        "surface_tool_commit_total_ms": float(aggregate.get("surface_tool_commit_total_ms", 0.0)),
        "surface_tool_commit_max_ms": float(aggregate.get("surface_tool_commit_max_ms", 0.0)),
        "lod_generation_total_ms": float(aggregate.get("lod_generation_total_ms", 0.0)),
        "lod_generation_max_ms": float(aggregate.get("lod_generation_max_ms", 0.0))
    })


func _merge_static_group(
    key: String,
    group: Dictionary,
    generate_lod: bool,
    target_parent: Node3D,
    slow_slice_diagnostics: Dictionary,
    expensive_operation_diagnostics: Dictionary
) -> void:
    var builder := SurfaceTool.new()
    builder.begin(Mesh.PRIMITIVE_TRIANGLES)
    var material: Material = group["material"]
    builder.set_material(material)
    var origin: Vector3 = group["origin"]
    var inverse_origin := Transform3D(Basis(), origin).affine_inverse()
    var source_instances: Array = group["instances"]
    var merged_source_groups: Dictionary = {}
    var appended_instances := 0
    var slice_instance_count := 0
    var merge_slice_started_usec := Time.get_ticks_usec()
    var slow_slice_count := 0
    var slow_slice_total_ms := 0.0
    var slow_slice_max_ms := 0.0

    for instance in source_instances:
        if not is_instance_valid(instance) or instance.mesh == null:
            continue
        # Preserve semantic surface groups after source meshes are replaced by
        # merged batches, so post-merge audits inspect the rendered geometry.
        for group_name in ["surface_road", "surface_sidewalk", "surface_curb", "surface_road_marking", "surface_crosswalk", "light_receiver_surface", "house_geometry", "house_wall_shell", "house_roof_detail", "house_window_detail", "house_cornice_detail", "house_gutter_detail", "house_garage_detail", "house_lod_safe", "world_window_glow_material", "world_sign_glow_material", "world_lamp_glow_material"]:
            if instance.is_in_group(group_name):
                merged_source_groups[group_name] = true
        var source_mesh: Mesh = instance.mesh
        var local_transform: Transform3D = inverse_origin * instance.global_transform
        for surface_index in source_mesh.get_surface_count():
            builder.append_from(source_mesh, surface_index, local_transform)
        instance.queue_free()
        appended_instances += 1
        slice_instance_count += 1
        var slice_elapsed_usec := Time.get_ticks_usec() - merge_slice_started_usec
        if _should_yield_merge_slice(slice_instance_count, slice_elapsed_usec):
            var slice_ms := float(slice_elapsed_usec) / 1000.0
            if slice_ms >= 8.0:
                slow_slice_count += 1
                slow_slice_total_ms += slice_ms
                slow_slice_max_ms = maxf(slow_slice_max_ms, slice_ms)
            await get_tree().process_frame
            # Start the next slice after the yielded frame; do not count its
            # frame wait as time spent appending source meshes.
            merge_slice_started_usec = Time.get_ticks_usec()
            slice_instance_count = 0

    if slice_instance_count > 0:
        var final_slice_ms := float(Time.get_ticks_usec() - merge_slice_started_usec) / 1000.0
        if final_slice_ms >= 8.0:
            slow_slice_count += 1
            slow_slice_total_ms += final_slice_ms
            slow_slice_max_ms = maxf(slow_slice_max_ms, final_slice_ms)
        await get_tree().process_frame
    if slow_slice_count > 0:
        slow_slice_diagnostics["slow_slice_count"] = int(slow_slice_diagnostics.get("slow_slice_count", 0)) + slow_slice_count
        slow_slice_diagnostics["slow_slice_total_ms"] = float(slow_slice_diagnostics.get("slow_slice_total_ms", 0.0)) + slow_slice_total_ms
        slow_slice_diagnostics["slow_slice_max_ms"] = maxf(
            float(slow_slice_diagnostics.get("slow_slice_max_ms", 0.0)),
            slow_slice_max_ms
        )
        slow_slice_diagnostics["slow_group_count"] = int(slow_slice_diagnostics.get("slow_group_count", 0)) + 1
    var commit_started_usec := Time.get_ticks_usec()
    var merged_mesh := builder.commit()
    var commit_ms := float(Time.get_ticks_usec() - commit_started_usec) / 1000.0
    if merged_mesh == null or merged_mesh.get_surface_count() == 0:
        return
    # LOD simplification can collapse small facade UV islands and roof features.
    # Preserve residential batches at full detail; other world batches still use LOD.
    var has_house_geometry: bool = merged_source_groups.has("house_geometry")
    var has_house_lod_safe_geometry: bool = (
        has_house_geometry and merged_source_groups.has("house_lod_safe")
    )
    var should_generate_lod: bool = generate_lod and (
        not has_house_geometry or has_house_lod_safe_geometry
    )
    # Keep the established 512-triangle minimum. Per-material residential
    # batches inside a single streamed chunk are usually smaller; they should
    # remain full-detail rather than paying LOD generation cost for no result.
    var lod_minimum_triangles := 512
    var lod_started_usec := Time.get_ticks_usec()
    var optimized_mesh: Mesh = (
        _mesh_with_generated_lods(merged_mesh, lod_minimum_triangles)
        if should_generate_lod else merged_mesh
    )
    var lod_ms := float(Time.get_ticks_usec() - lod_started_usec) / 1000.0
    var generated_lod: bool = should_generate_lod and optimized_mesh != merged_mesh
    if commit_ms >= 8.0 or lod_ms >= 8.0:
        expensive_operation_diagnostics["expensive_group_count"] = int(
            expensive_operation_diagnostics.get("expensive_group_count", 0)
        ) + 1
        expensive_operation_diagnostics["source_meshes"] = int(
            expensive_operation_diagnostics.get("source_meshes", 0)
        ) + source_instances.size()
        expensive_operation_diagnostics["triangles"] = int(
            expensive_operation_diagnostics.get("triangles", 0)
        ) + _mesh_triangle_count(merged_mesh)
        expensive_operation_diagnostics["surface_tool_commit_total_ms"] = float(
            expensive_operation_diagnostics.get("surface_tool_commit_total_ms", 0.0)
        ) + commit_ms
        expensive_operation_diagnostics["surface_tool_commit_max_ms"] = maxf(
            float(expensive_operation_diagnostics.get("surface_tool_commit_max_ms", 0.0)),
            commit_ms
        )
        expensive_operation_diagnostics["lod_generation_total_ms"] = float(
            expensive_operation_diagnostics.get("lod_generation_total_ms", 0.0)
        ) + lod_ms
        expensive_operation_diagnostics["lod_generation_max_ms"] = maxf(
            float(expensive_operation_diagnostics.get("lod_generation_max_ms", 0.0)),
            lod_ms
        )
    var batch := MeshInstance3D.new()
    batch.name = "StaticMergedBatch_%s" % key
    batch.mesh = optimized_mesh
    batch.layers = 1
    batch.add_to_group("static_merged_batch")
    for group_name in merged_source_groups.keys():
        batch.add_to_group(String(group_name))
    batch.material_override = material
    batch.set_meta("background_lod_deferred", not generate_lod)
    batch.set_meta("lod_generated", generated_lod)
    batch.set_meta("house_geometry_preserved", has_house_geometry)
    batch.set_meta("house_lod_safe", has_house_lod_safe_geometry)
    batch.position = origin
    # Flat road paint is a visual overlay, not a volumetric occluder. Its
    # shadow silhouettes create duplicate dark stripes on the asphalt.
    var flat_paint_overlay := (
        merged_source_groups.has("surface_road_marking")
        or merged_source_groups.has("surface_crosswalk")
    )
    batch.cast_shadow = (
        GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        if flat_paint_overlay
        else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    )
    batch.visibility_range_end = 0.0
    batch.visibility_range_end_margin = 0.0
    batch.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
    batch.lod_bias = 1.25
    batch.set_meta("static_shadow_batch", not flat_paint_overlay)
    batch.set_meta("flat_paint_overlay", flat_paint_overlay)
    var batch_parent := target_parent if is_instance_valid(target_parent) else self
    batch_parent.add_child(batch)
    static_batch_count += 1
    if not flat_paint_overlay:
        static_shadow_batch_count += 1


func release_temporary_resources() -> void:
    _registered_meshes.clear()
    _lod_mesh_cache.clear()
