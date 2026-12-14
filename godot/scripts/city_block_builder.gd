class_name CityBlockBuilder
extends RefCounted

var context: WorldGenerationContext
var building_factory: WorldBuildingFactory
var landmark_builders: Dictionary = {}


func configure(generation_context: WorldGenerationContext, factory: WorldBuildingFactory, builders: Dictionary) -> void:
    context = generation_context
    building_factory = factory
    landmark_builders = builders


func build() -> void:
    var blocks := WorldGenerationPlan.city_block_specs(WorldGenerationPlan.LOT_CENTERS)
    var block_count := blocks.size()
    for block in blocks:
        var center: Vector2 = block["center"]
        match String(block["special"]):
            "church":
                _build_landmark("church", center)
            "market":
                _build_landmark("market", center)
            "hospital":
                _build_landmark("hospital", center)
            "parking":
                _build_landmark("parking", center)
            "park_exclusion":
                pass
            _:
                for house_spec in block["houses"]:
                    var house_position: Vector2 = house_spec["position"]
                    var house_index: int = int(house_spec["index"])
                    building_factory.add_city_house(house_position, house_index)
        context.set_loading_progress(
            "Застройка города и общественных зон...",
            0.16 + 0.34 * float(int(block["block_index"]) + 1) / float(block_count)
        )
        await context.world_root.get_tree().process_frame
    _build_landmark("park", Vector2(54.0, 54.0))


func _build_landmark(builder_name: String, center: Vector2) -> void:
    var builder: Callable = landmark_builders.get(builder_name, Callable())
    if builder.is_valid():
        builder.call(center)



func build_chunk(coordinates: Vector2i) -> int:
    var blocks := WorldGenerationPlan.city_block_specs(WorldGenerationPlan.LOT_CENTERS)
    var generated := 0
    for block in blocks:
        var center: Vector2 = block["center"]
        var special := String(block["special"])
        if special.is_empty():
            for house_spec in block["houses"]:
                var house_position: Vector2 = house_spec["position"]
                if WorldGenerationPlan.chunk_coordinates(Vector3(
                        house_position.x, 0.0, house_position.y
                )) != coordinates:
                    continue
                building_factory.add_city_house(
                    house_position, int(house_spec["index"])
                )
                generated += 1
        elif WorldGenerationPlan.chunk_coordinates(Vector3(
                center.x, 0.0, center.y
        )) == coordinates:
            match special:
                "church":
                    _build_landmark("church", center)
                    generated += 1
                "market":
                    _build_landmark("market", center)
                    generated += 1
                "hospital":
                    _build_landmark("hospital", center)
                    generated += 1
                "parking":
                    _build_landmark("parking", center)
                    generated += 1
                "park_exclusion":
                    pass
        context.set_loading_progress(
            "Загрузка квартала %d:%d..." % [coordinates.x, coordinates.y],
            0.08 + 0.22 * float(int(block["block_index"]) + 1) / float(blocks.size())
        )
        await context.get_scene_tree().process_frame
    if WorldGenerationPlan.chunk_coordinates(Vector3(54.0, 0.0, 54.0)) == coordinates:
        _build_landmark("park", Vector2(54.0, 54.0))
        generated += 1
    return generated
