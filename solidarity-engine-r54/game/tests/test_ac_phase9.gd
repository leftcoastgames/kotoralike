# test_ac_phase9.gd — Phase 9: trees & progression content (Ch3 §4-§8).
# AC-3.5 gates, AC-3.7 starting grants + wireframe, AC-3.9 chain graph,
# AC-3.10 save/restore, D-56 rev 2 auto-level, crossover laterality.
extends GdUnitTestSuite

var _Sim: GDScript = preload("res://src/sim/sim.gd")
var _Actor: GDScript = preload("res://src/sim/sim_actor.gd")
var _BT: GDScript = preload("res://src/sim/companion_bt.gd")

func _db() -> Node:
    var db: Node = load("res://autoload/data_db.gd").new()
    db._ready()
    return db

func _player() -> SimActor:
    var p: SimActor = _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 14, "SPATIAL": 12, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
               "LOGICAL": 13, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
    p.weapon_id = &"item.torchsword"
    p.init_vitality()
    return p

func _companion(cid: String = "actor.witch") -> SimActor:
    var c: SimActor = _Actor.new()
    c.id = StringName(cid)
    c.faction = &"party"
    c.stats = {"PHYSICAL": 12, "SPATIAL": 12, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
               "LOGICAL": 12, "NATURAL": 12, "MUSICAL": 10, "LINGUISTIC": 10}
    c.weapon_id = &"item.torchsword"
    c.init_vitality()
    return c

# ---- AC-3.5: row gates --------------------------------------------------------

func test_row_gate_in_tree_tier_ge() -> void:
    # "M abilities from THIS tree at tier >= T" — any qualifying nodes count
    # (the job-tree shape: depth is what costs, not graph position)
    var db: Node = _db()
    var p: SimActor = _player()
    # soldier tier-1 nodes gate on {in_tree_tier_ge: 0, count: 1}: one
    # soldier tier-0 ability qualifies
    var tree: TreeData = db.resolve(&"tree.soldier")
    assert_that(tree).is_not_null()
    p.learned.append(&"ability.soldier_t0_a")
    var node: Dictionary = tree.node_by_id(&"soldier.t1.a")
    assert_bool(tree.gates_satisfied(node, p)).is_true()
    # a FOREIGN tree's tier-0 does NOT qualify for an in-tree gate
    var p2: SimActor = _player()
    p2.learned.append(&"ability.scientist_t0_a")
    assert_bool(tree.gates_satisfied(node, p2)).is_false()

func test_crossover_gates_lateral() -> void:
    # AC-3.5 + D-48: a crossover's gate NEVER references the donor tree —
    # any_tree_tier_ge counts across ALL trees; content lint agrees
    var db: Node = _db()
    var soldier: TreeData = db.resolve(&"tree.soldier")
    var x: Dictionary = soldier.node_by_id(&"soldier.t3.x_engineer")
    assert_bool(bool(x.get("crossover", false))).is_true()
    var gates: Dictionary = x.get("gates", {})
    assert_bool(gates.has("in_tree_tier_ge")).is_false()   # no donor reference
    # the taker holds scientist nodes — the crossover opens for them
    var taker: SimActor = _player()
    taker.learned.append(&"ability.scientist_t1_a")
    taker.learned.append(&"ability.scientist_t1_b")
    assert_bool(soldier.gates_satisfied(x, taker)).is_true()
    # content lint: zero errors across the registered trees
    var errors: Array = TreeData.validate(db)
    for e in errors:
        print("VALIDATE: ", e)
    assert_int(errors.size()).is_equal(0)

func test_gate_fail_refuses_pick() -> void:
    # a pick whose gate fails is REFUSED (pick stays pending, event emitted)
    var sim: Sim = _Sim.new(101, _db())
    var p: SimActor = _player()
    sim.add_actor(p)
    p.pending_picks.append({"level": 2, "kind": "ability"})
    var ok: bool = Progression.spend_ability_pick(sim, p, &"ability.soldier_t1_a")
    assert_bool(ok).is_false()                       # gate needs 1 tier-0 first
    assert_int(p.pending_picks.size()).is_equal(1)   # the pick stayed
    var refused := false
    for e in sim.event_log:
        if e.name == "pick_refused" and String(e.data.get("reason", "")) == "GATE_FAIL":
            refused = true
    assert_bool(refused).is_true()
    # after learning the tier-0 seed, the gated pick goes through
    p.pending_picks.append({"level": 2, "kind": "ability"})
    p.learned.append(&"ability.soldier_t0_a")
    var ok2: bool = Progression.spend_ability_pick(sim, p, &"ability.soldier_t1_a")
    assert_bool(ok2).is_true()

