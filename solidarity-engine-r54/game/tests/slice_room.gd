# slice_room.gd — the vertical slice, rendered (Ch16 §15; D-138)
# Cold open → creator (the bathroom mirror) → first planet → first autosave:
# every leg of the spine in one scene, screenshot-friendly, zero script
# errors. The sim legs are the machine's; the presentation is this scene's.
extends Node3D

const WS := preload("res://src/sim/world_services.gd")
const Deck := preload("res://src/data/spire_deck.gd")
const Mutiny := preload("res://src/data/conv_mutiny_cold_open.gd")
const CamService := preload("res://src/presentation/camera/camera_service.gd")
const AudioService := preload("res://src/presentation/audio/audio_service.gd")
const Chargen := preload("res://src/sim/chargen_service.gd")
const Credits := preload("res://src/sim/credits_service.gd")
const Manifest := preload("res://src/data/pack_manifest.gd")
const HudRoot := preload("res://src/presentation/hud/hud_root.gd")
const PartyBars := preload("res://src/presentation/hud/party_bars.gd")
const Balloon := preload("res://src/presentation/dialogue/dialogue_balloon.gd")
const TLK := preload("res://src/presentation/tlk_store.gd")
const CamHost := preload("res://src/presentation/camera/camera_host.gd")

var sim: Sim
var db: Node
var ws: RefCounted
var hud: CanvasLayer
var cam_service: RefCounted
var audio: RefCounted
var chargen: RefCounted
var credits: RefCounted
var cam: Camera3D
var cam_host: Node                # the rendered rig (r41: PCam per D-98 layer)
var balloon: Control              # r42: the real choice-list balloon (D-62)

# the UI panels (built as drawing widgets, the balloon discipline)
var mirror_panel: Control        # the creator page
var convo_panel: Control          # the conversation screen (the balloon)
var vo_indicator: Control         # the VO/TTS badge
var pacing_bar: Control          # FB-DLG-04 pacing meter
var letterbox: Control
var step_i: int = 0

class PanelDraw:
    extends Control
    var bg := Color(0.08, 0.09, 0.12, 0.92)
    var border := Color(0.75, 0.55, 0.2)
    func _notification(what: int) -> void:
        if what == Control.NOTIFICATION_DRAW:
            var s := size
            draw_rect(Rect2(Vector2(0, 0), s), bg)
            draw_rect(Rect2(Vector2(0, 0), Vector2(s.x, 2)), border)
            draw_rect(Rect2(Vector2(0, s.y - 2), Vector2(s.x, 2)), border)
            draw_rect(Rect2(Vector2(0, 0), Vector2(2, s.y)), border)
            draw_rect(Rect2(Vector2(s.x - 2, 0), Vector2(2, s.y)), border)

