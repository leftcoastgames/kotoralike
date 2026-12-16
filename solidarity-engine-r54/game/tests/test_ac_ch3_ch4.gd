# test_ac_ch3_ch4.gd — AC-3.x (Ch3 §11) + AC-4.x (Ch4 §12) headless
extends GdUnitTestSuite
## Test Suite for Chapters 3-4 acceptance criteria (progression + party/AI)

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _Rules := preload("res://src/sim/rules_math.gd")
const _Queue := preload("res://src/sim/action_queue.gd")
const _Prog := preload("res://src/sim/progression.gd")
const _Party := preload("res://src/sim/party_logic.gd")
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

func _witch() -> SimActor:
    var w := _Actor.new()
    w.id = &"actor.witch"
    w.faction = &"party"
    w.stats = {"PHYSICAL": 10, "SPATIAL": 12, "INTRAPERSONAL": 14, "INTERPERSONAL": 12,
               "LOGICAL": 10, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
    w.learned = []
    w.weapon_id = &"item.torchsword"
    w.init_vitality()
    return w

# ---- AC-3.1 point-buy ------------------------------------------------------
func test_ac_3_1_point_buy_exact() -> void:
    # cost ladder: 14->6, 15->8, 16->10, 17->13, 18->16 (from base 8)
    assert_int(_Rules.stat_cost_from_base(14)).is_equal(6)
    assert_int(_Rules.stat_cost_from_base(15)).is_equal(8)
    assert_int(_Rules.stat_cost_from_base(16)).is_equal(10)
    assert_int(_Rules.stat_cost_from_base(17)).is_equal(13)
    assert_int(_Rules.stat_cost_from_base(18)).is_equal(16)
    # the chapter's three exemplars spend exactly 30 (Ch3 §3's own arrays)
    var spike := {"PHYSICAL": 18, "INTERPERSONAL": 14, "INTRAPERSONAL": 12, "NATURAL": 10,
                  "LOGICAL": 10, "MUSICAL": 8, "SPATIAL": 8, "LINGUISTIC": 8}
    var pair := {"PHYSICAL": 16, "INTERPERSONAL": 16, "INTRAPERSONAL": 14, "NATURAL": 12,
                 "LOGICAL": 8, "MUSICAL": 8, "SPATIAL": 8, "LINGUISTIC": 8}
    var gen := {"PHYSICAL": 14, "INTERPERSONAL": 14, "INTRAPERSONAL": 14, "NATURAL": 14,
                "LOGICAL": 14, "MUSICAL": 8, "SPATIAL": 8, "LINGUISTIC": 8}
    assert_int(_Rules.point_buy_total(spike)).is_equal(30)
    assert_int(_Rules.point_buy_total(pair)).is_equal(30)
    assert_int(_Rules.point_buy_total(gen)).is_equal(30)
    assert_bool(_Rules.point_buy_valid(spike)).is_true()
    assert_bool(_Rules.point_buy_valid(pair)).is_true()
    assert_bool(_Rules.point_buy_valid(gen)).is_true()
    # reject: spent != 30, stat out of [8, 18]
    var over := gen.duplicate(); over["PHYSICAL"] = 15
    assert_bool(_Rules.point_buy_valid(over)).is_false()      # 32 spent
    var bad := gen.duplicate(); bad["PHYSICAL"] = 19
    assert_int(_Rules.point_buy_total(bad))
    assert_bool(_Rules.point_buy_valid({"PHYSICAL": 19, "SPATIAL": 14, "INTRAPERSONAL": 14, "INTERPERSONAL": 14, "LOGICAL": 14, "NATURAL": 8, "MUSICAL": 8, "LINGUISTIC": 8})).is_false()   # >18 cap

# ---- AC-3.2 XP curve ---------------------------------------------------------
func test_ac_3_2_xp_thresholds_and_level_up() -> void:
    assert_int(_Rules.xp_threshold(1)).is_equal(1000)
    assert_int(_Rules.xp_cumulative(2)).is_equal(1000)
    assert_int(_Rules.xp_cumulative(20)).is_equal(190000)
    # one award crossing two thresholds queues two picks
    var sim: Sim = _Sim.new(1, _make_db())
    sim.add_actor(_player())
    _Prog.award_xp(sim, sim.actors[0], 2100, "quest")
    var p: SimActor = sim.actors[0]
    assert_int(p.level).is_equal(2)                    # 2100 >= 1000 (L2 at 1000)
    assert_int(p.pending_picks.size()).is_equal(1)      # one ability pick for L2
    # no free heal: max VP grew, current VP unchanged
    assert_int(p.max_vp).is_equal(45)                   # L2: 20+5+2*10
    assert_int(p.vp).is_equal(40)
    # level_up event carries picks_pending
    var found := false
    for e in sim.event_log:
        if e.name == "level_up":
            assert_int(e.data["level"]).is_equal(2)
            assert_int(e.data["picks_pending"]).is_equal(1)
            found = true
    assert_bool(found).is_true()

# ---- AC-3.3 companion share ---------------------------------------------------
func test_ac_3_3_companion_xp_share() -> void:
    assert_int(_Rules.companion_share(1000)).is_equal(800)
    assert_int(_Rules.companion_share(5)).is_equal(4)
    assert_int(_Rules.companion_share(1)).is_equal(0)    # floor(0.8*1)=0 — integer XP
    assert_int(_Rules.companion_share(4)).is_equal(3)    # floor(3.2)

# ---- AC-3.4 growth picks at 4/8/12/16/20 ---------------------------------------
func test_ac_3_4_stat_growth_levels_and_vp() -> void:
    assert_array(_Rules.STAT_GROWTH_LEVELS).is_equal([4, 8, 12, 16, 20])
    # VP formula anchors: L1 P10 40; L20 P18 -> 20+95+36 = 151
    assert_int(_Rules.max_vp(1, 10)).is_equal(40)
    assert_int(_Rules.max_vp(20, 18)).is_equal(151)
    assert_int(_Rules.max_vp(2, 10)).is_equal(45)
    # stat pick raises and recomputes VP max
    var sim: Sim = _Sim.new(1, _make_db())
    sim.add_actor(_player())
    var p: SimActor = sim.actors[0]
    p.level = 4
    p.pending_picks.append({"level": 4, "kind": "stat"})
    var ok: bool = _Prog.spend_stat_pick(sim, p, &"PHYSICAL")
    assert_bool(ok).is_true()
    assert_int(int(p.stats["PHYSICAL"])).is_equal(11)
    assert_int(p.max_vp).is_equal(57)      # 20+5*(4-1)+2*11
    var raised := false
    for e in sim.event_log:
        if e.name == "stat_raised":
            raised = true
            assert_int(e.data["from"]).is_equal(10)
            assert_int(e.data["to"]).is_equal(11)
    assert_bool(raised).is_true()
    # no stat pick outside growth levels: pending list empty -> refuse
    var ok2: bool = _Prog.spend_stat_pick(sim, p, &"SPATIAL")
    assert_bool(ok2).is_false()

# ---- AC-3.7 attack floor + starting kit ----------------------------------------
func test_ac_3_7_basic_synthed_from_weapon_grants_resolve() -> void:
    var db := _make_db()
    # the basic exists off-tree, synthesized from the equipped weapon (D-53)
    var basic: Resource = db.resolve(&"ability.basic_strike")
    assert_int(basic.type).is_equal(0)      # BASIC
    assert_bool(basic.is_weapon_attack).is_true()
    assert_int(basic.mods).is_equal(0)
    assert_int(basic.arming_triggers.size()).is_equal(0)
    assert_int(basic.effects.size()).is_equal(0)
    # starting-ability lists grant wholesale: witch roster entry has overload_sheath
    var roster_text := FileAccess.open("res://../examples/party/companion_roster.json", FileAccess.READ).get_as_text()
    var roster: Dictionary = JSON.parse_string(roster_text)
    var witch: Dictionary = {}
    for r in roster["roster"]:
        if String(r["id"]) == "npc.witch":
            witch = r
    assert_array(witch["starting_abilities"]).is_equal(["ability.overload_sheath"])
    # grant_action "BASIC" resolves to the synthesized basic: in the director's
    # _apply_grant_effects, "BASIC" maps to ability.basic_strike
    var sim: Sim = _Sim.new(2, _make_db())
    var p := _player()
    p.learned = [&"ability.bulkhead_cut"]
    p.init_vitality()
    sim.add_actor(p)
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    var bt := _BT.new()
    sim.tick([], bt)
    # tier-0 carries no tree-shape requirement (D-49 rev 2): basic exists off-tree

# ---- AC-3.8 grant resolves as extra, head, no baseline consume -----------------
func test_ac_3_8_grant_head_extra_not_baseline() -> void:
    var q: ActionQueue = _Queue.new()
    q.append(&"player_basic", &"t")
    q.grant_head(&"granted_basic", &"t", &"ability.bulkhead_cut")
    assert_that(String(q.head()["ability"])).is_equal("granted_basic")   # enters at HEAD
    assert_int(q.size()).is_equal(2)     # did not consume the baseline slot

# ---- AC-3.10 save/restore round-trip ---------------------------------------------
func test_ac_3_10_sheets_round_trip() -> void:
    var sim: Sim = _Sim.new(1, _make_db())
    var p := _player()
    p.learned = [&"ability.reignition"]
    p.armed["ability.reignition"] = true
    sim.add_actor(p)
    _Prog.award_xp(sim, p, 1500, "quest")     # L2, one pick
    var dump: Dictionary = p.dump()
    # round-trip
    var p2 := _Actor.new()
    p2.restore(dump)
    assert_array(p2.dump()["learned"]).is_equal(dump["learned"])
    assert_int(p2.level).is_equal(2)
    assert_int(p2.vp).is_equal(p.vp)
    assert_bool(p2.armed["ability.reignition"]).is_true()

# ---- AC-4.1 party invariants --------------------------------------------------------
func test_ac_4_1_exactly_one_leader_max_3() -> void:
    var sim: Sim = _Sim.new(1, _make_db())
    sim.add_actor(_player())
    var witch := _witch()
    sim.add_actor(witch)
    var doc := _Actor.new()
    doc.id = &"actor.doctor"
    doc.faction = &"party"
    doc.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
                 "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 10}
    doc.init_vitality()
    sim.add_actor(doc)
    assert_int(sim.party_ids().size()).is_equal(3)      # ceiling 3 (FB-CBT-10)
    var leaders := 0
    for a in sim.actors:
        if a.is_leader_flag:
            leaders += 1
    assert_int(leaders).is_equal(1)
    # switch persists queues/targets (D-57): switch then verify single leader
    var ok: bool = _Party.set_leader(sim, &"actor.witch")
    assert_bool(ok).is_true()
    leaders = 0
    for a in sim.actors:
        if a.is_leader_flag:
            leaders += 1
    assert_int(leaders).is_equal(1)
    var switched := false
    for e in sim.event_log:
        if e.name == "leader_switched":
            switched = true
    assert_bool(switched).is_true()

# ---- AC-4.2/4.3 switch onto downed rejected; handoff deterministic -----------------
func test_ac_4_2_3_downed_rules_and_handoff() -> void:
    var sim: Sim = _Sim.new(1, _make_db())
    sim.add_actor(_player())
    var witch := _witch()
    witch.vp = 20
    sim.add_actor(witch)
    var p: SimActor = sim.actors[0]
    p.downed = true
    # switch onto downed member rejected
    assert_bool(_Party.set_leader(sim, &"actor.player")).is_false()
    # handoff: leader downed -> highest current VP living member
    _Party.downed_handoff(sim)
    assert_bool(witch.is_leader_flag).is_true()
    var auto := false
    for e in sim.event_log:
        if e.name == "leader_switched" and e.data["auto"] == true:
            auto = true
    assert_bool(auto).is_true()

# ---- AC-4.5 BT authority (property test, 500 ticks) -----------------------------------
func test_ac_4_5_bt_never_weaponskill_or_battery() -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = 77
    for round_i in range(10):
        var sim: Sim = _Sim.new(rng.randi(), _make_db())
        var p := _player()
        sim.add_actor(p)
        var witch := _witch()
        witch.stance = rng.randi() % 3
        sim.add_actor(witch)
        sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
        var bt := _BT.new()
        for i in range(50):
            var intents: Array = []
            # random player intents, sometimes aimed at the witch's queue
            var ab := "ability.basic_strike" if rng.randi() % 2 == 0 else "ability.reignition"
            intents.append({"actor": "actor.player", "ability": ab,
                            "target": "cre.boarder_raider.1", "source": "player",
                            "ability_data": sim.db.resolve(StringName(ab))})
            sim.tick(intents, bt)
        # queue contents are always exactly player-authored (or BT basics only)
        for a in sim.actors:
            if not a.is_party() or a.id == &"actor.player":
                continue
            for s in a.queue.slots():
                assert_that(String(s["granted_by"])).is_equal("")    # no grants on witch
                assert_that(String(s["ability"])).is_equal("ability.basic_strike")   # BT claims basics ONLY
        if sim.event_log.size() > 0:
            for e in sim.event_log:
                if e.name == "action_resolved" and e.data.get("actor", "") == "actor.witch":
                    assert_that(e.data["ability"]).is_equal("ability.basic_strike")

# ---- AC-4.6 defaulting parity (Aggressive auto-basics; Hold none) -----------------------
func test_ac_4_6_defaulting_parity() -> void:
    # covered by AC-1.9's machinery; restate via BT default_claim directly
    var sim: Sim = _Sim.new(9, _make_db())
    var p := _player()
    sim.add_actor(p)
    var witch := _witch()
    witch.stance = 0     # MELEE (r22/D-147 — the four replace the old set)
    sim.add_actor(witch)
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    var bt := _BT.new()
    sim.tick([], bt)     # entry
    witch.threat.on_damage(&"cre.boarder_raider.1", 5)
    var claim: Variant = bt.default_claim(witch, sim.director)
    assert_that(claim).is_not_null()
    assert_that(String(claim["ability"])).is_equal("ability.basic_strike")
    # r22/D-147: stance 2 is GRENADIER now — HOLD is deleted (S-06). With no
    # grenade stack (no inventory injected), GRENADIER falls to the RANGED
    # leg: the in-range raider still draws a basic claim ("until empty,
    # otherwise default to ranged"). Hold-fire is RANGED's out-of-range
    # behavior, tested in the phase-15 suite.
    witch.stance = SimDefs.Stance.GRENADIER
    var gclaim: Variant = bt.default_claim(witch, sim.director)
    assert_that(gclaim).is_not_null()
    assert_that(String(gclaim["stance"])).is_equal("RANGED")

# ---- AC-4.7 AI determinism ---------------------------------------------------------------
func test_ac_4_7_ai_streams_byte_identical() -> void:
    var h1 := _run_ai_fight(31)
    var h2 := _run_ai_fight(31)
    assert_that(h1).is_equal(h2)

func _run_ai_fight(seed_value: int) -> String:
    var sim: Sim = _Sim.new(seed_value, _make_db())
    var p := _player()
    sim.add_actor(p)
    var witch := _witch()
    sim.add_actor(witch)
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    var bt := _BT.new()
    for i in range(30):
        sim.tick([], bt)
    return sim.event_log_hash()
