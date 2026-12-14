class_name WorldGenerationPlan
extends RefCounted

const CITY_LIMIT := 148.0
const CITY_LANES := [-126.0, -90.0, -54.0, -18.0, 18.0, 54.0, 90.0, 126.0]
const LOT_CENTERS := [-108.0, -72.0, -36.0, 0.0, 36.0, 72.0, 108.0]
const WORLD_SEED := 20261213


static func street_segments(crossing_half_width: float) -> Array[Vector2]:
    var segments: Array[Vector2] = []
    var cursor: float = -CITY_LIMIT
    for lane in CITY_LANES:
        var segment_end: float = float(lane) - crossing_half_width
        if segment_end > cursor:
            segments.append(Vector2(cursor, segment_end))
        cursor = float(lane) + crossing_half_width
    if cursor < CITY_LIMIT:
        segments.append(Vector2(cursor, CITY_LIMIT))
    return segments


static func is_park_internal_street_segment(lane: float, segment: Vector2) -> bool:
    return is_equal_approx(lane, 54.0) and segment.x >= 18.0 and segment.y <= 90.0


static func spatial_seed(world_seed: int, cell_x: int, cell_z: int) -> int:
    return int(posmod(world_seed + cell_x * 73856093 + cell_z * 19349663, 2147483647))


static func city_block_specs(lot_centers: Array) -> Array[Dictionary]:
    var blocks: Array[Dictionary] = []
    var house_index := 0
    var block_count: int = lot_centers.size() * lot_centers.size()
    for block_index in range(block_count):
        var x_index: int = floori(float(block_index) / float(lot_centers.size()))
        var z_index: int = block_index % lot_centers.size()
        var center := Vector2(float(lot_centers[x_index]), float(lot_centers[z_index]))
        var park_cell := x_index >= 4 and x_index <= 5 and z_index >= 4 and z_index <= 5
        var special := ""
        if x_index == 3 and z_index == 3:
            special = "church"
        elif x_index == 1 and z_index == 4:
            special = "market"
        elif x_index == 2 and z_index == 2:
            special = "hospital"
        elif x_index == 5 and z_index == 2:
            special = "parking"
        elif park_cell:
            special = "park_exclusion"

        var houses: Array[Dictionary] = []
        if special.is_empty():
            for offset in [Vector2(-7.2, -7.2), Vector2(7.2, 7.2), Vector2(-7.2, 7.2)]:
                houses.append({"position": center + offset, "index": house_index})
                house_index += 1
            if (x_index + z_index) % 2 == 0:
                houses.append({"position": center + Vector2(7.2, -7.2), "index": house_index})
                house_index += 1
        blocks.append({
            "block_index": block_index, "x_index": x_index, "z_index": z_index,
            "center": center, "special": special, "houses": houses,
            "seed": spatial_seed(WORLD_SEED, x_index, z_index)
        })
    return blocks


static func tree_positions(city_limit: float, lot_centers: Array) -> Array[Vector2]:
    var positions: Array[Vector2] = []
    var edge: float = city_limit - 3.0
    for x in range(-140, 141, 14):
        positions.append(Vector2(float(x), -edge))
        positions.append(Vector2(float(x), edge))
    for z in range(-140, 141, 14):
        positions.append(Vector2(-edge, float(z)))
        positions.append(Vector2(edge, float(z)))
    for center_value in lot_centers:
        var center := float(center_value)
        for side in [-1.0, 1.0]:
            positions.append(Vector2(center + side * 11.0, -edge + 28.0))
            positions.append(Vector2(center + side * 11.0, edge - 28.0))
    return positions


static func street_lamp_specs(city_lanes: Array, lot_centers: Array) -> Array[Dictionary]:
    var specs: Array[Dictionary] = []
    for lane_value in city_lanes:
        var lane := float(lane_value)
        for side in [-1.0, 1.0]:
            for block_center_value in lot_centers:
                var block_center := float(block_center_value)
                var yaw_x: float = 0.0 if side < 0.0 else PI
                var yaw_z: float = -PI * 0.5 if side < 0.0 else PI * 0.5
                specs.append({"position": Vector2(lane + side * 5.42, block_center), "yaw": yaw_x})
                specs.append({"position": Vector2(block_center, lane + side * 5.42), "yaw": yaw_z})
    return specs



static func chunk_coordinates(position: Vector3) -> Vector2i:
    return Vector2i(floori(position.x / 72.0), floori(position.z / 72.0))


static func chunk_bounds(coordinates: Vector2i, margin: float = 18.0) -> AABB:
    var extent := 72.0 + margin * 2.0
    return AABB(
        Vector3(float(coordinates.x) * 72.0 - margin, -4.0,
            float(coordinates.y) * 72.0 - margin),
        Vector3(extent, 48.0, extent)
    )


static func map_chunk_coordinates() -> Array[Vector2i]:
    var result: Array[Vector2i] = []
    var minimum := floori(-CITY_LIMIT / 72.0)
    var maximum := floori(CITY_LIMIT / 72.0)
    for x in range(minimum, maximum + 1):
        for z in range(minimum, maximum + 1):
            result.append(Vector2i(x, z))
    return result


static func belongs_to_chunk(position: Vector3, coordinates: Vector2i) -> bool:
    return chunk_coordinates(position) == coordinates


static func chunk_min(coordinates: Vector2i) -> Vector2:
    return Vector2(float(coordinates.x) * 72.0, float(coordinates.y) * 72.0)


static func chunk_max(coordinates: Vector2i) -> Vector2:
    var minimum := chunk_min(coordinates)
    return minimum + Vector2(72.0, 72.0)
