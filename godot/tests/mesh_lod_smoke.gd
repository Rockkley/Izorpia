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
    if lod_meshes <= 0 or lod_levels <= 0:
        push_error(
            "Actual world generated no mesh LODs. meshes=%d levels=%d"
            % [lod_meshes, lod_levels]
        )
        quit(1)
        return

    if get_root().mesh_lod_threshold < 3.0:
        push_error("Mobile viewport LOD threshold was not applied.")
        quit(1)
        return

    var camera := world.get("camera") as Camera3D
    if camera == null:
        push_error("World camera was not created.")
        quit(1)
        return

    var attributes := camera.attributes as CameraAttributesPractical
    if attributes == null:
        push_error("CameraAttributesPractical was not attached to the world camera.")
        quit(1)
        return

    if attributes.dof_blur_far_enabled:
        push_error("Glasses should start ON with far blur disabled.")
        quit(1)
        return

    world.call("set_glasses_enabled", false)
    for i in range(45):
        await process_frame
    if not attributes.dof_blur_far_enabled or attributes.dof_blur_amount < 0.20:
        push_error(
            "Glasses OFF did not enable visible far blur. enabled=%s amount=%.3f"
            % [attributes.dof_blur_far_enabled, attributes.dof_blur_amount]
        )
        quit(1)
        return

    world.call("set_glasses_enabled", true)
    for i in range(45):
        await process_frame
    if attributes.dof_blur_far_enabled or attributes.dof_blur_amount > 0.05:
        push_error(
            "Glasses ON did not restore sharp far view. enabled=%s amount=%.3f"
            % [attributes.dof_blur_far_enabled, attributes.dof_blur_amount]
        )
        quit(1)
        return

    print(
        "WORLD_LOD_GLASSES_RUNTIME_OK frames=%d lod_meshes=%d lod_levels=%d blur_off=%.2f blur_on=%.2f"
        % [
            waited_frames,
            lod_meshes,
            lod_levels,
            0.30,
            attributes.dof_blur_amount
        ]
    )
    quit(0)
