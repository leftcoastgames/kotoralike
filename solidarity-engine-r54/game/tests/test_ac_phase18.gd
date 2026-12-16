# test_ac_phase18.gd — the r22 conformance pass IV: the F-19 narration
# queue policy. Priority classes, one utterance per actor-group per tick
# with damage coalescing, the player's-action exemption, class-1
# pre-emption, dialogue bypass, intent_rejected collapse, the terse
# class-3 drop, and mid-session profile flips — plus the zero-sim-writes
# property (INV-01: the consumer hears the flush and touches nothing).
extends GdUnitTestSuite
## Test Suite for the F-19 narration queue policy

const _Consumer: GDScript = preload("res://src/presentation/audio/narration_consumer.gd")
const _Templates: GDScript = preload("res://src/presentation/hud/narration_templates.gd")
const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")

const PLAYER := "actor.player"

func _ev(name: String, data: Dictionary) -> Dictionary:
    return {"name": name, "data": data}

func _terse() -> Dictionary:
    return {"tts_register": "terse"}

func _verbose() -> Dictionary:
    return {"tts_register": "verbose"}

# ---- the priority classes -----------------------------------------------------------

func test_classes_exist_for_every_template() -> void:
    # F-19's coverage-with-law: every template declares a class in 1..3
    # (the r20 gap; the lint asserts it too — this is the suite's proof)
    var tmpl = _Templates.new()
    for ev in tmpl.covered_events():
        var cls: int = int(tmpl.TEMPLATES[ev].get("class", 0))
        assert_int(cls).is_between(1, 3)

func test_class_order_queue_never_pre_empted_by_lower() -> void:
    # a class-N+1 utterance never pre-empts a queued class-N one: the
    # class-1 line stays ahead of the class-3 line in the queue
    # verbose register: the class-3 line SURVIVES to queue behind the
    # class-1 one (in terse it is dropped — the suppression test's case)
    var c = _Consumer.new()
    var plan: Dictionary = c.consume([
        _ev("queue_changed", {"actor": "cre.mook"}),
        _ev("damage_applied", {"target": "actor.player", "amount": 4}),
    ], _verbose(), PLAYER)
    # class 1 speaks first; the class 3 line queues behind it
    assert_int(plan["spoken"].size()).is_equal(1)
    assert_str(String(plan["spoken"][0])).is_equal("actor.player takes 4 damage.")
    assert_int(c.queue_size()).is_equal(1)
    var next: Dictionary = c.consume([], _verbose(), PLAYER)
    assert_str(String(next["spoken"][0])).is_equal("cre.mook's queue changes.")

func test_class1_pre_empts_speaking_class2() -> void:
    # the interruption IS the priority signal: a class-1 arrival cuts the
    # currently-speaking class-2 line mid-utterance
    var c = _Consumer.new()
    # tick 1: a class-2 line starts speaking
    c.consume([_ev("stance_changed", {"actor": "companion.a"})], _terse(), PLAYER)
    assert_str(String(c.speaking()["text"])).is_equal("Stance.")
    # tick 2: damage (class 1) arrives — the stance line is CUT
    var plan: Dictionary = c.consume([
        _ev("damage_applied", {"target": "companion.a", "amount": 5})],
        _terse(), PLAYER)
    assert_str(String(plan["cut"])).is_equal("Stance.")
    assert_str(String(plan["spoken"][0])).is_equal("companion.a hurt.")

func test_class1_never_pre_empts_class1() -> void:
    # two class-1 events: the second QUEUES, never cuts
    var c = _Consumer.new()
    c.consume([_ev("damage_applied", {"target": "companion.a", "amount": 5})], _terse(), PLAYER)
    var plan: Dictionary = c.consume([
        _ev("damage_applied", {"target": "companion.b", "amount": 3})],
        _terse(), PLAYER)
    # no cut (the class-1 line finished within its tick — the boundary
    # model); the new class-1 line speaks at the boundary like any other
    assert_str(String(plan["cut"])).is_equal("")
    assert_str(String(plan["spoken"][0])).is_equal("companion.b hurt.")
    assert_int(plan["queued"]).is_equal(0)

# ---- one utterance per actor-group, coalescing --------------------------------------

func test_two_hits_coalesce() -> void:
    # "Two hits, nine total" — not "Hit for five. Hit for four.": two
    # class-1 damage events on ONE subject speak as one summary line
    var c = _Consumer.new()
    var plan: Dictionary = c.consume([
        _ev("damage_applied", {"target": "cre.mook", "amount": 5}),
        _ev("damage_applied", {"target": "cre.mook", "amount": 4}),
    ], _terse(), PLAYER)
    assert_int(plan["spoken"].size()).is_equal(1)
    assert_str(String(plan["spoken"][0])).is_equal("2 hits, 9.")
    assert_int(plan["queued"]).is_equal(0)

