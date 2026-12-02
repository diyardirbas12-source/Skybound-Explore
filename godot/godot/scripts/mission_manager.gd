extends Node
## Rotating exploration, driving and interior objectives with simple progress tracking.

var player: Node3D
var vehicle: Node3D
var building_manager: Node
var mission_index: int = 0
var completed_count: int = 0
var credits: int = 0
var drive_distance: float = 0.0
var last_vehicle_position: Vector3 = Vector3.ZERO
var has_vehicle_sample: bool = false
var missions: Array[Dictionary] = [
    {"kind": "visit", "title": "Reach the central plaza", "target": Vector3(0.0, 0.0, 0.0), "radius": 15.0},
    {"kind": "visit", "title": "Report to the new clinic", "target": Vector3(122.0, 0.0, 116.0), "radius": 12.0},
    {"kind": "visit", "title": "Inspect the industrial service depot", "target": Vector3(-100.0, 0.0, 360.0), "radius": 18.0},
    {"kind": "drive", "title": "Drive 220 metres without leaving the vehicle", "distance": 220.0},
    {"kind": "interior", "title": "Enter any accessible building"}
]

func _ready() -> void:
    player = get_parent().get_node_or_null("Player") as Node3D
    vehicle = get_parent().get_node_or_null("Vehicle") as Node3D
    building_manager = get_parent().get_node_or_null("BuildingInterior")

func _process(_delta: float) -> void:
    if not is_instance_valid(player) or missions.is_empty():
        return
    var mission: Dictionary = missions[mission_index]
    var kind := str(mission["kind"])
    if kind == "visit":
        var target: Vector3 = mission["target"]
        if player.global_position.distance_to(target) <= float(mission["radius"]):
            _complete_current_mission()
    elif kind == "drive":
        var drive_vehicle := vehicle as DriveableVehicle
        if drive_vehicle != null and drive_vehicle.driver == player:
            if has_vehicle_sample:
                drive_distance += drive_vehicle.global_position.distance_to(last_vehicle_position)
            last_vehicle_position = drive_vehicle.global_position
            has_vehicle_sample = true
            if drive_distance >= float(mission["distance"]):
                _complete_current_mission()
        else:
            has_vehicle_sample = false
    elif kind == "interior":
        if building_manager != null and building_manager.has_method("is_inside_building") and bool(building_manager.call("is_inside_building")):
            _complete_current_mission()

func _complete_current_mission() -> void:
    completed_count += 1
    credits += 100
    mission_index = (mission_index + 1) % missions.size()
    drive_distance = 0.0
    has_vehicle_sample = false

func get_current_objective() -> String:
    if missions.is_empty():
        return "No active objective"
    return str(missions[mission_index]["title"])

func get_progress_text() -> String:
    if missions.is_empty():
        return ""
    var mission: Dictionary = missions[mission_index]
    if str(mission["kind"]) == "drive":
        return "%d / %d m  •  Completed: %d" % [int(drive_distance), int(mission["distance"]), completed_count]
    return "Completed: %d  •  Credits: %d" % [completed_count, credits]

func get_completed_count() -> int:
    return completed_count
