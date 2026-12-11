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

    if root.mesh_lod_threshold < 3.0:
        push_error("Mobile viewport LOD threshold was not applied.")
        quit(1)
        return

    var camera := world.get("camera") as Camera3D
    if camera == null:
        push_error("World camera was not created.")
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
    if float(post_material.get_shader_parameter("glasses_blur")) > 0.05:
        push_error("Glasses should start ON with sharp distant scenery.")
        quit(1)
        return

    world.call("set_glasses_enabled", false)
    for i in range(60):
        await process_frame
    var blur_off: float = float(post_material.get_shader_parameter("glasses_blur"))
    if blur_off < 1.5:
        push_error("Glasses OFF did not activate screen-space blur. amount=%.3f" % blur_off)
        quit(1)
        return

    world.call("set_glasses_enabled", true)
    for i in range(60):
        await process_frame
    var blur_on: float = float(post_material.get_shader_parameter("glasses_blur"))
    if blur_on > 0.08:
        push_error("Glasses ON did not restore sharp distant scenery. amount=%.3f" % blur_on)
        quit(1)
        return

    print(
        "WORLD_LOD_GLASSES_RUNTIME_OK frames=%d lod_meshes=%d lod_levels=%d blur_off=%.2f blur_on=%.2f sun_energy=%.2f"
        % [waited_frames, lod_meshes, lod_levels, blur_off, blur_on, sun.light_energy]
    )
    quit(0)
