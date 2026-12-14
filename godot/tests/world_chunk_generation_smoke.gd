extends SceneTree


func _initialize() -> void:
    call_deferred("_run")


func _run() -> void:
    var coordinates := WorldGenerationPlan.map_chunk_coordinates()
    if coordinates.size() != 36:
        push_error("The city spatial grid must contain exactly 36 chunks.")
        quit(1)
        return

    var seen_chunks := {}
    for coordinate in coordinates:
        var key := "%d:%d" % [coordinate.x, coordinate.y]
        if seen_chunks.has(key):
            push_error("Chunk coordinate was enumerated more than once: " + key)
            quit(1)
            return
        seen_chunks[key] = true
    for x in range(-3, 3):
        for z in range(-3, 3):
            if not seen_chunks.has("%d:%d" % [x, z]):
                push_error("Missing spatial chunk coordinate %d:%d." % [x, z])
                quit(1)
                return

    if WorldGenerationPlan.chunk_coordinates(Vector3(-72.0, 0.0, 0.0)) != Vector2i(-1, 0):
        push_error("Negative chunk-boundary ownership is incorrect.")
        quit(1)
        return
    if WorldGenerationPlan.chunk_coordinates(Vector3(72.0, 0.0, 0.0)) != Vector2i(1, 0):
        push_error("Positive chunk-boundary ownership is incorrect.")
        quit(1)
        return
    if WorldGenerationPlan.chunk_coordinates(Vector3.ZERO) != Vector2i.ZERO:
        push_error("Origin chunk ownership is incorrect.")
        quit(1)
        return

    var city := WorldGenerationPlan.city_block_specs(WorldGenerationPlan.LOT_CENTERS)
    var house_indices := {}
    var house_count := 0
    for block in city:
        for house in block["houses"]:
            var position: Vector2 = house["position"]
            var index := int(house["index"])
            if house_indices.has(index):
                push_error("Stable house index was generated twice.")
                quit(1)
                return
            house_indices[index] = WorldGenerationPlan.chunk_coordinates(
                Vector3(position.x, 0.0, position.y)
            )
            house_count += 1
    if house_count < 120 or house_indices.size() != house_count:
        push_error("House placement was lost or duplicated by chunk routing.")
        quit(1)
        return

    var trees := WorldGenerationPlan.tree_positions(
        WorldGenerationPlan.CITY_LIMIT, WorldGenerationPlan.LOT_CENTERS
    )
    var tree_owners := {}
    for position in trees:
        var owner := WorldGenerationPlan.chunk_coordinates(Vector3(position.x, 0.0, position.y))
        var key := "%d:%d" % [owner.x, owner.y]
        tree_owners[key] = int(tree_owners.get(key, 0)) + 1
    var assigned_trees := 0
    for count in tree_owners.values():
        assigned_trees += int(count)
    if trees.size() != 112 or assigned_trees != 112:
        push_error("Tree placement ownership does not preserve the full vegetation plan.")
        quit(1)
        return

    var lamps := WorldGenerationPlan.street_lamp_specs(
        WorldGenerationPlan.CITY_LANES, WorldGenerationPlan.LOT_CENTERS
    )
    var lamp_owners := {}
    for lamp in lamps:
        var position: Vector2 = lamp["position"]
        var owner := WorldGenerationPlan.chunk_coordinates(Vector3(position.x, 0.0, position.y))
        var key := "%d:%d" % [owner.x, owner.y]
        lamp_owners[key] = int(lamp_owners.get(key, 0)) + 1
    var assigned_lamps := 0
    for count in lamp_owners.values():
        assigned_lamps += int(count)
    if lamps.size() != 224 or assigned_lamps != 224:
        push_error("Streetlamp placement ownership changed.")
        quit(1)
        return

    var bounds := WorldGenerationPlan.chunk_bounds(Vector2i.ZERO)
    if bounds.position != Vector3(-18.0, -4.0, -18.0) or bounds.size != Vector3(108.0, 48.0, 108.0):
        push_error("Chunk culling bounds must retain the safety margin.")
        quit(1)
        return

    print("WORLD_CHUNK_PLAN_OK chunks=%d houses=%d trees=%d lamps=%d" % [
        coordinates.size(), house_count, trees.size(), lamps.size()
    ])
    quit(0)
