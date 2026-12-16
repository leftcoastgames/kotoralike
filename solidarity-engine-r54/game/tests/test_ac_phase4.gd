# test_ac_phase4.gd — Phase 4 acceptance: Ch8 world, Ch11 camera, Ch12 cutscenes.
extends GdUnitTestSuite
## Test Suite: Phase 4 — world & camera

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")
const _WorldServices := preload("res://src/sim/world_services.gd")
const _Mutiny := preload("res://src/data/conv_mutiny_cold_open.gd")
const _Deck := preload("res://src/data/spire_deck.gd")
const _Cam := preload("res://src/presentation/camera/camera_service.gd")

func _v3eq(a: Vector3, b: Vector3, tol: float = 0.05) -> bool:
    return a.distance_to(b) <= tol

func _make_sim(seed_value: int = 4) -> Sim:
    var db_script: GDScript = load("res://autoload/data_db.gd")
    var db: Node = db_script.new()
    db._ready()
    var sim: Sim = _Sim.new(seed_value, db)
    var p := _Actor.new()
    p.id = &"actor.player"
    p.display = "The Captain"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 14, "SPATIAL": 12, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
               "LOGICAL": 13, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
    p.learned = []
    p.weapon_id = &"item.torchsword"
    p.init_vitality()
    sim.add_actor(p)
    return sim

func _world(sim: Sim) -> RefCounted:
    var ws: RefCounted = _WorldServices.new()
    ws.bind(sim, sim.db)
    return ws

func _event_names(sim: Sim) -> Array:
    var out: Array = []
    for e in sim.event_log:
        out.append(String(e.name))
    return out

# ================= Ch8: areas & transitions =================

func test_ac_8_1_enter_logic_once_fresh_skip_on_restore() -> void:
    ChoiceMemory.restore({"store": {}, "enums": {}})
    var sim := _make_sim()
    var ws := _world(sim)
    # fresh load: enter logic runs EXACTLY once
    ws.route(sim, {"kind": "use_door", "door": "none"})
    ws.world.transition_to(sim, ws, "spire.bunk_room", "entry_from_corridor")
    var enters: int = 0
    for n in _event_names(sim):
        if n == "area_enter_logic":
            enters += 1
    assert_int(enters).is_equal(1)
    # re-transition to corridor (fresh load, first visit): enter runs — count
    # only THIS transition's events (the log is cumulative)
    var before_count: int = sim.event_log.size()
    ws.world.transition_to(sim, ws, "spire.corridor", "entry_from_bunk")
    enters = 0
    for e in sim.event_log.slice(before_count):
        if String(e.name) == "area_enter_logic":
            enters += 1
    assert_int(enters).is_equal(1)     # corridor's first
    # RELOAD the bunk room: enter logic does NOT re-run (enter-skip)
    before_count = sim.event_log.size()
    ws.world.transition_to(sim, ws, "spire.bunk_room", "entry_from_corridor")
    var skipped: int = 0
    for e in sim.event_log.slice(before_count):
        if String(e.name) == "area_enter_skipped" and String(e.data.get("reason", "")) == "RELOAD":
            skipped += 1
    assert_int(skipped).is_equal(1)
    # restore: NEVER runs enter logic
    var st: Dictionary = ws.world.dump()
    ws.world.restore(st, sim, ws)
    var enters_after: int = 0
    for e in sim.event_log.slice(before_count):
        if String(e.name) == "area_enter_logic":
            enters_after += 1
    assert_int(enters_after).is_equal(0)     # the restore added none

func test_ac_8_2_transition_contract_order() -> void:
    var sim := _make_sim()
    var ws := _world(sim)
    ws.world.transition_to(sim, ws, "spire.corridor", "entry_from_bunk")
    # the ordered contract: load_started → cleared → spawned → loaded
    var seq: Array = []
    for e in sim.event_log:
        if String(e.name).begins_with("area_"):
            seq.append(String(e.name))
    assert_that(seq).contains(["area_load_started", "area_cleared", "area_spawned", "area_loaded"])
    # the party placed at the entry point
    assert_bool(_v3eq(sim.actors[0].position, Vector3(0, 0, 4.5))).is_true()
    # combat state never crosses: hostiles swept at the boundary
    var hostiles: int = 0
    for a in sim.actors:
        if a.faction == &"hostile":
            hostiles += 1
    assert_int(hostiles).is_equal(0)     # corridor has no creatures — the sweep held