class TextDraw:
    extends Control
    var lines: Array = []        # [{text, color, size}]
    var font: Font
    func _init() -> void:
        font = ThemeDB.fallback_font
    func _notification(what: int) -> void:
        if what == Control.NOTIFICATION_DRAW and font != null:
            var y := 14.0
            for l in lines:
                var fsize: int = int(l.get("size", 20))
                font.draw_string(get_canvas_item(), Vector2(18, y),
                    String(l.get("text", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, fsize,
                    Color(l.get("color", Color(0.92, 0.92, 0.95))))
                y += fsize + 10

class PacingBar:
    extends Control
    var frac := 0.0
    func _notification(what: int) -> void:
        if what == Control.NOTIFICATION_DRAW:
            var s := size
            draw_rect(Rect2(Vector2(0, 0), s), Color(0.1, 0.1, 0.14))
            draw_rect(Rect2(Vector2(2, 2), Vector2((s.x - 4) * frac, s.y - 4)),
                Color(0.35, 0.75, 0.45))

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
    cam_service = CamService.new()
    audio = AudioService.new()
    chargen = Chargen.new()
    credits = Credits.new()
    credits.bind_ledger(Manifest.PACKS[0]["ledger"])
    # r42: the rendered camera is the Phantom Camera rig — the host owns
    # the Camera3D + one PCam per D-98 layer (PC's priority IS the stack)
    cam_host = CamHost.new(cam_service)
    add_child(cam_host)
    cam_host.setup()
    cam = cam_host.camera
    # the audio service wires its content: the mutiny bed, cues, VO lines
    audio.register_state_map("spire.bunk_room", {"explore": "music.spire_beds",
        "combat": "music.spire_combat", "ambience": "amb.spire_hull_hum"})
    audio.register_cue("combat_started", {"family": "weapon_draw", "sfx_id": "sfx.draw.sparker"})
    audio.register_cue("telegraph_started", {"family": "telegraph", "sfx_id": "sfx.windup_hum"})
    audio.register_line("cold_open_line_1", {"text": "They're gone. The whole bridge crew — gone.", "speaker": "npc.crew"})
    audio.register_line("cold_open_line_2", {"text": "So who's giving the orders now?", "speaker": "npc.crew"})
    hud = HudRoot.new()
    hud.name = "HUD"
    add_child(hud)
    var bars := PartyBars.new()
    bars.name = "PartyBars"
    bars.size = Vector2(300, 220)
    bars.hud = hud
    hud.add_child(bars)
    hud.seed_actor("actor.player", "The Captain", player.vp, player.max_vp,
        player.battery.segments, player.stance, true, player.level)
    # the panels
    letterbox = _letterbox_widget()
    add_child(letterbox)
    letterbox.visible = false
    # load the bunk room (the cold open happens here)
    ws.world.transition_to(sim, ws, "spire.bunk_room", "entry_from_corridor")
    _build_room_geometry("spire.bunk_room")
    # the mirror geometry (the creator's anchor — a lit panel on the wall)
    _build_mirror()

func _letterbox_widget() -> Control:
    var c := PanelDraw.new()
    c.set_anchors_preset(Control.PRESET_FULL_RECT)
    c.bg = Color(0, 0, 0, 1)
    c.border = Color(0, 0, 0, 0)
    return c

func _build_room_geometry(_area_id: String) -> void:
    var floor_m := MeshInstance3D.new()
    var fm := BoxMesh.new()
    fm.size = Vector3(12, 0.2, 12)
    floor_m.mesh = fm
    var fmat := StandardMaterial3D.new()
    fmat.albedo_color = Color(0.17, 0.16, 0.15)
    floor_m.material_override = fmat
    floor_m.position = Vector3(0, -0.1, 0)
    add_child(floor_m)
    for wz in [-6.0, 6.0]:
        var wall := MeshInstance3D.new()
        var wm := BoxMesh.new()
        wm.size = Vector3(12, 3.2, 0.4)
        wall.mesh = wm
        var wmat := StandardMaterial3D.new()
        wmat.albedo_color = Color(0.2, 0.21, 0.25)
        wall.material_override = wmat
        wall.position = Vector3(0, 1.6, wz)
        add_child(wall)
    var sun := DirectionalLight3D.new()
    sun.rotation = Vector3(-0.7, 0.4, 0)
    sun.light_energy = 1.1
    add_child(sun)

func _build_mirror() -> void:
    # the bathroom mirror: an emissive panel on the north wall — the
    # creator's anchor, camera stares at it (CHAR_GEN holds one fixed
    # mirror framing; the creator controls rotate the CHARACTER, not the
    # camera — AC-11.10)
    var m := MeshInstance3D.new()
    var mm := BoxMesh.new()
    mm.size = Vector3(1.8, 2.4, 0.15)
    m.mesh = mm
    var mmat := StandardMaterial3D.new()
    mmat.albedo_color = Color(0.55, 0.6, 0.7)
    mmat.emission_enabled = true
    mmat.emission = Color(0.5, 0.6, 0.75)
    mmat.emission_energy_multiplier = 1.4
    m.material_override = mmat
    m.position = Vector3(0, 1.5, -5.7)
    add_child(m)

# ---- the slice legs (the scripted session) ----
func next_step() -> void:
    step_i += 1
    match step_i:
        1:
            _leg_cold_open()
        2:
            _leg_mirror_confirm()
        3:
            _leg_conversation()
        4:
            _leg_combat()
        5:
            _leg_autosave()

func _leg_cold_open() -> void:
    # the spine: letterbox on, the cold open's lines land through the voice
    # pipeline (TTS floor — zero VO commissioned), the camera framed wide
    letterbox.visible = true
    letterbox.set_anchors_preset(Control.PRESET_FULL_RECT)
    var lines: Array = [
        audio.speak_line("cold_open_line_1"),
        audio.speak_line("cold_open_line_2"),
    ]
    for l in lines:
        # line_shown fires the ducking (the bus, never the lens) and the
        # pacing law reads the ACTUAL duration when audio is the source
        audio.on_voice_activity("line_shown")
        set_meta("cold_open_" + String(l.get("line_key", "")), audio.pace_duration(String(l.get("line_key", ""))))
    set_meta("cold_open_done", true)
    cam.position = Vector3(3.2, 1.9, 4.6)
    cam.look_at(Vector3(0, 1.5, -2))
    # credits: the area's music bed earns its lower third (first encounter)
    credits.on_event("area_loaded", {"area": "spire.bunk_room"}, 0.0)
    credits.on_event("cue_played", {"sfx_id": "music.spire_beds"}, 0.0)
    credits.tick(0.0)      # start the lower third
    credits.tick(3.5)      # min display honored → seen
    set_meta("credit_fired", credits.events.size() > 0)

func _leg_mirror_confirm() -> void:
    # D-70 rev 2: the cold open resolved FIRST (step 1's flags); now the
    # mirror. 30 points spent under D-46's ladder, name, appearance,
    # difficulty — then confirm EXACTLY ONCE.
    var c: RefCounted = chargen
    # spend EXACTLY 30 under the escalating ladder (D-46: 1/pt to 14,
    # 2/pt 15-16): PHYSICAL 16=10, NATURAL 15=8, SPATIAL 14=6, LOGICAL
    # 12=4, INTRAPERSONAL 9=1, MUSICAL 9=1 → 30
    c.buy("PHYSICAL", 16)      # 10
    c.buy("NATURAL", 15)       # 8
    c.buy("SPATIAL", 14)       # 6
    c.buy("LOGICAL", 12)       # 4
    c.buy("INTRAPERSONAL", 9)  # 1
    c.buy("MUSICAL", 9)        # 1
    c.name = "Vess"
    c.appearance = "appearance.torchline"
    c.difficulty = "STANDARD"
    var r: Dictionary = c.confirm()
    set_meta("mirror_confirmed", bool(r.get("ok", false)))
    set_meta("mirror_spent", c.spent)
    # the creator's mirror framing: camera FIXED on the mirror (one
    # framing, controls rotate the character)
    cam.position = Vector3(0, 1.6, -3.6)
    cam.look_at(Vector3(0, 1.5, -5.7))
    # the creator panel draws over the world
    _show_mirror_panel()
    # confirm is one-way: a second confirm must refuse
    var r2: Dictionary = c.confirm()
    set_meta("mirror_double_refused", not bool(r2.get("ok", true)))

func _show_mirror_panel() -> void:
    mirror_panel = PanelDraw.new()
    mirror_panel.position = Vector2(1180, 120)
    mirror_panel.size = Vector2(660, 620)
    add_child(mirror_panel)
    var t := TextDraw.new()
    t.position = Vector2(1204, 156)
    t.size = Vector2(612, 560)
    t.lines = [
        {"text": "THE MIRROR", "color": Color(0.95, 0.8, 0.4), "size": 30},
        {"text": "Who steps onto the deck?", "color": Color(0.85, 0.86, 0.9), "size": 22},
        {"text": "Name: Vess", "color": Color(0.8, 0.85, 0.95), "size": 20},
        {"text": "Point buy: 30/30 spent", "color": Color(0.55, 0.9, 0.6), "size": 20},
        {"text": "PHYSICAL 16  (10 pts)", "color": Color(0.8, 0.85, 0.95), "size": 18},
        {"text": "NATURAL  15  (8 pts)", "color": Color(0.8, 0.85, 0.95), "size": 18},
        {"text": "SPATIAL  14  (6 pts)", "color": Color(0.8, 0.85, 0.95), "size": 18},
        {"text": "LOGICAL  12  (4 pts)", "color": Color(0.8, 0.85, 0.95), "size": 18},
        {"text": "Difficulty: STANDARD", "color": Color(0.8, 0.85, 0.95), "size": 20},
        {"text": "Derived VP: %d" % chargen.derived_vp_preview(), "color": Color(0.5, 0.8, 0.95), "size": 20},
        {"text": "[ CONFIRM ]", "color": Color(0.95, 0.8, 0.4), "size": 24},
    ]
    mirror_panel.add_child(t)

func _leg_conversation() -> void:
    # the conversation screen's final form: the mutiny balloon with numbered
    # full-sentence options, speaker + subtitle, the pacing bar at
    # FB-DLG-04, and the VO indicator badge (TTS floor active — zero VO
    # commissioned but the pipeline shows its source)
    mirror_panel.visible = false
    # through the injected store (script-mode safe; ws.bind wired it to the
    # autoload). Store-only reset: the ENUMS are authoring declarations
    # (D-64 rev 3 — ws.bind declared them), not session state; restoring an
    # empty enums dict used to wipe them and the mutiny token then refused
    # silently (push_error, no crash — the conversation leg limped on)
    if sim.choice_memory != null:
        var enums_kept: Dictionary = sim.choice_memory.dump().get("enums", {})
        sim.choice_memory.restore({"store": {}, "enums": enums_kept})
    var start_evs: Array = ws.route(sim, {"kind": "start_dialogue",
        "convo": Mutiny.CONVO, "npc": "npc.crew"})
    audio.on_voice_activity("line_shown")
    # r42: the real balloon (D-62) — TLK-resolved subtitle, numbered
    # full-sentence options, gates dimmed with the requirement visible;
    # the pacing meter rides FB-DLG-02, confirm routes INTENTS
    balloon = Balloon.new(TLK.new())
    balloon.name = "DialogueBalloon"
    balloon.position = Vector2(160, 640)
    balloon.size = Vector2(1600, 400)
    add_child(balloon)
    balloon.open(ws, sim, start_evs)
    # the VO/TTS badge (the pipeline's source, visible — the old panel's
    # badge, kept: zero VO commissioned, the floor shows its source)
    vo_indicator = PanelDraw.new()
    vo_indicator.position = Vector2(1540, 668)
    vo_indicator.size = Vector2(190, 56)
    vo_indicator.bg = Color(0.1, 0.16, 0.12, 0.95)
    vo_indicator.border = Color(0.35, 0.75, 0.45)
    add_child(vo_indicator)
    var vt := TextDraw.new()
    vt.position = Vector2(1558, 676)
    vt.size = Vector2(160, 40)
    vt.lines = [{"text": "TTS ▮▮", "color": Color(0.55, 0.9, 0.65), "size": 18}]
    vo_indicator.add_child(vt)
    set_meta("convo_options_count", balloon.options.size())
    set_meta("convo_balloon_resolved", balloon.subtitle.get("text", "") != "")
    convo_panel = balloon
    # the dialogue camera: the BOTH two-shot through the D-98 stack —
    # DIALOG's PCam takes the frame (priority 4), framed by the service
    letterbox.visible = true
    cam_service.dialog_active = true
    cam_host.apply_owner(cam_service.resolve_owner_layer())
    var both: Dictionary = cam_service.dialog_shot("BOTH", "npc.crew",
        {"npc.crew": Vector3(1.2, 1.5, 0.6), "leader": Vector3(0.8, 1.5, 1.8)})
    cam_host.apply_dialog_shot(both)
    set_meta("convo_camera_layer", cam_host.active_layer())

func _leg_combat() -> void:
    # conversation ends, the corridor fight: cues fire on events, music
    # crossfades to combat within FB-AUD-01, the balloon clears
    # r42: the choice routes through the balloon's INTENT path (the
    # valve discipline — the events stream back the same as ever)
    balloon.select(1)
    cam_service.dialog_active = false
    cam_host.apply_owner(cam_service.resolve_owner_layer())
    set_meta("convo_completed", not sim.dialogue_bridge().active)
    convo_panel.visible = false
    vo_indicator.visible = false
    letterbox.visible = false
    audio.on_combat_started()
    audio.on_combat_ended()
    # the release ramp advances on the service's clock (FB-AUD-04) — the
    # harness models the passage before reading it, same as credits.tick
    # (a duck read without ticks measures nothing)
    for i in range(30):
        audio.tick(0.1)           # 3 s > the 0.8 s recovery ramp
    set_meta("music_state_after", audio.music_state)
    set_meta("duck_released", audio.mixer_state()["ducked"]["Music"] >= 0.99)
    # the credits: the creature model earns its lower third (first spawn)
    credits.on_event("spawn_hostile", {"creature": "cre.boarder_raider"}, 1.0)
    credits.tick(1.0 + 3.5)
    set_meta("creature_credit_fired", credits.events.size() >= 1)

func _leg_autosave() -> void:
    # the first autosave: first_planet_auto.json — the slice's ratchet.
    # Phase 7: written THROUGH SaveService (Ch13 §3's envelope —
    # format_version + payload_sha256 + meta + payload — atomic .tmp rename);
    # the bare section dump was a fixture-only shortcut the lint gate now
    # refuses (golden saves must load through the migration chain)
    var payload: Dictionary = ws.dump()
    payload["chargen"] = chargen.dump()
    payload["credits"] = credits.dump()
    payload["sim"] = sim.dump()
    var SaveSvc: GDScript = load("res://autoload/save_service.gd")
    var svc: Node = SaveSvc.new()
    var path := "res://../saves/first_planet_auto.json"
    DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://../saves"))
    var r: Dictionary = svc.save_to_file_checked(sim, {"save_id": "slice_first_planet",
        "kind": "AUTO", "trigger": "cutscene_terminator", "slot": "auto_1"}, path)
    # the payload sections ride inside the envelope; patch them in by a
    # direct re-dump (save_to_file_checked wraps sim.dump() — the world
    # services sections merge through the same writer)
    if bool(r.get("ok", false)):
        var doc: Dictionary = r["doc"]
        doc["payload"].merge(payload, true)
        var payload_str := JSON.stringify(svc._normalize(doc["payload"]), "    ", false)
        doc["payload_sha256"] = svc._sha256(payload_str)
        var f := FileAccess.open(path, FileAccess.WRITE)
        f.store_string(JSON.stringify(doc, "    ", false))
        f.close()
    var check := FileAccess.file_exists(path)
    set_meta("autosave_written", check and bool(r.get("ok", false)))
    # the round-trip: load it back through the chain, verify the envelope
    var lr: Dictionary = svc.load_from_file(path)
    set_meta("autosave_roundtrip", bool(lr.get("ok", false))
        and lr["doc"]["payload"].has("sim"))
