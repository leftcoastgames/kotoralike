# slice_shots.gd — the vertical slice's screenshot harness (five legs).
extends Node
func _ready() -> void:
    var room: Node = load("res://tests/slice_room.tscn").instantiate()
    add_child(room)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var names := ["slice_cold_open", "slice_mirror", "slice_conversation", "slice_combat", "slice_autosave"]
    for i in range(5):
        room.next_step()
        await _frames(3)
        _shot(names[i])
    print("SLICE SHOTS: done")
    # report the legs' outcomes for the record
    for k in ["cold_open_done", "mirror_confirmed", "mirror_spent", "mirror_double_refused",
              "credit_fired", "music_state_after", "duck_released", "creature_credit_fired",
              "autosave_written", "autosave_roundtrip"]:
        print("LEG ", k, "=", room.get_meta(k, null))
    get_tree().quit(0)

func _frames(n: int) -> void:
    for i in range(n):
        await RenderingServer.frame_post_draw

func _shot(name: String) -> void:
    var img: Image = get_viewport().get_texture().get_image()
    img.save_png(ProjectSettings.globalize_path("res://../screenshots/%s.png" % name))
    print("SHOT: ", name)