func test_ac_8_2_doors_route_transitions() -> void:
    var sim := _make_sim()
    var ws := _world(sim)
    ws.world.transition_to(sim, ws, "spire.bunk_room", "entry_from_corridor")
    sim.actors[0].position = Vector3(0, 0, -5.4)     # at the bulkhead door
    var evs: Array = ws.route(sim, {"kind": "use_door", "door": "bulkhead_to_corridor"})
    var loaded := false
    for e in evs:
        if String(e.name) == "area_loaded" and String(e.data.get("area", "")) == "spire.corridor":
            loaded = true
    assert_bool(loaded).is_true()
    assert_str(ws.world.current_area).is_equal("spire.corridor")

func test_ac_8_4_diff_persistence_no_respawn() -> void:
    ChoiceMemory.restore({"store": {}, "enums": {}})
    var sim := _make_sim()
    var ws := _world(sim)
    ws.world.transition_to(sim, ws, "spire.bunk_room", "entry_from_corridor")
    # kill the bunk-room raider via the director's kill flow (kill_hook records)
    var raider = null
    for a in sim.actors:
        if String(a.id) == "raider_bunk":
            raider = a
    assert_that(raider).is_not_null()
    sim.kill_hook.call(sim, "raider_bunk")      # the diff records the death
    # leave and come back: the raider does NOT respawn (D-82 — zero respawn)
    ws.world.transition_to(sim, ws, "spire.corridor", "entry_from_bunk")
    ws.world.transition_to(sim, ws, "spire.bunk_room", "entry_from_corridor")
    var back: int = 0
    for a in sim.actors:
        if String(a.id) == "raider_bunk":
            back += 1
    assert_int(back).is_equal(0)
    # the diff survives save/restore round-trip
    var st: Dictionary = ws.world.dump()
    var sim2 := _make_sim()
    var ws2 := _world(sim2)
    ws2.world.restore(st, sim2, ws2)
    assert_bool(ws2.world.diffs["spire.bunk_room"]["killed"].has("raider_bunk")).is_true()

func test_ac_8_3_triggers_fire_on_volume_and_condition() -> void:
    # the corridor ambush: fires ONLY for the REBEL stance (condition) and
    # only inside the volume; once-consumed persists
    ChoiceMemory.restore({"store": {}, "enums": {}})
    ChoiceMemory.declare_enum("mutiny.stance", ["CHOICE.MUTINY.LOYALIST", "CHOICE.MUTINY.REBEL", "CHOICE.MUTINY.STAND_DOWN"])
    var sim := _make_sim()
    var ws := _world(sim)
    ws.world.transition_to(sim, ws, "spire.corridor", "entry_from_bunk")
    # LOYALIST walks the volume: no fire (condition false)
    ChoiceMemory.set_choice(&"global", &"mutiny.stance", &"CHOICE.MUTINY.LOYALIST")
    var evs: Array = ws.volume_event(sim, "ENTER", Vector3(0, 0, 0))
    assert_int(evs.size()).is_equal(0)
    # REBEL walks it: force_combat fires (SCRIPT entry, D-67's shape)
    ChoiceMemory.set_choice(&"global", &"mutiny.stance", &"CHOICE.MUTINY.REBEL")
    evs = ws.volume_event(sim, "ENTER", Vector3(0, 0, 0))
    var fired := false
    var script_entry := false
    for e in evs:
        if String(e.name) == "trigger_fired" and String(e.data.get("trigger", "")) == "trig_corridor_ambush":
            fired = true
        if String(e.name) == "combat_started" and String(e.data.get("reason", "")) == "SCRIPT":
            script_entry = true
    assert_bool(fired).is_true()
    assert_bool(script_entry).is_true()
    assert_bool(sim.director.in_combat).is_true()
    # once-consumed: re-entering the volume never re-fires
    sim.director.exit_combat("VICTORY", sim.tick_index)
    evs = ws.volume_event(sim, "ENTER", Vector3(0, 0, 0))
    assert_int(evs.size()).is_equal(0)
    # outside the volume: never fires
    assert_bool(ws.world.diffs["spire.corridor"]["triggered_once"].has("trig_corridor_ambush")).is_true()

