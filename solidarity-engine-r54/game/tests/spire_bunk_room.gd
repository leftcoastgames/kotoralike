# spire_bunk_room.gd — THE-SPIRE.md Phase 2: the bunk room RENDERED
# The Phase 1 golden-replay fight, now visible: the Captain (blue capsule) vs
# one boarder raider (red capsule), the 3-second-read HUD live over it, the
# anim bridge playing strike/windup/hit/downed states, the combat log
# narrating ticks. Runs the REAL sim — same seed as the golden fixture.
# CI visual smoke: sim + presentation together for the first time (plan item 6).
extends Node3D

const WorldScene := preload("res://src/presentation/world_scene.gd")
const HudRoot := preload("res://src/presentation/hud/hud_root.gd")
const PartyBars := preload("res://src/presentation/hud/party_bars.gd")
const TargetFrame := preload("res://src/presentation/hud/target_frame.gd")
const QueueHud := preload("res://src/presentation/hud/action_queue_hud.gd")
const CombatLog := preload("res://src/presentation/hud/combat_log.gd")
const FloatingText := preload("res://src/presentation/hud/floating_text.gd")

var world: Node3D
var sim: Sim
var db: Node
var hud: CanvasLayer
var run_ticks := 0
const MAX_TICKS := 20

func _ready() -> void:
    # ---- the room (engine-generated geometry — engine asset, D-137) ----
    _build_room()
    # ---- the live sim (Phase 1 core, seed 20261123 — the fixture's seed) ----
    var db_script: GDScript = load("res://autoload/data_db.gd")
    db = db_script.new()
    db._ready()
    sim = Sim.new(20261123, db)
    var player := SimActor.new()
    player.id = &"actor.player"
    player.display = "The Captain"
    player.faction = &"party"
    player.is_leader_flag = true
    player.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
                    "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 10}
    player.learned = []
    player.weapon_id = &"item.torchsword"
    player.init_vitality()
    sim.add_actor(player)
    var hostile := sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    hostile.display = "Boarder Raider"
    # ---- the HUD stack ----
    hud = HudRoot.new()
    hud.name = "HUD"
    add_child(hud)
    for w in [_party_bars(), _target_frame(), _queue_hud(), _combat_log(), _floating_text()]:
        if String(w.get_class()) != "FloatingText" and w.name != "FloatingText":
            w.hud = hud      # FloatingText stays call-driven (no projections)
        hud.add_child(w)
    # ---- the world composition root ----
    world = WorldScene.new()
    add_child(world)
    world.bind_sim(sim, hud)
    # seed the hostile's projection too (target frame binds to selection)
    hud.seed_actor(String(hostile.id), "Boarder Raider", hostile.vp, hostile.max_vp, 6, 0, false, 1)
    hud.selection = hostile.id
    _bind_odds(player, hostile)
    # the player's standing intent stream (the fixture's script: swing per tick).
    # Standalone runs (main scene) arm the timer; harness runs call drive().
    set_meta("smoke_ticks", 0)
    if get_tree().current_scene == self:
        var timer := Timer.new()
        timer.wait_time = 1.0   # demo pacing (spec ticks are 3 s)
        timer.autostart = true
        add_child(timer)
        timer.timeout.connect(_player_tick)

func drive() -> void:
    # harness entry: one player tick NOW (the fixture script's swing)
    _player_tick()

