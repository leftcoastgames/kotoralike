# regen_fixture_runner.gd — scene wrapper for the headless fixture regen
# (Phase 7). Autoloads load in scene mode (world_services' composition needs
# the real ChoiceMemory); the legs are sim/service logic — no rendering.
extends Node

func _ready() -> void:
    var room: Node = load("res://tests/slice_room.gd").new()
    add_child(room)
    for i in range(5):
        room.next_step()
    print("LEGS DONE")
    var ok_w: bool = bool(room.get_meta("autosave_written", false))
    var ok_r: bool = bool(room.get_meta("autosave_roundtrip", false))
    print("autosave_written=", ok_w, " autosave_roundtrip=", ok_r)
    get_tree().quit(0 if (ok_w and ok_r) else 1)