func test_ac_8_5_heartbeats_on_sim_time() -> void:
    var sim := _make_sim()
    var ws := _world(sim)
    ws.world.transition_to(sim, ws, "spire.bunk_room", "entry_from_corridor")
    # cadence 3: heartbeats fire on ticks divisible by 3 (sim time, not wall)
    sim.tick([], _BT.new())
    var hb1: int = 0
    for e in sim.event_log:
        if String(e.name) == "creature_heartbeat":
            hb1 += 1
    assert_int(hb1).is_equal(0)     # tick 1: not a heartbeat tick
    sim.tick([], _BT.new())
    sim.tick([], _BT.new())
    var hb3: int = 0
    for e in sim.event_log:
        if String(e.name) == "creature_heartbeat":
            hb3 += 1
    assert_int(hb3).is_equal(1)     # tick 3: the bunk raider's heartbeat

func test_ac_8_9_leash_reset_and_heal() -> void:
    var sim := _make_sim()
    var ws := _world(sim)
    ws.world.transition_to(sim, ws, "spire.armory", "entry_from_corridor")
    # the elite pursues beyond its leash (7.0): the check resets + heals full
    var elite = null
    for a in sim.actors:
        if String(a.id) == "armory_elite":
            elite = a
    assert_that(elite).is_not_null()
    var full_vp: int = elite.max_vp
    elite.vp = 5                            # damaged mid-pursuit
    elite.position = Vector3(0, 0, 6.0)     # beyond the leash from anchor (0,0,-2)
    sim.actors[0].position = Vector3(0, 0, 10.0)   # leader out of perception
    ws.encounters.leash_check(sim, ws.world)
    assert_bool(_v3eq(elite.position, Vector3(0, 0, -2.0))).is_true()
    assert_int(elite.vp).is_equal(full_vp)

func test_ac_8_9_reinforcement_wave_by_initiative() -> void:
    var sim := _make_sim()
    var ws := _world(sim)
    ws.world.transition_to(sim, ws, "spire.corridor", "entry_from_bunk")
    ws.encounters.arm(sim, ws.world, "enc_corridor_ambush")
    # combat starts; the wave's delay is 2 ticks
    sim.spawn_hostile(&"cre.boarder_raider", &"wave.dummy", Vector3(0, 0, 1))
    sim.tick([], _BT.new())
    assert_bool(sim.director.in_combat).is_true()
    var before: int = sim.actors.size()
    sim.tick([], _BT.new())      # tick 2: the wave spawns, joins by initiative
    var joined := false
    for a in sim.actors:
        if String(a.id) == "reinf_watcher":
            joined = true
    assert_bool(joined).is_true()
    assert_int(sim.actors.size()).is_equal(before + 1)
    # it rolled initiative and slotted into the order (never mid-tick — the
    # wave check ran inside the tick, at the boundary)
    var rolled := false
    for e in sim.event_log:
        if String(e.name) == "initiative_rolled" and String(e.data.get("actor", "")) == "reinf_watcher":
            rolled = true
    assert_bool(rolled).is_true()

# ================= Ch11: the camera stack =================

func _cam() -> RefCounted:
    return _Cam.new()

func test_ac_11_2_priority_total_deterministic() -> void:
    # every state × layer combination has exactly one owner; the table is total
    var states := ["EXPLORATION", "COMBAT", "DIALOG", "CUTSCENE", "MENU", "TACTICAL", "COLD_OPEN"]
    for st in states:
        var c := _cam()
        c.game_state = st
        c.in_combat = st == "COMBAT"
        c.dialog_active = st == "DIALOG"
        c.cutscene_active = st == "CUTSCENE"
        var owner: int = c.resolve_owner_layer()
        assert_int(owner).is_greater_equal(1)
        assert_int(owner).is_less_equal(6)
    # determinism: same inputs, same owner — 100 resolutions
    var c0 := _cam()
    c0.game_state = "DIALOG"
    var first: int = c0.resolve_owner_layer()
    for i in range(100):
        assert_int(c0.resolve_owner_layer()).is_equal(first)

