# deck_shots.gd — Phase 4 screenshot harness: the deck walk + camera shots.
extends Node
func _ready() -> void:
    var room: Node = load("res://tests/spire_deck_room.tscn").instantiate()
    add_child(room)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    room.next_step()   # 1: bunk room follow
    await _frames(3)
    _shot("deck_bunk_follow")
    room.next_step()   # 2: corridor transition
    await _frames(3)
    _shot("deck_corridor_transition")
    room.next_step()   # 3: the dialogue two-shot with letterbox
    await _frames(3)
    _shot("deck_dialog_two_shot")
    room.next_step()   # 4: the CLOSE cut on speaker change
    await _frames(3)
    _shot("deck_dialog_close")
    room.next_step()   # 5: back to the bunk room (a second transition)
    await _frames(3)
    _shot("deck_bunk_return")
    room.next_step()   # 6: the cold open staging
    await _frames(3)
    _shot("deck_cold_open_frame")
    print("DECK SHOTS: done")
    get_tree().quit(0)

func _frames(n: int) -> void:
    for i in range(n):
        await RenderingServer.frame_post_draw

func _shot(name: String) -> void:
    var img: Image = get_viewport().get_texture().get_image()
    img.save_png(ProjectSettings.globalize_path("res://../screenshots/%s.png" % name))
    print("SHOT: ", name)
