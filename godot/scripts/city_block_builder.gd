class_name CityBlockBuilder
extends RefCounted

var context: WorldGenerationContext
var house_builder: Callable
var landmark_builders: Dictionary = {}


func configure(
    generation_context: WorldGenerationContext,
    house_builder_callback: Callable,
    builders: Dictionary
) -> void:
    context = generation_context
    house_builder = house_builder_callback
    landmark_builders = builders


func build() -> void:
    var blocks := WorldGenerationPlan.city_block_specs(WorldGenerationPlan.LOT_CENTERS)
    var block_count := blocks.size()
    for block in blocks:
        var center: Vector2 = block["center"]
        match String(block["special"]):
            "church":
                await _build_landmark("church", center)
            "market":
                await _build_landmark("market", center)
            "hospital":
                await _build_landmark("hospital", center)
            "parking":
                await _build_landmark("parking", center)
            "park_exclusion":
                pass
            _:
                for house_spec in block["houses"]:
                    var house_position: Vector2 = house_spec["position"]
                    var house_index: int = int(house_spec["index"])
                    await _build_city_house(house_position, house_index)
        context.set_loading_progress(
            "Застройка города и общественных зон...",
            0.16 + 0.34 * float(int(block["block_index"]) + 1) / float(block_count)
        )
        await context.world_root.get_tree().process_frame
    await _build_landmark("park", Vector2(54.0, 54.0))


func build_region(bounds: AABB) -> void:
    # Generate only deterministic city blocks assigned to this spatial cell.
    # Chunk ownership is based on block centers; expanded runtime bounds keep
    # edge-spanning facades visible whenever the neighbouring cell is loaded.
    var blocks := WorldGenerationPlan.city_block_specs(WorldGenerationPlan.LOT_CENTERS)
    var block_count := 0
    for block in blocks:
        if context.is_generation_cancelled():
            return
        var center: Vector2 = block["center"]
        if not _contains_xz(bounds, center):
            continue
        block_count += 1
        match String(block["special"]):
            "church":
                await _build_landmark("church", center)
                if context.is_generation_cancelled():
                    return
            "market":
                await _build_landmark("market", center)
                if context.is_generation_cancelled():
                    return
            "hospital":
                await _build_landmark("hospital", center)
                if context.is_generation_cancelled():
                    return
            "parking":
                await _build_landmark("parking", center)
                if context.is_generation_cancelled():
                    return
            "park_exclusion":
                pass
            _:
                for house_spec in block["houses"]:
                    var house_position: Vector2 = house_spec["position"]
                    var house_index: int = int(house_spec["index"])
                    if context.is_generation_cancelled():
                        return
                    await _build_city_house(house_position, house_index)
                    if context.is_generation_cancelled():
                        return
        await context.world_root.get_tree().process_frame
        if context.is_generation_cancelled():
            return
    if _contains_xz(bounds, Vector2(54.0, 54.0)) and not context.is_generation_cancelled():
        await _build_landmark("park", Vector2(54.0, 54.0))
        if context.is_generation_cancelled():
            return


func _build_city_house(position: Vector2, index: int) -> void:
    if house_builder.is_valid():
        await house_builder.call(position, index)


func _contains_xz(bounds: AABB, position: Vector2) -> bool:
    var end := bounds.position + bounds.size
    return position.x >= bounds.position.x and position.x < end.x \
        and position.y >= bounds.position.z and position.y < end.z


func _build_landmark(builder_name: String, center: Vector2) -> void:
    var builder: Callable = landmark_builders.get(builder_name, Callable())
    if builder.is_valid():
        await builder.call(center)