# ---- AC-3.7: starting grants + the wireframe ----------------------------------

func test_starting_abilities_grant_outside_picks() -> void:
    # D-54: wholesale grants, no pick_spent events, idempotent on repeat
    var sim: Sim = _Sim.new(102, _db())
    var p: SimActor = _player()
    sim.add_actor(p)
    Progression.grant_starting_abilities(sim, p, ["ability.sparking_iron", "ability.reignition"])
    assert_int(p.learned.size()).is_equal(2)
    # idempotent: grant again, nothing doubles
    Progression.grant_starting_abilities(sim, p, ["ability.sparking_iron"])
    assert_int(p.learned.size()).is_equal(2)
    # no pick_spent events — the grants are outside the pick economy
    for e in sim.event_log:
        if e.name == "spend_pick" or e.name == "pick_spent":
            fail("starting grant emitted a pick event")
    # ability_learned events DID fire (source STARTING)
    var learned_events := 0
    for e in sim.event_log:
        if e.name == "ability_learned":
            learned_events += 1
    assert_int(learned_events).is_equal(2)

func test_v1_trees_match_wireframe() -> void:
    # D-55: three trees, ~20 nodes (±1) over tiers 0-5, crossovers only at
    # tiers 2-3, >= 1 per band per tree — the topology lint's assertions,
    # also proven here in-suite (the lint runs in CI too)
    var db: Node = _db()
    var trees: Array = TreeData.all_trees()
    assert_int(trees.size()).is_equal(3)
    for t in trees:
        assert_int(absi(t.nodes.size() - 20)).is_less_equal(1)
        var band_counts := {2: 0, 3: 0}
        var tiers_seen := {}
        for n in t.nodes:
            var tier: int = int(n["tier"])
            tiers_seen[tier] = true
            if bool(n.get("crossover", false)):
                assert_bool(tier >= 2 and tier <= 3).is_true()
                band_counts[tier] += 1
        assert_int(band_counts[2]).is_greater_equal(1)
        assert_int(band_counts[3]).is_greater_equal(1)
        for tier in range(6):
            assert_bool(tiers_seen.has(tier)).is_true()

# ---- AC-3.9: the chain graph ----------------------------------------------------

func test_chain_graph_builds_scripted_chain() -> void:
    # the spec's scripted three-ability chain: miss -> reignition -> use ->
    # SELF_MOS_GE 1 skill. ChainGraph returns exactly the expected nodes and
    # edges (static analysis; nothing mutates)
    var db: Node = _db()
    var p: SimActor = _player()
    p.learned.append(&"ability.basic_strike")
    p.learned.append(&"ability.reignition")
    p.learned.append(&"ability.bulkhead_cut")
    var g: Dictionary = ChainGraph.build(p, db)
    var node_ids: Array = []
    for n in g["nodes"]:
        node_ids.append(String(n["ability_id"]))
    assert_int(node_ids.size()).is_equal(3)
    assert_bool(node_ids.has("ability.reignition")).is_true()
    assert_bool(node_ids.has("ability.bulkhead_cut")).is_true()
    # an edge X->reignition exists for attacking X (reignition arms on
    # SELF_MISS), with the plain-language label key
    var miss_edge := {}
    for e in g["edges"]:
        if String(e["to"]) == "ability.reignition":
            miss_edge = e
    assert_bool(miss_edge.is_empty()).is_false()
    assert_str(String(miss_edge.get("label_key", ""))).is_equal("chain_arms_on_miss")
    # bulkhead_cut's SELF_MOS_GE 4 edge from an attacking sibling
    var mos_edge := {}
    for e in g["edges"]:
        if String(e["to"]) == "ability.bulkhead_cut" and int(e["trigger"]) == ArmingTrigger.Event.SELF_MOS_GE:
            mos_edge = e
    assert_bool(mos_edge.is_empty()).is_false()
    assert_str(String(mos_edge.get("label_key", ""))).is_equal("chain_arms_on_mos_4")

# ---- AC-3.10: save/restore of the progression state ----------------------------

