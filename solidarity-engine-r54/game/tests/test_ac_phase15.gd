# test_ac_phase15.gd — the r22 conformance suite I: the four policies (D-147),
# stealth (D-148 rev 2), combat persistence + the disengage (D-149), kill
# credit (F-32), the leader auto-basic (F-11), and the zone-transition break
# (AC-8.2). Headless gdUnit4, house style.
extends GdUnitTestSuite
## Test Suite for the r22 spec conformance pass I

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")
const _WS := preload("res://src/sim/world_services.gd")
const _INV := preload("res://src/sim/items/inventory_service.gd")
const _EQP := preload("res://src/sim/items/equipment_service.gd")

# count-only inventory stub (the GRENADIER policy reads count_of; nothing
# else touches it in those tests)
class _InvStub extends RefCounted:
    var counts := {}
    func count_of(_holder: String, item_id: String) -> int:
        return int(counts.get(item_id, 0))
    func resolve_medical(_u: String, _t: String, _i: String, _s) -> Array:
        return []

func _make_db() -> Node:
    var s: GDScript = load("res://autoload/data_db.gd")
    var n: Node = s.new()
    n._ready()
    # dictionary content registers alongside the .tres set (the composition's
    # bind() does this in the wired game; the bare test dbs must too — the
    # belt generator and the medpac live in item_content)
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

func _fight(seed_value: int = 15) -> Sim:
    var sim: Sim = _Sim.new(seed_value, _make_db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 2))
    return sim

func _quiet_fight(seed_value: int = 15) -> Sim:
    # the guard beyond sight radius (12): no perception entry — stealth and
    # toggle tests need an OUT-of-combat world
    var sim: Sim = _Sim.new(seed_value, _make_db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 20))
    return sim

func _generator_equip(sim: Sim, actor: SimActor) -> void:
    # the REAL services (the fake broke the effective-stat routing —
    # actor.effective() calls through the equipment service). The party
    # acquires the generator (equip's ownership gate), then equips it on the
    # belt: the slot-family validation is part of what's under test (Ch7 §7).
    var inv := _INV.new(sim.db, sim.rng)
    var eqp := _EQP.new(inv, sim.db)
    actor.equipment = eqp
    actor.inventory = inv
    inv.acquire("party", "item.stealth_field_generator", 1, "seed", sim)
    eqp.equip(String(actor.id), "item.stealth_field_generator", "belt", sim)

# ---- AC-2.17: the stealth system (D-148 rev 2) ------------------------------------

func test_stealth_toggle_gates_and_solo() -> void:
    # generator equipped -> HIDDEN + auto-solo; no generator -> BAD_SLOT;
    # in combat -> IN_COMBAT
    var sim := _quiet_fight()
    var p: SimActor = sim.actors[0]
    _generator_equip(sim, p)
    var bt := _BT.new()
    sim.tick([], bt)
    assert_bool(sim.director.in_combat).is_false()
    sim.tick([{"kind": "toggle_stealth", "actor": "actor.player", "source": "player"}], bt)
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.HIDDEN)
    assert_bool(bool(sim._party_meta.get("solo_mode", false))).is_true()   # auto-solo
    var changed := false
    for e in sim.event_log:
        if e.name == "stealth_changed" and String(e.data.get("actor", "")) == "actor.player":
            changed = String(e.data.get("to", "")) == "HIDDEN"
    assert_bool(changed).is_true()
    # an attack intent breaks the mode FIRST (stealth_broken{ACTION}), then
    # combat starts (PLAYER_ATTACK on the distant raider) — "Combat cancels
    # Stealth mode" lands through the action break here
    sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": sim.db.resolve(&"ability.basic_strike")}], bt)
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.VISIBLE)
    var broken_action := false
    for e in sim.event_log:
        if e.name == "stealth_broken" and String(e.data.get("cause", "")) == "ACTION":
            broken_action = true
    assert_bool(broken_action).is_true()
    # in combat now: the toggle refuses IN_COMBAT
    sim.tick([{"kind": "toggle_stealth", "actor": "actor.player", "source": "player"}], bt)
    var refused := false
    for e in sim.tick_events:
        if e.name == "intent_rejected" and String(e.data.get("reason", "")) == "IN_COMBAT":
            refused = true
    assert_bool(refused).is_true()
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.VISIBLE)

