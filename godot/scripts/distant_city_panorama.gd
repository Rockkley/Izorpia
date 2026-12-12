class_name DistantCityPanorama
extends Node3D

const BUILDING_COUNT := 144
const TREE_COUNT := 36
const HILL_COUNT := 40
const DEFAULT_HORIZON_RADIUS := 42.0
const LANDSCAPE_RADIUS := 62.0

var horizon_radius := DEFAULT_HORIZON_RADIUS
var building_count := BUILDING_COUNT
var tree_count := TREE_COUNT
var hill_count := HILL_COUNT
var _palette_material: ShaderMaterial
var _window_material: ShaderMaterial


func build(center: Vector3, radius: float = DEFAULT_HORIZON_RADIUS) -> void:
    horizon_radius = radius
    position = Vector3(center.x, 0.0, center.z)
    name = "DistantSkyline360"
    add_to_group("distant_skyline")
    set_meta("horizon_radius", horizon_radius)

    _palette_material = _create_palette_material()
    _window_material = _create_window_material()
    _build_buildings()
    _build_tree_line()
    _build_rolling_hills()


func follow_player(world_position: Vector3) -> void:
    var target := Vector3(world_position.x, 0.0, world_position.z)
    if position.distance_to(target) > 0.15:
        position = target


func set_day_night(twilight_amount: float, night_amount: float) -> void:
    var twilight := clampf(twilight_amount, 0.0, 1.0)
    var night := clampf(night_amount, 0.0, 1.0)
    if _palette_material != null:
        _palette_material.set_shader_parameter("twilight_amount", twilight)
        _palette_material.set_shader_parameter("night_amount", night)
    if _window_material != null:
        _window_material.set_shader_parameter("twilight_amount", twilight)
        _window_material.set_shader_parameter("night_amount", night)


func get_palette_material() -> ShaderMaterial:
    return _palette_material


func _create_palette_material() -> ShaderMaterial:
    var shader := Shader.new()
    shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform float twilight_amount : hint_range(0.0, 1.0) = 0.0;
uniform float night_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
    vec3 base = COLOR.rgb;
    vec3 daylight_color = base * vec3(1.04, 1.01, 0.96);
    vec3 dusk_color = base * vec3(1.10, 0.78, 0.62);
    vec3 night_color = base * vec3(0.16, 0.22, 0.34);
    vec3 color = mix(daylight_color, dusk_color, twilight_amount);
    ALBEDO = mix(color, night_color, night_amount);
}
"""
    var material := ShaderMaterial.new()
    material.shader = shader
    return material


func _create_window_material() -> ShaderMaterial:
    var shader := Shader.new()
    shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform float twilight_amount : hint_range(0.0, 1.0) = 0.0;
uniform float night_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
    float window_is_lit = smoothstep(0.62, 0.90, max(COLOR.r, max(COLOR.g, COLOR.b)));
    vec3 day_glass = vec3(0.16, 0.24, 0.29);
    vec3 dusk_glass = vec3(0.25, 0.19, 0.19);
    vec3 night_glass = mix(vec3(0.018, 0.032, 0.060), vec3(0.96, 0.58, 0.27), window_is_lit);
    vec3 glass = mix(day_glass, dusk_glass, twilight_amount);
    ALBEDO = mix(glass, night_glass, night_amount);
    EMISSION = vec3(1.0, 0.48, 0.19) * window_is_lit * night_amount * 1.8;
}
"""
    var material := ShaderMaterial.new()
    material.shader = shader
    return material


func _add_multimesh(node_name: String, multi: MultiMesh, material: Material, bounds: AABB) -> void:
    multi.custom_aabb = bounds
    var instance := MultiMeshInstance3D.new()
    instance.name = node_name
    instance.multimesh = multi
    instance.material_override = material
    instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    instance.layers = 1
    instance.extra_cull_margin = 80.0
    add_child(instance)


