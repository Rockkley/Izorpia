extends SceneTree

const MAX_WAIT_FRAMES := 7200
const MAX_MERGE_WAIT_FRAMES := 7200


func _initialize() -> void:
    call_deferred("_run")


func _run() -> void:
    var packed_scene := load("res://scenes/main.tscn") as PackedScene
    if packed_scene == null:
        push_error("Could not load main scene.")
        quit(1)
        return

    var world := packed_scene.instantiate()
    root.add_child(world)

    var waited_frames := 0
    while not bool(world.get("_world_initialized")) and waited_frames < MAX_WAIT_FRAMES:
        await process_frame
        waited_frames += 1

    if not bool(world.get("_world_initialized")):
        push_error("World did not reach WORLD_READY within the frame limit.")
        quit(1)
        return

    var lod_meshes: int = int(world.get("_lod_generated_meshes"))
    var lod_levels: int = int(world.get("_lod_generated_levels"))
    if lod_meshes < 40 or lod_meshes > 96 or lod_levels <= 0:
        push_error(
            "Actual city did not generate enough geometric LOD. meshes=%d levels=%d"
            % [lod_meshes, lod_levels]
        )
        quit(1)
        return

    if root.mesh_lod_threshold < 6.0:
        push_error("Mobile viewport LOD threshold is too conservative.")
        quit(1)
        return

    var batch_count: int = int(world.get("_static_batch_count"))
    if batch_count <= 0 or batch_count > 2000:
        push_error("Merged material/chunk batching exceeded the mobile draw budget. batches=%d" % batch_count)
        quit(1)
        return

    var interactables: int = world.get_tree().get_nodes_in_group("world_interactable").size()
    var benches: int = world.get_tree().get_nodes_in_group("street_bench").size()
    var bins: int = world.get_tree().get_nodes_in_group("street_bin").size()
    var mailboxes: int = world.get_tree().get_nodes_in_group("street_mailbox").size()
    var hydrants: int = world.get_tree().get_nodes_in_group("street_hydrant").size()
    var newspapers: int = world.get_tree().get_nodes_in_group("street_newspaper_box").size()
    var bike_racks: int = world.get_tree().get_nodes_in_group("street_bike_rack").size()
    if interactables < 70 or benches < 8 or bins < 12 or mailboxes < 12 or hydrants < 6 or newspapers < 5 or bike_racks < 4:
        push_error("Street prop/interactable budget not met: targets=%d benches=%d bins=%d mailboxes=%d hydrants=%d newspapers=%d bike_racks=%d" % [interactables, benches, bins, mailboxes, hydrants, newspapers, bike_racks])
        quit(1)
        return

    for group_name in ["street_bench", "street_bin", "street_mailbox", "street_hydrant", "street_newspaper_box", "street_bike_rack"]:
        for prop in world.get_tree().get_nodes_in_group(group_name):
            if world.call("_is_near_road_or_sidewalk", prop.global_position, 0.15):
                push_error("Street furniture overlaps sidewalk clearance: " + group_name)
                quit(1)
                return
    var light_supports: int = world.get_tree().get_nodes_in_group("street_light_support").size()
    var signal_supports: int = world.get_tree().get_nodes_in_group("traffic_light_support").size()
    if light_supports < 40 or signal_supports < 20:
        push_error("LOD-critical lamp/signal poles were not preserved. lamps=%d signals=%d" % [light_supports, signal_supports])
        quit(1)
        return

    var city_houses: Array = world.get_tree().get_nodes_in_group("city_house")
    if city_houses.size() < 100:
        push_error("The generated city is missing its expected house population.")
        quit(1)
        return
    for house in city_houses:
        var roof_error: float = float(house.get_meta("chimney_roof_contact_error", 1.0))
        var cap_gap: float = float(house.get_meta("chimney_cap_gap", 1.0))
        var opening_above_cap: bool = bool(house.get_meta("chimney_opening_above_cap", false))
        if roof_error > 0.10 or cap_gap > 0.03 or not opening_above_cap:
            push_error("House chimney geometry is disconnected: %s roof_error=%.3f cap_gap=%.3f" % [house.name, roof_error, cap_gap])
            quit(1)
            return

    var world_lamps: Array = world.get("lamps")
    if world_lamps.size() != 224 or int(world.get("lamp_bulb_count")) != world_lamps.size():
        push_error("Not all generated street lamps have a complete light source. lamps=%d bulbs=%d" % [world_lamps.size(), int(world.get("lamp_bulb_count"))])
        quit(1)
        return
    var saved_lighting_time: float = float(world.get("world_time"))
    world.set("world_time", 0.0)
    world.call("_update_sun", 1.0)
    var lamp_material := world.get("lamp_glow_material") as StandardMaterial3D
    var active_lamp_points := 0
    for lamp_value in world_lamps:
        var lamp := lamp_value as OmniLight3D
        if lamp == null or (lamp.light_cull_mask & 1) == 0 or lamp.omni_range < 9.0:
            push_error("A street lamp is missing its world light configuration.")
            quit(1)
            return
        if lamp.light_energy > 0.01:
            active_lamp_points += 1
    if lamp_material == null or not lamp_material.emission_enabled or lamp_material.emission_energy_multiplier < 3.5:
        push_error("Street-lamp bulbs are not visibly lit across the full city at night.")
        quit(1)
        return
    var lamp_pool := world.get_node_or_null("StreetLampGroundGlowPools") as MultiMeshInstance3D
    var lamp_pool_material := world.get("streetlamp_pool_material") as ShaderMaterial
    if lamp_pool == null or lamp_pool.multimesh == null or lamp_pool.multimesh.instance_count != 224:
        push_error("Every streetlamp must have a pooled ground-light projection.")
        quit(1)
        return
    if int(world.get("streetlamp_pool_count")) != 224 or lamp_pool_material == null:
        push_error("The all-map streetlamp ground-glow material or instance count is missing.")
        quit(1)
        return
    if float(lamp_pool_material.get_shader_parameter("night_amount")) < 0.98 or not lamp_pool_material.shader.code.contains("radial_falloff"):
        push_error("Streetlamp ground pools do not respond to night or have no radial falloff.")
        quit(1)
        return
    if active_lamp_points != 20:
        push_error("The nearby dynamic street-light budget should contain exactly twenty sources. active=%d" % active_lamp_points)
        quit(1)
        return
    world.set("world_time", saved_lighting_time)
    world.call("_update_sun", 1.0)

    var player_sprite := world.get_node("Player/OriginalPlayerSprite") as Sprite3D
    if player_sprite == null or player_sprite.layers != 2:
        push_error("Player sprite is not isolated on its colored-light render layer.")
        quit(1)
        return
    var character_light := player_sprite.get_node_or_null("CharacterColoredLight") as OmniLight3D
    if character_light == null or character_light.light_cull_mask != 2:
        push_error("Character colored fill light is missing or has the wrong cull mask.")
        quit(1)
        return
    world.get_node("Player").call("set_local_light", Color("#ffb52f"), 1.25)
    if character_light.light_color != Color("#ffb52f") or character_light.light_energy < 1.0:
        push_error("Colored source light is not forwarded to the player.")
        quit(1)
        return

    var flashlight := world.get_node("Player").get_node_or_null("PlayerFlashlight") as SpotLight3D
    var flashlight_fill := world.get_node("Player").get_node_or_null("PlayerFlashlightSoftFill") as SpotLight3D
    var ground := world.get_node_or_null("Ground") as MeshInstance3D
    var road := world.get_node_or_null("NorthSouthRoadSegment") as MeshInstance3D
    if flashlight == null or (flashlight.light_cull_mask & 1) == 0:
        push_error("Flashlight does not illuminate world render layer 1.")
        quit(1)
        return
    if flashlight_fill == null or (flashlight_fill.light_cull_mask & 1) == 0 or flashlight_fill.spot_angle <= flashlight.spot_angle:
        push_error("Soft flashlight penumbra is missing or narrower than the core beam.")
        quit(1)
        return
    if ground == null or road == null or (ground.layers & flashlight.light_cull_mask) == 0 or (road.layers & flashlight.light_cull_mask) == 0:
        push_error("Grass ground and asphalt road are outside the flashlight light mask.")
        quit(1)
        return
    var grass_material := ground.material_override as StandardMaterial3D
    var asphalt_material := road.material_override as StandardMaterial3D
    if grass_material == null or asphalt_material == null or grass_material.diffuse_mode != BaseMaterial3D.DIFFUSE_LAMBERT or asphalt_material.diffuse_mode != BaseMaterial3D.DIFFUSE_LAMBERT:
        push_error("Ground and asphalt must retain a diffuse lighting response.")
        quit(1)
        return
    if grass_material.albedo_color.get_luminance() < 0.20:
        push_error("City grass albedo is too dark for the flashlight diffuse response.")
        quit(1)
        return
    var grass_batches := 0
    for batch in world.get_tree().get_nodes_in_group("static_merged_batch"):
        var batch_mesh := batch as MeshInstance3D
        var batch_material := batch_mesh.material_override as StandardMaterial3D
        if batch_material != null and batch_material.albedo_texture == grass_material.albedo_texture:
            if batch_mesh.layers != 1 or batch_material.diffuse_mode != BaseMaterial3D.DIFFUSE_LAMBERT:
                push_error("Merged grass geometry lost the flashlight receiving layer or diffuse response.")
                quit(1)
                return
            grass_batches += 1
    if grass_batches <= 0:
        push_error("The park/city grass surface is missing from the merged lighting test.")
        quit(1)
        return
    if int(world.get("ground_tile_count")) != 36:
        push_error("City grass must be split into 36 spatial light-receiver tiles.")
        quit(1)
        return
    if ground.scale.x > 54.1 or ground.scale.z > 54.1:
        push_error("The retained diagnostic ground mesh still has an oversized world AABB.")
        quit(1)
        return

    var camera := world.get("camera") as Camera3D
    if camera == null or camera.far > 76.0:
        push_error("Mobile camera far plane is outside the streaming budget.")
        quit(1)
        return
    if absf(float(world.get("camera_pitch_degrees")) - 25.0) > 0.001:
        push_error("The original 25-degree default camera pitch was not restored.")
        quit(1)
        return

    var boundary_walls: Array = world.get_tree().get_nodes_in_group("world_boundary_wall")
    if boundary_walls.size() != 4:
        push_error("The world perimeter must have four invisible collision walls.")
        quit(1)
        return
    for boundary in boundary_walls:
        var boundary_body := boundary as StaticBody3D
        var boundary_shape := boundary_body.get_node_or_null("BoundaryCollision") as CollisionShape3D
        if boundary_body == null or boundary_shape == null or not (boundary_shape.shape is BoxShape3D):
            push_error("An invisible world boundary wall has no box collision.")
            quit(1)
            return
        var boundary_box := boundary_shape.shape as BoxShape3D
        if boundary_box.size.y < 9.5 or boundary_body.collision_layer != 1:
            push_error("The invisible world boundary wall is too low or on the wrong collision layer.")
            quit(1)
            return
        if boundary_body.find_children("*", "MeshInstance3D", true, false).size() > 0:
            push_error("The world boundary must stay visually invisible.")
            quit(1)
            return
    var edge_ray := PhysicsRayQueryParameters3D.create(
        Vector3(146.4, 2.0, 0.0),
        Vector3(149.0, 2.0, 0.0)
    )
    var edge_hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(edge_ray)
    var edge_collider := edge_hit.get("collider") as StaticBody3D
    if edge_collider == null or not edge_collider.is_in_group("world_boundary_wall"):
        push_error("The outer edge of the map is not physically blocked.")
        quit(1)
        return

    var sun := world.get("sun") as DirectionalLight3D
    if sun == null:
        push_error("Sun was not created; environment initialization aborted.")
        quit(1)
        return
    var previous_sun_rotation: Vector3 = sun.rotation_degrees
    world.set("world_time", float(world.get("world_time")) + 0.25)
    world.call("_update_sun_shadow_transform")
    if sun.rotation_degrees == previous_sun_rotation:
        push_error("Directional sun shadow transform is not refreshed with time.")
        quit(1)
        return
    var environment := world.get("world_environment") as Environment
    if environment == null or environment.fog_enabled:
        push_error("World environment is missing or distance fog is enabled.")
        quit(1)
        return

    var post_material := world.get("post_effect_material") as ShaderMaterial
    if post_material == null:
        push_error("Post-processing shader material was not created.")
        quit(1)
        return
    if absf(float(post_material.get_shader_parameter("depth_blur_start")) - 32.0) > 0.01:
        push_error("Progressive distance blur must begin at the configured near depth.")
        quit(1)
        return
    if float(post_material.get_shader_parameter("depth_blur_end")) < 72.0:
        push_error("Progressive distance blur ends before the culling edge.")
        quit(1)
        return
    if float(post_material.get_shader_parameter("boundary_haze_strength")) < 0.035 or float(post_material.get_shader_parameter("boundary_haze_strength")) > 0.055:
        push_error("Far-boundary haze is missing or too strong.")
        quit(1)
        return
    var shader_code: String = post_material.shader.code
    if shader_code.contains("ghost") or shader_code.contains("double_vision"):
        push_error("Post-processing still contains a displaced duplicate-image effect.")
        quit(1)
        return
    if not shader_code.contains("INV_PROJECTION_MATRIX"):
        push_error("Depth blur does not reconstruct view-space distance from the actual depth buffer.")
        quit(1)
        return
    if not shader_code.contains("progressive_depth_blur") or not shader_code.contains("distance_blur_mix") or not shader_code.contains("blur_radius = progressive_depth_blur * 36.0"):
        push_error("Distance blur does not progressively increase in both strength and radius with depth.")
        quit(1)
        return
    if shader_code.contains("day_vignette"):
        push_error("Daytime white vignette should be completely removed.")
        quit(1)
        return
    if float(post_material.get_shader_parameter("glasses_blur_scale")) < 0.35 or float(post_material.get_shader_parameter("glasses_blur_scale")) > 0.50:
        push_error("Glasses OFF defocus strength is outside its target range.")
        quit(1)
        return
    if float(post_material.get_shader_parameter("glasses_blur")) > 0.05:
        push_error("Glasses should start ON.")
        quit(1)
        return

    var skyline_material := world.get("sky_material") as ShaderMaterial
    if skyline_material == null or int(world.get("distant_city_building_count")) < 80:
        push_error("The 360-degree distant city skyline was not generated.")
        quit(1)
        return
    var skyline_code: String = skyline_material.shader.code if skyline_material.shader != null else ""
    if not skyline_code.contains("shader_type sky")             or not skyline_code.contains("SKY_COORDS.x")             or not skyline_code.contains("EYEDIR.y"):
        push_error("The skyline must be a 360-degree angular panorama in the sky background shader.")
        quit(1)
        return
    if not skyline_code.contains("window_fade") or not skyline_code.contains("warm_window"):
        push_error("The city panorama must progressively illuminate its windows at night.")
        quit(1)
        return
    if not skyline_code.contains("distant_ridge") or not skyline_code.contains("tree_mask") or not skyline_code.contains("building_width"):
        push_error("The distant city must read as a landscaped low-rise horizon.")
        quit(1)
        return
    if not skyline_code.contains("building_top = mix(0.034, 0.056") or not skyline_code.contains("building_top = mix(0.105, 0.145"):
        push_error("The skyline height profile is not tuned for low-rise homes and occasional landmarks.")
        quit(1)
        return
    if not skyline_code.contains("window_halo_mask") or not skyline_code.contains("window_mask * window_fade * 0.62"):
        push_error("The panorama is missing its restrained dusk-to-night window glow.")
        quit(1)
        return
    if skyline_code.contains("0.225, 0.335") or skyline_code.contains("0.18, 0.30"):
        push_error("The panorama still contains oversized high-rise silhouette bands.")
        quit(1)
        return
    if camera.far > 76.0:
        push_error("The panorama must not require extending the mobile camera far plane.")
        quit(1)
        return

    var hud := world.get_node_or_null("HUD")
    if hud == null:
        push_error("HUD was not created.")
        quit(1)
        return
    var copy_button := hud.find_child("CopyDiagnosticsLog", true, false) as Button
    var time_button := hud.find_child("AdvanceTime30Minutes", true, false) as Button
    var settings_button := hud.find_child("OpenCameraSettings", true, false) as Button
    var close_settings_button := hud.find_child("CloseCameraSettings", true, false) as Button
    var settings_overlay := hud.find_child("CameraSettingsOverlay", true, false) as Control
    if copy_button == null or time_button == null or settings_button == null or close_settings_button == null or settings_overlay == null:
        push_error("One or more new HUD controls are missing.")
        quit(1)
        return
    if settings_overlay.visible:
        push_error("Camera settings should be hidden until requested.")
        quit(1)
        return

    # Exercise the actual screen-touch route used by Android, not only the
    # world method behind the button.
    var old_world_time: float = float(world.get("world_time"))
    var time_touch := InputEventScreenTouch.new()
    time_touch.pressed = true
    time_touch.position = time_button.get_global_rect().get_center()
    hud.call("_input", time_touch)
    var expected_world_time := fposmod(old_world_time + 1800.0 / 3600.0, 24.0)
    if absf(float(world.get("world_time")) - expected_world_time) > 0.000001:
        push_error("The Android +30 minutes touch route does not advance the clock by exactly 30 in-game minutes.")
        quit(1)
        return
    if time_button.text != "ВРЕМЯ +30 МИН":
        push_error("The time-advance button label does not match its 30-minute action.")
        quit(1)
        return

    var settings_touch := InputEventScreenTouch.new()
    settings_touch.pressed = true
    settings_touch.position = settings_button.get_global_rect().get_center()
    hud.call("_input", settings_touch)
    if not settings_overlay.visible:
        push_error("The camera settings button did not open its modal window.")
        quit(1)
        return
    var close_touch := InputEventScreenTouch.new()
    close_touch.pressed = true
    close_touch.position = close_settings_button.get_global_rect().get_center()
    hud.call("_input", close_touch)
    if settings_overlay.visible:
        push_error("The camera settings close button did not close the modal window.")
        quit(1)
        return

    var logger := world.get_node_or_null("DiagnosticsLogger")
    if logger == null or String(logger.call("get_log_path")).is_empty():
        push_error("Runtime diagnostics log was not created.")
        quit(1)
        return
    var initial_log: String = String(logger.call("get_log_text"))
    if not initial_log.contains("SESSION_START") or not initial_log.contains("WORLD_READY"):
        push_error("Runtime diagnostics log is missing session or startup markers.")
        quit(1)
        return

    world.call("set_glasses_enabled", false)
    for i in range(8):
        world.call("_update_post_process_parameters", 0.1)
    var blur_off: float = float(post_material.get_shader_parameter("glasses_blur"))
    if blur_off < 0.95:
        push_error("Glasses OFF did not activate strong environmental blur. amount=%.3f" % blur_off)
        quit(1)
        return

    world.call("set_glasses_enabled", true)
    for i in range(60):
        await process_frame
    var blur_on: float = float(post_material.get_shader_parameter("glasses_blur"))
    if blur_on > 0.08:
        push_error("Glasses ON did not restore the normal view. amount=%.3f" % blur_on)
        quit(1)
        return

    var player_controller := world.get_node("Player") as CharacterBody3D
    if player_controller == null or float(player_controller.get("idle_sway_phase")) <= 0.0 or float(player_controller.get("idle_sway_strength")) < 0.50:
        push_error("The stationary player sprite is missing its subtle idle sway.")
        quit(1)
        return
    player_controller.call("_update_sprite", false)
    player_controller.call("_update_idle_sway", 0.016)
    player_controller.call("_update_flashlight_aim", 0.016, false)
    var hand_side: float = -1.0 if player_sprite.flip_h else 1.0
    var sway_phase: float = float(player_controller.get("flashlight_sway_phase"))
    var sway_strength: float = float(player_controller.get("flashlight_sway_strength"))
    var view_camera := world.get("camera") as Camera3D
    var view_basis: Basis = view_camera.global_transform.basis.orthonormalized()
    var expected_hand_position: Vector3 = (
        player_sprite.global_position
        + view_basis.x.normalized() * (hand_side * 0.21 + sin(sway_phase) * sway_strength * 0.20)
        + view_basis.y.normalized() * -0.13
        + view_basis.z.normalized() * 0.055
    )
    if flashlight.global_position.distance_to(expected_hand_position) > 0.035:
        push_error("The player flashlight source is not anchored to the visible hand.")
        quit(1)
        return
    var flashlight_height: float = flashlight.global_position.y - player_controller.global_position.y
    if flashlight_height < 0.65 or flashlight_height > 1.25:
        push_error("The player flashlight is too low or detached from the hand. height=%.3f" % flashlight_height)
        quit(1)
        return

    var merge_waited := 0
    while not bool(world.get("_static_merge_complete")) and merge_waited < MAX_MERGE_WAIT_FRAMES:
        await process_frame
        merge_waited += 1
    if not bool(world.get("_static_merge_complete")):
        push_error("Background geometry streaming did not complete.")
        quit(1)
        return
    var final_batch_count: int = int(world.get("_static_batch_count"))
    var shadow_batch_count: int = int(world.get("_static_shadow_batch_count"))
    var final_lod_meshes: int = int(world.get("_lod_generated_meshes"))
    var final_lod_levels: int = int(world.get("_lod_generated_levels"))
    if final_batch_count <= 0 or final_batch_count > 2000 or shadow_batch_count != final_batch_count:
        push_error("Final static batches or shadow casters are invalid. batches=%d shadows=%d" % [final_batch_count, shadow_batch_count])
        quit(1)
        return
    print(
        "WORLD_LOD_GLASSES_RUNTIME_OK frames=%d merge_frames=%d lod_meshes=%d lod_levels=%d merged_batches=%d shadow_batches=%d initial_batches=%d interactables=%d benches=%d bins=%d mailboxes=%d hydrants=%d newspapers=%d bike_racks=%d lamp_supports=%d signal_supports=%d blur_off=%.2f blur_on=%.2f"
        % [waited_frames, merge_waited, final_lod_meshes, final_lod_levels, final_batch_count, shadow_batch_count, int(world.get("_static_initial_batch_count")), interactables, benches, bins, mailboxes, hydrants, newspapers, bike_racks, light_supports, signal_supports, blur_off, blur_on]
    )
    quit(0)
