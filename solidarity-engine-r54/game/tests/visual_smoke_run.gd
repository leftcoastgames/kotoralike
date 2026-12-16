# visual_smoke_run.gd — boots the bunk room + the smoke harness under one root.
extends Node
func _ready() -> void:
    var room: Node = load("res://tests/spire_bunk_room.tscn").instantiate()
    var harness: Node = load("res://tests/visual_smoke.gd").new()
    harness.set_name("VisualSmoke")
    room.add_child(harness)
    add_child(room)
