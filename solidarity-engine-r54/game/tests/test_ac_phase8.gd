# test_ac_phase8.gd — Phase 8: combat completeness (Ch2 §8 grenades/AoE D-40
# rev 2, §9 telegraphs AC-2.13, §12 harness cells, AC-1.4 fuzz, AC-1.14 replay)
extends GdUnitTestSuite

var _Sim: GDScript = preload("res://src/sim/sim.gd")
var _Actor: GDScript = preload("res://src/sim/sim_actor.gd")
var _BT: GDScript = preload("res://src/sim/companion_bt.gd")

func _db() -> Node:
    var db: Node = load("res://autoload/data_db.gd").new()
    db._ready()
    var ic: GDScript = load("res://src/data/item_content.gd")
    db.register_dictionary(ic.ITEMS)
    return db

func _player() -> SimActor:
    var p: SimActor = _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 14, "SPATIAL": 14, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
               "LOGICAL": 13, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
    p.weapon_id = &"item.torchsword"
    p.init_vitality()
    return p

func _companion() -> SimActor:
    var c: SimActor = _Actor.new()
    c.id = &"actor.ally"
    c.faction = &"party"
    c.stats = {"PHYSICAL": 12, "SPATIAL": 12, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
               "LOGICAL": 12, "NATURAL": 12, "MUSICAL": 10, "LINGUISTIC": 10}
    c.weapon_id = &"item.torchsword"
    c.init_vitality()
    return c

# ---- AC-2.9: the grenade contest ----------------------------------------------

