extends RefCounted
class_name WorldChunkBuilder

const CACHE_DIRECTORY := "user://world_chunks"
const CHUNK_SIZE := 72.0
const CACHE_VERSION := 2
const CHUNK_BOUNDS_MARGIN := 18.0


static func chunk_coordinates(position: Vector3) -> Vector2i:
    return Vector2i(floori(position.x / CHUNK_SIZE), floori(position.z / CHUNK_SIZE))


static func chunk_key(coordinates: Vector2i) -> String:
    return "%d_%d" % [coordinates.x, coordinates.y]


static func chunk_path(coordinates: Vector2i) -> String:
    return "%s/chunk_v%d_%s.scn" % [CACHE_DIRECTORY, CACHE_VERSION, chunk_key(coordinates)]


static func chunk_bounds(coordinates: Vector2i) -> AABB:
    var extent := CHUNK_SIZE + CHUNK_BOUNDS_MARGIN * 2.0
    return AABB(
        Vector3(
            float(coordinates.x) * CHUNK_SIZE - CHUNK_BOUNDS_MARGIN,
            -4.0,
            float(coordinates.y) * CHUNK_SIZE - CHUNK_BOUNDS_MARGIN
        ),
        Vector3(extent, 48.0, extent)
    )


static func save_chunk(root: Node3D, path: String) -> Error:
    if root == null or not is_instance_valid(root):
        return ERR_INVALID_PARAMETER
    var absolute_directory := ProjectSettings.globalize_path(CACHE_DIRECTORY)
    var directory_error := DirAccess.make_dir_recursive_absolute(absolute_directory)
    if directory_error != OK and directory_error != ERR_ALREADY_EXISTS:
        return directory_error
    _prepare_scene_recursive(root, root)
    var packed := PackedScene.new()
    var pack_error := packed.pack(root)
    if pack_error != OK:
        return pack_error
    # Chunk caches are temporary local assets. Avoid compression on the
    # main thread: it costs CPU during streaming and the extra bytes are
    # preferable to a long frame hitch when a cell is packed.
    return ResourceSaver.save(packed, path)


static func instantiate_chunk(path: String) -> Node3D:
    if path.is_empty() or not FileAccess.file_exists(path):
        return null
    var packed := ResourceLoader.load(
        path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE
    ) as PackedScene
    if packed == null:
        return null
    return packed.instantiate() as Node3D


static func _load_chunk_scene_async(path: String) -> PackedScene:
    if path.is_empty() or not FileAccess.file_exists(path):
        return null
    var main_tree := Engine.get_main_loop() as SceneTree
    if main_tree == null:
        return null
    var request_error := ResourceLoader.load_threaded_request(
        path, "PackedScene", false, ResourceLoader.CACHE_MODE_IGNORE
    )
    if request_error != OK and request_error != ERR_BUSY:
        return null
    # Check the threaded request on later frames, never by a busy loop.
    await main_tree.process_frame
    var load_status := ResourceLoader.load_threaded_get_status(path)
    while load_status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
        await main_tree.process_frame
        load_status = ResourceLoader.load_threaded_get_status(path)
    if load_status == ResourceLoader.THREAD_LOAD_FAILED:
        ResourceLoader.load_threaded_get(path)
        return null
    if load_status != ResourceLoader.THREAD_LOAD_LOADED:
        return null
    return ResourceLoader.load_threaded_get(path) as PackedScene


static func discard_chunk_cache(path: String) -> Error:
    if path.is_empty() or not path.begins_with(CACHE_DIRECTORY + "/"):
        return ERR_INVALID_PARAMETER
    if not FileAccess.file_exists(path):
        return OK
    return DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


static func _prepare_scene_recursive(node: Node, scene_root: Node) -> void:
    if node != scene_root:
        node.owner = scene_root
    # Code-created groups are not persistent by default. Persist gameplay and
    # diagnostics groups so they survive PackedScene serialization/reloading.
    for group_name in node.get_groups():
        if String(group_name).begins_with("_"):
            continue
        node.remove_from_group(group_name)
        node.add_to_group(group_name, true)

    # Node references cannot be serialized in metadata. Store a relative path
    # and resolve it after the complete chunk hierarchy has been instantiated.
    if node.has_meta("target"):
        var target = node.get_meta("target")
        if target is Node and is_instance_valid(target):
            node.set_meta("stream_target_path", node.get_path_to(target))
            node.remove_meta("target")
    if node.has_meta("indicator"):
        var indicator = node.get_meta("indicator")
        if indicator is Node and is_instance_valid(indicator):
            node.set_meta("stream_indicator_path", node.get_path_to(indicator))
            node.remove_meta("indicator")

    for child in node.get_children():
        _prepare_scene_recursive(child, scene_root)
