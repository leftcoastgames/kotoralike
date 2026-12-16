# spire_interact_room.gd — Phase 3's rendered scene: the interactive systems.
# The bunk room with the mutiny conversation (the balloon), the interaction
# prompt ring, the locked bulkhead (gate requirement visible), the lockers
# (loot + inventory panel), and the HUD from Phase 2. Drives a scripted
# session: talk -> prompt -> gate-check -> loot -> inventory — the golden
# session's first half, visible.
extends Node3D

const WorldScene := preload("res://src/presentation/world_scene.gd")
const HudRoot := preload("res://src/presentation/hud/hud_root.gd")
const PartyBars := preload("res://src/presentation/hud/party_bars.gd")
const TargetFrame := preload("res://src/presentation/hud/target_frame.gd")
const CombatLog := preload("res://src/presentation/hud/combat_log.gd")
const WS := preload("res://src/sim/world_services.gd")
const _Mutiny := preload("res://src/data/conv_mutiny_cold_open.gd")

var sim: Sim
var db: Node
var ws: RefCounted
var hud: CanvasLayer
var world: Node3D
const RealBalloon := preload("res://src/presentation/dialogue/dialogue_balloon.gd")
const TLK := preload("res://src/presentation/tlk_store.gd")
var session_step := 0
var shots: Array = []

# --- presentation widgets (draw with the same discipline as the HUD) ---
class PromptRing:
    extends Control
    var prompt := ""
    var requirement := ""
    var visible_flag := false
    func _notification(what: int) -> void:
        if what == Control.NOTIFICATION_DRAW and visible_flag:
            var font := ThemeDB.fallback_font
            var pos := Vector2(size.x * 0.5 - 120.0, size.y - 120.0)
            draw_rect(Rect2(pos, Vector2(240, 42)), Color(0.05, 0.06, 0.09, 0.92))
            draw_rect(Rect2(pos, Vector2(240, 42)), Color(0.35, 1.0, 0.55), false, 1.5)
            var txt := "[R] " + prompt
            draw_string(font, pos + Vector2(12, 27), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14,
                Color(0.9, 0.95, 0.9))
            if requirement != "":
                draw_string(font, pos + Vector2(252, 27), requirement,
                    HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.85, 0.55, 0.3))
    func _process(_d: float) -> void:
        if visible_flag:
            queue_redraw()

class InventoryPanel:
    extends Control
    var records: Array = []       # [{item, count}]
    var slots: Dictionary = {}    # slot -> item
    var visible_flag := false
    var title := "INVENTORY"
    func _notification(what: int) -> void:
        if what == Control.NOTIFICATION_DRAW and visible_flag:
            _draw_panel()
    func _draw_panel() -> void:
        var font := ThemeDB.fallback_font
        var size_v := Vector2(560, 420)
        var pos := Vector2(size.x - size_v.x - 24.0, 120.0)
        draw_rect(Rect2(pos, size_v), Color(0.07, 0.08, 0.11, 0.97))
        draw_rect(Rect2(pos, size_v), Color(0.5, 0.52, 0.6), false, 2.0)
        draw_string(font, pos + Vector2(16, 26), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16,
            Color(0.95, 0.9, 0.6))
        draw_line(pos + Vector2(14, 36), pos + Vector2(size_v.x - 14, 36), Color(0.4, 0.42, 0.5), 1.0)
        # the 9-slot equip column (left) — filled slots show the item
        var slot_names := ["R-WEAPON", "L-WEAPON", "HEAD", "BODY", "HANDS",
                           "L-ARM", "R-ARM", "IMPLANT", "BELT"]
        var y := 56.0
        for s in slot_names:
            var filled: bool = slots.has(s.to_lower())
            var r := Rect2(pos + Vector2(16, y), Vector2(150, 26))
            draw_rect(r, Color(0.12, 0.13, 0.17, 0.9) if filled else Color(0.08, 0.09, 0.12, 0.6))
            draw_rect(r, Color(0.75, 0.7, 0.3) if filled else Color(0.35, 0.37, 0.42), false, 1.0)
            draw_string(font, r.position + Vector2(8, 18), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
                Color(0.6, 0.65, 0.7))
            if filled:
                draw_string(font, r.position + Vector2(60, 18),
                    String(slots[s.to_lower()]).replace("item.", ""),
                    HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.95, 0.92, 0.75))
            y += 32.0
        # the record list (right)
        y = 56.0
        for rec in records:
            var label := "%s x%d" % [String(rec["item"]).replace("item.", ""), int(rec["count"])]
            draw_string(font, pos + Vector2(200, y + 18), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12,
                Color(0.85, 0.87, 0.9))
            y += 24.0
        if records.is_empty():
            draw_string(font, pos + Vector2(200, 74), "(empty)",
                HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.5, 0.52, 0.55))
    func _process(_d: float) -> void:
        if visible_flag:
            queue_redraw()