func test_stealth_no_generator_refuses() -> void:
    var sim := _quiet_fight()
    var p: SimActor = sim.actors[0]
    p.equipment = _EQP.new(_INV.new(sim.db, sim.rng), sim.db)   # belt slot empty
    var bt := _BT.new()
    sim.tick([], bt)
    sim.tick([{"kind": "toggle_stealth", "actor": "actor.player", "source": "player"}], bt)
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.VISIBLE)
    var refused := false
    for e in sim.event_log:
        if e.name == "intent_rejected" and String(e.data.get("reason", "")) == "BAD_SLOT":
            refused = true
    assert_bool(refused).is_true()

func test_stealth_detection_certain_and_window_boxed() -> void:
    # detection is CERTAIN by construction: hider Interpersonal 18 (+8) vs
    # observer's lower of (Spatial 18, Musical 8) = DC 8 — 3d6+8 >= 8 always.
    # The check fires ONLY at 6-tick boundaries (FB-CLK-11): hide at tick 2,
    # slip into sight, and the first boundary is tick 6 — never earlier.
    var sim: Sim = _Sim.new(15, _make_db())
    var p := _player()
    p.stats["INTERPERSONAL"] = 18
    p.init_vitality()
    _generator_equip(sim, p)
    sim.add_actor(p)
    var guard := sim.spawn_hostile(&"cre.boarder_elite", &"cre.boarder_elite.1", Vector3(0, 0, 20))
    guard.stats["SPATIAL"] = 18
    guard.stats["MUSICAL"] = 8
    guard.init_vitality()
    var bt := _BT.new()
    sim.tick([], bt)   # tick 1 — the guard is beyond sight; no combat
    assert_bool(sim.director.in_combat).is_false()
    sim.tick([{"kind": "toggle_stealth", "actor": "actor.player", "source": "player"}], bt)
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.HIDDEN)
    # slip to 4 m — inside the guard's sight the whole time, HIDDEN: no
    # perception, no combat, and NO check until the boundary
    p.position = guard.position + Vector3(0, 0, -4)
    sim.tick([], bt)   # tick 3
    sim.tick([], bt)   # tick 4
    sim.tick([], bt)   # tick 5
    assert_bool(sim.director.in_combat).is_false()
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.HIDDEN)
    var detected_tick := -1
    for i in range(3):
        sim.tick([], bt)   # ticks 6,7,8
        for e in sim.tick_events:
            if e.name == "stealth_detected":
                detected_tick = int(e.tick)
    assert_int(detected_tick).is_equal(6)     # the window boundary, never earlier
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.VISIBLE)
    var saw_broken := false
    for e in sim.event_log:
        if e.name == "stealth_broken" and String(e.data.get("cause", "")) == "DETECTED":
            saw_broken = true
    assert_bool(saw_broken).is_true()
    # detection published the observer by name
    var observer_ok := false
    for e in sim.event_log:
        if e.name == "stealth_detected" and String(e.data.get("observer", "")) == "cre.boarder_elite.1":
            observer_ok = true
    assert_bool(observer_ok).is_true()

func test_stealth_impossible_detection_stays_hidden() -> void:
    # the mirror case: hider Interpersonal 8 (−2) vs observer lower-of 18 —
    # 3d6−2 >= 18 is impossible; the mode survives every window
    var sim: Sim = _Sim.new(15, _make_db())
    var p := _player()
    p.stats["INTERPERSONAL"] = 8
    p.stats["SPATIAL"] = 8
    p.init_vitality()
    _generator_equip(sim, p)
    sim.add_actor(p)
    var guard := sim.spawn_hostile(&"cre.boarder_elite", &"cre.boarder_elite.1", Vector3(0, 0, 20))
    guard.stats["SPATIAL"] = 18
    guard.stats["MUSICAL"] = 18
    guard.init_vitality()
    var bt := _BT.new()
    sim.tick([], bt)
    sim.tick([{"kind": "toggle_stealth", "actor": "actor.player", "source": "player"}], bt)
    p.position = guard.position + Vector3(0, 0, -4)
    for i in range(18):    # three full windows at close range
        sim.tick([], bt)
    assert_bool(sim.director.in_combat).is_false()
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.HIDDEN)
    var any_detection := false
    for e in sim.event_log:
        if e.name == "stealth_detected":
            any_detection = true
    assert_bool(any_detection).is_false()

