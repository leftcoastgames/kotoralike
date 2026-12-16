# test_ac_phase22.gd — the r43 combat-effect pipeline proofs: the hybrid
# heal-on-attack (E-167). A damage+HEAL crossover riding the attack
# pipeline heals its CASTER on a damaging hit (KotOR's Drain Life
# discipline: strike the enemy, the caster heals), with the support
# path's exact discipline — VP clamped below max, D-42 threat-on-heal,
# the heal_applied event in the same shape, the battery spent first.
extends GdUnitTestSuite
## Test Suite for r43 — the hybrid heal-on-attack pipeline

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")

const PLAYER := "actor.player"
const HYBRID := "ability.scientist_t2_x_engineer"      # Borrowed Vigor: dmg 6 + HEAL 4
const PURE_HEAL := "ability.scientist_t0_b"            # Field Patch: pure heal 6

# ---- the hybrid heals its caster on a damaging hit --------------------------------------

func test_hybrid_heals_the_caster_on_hit() -> void:
    # Borrowed Vigor resolves through the attack pipeline: the battery
    # spends, the enemy takes damage, the CASTER heals 4 (the effect's
    # amount), heal_applied carries the caster as BOTH actor and target
    var sim := _fight()
    var p: SimActor = sim.actors[0]
    p.learned.append(&"ability.scientist_t2_x_engineer")
    var hybrid: Resource = sim.db.resolve(&"ability.scientist_t2_x_engineer")
    p.vp = p.max_vp - 8          # hurt: room for the full rider
    var vp_before := p.vp
    sim.tick([{"actor": PLAYER, "ability": HYBRID,
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": hybrid}], _BT.new())
    var resolved := _events_named(sim, "action_resolved")
    assert_int(resolved.size()).is_equal(1)
    assert_int(int(resolved[0].data.get("damage", 0))).is_greater_equal(6)
    var healed := _events_named(sim, "heal_applied")
    assert_int(healed.size()).is_equal(1)
    assert_str(String(healed[0].data.get("actor", ""))).is_equal(PLAYER)
    assert_str(String(healed[0].data.get("target", ""))).is_equal(PLAYER)   # the caster
    assert_int(int(healed[0].data.get("amount", 0))).is_equal(4)
    assert_str(String(healed[0].data.get("ability", ""))).is_equal(HYBRID)
    assert_int(p.vp - vp_before).is_equal(4)     # VP rose exactly the rider
    assert_bool(p.battery.is_full()).is_false()  # D-14: the binary spent

func test_hybrid_heal_fires_on_the_killing_blow() -> void:
    # the drain completes even when the strike kills — the hit dealt
    # damage, the rider lands, THEN the death cascade runs
    var sim := _fight()
    var p: SimActor = sim.actors[0]
    p.learned.append(&"ability.scientist_t2_x_engineer")
    var hybrid: Resource = sim.db.resolve(&"ability.scientist_t2_x_engineer")
    p.vp = p.max_vp - 8
    sim.actors[1].vp = 1          # any hit kills
    sim.tick([{"actor": PLAYER, "ability": HYBRID,
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": hybrid}], _BT.new())
    assert_int(_events_named(sim, "actor_died").size()).is_equal(1)
    assert_int(_events_named(sim, "heal_applied").size()).is_equal(1)
    assert_int(p.vp).is_equal(p.max_vp - 4)

func test_hybrid_full_vp_mirrors_the_support_discipline() -> void:
    # the support path's exact quirk, mirrored deliberately: at full VP
    # the number does not rise, but the event and the threat entry STILL
    # fire — one heal semantics everywhere (HUD/ledger/replay never see
    # two kinds of heal)
    var sim := _fight()
    var p: SimActor = sim.actors[0]
    p.learned.append(&"ability.scientist_t2_x_engineer")
    var hybrid: Resource = sim.db.resolve(&"ability.scientist_t2_x_engineer")
    assert_int(p.vp).is_equal(p.max_vp)
    sim.tick([{"actor": PLAYER, "ability": HYBRID,
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": hybrid}], _BT.new())
    assert_int(p.vp).is_equal(p.max_vp)          # clamped: no overcap
    assert_int(_events_named(sim, "heal_applied").size()).is_equal(1)

func test_hybrid_d42_threat_lands_on_the_foe_tables() -> void:
    # D-42: healing is threat (0.5/pt) — the caster's entry on the FOE's
    # table carries the damage weight AND the heal weight after the hit
    var sim := _fight()
    var p: SimActor = sim.actors[0]
    p.learned.append(&"ability.scientist_t2_x_engineer")
    var hybrid: Resource = sim.db.resolve(&"ability.scientist_t2_x_engineer")
    p.vp = p.max_vp - 8
    sim.tick([{"actor": PLAYER, "ability": HYBRID,
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": hybrid}], _BT.new())
    var damage := int(_events_named(sim, "action_resolved")[0].data.get("damage", 0))
    var raider: SimActor = sim.actors[1]
    var entry: float = float(raider.threat.entries().get(StringName(PLAYER), 0.0))
    # damage 1.0/pt + heal 0.5/pt, within one tick's decay tolerance
    assert_float(entry).is_greater_equal((float(damage) + 4.0 * 0.5) * 0.85)

# ---- the gate: no resolution, no heal ----------------------------------------------------

func test_hybrid_flat_battery_rejects_without_healing() -> void:
    # the binary spend happens BEFORE the attack (D-14): a flat battery
    # rejects the intent — no action_resolved, no heal_applied, no VP.
    # (Combat must already be running: D-16 snaps the battery FULL on
    # combat ENTRY, so the drain has to land mid-fight to bite.)
    var sim := _fight()
    var p: SimActor = sim.actors[0]
    p.learned.append(&"ability.scientist_t2_x_engineer")
    var hybrid: Resource = sim.db.resolve(&"ability.scientist_t2_x_engineer")
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    sim.tick([{"actor": PLAYER, "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": basic}], _BT.new())
    assert_bool(sim.director.in_combat).is_true()
    p.vp = p.max_vp - 8
    p.battery.spend()             # drained mid-fight: recharging
    sim.tick([{"actor": PLAYER, "ability": HYBRID,
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": hybrid}], _BT.new())
    assert_int(_events_named(sim, "intent_rejected").size()).is_greater_equal(1)
    assert_int(_events_named(sim, "heal_applied").size()).is_equal(0)
    # the HYBRID never resolved (the requeued basic strike and the
    # raider's counter legitimately did — combat is live)
    var hybrid_resolved := 0
    for e in _events_named(sim, "action_resolved"):
        if String(e.data.get("ability", "")) == HYBRID:
            hybrid_resolved += 1
    assert_int(hybrid_resolved).is_equal(0)
    assert_int(p.vp).is_less_equal(p.max_vp - 8)   # damage only, never a heal

func test_hybrid_invalid_target_never_resolves() -> void:
    # no live target at all: TARGET_INVALID — the early return skips the
    # whole pipeline including the heal rider
    var sim := _fight()
    var p: SimActor = sim.actors[0]
    p.learned.append(&"ability.scientist_t2_x_engineer")
    var hybrid: Resource = sim.db.resolve(&"ability.scientist_t2_x_engineer")
    p.vp = p.max_vp - 8
    sim.actors[1].vp = 0
    sim.actors[1].dead = true     # the only hostile is gone
    sim.tick([{"actor": PLAYER, "ability": HYBRID,
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": hybrid}], _BT.new())
    assert_int(_events_named(sim, "action_resolved").size()).is_equal(0)
    assert_int(_events_named(sim, "heal_applied").size()).is_equal(0)

# ---- the valve: the support path stays pure ----------------------------------------------

func test_pure_heal_never_heals_via_the_attack_pipeline() -> void:
    # the regression that matters: Field Patch (pure HEAL, no damage) is
    # STILL a support utility — it routes to the ALLY (the SUPPORT leg
    # chooses), never to the caster through the attack pipeline
    var sim := _fight()
    var doc := _healer("actor.doctor", PURE_HEAL)
    sim.add_actor(doc)
    var p: SimActor = sim.actors[0]
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    sim.tick([{"actor": PLAYER, "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": basic}], _BT.new())
    p.vp = int(0.5 * p.max_vp)
    var bt := _BT.new()
    sim.tick([], bt)              # the SUPPORT claim resolves
    var healed := _events_named(sim, "heal_applied")
    assert_int(healed.size()).is_greater_equal(1)
    for e in healed:
        assert_str(String(e.data.get("actor", ""))).is_equal("actor.doctor")
        assert_str(String(e.data.get("target", ""))).is_equal(PLAYER)   # the ally, never self
    assert_int(p.vp).is_greater(int(0.5 * p.max_vp))

# ---- shared helpers ------------------------------------------------------------------------

func _db() -> Node:
    var s: GDScript = load("res://autoload/data_db.gd")
    var n: Node = s.new()
    n._ready()
    var ic: GDScript = load("res://src/data/item_content.gd")
    n.register_dictionary(ic.ITEMS)
    return n

func _fight(seed_value := 9201) -> Sim:
    var sim: Sim = _Sim.new(seed_value, _db())
    var p := _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 12, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
               "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 10}
    p.init_vitality()
    sim.add_actor(p)
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    return sim

func _healer(id: String, ability_id: String) -> SimActor:
    var c := _Actor.new()
    c.id = StringName(id)
    c.faction = &"party"
    c.stance = SimDefs.Stance.SUPPORT
    c.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
               "LOGICAL": 10, "NATURAL": 12, "MUSICAL": 10, "LINGUISTIC": 10}
    c.init_vitality()
    c.learned.append(StringName(ability_id))
    return c

func _events_named(sim: Sim, n: String) -> Array:
    var out: Array = []
    for e in sim.event_log:
        if String(e.name) == n:
            out.append(e)
    return out