var balloon: Control
var prompt_ring: PromptRing
var inv_panel: InventoryPanel

func _ready() -> void:
    _build_room()
    # the sim + Phase 3 services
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
    # the HUD (Phase 2 spine, party bars + log)
    hud = HudRoot.new()
    hud.name = "HUD"
    add_child(hud)
    for w in [_bars(), _log()]:
        if w.name != "CombatLog":
            w.hud = hud
        hud.add_child(w)
    hud.seed_actor("actor.player", "The Captain", player.vp, player.max_vp,
        player.battery.segments, player.stance, true, player.level)
    # the world + capsules
    world = WorldScene.new()
    add_child(world)
    world.bind_sim(sim, hud)
    # the Phase 3 widgets (one CanvasLayer above the HUD)
    var layer := CanvasLayer.new()
    layer.layer = 5
    add_child(layer)
    # r42: the REAL choice-list balloon (D-62) — TLK-resolved, gated
    # options dimmed with the requirement, intents-only routing
    var rb: Control = RealBalloon.new(TLK.new())
    rb.position = Vector2(260, 620)
    rb.size = Vector2(1400, 380)
    for w in [rb, PromptRing.new(), InventoryPanel.new()]:
        w.set_anchors_preset(Control.PRESET_TOP_LEFT)
        w.offset_right = 1920.0
        w.offset_bottom = 1080.0
        layer.add_child(w)
    balloon = layer.get_child(layer.get_child_count() - 3)
    prompt_ring = layer.get_child(layer.get_child_count() - 2)
    inv_panel = layer.get_child(layer.get_child_count() - 1)
    set_meta("session_step", 0)

func _build_room() -> void:
    # the same bunk-room geometry as the fight scene, plus interactable props:
    # the bulkhead door (glowing red strip — locked), lockers, the printer
    var floor_m := MeshInstance3D.new()
    var fm := BoxMesh.new()
    fm.size = Vector3(12, 0.2, 12)
    floor_m.mesh = fm
    var fmat := StandardMaterial3D.new()
    fmat.albedo_color = Color(0.16, 0.17, 0.2)
    floor_m.material_override = fmat
    floor_m.position = Vector3(0, -0.1, 0)
    add_child(floor_m)
    # bunks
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
            add_child(bunk)
    # the bulkhead (locked): amber-red locked strip + requirement plaque
    var door := MeshInstance3D.new()
    var dm := BoxMesh.new()
    dm.size = Vector3(2.4, 3.0, 0.3)
    door.mesh = dm
    var dmat := StandardMaterial3D.new()
    dmat.albedo_color = Color(0.1, 0.12, 0.16)
    dmat.emission_enabled = true
    dmat.emission = Color(0.75, 0.25, 0.15)
    dmat.emission_energy_multiplier = 1.0
    door.material_override = dmat
    door.position = Vector3(0, 1.5, -5.9)
    add_child(door)
    # lockers (two, by the bunks)
    for lx in [-4.0, -1.8]:
        var locker := MeshInstance3D.new()
        var lm := BoxMesh.new()
        lm.size = Vector3(0.9, 1.8, 0.6)
        locker.mesh = lm
        var mat := StandardMaterial3D.new()
        mat.albedo_color = Color(0.3, 0.33, 0.4)
        locker.material_override = mat
        locker.position = Vector3(lx, 0.9, 4.8)
        add_child(locker)
    # the medprinter (station): teal glow
    var printer := MeshInstance3D.new()
    var pm := BoxMesh.new()
    pm.size = Vector3(1.2, 1.4, 0.8)
    printer.mesh = pm
    var pmat := StandardMaterial3D.new()
    pmat.albedo_color = Color(0.12, 0.2, 0.22)
    pmat.emission_enabled = true
    pmat.emission = Color(0.2, 0.55, 0.5)
    pmat.emission_energy_multiplier = 0.9
    printer.material_override = pmat
    printer.position = Vector3(4.0, 0.7, 4.8)
    add_child(printer)
    var sun := DirectionalLight3D.new()
    sun.rotation = Vector3(-0.7, 0.4, 0)
    sun.light_energy = 1.1
    add_child(sun)
    var cam := Camera3D.new()
    cam.position = Vector3(0, 5.5, 8.5)
    cam.rotation = Vector3(-0.55, 0, 0)
    add_child(cam)

