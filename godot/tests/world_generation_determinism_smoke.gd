extends SceneTree


func _initialize() -> void:
    call_deferred("_run")


func _run() -> void:
    var city_a := WorldGenerationPlan.city_block_specs(WorldGenerationPlan.LOT_CENTERS)
    var city_b := WorldGenerationPlan.city_block_specs(WorldGenerationPlan.LOT_CENTERS)
    if city_a != city_b or city_a.size() != 49:
        push_error("The 7x7 city block plan must be stable.")
        quit(1)
        return
    var special_counts := {"church": 0, "market": 0, "hospital": 0, "parking": 0, "park_exclusion": 0}
    var house_count := 0
    var next_house_index := 0
    for block in city_a:
        var special := String(block["special"])
        if special_counts.has(special):
            special_counts[special] = int(special_counts[special]) + 1
        for house in block["houses"]:
            if int(house["index"]) != next_house_index:
                push_error("House indices must be contiguous and deterministic.")
                quit(1)
                return
            next_house_index += 1
            house_count += 1
    if house_count < 120 or special_counts != {
        "church": 1, "market": 1, "hospital": 1, "parking": 1, "park_exclusion": 4
    }:
        push_error("Landmark positions or residential density changed.")
        quit(1)
        return
    var trees_a := WorldGenerationPlan.tree_positions(WorldGenerationPlan.CITY_LIMIT, WorldGenerationPlan.LOT_CENTERS)
    var trees_b := WorldGenerationPlan.tree_positions(WorldGenerationPlan.CITY_LIMIT, WorldGenerationPlan.LOT_CENTERS)
    if trees_a != trees_b or trees_a.size() != 112:
        push_error("Tree placement plan changed.")
        quit(1)
        return
    var lamps_a := WorldGenerationPlan.street_lamp_specs(WorldGenerationPlan.CITY_LANES, WorldGenerationPlan.LOT_CENTERS)
    var lamps_b := WorldGenerationPlan.street_lamp_specs(WorldGenerationPlan.CITY_LANES, WorldGenerationPlan.LOT_CENTERS)
    if lamps_a != lamps_b or lamps_a.size() != 224:
        push_error("Streetlamp placement plan changed.")
        quit(1)
        return
    var seed_a := WorldGenerationPlan.spatial_seed(20261213, -4, 9)
    var seed_b := WorldGenerationPlan.spatial_seed(20261213, -4, 9)
    var seed_c := WorldGenerationPlan.spatial_seed(20261213, -3, 9)
    if seed_a != seed_b or seed_a == seed_c:
        push_error("Cell seeds must be stable and coordinate-specific.")
        quit(1)
        return
    print("WORLD_GENERATION_DETERMINISM_OK blocks=%d houses=%d trees=%d lamps=%d" % [
        city_a.size(), house_count, trees_a.size(), lamps_a.size()
    ])
    quit(0)