func test_progression_state_round_trips() -> void:
    # learned (ordered), pending picks, spent stat points, armed states —
    # identical after dump/restore
    var sim: Sim = _Sim.new(103, _db())
    var p: SimActor = _player()
    sim.add_actor(p)
    p.pending_picks.append({"level": 2, "kind": "ability"})
    p.learned.append(&"ability.sparking_iron")
    p.learned.append(&"ability.reignition")
    p.armed["ability.reignition"] = true
    var payload: Dictionary = sim.dump()
    var sim2: Sim = _Sim.new(103, _db())
    var p2: SimActor = _player()
    sim2.add_actor(p2)
    sim2.restore(payload)
    var q: SimActor = sim2._find_actor("actor.player")
    assert_that(q).is_not_null()
    assert_int(q.learned.size()).is_equal(p.learned.size())
    assert_str(String(q.learned[0])).is_equal("ability.sparking_iron")   # ORDER survives
    assert_str(String(q.learned[1])).is_equal("ability.reignition")
    assert_int(q.pending_picks.size()).is_equal(1)
    assert_bool(bool(q.armed.get("ability.reignition", false))).is_true()

# ---- D-56 rev 2: companion auto-level ------------------------------------------

func test_auto_level_opt_in_default_off() -> void:
    # default OFF; when off, level-up leaves picks pending; when on, the
    # companion auto-spends with AUTO_LEVEL-tagged events; Captain never
    # auto-levels even when the flag is set
    var sim: Sim = _Sim.new(104, _db())
    var witch: SimActor = _companion()
    sim.add_actor(witch)
    sim.add_actor(_player())
    # default OFF: a level-up leaves the pick pending
    Progression.award_xp(sim, witch, 1000, "QUEST")
    assert_int(witch.pending_picks.size()).is_greater_equal(1)
    var pending_before: int = witch.pending_picks.size()
    # opt in: the next level-up auto-spends
    sim.set_auto_level("actor.witch", true)
    witch.xp = 0
    witch.level = 1
    witch.pending_picks = []
    Progression.award_xp(sim, witch, 2000, "QUEST")
    assert_int(witch.pending_picks.size()).is_equal(0)
    var auto_spends := 0
    for e in sim.event_log:
        if e.name == "spend_pick" and String(e.data.get("source", "")) == "AUTO_LEVEL":
            auto_spends += 1
    assert_int(auto_spends).is_greater_equal(1)
    # the Captain (leader) never auto-levels
    var cap: SimActor = sim._find_actor("actor.player")
    sim.set_auto_level("actor.player", true)
    cap.pending_picks = []
    cap.xp = 0
    cap.level = 1
    Progression.award_xp(sim, cap, 2000, "QUEST")
    assert_int(cap.pending_picks.size()).is_greater_equal(1)

func test_auto_level_follows_recommended_paths() -> void:
    # recommended_for-marked abilities are the auto-level's first choices
    var db: Node = _db()
    var sim: Sim = _Sim.new(105, db)
    var witch: SimActor = _companion()
    sim.add_actor(witch)
    sim.add_actor(_player())
    # mark one soldier tier-0 ability as the witch's signature
    var ab: AbilityData = db.resolve(&"ability.soldier_t0_a")
    ab.recommended_for = [&"actor.witch"]
    sim.set_auto_level("actor.witch", true)
    Progression.award_xp(sim, witch, 1000, "QUEST")
    assert_bool(witch.learned.has(&"ability.soldier_t0_a")).is_true()
    ab.recommended_for = []      # restore content

# ---- grant_action: BASIC already proven (AC-3.8); the tree side ---------------

func test_tree_abilities_resolve_through_db() -> void:
    # every node ability of the three v1 trees resolves in DataDB (content
    # CI's resolution rule, proven in-suite)
    var db: Node = _db()
    var count := 0
    for t in TreeData.all_trees():
        for n in t.nodes:
            var aid := StringName(String(n["ability"]))
            assert_that(db.resolve(aid)).is_not_null()
            count += 1
    assert_int(count).is_greater_equal(57)     # 3 trees x ~20 minus shared? no — 60 unique

func test_companion_join_grants_starting_abilities() -> void:
    # D-54's join side: companion_join builds from the roster seed and
    # grants the identity kit wholesale (the witch's overload_sheath)
    var sim: Sim = _Sim.new(106, _db())
    sim.add_actor(_player())
    var witch: SimActor = PartyLogic.companion_join(sim, &"npc.witch")
    assert_that(witch).is_not_null()
    assert_bool(witch.learned.has(&"ability.overload_sheath")).is_true()
    # no pick events — grants are outside the economy
    for e in sim.event_log:
        if e.name == "spend_pick" or e.name == "pick_spent":
            fail("companion join emitted a pick event")
    # an unknown id returns null (no crash)
    var nobody: SimActor = PartyLogic.companion_join(sim, &"npc.nobody")
    assert_that(nobody).is_null()