func test_stealth_hidden_not_perceived_no_combat() -> void:
    # a HIDDEN party actor never opens combat by proximity (perception.gd's
    # filter): toggling hidden on the SAME tick as walking past the guard
    # does not start the fight
    var sim := _quiet_fight()
    var p: SimActor = sim.actors[0]
    _generator_equip(sim, p)
    var bt := _BT.new()
    sim.tick([{"kind": "toggle_stealth", "actor": "actor.player", "source": "player"}], bt)
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.HIDDEN)
    # now stand NEXT to the guard for five ticks — unseen
    for a in sim.actors:
        if not a.is_party():
            p.position = a.position + Vector3(0, 0, -1)
    for i in range(5):
        sim.tick([], bt)
    assert_bool(sim.director.in_combat).is_false()

# ---- AC-2.18: the disengage (D-149) ------------------------------------------------

func test_disengage_untargets_combat_persists() -> void:
    var sim := _fight()
    var p: SimActor = sim.actors[0]
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    sim.tick([], bt)   # perception entry
    assert_bool(sim.director.in_combat).is_true()
    # target the raider, then disengage: untargeted{actor}, NO combat_ended,
    # and the fight keeps resolving (the hostile's arbitration still lands)
    sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": basic}], bt)
    assert_str(String(p.current_target)).is_equal("cre.boarder_raider.1")
    sim.tick([{"kind": "untarget", "actor": "actor.player", "source": "player"}], bt)
    assert_str(String(p.current_target)).is_equal("")
    var saw_untargeted := false
    var saw_end := false
    for e in sim.event_log:
        if e.name == "untargeted" and String(e.data.get("actor", "")) == "actor.player":
            saw_untargeted = true
        if e.name == "combat_ended":
            saw_end = true
    assert_bool(saw_untargeted).is_true()
    assert_bool(saw_end).is_false()          # the disengage never ends combat
    assert_bool(sim.director.in_combat).is_true()
    # pursuit continues: over the next ticks the fight still resolves actions
    var still_fighting := false
    for i in range(4):
        sim.tick([], bt)
        for e in sim.tick_events:
            if e.name == "action_resolved":
                still_fighting = true
        if not sim.director.in_combat:
            break
    assert_bool(still_fighting).is_true()

# ---- AC-2.19: the leader auto-basic + the default stance (F-11/D-147) --------------

func test_leader_auto_basic_and_default_stance_on_switch() -> void:
    var sim := _fight()
    var p: SimActor = sim.actors[0]
    var witch := _witch()
    sim.add_actor(witch)
    var bt := _BT.new()
    sim.tick([], bt)   # entry (perception)
    # seed the threat lead (mutual damage usually builds it; a no-intent
    # fight starts cold) — the fallback reads "highest-threat"
    p.threat.on_damage(&"cre.boarder_raider.1", 5)
    # F-11: the idle leader auto-basics — no intents, empty queue, and the
    # leader's basic still resolves (KotOR's Default Attack for the player)
    var leader_resolved := false
    for i in range(4):
        sim.tick([], bt)
        for e in sim.tick_events:
            if e.name == "action_resolved" and String(e.data.get("actor", "")) == "actor.player":
                leader_resolved = true
        if not sim.director.in_combat:
            break
    assert_bool(leader_resolved).is_true()
    # cycle leadership: the ex-leader takes the WEAPON-APPROPRIATE default
    # stance (the torchsword is melee-tagged -> MELEE, never GRENADIER/SUPPORT)
    if sim.director.in_combat:
        sim.director.exit_combat("VICTORY", sim.tick_index)
        sim.state = "EXPLORATION"
    witch.vp = witch.max_vp
    sim.tick([{"kind": "cycle_leader", "actor": "actor.player", "source": "player"}], bt)
    assert_bool(witch.is_leader_flag).is_true()
    assert_int(p.stance).is_equal(SimDefs.Stance.MELEE)   # torchsword = melee
    var switched := false
    for e in sim.event_log:
        if e.name == "leader_switched" and String(e.data.get("to", "")) == "actor.witch":
            switched = true
    assert_bool(switched).is_true()

