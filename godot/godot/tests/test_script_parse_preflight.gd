extends SceneTree

var _parse_errors: Array[String] = []
var _checked_scripts := 0


func _initialize() -> void:
    var script_paths: Array[String] = []
    _collect_gd_scripts("res://", script_paths)
    script_paths.sort()

    for script_path in script_paths:
        var loaded_resource := ResourceLoader.load(
            script_path,
            "GDScript",
            ResourceLoader.CACHE_MODE_IGNORE
        )
        _checked_scripts += 1
        if loaded_resource == null or not (loaded_resource is GDScript):
            _parse_errors.append(script_path)
            push_error("GDScript preflight failed to load: " + script_path)

    if not _parse_errors.is_empty():
        push_error(
            "GDScript preflight failed: %d of %d scripts could not be parsed."
            % [_parse_errors.size(), _checked_scripts]
        )
        quit(1)
        return

    print("GDSCRIPT_PREFLIGHT_OK: parsed %d project scripts." % _checked_scripts)
    quit(0)


func _collect_gd_scripts(directory_path: String, output: Array[String]) -> void:
    var directory := DirAccess.open(directory_path)
    if directory == null:
        _parse_errors.append(directory_path)
        push_error("GDScript preflight could not open directory: " + directory_path)
        return

    directory.list_dir_begin()
    while true:
        var entry := directory.get_next()
        if entry.is_empty():
            break
        if entry.begins_with("."):
            continue

        var entry_path := directory_path.path_join(entry)
        if directory.current_is_dir():
            _collect_gd_scripts(entry_path, output)
        elif entry.ends_with(".gd"):
            output.append(entry_path)

    directory.list_dir_end()