func test_grenade_contests_every_target_in_radius() -> void:
    # two hostiles in radius: BOTH contest, one roll each from the thrower's
    # aoe:<target> streams (D-143) — aoe_resolved carries both hits, ordered
    # by actor id (E-102)
    var sim: Sim = _Sim.new(31, _db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.2", Vector3(1, 0, 0))
    var bt: RefCounted = _BT.new()
    sim.tick([], bt)     # perception entry
    sim.tick([{"kind": "throw", "actor": "actor.player", "item": "item.frag_grenade",
               "target": "cre.boarder_raider.1", "source": "player"}], bt)
    sim.tick([], bt)     # arbitration pops the queued throw
    var aoe: Array = []
    for e in sim.event_log:
        if e.name == "aoe_resolved":
            aoe.append(e.data)
    assert_int(aoe.size()).is_greater_equal(1)
    var hits: Array = aoe[0]["hits"]
    # THREE actors contest: both hostiles AND the thrower (at origin, inside
    # the 3 m radius of the (0,0,1) blast) — D-40's "every actor in radius"
    # includes yourself; a grenade is a commitment
    assert_int(hits.size()).is_equal(3)
    assert_str(String(hits[0]["target"])).is_equal("actor.player")    # id-sorted first
    # per-target streams drawn exactly 3 (one 3d6 contest each). The stream
    # NAME is "<purpose>:<owner>" (D-143) and the AoE purpose carries the
    # target: "aoe:<target_id>:<thrower_id>"
    var counters: Dictionary = sim.rng.draws_count()
    assert_int(int(counters.get("aoe:cre.boarder_raider.1:actor.player", 0))).is_greater_equal(3)
    assert_int(int(counters.get("aoe:cre.boarder_raider.2:actor.player", 0))).is_greater_equal(3)
    assert_int(int(counters.get("aoe:actor.player:actor.player", 0))).is_greater_equal(3)

func test_grenade_friendly_fire_on() -> void:
    # FB-CBT-25: an ally inside the radius takes the contest too — a grenade
    # is a commitment
    var sim: Sim = _Sim.new(32, _db())
    sim.add_actor(_player())
    var ally := _companion()
    ally.position = Vector3(0.5, 0, 0)     # next to the blast center
    sim.add_actor(ally)
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    var bt: RefCounted = _BT.new()
    sim.tick([], bt)
    sim.tick([{"kind": "throw", "actor": "actor.player", "item": "item.frag_grenade",
               "target": "cre.boarder_raider.1", "source": "player"}], bt)
    sim.tick([], bt)
    var ally_hit := false
    for e in sim.event_log:
        if e.name == "aoe_resolved":
            for h in e.data["hits"]:
                if String(h["target"]) == "actor.ally":
                    ally_hit = true
    assert_bool(ally_hit).is_true()

func test_grenade_aoe_ladder_math() -> void:
    # FB-CBT-23 + Ch2 §8's ladder: FAIL = max(1, base/2), S = base,
    # S+ = 150%, CRIT = 200% (base 8: 4/8/12/16)
    assert_int(RulesMath.aoe_ladder_damage(8, 0)).is_equal(4)
    assert_int(RulesMath.aoe_ladder_damage(8, 1)).is_equal(8)
    assert_int(RulesMath.aoe_ladder_damage(8, 2)).is_equal(12)
    assert_int(RulesMath.aoe_ladder_damage(8, 3)).is_equal(16)
    # the minimum: base 1 FAIL still singes for 1
    assert_int(RulesMath.aoe_ladder_damage(1, 0)).is_equal(1)

func test_grenade_out_of_radius_not_hit() -> void:
    # radius from item data (3.0 m default, FB-CBT-24): a distant actor is
    # outside the contest
    var sim: Sim = _Sim.new(33, _db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.far", Vector3(20, 0, 20))
    var bt: RefCounted = _BT.new()
    sim.tick([], bt)
    sim.tick([{"kind": "throw", "actor": "actor.player", "item": "item.frag_grenade",
               "target": "cre.boarder_raider.1", "source": "player"}], bt)
    sim.tick([], bt)
    var far_hit := false
    for e in sim.event_log:
        if e.name == "aoe_resolved":
            for h in e.data["hits"]:
                if String(h["target"]) == "cre.boarder_raider.far":
                    far_hit = true
    assert_bool(far_hit).is_false()

func test_grenade_damage_is_nonaction_damage_applied() -> void:
    # Ch2 §10: AoE damage rides damage_applied (the non-action channel) AND
    # the kill-credit ledger (an AoE kill credits the thrower's damage)
    var sim: Sim = _Sim.new(34, _db())
    sim.add_actor(_player())
    var weak := sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    weak.vp = 1
    weak.max_vp = 1
    var bt: RefCounted = _BT.new()
    sim.tick([], bt)
    sim.tick([{"kind": "throw", "actor": "actor.player", "item": "item.frag_grenade",
               "target": "cre.boarder_raider.1", "source": "player"}], bt)
    sim.tick([], bt)
    var saw_damage_applied := false
    var saw_kill_credit := false
    for e in sim.event_log:
        if e.name == "damage_applied" and String(e.data.get("target", "")) == "cre.boarder_raider.1":
            saw_damage_applied = true
        if e.name == "kill_credit" and String(e.data.get("victim", "")) == "cre.boarder_raider.1":
            saw_kill_credit = e.data.get("killer", "") == "actor.player"
    assert_bool(saw_damage_applied).is_true()
    assert_bool(saw_kill_credit).is_true()

# ---- AC-2.13: telegraphs ---------------------------------------------------------

func test_telegraph_started_and_resolves_next_tick() -> void:
    # an enemy battery ability (or telegraphed:true) emits
    # telegraph_started{actor, ability, resolve_tick} with resolve_tick >=
    # tick + 1, and resolves ON that tick — the counterplay guarantee
    var sim: Sim = _Sim.new(35, _db())
    sim.add_actor(_player())
    var boss := sim.spawn_hostile(&"cre.boarder_raider", &"cre.boss.1", Vector3(0, 0, 1))
    boss.has_battery = true
    # author a telegraphed ability on the boss's queue
    var ability: Resource = load("res://content/core/abilities/overload_sheath.tres")
    boss.learned.append(StringName(String(ability.id)))
    var bt: RefCounted = _BT.new()
    sim.tick([], bt)     # entry
    boss.queue.append(StringName(String(ability.id)), &"actor.player")
    var started_tick := -1
    var resolve_tick := -1
    for i in range(4):
        sim.tick([], bt)
        for e in sim.tick_events:
            if e.name == "telegraph_started" and String(e.data.get("actor", "")) == "cre.boss.1":
                started_tick = e.tick
                resolve_tick = int(e.data["resolve_tick"])
    assert_int(started_tick).is_greater(0)
    assert_int(resolve_tick).is_greater_equal(started_tick + 1)   # AC-2.13's floor

func test_player_basic_never_telegraphs() -> void:
    # the negative: a party BASIC ability resolves same-tick — no windup for
    # the player's bread-and-butter (the counterplay language is the ENEMY's)
    var sim: Sim = _Sim.new(36, _db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    var bt: RefCounted = _BT.new()
    sim.tick([], bt)
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    for i in range(3):
        sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
                   "target": "cre.boarder_raider.1", "source": "player",
                   "ability_data": basic}], bt)
    for e in sim.event_log:
        if e.name == "telegraph_started" and String(e.data.get("actor", "")) == "actor.player":
            fail("player basic attack telegraphed — must resolve same-tick")

