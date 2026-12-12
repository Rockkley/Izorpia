class_name WorldInteractionService
extends Node

signal interaction_availability_changed(available: bool)
signal interaction_message_requested(message: String)

const SCAN_INTERVAL := 0.12
const INTERACTION_RANGE := 3.6
const MIN_INTERACTION_DISTANCE := 0.15
const MIN_FACING_DOT := 0.15

var _player: PlayerController
var _scan_accumulator := 0.0
var _current_target: Node3D
var _ring_material: StandardMaterial3D
var _ring_mesh: TorusMesh


func configure(player: PlayerController) -> void:
    _player = player
    _ring_material = StandardMaterial3D.new()
    _ring_material.albedo_color = Color("#9ce9a4")
    _ring_material.roughness = 0.35
    _ring_material.metallic = 0.0
    _ring_material.emission_enabled = true
    _ring_material.emission = Color("#7dff9a")
    _ring_material.emission_energy_multiplier = 1.35

    _ring_mesh = TorusMesh.new()
    _ring_mesh.inner_radius = 0.48
    _ring_mesh.outer_radius = 0.58
    _ring_mesh.rings = 8
    _ring_mesh.ring_segments = 16


func register_interactable(
    parent: Node3D,
    local_position: Vector3,
    action_id: String,
    title: String,
    message: String,
    target: Node = null
) -> void:
    var marker := Node3D.new()
    marker.name = "Interactable_" + action_id
    marker.position = local_position
    parent.add_child(marker)
    marker.add_to_group("world_interactable")
    marker.set_meta("action_id", action_id)
    marker.set_meta("title", title)
    marker.set_meta("message", message)
    if target != null:
        marker.set_meta("target", target)

    var indicator := MeshInstance3D.new()
    indicator.name = "InteractionHighlight"
    indicator.mesh = _ring_mesh
    indicator.material_override = _ring_material
    indicator.position = local_position + Vector3(0.0, 0.09, 0.0)
    indicator.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    indicator.visible = false
    indicator.set_meta("preserve_runtime", true)
    parent.add_child(indicator)
    marker.set_meta("indicator", indicator)


func tick(delta: float) -> void:
    if _player == null or not is_instance_valid(_player) or delta <= 0.0:
        return
    _scan_accumulator += delta
    if _scan_accumulator < SCAN_INTERVAL:
        return
    _scan_accumulator = 0.0
    _refresh_target()


func interact_nearby() -> void:
    if _player == null or not is_instance_valid(_player):
        return
    var nearest := _find_nearby_interactable()
    if nearest == null:
        return

    var action_id := str(nearest.get_meta("action_id", ""))
    var message := str(nearest.get_meta("message", ""))
    match action_id:
        "fountain":
            var target := nearest.get_meta("target", null) as Node3D
            if is_instance_valid(target):
                target.visible = not target.visible
                message = "Вы отключили струю фонтана." if not target.visible else "Вы снова включили фонтан."
        "market_stall":
            var visits := int(nearest.get_meta("visits", 0)) + 1
            nearest.set_meta("visits", visits)
            message = "Продавец предлагает сезонные фрукты. Запах цитрусов тянется до перекрёстка." if visits % 2 == 1 else "Вы оставили монету в жестяной кассе. Продавец кивает."
        "bench":
            message = "Вы присели и перевели дыхание. Шум улицы становится тише."
        "noticeboard":
            message = "На доске: рынок до 18:00; вечером во дворе церкви будет музыка."
        "church":
            message = "Дверь закрыта, но изнутри доносится тихое пение."
        "trash_bin":
            var hinge := nearest.get_meta("target", null) as Node3D
            var opened: bool = not bool(nearest.get_meta("open_state", false))
            nearest.set_meta("open_state", opened)
            if is_instance_valid(hinge):
                hinge.rotation.x = -0.92 if opened else 0.0
            message = "Вы приоткрыли крышку контейнера." if opened else "Вы закрыли контейнер."
        "mailbox":
            var visits := int(nearest.get_meta("visits", 0)) + 1
            nearest.set_meta("visits", visits)
            message = "В ящике письмо и рекламная листовка." if visits % 2 == 1 else "Сегодня больше писем нет."
        "street_lamp":
            message = "Фонарь работает. На металле видны следы старой краски."
        "planter":
            var watered: bool = not bool(nearest.get_meta("watered", false))
            nearest.set_meta("watered", watered)
            message = "Вы полили растение." if watered else "Земля у растения всё ещё влажная."
        "window":
            var visits := int(nearest.get_meta("visits", 0)) + 1
            nearest.set_meta("visits", visits)
            message = "За окном кто-то отодвинул занавеску." if visits % 2 == 1 else "В окне снова тихо."
        "hydrant":
            message = "Пожарный гидрант закрыт и исправен."
        "newspaper_box":
            var papers := int(nearest.get_meta("visits", 0)) + 1
            nearest.set_meta("visits", papers)
            message = "Вы взяли свежую газету." if papers % 2 == 1 else "В ящике остались только старые выпуски."
        "bike_rack":
            message = "Велопарковка свободна. Рядом можно оставить велосипед."

    interaction_message_requested.emit(message)


func get_current_target() -> Node3D:
    return _current_target if is_instance_valid(_current_target) else null


func get_interactable_count() -> int:
    return get_tree().get_nodes_in_group("world_interactable").size()


func _find_nearby_interactable() -> Node3D:
    if _player == null or not is_instance_valid(_player):
        return null
    var facing_step := _player.heading_steps + (4.0 if _player.facing_backward else 0.0)
    var facing_angle := (facing_step - 1.0) * PI / 4.0
    var forward := Vector3(sin(facing_angle), 0.0, -cos(facing_angle))
    var nearest: Node3D
    var nearest_distance := INTERACTION_RANGE

    for candidate in get_tree().get_nodes_in_group("world_interactable"):
        if not (candidate is Node3D):
            continue
        var marker := candidate as Node3D
        var offset := marker.global_position - _player.global_position
        offset.y = 0.0
        var distance := offset.length()
        if distance < MIN_INTERACTION_DISTANCE or distance > nearest_distance:
            continue
        if forward.dot(offset / distance) < MIN_FACING_DOT:
            continue
        nearest = marker
        nearest_distance = distance
    return nearest


func _refresh_target() -> void:
    var found := _find_nearby_interactable()
    if found == _current_target:
        return
    if is_instance_valid(_current_target):
        var old_indicator := _current_target.get_meta("indicator", null) as MeshInstance3D
        if is_instance_valid(old_indicator):
            old_indicator.visible = false

    _current_target = found
    if is_instance_valid(_current_target):
        var new_indicator := _current_target.get_meta("indicator", null) as MeshInstance3D
        if is_instance_valid(new_indicator):
            new_indicator.visible = true
    interaction_availability_changed.emit(is_instance_valid(_current_target))
