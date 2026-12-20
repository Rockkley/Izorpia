class_name WorldSurfaceLibrary
extends RefCounted

var surface_textures: Dictionary = {}
var surface_normal_textures: Dictionary = {}
var surface_texture_sources: Dictionary = {}
var pixel_art_texture: ImageTexture
var _material_cache: Dictionary = {}
var _surface_material_cache: Dictionary = {}


func apply_light_receiver_profile(
    material: StandardMaterial3D,
    roughness: float,
    specular: float
) -> void:
    if material == null:
        return
    # World receiver surfaces must use per-pixel lighting on Mobile; per-vertex
    # shading can wash out small moving light pools on large ground meshes.
    material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
    material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
    material.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
    material.metallic_specular = clampf(specular, 0.0, 1.0)
    material.roughness = clampf(roughness, 0.0, 1.0)


func _set_weather_wetness(amount: float) -> void:
    var wetness := clampf(amount, 0.0, 1.0)
    for cached_material in _surface_material_cache.values():
        var material := cached_material as StandardMaterial3D
        if material == null:
            continue
        var texture_name := String(material.get_meta("light_receiver_texture", ""))
        if texture_name not in ["asphalt", "paving"]:
            continue
        if not material.has_meta("weather_base_roughness"):
            material.set_meta("weather_base_roughness", material.roughness)
            material.set_meta("weather_base_specular", material.metallic_specular)
        var base_roughness := float(material.get_meta("weather_base_roughness"))
        var base_specular := float(material.get_meta("weather_base_specular"))
        var wet_roughness := 0.13 if texture_name == "asphalt" else 0.19
        material.roughness = lerpf(base_roughness, wet_roughness, wetness)
        material.metallic_specular = lerpf(base_specular, minf(1.0, base_specular + 0.42), wetness)


func load_textures() -> void:
    # Generic trim, doors, frames and small architectural pieces depend on this
    # shared pixel-art tile. It must be ready before make_material() is called.
    _create_pixel_art_texture()
    var atlas_texture := load("res://assets/textures/world_surface_atlas.png") as Texture2D
    if atlas_texture == null:
        push_warning("World surface atlas not found; using procedural fallback materials.")
        _create_generated_surface_textures()
        return
    var atlas_image: Image = atlas_texture.get_image()
    if atlas_image == null or atlas_image.get_width() < 128 or atlas_image.get_height() < 128:
        push_warning("World surface atlas has invalid dimensions.")
        _create_generated_surface_textures()
        return

    # The atlas is trusted only for the visually verified plaster, terracotta
    # and grass tiles. Its lower-right quadrant is not a dependable paving
    # source, so sidewalks always use the dedicated generated concrete pavers.
    _create_surface_texture(atlas_image, Rect2i(0, 0, 64, 64), "plaster", 0.48)
    _create_surface_texture(atlas_image, Rect2i(64, 0, 64, 64), "terracotta", 0.82)
    _create_surface_texture(atlas_image, Rect2i(0, 64, 64, 64), "grass", 0.68)
    _create_generated_surface_textures()

func _create_surface_texture(atlas_image: Image, region: Rect2i,
        texture_name: String, bump_scale: float) -> void:
    _store_surface_image(atlas_image.get_region(region), texture_name, bump_scale, "atlas")


func _store_surface_image(
    tile: Image,
    texture_name: String,
    bump_scale: float,
    source: String = "procedural"
) -> void:
    # Atlas-backed tiles are authoritative only for explicitly mapped families.
    if surface_textures.has(texture_name):
        return
    tile.generate_mipmaps()
    surface_textures[texture_name] = ImageTexture.create_from_image(tile)
    surface_texture_sources[texture_name] = source
    var bump := tile.duplicate()
    bump.convert(Image.FORMAT_L8)
    bump.bump_map_to_normal_map(bump_scale)
    bump.generate_mipmaps()
    surface_normal_textures[texture_name] = ImageTexture.create_from_image(bump)


