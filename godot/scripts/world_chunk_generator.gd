class_name WorldChunkGenerator
extends RefCounted

var context: WorldGenerationContext
var terrain_builder: TerrainBuilder
var city_block_builder: CityBlockBuilder
var vegetation_builder: VegetationBuilder
var street_furniture_builder: StreetFurnitureBuilder
var street_lighting_builder: StreetLightingBuilder
var geometry_batcher: StaticGeometryBatcher


func configure(
    generation_context: WorldGenerationContext,
    terrain: TerrainBuilder,
    city_blocks: CityBlockBuilder,
    vegetation: VegetationBuilder,
    street_furniture: StreetFurnitureBuilder,
    street_lighting: StreetLightingBuilder,
    batcher: StaticGeometryBatcher
) -> void:
    context = generation_context
    terrain_builder = terrain
    city_block_builder = city_blocks
    vegetation_builder = vegetation
    street_furniture_builder = street_furniture
    street_lighting_builder = street_lighting
    geometry_batcher = batcher


func build_chunk(coordinates: Vector2i) -> Node3D:
    var previous_root := context.world_root
    var chunk_root := Node3D.new()
    chunk_root.name = "WorldChunk_%d_%d" % [coordinates.x, coordinates.y]
    chunk_root.position = Vector3.ZERO
    chunk_root.add_to_group("world_chunk")
    chunk_root.set_meta("world_chunk", true)
    chunk_root.set_meta("chunk_x", coordinates.x)
    chunk_root.set_meta("chunk_z", coordinates.y)
    chunk_root.set_meta("chunk_seed", WorldGenerationPlan.spatial_seed(
        WorldGenerationPlan.WORLD_SEED, coordinates.x, coordinates.y
    ))

    # All generated transforms are world-space relative to this identity root.
    # Static batching sees only this chunk's registered meshes and cannot retain
    # a second whole-world source-mesh registry.
    context.set_world_root(chunk_root)
    var terrain_count := await terrain_builder.build_chunk(coordinates)
    var city_count := await city_block_builder.build_chunk(coordinates)
    var vegetation_count := await vegetation_builder.build_chunk(coordinates)
    var light_count := await street_lighting_builder.build_chunk(coordinates)
    street_furniture_builder.build_chunk(coordinates)
    var batches := await geometry_batcher.combine_chunk(chunk_root)
    city_block_builder.building_factory.accent_lights.clear()
    city_block_builder.building_factory.window_glow_materials.clear()
    city_block_builder.building_factory.sign_glow_materials.clear()
    # Glow resources are intentionally unique per chunk. DayNightCycle can then
    # unregister an unloaded chunk without dropping a shared neighbour material.
    city_block_builder.building_factory.clear_material_caches()
    street_lighting_builder.lamps.clear()
    street_lighting_builder.traffic_signal_groups.clear()

    chunk_root.set_meta("generated_terrain_items", terrain_count)
    chunk_root.set_meta("generated_city_items", city_count)
    chunk_root.set_meta("generated_vegetation_items", vegetation_count)
    chunk_root.set_meta("generated_lighting_items", light_count)
    chunk_root.set_meta("generated_static_batches", batches)
    context.set_world_root(previous_root)
    return chunk_root
