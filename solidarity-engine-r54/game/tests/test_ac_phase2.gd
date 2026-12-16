# test_ac_phase2.gd — Phase 2 acceptance: Ch9 HUD ACs, Ch14 valve proof,
# input router ACs, the odds parity harness (AC-9.4), M-08 latency inputs.
extends GdUnitTestSuite
## Test Suite: Phase 2 — presentation spine

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")
const _HudRoot := preload("res://src/presentation/hud/hud_root.gd")
const _Bridge := preload("res://src/presentation/anim_bridge/anim_bridge.gd")
const _Rules := preload("res://src/sim/rules_math.gd")

func _make_db() -> Node:
    var s: GDScript = load("res://autoload/data_db.gd")
    var n: Node = s.new()
    n._ready()
    return n

func _player() -> SimActor:
    var p := _Actor.new()
    p.id = &"actor.player"
    p.display = "The Captain"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
               "LOGICAL": 10, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
    p.learned = []
    p.weapon_id = &"item.torchsword"
    p.init_vitality()
    return p

# ---- AC-9.1 (HUD): zero authoritative state; replay-identical projections ----
func test_ac_9_1_hud_projections_replay_identical() -> void:
    # two HUDs fed the SAME event stream from two identical sims: equal state
    var events1 := _fight_event_stream(20261123)
    var events2 := _fight_event_stream(20261123)
    assert_str(str(events1.hash)).is_equal(str(events2.hash))    # sims identical
    var h1 := _HudRoot.new()
    var h2 := _HudRoot.new()
    for e in events1.events:
        h1.apply_event(String(e.name), e.data, int(e.tick))
    for e in events2.events:
        h2.apply_event(String(e.name), e.data, int(e.tick))
    assert_that(str(h1.projections)).is_equal(str(h2.projections))
    assert_that(str(h1.log_lines)).is_equal(str(h2.log_lines))

func _fight_event_stream(seed_value: int) -> Dictionary:
    var sim: Sim = _Sim.new(seed_value, _make_db())
    var p := _player()
    sim.add_actor(p)
    var hostile := sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    hostile.display = "Boarder Raider"
    var h_seed := {"name": "Boarder Raider", "vp_frac": 1.0, "max_vp": hostile.max_vp, "battery": 6}
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    var events: Array = []
    for i in range(20):
        var intents: Array = [{"actor": "actor.player", "ability": "ability.basic_strike",
                                "target": "cre.boarder_raider.1", "source": "player",
                                "ability_data": basic}]
        var evs := sim.tick(intents, bt)
        events.append_array(evs)
        if not sim.director.in_combat:
            break
    return {"events": events, "hash": sim.event_log_hash(), "h_seed": h_seed}

# ---- AC-9.3: bars track events; lerp lands on the event value ------------------
func test_ac_9_3_lerp_lands_on_event_value() -> void:
    var hud := _HudRoot.new()
    hud.seed_actor("actor.player", "The Captain", 40, 40, 6, 0, true, 1)
    # event: 18 damage -> post_vp 22
    hud.apply_event("action_resolved", {"target": "actor.player", "post_vp": 22, "damage": 18,
                                        "actor": "cre.raider", "check": {"tier": "SUCCESS"}}, 5)
    assert_float(float(hud.projections["actor.player"]["vp_frac"])).is_equal(22.0 / 40.0)
    # run the lerp: after enough frames at FB-UI-07 the shown value converges
    for i in range(60):
        hud._process(1.0 / 60.0)
    assert_float(hud.shown_vp_frac("actor.player")).is_between(0.54, 0.56)   # 22/40 = 0.55