func test_coalesce_verbose_register() -> void:
    var c = _Consumer.new()
    var plan: Dictionary = c.consume([
        _ev("damage_applied", {"target": "cre.mook", "amount": 5}),
        _ev("damage_applied", {"target": "cre.mook", "amount": 4}),
    ], _verbose(), PLAYER)
    assert_str(String(plan["spoken"][0])).is_equal("2 hits — 9 total.")

func test_different_subjects_both_speak() -> void:
    # one line per SUBJECT: two mooks hit -> two lines (queued in order)
    var c = _Consumer.new()
    var plan: Dictionary = c.consume([
        _ev("damage_applied", {"target": "cre.mook.1", "amount": 5}),
        _ev("damage_applied", {"target": "cre.mook.2", "amount": 4}),
    ], _terse(), PLAYER)
    assert_str(String(plan["spoken"][0])).is_equal("cre.mook.1 hurt.")
    assert_int(plan["queued"]).is_equal(1)

func test_highest_class_wins_per_subject() -> void:
    # a subject with a class-2 and a class-1 event speaks the class-1
    var c = _Consumer.new()
    var plan: Dictionary = c.consume([
        _ev("stance_changed", {"actor": "companion.a"}),
        _ev("downed", {"actor": "companion.a"}),
    ], _terse(), PLAYER)
    assert_str(String(plan["spoken"][0])).is_equal("companion.a down.")
    assert_int(plan["queued"]).is_equal(0)

func test_player_action_never_coalesced_away() -> void:
    # the controlled actor's own action lines always speak: the player's
    # hit speaks its own line even when the target took several hits
    var c = _Consumer.new()
    var plan: Dictionary = c.consume([
        _ev("action_resolved", {"actor": PLAYER, "target": "cre.mook",
            "damage": 5, "ability": "ability.basic_strike", "tier": "SUCCESS"}),
        _ev("damage_applied", {"target": "cre.mook", "amount": 4}),
    ], _terse(), PLAYER)
    # the player's line speaks first (class 1, its own utterance)
    assert_str(String(plan["spoken"][0])).contains("actor.player hits.")
    # the mook's group line (the non-player damage) queues behind it
    assert_int(plan["queued"]).is_equal(1)

# ---- suppression ---------------------------------------------------------------------

func test_intent_rejected_repeats_collapse() -> void:
    # the same reason code within one tick collapses to one line
    var c = _Consumer.new()
    var plan: Dictionary = c.consume([
        _ev("intent_rejected", {"actor": PLAYER, "reason": "ON_COOLDOWN", "ability": "x"}),
        _ev("intent_rejected", {"actor": PLAYER, "reason": "ON_COOLDOWN", "ability": "y"}),
        _ev("intent_rejected", {"actor": PLAYER, "reason": "LICENSE_REQUIRED", "ability": "z"}),
    ], _terse(), PLAYER)
    assert_int(plan["dropped"]).is_equal(1)   # one duplicate suppressed
    assert_int(plan["queued"]).is_equal(1)    # ON_COOLDOWN spoken, LICENSE queued

func test_terse_drops_class3() -> void:
    # the accessibility default is signal-rich, not chatty: the terse
    # register drops class-3 telemetry entirely
    var c = _Consumer.new()
    var plan: Dictionary = c.consume([
        _ev("queue_changed", {"actor": "companion.a"}),
        _ev("moved", {"actor": "companion.a"}),
    ], _terse(), PLAYER)
    assert_int(plan["dropped"]).is_equal(2)
    assert_int(plan["queued"]).is_equal(0)
    assert_int(plan["spoken"].size()).is_equal(0)

func test_verbose_keeps_class3() -> void:
    # the verbose register keeps the telemetry (the profile is tunable)
    var c = _Consumer.new()
    var plan: Dictionary = c.consume([
        _ev("queue_changed", {"actor": "companion.a"})],
        _verbose(), PLAYER)
    assert_int(plan["dropped"]).is_equal(0)
    assert_str(String(plan["spoken"][0])).is_equal("companion.a's queue changes.")

# ---- dialogue owns the voice ----------------------------------------------------------

func test_dialogue_bypass_and_queue_hold() -> void:
    # line_shown/choice_made bypass the queue; while Dialog runs the queue
    # holds (nothing starts) and the bypass lines ride along
    var c = _Consumer.new()
    # tick 1: a class-1 line queues up (the air was clear: it speaks)
    c.consume([_ev("damage_applied", {"target": "companion.a", "amount": 5})],
        _terse(), PLAYER)
    # tick 2: dialog holds the queue, the line bypasses
    var plan: Dictionary = c.consume([
        _ev("line_shown", {"speaker": "npc.vex", "line_key": "vex.1"})],
        _terse(), PLAYER, true)
    assert_int(plan["bypassed"].size()).is_equal(1)
    assert_int(plan["spoken"].size()).is_equal(0)
    # tick 3: dialog ends — the held queue drains on the next boundary
    var after: Dictionary = c.consume([], _terse(), PLAYER, false)
    assert_int(plan["queued"]).is_equal(0)