func _build_buildings() -> void:
    # A new low-rise neighbourhood ring: narrow attached houses, small shops,
    # varied parapets, balconies, doors and restrained facade colours.
    var body_mesh := BoxMesh.new()
    body_mesh.size = Vector3.ONE
    var bodies := MultiMesh.new()
    bodies.transform_format = MultiMesh.TRANSFORM_3D
    bodies.use_colors = true
    bodies.mesh = body_mesh
    bodies.instance_count = BUILDING_COUNT

    var roof_mesh := BoxMesh.new()
    roof_mesh.size = Vector3.ONE
    var roofs := MultiMesh.new()
    roofs.transform_format = MultiMesh.TRANSFORM_3D
    roofs.use_colors = true
    roofs.mesh = roof_mesh
    roofs.instance_count = BUILDING_COUNT

    var window_mesh := BoxMesh.new()
    window_mesh.size = Vector3.ONE
    var windows := MultiMesh.new()
    windows.transform_format = MultiMesh.TRANSFORM_3D
    windows.use_colors = true
    windows.mesh = window_mesh
    windows.instance_count = BUILDING_COUNT * 4

    var door_mesh := BoxMesh.new()
    door_mesh.size = Vector3.ONE
    var doors := MultiMesh.new()
    doors.transform_format = MultiMesh.TRANSFORM_3D
    doors.use_colors = true
    doors.mesh = door_mesh
    doors.instance_count = BUILDING_COUNT

    var balcony_mesh := BoxMesh.new()
    balcony_mesh.size = Vector3.ONE
    var balconies := MultiMesh.new()
    balconies.transform_format = MultiMesh.TRANSFORM_3D
    balconies.use_colors = true
    balconies.mesh = balcony_mesh
    balconies.instance_count = int(BUILDING_COUNT / 2)

    var cornice_mesh := BoxMesh.new()
    cornice_mesh.size = Vector3.ONE
    var cornices := MultiMesh.new()
    cornices.transform_format = MultiMesh.TRANSFORM_3D
    cornices.use_colors = true
    cornices.mesh = cornice_mesh
    cornices.instance_count = BUILDING_COUNT

    var chimney_mesh := BoxMesh.new()
    chimney_mesh.size = Vector3.ONE
    var chimneys := MultiMesh.new()
    chimneys.transform_format = MultiMesh.TRANSFORM_3D
    chimneys.use_colors = true
    chimneys.mesh = chimney_mesh
    chimneys.instance_count = int(BUILDING_COUNT / 3)

    var facades: Array[Color] = [
        Color("#e5bd91"), Color("#d8c5a6"), Color("#c9826b"),
        Color("#91aa99"), Color("#d7a18a"), Color("#c5b77f"),
        Color("#83a6ad"), Color("#d59a6b"), Color("#b39ab0"),
        Color("#ead1a8"), Color("#a6b184"), Color("#bd795d"),
        Color("#e0b7a0"), Color("#a9b7bd"), Color("#d5c1a1")
    ]
    var roof_colors: Array[Color] = [
        Color("#934c3a"), Color("#b56548"), Color("#536775"),
        Color("#6d594c"), Color("#68775e"), Color("#a85e43"),
        Color("#77766b"), Color("#4f6269")
    ]
    var door_colors: Array[Color] = [
        Color("#594438"), Color("#344b50"), Color("#74503b"),
        Color("#485b48"), Color("#6a4140")
    ]

    var max_building_height := 0.0
    var min_building_height := 100.0
    for i in range(BUILDING_COUNT):
        var angle := TAU * float(i) / float(BUILDING_COUNT)
        var random_value := fposmod(absf(sin(float(i) * 12.9898) * 43758.5453), 1.0)
        var width := 1.72 + random_value * 0.62
        var depth := 2.65 + absf(sin(float(i) * 5.381)) * 1.25
        var floors := 1 + (1 if i % 5 == 0 or i % 7 == 0 else 0)
        var height := 3.7 + float(floors - 1) * 1.55 + absf(cos(float(i) * 7.13)) * 0.55
        height = minf(height, 6.35)
        max_building_height = maxf(max_building_height, height)
        min_building_height = minf(min_building_height, height)
        var radius := horizon_radius + sin(float(i) * 2.17) * 1.8
        var yaw := PI * 0.5 - angle
        var rotation_basis := Basis(Vector3.UP, yaw)
        var building_position := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)

        bodies.set_instance_transform(i, Transform3D(
            rotation_basis.scaled(Vector3(width, height, depth)),
            building_position + Vector3(0.0, height * 0.5, 0.0)
        ))
        bodies.set_instance_color(i, facades[i % facades.size()])

        var roof_height := 0.24 + float(i % 3) * 0.055
        roofs.set_instance_transform(i, Transform3D(
            rotation_basis.scaled(Vector3(width + 0.22, roof_height, depth + 0.22)),
            building_position + Vector3(0.0, height + roof_height * 0.5, 0.0)
        ))
        roofs.set_instance_color(i, roof_colors[(i * 3 + floori(float(i) / 9.0)) % roof_colors.size()])

        var cornice_y := height * (0.52 if floors == 2 else 0.78)
        cornices.set_instance_transform(i, Transform3D(
            rotation_basis.scaled(Vector3(width + 0.10, 0.09, depth + 0.08)),
            building_position + Vector3(0.0, cornice_y, 0.0)
        ))
        cornices.set_instance_color(i, facades[(i + 5) % facades.size()].darkened(0.12))

        for row in range(2):
            for column in range(2):
                var local_x := (float(column) - 0.5) * width * 0.48
                var local_y := height * (0.34 if row == 0 else 0.72)
                var local_pos := Vector3(local_x, local_y, -depth * 0.5 - 0.045)
                var window_index := i * 4 + row * 2 + column
                windows.set_instance_transform(window_index, Transform3D(
                    rotation_basis.scaled(Vector3(0.34, 0.42, 0.055)),
                    building_position + rotation_basis * local_pos
                ))
                var lit := (i + row * 3 + column * 7) % 5 == 0
                windows.set_instance_color(
                    window_index,
                    Color("#f0bd78") if lit else Color("#30434a")
                )

        doors.set_instance_transform(i, Transform3D(
            rotation_basis.scaled(Vector3(0.42, 0.92, 0.07)),
            building_position + rotation_basis * Vector3(0.0, 0.48, -depth * 0.5 - 0.055)
        ))
        doors.set_instance_color(i, door_colors[i % door_colors.size()])

        if i % 2 == 0:
            var balcony_index := int(i / 2)
            balconies.set_instance_transform(balcony_index, Transform3D(
                rotation_basis.scaled(Vector3(width * 0.78, 0.12, 0.38)),
                building_position + rotation_basis * Vector3(0.0, height * 0.68, -depth * 0.5 - 0.22)
            ))
            balconies.set_instance_color(balcony_index, roof_colors[(i + 2) % roof_colors.size()])

        if i % 3 == 0:
            var chimney_index := int(i / 3)
            var chimney_height := 0.62 + float(i % 4) * 0.08
            chimneys.set_instance_transform(chimney_index, Transform3D(
                rotation_basis.scaled(Vector3(0.24, chimney_height, 0.28)),
                building_position + rotation_basis * Vector3(width * 0.28, height + chimney_height * 0.5, depth * 0.20)
            ))
            chimneys.set_instance_color(chimney_index, roof_colors[(i + 1) % roof_colors.size()].darkened(0.12))

    set_meta("low_rise_min_height", min_building_height)
    set_meta("low_rise_max_height", max_building_height)
    var bounds := AABB(Vector3(-78.0, -2.0, -78.0), Vector3(156.0, 34.0, 156.0))
    _add_multimesh("BuildingBodies", bodies, _palette_material, bounds)
    _add_multimesh("BuildingRoofs", roofs, _palette_material, bounds)
    _add_multimesh("BuildingWindows", windows, _window_material, bounds)
    _add_multimesh("BuildingDoors", doors, _palette_material, bounds)
    _add_multimesh("BuildingBalconies", balconies, _palette_material, bounds)
    _add_multimesh("BuildingCornices", cornices, _palette_material, bounds)
    _add_multimesh("BuildingChimneys", chimneys, _palette_material, bounds)