func _build_room() -> void:
    # floor + bunks + a door glow — the Endar-Spire-style bunk room in primitives
    var floor_m := MeshInstance3D.new()
    var floor_mesh := BoxMesh.new()
    floor_mesh.size = Vector3(12, 0.2, 12)
    floor_m.mesh = floor_mesh
    var fmat := StandardMaterial3D.new()
    fmat.albedo_color = Color(0.16, 0.17, 0.2)
    floor_m.material_override = fmat
    floor_m.position = Vector3(0, -0.1, 0)
    add_child(floor_m)
    # bunks (two rows)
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
    # door: emissive strip
    var door := MeshInstance3D.new()
    var dm := BoxMesh.new()
    dm.size = Vector3(2.4, 3.0, 0.3)
    door.mesh = dm
    var dmat := StandardMaterial3D.new()
    dmat.albedo_color = Color(0.1, 0.12, 0.16)
    dmat.emission_enabled = true
    dmat.emission = Color(0.2, 0.55, 0.35)
    dmat.emission_energy_multiplier = 1.2
    door.material_override = dmat
    door.position = Vector3(0, 1.5, -5.9)
    add_child(door)
    # key light + ambient
    var sun := DirectionalLight3D.new()
    sun.rotation = Vector3(-0.7, 0.4, 0)
    sun.light_energy = 1.1
    add_child(sun)
    var amb := OmniLight3D.new()
    amb.light_energy = 0.6
    amb.position = Vector3(0, 3, 0)
    add_child(amb)
    # camera (fixed third-person framing; the follow rig is Phase 4 camera work)
    var cam := Camera3D.new()
    cam.position = Vector3(0, 5.5, 8.5)
    cam.rotation = Vector3(-0.55, 0, 0)
    add_child(cam)

func _party_bars() -> Control:
    var w := PartyBars.new()
    w.name = "PartyBars"
    w.set_anchors_preset(Control.PRESET_TOP_LEFT)
    w.size = Vector2(300, 220)
    return w

func _target_frame() -> Control:
    var w := TargetFrame.new()
    w.name = "TargetFrame"
    w.set_anchors_preset(Control.PRESET_FULL_RECT)   # draws top-center internally
    return w

func _queue_hud() -> Control:
    var w := QueueHud.new()
    w.name = "QueueHud"
    w.set_anchors_preset(Control.PRESET_TOP_LEFT)
    w.size = Vector2(170, 140)
    return w

func _combat_log() -> Control:
    var w := CombatLog.new()
    w.name = "CombatLog"
    w.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
    w.size = Vector2(620, 180)
    return w

func _floating_text() -> Control:
    var w := FloatingText.new()
    w.name = "FloatingText"
    w.set_anchors_preset(Control.PRESET_FULL_RECT)
    return w

func _bind_odds(player: SimActor, hostile: SimActor) -> void:
    # D-72 pre-commit odds: REQUESTED from Rules (the HUD never computes).
    var rules := get_node("/root/Rules")
    var frame: Node = hud.get_node("TargetFrame")
    var basic: Resource = db.resolve(&"ability.basic_strike")
    var atk_best := RulesMath.best_of(player.stats, [&"PHYSICAL", &"NATURAL"])
    var def_best := RulesMath.best_of(hostile.stats, [&"PHYSICAL", &"SPATIAL"])
    frame.set_odds_line("basic_strike", rules.odds_for(atk_best, def_best, int(basic.mods)))
    frame.set_target("Boarder Raider", hostile.max_vp)

func _player_tick() -> void:
    # one sim tick with the player's standing swing (the fixture script)
    if run_ticks >= MAX_TICKS:
        return
    var basic: Resource = db.resolve(&"ability.basic_strike")
    var intents: Array = [{"actor": "actor.player", "ability": "ability.basic_strike",
                            "target": "cre.boarder_raider.1", "source": "player",
                            "ability_data": basic}]
    var events: Array = sim.tick(intents, world.bt)
    run_ticks += 1
    set_meta("smoke_ticks", run_ticks)
    for e in events:
        EventBus.publish(String(e.name), e.data, int(e.tick), int(e.round))
        world._apply_to_presentation(e)
    world._after_tick()
    # keep odds fresh against the hostile's remaining defense state
    var hostile: SimActor = sim.actors[1]
    if not hostile.dead:
        _bind_odds(sim.actors[0], hostile)
    else:
        hud.apply_event("combat_ended", {"outcome": "VICTORY"}, sim.tick_index)
    if run_ticks == MAX_TICKS or not sim.director.in_combat:
        hud.apply_event("combat_ended", {"outcome": "VICTORY" if sim.actors[1].dead else "ONGOING"}, sim.tick_index)
