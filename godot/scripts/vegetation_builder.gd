class_name VegetationBuilder
extends RefCounted

var context: WorldGenerationContext
const TREE_COMPONENTS_PER_FRAME := 8


func configure(generation_context: WorldGenerationContext) -> void:
    context = generation_context


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, node_name: String) -> MeshInstance3D:
    return context.create_mesh(parent, mesh, pos, material, node_name)


func _mat(color: Color, roughness: float = 0.9, metallic: float = 0.0) -> StandardMaterial3D:
    return context.mat(color, roughness, metallic)


func _set_loading_progress(message: String, progress: float) -> void:
    context.set_loading_progress(message, progress)


func get_tree() -> SceneTree:
    return context.world_root.get_tree()


func _yield_tree_slice(root: Node3D) -> bool:
    await get_tree().process_frame
    if context.is_generation_cancelled():
        if is_instance_valid(root):
            root.queue_free()
        return false
    return true


func create_tree_model(parent: Node3D, position: Vector3, variant: int) -> bool:
    if context.is_generation_cancelled():
        return false
    var created_components := 0
    var root := Node3D.new()
    root.name = "LowPolyTree_%02d" % variant
    root.position = position
    root.add_to_group("world_tree")
    parent.add_child(root)
    var bark := _mat(Color("#5c402d") if variant % 2 == 0 else Color("#6e5038"), 1.0)
    var branch_bark := _mat(Color("#745638"), 1.0)

    var trunk := CylinderMesh.new()
    trunk.top_radius = 0.12
    trunk.bottom_radius = 0.23
    trunk.height = 2.65
    trunk.radial_segments = 7
    _mesh(root, trunk, Vector3(0, 1.32, 0), bark, "FacetedTrunk")
    created_components += 1

    for branch_index in range(18):
        var angle: float = float(branch_index) * TAU / 18.0 + float(variant % 5) * 0.18
        var branch := CylinderMesh.new()
        branch.top_radius = 0.045
        branch.bottom_radius = 0.095
        branch.height = 0.88 if branch_index % 3 == 0 else 1.05
        branch.radial_segments = 8
        var branch_node := _mesh(root, branch,
            Vector3(cos(angle) * 0.36, 2.10, sin(angle) * 0.36),
            branch_bark, "Branch")
        branch_node.rotation.z = cos(angle) * 0.68
        branch_node.rotation.x = sin(angle) * 0.68
        created_components += 1
        if created_components % TREE_COMPONENTS_PER_FRAME == 0:
            if not await _yield_tree_slice(root):
                return false

    var leaf_palette: Array[Color] = [
        Color("#31573b"), Color("#406b43"), Color("#557a48"),
        Color("#6b874d"), Color("#3a6247")
    ]
    for cluster in range(27):
        var tier := floori(float(cluster) / 8.0)
        var slot := cluster % 8
        var angle := float(slot) * TAU / 8.0 + float(variant % 3) * 0.22
        var radius: float = [0.64, 0.70, 0.48][mini(tier, 2)]
        var crown_y := 2.62 + float(tier) * 0.48
        if cluster >= 24:
            angle = float(cluster - 24) * TAU / 3.0 + float(variant % 3) * 0.22
            radius = 0.22
            crown_y = 3.92
        var leaves := SphereMesh.new()
        leaves.radius = 0.46 if cluster < 24 else 0.40
        leaves.height = 0.82 if cluster < 24 else 0.72
        leaves.radial_segments = 10
        leaves.rings = 6
        var crown := _mesh(root, leaves,
            Vector3(cos(angle) * radius, crown_y, sin(angle) * radius),
            _mat(leaf_palette[(variant + cluster) % leaf_palette.size()]), "LeafCluster")
        crown.scale = Vector3(1.0 + float((variant + cluster) % 3) * 0.08,
            1.0, 0.92 + float(cluster % 2) * 0.10)
        created_components += 1
        if created_components % TREE_COMPONENTS_PER_FRAME == 0:
            if not await _yield_tree_slice(root):
                return false

    if variant % 4 == 1:
        for fruit_index in range(4):
            var fruit_angle: float = float(fruit_index) * TAU / 4.0
            var fruit := SphereMesh.new()
            fruit.radius = 0.085
            fruit.height = 0.13
            _mesh(root, fruit,
                Vector3(cos(fruit_angle) * 0.82, 2.65 + float(fruit_index % 2) * 0.35,
                    sin(fruit_angle) * 0.82),
                _mat(Color("#ba8650")), "TreeFruit")
            created_components += 1
            if created_components % TREE_COMPONENTS_PER_FRAME == 0:
                if not await _yield_tree_slice(root):
                    return false

    return true

func build() -> void:
    var positions: Array[Vector2] = []
    var edge: float = WorldGenerationPlan.CITY_LIMIT - 3.0
    for x in range(-140, 141, 14):
        positions.append(Vector2(float(x), -edge))
        positions.append(Vector2(float(x), edge))
    for z in range(-140, 141, 14):
        positions.append(Vector2(-edge, float(z)))
        positions.append(Vector2(edge, float(z)))
    for center in WorldGenerationPlan.LOT_CENTERS:
        for side in [-1.0, 1.0]:
            positions.append(Vector2(center + side * 11.0, -edge + 28.0))
            positions.append(Vector2(center + side * 11.0, edge - 28.0))
    for i in positions.size():
        var tree_created := await create_tree_model(
            context.world_root, Vector3(positions[i].x, 0.0, positions[i].y), i
        )
        if not tree_created:
            return
        if (i + 1) % 3 == 0 or i == positions.size() - 1:
            _set_loading_progress("Посадка деревьев...", 0.50 + 0.10 * float(i + 1) / float(positions.size()))


func build_region(bounds: AABB) -> void:
    var positions := WorldGenerationPlan.tree_positions(
        WorldGenerationPlan.CITY_LIMIT, WorldGenerationPlan.LOT_CENTERS
    )
    var created := 0
    for i in positions.size():
        var position: Vector2 = positions[i]
        if position.x < bounds.position.x or position.x >= bounds.position.x + bounds.size.x \
                or position.y < bounds.position.z or position.y >= bounds.position.z + bounds.size.z:
            continue
        var tree_created := await create_tree_model(
            context.world_root,
            Vector3(position.x, 0.0, position.y),
            i
        )
        if not tree_created:
            return
        created += 1
        if created % 2 == 0:
            _set_loading_progress("Посадка ближайших деревьев...", 0.50 + 0.10 * float(created) / float(maxi(1, positions.size())))