# ---- AC-2.6: kill credit = the resolving action's actor (F-32) ----------------------

func test_kill_credit_attacker_first_ledger_fallback() -> void:
    var sim := _fight()
    var bt := _BT.new()
    sim.tick([], bt)
    var director := sim.director
    var witch := _witch()
    sim.add_actor(witch)
    # the ledger says the witch dealt far more cumulative damage…
    director._damage_ledger["cre.boarder_raider.1"] = {"actor.witch": 999, "actor.player": 1}
    # …but the PLAYER's action resolves the kill: the killer is the attacker
    var raider: SimActor = null
    for a in sim.actors:
        if String(a.id) == "cre.boarder_raider.1":
            raider = a
    assert_that(raider).is_not_null()
    assert_str(director._kill_credit_for("cre.boarder_raider.1", sim.actors[0])).is_equal("actor.player")
    # no resolving action (environment death): the ledger winner takes it
    assert_str(director._kill_credit_for("cre.boarder_raider.1", null)).is_equal("actor.witch")
    # SELF_KILL when nobody contributed at all
    director._damage_ledger["cre.boarder_raider.1"] = {}
    assert_str(director._kill_credit_for("cre.boarder_raider.1", null)).is_equal("SELF_KILL")

# ---- AC-2.7: the four policies (D-147) ----------------------------------------------

func test_policy_melee_claims_armed_weaponskill() -> void:
    var sim := _fight()
    var witch := _witch()
    witch.stance = SimDefs.Stance.MELEE
    witch.armed["ability.bulkhead_cut"] = true
    sim.add_actor(witch)
    var bt := _BT.new()
    sim.tick([], bt)   # entry
    witch.threat.on_damage(&"cre.boarder_raider.1", 5)
    var claim: Variant = bt.default_claim(witch, sim.director)
    assert_that(claim).is_not_null()
    # "use melee abilities whenever they arm" — the armed weaponskill wins
    assert_that(String(claim["ability"])).is_equal("ability.bulkhead_cut")
    assert_that(String(claim["stance"])).is_equal("MELEE")

func test_policy_ranged_holds_fire_out_of_range() -> void:
    var sim := _fight()
    var archer := _witch()
    archer.id = &"actor.doctor"
    archer.stance = SimDefs.Stance.RANGED
    sim.add_actor(archer)
    var bt := _BT.new()
    sim.tick([], bt)
    # the raider starts at 2 m from the player — park the archer far away and
    # push the raider out of the band too: hold fire (never chase)
    archer.position = Vector3(0, 0, 30)
    for a in sim.actors:
        if not a.is_party():
            a.position = Vector3(50, 0, 0)
    archer.threat.entries().clear()
    var claim: Variant = bt.default_claim(archer, sim.director)
    assert_that(claim).is_null()      # RANGED never chases — hold fire
    # in range: the basic claim lands and the stance tag says RANGED
    archer.position = Vector3(0, 0, 8)
    for a in sim.actors:
        if not a.is_party():
            a.position = Vector3(0, 0, 0)
    archer.threat.on_damage(&"cre.boarder_raider.1", 5)
    var claim2: Variant = bt.default_claim(archer, sim.director)
    assert_that(claim2).is_not_null()
    assert_that(String(claim2["stance"])).is_equal("RANGED")