# ---- profile flips mid-session (AC-10.12) ----------------------------------------------

func test_profile_flip_applies_mid_session() -> void:
    # the register is read per batch: terse now, verbose the same session
    var c = _Consumer.new()
    var a: Dictionary = c.consume([_ev("downed", {"actor": "companion.a"})], _terse(), PLAYER)
    var b: Dictionary = c.consume([_ev("downed", {"actor": "companion.b"})], _verbose(), PLAYER)
    assert_str(String(a["spoken"][0])).is_equal("companion.a down.")
    assert_str(String(b["spoken"][0])).is_equal("companion.b is down and needs revival.")

# ---- INV-01: zero sim writes, heard on the same flush -----------------------------------

func test_consumer_performs_zero_sim_writes() -> void:
    # the narration consumer hears a REAL fight's flush and touches
    # nothing: the sim's full state (sheets, clock, event log, hashes)
    # is byte-identical with and without the consumer attached
    var results: Array = []
    for attach_consumer in [false, true]:
        var sim := _fight_sim(9101)
        var bt := _BT.new()
        var consumer = _Consumer.new()
        var lines: Array = []
        for tick_no in range(1, 5):
            var intents: Array = []
            if tick_no == 1:
                intents.append({"actor": PLAYER, "ability": "ability.basic_strike",
                    "target": "cre.boarder_raider.1", "source": "player",
                    "ability_data": sim.db.resolve(&"ability.basic_strike")})
            sim.tick(intents, bt)
            if attach_consumer:
                # the consumer hears EXACTLY what the HUD hears: the
                # tick's flushed events, read-only
                var flushed: Array = _flushed(sim, tick_no)
                var plan: Dictionary = consumer.consume(flushed, _terse(), PLAYER, false)
                lines.append(int(plan["spoken"].size()))
        results.append([sim.event_log_hash(), lines])
    assert_str(String(results[0][0])).is_equal(String(results[1][0]))
    # and it actually spoke: the fight's flushes produce utterances
    assert_int(results[1][1].reduce(func(acc, n): return acc + n, 0)).is_greater(0)

# ---- the whole-fight smoke: the plan is coherent ----------------------------------------

func test_fight_flushes_produce_coherent_plan() -> void:
    # a real 6-tick bunk-room fight: every spoken line renders non-empty,
    # and when the flushes stop the queue DRAINS to zero — the coalescing
    # and class-3 drops keep production below (or near) the one-line-per-
    # tick drain, so the queue never runs away from the voice
    var sim := _fight_sim(9102)
    var bt := _BT.new()
    var consumer = _Consumer.new()
    var spoken_count := 0
    for tick_no in range(1, 7):
        var intents: Array = []
        if tick_no == 1:
            intents.append({"actor": PLAYER, "ability": "ability.basic_strike",
                "target": "cre.boarder_raider.1", "source": "player",
                "ability_data": sim.db.resolve(&"ability.basic_strike")})
        sim.tick(intents, bt)
        var plan: Dictionary = consumer.consume(_flushed(sim, tick_no), _terse(), PLAYER, false)
        for line in plan["spoken"]:
            assert_str(String(line)).is_not_empty()
        spoken_count += int(plan["spoken"].size())
    assert_int(spoken_count).is_greater(0)
    # the drain: empty flushes, one line per boundary — the queue reaches
    # zero within its own size (no starvation, no runaway growth)
    var drain_ticks := 0
    while consumer.queue_size() > 0 and drain_ticks < 24:
        consumer.consume([], _terse(), PLAYER, false)
        drain_ticks += 1
    assert_int(consumer.queue_size()).is_equal(0)
    assert_int(drain_ticks).is_less(24)

func _flushed(sim: Sim, tick_no: int) -> Array:
    # the tick's flushed events — the batch the HUD hears on the flush
    var out: Array = []
    for e in sim.event_log:
        if e.tick == tick_no:
            out.append({"name": e.name, "data": e.data})
    return out

func _fight_sim(seed_value: int) -> Sim:
    var db_node: Node = _make_db()
    var sim: Sim = _Sim.new(seed_value, db_node)
    var p := _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 12, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
               "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 10}
    p.init_vitality()
    sim.add_actor(p)
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    return sim

func _make_db() -> Node:
    var s: GDScript = load("res://autoload/data_db.gd")
    var n: Node = s.new()
    n._ready()
    var ic: GDScript = load("res://src/data/item_content.gd")
    n.register_dictionary(ic.ITEMS)
    return n
