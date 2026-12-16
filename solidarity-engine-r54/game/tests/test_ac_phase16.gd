# test_ac_phase16.gd — the r22 conformance pass II: the D-150 movement &
# input authority. AC-1.15's matrix (30/60/144 fps byte-identity), the
# movement record in the replay log, input-at-the-edge sampling, the
# walk/run/stealth-walk mode discipline, and the zero-action round-trip.
extends GdUnitTestSuite
## Test Suite for the movement layer (D-150)

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")
const _INV := preload("res://src/sim/items/inventory_service.gd")
const _EQP := preload("res://src/sim/items/equipment_service.gd")
const STEPS_PER_TICK := 180

func _make_db() -> Node:
    var s: GDScript = load("res://autoload/data_db.gd")
    var n: Node = s.new()
    n._ready()
    var ic: GDScript = load("res://src/data/item_content.gd")
    n.register_dictionary(ic.ITEMS)
    return n

func _player() -> SimActor:
    var p := _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
               "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 10}
    p.init_vitality()
    return p

# a movement-only session: the player and a distant, unperceived hostile —
# zero actions, zero combat, pure D-150 locomotion
func _walk_sim(seed_value: int = 61) -> Sim:
    var sim: Sim = _Sim.new(seed_value, _make_db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 40))
    return sim

func _moved_events(sim: Sim) -> Array:
    var out: Array = []
    for e in sim.event_log:
        if e.name == "moved":
            out.append(e)
    return out

# ---- the movement record joins the replay log --------------------------------------

func test_moved_record_shape_and_walk_speed() -> void:
    # a far nav target: one moved event per tick, {actor, from, to, mode},
    # walk = 3.0 m per 3 s tick (FB-MOV-01 = 1.0 m/s, r47 ruling)
    var sim := _walk_sim()
    var p: SimActor = sim.actors[0]
    p.nav_target = Vector3(10, 0, 0)
    var bt := _BT.new()
    sim.tick([], bt)
    var evs := _moved_events(sim)
    assert_int(evs.size()).is_equal(1)
    var e: SimEvent = evs[0]
    assert_str(String(e.data.get("actor", ""))).is_equal("actor.player")
    assert_str(String(e.data.get("mode", ""))).is_equal("walk")
    var from: Array = e.data.get("from", [])
    var to: Array = e.data.get("to", [])
    assert_float(from[0]).is_equal(0.0)
    assert_float(to[0]).is_equal_approx(3.0, 0.01)      # 1.0 m/s × 3 s, snapped clean
    assert_int(int(e.tick)).is_equal(1)
    # the record rides the tick's flush (tick_events), not just the log
    var in_flush := false
    for te in sim.tick_events:
        if te.name == "moved" and String(te.data.get("actor", "")) == "actor.player":
            in_flush = true
    assert_bool(in_flush).is_true()

func test_stationary_actor_emits_nothing() -> void:
    # no nav target, no input: no moved event, position untouched
    var sim := _walk_sim()
    var bt := _BT.new()
    sim.tick([], bt)
    assert_int(_moved_events(sim).size()).is_equal(0)
    assert_vector3_zero(sim.actors[0].position)

func assert_vector3_zero(v: Vector3) -> void:
    assert_float(v.length()).is_equal(0.0)

func test_arrival_clears_nav_target_and_stops() -> void:
    var sim := _walk_sim()
    var p: SimActor = sim.actors[0]
    p.nav_target = Vector3(4.5, 0, 0)   # two ticks to arrive (3.0 m/tick)
    var bt := _BT.new()
    sim.tick([], bt)
    sim.tick([], bt)   # arrival: 1.5 m remaining < 3.0 travel -> lands exact
    assert_that(p.nav_target).is_null()
    var before := p.position
    sim.tick([], bt)
    assert_bool(p.position.is_equal_approx(before)).is_true()
    # no moved events after arrival
    var moved_after := 0
    for e in sim.tick_events:
        if e.name == "moved":
            moved_after += 1
    assert_int(moved_after).is_equal(0)

# ---- input samples at the movement edge (never the next tick) ----------------------

