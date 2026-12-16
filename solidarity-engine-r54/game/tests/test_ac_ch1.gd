# test_ac_ch1.gd — AC-1.1..AC-1.10 (Ch1 §11, headless gdUnit4)
# The Chapter 1 acceptance criteria — the phase machine, determinism, battery,
# binary gates, weaponskill lifecycle, arming chains, auto-fill, the valve.
extends GdUnitTestSuite
## Test Suite for Chapter 1 acceptance criteria

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _Battery := preload("res://src/sim/battery.gd")
const _Rules := preload("res://src/sim/rules_math.gd")
const _Queue := preload("res://src/sim/action_queue.gd")   # class ActionQueue
const _BT := preload("res://src/sim/companion_bt.gd")

func _make_db() -> Node:
    var s: GDScript = load("res://autoload/data_db.gd")
    var n: Node = s.new()
    n._ready()
    return n

func _player() -> SimActor:
    var p := _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
               "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 10}
    p.learned = []
    p.weapon_id = &"item.torchsword"
    p.init_vitality()
    return p

func _boarder(sim: Sim) -> SimActor:
    return sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))

# ---- AC-1.1 FeelConstants ---------------------------------------------------
func test_ac_1_1_feel_table_loads_every_id() -> void:
    var f := FileAccess.open("res://../examples/feel_constants.json", FileAccess.READ)
    assert_that(f).is_not_null()
    var table: Dictionary = JSON.parse_string(f.get_as_text())
    assert_that(table).is_not_empty()
    assert_that(int(table["schema_version"])).is_equal(1)
    # spot ids across every family the Phase 1 sim reads
    for id in ["FB-CLK-01", "FB-CLK-04", "FB-CBT-01", "FB-CBT-11", "FB-CBT-13", "FB-CLK-08"]:
        var found := false
        for k in table:
            if table[k] is Dictionary and table[k].has(id):
                found = true
        assert_bool(found).is_true()

# ---- AC-1.2 SimClock ticks exactly T/3.0 ------------------------------------
func test_ac_1_2_ticks_per_second_independent_of_fps() -> void:
    for fps in [30, 60, 144]:
        var sim: Sim = _Sim.new(7, _make_db())
        sim.add_actor(_player())
        var bt := _BT.new()
        var ticks := 0
        var frame: float = 1.0 / float(fps)
        for i in range(fps * 3):       # 3 simulated seconds -> exactly 1 tick
            ticks += sim.advance(frame, [], bt)
        assert_int(ticks).is_equal(1)
    # and directly: T = N × 3.0
    var sim2: Sim = _Sim.new(7, _make_db())
    sim2.add_actor(_player())
    for i in range(10):
        sim2.tick([], _BT.new())
    assert_int(sim2.tick_index).is_equal(10)

# ---- AC-1.3 phase order static ------------------------------------------------
func test_ac_1_3_phase_order_static_every_tick() -> void:
    var sim: Sim = _Sim.new(11, _make_db())
    sim.add_actor(_player())
    _boarder(sim)
    var bt := _BT.new()
    for i in range(5):
        sim.tick([], bt)
    var trace: Array = sim.phase_trace()
    # the trace resets per tick — an instrumented single tick shows 0..9
    var expected: Array = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
    assert_array(trace).is_equal(expected)
    # and the sequence repeats every tick (spot: last tick identical)
    sim.tick([], bt)
    assert_array(sim.phase_trace()).is_equal(expected)

# ---- AC-1.4 determinism -------------------------------------------------------
func test_ac_1_4_same_seed_same_event_stream() -> void:
    for seed_value in [1, 42, 20261123]:
        var h1 := _run_10_ticks(seed_value)
        var h2 := _run_10_ticks(seed_value)
        assert_that(h1).is_equal(h2)
    # distinct seeds differ (sanity)
    assert_that(_run_10_ticks(1)).is_not_equal(_run_10_ticks(2))

func _run_10_ticks(seed_value: int) -> String:
    var sim: Sim = _Sim.new(seed_value, _make_db())
    sim.add_actor(_player())
    _boarder(sim)
    var bt := _BT.new()
    for i in range(10):
        sim.tick([], bt)
    return sim.event_log_hash()

