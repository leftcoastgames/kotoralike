# spire_deck_room.gd — Phase 4's rendered scene: the deck + the camera rig.
# Three connected areas (bunk → corridor → armory) with real door
# transitions, the camera_service driving a real Camera3D through the D-98
# stack, a dialogue two-shot with letterbox (the DIALOG layer), and the cold
# open's letterboxed staging. The scripted session walks the deck and the
# camera shots; the harness captures each phase.
extends Node3D

const WS := preload("res://src/sim/world_services.gd")
const Deck := preload("res://src/data/spire_deck.gd")
const CamService := preload("res://src/presentation/camera/camera_service.gd")
const HudRoot := preload("res://src/presentation/hud/hud_root.gd")
const PartyBars := preload("res://src/presentation/hud/party_bars.gd")
const CombatLog := preload("res://src/presentation/hud/combat_log.gd")
const Mutiny := preload("res://src/data/conv_mutiny_cold_open.gd")

var sim: Sim
var db: Node
var ws: RefCounted
var hud: CanvasLayer
var cam_service: RefCounted
var cam: Camera3D
var areas_built: Dictionary = {}     # area_id -> Node3D (geometry per area)
var letterbox: Control

class LetterboxOverlay:
    extends Control
    var on := false
    func _notification(what: int) -> void:
        if what == Control.NOTIFICATION_DRAW and on:
            var s := size
            draw_rect(Rect2(Vector2(0, 0), Vector2(s.x, s.y * 0.1)), Color(0, 0, 0, 1))
            draw_rect(Rect2(Vector2(0, s.y * 0.9), Vector2(s.x, s.y * 0.1)), Color(0, 0, 0, 1))
    func _process(_d: float) -> void:
        queue_redraw()      # redraw unconditionally: turning OFF must clear too

# --- the deck-geometry builder (engine-generated, D-137) ---
func _build_area(area_id: String) -> Node3D:
    var root := Node3D.new()
    root.name = area_id
    var floor_m := MeshInstance3D.new()
    var fm := BoxMesh.new()
    fm.size = Vector3(12, 0.2, 12)
    floor_m.mesh = fm
    var fmat := StandardMaterial3D.new()
    # each area reads differently: bunk = warm grey, corridor = dark blue,
    # armory = steel (the camera styles' visual complement)
    var tints := {"spire.bunk_room": Color(0.17, 0.16, 0.15),
                  "spire.corridor": Color(0.12, 0.14, 0.2),
                  "spire.armory": Color(0.18, 0.19, 0.22)}
    fmat.albedo_color = tints.get(area_id, Color(0.16, 0.17, 0.2))
    floor_m.material_override = fmat
    floor_m.position = Vector3(0, -0.1, 0)
    root.add_child(floor_m)
    # walls (four low bands) + area props
    for wz in [-6.0, 6.0]:
        for axis in ["x", "z"]:
            var wall := MeshInstance3D.new()
            var wm := BoxMesh.new()
            if axis == "z":
                wm.size = Vector3(12, 3.2, 0.4)
                wall.position = Vector3(0, 1.6, wz)
            else:
                wm.size = Vector3(0.4, 3.2, 12)
                wall.position = Vector3(wz, 1.6, 0)
            wall.mesh = wm
            var wmat := StandardMaterial3D.new()
            wmat.albedo_color = Color(0.2, 0.21, 0.25)
            wall.material_override = wmat
            root.add_child(wall)
    # the north door (the transition): amber-lit frame
    var door := MeshInstance3D.new()
    var dm := BoxMesh.new()
    dm.size = Vector3(2.4, 3.0, 0.35)
    door.mesh = dm
    var dmat := StandardMaterial3D.new()
    dmat.albedo_color = Color(0.1, 0.12, 0.16)
    dmat.emission_enabled = true
    dmat.emission = Color(0.75, 0.55, 0.2)
    dmat.emission_energy_multiplier = 1.2
    door.material_override = dmat
    door.position = Vector3(0, 1.5, -5.9)
    root.add_child(door)
    # props per area
    if area_id == "spire.bunk_room":
        for i in range(3):
            for side in [-1, 1]:
                var bunk := MeshInstance3D.new()
                var bm := BoxMesh.new()
                bm.size = Vector3(2.0, 0.5, 1.0)
                bunk.mesh = bm
                var mat := StandardMaterial3D.new()
                mat.albedo_color = Color(0.25, 0.28, 0.34)
                bunk.material_override = mat
                bunk.position = Vector3(-4.0 + i * 2.2, 0.25, side * 4.5)
                root.add_child(bunk)
    elif area_id == "spire.armory":
        for lx in [-3.0, 3.0]:
            var rack := MeshInstance3D.new()
            var rm := BoxMesh.new()
            rm.size = Vector3(1.0, 2.2, 0.6)
            rack.mesh = rm
            var mat := StandardMaterial3D.new()
            mat.albedo_color = Color(0.28, 0.3, 0.36)
            rack.material_override = mat
            rack.position = Vector3(lx, 1.1, 4.8)
            root.add_child(rack)
    var sun := DirectionalLight3D.new()
    sun.rotation = Vector3(-0.7, 0.4, 0)
    sun.light_energy = 1.1
    root.add_child(sun)
    return root