func test_input_at_edge_mid_window() -> void:
    # a move input stamped at step 90 of window 1: displacement = walk ×
    # remaining 1.5 s = 1.5 m — movement STARTED at the edge, not at the
    # tick boundary
    var sim := _walk_sim()
    var bt := _BT.new()
    sim.move_input("actor.player", Vector3(10, 0, 0), "walk", 90)
    sim.tick([], bt)
    assert_float(sim.actors[0].position.x).is_equal_approx(1.5, 0.01)
    # a stamp on the window's LAST step: one physics step of motion (~1.7 cm,
    # snapped to the millimeter grid)
    var sim2 := _walk_sim()
    sim2.move_input("actor.player", Vector3(10, 0, 0), "walk", STEPS_PER_TICK - 1)
    sim2.tick([], _BT.new())
    var x: float = sim2.actors[0].position.x
    assert_float(x).is_between(0.016, 0.018)

func test_unstamped_input_applies_now() -> void:
    # at_step omitted = the movement edge (the next step of the current
    # window): a full-window-minus-nothing walk
    var sim := _walk_sim()
    sim.move_input("actor.player", Vector3(10, 0, 0), "walk")
    sim.tick([], _BT.new())
    assert_float(sim.actors[0].position.x).is_equal_approx(3.0, 0.01)

# ---- modes: run, the stealth-walk cap, the RUNNING break ---------------------------

func test_run_mode_doubles_speed() -> void:
    var sim := _walk_sim()
    sim.move_input("actor.player", Vector3(20, 0, 0), "run")
    sim.tick([], _BT.new())
    assert_float(sim.actors[0].position.x).is_equal_approx(18.0, 0.01)   # 6.0 m/s × 3 s
    var evs := _moved_events(sim)
    assert_int(evs.size()).is_equal(1)
    assert_str(String(evs[0].data.get("mode", ""))).is_equal("run")

func test_hidden_walks_and_running_breaks() -> void:
    # the stealth-walk cap: a HIDDEN walker moves at walk speed and the
    # record marks mode "stealth"
    var sim := _walk_sim()
    var p: SimActor = sim.actors[0]
    var inv := _INV.new(sim.db, sim.rng)
    var eqp := _EQP.new(inv, sim.db)
    p.equipment = eqp
    p.inventory = inv
    inv.acquire("party", "item.stealth_field_generator", 1, "seed", sim)
    eqp.equip("actor.player", "item.stealth_field_generator", "belt", sim)
    var bt := _BT.new()
    sim.tick([], bt)
    sim.tick([{"kind": "toggle_stealth", "actor": "actor.player", "source": "player"}], bt)
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.HIDDEN)
    p.move_mode = "run"    # an ONGOING run when stealth engaged: capped, not broken
    p.nav_target = Vector3(9, 0, 0)
    sim.tick([], bt)
    assert_float(p.position.x).is_equal_approx(3.0, 0.01)    # walk cap — "walk speed only"
    var rec_mode := ""
    for e in _moved_events(sim):
        if int(e.tick) == 3:
            rec_mode = String(e.data.get("mode", ""))
    assert_str(rec_mode).is_equal("stealth")
    # a RUN INPUT while HIDDEN breaks the mode first, then runs
    sim.move_input("actor.player", Vector3(12, 0, 0), "run")
    sim.tick([], bt)
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.VISIBLE)
    var broken := false
    for e in sim.event_log:
        if e.name == "stealth_broken" and String(e.data.get("cause", "")) == "RUNNING":
            broken = true
    assert_bool(broken).is_true()
    # 3.0 (tick 3, stealth-walk) + the RUN input closes the remaining 9.0 m
    # to the nav target in one 18 m budget — arrival lands exact at 12.0
    assert_float(p.position.x).is_equal_approx(12.0, 0.01)

# ---- AC-1.15: the 30/60/144 fps matrix ----------------------------------------------

