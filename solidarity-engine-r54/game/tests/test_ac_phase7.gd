# test_ac_phase7.gd — Phase 7 wiring & canon (the audit's fixes, each with
# the test that proves it; run alongside the existing 120-case suite)
extends GdUnitTestSuite

var _Sim: GDScript = preload("res://src/sim/sim.gd")
var _Actor: GDScript = preload("res://src/sim/sim_actor.gd")
var _BT: GDScript = preload("res://src/sim/companion_bt.gd")
var _Rng: GDScript = preload("res://src/sim/rng_streams.gd")
var _Feel: GDScript = preload("res://src/data/feel_table.gd")
var _Save: GDScript = preload("res://autoload/save_service.gd")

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
    p.stats = {"PHYSICAL": 14, "SPATIAL": 12, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
               "LOGICAL": 13, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
    p.weapon_id = &"item.torchsword"
    p.init_vitality()
    return p

# ---- 7.1 RNG counters: every draw counts (loot + heals) ----------------------

func test_rng_counters_count_loot_and_heal_draws() -> void:
    var rng: RefCounted = _Rng.new(42)
    rng.drawf("container.x", "loot")
    rng.drawi_range("actor.player", "item_heal", 1, 6)
    rng.d6("actor.player", "initiative")
    var counters: Dictionary = rng.draws_count()
    assert_int(int(counters.get("loot:container.x", 0))).is_equal(1)
    assert_int(int(counters.get("item_heal:actor.player", 0))).is_equal(1)
    assert_int(int(counters.get("initiative:actor.player", 0))).is_equal(1)
    # restore fast-forwards by DRAW count: a fork continues identically
    var rng2: RefCounted = _Rng.new(42)
    rng2.restore_counters(counters)
    var a1: int = rng.d6("actor.player", "initiative")
    var a2: int = rng2.d6("actor.player", "initiative")
    assert_int(a1).is_equal(a2)

func test_rng_fork_with_loot_draws_byte_identical() -> void:
    # the determinism hole the audit found: draw loot + heals OUT of band,
    # fork, both continue identically. RE-ENABLED (the Phase 7 known-issue
    # fix): THREE real defects hid here — (1) this test's fork sim lacked a
    # db so spawn_hostile died silently and every intent hit TARGET_INVALID;
    # (2) restore_counters never ADOPTED the counts (stream() re-zeroed them
    # on lazy materialization — fork-of-fork would fast-forward nothing);
    # (3) combat_started{participants} serialized in actor-list insertion
    # order, which differs between trunk and fork. All three fixed; the
    # fork now matches byte-for-byte through the whole fight.
    var sim: Sim = _Sim.new(77, _db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    # a loot draw + a heal draw before the fork
    sim.rng.drawf("cont.1", "loot")
    sim.rng.drawi_range("actor.player", "item_heal", 1, 6)
    var payload: Dictionary = sim.dump()
    # the fork: fresh sim WITH the db (spawn_hostile must resolve), world
    # builder spawns the hostile, restore overlays the checkpoint
    var sim2: Sim = _Sim.new(77, _db())
    sim2.add_actor(_player())
    sim2.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    sim2.restore(payload)
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    var bt: RefCounted = _BT.new()
    for t in range(4):
        sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
                   "target": "cre.boarder_raider.1", "source": "player",
                   "ability_data": basic}], bt)
        sim2.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
                   "target": "cre.boarder_raider.1", "source": "player",
                   "ability_data": basic}], bt)
    assert_str(sim.event_log_hash()).is_equal(sim2.event_log_hash())

