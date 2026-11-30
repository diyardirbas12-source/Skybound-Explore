extends Node
## Local save system. Stores only gameplay state; no network or external service.

const SAVE_PATH := "user://skybound_save.cfg"
const SAVE_VERSION := 1

func save_state(player: Node3D, city: Node) -> bool:
    if player == null or city == null:
        push_warning("Save cancelled: player or city reference is missing.")
        return false

    var config := ConfigFile.new()
    config.set_value("meta", "version", SAVE_VERSION)
    config.set_value("player", "position", player.global_position)
    config.set_value("player", "rotation_y", player.rotation.y)

    var camera_pivot := player.get_node_or_null("CameraPivot") as Node3D
    if camera_pivot != null:
        config.set_value("player", "camera_pitch", camera_pivot.rotation.x)

    config.set_value("world", "day_phase", float(city.get("day_phase")))
    var error := config.save(SAVE_PATH)
    if error != OK:
        push_warning("Could not save game. Error code: %s" % error)
        return false
    print("Skybound Explorer: game saved.")
    return true

func load_state(player: Node3D, city: Node) -> bool:
    if player == null or city == null or not FileAccess.file_exists(SAVE_PATH):
        return false

    var config := ConfigFile.new()
    var error := config.load(SAVE_PATH)
    if error != OK:
        push_warning("Save file could not be read. Error code: %s" % error)
        return false

    var version := int(config.get_value("meta", "version", 0))
    if version != SAVE_VERSION:
        push_warning("Save version is not supported.")
        return false

    var saved_position: Variant = config.get_value("player", "position", null)
    if saved_position is Vector3:
        player.global_position = saved_position
    player.rotation.y = float(config.get_value("player", "rotation_y", player.rotation.y))

    var camera_pivot := player.get_node_or_null("CameraPivot") as Node3D
    if camera_pivot != null:
        camera_pivot.rotation.x = float(config.get_value("player", "camera_pitch", camera_pivot.rotation.x))

    city.set("day_phase", fposmod(float(config.get_value("world", "day_phase", 0.32)), 1.0))
    print("Skybound Explorer: game loaded.")
    return true