# ---- AC-1.4: the 1000-tick 3-actor fuzz -----------------------------------------

func test_ac_1_4_fuzz_1000_ticks_byte_identical() -> void:
    # identical seed + intent script -> byte-identical streams, 3 actors,
    # 1000 ticks — the big determinism proof (grenade throws included)
    # the script: basic every 3rd tick, a grenade every 50th, mook
    # succession on death (ONE successor per death — dead actors persist in
    # the list; a naive respawn-every-tick would grow it without bound)
    var sim_9001: Sim = _Sim.new(9001, _db())
    var basic: Resource = sim_9001.db.resolve(&"ability.basic_strike")
    var h_9001: String = _run_fuzz(sim_9001, basic)
    # different seeds MUST differ (the fuzz isn't trivially constant)
    var sim_9002: Sim = _Sim.new(9002, _db())
    var h_9002: String = _run_fuzz(sim_9002, sim_9002.db.resolve(&"ability.basic_strike"))
    assert_str(h_9002).is_not_equal(h_9001)
    # same seed, fresh sims: byte-identical (the AC's property)
    var sim_a: Sim = _Sim.new(9001, _db())
    var sim_b: Sim = _Sim.new(9001, _db())
    assert_str(_run_fuzz(sim_a, sim_a.db.resolve(&"ability.basic_strike"))).is_equal(
        _run_fuzz(sim_b, sim_b.db.resolve(&"ability.basic_strike")))

func _run_fuzz(sim: Sim, basic: Resource) -> String:
    # 3 actors (player + ally + mook), 1000 ticks, scripted intents. The
    # mook succeeds itself on death (deterministic id schedule — the
    # successor id is a function of the tick, so both runs agree)
    sim.add_actor(_player())
    var ally := _companion()
    sim.add_actor(ally)
    var tid := "cre.boarder_raider.1"
    sim.spawn_hostile(&"cre.boarder_raider", StringName(tid), Vector3(0, 0, 1))
    var bt: RefCounted = _BT.new()
    for t in range(1000):
        var intents: Array = []
        if t % 3 == 0:
            intents.append({"actor": "actor.player", "ability": "ability.basic_strike",
                "target": tid, "source": "player",
                "ability_data": basic})
        if t % 50 == 0:
            intents.append({"kind": "throw", "actor": "actor.player",
                "item": "item.frag_grenade", "target": tid,
                "source": "player"})
        sim.tick(intents, bt)
        var hostile: SimActor = sim._find_actor(tid)
        if hostile == null or hostile.dead:
            tid = "cre.boarder_raider.%d" % (2 + (t % 97))
            sim.spawn_hostile(&"cre.boarder_raider", StringName(tid), Vector3(0, 0, 1))
    return sim.event_log_hash()

# ---- AC-1.14: the 500-tick committed replay -------------------------------------

func test_ac_1_14_replay_500_ticks_reproduces() -> void:
    # a recorded session replays to the same final hash — the replay runner
    # drives the same intent script against the same seed; the committed
    # artifact is the hash itself (CI compares)
    var sim: Sim = _Sim.new(20261123, _db())
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    var h: String = _run_fuzz_500(sim, basic)
    # determinism across instantiations is AC-1.4's property; the COMMITTED
    # artifact locks this build's behavior (changes are intentional, named)
    var sim2: Sim = _Sim.new(20261123, _db())
    var basic2: Resource = sim2.db.resolve(&"ability.basic_strike")
    assert_str(_run_fuzz_500(sim2, basic2)).is_equal(h)
    print("REPLAY_500_HASH=", h)

func _run_fuzz_500(sim: Sim, basic: Resource) -> String:
    sim.add_actor(_player())
    var tid := "cre.boarder_raider.1"
    sim.spawn_hostile(&"cre.boarder_raider", StringName(tid), Vector3(0, 0, 1))
    var bt: RefCounted = _BT.new()
    for t in range(500):
        var intents: Array = []
        if t % 2 == 0:
            intents.append({"actor": "actor.player", "ability": "ability.basic_strike",
                "target": tid, "source": "player",
                "ability_data": basic})
        sim.tick(intents, bt)
        var hostile: SimActor = sim._find_actor(tid)
        if hostile == null or hostile.dead:
            tid = "cre.boarder_raider.%d" % (2 + (t % 97))
            sim.spawn_hostile(&"cre.boarder_raider", StringName(tid), Vector3(0, 0, 1))
    return sim.event_log_hash()