func test_policy_grenadier_best_cluster_never_allies() -> void:
    var sim: Sim = _Sim.new(15, _make_db())
    var p := _player()
    p.position = Vector3(0, 0, 10)
    sim.add_actor(p)
    var gren := _witch()
    gren.id = &"actor.commissar"
    gren.stance = SimDefs.Stance.GRENADIER
    gren.position = Vector3(0, 0, 5)
    var inv := _InvStub.new()
    inv.counts["item.frag_grenade"] = 3
    gren.inventory = inv
    sim.add_actor(gren)
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.g1", Vector3(0, 0, 0))
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.g2", Vector3(1, 0, 0))
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.lonely", Vector3(30, 0, 0))
    var bt := _BT.new()
    sim.tick([], bt)   # entry (perception — the player is within sight)
    assert_bool(sim.director.in_combat).is_true()
    # the cluster (g1+g2, 2 covered, zero allies in the 3 m blast) beats the
    # lonely one — the grenadier itself stands 5 m clear
    var claim: Variant = bt.default_claim(gren, sim.director)
    assert_that(claim).is_not_null()
    assert_that(String(claim["ability"])).is_equal("item.frag_grenade")
    assert_that(String(claim["target"]) in ["cre.g1", "cre.g2"]).is_true()
    # an ally standing in the cluster KILLS the throw: never friendly fire by
    # policy — the lonely cluster (1 covered, 0 allies) becomes the pick
    var ally := _witch()
    ally.id = &"actor.doctor"
    ally.position = Vector3(0.5, 0, 0)
    sim.add_actor(ally)
    var claim2: Variant = bt.default_claim(gren, sim.director)
    assert_that(claim2).is_not_null()
    assert_that(String(claim2["target"])).is_equal("cre.lonely")
    # EVERY cluster is ally-covered -> hold the grenade (null claim)
    p.position = Vector3(30, 0, 1)      # the player covers the lonely one
    var claim3: Variant = bt.default_claim(gren, sim.director)
    assert_that(claim3).is_null()
    # stack empty -> "otherwise default to ranged": the in-range basic
    inv.counts["item.frag_grenade"] = 0
    var claim4: Variant = bt.default_claim(gren, sim.director)
    assert_that(claim4).is_not_null()
    assert_that(String(claim4["stance"])).is_equal("RANGED")

func test_policy_support_medpac_threshold_and_resolution() -> void:
    # the raider stands beyond every range: combat opens by the player's
    # attack intent (PLAYER_ATTACK) and the raider's counter-attacks stay
    # approach-intents — the medpac's heal is the only VP delta to observe
    var sim := _quiet_fight()
    var p: SimActor = sim.actors[0]
    var doc := _witch()
    doc.id = &"actor.doctor"
    doc.stance = SimDefs.Stance.SUPPORT
    var inv := _INV.new(sim.db, sim.rng)
    inv.acquire("party", "item.medpac", 5, "seed", sim)
    doc.inventory = inv
    sim.add_actor(doc)
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": basic}], bt)
    assert_bool(sim.director.in_combat).is_true()
    # the leader at 40% VP is below FB-CBT-30 (0.90): the SUPPORT claim is a
    # medpac on the neediest ally
    p.vp = int(0.4 * p.max_vp)
    var claim: Variant = bt.default_claim(doc, sim.director)
    assert_that(claim).is_not_null()
    assert_that(String(claim["kind"])).is_equal("use_item")
    assert_that(String(claim["ability"])).is_equal("item.medpac")
    assert_that(String(claim["target"])).is_equal("actor.player")
    # the claim resolves through the item pipeline: heal lands, stack drops
    var vp_before := p.vp
    sim.tick([], bt)   # phase 4 claims, phase 5 resolves
    var healed := false
    for e in sim.tick_events:
        if e.name == "item_used" and String(e.data.get("target", "")) == "actor.player":
            healed = true
    assert_bool(healed).is_true()
    assert_int(p.vp).is_greater(vp_before)
    assert_int(inv.count_of("party", "item.medpac")).is_equal(4)
    # everyone healthy -> "only attack if no qualifying support action": the
    # claim becomes the attack leg (the player's far target is out of band —
    # the nearest-in-range check has no candidate either; feed threat so the
    # fallback basic lands) — assert the CLAIM shape flips to the attack leg
    p.vp = p.max_vp
    for a in sim.actors:
        if not a.is_party():
            a.position = Vector3(0, 0, 8)
    doc.threat.on_damage(&"cre.boarder_raider.1", 5)
    var claim2: Variant = bt.default_claim(doc, sim.director)
    assert_that(claim2).is_not_null()
    assert_that(String(claim2["ability"])).is_equal("ability.basic_strike")