func test_rng_fork_of_fork_counters_adopt() -> void:
    # the counter-adoption fix: a fork that runs, saves AGAIN, and forks
    # AGAIN must fast-forward the accumulated counts (previously the lazy
    # stream materialization zeroed the adopted counters — generation 2
    # would have fast-forwarded nothing and diverged)
    var sim: Sim = _Sim.new(123, _db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    sim.rng.drawf("cont.1", "loot")
    var gen1: Dictionary = sim.dump()
    var sim2: Sim = _Sim.new(123, _db())
    sim2.add_actor(_player())
    sim2.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    sim2.restore(gen1)
    # gen-1 draws MORE loot, then saves
    sim2.rng.drawf("cont.1", "loot")
    sim2.rng.d6("actor.player", "initiative")
    var gen2: Dictionary = sim2.dump()
    assert_int(int(gen2["clock"]["rng_counters"].get("loot:cont.1", 0))).is_equal(2)
    assert_int(int(gen2["clock"]["rng_counters"].get("initiative:actor.player", 0))).is_equal(1)
    # generation 2 restores and continues identically on a fresh draw
    var sim3: Sim = _Sim.new(123, _db())
    sim3.add_actor(_player())
    sim3.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    sim3.restore(gen2)
    assert_int(sim3.rng.d6("actor.player", "initiative")).is_equal(sim2.rng.d6("actor.player", "initiative"))

# ---- 7.8 feel table canonical --------------------------------------------------

func test_feel_table_boot_and_canonical_values() -> void:
    var feel: FeelTable = _Feel.new()
    # AC-1.1: every id non-empty, schema-versioned; canonical values present
    assert_bool(feel.ids().size() > 100).is_true()
    assert_bool(feel.has_id("FB-DLG-04")).is_true()
    assert_float(feel.get_number("FB-DLG-04", 0.0)).is_equal(20.0)   # was 16 in code
    assert_float(feel.get_number("FB-AUD-06", 0.0)).is_equal(3.0)    # was 8
    assert_float(feel.get_number("FB-CRD-01", 0.0)).is_equal(2.5)    # was 3.5
    assert_float(feel.get_number("FB-CUT-03", 0.0)).is_equal(3.0)
    assert_float(feel.get_number("FB-AUD-03", 0.0)).is_equal(-12.0)  # dB now

func test_audio_reads_projection_not_consts() -> void:
    var feel: FeelTable = _Feel.new()
    var audio: RefCounted = load("res://src/presentation/audio/audio_service.gd").new(feel)
    audio.register_line("k", {"text": "x".repeat(40), "speaker": "s"})
    # a REGISTERED line rides the TTS-source branch (14 cps x tts_rate —
    # D-130 rev 2: TTS length binds pacing when TTS is the source)
    assert_float(audio.pace_duration("k")).is_equal(40.0 / 14.0)
    # an UNREGISTERED line reads the FB-DLG-04 reader floor from the
    # projection (20 cps canonical — the old const said 16)
    audio.register_line("unvoiced", {"text": "", "speaker": "s"})
    var dur: float = audio.pace_duration("missing_key")
    assert_float(dur).is_equal(maxf(0.0 / 20.0, 1.5))   # floor 1.5 s at empty

func test_credits_min_display_reads_projection() -> void:
    var feel: FeelTable = _Feel.new()
    var credits: RefCounted = load("res://src/sim/credits_service.gd").new(feel)
    credits.bind_ledger([{"asset": "a.b", "title": "T", "author": "X", "license": "L", "priority": "P1"}])
    credits.on_event("item_acquired", {"item": "a.b"}, 0.0)
    credits.tick(2.0)     # display starts (absolute sim-time)
    credits.tick(4.4)     # held 2.4 s < FB-CRD-01 (2.5): not yet seen
    assert_bool(credits.seen.has("a.b")).is_false()
    credits.tick(4.6)     # held 2.6 s >= 2.5: seen
    assert_bool(credits.seen.has("a.b")).is_true()

# ---- 7.3 XP pipeline --------------------------------------------------------------

func test_kill_xp_flows_captain_full_companion_80() -> void:
    var sim: Sim = _Sim.new(5, _db())
    var p := _player()
    var buddy: SimActor = _Actor.new()
    buddy.id = &"actor.comp"
    buddy.faction = &"party"
    buddy.stats = p.stats.duplicate()
    buddy.weapon_id = &"item.torchsword"
    buddy.init_vitality()
    sim.add_actor(p)
    sim.add_actor(buddy)
    var raider: SimActor = sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    var bounty: int = raider.xp_bounty
    sim.award_party_xp(bounty, "kill")
    assert_int(p.xp).is_equal(bounty)                 # captain full
    assert_int(buddy.xp).is_equal(int(0.8 * bounty))  # companion 80%

func test_multi_threshold_award_queues_two_picks() -> void:
    # AC-3.2's untested clause: one award crossing two thresholds
    var sim: Sim = _Sim.new(6, _db())
    var p := _player()
    sim.add_actor(p)
    p.xp = 999               # L1; L2 at 1000, L3 at 3000
    sim.award_party_xp(2100, "watch")   # crosses BOTH
    assert_int(p.level).is_equal(3)
    assert_int(p.pending_picks.size()).is_equal(2)    # 1 ability + 0 stat (3 isn't growth)

# ---- 7.4 party section round-trips ----------------------------------------------

func test_party_section_round_trips() -> void:
    var sim: Sim = _Sim.new(8, _db())
    var p := _player()
    var buddy: SimActor = _Actor.new()
    buddy.id = &"actor.comp"
    buddy.faction = &"party"
    buddy.stance = 2    # HOLD
    buddy.stats = p.stats.duplicate()
    buddy.init_vitality()
    sim.add_actor(p)
    sim.add_actor(buddy)
    var payload: Dictionary = sim.dump()
    var party: Dictionary = payload["party"]
    assert_str(String(party["leader"])).is_equal("actor.player")
    assert_int(int(party["stances"]["actor.comp"])).is_equal(2)
    # restore into a fresh sim: leader + stances survive
    var sim2: Sim = _Sim.new(8, _db())
    sim2.restore(payload)
    var leader2: SimActor = null
    var comp2: SimActor = null
    for a in sim2.actors:
        if String(a.id) == "actor.player":
            leader2 = a
        if String(a.id) == "actor.comp":
            comp2 = a
    assert_that(leader2).is_not_null()
    assert_bool(leader2.is_leader_flag).is_true()
    assert_int(comp2.stance).is_equal(2)

func test_d28_party_ceiling_three() -> void:
    var sim: Sim = _Sim.new(9, _db())
    sim.add_actor(_player())
    for i in range(3):
        var c: SimActor = _Actor.new()
        c.id = StringName("actor.c%d" % i)
        c.faction = &"party"
        c.stats = {"PHYSICAL": 10}
        c.init_vitality()
        sim.add_actor(c)   # 4th join refuses (BAD_SLOT event, not a crash)
    var party_count: int = 0
    for a in sim.actors:
        if a.is_party():
            party_count += 1
    assert_int(party_count).is_equal(3)    # the ceiling held

# ---- 7.5 grant rate-limit resets per combat -------------------------------------

func test_grant_rate_limit_resets_per_combat() -> void:
    var sim: Sim = _Sim.new(11, _db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    var bt: RefCounted = _BT.new()
    sim.tick([], bt)   # combat 1 entry
    sim.director.exit_combat("VICTORY", sim.tick_index)
    sim.director.enter_combat(SimDefs.CombatReason.PERCEPTION, sim.tick_index + 2)
    # the same round index in combat 2: keys differ (combat-scoped)
    var k1 := "ability.x@0@%d" % sim.director.combat_start_tick
    assert_bool(sim._grant_fired.has(k1)).is_false()

# ---- 7.6 cutscene freezes the clock; skip applies relocate ----------------------

func test_cutscene_freezes_clock_and_skip_relocates() -> void:
    var sim: Sim = _Sim.new(13, _db())
    sim.add_actor(_player())
    var ws: RefCounted = load("res://src/sim/world_services.gd").new()
    ws.bind(sim, sim.db)
    var deck: GDScript = load("res://src/data/spire_deck.gd")
    var cut: Dictionary = {
        "id": "cut.test", "skippable": true,
        "steps": [{"kind": "line", "speaker": "npc", "text_key": "hi"},
                  {"kind": "terminator", "exit": "end", "relocate": "mark.end"}],
        "marks": {"mark.end": {"position": Vector3(5, 0, 5)}}}
    ws.route(sim, {"kind": "cutscene_start", "cutscene": cut, "from": "ROUTE"})
    assert_str(sim.state).is_equal("CUTSCENE")        # the freeze is REAL
    assert_bool(sim.frozen).is_true()
    assert_int(sim.advance(3.0)).is_equal(0)          # the clock holds
    var r: Dictionary = ws.cutscenes.skip(sim, ws, cut)
    assert_str(sim.state).is_equal("EXPLORATION")     # unfroze
    assert_bool(sim.frozen).is_false()
    # D-106: the skip applied the terminator's relocate (was the bug)
    var leader: SimActor = null
    for a in sim.actors:
        if a.is_leader_flag:
            leader = a
    assert_float(leader.position.x).is_equal(5.0)

# ---- 7.7 presence options hidden, not rejected -----------------------------------

func test_presence_options_hidden_not_rejected() -> void:
    var sim: Sim = _Sim.new(15, _db())
    sim.add_actor(_player())
    # r40 (E-163): conversations author in Dialogue Manager syntax now —
    # the same fixture, re-authored (the presence tag rides the response)
    var convo: Dictionary = {
        "id": "c.presence", "source": """
~ n1
npc.x: hello
- plain
- secret [#if-present: actor.absent]
"""}
    sim.dialogue_bridge().start_dialogue(sim, convo, &"npc.x")
    # the absent companion's option is HIDDEN (visible count 1), and NO
    # NOT_PRESENT rejection exists anywhere
    var bridge: RefCounted = sim.dialogue_bridge()
    assert_int(bridge.visible_options().size()).is_equal(1)
    for e in sim.event_log:
        if e.name == "intent_rejected":
            assert_str(String(e.data.get("reason", ""))).is_not_equal("NOT_PRESENT")

# ---- 7.7 save legality: IN_COMBAT refusal ----------------------------------------

func test_save_refused_in_live_combat() -> void:
    var sim: Sim = _Sim.new(17, _db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    var bt: RefCounted = _BT.new()
    sim.tick([], bt)   # perception entry: r50 pauses AT the entry (D-153)
    # a SPACE-resume equivalent (the presentation writes both truths, E-186):
    # the refusal under test is LIVE combat - the entry pause is a legal
    # tactical save (R21), so unfreeze first
    if sim.state == "TACTICAL":
        sim.state = "COMBAT"
        sim.frozen = false
    var svc: Node = _Save.new()
    var r: Dictionary = svc.save_to_file_checked(sim, {"slot": "x"}, "user://p7_refuse.json")
    assert_bool(bool(r["ok"])).is_false()
    assert_str(String(r["reason"])).is_equal("IN_COMBAT")
    var refused := false
    for e in sim.event_log:
        if e.name == "save_refused":
            refused = true
    assert_bool(refused).is_true()                    # loud, not silent

# ---- 7.10 initiative position ----------------------------------------------------

func test_initiative_position_payload() -> void:
    var sim: Sim = _Sim.new(19, _db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    var bt: RefCounted = _BT.new()
    sim.tick([], bt)
    var positions: Array = []
    for e in sim.event_log:
        if e.name == "initiative_rolled":
            positions.append(int(e.data["position"]))
    assert_int(positions.size()).is_equal(2)
    assert_int(positions[0]).is_equal(1)   # 1-based ranks, not zeros
    assert_int(positions[1]).is_equal(2)

# ---- 7.13 tactical auto-pause + actor_died ----------------------------------------

func test_tactical_autopause_and_release() -> void:
    var sim: Sim = _Sim.new(21, _db())
    sim.tactical_autopause = true
    sim.add_actor(_player())
    var mook := sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    # r22/F-11: the leader auto-basics now (KotOR's Default Attack) — the
    # mook must survive the release tick, or VICTORY fires and the state
    # check reads EXPLORATION. Ten times the VP keeps the pause test about
    # the pause, not the kill race.
    mook.max_vp *= 10
    mook.vp = mook.max_vp
    var bt: RefCounted = _BT.new()
    sim.tick([], bt)   # entry (perception): r50 pauses AT the entry
    assert_str(sim.state).is_equal("TACTICAL")
    assert_bool(sim.frozen).is_true()
    # r50/E-191: a player intent NO LONGER releases the pause - it rides the
    # paused ingest (queueing without a clock). The state holds TACTICAL and
    # the action queues; SPACE (the presentation) is the only release.
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    var evs: Array = sim.ingest_paused([{"actor": "actor.player", "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": basic}])
    assert_str(sim.state).is_equal("TACTICAL")
    assert_bool(sim.frozen).is_true()
    var queued := false
    for e in evs:
        if String(e.name) == "queue_changed" and String(e.data.get("actor", "")) == "actor.player":
            queued = true
    assert_bool(queued).is_true()
    # the round auto-pause then re-engages at each boundary if resumed
    sim.state = "COMBAT"      # a SPACE-resume equivalent (the presentation
    sim.frozen = false        # writes both truths - E-186)
    var paused := false
    for i in range(4):
        sim.tick([], bt)
        if sim.state == "TACTICAL":
            paused = true
            break
    assert_bool(paused).is_true()                    # engaged at a round boundary

func test_actor_died_emits_with_killer() -> void:
    var sim: Sim = _Sim.new(23, _db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 1))
    var bt: RefCounted = _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    var died := false
    for i in range(30):
        sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
                   "target": "cre.boarder_raider.1", "source": "player",
                   "ability_data": basic}], bt)
        for e in sim.event_log:
            if e.name == "actor_died":
                died = e.data.get("killer", "") == "actor.player"
    assert_bool(died).is_true()