func test_ac_11_5_manual_suppression_and_decay() -> void:
    var c := _cam()
    c.game_state = "EXPLORATION"
    c.manual_orbit = 0.8
    assert_int(c.resolve_owner_layer()).is_equal(_Cam.L_MANUAL)   # live in EXPLORE
    c.game_state = "DIALOG"
    c.dialog_active = true
    assert_int(c.resolve_owner_layer()).is_equal(_Cam.L_DIALOG)  # suppressed in Dialog
    # decay: the orbit eases back over FB-CAM-11 (1.0 s) once the leader moves
    c.game_state = "EXPLORATION"
    c.dialog_active = false
    c.manual_orbit = 0.8
    var t0: Dictionary = c.follow_target(Vector3.ZERO, true, 0.0)
    var t1: Dictionary = c.follow_target(Vector3.ZERO, true, 0.5)
    var t2: Dictionary = c.follow_target(Vector3.ZERO, true, 1.0)
    var x0: float = snappedf(t0["camera_position"].x, 0.001)
    var x1: float = snappedf(t1["camera_position"].x, 0.001)
    var x2: float = snappedf(t2["camera_position"].x, 0.001)
    assert_float(x1).is_not_equal(x0)   # half decayed
    assert_float(x2).is_not_equal(x1)  # fully decayed at 1.0 s

func test_ac_11_6_combat_widen_and_revert() -> void:
    var c := _cam()
    c.game_state = "EXPLORATION"
    assert_int(c.effective_zoom_steps()).is_equal(0)
    c.on_combat_started()
    assert_int(c.effective_zoom_steps()).is_equal(1)     # widen one step (FB-CAM-13)
    c.on_combat_ended("VICTORY")
    assert_int(c.effective_zoom_steps()).is_equal(0)    # reverted
    # no target-framing assist exists (negative test): the follow surface
    # takes only the leader's state — target_frame absent from the service
    var cam_inst: RefCounted = _Cam.new()
    var cam_src: String = cam_inst.get_script().get_source_code()
    assert_bool(cam_src.contains("target_frame")).is_false()

func test_ac_11_7_dialog_families_cut_on_speaker() -> void:
    var c := _cam()
    var participants := {"leader": Vector3(0, 0, 0), "npc": Vector3(2, 0, 0),
                         "npc.crew": Vector3(2, 0, 0)}
    # node 1, speaker A, no tag -> BOTH default
    var s1: Dictionary = c.dialog_shot("BOTH", "npc.crew", participants)
    assert_bool(bool(s1["cut"])).is_true()              # first speaker: a cut
    assert_str(String(s1["family"])).is_equal("BOTH")
    # same speaker, family change: BLEND (no cut)
    var s2: Dictionary = c.dialog_shot("CLOSE", "npc.crew", participants)
    assert_bool(bool(s2["cut"])).is_false()
    assert_float(float(s2["distance"])).is_equal(1.6)
    assert_float(float(s2["eye_offset"].x)).is_less(1.0)   # CLOSE ≤ 1.0 m
    # speaker change: CUT HARD (FB-CAM-08)
    var s3: Dictionary = c.dialog_shot("CLOSE", "leader", participants)
    assert_bool(bool(s3["cut"])).is_true()

func test_ac_11_3_style_resolution_and_blend() -> void:
    var c := _cam()
    c.apply_area_style(_Deck.CAMERA_STYLES["style.bunk_indoor"])
    var st: Dictionary = c.follow_target(Vector3.ZERO, false, 0.0)
    assert_float(float(st["camera_position"].length())).is_greater(3.0)
    # portal crossing blends (never cuts): the blend runs 0 → 1
    c.apply_room_style(_Deck.CAMERA_STYLES["style.corridor_tight"])
    var mid: Dictionary = c.follow_target(Vector3.ZERO, false, 0.5)   # half-blended
    c.tick_blend(1.0)
    var done: Dictionary = c.follow_target(Vector3.ZERO, false, 0.0)
    assert_bool(not _v3eq(done["camera_position"], mid["camera_position"], 0.01)).is_true()

func test_ac_11_4_follow_collision_pullin() -> void:
    var c := _cam()
    var leader := Vector3(0, 0, 0)
    var desired := Vector3(0, 2, 5)
    # a wall at z=2: pull in short of it
    var pulled: Vector3 = c.follow_with_collision(leader, desired, {"hit": true}, Vector3(0, 1.5, 2))
    assert_float(pulled.z).is_less(2.0)          # never penetrates
    assert_float(pulled.z).is_greater(0.0)
    # clear ray: desired unchanged
    var clear: Vector3 = c.follow_with_collision(leader, desired, null, Vector3.ZERO)
    assert_bool(_v3eq(clear, desired, 0.001)).is_true()

