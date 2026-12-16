# hub_shot.gd — the Esc-hub screenshot scene: the bunk-room fight PAUSED with
# the hub open (browse-only in combat, Save hidden — R21: not a tactical pause),
# the target frame, party bars, and the paused world behind.
extends Node
const RoomScript := preload("res://tests/spire_bunk_room.gd")

func _ready() -> void:
    var room: Node = RoomScript.new()
    add_child(room)
    await RenderingServer.frame_post_draw
    # drive a few ticks so the fight is mid-swing
    for i in range(3):
        room.drive()
    await RenderingServer.frame_post_draw
    # open the hub over the frozen fight (browse-only; NOT a tactical pause)
    var layer := CanvasLayer.new()
    layer.layer = 10
    room.add_child(layer)
    var hub: Control = load("res://src/presentation/menus/esc_hub.gd").new()
    hub.name = "EscHub"
    layer.add_child(hub)
    await RenderingServer.frame_post_draw     # one frame in-tree
    hub.open_hub(true, false)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var img: Image = get_viewport().get_texture().get_image()
    img.save_png(ProjectSettings.globalize_path("res://../screenshots/esc_hub_over_fight.png"))
    print("HUB SHOT saved ", img.get_size())
    get_tree().quit(0)
