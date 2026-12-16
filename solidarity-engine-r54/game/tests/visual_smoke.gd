# visual_smoke.gd — Phase 2 CI visual smoke: renders the Spire bunk room through
# the full stack (sim ticks -> EventBus -> HUD projections + anim bridge), saves
# screenshots at scripted moments, and asserts the fight resolved VICTORY.
# Runs under Xvfb: real engine frames, real event-driven HUD.
extends Node

var shots: Array = []
var frames_waited := 0

func _ready() -> void:
    var room: Node = get_parent()               # the bunk-room scene node
    await _wait_frames(3)                       # HUD seed + first draw
    _shot("bunk_room_fight_start")
    for i in range(3):                           # first swings: windups, numbers, log
        room.drive()
        await _wait_frames(2)
    _shot("bunk_room_fight_mid")
    while int(room.get_meta("smoke_ticks", 0)) < 20 and room.get_node("HUD") != null:
        if not room.sim.director.in_combat:
            break
        room.drive()
        await _wait_frames(2)
    _shot("bunk_room_fight_end")
    # assertions: the sim ran, the fight resolved, the HUD saw it
    var ticks: int = int(room.get_meta("smoke_ticks", 0))
    var hud: Node = room.get_node("HUD")
    var ended := false
    for line in hud.log_lines:
        if String(line).contains("combat ended: VICTORY"):
            ended = true
    print("SMOKE ticks=", ticks, " log_lines=", hud.log_lines.size(), " victory=", ended)
    if ticks >= 5 and ended and not shots.is_empty():
        print("VISUAL SMOKE: PASS")
        get_tree().quit(0)
    else:
        print("VISUAL SMOKE: FAIL (ticks=", ticks, " ended=", ended, ")")
        get_tree().quit(1)

func _wait_frames(n: int) -> void:
    for i in range(n):
        await RenderingServer.frame_post_draw

func _shot(name: String) -> void:
    var img: Image = get_viewport().get_texture().get_image()
    var path := "res://../screenshots/%s.png" % name
    img.save_png(ProjectSettings.globalize_path(path))
    shots.append(name)
    print("SHOT: ", name, " ", img.get_size())