func _ready() -> void:
    var db_script: GDScript = load("res://autoload/data_db.gd")
    db = db_script.new()
    db._ready()
    sim = Sim.new(20261123, db)
    var player := SimActor.new()
    player.id = &"actor.player"
    player.display = "The Captain"
    player.faction = &"party"
    player.is_leader_flag = true
    player.stats = {"PHYSICAL": 14, "SPATIAL": 12, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
                    "LOGICAL": 13, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
    player.learned = []
    player.weapon_id = &"item.torchsword"
    player.init_vitality()
    sim.add_actor(player)
    ws = WS.new()
    ws.bind(sim, db)
    # the camera rig: the pure service + the real Camera3D host
    cam_service = CamService.new()
    cam = Camera3D.new()
    add_child(cam)
    # the HUD (party bars persist across the deck)
    hud = HudRoot.new()
    hud.name = "HUD"
    add_child(hud)
    for w in [_bars()]:
        w.hud = hud
        hud.add_child(w)
    hud.seed_actor("actor.player", "The Captain", player.vp, player.max_vp,
        player.battery.segments, player.stance, true, player.level)
    # the letterbox overlay (the DIALOG/CUTSCENE cinematic bars, eased in
    # the presentation; the camera service owns the flag)
    letterbox = LetterboxOverlay.new()
    letterbox.set_anchors_preset(Control.PRESET_TOP_LEFT)
    letterbox.offset_right = 1920.0
    letterbox.offset_bottom = 1080.0
    add_child(letterbox)
    # load the first area
    ws.world.transition_to(sim, ws, "spire.bunk_room", "entry_from_corridor")
    _show_area("spire.bunk_room")
    print("DECK ready: children=", get_child_count(), " cam=", cam != null, " current=", cam.is_current() if cam != null else false)

func _show_area(area_id: String) -> void:
    # Node names sanitize dots to underscores — visibility is keyed by the
    # areas_built dict (never by node name)
    if not areas_built.has(area_id):
        var built := _build_area(area_id)
        areas_built[area_id] = built
        add_child(built)
    for id in areas_built:
        areas_built[id].visible = id == area_id

func _bars() -> Control:
    var w := PartyBars.new()
    w.name = "PartyBars"
    w.size = Vector2(300, 220)
    return w

# ---- the scripted session ----
func next_step() -> void:
    set_meta("session_step", int(get_meta("session_step", 0)) + 1)
    match int(get_meta("session_step")):
        1:
            _shot_deck("bunk_room_follow")
        2:
            _transition("bulkhead_to_corridor", "spire.corridor", "corridor_follow")
        3:
            _dialog_two_shot()
        4:
            _dialog_closer_shot()
        5:
            _end_dialog_and_transition("door_to_bunk", "spire.bunk_room", "back_in_bunk")
        6:
            _cold_open_frame()

func _shot_deck(name: String) -> void:
    # the FOLLOW layer: the camera behind the leader with the area style
    cam_service.apply_area_style(Deck.CAMERA_STYLES["style.bunk_indoor"])
    _apply_follow(true, name)

func _apply_follow(moving: bool, _name: String) -> void:
    var leader: SimActor = sim.actors[0]
    var t: Dictionary = cam_service.follow_target(leader.position, moving, 0.016)
    cam.position = t["camera_position"]
    cam.look_at(t["look_at"])

func _end_dialog_and_transition(door_id: String, area_id: String, shot_name: String) -> void:
    # dialog exit: letterbox off (rides BOTH edges, Ch5 §10), then the door
    _end_dialog()
    _transition(door_id, area_id, shot_name)

func _end_dialog() -> void:
    if sim.dialogue_active:
        sim.dialogue_bridge().dialog_advance(sim, 0)     # take an option; the closer ends it
    cam_service.dialog_active = false
    cam_service.game_state = "EXPLORATION"
    cam_service.set_letterbox(false)
    letterbox.on = false
    _apply_follow(true, "after_dialog")

func _transition(door_id: String, area_id: String, shot_name: String) -> void:
    # the D-80 contract, visible: the new area's geometry swaps in, the
    # camera re-places at the entry point (a load is a cut by definition)
    var leader: SimActor = sim.actors[0]
    ws.route(sim, {"kind": "use_door", "door": door_id})
    _show_area(area_id)
    cam_service.apply_area_style(Deck.CAMERA_STYLES[ws.world.current_area_style_ref()])
    set_meta(shot_name, true)

func _dialog_two_shot() -> void:
    # the DIALOG layer: the mutiny conversation, BOTH family (the side-on
    # two-shot), letterbox on at entry (Ch5 §10's contract)
    ChoiceMemory.restore({"store": {}, "enums": {}})
    ws.route(sim, {"kind": "start_dialogue", "convo": Mutiny.CONVO, "npc": "npc.crew"})
    cam_service.dialog_active = true
    cam_service.game_state = "DIALOG"
    var participants := {"leader": sim.actors[0].position + Vector3(0, 0, -1.2),
                         "npc": sim.actors[0].position + Vector3(1.8, 0, 0.4),
                         "npc.crew": sim.actors[0].position + Vector3(1.8, 0, 0.4)}
    var shot: Dictionary = cam_service.dialog_shot("BOTH", "npc.crew", participants)
    cam_service.set_letterbox(true)
    letterbox.on = true
    set_meta("dialog_shot", shot)
    set_meta("participants", participants)
    _apply_dialog_cam(shot, participants)

func _apply_dialog_cam(shot: Dictionary, participants: Dictionary) -> void:
    # BOTH: side-on two-shot — camera lateral of the pair's midpoint
    var anchor: Vector3 = shot["anchor"]
    var lateral: float = shot.get("lateral", 3.0)
    cam.position = anchor + Vector3(0, 1.6, 0) + Vector3(lateral * 0.6, 0.4, lateral * 0.35)
    cam.look_at(anchor + Vector3(0, 1.5, 0))

func _dialog_closer_shot() -> void:
    # speaker change → CLOSE, hard cut (FB-CAM-08): over-the-shoulder
    letterbox.on = true
    var participants: Dictionary = get_meta_or_null("participants")
    if participants == null:
        participants = {"npc.crew": sim.actors[0].position + Vector3(1.8, 0, 0.4)}
    var shot: Dictionary = cam_service.dialog_shot("CLOSE", "npc.crew", participants)
    set_meta("dialog_shot", shot)
    var anchor: Vector3 = shot["anchor"]
    var off: Vector3 = shot["eye_offset"]
    cam.position = anchor + Vector3(-off.x * 1.5, 1.6, 2.2)
    cam.look_at(anchor + Vector3(0, 1.5, 0))

func _cold_open_frame() -> void:
    # the cold open's final staging: letterbox on, the crew at knifepoint
    cam_service.set_letterbox(true)
    letterbox.on = true
    cam.position = Vector3(3.2, 1.9, 4.6)
    cam.look_at(Vector3(0, 1.4, 0))

func get_meta_or_null(key: String) -> Variant:
    if has_meta(key):
        return get_meta(key)
    return null