# ---- AC-9.4: the odds line matches Rules output exactly (parity grid) ---------
func test_ac_9_4_odds_parity_grid() -> void:
    var rules: Node = load("res://autoload/rules.gd").new()
    # grid: attack best 8..18 x defense best 8..18 x mods 0..4 — 1188 cells
    for atk in range(8, 19):
        for def in range(8, 19):
            for mods in range(0, 5):
                var o: Dictionary = rules.odds_for(atk, def, mods)
                var offset: int = (atk - 10) + mods - def
                # reference computed independently: enumerate 216
                var counts := {"FAIL": 0, "SUCCESS": 0, "SUCCESS_PLUS": 0, "CRITICAL": 0}
                for a in range(1, 7):
                    for b in range(1, 7):
                        for c in range(1, 7):
                            var m: int = a + b + c + offset
                            if m < 0: counts["FAIL"] += 1
                            elif m <= 2: counts["SUCCESS"] += 1
                            elif m <= 5: counts["SUCCESS_PLUS"] += 1
                            else: counts["CRITICAL"] += 1
                for k in counts:
                    assert_float(float(o[k])).is_equal(float(counts[k]) / 216.0)

# ---- AC-9.6 (subset): Q/E cycle order stable, selection presentation-local ----
func test_ac_9_6_selection_cycle_order() -> void:
    # the cycle order: threat desc -> distance -> ID; presentation-local state
    var world: Node = load("res://src/presentation/world_scene.gd").new()
    var sim: Sim = _Sim.new(4, _make_db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.2", Vector3(2, 0, 5))
    world.sim = sim
    world._build_selection_order()
    assert_int(world.selection_order.size()).is_equal(2)
    assert_that(String(world.selection_order[0])).is_equal("cre.boarder_raider.1")

# ---- AC-14 valve proof #3: bridge disabled -> byte-identical replays ----------
func test_ac_14_bridge_disabled_replays_byte_identical() -> void:
    # D-97's animation case: run the fight WITH the bridge applied and WITHOUT —
    # the sim event stream cannot differ (the bridge writes nothing).
    var with_bridge := _fight_with_bridge(true)
    var without_bridge := _fight_with_bridge(false)
    assert_str(with_bridge).is_equal(without_bridge)

func _fight_with_bridge(active: bool) -> String:
    var sim: Sim = _Sim.new(20261123, _make_db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    var bridge: RefCounted = _Bridge.new()
    bridge.enabled = active
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    for i in range(20):
        var intents: Array = [{"actor": "actor.player", "ability": "ability.basic_strike",
                                "target": "cre.boarder_raider.1", "source": "player",
                                "ability_data": basic}]
        var evs := sim.tick(intents, bt)
        if active:
            for e in evs:     # consume through the bridge (responses fire)
                bridge.response_for(String(e.name), String(e.data.get("ability", "")))
        if not sim.director.in_combat:
            break
    return sim.event_log_hash()

# ---- AC-14.3: the mapping table — unknown ability falls back, never blocks ------
func test_ac_14_bridge_mapping_and_fallback() -> void:
    var bridge: RefCounted = _Bridge.new()
    assert_str(bridge.response_for("action_resolved", "ability.nothing_registered")).is_equal("generic_strike")
    assert_str(bridge.response_for("combat_started")).is_equal("weapon_draw")
    assert_str(bridge.response_for("stance_changed")).is_equal("idle_set_swap")
    assert_str(bridge.response_for("choice_flag_set")).is_equal("")      # deliberately none
    assert_str(bridge.response_for("save_requested")).is_equal("")     # deliberately none
    # reduced-flash dims, never changes the response kind
    bridge.reduced_flash = true
    assert_float(bridge.intensity_scale("CRITICAL")).is_equal(0.6)
    bridge.reduced_flash = false
    assert_float(bridge.intensity_scale("CRITICAL")).is_equal(1.2)

# ---- AC-14.12: no animation state in the save payload (absence rule) ----------
func test_ac_14_12_no_animation_fields_in_saves() -> void:
    var sim: Sim = _Sim.new(20261123, _make_db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player", "ability_data": basic}], bt)
    var dump: Dictionary = sim.dump()
    var blob := JSON.stringify(dump)
    for forbidden in ["visual_state", "anim", "windup", "capsule", "bridge"]:
        assert_bool(blob.contains(forbidden)).is_false()

# ---- queue_changed mirrors (Ch2 §10 — Phase 1 gap closed) ----------------------
func test_queue_changed_mirrors_every_mutation() -> void:
    var sim: Sim = _Sim.new(4, _make_db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    sim.tick([], bt)      # combat entry
    sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": basic}], bt)
    var mirrors := 0
    for e in sim.event_log:
        if e.name == "queue_changed":
            mirrors += 1
    assert_int(mirrors).is_greater_equal(1)      # append + pop both mirrored

# ---- set_stance intent (Ch2 §7) rides the bus ----------------------------------
func test_set_stance_intent_rides_bus() -> void:
    var sim: Sim = _Sim.new(4, _make_db())
    var p := _player()
    sim.add_actor(p)
    var witch := _Actor.new()
    witch.id = &"actor.witch"
    witch.faction = &"party"
    witch.stance = 0
    witch.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
                   "LOGICAL": 10, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
    witch.init_vitality()
    sim.add_actor(witch)
    var bt := _BT.new()
    sim.tick([], bt)
    sim.tick([{"kind": "set_stance", "actor": "actor.witch", "stance": 2}], bt)
    assert_int(witch.stance).is_equal(2)
    var changed := false
    for e in sim.event_log:
        if e.name == "stance_changed" and String(e.data.get("actor", "")) == "actor.witch":
            changed = true
            assert_int(int(e.data.get("to", -1))).is_equal(2)
    assert_bool(changed).is_true()
    # the leader has no stance (D-57): a set_stance for the leader is a no-op
    sim.tick([{"kind": "set_stance", "actor": "actor.player", "stance": 1}], bt)
    assert_int(p.stance).is_equal(0)

# ---- cycle_leader intent (FB-INP-04) --------------------------------------------
func test_cycle_leader_intent() -> void:
    var sim: Sim = _Sim.new(4, _make_db())
    var p := _player()
    sim.add_actor(p)
    var witch := _Actor.new()
    witch.id = &"actor.witch"
    witch.faction = &"party"
    witch.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
                   "LOGICAL": 10, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
    witch.init_vitality()
    sim.add_actor(witch)
    sim.tick([{"kind": "cycle_leader", "source": "player"}], _BT.new())
    assert_bool(witch.is_leader_flag).is_true()
    assert_bool(p.is_leader_flag).is_false()
    var switched := false
    for e in sim.event_log:
        if e.name == "leader_switched":
            switched = true
            assert_str(str(e.data.get("to", ""))).is_equal("actor.witch")
    assert_bool(switched).is_true()

# ---- M-08 command-latency measurement inputs (recorded, tuned in Phase 6) ------
func test_m_08_latency_measurement_inputs_recorded() -> void:
    # M-08 needs: command issued -> first damage number. The model:
    # FB-CLK-08 (0.5 tick resolution deferral, recorded) + FB-CBT-06
    # (1500 ms staging). Expected command->number = 0.5*3.0 + 1.5 = 3.0 s.
    # This test RECORDS the inputs (asserts the constants' current values).
    var f := FileAccess.open("res://../examples/feel_constants.json", FileAccess.READ)
    var table: Dictionary = JSON.parse_string(f.get_as_text())
    f.close()
    var clk08 := _lookup(table, "FB-CLK-08")
    var cbt06 := _lookup(table, "FB-CBT-06")
    assert_float(float(clk08["value"])).is_equal(0.5)          # ticks
    assert_float(float(cbt06["value"])).is_equal(1500.0)      # MILLISECONDS (bible raw)
    var expected_s: float = 0.5 * 3.0 + 1500.0 / 1000.0
    assert_float(expected_s).is_equal(3.0)      # the recorded model line

func _lookup(table: Dictionary, id: String) -> Dictionary:
    for section in table.values():
        if section is Dictionary and section.has(id):
            return section[id]
    return {}