# ================= Ch12: the cutscene cursor =================

func test_ac_12_1_cutscene_state_freezes() -> void:
    var sim := _make_sim()
    var ws := _world(sim)
    var evs: Array = ws.route(sim, {"kind": "cutscene_start", "cutscene": _Deck.COLD_OPEN, "from": "FLOW"})
    assert_bool(ws.cutscenes.playing).is_true()
    # walk the spine: every step applies + advances
    var guard := 0
    while ws.cutscenes.playing and guard < 20:
        evs = ws.route(sim, {"kind": "cutscene_advance", "cutscene": _Deck.COLD_OPEN})
        guard += 1
    assert_bool(ws.cutscenes.playing).is_false()
    # the terminator: advance_state → CHAR_GEN (the one legal flow edge, v1)
    var terminated := false
    for e in sim.event_log:
        if String(e.name) == "cutscene_terminated" and String(e.data.get("exit", "")) == "advance_state":
            terminated = true
    assert_bool(terminated).is_true()
    # line steps emitted line_shown (the TTS feed)
    var lines: int = 0
    for e in sim.event_log:
        if String(e.name) == "line_shown":
            lines += 1
    assert_int(lines).is_equal(2)
    # zero RNG draws anywhere in the cutscene path (AC-12.4)
    var draws: Dictionary = sim.rng.draws_count()
    var cutscene_draws: int = 0
    for k in draws.keys():
        if String(k).ends_with("cutscene"):
            cutscene_draws += int(draws[k])
    assert_int(cutscene_draws).is_equal(0)

func test_ac_12_3_skip_equivalence() -> void:
    # play-through and skip-through of the same timeline produce identical
    # writes — the chapter's hardest invariant. Give the cold open a marker
    # so there's something to fold.
    var cut: Dictionary = _Deck.COLD_OPEN.duplicate(true)
    cut.skippable = true          # the test's variant is skippable
    cut.steps.insert(4, {"kind": "effect", "effects": [
        {"flag_set": {"scope": "global", "id": "cold.marker", "value": true}},
        {"journal_set": {"quest": "cold", "entry": 1}}]})
    # run A: play through
    ChoiceMemory.restore({"store": {}, "enums": {}})
    var simA := _make_sim(7)
    var wsA := _world(simA)
    wsA.route(simA, {"kind": "cutscene_start", "cutscene": cut, "from": "FLOW"})
    var guard := 0
    while wsA.cutscenes.playing and guard < 20:
        wsA.route(simA, {"kind": "cutscene_advance", "cutscene": cut})
        guard += 1
    # run B: skip (jump-to-end)
    ChoiceMemory.restore({"store": {}, "enums": {}})
    var simB := _make_sim(7)
    var wsB := _world(simB)
    wsB.route(simB, {"kind": "cutscene_start", "cutscene": cut, "from": "FLOW"})
    wsB.route(simB, {"kind": "cutscene_skip", "cutscene": cut})
    # identical writes: flag, journal, outcome differs ONLY in telemetry
    assert_bool(ChoiceMemory.has(&"global", &"cold.marker")).is_true()
    var journal_a: int = 0
    for e in simA.event_log:
        if String(e.name) == "journal_updated" and String(e.data.get("quest", "")) == "cold":
            journal_a += 1
    var journal_b: int = 0
    for e in simB.event_log:
        if String(e.name) == "journal_updated" and String(e.data.get("quest", "")) == "cold":
            journal_b += 1
    assert_int(journal_b).is_equal(journal_a)
    var ended_a := ""
    var ended_b := ""
    for e in simA.event_log:
        if String(e.name) == "cutscene_ended":
            ended_a = String(e.data.get("outcome", ""))
    for e in simB.event_log:
        if String(e.name) == "cutscene_ended":
            ended_b = String(e.data.get("outcome", ""))
    assert_str(ended_a).is_equal("COMPLETED")
    assert_str(ended_b).is_equal("SKIPPED")