func _build_tree_line() -> void:
    var crown_mesh := SphereMesh.new()
    crown_mesh.radius = 0.85
    crown_mesh.height = 1.65
    crown_mesh.radial_segments = 8
    crown_mesh.rings = 5
    var crowns := MultiMesh.new()
    crowns.transform_format = MultiMesh.TRANSFORM_3D
    crowns.use_colors = true
    crowns.mesh = crown_mesh
    crowns.instance_count = TREE_COUNT

    var trunk_mesh := CylinderMesh.new()
    trunk_mesh.top_radius = 0.10
    trunk_mesh.bottom_radius = 0.17
    trunk_mesh.height = 1.0
    trunk_mesh.radial_segments = 6
    var trunks := MultiMesh.new()
    trunks.transform_format = MultiMesh.TRANSFORM_3D
    trunks.use_colors = true
    trunks.mesh = trunk_mesh
    trunks.instance_count = TREE_COUNT

    var tree_colors: Array[Color] = [
        Color("#4d8548"), Color("#6a984e"), Color("#8ba34c"),
        Color("#3f7652"), Color("#769b5a")
    ]
    for i in range(TREE_COUNT):
        var angle := TAU * (float(i) + 0.45) / float(TREE_COUNT)
        var radius := horizon_radius + 2.6 + sin(float(i) * 3.91) * 1.2
        var tree_position := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
        crowns.set_instance_transform(i, Transform3D(
            Basis.IDENTITY.scaled(Vector3(2.3, 2.6 + float(i % 3) * 0.25, 2.1)),
            tree_position + Vector3(0.0, 3.5, 0.0)
        ))
        crowns.set_instance_color(i, tree_colors[i % tree_colors.size()])
        trunks.set_instance_transform(i, Transform3D(
            Basis.IDENTITY.scaled(Vector3(1.0, 2.8, 1.0)),
            tree_position + Vector3(0.0, 1.4, 0.0)
        ))
        trunks.set_instance_color(i, Color("#65442e"))

    var bounds := AABB(Vector3(-78.0, -2.0, -78.0), Vector3(156.0, 34.0, 156.0))
    _add_multimesh("TreeCrowns", crowns, _palette_material, bounds)
    _add_multimesh("TreeTrunks", trunks, _palette_material, bounds)


