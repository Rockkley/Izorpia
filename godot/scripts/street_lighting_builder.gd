class_name StreetLightingBuilder
extends RefCounted

var context: WorldGenerationContext
var lamps: Array[OmniLight3D] = []
var traffic_signal_groups: Array[Dictionary] = []
var lamp_glow_material: StandardMaterial3D
var streetlamp_pool_material: ShaderMaterial
var streetlamp_pool_instance: MultiMeshInstance3D
var streetlamp_pool_count := 0
var lamp_bulb_count := 0


func configure(generation_context: WorldGenerationContext) -> void:
    context = generation_context
    _ensure_pool_material()


func _ensure_pool_material() -> void:
    if streetlamp_pool_material != null:
        return
    var pool_shader := Shader.new()
    pool_shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;
uniform float night_amount = 0.0;
void fragment() {
    vec2 centered_uv = UV * 2.0 - vec2(1.0);
    float radial_distance = length(centered_uv);
    float core = 1.0 - smoothstep(0.02, 0.62, radial_distance);
    float spill = 1.0 - smoothstep(0.16, 1.0, radial_distance);
    float radial_falloff = clamp(core * 0.22 + spill * 0.16, 0.0, 0.36);
    ALBEDO = vec3(1.0, 0.68, 0.40);
    ALPHA = radial_falloff * night_amount;
}
"""
    streetlamp_pool_material = ShaderMaterial.new()
    streetlamp_pool_material.shader = pool_shader
    streetlamp_pool_material.set_shader_parameter("night_amount", 0.0)


func get_shared_pool_material() -> ShaderMaterial:
    _ensure_pool_material()
    return streetlamp_pool_material


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, node_name: String) -> MeshInstance3D:
    return context.create_mesh(parent, mesh, pos, material, node_name)


func _box(parent: Node3D, pos: Vector3, size: Vector3, material: Material, node_name: String = "Box") -> MeshInstance3D:
    return context.box(parent, pos, size, material, node_name)


func _mat(color: Color, roughness: float = 0.9, metallic: float = 0.0) -> StandardMaterial3D:
    return context.mat(color, roughness, metallic)


func _add_world_interactable(parent: Node3D, local_position: Vector3, action_id: String,
        title: String, message: String, target: Node = null) -> void:
    context.add_interactable(parent, local_position, action_id, title, message, target)


func _set_loading_progress(message: String, progress: float) -> void:
    context.set_loading_progress(message, progress)


func _preserve_lod_critical_mesh(instance: MeshInstance3D, group_name: String) -> void:
    # Poles, braces and signal housings are static. Keep their semantic group
    # but allow chunk-local material batching; only lenses and PointLights stay live.
    instance.add_to_group(group_name)


func get_tree() -> SceneTree:
    return context.get_scene_tree()


func build_street_lamps(chunk_coordinates: Vector2i = Vector2i(2147483647, 2147483647)) -> void:
    lamps.clear()
    lamp_bulb_count = 0
    var metal := _mat(Color("#303938"), 0.42, 0.55)
    var metal_edge := _mat(Color("#66706a"), 0.50, 0.45)
    var glass := _mat(Color("#f1c987"), 0.26)
    glass.set_meta("world_lamp_glow_material", true)
    glass.emission_enabled = true
    glass.emission = Color("#ffbf70")
    glass.emission_energy_multiplier = 1.35
    lamp_glow_material = glass

    var all_lamp_specs: Array[Dictionary] = WorldGenerationPlan.street_lamp_specs(
        WorldGenerationPlan.CITY_LANES, WorldGenerationPlan.LOT_CENTERS
    )
    var lamp_specs: Array[Dictionary] = []
    for global_index in range(all_lamp_specs.size()):
        var spec: Dictionary = all_lamp_specs[global_index]
        var position: Vector2 = spec["position"]
        if chunk_coordinates != Vector2i(2147483647, 2147483647) and WorldGenerationPlan.chunk_coordinates(Vector3(position.x, 0.0, position.y)) != chunk_coordinates:
            continue
        spec["global_index"] = global_index
        lamp_specs.append(spec)

    for local_index in range(lamp_specs.size()):
        var spec: Dictionary = lamp_specs[local_index]
        var i := int(spec["global_index"])
        var p: Vector2 = spec["position"]
        var post := Node3D.new()
        post.name = "DetailedStreetLamp_%02d_%d_%d" % [i, chunk_coordinates.x, chunk_coordinates.y]
        post.add_to_group("world_streamable_root")
        post.position = Vector3(p.x, 0.0, p.y)
        post.rotation.y = float(spec["yaw"])
        context.world_root.add_child(post)

        var plinth := CylinderMesh.new()
        plinth.top_radius = 0.16
        plinth.bottom_radius = 0.23
        plinth.height = 0.28
        plinth.radial_segments = 8
        _preserve_lod_critical_mesh(_mesh(post, plinth, Vector3(0, 0.14, 0), metal_edge, "LampFoot"), "street_light_support")

        var pole := CylinderMesh.new()
        pole.top_radius = 0.055
        pole.bottom_radius = 0.105
        pole.height = 2.65
        pole.radial_segments = 10
        _preserve_lod_critical_mesh(_mesh(post, pole, Vector3(0, 1.62, 0), metal, "LampPole"), "street_light_support")

        var arm := CylinderMesh.new()
        arm.top_radius = 0.045
        arm.bottom_radius = 0.065
        arm.height = 0.78
        arm.radial_segments = 8
        var arm_node := _mesh(post, arm, Vector3(0.28, 3.05, 0), metal, "LampArm")
        _preserve_lod_critical_mesh(arm_node, "street_light_support")
        arm_node.rotation.z = -PI * 0.5

        # A diagonal steel brace, collars and a framed lantern make the pole read
        # as a complete street fixture rather than a bare cylinder.
        var arm_brace := CylinderMesh.new()
        arm_brace.top_radius = 0.025
        arm_brace.bottom_radius = 0.040
        arm_brace.height = 0.62
        arm_brace.radial_segments = 8
        var brace_node := _mesh(post, arm_brace, Vector3(0.29, 2.86, 0.0), metal_edge, "LampArmBrace")
        brace_node.rotation.z = -0.72

        var lower_collar := CylinderMesh.new()
        lower_collar.top_radius = 0.13
        lower_collar.bottom_radius = 0.13
        lower_collar.height = 0.09
        lower_collar.radial_segments = 10
        _mesh(post, lower_collar, Vector3(0.0, 0.34, 0.0),
            metal_edge, "LampBaseCollar")
        var upper_collar := CylinderMesh.new()
        upper_collar.top_radius = 0.085
        upper_collar.bottom_radius = 0.085
        upper_collar.height = 0.07
        upper_collar.radial_segments = 10
        _mesh(post, upper_collar, Vector3(0.0, 2.84, 0.0),
            metal_edge, "LampNeckCollar")

        var lantern := _box(post, Vector3(0.64, 3.02, 0), Vector3(0.30, 0.36, 0.28), glass, "LanternGlass")
        lantern.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        for sx in [-1.0, 1.0]:
            for sz in [-1.0, 1.0]:
                _box(post, Vector3(0.64 + sx * 0.145, 3.02, sz * 0.135),
                    Vector3(0.035, 0.37, 0.035), metal_edge, "LanternCornerFrame")
        _box(post, Vector3(0.64, 2.83, 0),
            Vector3(0.38, 0.055, 0.34), metal_edge, "LanternLowerFrame")
        _box(post, Vector3(0.64, 3.22, 0),
            Vector3(0.40, 0.065, 0.36), metal_edge, "LanternUpperFrame")
        var bulb_core := SphereMesh.new()
        bulb_core.radius = 0.085
        bulb_core.height = 0.17
        bulb_core.radial_segments = 10
        bulb_core.rings = 6
        _mesh(post, bulb_core, Vector3(0.64, 3.02, 0.0),
            glass, "LanternBulbCore")

        var canopy := CylinderMesh.new()
        canopy.top_radius = 0.02
        canopy.bottom_radius = 0.24
        canopy.height = 0.16
        canopy.radial_segments = 10
        _preserve_lod_critical_mesh(_mesh(post, canopy, Vector3(0.64, 3.28, 0), metal_edge, "LanternCap"), "street_light_support")
        var finial := SphereMesh.new()
        finial.radius = 0.055
        finial.height = 0.11
        _mesh(post, finial, Vector3(0.64, 3.39, 0),
            metal_edge, "LanternFinial")

        var light := OmniLight3D.new()
        light.position = Vector3(0.64, 3.02, 0.0)
        light.name = "StreetLampPointLight"
        light.add_to_group("world_street_lamp_light")
        light.light_color = Color("#ffd19a")
        light.light_energy = 0.0
        light.visible = false
        light.light_cull_mask = 1
        # Wider falloff lets the selected nearby lamps reach road and sidewalk receivers.
        light.omni_range = 26.0
        light.omni_attenuation = 1.0
        light.light_specular = 0.90
        light.shadow_enabled = false
        post.add_child(light)
        lamps.append(light)
        lamp_bulb_count += 1

        if i % 12 == 0:
            _add_world_interactable(post, Vector3(0.64, 2.72, -0.34),
                "street_lamp", "Уличный фонарь", "Фонарь исправен, стекло ещё тёплое.", light)

        if (local_index + 1) % 12 == 0 or local_index == lamp_specs.size() - 1:
            _set_loading_progress("Установка уличного освещения...", 0.60 + 0.13 * float(local_index + 1) / float(maxi(lamp_specs.size(), 1)))
            await get_tree().process_frame

    _create_streetlamp_ground_pools(lamp_specs)

func _create_streetlamp_ground_pools(lamp_specs: Array[Dictionary]) -> void:
    if lamp_specs.is_empty():
        return
    # One additive MultiMesh projects a soft night pool beneath every lamp.
    # This lights all streets without submitting 224 real-time OmniLights.
    _ensure_pool_material()

    var pool_mesh := PlaneMesh.new()
    pool_mesh.size = Vector2(12.0, 12.0)
    var multi := MultiMesh.new()
    multi.transform_format = MultiMesh.TRANSFORM_3D
    multi.mesh = pool_mesh
    multi.instance_count = lamp_specs.size()
    for i in lamp_specs.size():
        var p: Vector2 = lamp_specs[i]["position"]
        # Sidewalk slabs top out at y=0.085. The old y=0.065 plane
        # was below them, hiding lamp pools on pedestrian surfaces.
        multi.set_instance_transform(i, Transform3D(
            Basis.IDENTITY,
            Vector3(p.x, 0.0, p.y)
        ))
    # Bound the per-chunk MultiMesh tightly instead of retaining a city-wide
    # AABB that keeps off-screen lamp pools alive.
    var minimum_x := INF
    var minimum_z := INF
    var maximum_x := -INF
    var maximum_z := -INF
    for spec in lamp_specs:
        var position: Vector2 = spec["position"]
        minimum_x = minf(minimum_x, position.x)
        minimum_z = minf(minimum_z, position.y)
        maximum_x = maxf(maximum_x, position.x)
        maximum_z = maxf(maximum_z, position.y)
    multi.custom_aabb = AABB(
        Vector3(minimum_x - 6.0, -0.20, minimum_z - 6.0),
        Vector3(maximum_x - minimum_x + 12.0, 0.40, maximum_z - minimum_z + 12.0)
    )

    streetlamp_pool_instance = MultiMeshInstance3D.new()
    streetlamp_pool_instance.name = "StreetLampGroundGlowPools"
    streetlamp_pool_instance.add_to_group("streetlamp_ground_pool")
    streetlamp_pool_instance.multimesh = multi
    streetlamp_pool_instance.position.y = 0.095
    streetlamp_pool_instance.material_override = streetlamp_pool_material
    streetlamp_pool_instance.layers = 1
    streetlamp_pool_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    streetlamp_pool_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    streetlamp_pool_instance.extra_cull_margin = 4.0
    context.world_root.add_child(streetlamp_pool_instance)
    streetlamp_pool_count = multi.instance_count

func build_traffic_lights(chunk_coordinates: Vector2i = Vector2i(2147483647, 2147483647)) -> void:
    traffic_signal_groups.clear()
    var pole_material := _mat(Color("#303a39"), 0.42, 0.55)
    var housing_material := _mat(Color("#202827"), 0.46, 0.30)
    var trim_material := _mat(Color("#66716c"), 0.48, 0.45)
    var lanes: Array = WorldGenerationPlan.CITY_LANES.slice(3, 6)
    var signal_material_sets: Dictionary = {}
    for phase_key in [0.0, 9.0]:
        signal_material_sets[phase_key] = [
            _make_signal_emission_material(Color("#ff3434")),
            _make_signal_emission_material(Color("#ffb52f")),
            _make_signal_emission_material(Color("#48f08a"))
        ]
    var signal_count := 0
    var total_signals: int = lanes.size() * lanes.size() * 4

    for lane_x in lanes:
        for lane_z in lanes:
            for sx in [-1.0, 1.0]:
                for sz in [-1.0, 1.0]:
                    var signal_position := Vector3(lane_x + sx * 5.35, 0.0, lane_z + sz * 5.35)
                    if chunk_coordinates != Vector2i(2147483647, 2147483647) and WorldGenerationPlan.chunk_coordinates(signal_position) != chunk_coordinates:
                        continue
                    var root := Node3D.new()
                    root.name = "TrafficSignal_%d_%d_%d_%d" % [
                        int(lane_x), int(lane_z), int(sx), int(sz)
                    ]
                    root.add_to_group("traffic_signal_model")
                    root.add_to_group("world_streamable_root")
                    root.position = signal_position

                    var face_yaw: float
                    var phase_offset: float
                    if sx == sz:
                        face_yaw = PI * 0.5 if sx < 0.0 else -PI * 0.5
                        phase_offset = 0.0
                    else:
                        face_yaw = 0.0 if sz < 0.0 else PI
                        phase_offset = 9.0
                    root.set_meta("signal_phase_offset", phase_offset)
                    root.rotation.y = face_yaw
                    context.world_root.add_child(root)

                    var base := CylinderMesh.new()
                    base.top_radius = 0.10
                    base.bottom_radius = 0.18
                    base.height = 0.24
                    base.radial_segments = 9
                    _preserve_lod_critical_mesh(_mesh(root, base, Vector3(0, 0.12, 0), trim_material, "SignalBase"), "traffic_light_support")

                    var pole := CylinderMesh.new()
                    pole.top_radius = 0.055
                    pole.bottom_radius = 0.085
                    pole.height = 2.65
                    pole.radial_segments = 8
                    _preserve_lod_critical_mesh(_mesh(root, pole, Vector3(0, 1.45, 0), pole_material, "SignalPost"), "traffic_light_support")

                    _preserve_lod_critical_mesh(
                        _box(root, Vector3(0, 2.72, 0), Vector3(0.52, 1.24, 0.38),
                            housing_material, "ThreeAspectSignalHousing"),
                        "traffic_light_support"
                    )
                    _preserve_lod_critical_mesh(
                        _box(root, Vector3(0, 3.36, -0.02), Vector3(0.60, 0.10, 0.48),
                            pole_material, "SignalTopCap"),
                        "traffic_light_support"
                    )
                    _preserve_lod_critical_mesh(
                        _box(root, Vector3(0, 2.08, -0.02), Vector3(0.60, 0.10, 0.48),
                            pole_material, "SignalBottomCap"),
                        "traffic_light_support"
                    )

                    var signal_materials: Array = signal_material_sets[phase_offset]
                    var red_material: StandardMaterial3D = signal_materials[0]
                    var amber_material: StandardMaterial3D = signal_materials[1]
                    var green_material: StandardMaterial3D = signal_materials[2]
                    var red_bulb := _make_signal_bulb(root, Vector3(0, 3.12, -0.235), red_material, "RedSignalLens")
                    var amber_bulb := _make_signal_bulb(root, Vector3(0, 2.72, -0.235), amber_material, "AmberSignalLens")
                    var green_bulb := _make_signal_bulb(root, Vector3(0, 2.32, -0.235), green_material, "GreenSignalLens")

                    for hood_y in [3.12, 2.72, 2.32]:
                        _preserve_lod_critical_mesh(
                            _box(root, Vector3(0, hood_y + 0.14, -0.27),
                                Vector3(0.39, 0.045, 0.16), housing_material, "SignalLensVisor"),
                            "traffic_light_support"
                        )

                    var point_light := OmniLight3D.new()
                    point_light.name = "SignalPointLight"
                    point_light.add_to_group("world_traffic_signal_light")
                    point_light.position = Vector3(0, 2.72, -0.42)
                    point_light.light_cull_mask = 1
                    point_light.light_energy = 0.0
                    point_light.visible = false
                    point_light.omni_range = 4.2
                    point_light.omni_attenuation = 1.25
                    point_light.light_specular = 0.30
                    point_light.shadow_enabled = false
                    root.add_child(point_light)

                    traffic_signal_groups.append({
                        "root": root,
                        "red_material": red_material,
                        "amber_material": amber_material,
                        "green_material": green_material,
                        "bulbs": [red_bulb, amber_bulb, green_bulb],
                        "point_light": point_light,
                        "position": root.global_position,
                        "phase_offset": phase_offset
                    })
                    signal_count += 1
                    if signal_count % 8 == 0 or signal_count == total_signals:
                        _set_loading_progress("Установка светофоров...", 0.73 + 0.14 * float(signal_count) / float(total_signals))
                        await get_tree().process_frame

func _make_signal_emission_material(color: Color) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color.darkened(0.28)
    material.roughness = 0.28
    material.metallic = 0.05
    material.emission_enabled = true
    material.emission = color
    material.emission_energy_multiplier = 0.10
    return material

func _make_signal_bulb(parent: Node3D, position: Vector3,
        material: StandardMaterial3D, node_name: String) -> MeshInstance3D:
    var bulb_mesh: SphereMesh = context.primitive_mesh_cache.get("traffic_signal_lens") as SphereMesh
    if bulb_mesh == null:
        bulb_mesh = SphereMesh.new()
        bulb_mesh.radius = 0.125
        bulb_mesh.height = 0.25
        bulb_mesh.radial_segments = 10
        bulb_mesh.rings = 6
        context.primitive_mesh_cache["traffic_signal_lens"] = bulb_mesh
    var bulb := MeshInstance3D.new()
    bulb.name = node_name
    bulb.mesh = bulb_mesh
    bulb.position = position
    bulb.material_override = material
    bulb.layers = 1
    bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    # DayNightCycle resolves the three lenses by child name after a chunk is
    # restored, so these tiny dynamic surfaces must remain separate nodes.
    context.preserve_lod_critical_mesh(bulb, "traffic_signal_lens")
    parent.add_child(bulb)
    return bulb



func build_chunk(coordinates: Vector2i) -> int:
    await build_street_lamps(coordinates)
    await build_traffic_lights(coordinates)
    return lamp_bulb_count + traffic_signal_groups.size()
