extends SceneTree

const MAX_WAIT_FRAMES := 7200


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
    if lod_meshes < 40 or lod_levels <= 0:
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
    if batch_count <= 0 or batch_count > 1800:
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
    if interactables < 70 or benches < 8 or bins < 12 or mailboxes < 12 \\
            or hydrants < 6 or newspapers < 5 or bike_racks < 4:
        push_error("Street prop/interactable budget not met: targets=%d benches=%d bins=%d mailboxes=%d hydrants=%d newspapers=%d bike_racks=%d" % [interactables, benches, bins, mailboxes, hydrants, newspapers, bike_racks])
        quit(1)
        return

    for group_name in ["street_bench", "street_bin", "street_mailbox", "street_hydrant", "street_newspaper_box", "street_bike_rack"]:
        for prop in world.get_tree().get_nodes_in_group(group_name):
            if world.call("_is_near_road_or_sidewalk", prop.global_position, 0.15):
                push_error("Street furniture overlaps sidewalk clearance: " + group_name)
                quit(1)
                return
        quit(1)
        return

    var camera := world.get("camera") as Camera3D
    if camera == null or camera.far > 76.0:
        push_error("Mobile camera far plane is outside the streaming budget.")
        quit(1)
        return

    var sun := world.get("sun") as DirectionalLight3D
    if sun == null:
        push_error("Sun was not created; environment initialization aborted.")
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
    if float(post_material.get_shader_parameter("depth_blur_start")) > 50.0:
        push_error("Streaming-boundary blur starts too far away.")
        quit(1)
        return
    if float(post_material.get_shader_parameter("depth_blur_end")) < 68.0:
        push_error("Streaming-boundary blur ends before the culling edge.")
        quit(1)
        return
    if float(post_material.get_shader_parameter("glasses_blur")) > 0.05:
        push_error("Glasses should start ON.")
        quit(1)
        return

    world.call("set_glasses_enabled", false)
    for i in range(60):
        await process_frame
    var blur_off: float = float(post_material.get_shader_parameter("glasses_blur"))
    if blur_off < 1.2:
        push_error("Glasses OFF did not increase far-field blur. amount=%.3f" % blur_off)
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

    print(
        "WORLD_MOBILE_QUALITY_OK frames=%d lod_meshes=%d lod_levels=%d merged_batches=%d interactables=%d benches=%d bins=%d mailboxes=%d hydrants=%d newspapers=%d bike_racks=%d blur_off=%.2f blur_on=%.2f"
        % [waited_frames, lod_meshes, lod_levels, batch_count, interactables, benches, bins, mailboxes, hydrants, newspapers, bike_racks, blur_off, blur_on]
    )
    quit(0)