func _bars() -> Control:
    var w := PartyBars.new()
    w.name = "PartyBars"
    w.size = Vector2(300, 220)
    return w

func _log() -> Control:
    var w := CombatLog.new()
    w.name = "CombatLog"
    w.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
    w.size = Vector2(620, 180)
    return w

# ---- the scripted session (screenshot + smoke drives via next_step()) ----
func next_step() -> void:
    session_step += 1
    set_meta("session_step", session_step)
    match session_step:
        1:
            _start_mutiny()
        2:
            _pick_loyalist()
        3:
            _show_prompt()
        4:
            _gate_check()
        5:
            _loot_locker()
        6:
            _show_inventory()
        _:
            pass

func _start_mutiny() -> void:
    # the conversation opens: balloon shows speaker + the root line + 3 options
    var start_evs: Array = ws.route(sim, {"kind": "start_dialogue",
        "convo": _Mutiny.CONVO, "npc": "npc.crew"})
    balloon.open(ws, sim, start_evs)

func _pick_loyalist() -> void:
    # option 1: "I'm with the Captain." — the mutiny.stance lands; the closer's
    # line shows (the conversation completes under it — reading-first linger)
    var advance_evs: Array = ws.route(sim, {"kind": "dialog_advance", "option_index": 0})
    balloon.open(ws, sim, advance_evs)

func _show_prompt() -> void:
    # walking to the bulkhead: the prompt ring + the gate requirement visible
    # (the conversation is over — its balloon gives way to the world prompt)
    sim.actors[0].position = Vector3(0, 0, -4.2)
    prompt_ring.prompt = "Open"
    prompt_ring.requirement = "Spatial or Logical 14 - locked"
    prompt_ring.visible_flag = true
    balloon.visible = false

func _gate_check() -> void:
    # the leader tries: Spatial 12 / Logical 13 -> STAT_TOO_LOW (requirement shown)
    var evs: Array = ws.route(sim, {"kind": "interact", "actor": "actor.player", "target": "bulkhead_armory"})
    prompt_ring.requirement = "Spatial or Logical 14 - LOCKED (leader max 13)"
    for e in evs:
        if String(e.name) == "intent_rejected":
            prompt_ring.requirement = "LOCKED: Spatial or Logical 14"
    hud.apply_event("intent_rejected", {"reason": "STAT_TOO_LOW",
        "ability": "bulkhead_armory"}, sim.tick_index)

func _loot_locker() -> void:
    # walk to locker_a and open: the fixed loot flows to the party
    sim.actors[0].position = Vector3(-4.0, 0, 4.0)
    prompt_ring.prompt = "Open"
    prompt_ring.requirement = ""
    var evs: Array = ws.route(sim, {"kind": "interact", "actor": "actor.player", "target": "locker_a"})
    for e in evs:
        hud.apply_event(String(e.name), e.data, int(e.tick))
    _sync_inventory()

func _show_inventory() -> void:
    inv_panel.visible_flag = true
    prompt_ring.visible_flag = false
    _sync_inventory()

func _sync_inventory() -> void:
    var recs: Array = []
    var records: Dictionary = ws.inventory.records_of("party")
    var ids: Array = records.keys()
    ids.sort()
    for id in ids:
        recs.append({"item": String(id), "count": int(records[id]["count"])})
    inv_panel.records = recs
    inv_panel.slots = ws.equipment.assignments.get("actor.player", {})
