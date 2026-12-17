class_name CityBlockBuilder
extends RefCounted

var context: WorldGenerationContext
var building_factory: WorldBuildingFactory
var landmark_builders: Dictionary = {}
var async_house_builder: Callable


func configure(generation_context: WorldGenerationContext, factory: WorldBuildingFactory, builders: Dictionary,
        house_builder: Callable = Callable()) -> void:
    context = generation_context
    building_factory = factory
    landmark_builders = builders
    async_house_builder = house_builder


func build() -> void:
    var blocks := WorldGenerationPlan.city_block_specs(WorldGenerationPlan.LOT_CENTERS)
    var block_count := blocks.size()
    for block in blocks:
        if not context.is_generation_current():
            return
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
                    if not context.is_generation_current():
                        return
                    if async_house_builder.is_valid():
                        var house_completed = await async_house_builder.call(house_position, house_index)
                        if not bool(house_completed) or not context.is_generation_current():
                            return
                    else:
                        building_factory.add_city_house(house_position, house_index)
                    await context.world_root.get_tree().process_frame
        context.set_loading_progress(
            "Застройка города и общественных зон...",
            0.16 + 0.34 * float(int(block["block_index"]) + 1) / float(block_count)
        )
        await context.world_root.get_tree().process_frame
        if not context.is_generation_current():
            return
    await _build_landmark("park", Vector2(54.0, 54.0))


func build_region(bounds: AABB) -> void:
    # Generate only deterministic city blocks assigned to this spatial cell.
    # Chunk ownership is based on block centers; expanded runtime bounds keep
    # edge-spanning facades visible whenever the neighbouring cell is loaded.
    var blocks := WorldGenerationPlan.city_block_specs(WorldGenerationPlan.LOT_CENTERS)
    var block_count := 0
    for block in blocks:
        if not context.is_generation_current():
            return
        var center: Vector2 = block["center"]
        if not _contains_xz(bounds, center):
            continue
        block_count += 1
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
                    if not context.is_generation_current():
                        return
                    if async_house_builder.is_valid():
                        var house_completed = await async_house_builder.call(house_position, house_index)
                        if not bool(house_completed) or not context.is_generation_current():
                            return
                    else:
                        building_factory.add_city_house(house_position, house_index)
                    await context.world_root.get_tree().process_frame
        await context.world_root.get_tree().process_frame
        if not context.is_generation_current():
            return
    if _contains_xz(bounds, Vector2(54.0, 54.0)):
        await _build_landmark("park", Vector2(54.0, 54.0))


func _contains_xz(bounds: AABB, position: Vector2) -> bool:
    var end := bounds.position + bounds.size
    return position.x >= bounds.position.x and position.x < end.x \
        and position.y >= bounds.position.z and position.y < end.z


func _build_landmark(builder_name: String, center: Vector2) -> void:
    var builder: Callable = landmark_builders.get(builder_name, Callable())
    if builder.is_valid():
        await builder.call(center)