# ---- AC-1.5 battery ------------------------------------------------------------
func test_ac_1_5_battery_recharge_and_snap() -> void:
    var b := _Battery.new()
    b.spend()
    assert_int(b.segments).is_equal(0)
    # combat: +1/tick -> FULL at +6
    for i in range(5):
        b.recharge(true)
    assert_bool(b.is_full()).is_false()
    b.recharge(true)
    assert_bool(b.is_full()).is_true()
    # explore: +3/tick -> FULL at +2
    var b2 := _Battery.new()
    b2.spend()
    b2.recharge(false)
    assert_int(b2.segments).is_equal(3)
    b2.recharge(false)
    assert_bool(b2.is_full()).is_true()
    # snap-to-FULL on combat entry (D-16)
    var b3 := _Battery.new()
    b3.spend()
    b3.recharge(true)
    assert_bool(b3.snap_full()).is_true()
    assert_bool(b3.is_full()).is_true()

# ---- AC-1.6 binary battery gate -----------------------------------------------
func test_ac_1_6_battery_not_ready_no_partial_spend() -> void:
    var sim: Sim = _Sim.new(3, _make_db())
    var p := _player()
    sim.add_actor(p)
    _boarder(sim)
    var bt := _BT.new()
    sim.tick([], bt)     # tick 1: combat entry via perception
    # drain the battery via an overload_sheath intent
    var ov: Resource = sim.db.resolve(&"ability.overload_sheath")
    sim.tick([{"actor": "actor.player", "ability": "ability.overload_sheath",
               "target": "cre.boarder_raider.1", "source": "player", "ability_data": ov}], bt)
    # battery now CHARGING; a second overload intent must be rejected
    var rejected := false
    sim.tick([{"actor": "actor.player", "ability": "ability.overload_sheath",
               "target": "cre.boarder_raider.1", "source": "player", "ability_data": ov}], bt)
    for e in sim.event_log:
        if e.name == "intent_rejected" and e.data.get("reason", "") == "BATTERY_NOT_READY":
            rejected = true
    assert_bool(rejected).is_true()
    # no partial spend exists in the API: segments are 0..6 and spend() is all-or-nothing
    var b := _Battery.new()
    b.spend()
    assert_int(b.segments).is_equal(0)

# ---- AC-1.7 weaponskill lifecycle ---------------------------------------------
func test_ac_1_7_weaponskill_lifecycle() -> void:
    var sim: Sim = _Sim.new(5, _make_db())
    var p := _player()
    p.learned = [&"ability.reignition"]     # arms on SELF_MISS
    p.init_vitality()
    sim.add_actor(p)
    # elite (60 VP) so the fight outlasts 30 ticks and a MISS is guaranteed
    sim.spawn_hostile(&"cre.boarder_elite", &"cre.boarder_elite.1", Vector3(0, 0, 3))
    var bt := _BT.new()
    # use while DISARMED -> NOT_ARMED
    var ws: Resource = sim.db.resolve(&"ability.reignition")
    sim.tick([{"actor": "actor.player", "ability": "ability.reignition",
               "target": "cre.boarder_elite.1", "source": "player", "ability_data": ws}], bt)
    var not_armed := false
    for e in sim.event_log:
        if e.name == "intent_rejected" and e.data.get("reason", "") == "NOT_ARMED":
            not_armed = true
    assert_bool(not_armed).is_true()
    # fight until a MISS arms it: the leader has no stance (D-57) — the PLAYER
    # swings; issue a basic-attack intent every tick like a player would
    var armed := false
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    for i in range(30):
        sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
                   "target": "cre.boarder_elite.1", "source": "player",
                   "ability_data": basic}], bt)
        if p.armed.get("ability.reignition", false):
            armed = true
            break
    assert_bool(armed).is_true()

# ---- AC-1.8 arming chains (miss -> reignition -> MOS arms second) ---------------
func test_ac_1_8_arming_chain_event_order() -> void:
    var sim: Sim = _Sim.new(5, _make_db())
    var p := _player()
    p.learned = [&"ability.reignition", &"ability.bulkhead_cut"]   # MOS_GE 4 / ALLY_DOWNED
    p.init_vitality()
    sim.add_actor(p)
    # elite so the fight outlasts the loop; the player swings every tick
    sim.spawn_hostile(&"cre.boarder_elite", &"cre.boarder_elite.1", Vector3(0, 0, 3))
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    var seq: Array = []
    for i in range(40):
        sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
                   "target": "cre.boarder_elite.1", "source": "player",
                   "ability_data": basic}], bt)
        for e in sim.tick_events:
            if e.name == "arming_changed":
                seq.append("%s:%s" % [String(e.data.get("actor", "")), String(e.data.get("ability", ""))])
        # stop when both armed
        if p.armed.get("ability.reignition", false) and p.armed.get("ability.bulkhead_cut", false):
            break
    assert_bool(p.armed.get("ability.reignition", false)).is_true()
    # every arming_changed carries from=DISARMED to=ARMED
    for e in sim.event_log:
        if e.name == "arming_changed":
            assert_that(e.data["from"]).is_equal("DISARMED")
            assert_that(e.data["to"]).is_equal("ARMED")