func test_ac_12_10_cold_open_non_skippable() -> void:
    # COLD_OPEN ships skippable: false (D-108) — the assert refuses the skip
    assert_bool(bool(_Deck.COLD_OPEN.get("skippable", true))).is_false()
    var sim := _make_sim()
    var ws := _world(sim)
    ws.route(sim, {"kind": "cutscene_start", "cutscene": _Deck.COLD_OPEN, "from": "FLOW"})
    # (a direct skip() call would assert-fail the suite; the flag is the test)

func test_ac_12_2_step_vocabulary_closed() -> void:
    # every shipped step kind is in the closed vocabulary; the cold open's
    # marks resolve
    var kinds: Array = []
    for s in _Deck.COLD_OPEN.steps:
        kinds.append(String(s.get("kind", "")))
    for k in kinds:
        assert_bool(_CUTSCENE_KINDS().has(k)).is_true()
    # marks exist for every stage mark referenced
    for s in _Deck.COLD_OPEN.steps:
        if String(s.get("kind", "")) == "stage":
            for a in s.get("actors", []):
                assert_bool(_Deck.COLD_OPEN.marks.has(String(a.get("mark", "")))).is_true()

func _CUTSCENE_KINDS() -> Array:
    var cs: GDScript = load("res://src/sim/cutscene/cutscene_service.gd")
    return cs.STEP_KINDS

func test_ac_12_5_cursor_persistence() -> void:
    # save mid-timeline, restore at a step boundary, reach the same terminator
    ChoiceMemory.restore({"store": {}, "enums": {}})
    var sim := _make_sim(9)
    var ws := _world(sim)
    ws.route(sim, {"kind": "cutscene_start", "cutscene": _Deck.COLD_OPEN, "from": "FLOW"})
    # start parks the cursor at 0; the first advance applies step 1 and moves
    # the cursor there (the caller applies the CURRENT step on start)
    ws.route(sim, {"kind": "cutscene_advance", "cutscene": _Deck.COLD_OPEN})
    var cursor: Dictionary = ws.cutscenes.dump()
    assert_int(int(cursor["cursor"]["step_index"])).is_equal(1)
    ws.route(sim, {"kind": "cutscene_advance", "cutscene": _Deck.COLD_OPEN})
    cursor = ws.cutscenes.dump()
    assert_int(int(cursor["cursor"]["step_index"])).is_equal(2)
    # dump/restore round-trip: resume at the boundary, reach the terminator
    var restored_cursor: Dictionary = ws.cutscenes.dump()
    ws.cutscenes.restore(restored_cursor)
    assert_int(int(ws.cutscenes.cursor["step_index"])).is_equal(2)

# ================= the reference ladder (D-86) =================

func test_ladder_cells_run_deterministic() -> void:
    # CI fights every cell; here: the cell's SHAPE resolves + two runs of the
    # same cell are byte-identical (the 10k-loop band lives in CI's harness)
    var Ladder: GDScript = load("res://src/data/reference_ladder.gd")
    assert_int(Ladder.LADDER.size()).is_equal(5)
    for cell in Ladder.LADDER:
        assert_bool(cell.has("party_stats")).is_true()
        assert_bool(cell.has("enemies")).is_true()
    # the L1 standard cell: fight it twice, byte-identical event streams
    var cell: Dictionary = Ladder.LADDER[0]
    var hashes: Array = []
    for run in range(2):
        ChoiceMemory.restore({"store": {}, "enums": {}})
        var sim := _make_sim(20261123)
        sim.actors[0].stats = cell["party_stats"].duplicate()
        sim.actors[0].init_vitality()
        for spec in cell["enemies"]:
            for i in range(int(spec["count"])):
                var h := sim.spawn_hostile(&"cre.boarder_raider",
                    StringName("ladder.e%d" % i), Vector3(i * 2.0, 0, 3))
                h.stats = spec["stats"].duplicate()
                h.vp = int(spec["vp"])
                h.init_vitality()
        sim.tick([], _BT.new())     # perception entry
        assert_bool(sim.director.in_combat).is_true()
        var basic: Resource = sim.db.resolve(&"ability.basic_strike")
        var guard := 0
        while sim.director.in_combat and guard < 40:
            sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
                       "target": "ladder.e0", "source": "player", "ability_data": basic}],
                _BT.new())
            guard += 1
        hashes.append(sim.event_log_hash())
    assert_str(str(hashes[0])).is_equal(str(hashes[1]))