func _build_rolling_hills() -> void:
    var hill_mesh := SphereMesh.new()
    hill_mesh.radius = 1.0
    hill_mesh.height = 2.0
    hill_mesh.radial_segments = 8
    hill_mesh.rings = 4
    var hills := MultiMesh.new()
    hills.transform_format = MultiMesh.TRANSFORM_3D
    hills.use_colors = true
    hills.mesh = hill_mesh
    hills.instance_count = HILL_COUNT

    var hill_colors: Array[Color] = [
        Color("#587d55"), Color("#6f8a5b"), Color("#87936a"),
        Color("#547466"), Color("#9a936d"), Color("#6b8060")
    ]
    for i in range(HILL_COUNT):
        var angle := TAU * float(i) / float(HILL_COUNT)
        var scale_x := 8.0 + fposmod(float(i) * 2.73, 7.0)
        var scale_y := 2.0 + fposmod(float(i) * 1.91, 2.7)
        var scale_z := 10.0 + fposmod(float(i) * 3.17, 8.0)
        var radius := LANDSCAPE_RADIUS + sin(float(i) * 4.71) * 2.0
        var yaw := PI * 0.5 - angle
        var basis := Basis(Vector3.UP, yaw).scaled(Vector3(scale_x, scale_y, scale_z))
        var hill_position := Vector3(cos(angle) * radius, scale_y * 0.62, sin(angle) * radius)
        hills.set_instance_transform(i, Transform3D(basis, hill_position))
        hills.set_instance_color(i, hill_colors[i % hill_colors.size()])

    var bounds := AABB(Vector3(-92.0, -2.0, -92.0), Vector3(184.0, 36.0, 184.0))
    _add_multimesh("RollingHills", hills, _palette_material, bounds)