func _create_generated_surface_textures() -> void:
    # Seamless lime plaster with subtle, repeating pigment variation.
    var plaster := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    for y in range(64):
        for x in range(64):
            var xf := float(x) * TAU / 64.0
            var yf := float(y) * TAU / 64.0
            var grain := sin(xf * 7.0 + yf * 3.0) * 0.025
            grain += cos(xf * 11.0 - yf * 5.0) * 0.016
            grain += sin(xf * 17.0 + yf * 13.0) * 0.008
            var value := clampf(0.78 + grain, 0.70, 0.86)
            plaster.set_pixel(x, y, Color(value, value * 0.985, value * 0.95, 1.0))
    _store_surface_image(plaster, "plaster", 0.10)

    # Seamless staggered terracotta roof tiles, with real mortar joints.
    var terracotta := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    var terracotta_colors: Array[Color] = [Color("#844b3a"), Color("#985943"), Color("#a3664b"), Color("#754236")]
    for y in range(64):
        var row := floori(float(y) / 16.0)
        var offset := 16 if row % 2 == 1 else 0
        for x in range(64):
            var local_x := posmod(x + offset, 32)
            var local_y := posmod(y, 16)
            var joint := local_x <= 1 or local_x >= 30 or local_y <= 1 or local_y >= 14
            var tile_seed := posmod(row * 7 + floori(float(x) / 32) * 5, 4)
            terracotta.set_pixel(x, y, Color("#473a34") if joint else terracotta_colors[tile_seed])
    _store_surface_image(terracotta, "terracotta", 0.16)

    # Periodic deterministic tiles: asphalt grain, staggered paving slabs and
    # subtle canvas weave. This adds no external assets or runtime draw calls.
    var asphalt := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    for y in range(64):
        for x in range(64):
            var xf := float(x) * TAU / 64.0
            var yf := float(y) * TAU / 64.0
            var grain := sin(xf * 11.0 + yf * 7.0) * 0.035
            grain += cos(xf * 17.0 - yf * 13.0) * 0.022
            grain += sin(xf * 23.0 + yf * 19.0) * 0.012
            var value := clampf(0.62 + grain, 0.48, 0.74)
            asphalt.set_pixel(x, y, Color(value * 0.96, value * 0.98, value * 0.94, 1.0))
    _store_surface_image(asphalt, "asphalt", 0.18)

    var paving := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    for y in range(64):
        var row := floori(float(y) / 16.0)
        var row_offset := 8 if row % 2 == 1 else 0
        for x in range(64):
            var shifted_x := posmod(x + row_offset, 64)
            var column := floori(float(shifted_x) / 16.0)
            var local_x := posmod(shifted_x, 16)
            var local_y := posmod(y, 16)
            var joint := local_x <= 1 or local_x >= 14 or local_y <= 1 or local_y >= 14
            var variation := sin(float(x) * TAU / 64.0 * 9.0 + float(y) * TAU / 64.0 * 5.0) * 0.025
            var tone := 0.68 + float(posmod(row * 7 + column * 11, 5)) * 0.025 + variation
            var pixel := Color(0.27, 0.27, 0.25, 1.0) if joint else Color(tone, tone * 0.98, tone * 0.93, 1.0)
            paving.set_pixel(x, y, pixel)
    _store_surface_image(paving, "paving", 0.34)

    var fabric := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    for y in range(64):
        for x in range(64):
            var weave := sin(float(x) * TAU / 4.0) * 0.025
            weave += cos(float(y) * TAU / 4.0) * 0.025
            weave += sin(float(x + y) * TAU / 16.0) * 0.012
            var value := clampf(0.82 + weave, 0.72, 0.92)
            fabric.set_pixel(x, y, Color(value, value, value, 1.0))
    _store_surface_image(fabric, "fabric", 0.10)

    var brick := Image.create(64, 64, false, Image.FORMAT_RGBA8)
    for y in range(64):
        for x in range(64):
            var row := floori(float(y) / 8.0)
            var offset := 16 if row % 2 == 1 else 0
            var local_x := posmod(x + offset, 32)
            var local_y := posmod(y, 8)
            var mortar := local_y <= 1 or local_x <= 1
            var base := Color("#9a6650") if posmod(row + floori(float(x) / 32), 2) == 0 else Color("#ad775b")
            brick.set_pixel(x, y, Color("#d2c1ad") if mortar else base)
    _store_surface_image(brick, "brick", 0.22)

func _apply_surface_texture(material: StandardMaterial3D, texture_name: String) -> void:
    if not surface_textures.has(texture_name):
        return
    material.albedo_texture = surface_textures[texture_name] as Texture2D
    # Linear filtering with mipmaps suppresses high-frequency shimmer on
    # distant asphalt, paving and facades without enabling costly anisotropy.
    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    material.texture_repeat = true
    material.uv1_triplanar = true
    material.uv1_world_triplanar = true
    material.uv1_triplanar_sharpness = 4.0
    match texture_name:
        "asphalt":
            material.uv1_scale = Vector3(0.44, 0.44, 0.44)
        "paving":
            material.uv1_scale = Vector3(0.52, 0.52, 0.52)
        "terracotta":
            material.uv1_scale = Vector3(0.78, 0.78, 0.78)
        "plaster":
            material.uv1_scale = Vector3(0.64, 0.64, 0.64)
        "fabric":
            material.uv1_scale = Vector3(0.58, 0.58, 0.58)
        "brick":
            material.uv1_scale = Vector3(0.76, 0.76, 0.76)
        _:
            material.uv1_scale = Vector3(0.42, 0.42, 0.42)
    if surface_normal_textures.has(texture_name):
        material.normal_enabled = true
        material.normal_texture = surface_normal_textures[texture_name] as Texture2D
        # Fine-scale normals must not overwhelm the diffuse response of large surfaces.
        match texture_name:
            "asphalt":
                material.normal_scale = 0.018
            "paving":
                material.normal_scale = 0.024
            "grass":
                material.normal_scale = 0.030
            _:
                material.normal_scale = 0.040

    var receiver_roughness := 0.90
    var receiver_specular := 0.24
    match texture_name:
        "asphalt":
            receiver_roughness = 0.82
            receiver_specular = 0.38
        "paving":
            receiver_roughness = 0.88
            receiver_specular = 0.28
        "grass":
            receiver_roughness = 0.94
            receiver_specular = 0.20
        "terracotta":
            receiver_roughness = 0.90
            receiver_specular = 0.23
        "plaster":
            receiver_roughness = 0.92
            receiver_specular = 0.24
        "brick":
            receiver_roughness = 0.90
            receiver_specular = 0.26
        "fabric":
            receiver_roughness = 0.96
            receiver_specular = 0.16
    apply_light_receiver_profile(material, receiver_roughness, receiver_specular)
    material.metallic = 0.0
    material.set_meta("light_receiver_surface", true)
    material.set_meta("light_receiver_texture", texture_name)