func test_policy_player_queue_overrides() -> void:
    var sim := _fight()
    var witch := _witch()
    witch.stance = SimDefs.Stance.MELEE
    sim.add_actor(witch)
    var bt := _BT.new()
    sim.tick([], bt)
    witch.threat.on_damage(&"cre.boarder_raider.1", 5)
    witch.queue.append(&"ability.basic_strike", &"cre.boarder_raider.1")
    # PlayerOwnsThisTick: a non-empty queue yields — the BT fills silence only
    assert_that(bt.default_claim(witch, sim.director)).is_null()

# ---- AC-8.2: the zone-transition combat break (D-149) -------------------------------

func test_area_transition_gate_and_reset_on_reentry() -> void:
    var ws := _WS.new()
    var db := _make_db()
    var sim: Sim = _Sim.new(20261124, db)
    sim.db = db
    ws.bind(sim, db)
    var p := _player()
    var witch := _witch()
    sim.add_actor(p)
    sim.add_actor(witch)
    var bt := _BT.new()
    # load the bunk room: the party lands at the entry, the raider at its
    # spawn (2.5, 1.5) — perception opens the fight
    var evs: Array = ws.world.transition_to(sim, ws, "spire.bunk_room", "entry_from_corridor")
    assert_int(evs.size()).is_greater(0)
    sim.tick([], bt)
    assert_bool(sim.director.in_combat).is_true()
    # rough the raider up (alive, damaged — it must NOT be in the diff)
    var raider: SimActor = null
    for a in sim.actors:
        if String(a.id) == "raider_bunk":
            raider = a
    assert_that(raider).is_not_null()
    var full_vp := raider.vp
    raider.vp = maxi(1, int(raider.vp * 0.3))
    var spawn_pos: Vector3 = raider.position
    # straggler blocks the mid-combat exit: the witch is far from the leader
    witch.position = Vector3(12, 0, 12)
    var refused: Array = ws.world.transition_to(sim, ws, "spire.corridor", "entry_from_bunk")
    var saw_refusal := false
    for e in refused:
        if e.name == "intent_rejected" and String(e.data.get("reason", "")) == "PARTY_NOT_GATHERED":
            saw_refusal = true
    assert_bool(saw_refusal).is_true()
    assert_bool(sim.director.in_combat).is_true()    # still fighting
    # gather (both within the activation radius) -> the break publishes
    witch.position = p.position + Vector3(1, 0, 0)
    var escaped: Array = ws.world.transition_to(sim, ws, "spire.corridor", "entry_from_bunk")
    var saw_area_exit := false
    for e in escaped:
        if e.name == "combat_ended" and String(e.data.get("outcome", "")) == "AREA_TRANSITION":
            saw_area_exit = true
    assert_bool(saw_area_exit).is_true()
    assert_bool(sim.director.in_combat).is_false()
    # re-enter: the living raider is back in its ORIGINAL state — spawn
    # position, full VP (the diff's kills/loots persist; O-10, confirmed)
    ws.world.transition_to(sim, ws, "spire.bunk_room", "entry_from_corridor")
    var raider2: SimActor = null
    for a in sim.actors:
        if String(a.id) == "raider_bunk":
            raider2 = a
    assert_that(raider2).is_not_null()
    assert_int(raider2.vp).is_equal(full_vp)
    assert_bool(raider2.position.is_equal_approx(spawn_pos)).is_true()

func _event_names(evs: Array) -> Array:
    var out: Array = []
    for e in evs:
        out.append(String(e.name))
    return out
