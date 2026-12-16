# interact_shots.gd — Phase 3 screenshot harness: drives the scripted session
# through the interactive-systems room and captures each feature.
extends Node
func _ready() -> void:
    var room: Node = load("res://tests/spire_interact_room.tscn").instantiate()
    add_child(room)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    # 1) the mutiny conversation opens
    room.next_step()
    await _frames(3)
    _shot("mutiny_dialog_open")
    # 2) pick the Loyalist line -> the closer line shows
    room.next_step()
    await _frames(3)
    _shot("mutiny_closer_line")
    # 3) the prompt ring at the bulkhead (requirement visible)
    room.next_step()
    await _frames(3)
    _shot("bulkhead_prompt_locked")
    # 4) the gate check: rejected, requirement shown
    room.next_step()
    await _frames(3)
    _shot("bulkhead_gate_rejected")
    # 5) loot the locker
    room.next_step()
    await _frames(3)
    _shot("locker_loot")
    # 6) the inventory + equip panel
    room.next_step()
    await _frames(3)
    _shot("inventory_panel")
    print("INTERACT SHOTS: done")
    get_tree().quit(0)

func _frames(n: int) -> void:
    for i in range(n):
        await RenderingServer.frame_post_draw

func _shot(name: String) -> void:
    var img: Image = get_viewport().get_texture().get_image()
    img.save_png(ProjectSettings.globalize_path("res://../screenshots/%s.png" % name))
    print("SHOT: ", name)