func _create_pixel_art_texture() -> void:
    # A tiny seamless ordered-dither tile gives every procedural surface a
    # restrained, nearest-filtered pixel texture without adding image assets.
    var bayer := [
        [0, 48, 12, 60, 3, 51, 15, 63],
        [32, 16, 44, 28, 35, 19, 47, 31],
        [8, 56, 4, 52, 11, 59, 7, 55],
        [40, 24, 36, 20, 43, 27, 39, 23],
        [2, 50, 14, 62, 1, 49, 13, 61],
        [34, 18, 46, 30, 33, 17, 45, 29],
        [10, 58, 6, 54, 9, 57, 5, 53],
        [42, 26, 38, 22, 41, 25, 37, 21]
    ]
    var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
    for y in range(8):
        for x in range(8):
            # Expand each Bayer cell into a 2x2 block. The stronger four-tone
            # ramp reads as deliberate pixel-art dithering, not fine grey noise.
            var source_x: int = x >> 1
            var source_y: int = y >> 1
            var threshold: float = float(bayer[source_y][source_x]) / 63.0
            var shade: float = 0.76 + 0.24 * threshold
            image.set_pixel(x, y, Color(shade, shade, shade, 1.0))
    # Keep the dither crisp nearby, but give the repeating 8x8 tile stable
    # lower-resolution samples when it becomes subpixel at distance.
    image.generate_mipmaps()
    pixel_art_texture = ImageTexture.create_from_image(image)

func make_material(color: Color, roughness := 0.9, metallic := 0.0) -> StandardMaterial3D:
    var key: String = "%s|%.3f|%.3f" % [color.to_html(true), roughness, metallic]
    if _material_cache.has(key):
        return _material_cache[key] as StandardMaterial3D

    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = roughness
    material.metallic = metallic
    material.albedo_texture = pixel_art_texture
    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
    material.texture_repeat = true
    material.uv1_scale = Vector3(2.0, 2.0, 2.0)
    material.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
    material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
    material.rim_enabled = true
    material.rim = 0.10
    material.rim_tint = 0.18
    _material_cache[key] = material
    return material


func make_roof_surface_material(color: Color) -> StandardMaterial3D:
    var key := "roof_uv|%s" % color.to_html(true)
    if _surface_material_cache.has(key):
        return _surface_material_cache[key] as StandardMaterial3D
    # A roof owns a fresh resource; it never borrows or mutates the generic
    # toon-material cache used by props and other geometry.
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = 0.88
    material.metallic = 0.0
    material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
    material.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
    material.set_specular(0.23)
    var roof_texture := surface_textures.get("terracotta") as Texture2D
    if roof_texture != null:
        material.albedo_texture = roof_texture
        material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        material.texture_repeat = true
        # Roof panels have authored box UVs. Do not project them as wall
        # textures: triplanar projection made tiles disappear/rotate on slopes.
        material.uv1_triplanar = false
        material.uv1_world_triplanar = false
        material.uv1_scale = Vector3(0.32, 0.32, 1.0)
    if surface_normal_textures.has("terracotta"):
        material.normal_enabled = true
        material.normal_texture = surface_normal_textures["terracotta"] as Texture2D
        material.normal_scale = 0.018
    apply_light_receiver_profile(material, 0.90, 0.23)
    material.set_meta("light_receiver_surface", true)
    material.set_meta("light_receiver_texture", "terracotta")
    _surface_material_cache[key] = material
    return material


func make_surface_material(color: Color, roughness: float, texture_name: String,
        metallic: float = 0.0) -> StandardMaterial3D:
    var key := "%s|%.3f|%.3f|%s" % [color.to_html(true), roughness, metallic, texture_name]
    if _surface_material_cache.has(key):
        return _surface_material_cache[key] as StandardMaterial3D
    # Textured world surfaces have their own per-family resource and never
    # inherit a mutable generic cache entry from a roof or prop builder.
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = roughness
    material.metallic = metallic
    _apply_surface_texture(material, texture_name)
    _surface_material_cache[key] = material
    return material