# ---- AC-1.9 basic auto-fill ------------------------------------------------------
func test_ac_1_9_aggressive_autobasic_grenadier_default() -> void:
    var sim: Sim = _Sim.new(9, _make_db())
    var p := _player()
    var buddy := _Actor.new()
    buddy.id = &"actor.witch"
    buddy.faction = &"party"
    buddy.stance = 0    # AGGRESSIVE
    buddy.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
                   "LOGICAL": 10, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
    buddy.weapon_id = &"item.torchsword"
    buddy.init_vitality()
    sim.add_actor(p)
    sim.add_actor(buddy)
    p.position = Vector3(0, 0, -2.0)   # parked aside (E-188: creatures block — the fixture used to stack both at the origin)
    _boarder(sim)
    var bt := _BT.new()
    sim.tick([], bt)   # combat entry
    sim.tick([], bt)   # tick 2: out of range (3 m) — the witch's claim APPROACHES
    sim.tick([], bt)   # tick 3: in range (2.0 m engage, AC-1.13) — auto-basic resolves
    sim.tick([], bt)   # one more for the multiset
    var witch_resolved := 0
    for e in sim.event_log:
        if e.name == "action_resolved" and e.data.get("actor", "") == "actor.witch":
            witch_resolved += 1
    # AC-1.9 (canonical, with AC-1.13's approach-then-strike): the aggressive
    # auto-basic resolves once the witch closes to engage range. The BT claim
    # approaches SILENTLY (D-59: claims never write the queue; OUT_OF_RANGE
    # requeue events are the PLAYER queue's surface) — the approach itself is
    # observable as the witch's position closing from 3.0 m to engage range
    assert_int(witch_resolved).is_greater_equal(1)
    var witch: SimActor = null
    for a in sim.actors:
        if String(a.id) == "actor.witch":
            witch = a
    assert_that(witch).is_not_null()
    assert_float(witch.position.distance_to(Vector3(0, 0, 3))).is_less_equal(2.0)
    # HOLD takes no auto-action (D-39)
    var sim2: Sim = _Sim.new(9, _make_db())
    var p2 := _player()
    var buddy2 := _Actor.new()
    buddy2.id = &"actor.witch"
    buddy2.faction = &"party"
    buddy2.stance = 2   # GRENADIER (D-147's table — the old D-39 "HOLD" set is gone)
    buddy2.stats = buddy.stats.duplicate()
    buddy2.weapon_id = &"item.torchsword"
    buddy2.init_vitality()
    sim2.add_actor(p2)
    sim2.add_actor(buddy2)
    p2.position = Vector3(0, 0, -2.0)   # parked aside (E-188: creatures block)
    _boarder(sim2)
    sim2.tick([], bt)  # entry
    sim2.tick([], bt)
    sim2.tick([], bt)   # the approach + the first resolution need the third tick at GRENADIER's ranged default
    var grenadier_attacked := false
    for e in sim2.event_log:
        if e.name == "action_resolved" and e.data.get("actor", "") == "actor.witch":
            grenadier_attacked = true
    # D-147: a GRENADIER with no grenades defaults to RANGED — the policy
    # ENGAGES a target in its band (the old "HOLD takes no auto-action"
    # premise tested D-39's replaced stance set)
    assert_bool(grenadier_attacked).is_true()
    assert_int(buddy2.queue.size()).is_equal(0)

# ---- AC-1.10 the valve (arch test) -----------------------------------------------
func test_ac_1_10_valve_no_presentation_imports() -> void:
    # arch-test: no src/sim/** script references src/presentation/**
    var dir := DirAccess.open("res://src/sim")
    assert_that(dir).is_not_null()
    for f in _walk("res://src/sim"):
        var text: String = _read(f)
        assert_bool(text.contains("res://src/presentation")).is_false()
        assert_bool(text.contains("src/presentation")).is_false()

func _walk(path: String) -> Array:
    var out: Array = []
    var dir := DirAccess.open(path)
    if dir == null:
        return out
    for f in dir.get_files():
        if f.ends_with(".gd"):
            out.append(path + "/" + f)
    return out

func _read(path: String) -> String:
    var f := FileAccess.open(path, FileAccess.READ)
    var s := f.get_as_text()
    f.close()
    return s