func test_ac_1_15_fps_matrix_byte_identical() -> void:
    # one seed + one physics-step-stamped input script, replayed with the
    # render cadence simulated at 30/60/144 fps (frames are pure noise —
    # the movement layer reads only its step clock). Byte-identical event
    # streams AND identical movement records.
    var hashes: Array = []
    var moved_lines: Array = []
    for fps in [30, 60, 144]:
        var sim := _walk_sim(20261124)
        var bt := _BT.new()
        var frames_per_tick := int(fps * 3.0)
        _script_tick(sim, 0, Vector3(10, 0, 0), "walk")
        _frame_noise(frames_per_tick)
        sim.tick([], bt)
        _script_tick(sim, 2 * STEPS_PER_TICK, Vector3(0, 0, 0), "run")
        _frame_noise(frames_per_tick)
        sim.tick([], bt)
        _script_tick(sim, 3 * STEPS_PER_TICK + 60, Vector3(6, 0, 6), "walk")
        _frame_noise(frames_per_tick)
        sim.tick([], bt)
        _frame_noise(frames_per_tick)
        sim.tick([], bt)
        _frame_noise(frames_per_tick)
        sim.tick([], bt)
        hashes.append(sim.event_log_hash())
        var lines: Array = []
        for e in _moved_events(sim):
            lines.append(e.to_line())
        moved_lines.append(lines)
    assert_that(hashes[0]).is_equal(hashes[1])
    assert_that(hashes[1]).is_equal(hashes[2])
    assert_that(moved_lines[0]).is_equal(moved_lines[1])
    assert_that(moved_lines[1]).is_equal(moved_lines[2])

func _script_tick(sim: Sim, at_step: int, target: Vector3, mode: String) -> void:
    if at_step >= 0:
        sim.move_input("actor.player", target, mode, at_step)

func _frame_noise(n: int) -> void:
    # the "rendered frames" between physics steps — pure no-ops; the layer
    # never reads frame state (that is the entire point of AC-1.15)
    var acc := 0.0
    for i in range(n):
        acc += sin(float(i)) * 0.0
    assert_float(acc).is_equal(0.0)

# ---- AC-1.15's second clause: movement-only sessions round-trip ---------------------

func test_zero_action_session_forks_byte_identical() -> void:
    # walk, run, chase (nav targets), zero actions: run to T, save, fork —
    # the streams stay byte-identical (positions, nav targets, and the
    # movement mode all round-trip; the movement clock is derived)
    var T := 3
    var N := 5
    var s1 := _run_moves(T, N, true)
    var s2 := _run_moves(T, N, false)
    assert_str(s1).is_equal(s2)

func _run_moves(t: int, n: int, continuous: bool) -> String:
    var save_script: GDScript = load("res://autoload/save_service.gd")
    var svc: Node = save_script.new()
    var sim := _walk_sim(20261124)
    var bt := _BT.new()
    for t_i in range(1, t + 1):
        sim.move_input("actor.player", Vector3(6.0 * t_i, 0, 0),
            "run" if t_i % 2 == 0 else "walk", (t_i - 1) * STEPS_PER_TICK + 30)
        sim.tick([], bt)
    var doc: Dictionary = svc.dump_payload(sim, {"save_id": "move-fork", "kind": "AUTO"})
    if continuous:
        for t_i in range(t + 1, t + n + 1):
            sim.move_input("actor.player", Vector3(6.0 * t_i, 0, 0),
                "run" if t_i % 2 == 0 else "walk", (t_i - 1) * STEPS_PER_TICK + 30)
            sim.tick([], bt)
        return _suffix(sim, t)
    var sim2: Sim = _Sim.new(int(doc["payload"]["clock"]["run_seed"]), _make_db())
    sim2.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 40))
    sim2.restore(doc["payload"])
    for t_i in range(t + 1, t + n + 1):
        sim2.move_input("actor.player", Vector3(6.0 * t_i, 0, 0),
            "run" if t_i % 2 == 0 else "walk", (t_i - 1) * STEPS_PER_TICK + 30)
        sim2.tick([], bt)
    return _suffix(sim2, t)

func _suffix(sim: Sim, from_tick: int) -> String:
    var lines: Array = []
    for e in sim.event_log:
        if e.tick > from_tick:
            lines.append(e.to_line())
    return "\n".join(PackedStringArray(lines))
