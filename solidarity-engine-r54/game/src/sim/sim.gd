# sim.gd — the headless simulation root (Ch1 §3/§4; the tick executor)
# Owns the clock (fixed 3 s ticks), actors, the director, and the event log.
# This is the object a replay drives and a save dumps. Presentation attaches
# LATER and only reads events (the valve).
class_name Sim
extends RefCounted

var tick_index: int = 0
var round_index: int = 0
var run_seed: int = 0
var rng: RngStreams
const _MovementLayer := preload("res://src/sim/movement_layer.gd")

var director := CombatDirector.new()
var movement = _MovementLayer.new()    # the D-150 movement & input authority (r22 pass II)
var actors: Array = []                    # SimActor (party + hostiles)
var db: DataDB
var event_log: Array = []                # append-only (the replay artifact)
var tick_events: Array = []              # the current tick's events (phase 8 flush)
var _grant_fired: Dictionary = {}        # "ability@round@combat" rate-limit keys (FB-CBT-29; combat-scoped, Phase 7)
var state: String = "EXPLORATION"       # WORLD sub-state (Ch1 §7); affects battery rate
var frozen: bool = false               # SimClock frozen (Dialog/Cutscene/menu/tactical)
var dialogue_active: bool = false       # Ch5 §2: perception entry suppressed while Dialog runs
var watches                            # Ch5 declarative consequence rules (phase 7)
var choice_memory = null               # injected ChoiceMemory store (Phase 7: no bare autoload refs in src/sim)
var world_hook = null                  # Phase 4: the composition's per-tick world pass
var kill_hook = null                   # Phase 4: deaths record into the area diff
var world_ref = null                   # Phase 10: the world service (nav blockers, area queries)
var state_machine                       # Ch1 §7 sub-state machine (freeze semantics)

var _phase_trace: Array = []             # AC-1.3 instrumentation
var _acc: float = 0.0                     # the SimClock accumulator (Ch1 §4)
var _in_tick: bool = false
var combat_log: Array = []                 # tick-stamped log lines (Ch2 §12 projection)
var _bench_roster: Array = []             # benched companion ids (Ch13 §4 party)
var _auto_level_flags: Dictionary = {}    # companion_id -> bool (D-56, opt-in)

func is_auto_level(companion_id: String) -> bool:
    return bool(_auto_level_flags.get(companion_id, false))

func set_auto_level(companion_id: String, on: bool) -> void:
    # the per-companion toggle (D-56 rev 2: opt-in, default OFF; the
    # Captain is always manual regardless of the flag)
    _auto_level_flags[companion_id] = on
var _party_meta: Dictionary = {}          # composition-set extras (leader override, solo_mode)

func advance(delta: float, intents: Array = [], bt: CompanionBT = null) -> int:
    # Ch1 §4: SimClock accumulates physics-frame delta; one tick executes when
    # the accumulator crosses FB-CLK-01 (3.0 s). Frame-rate independent (AC-1.2);
    # frozen states (Dialog/Cutscene/menu/tactical pause) return 0 — pause
    # freezes recharge with it (D-15). The epsilon guards float drift only.
    if frozen or state == "DIALOG" or state == "CUTSCENE" or state == "MENU" or state == "PAUSED":
        return 0
    _acc += delta
    var ran := 0
    while _acc >= 3.0 - 0.000001:
        _acc -= 3.0
        tick(intents, bt)
        ran += 1
    return ran

func _init(seed_value: int = 0, data_db: DataDB = null) -> void:
    run_seed = seed_value
    rng = RngStreams.new(seed_value)
    db = data_db
    director.rng = rng
    director.events = tick_events

func move_input(actor_id: String, target: Vector3, mode: String = "walk", at_step: int = -1) -> void:
    # D-150's input port (r22 pass II): a movement input stamped by physics
    # step. at_step is the GLOBAL step index (the movement layer's clock);
    # -1 = "now" (the next step of the current window — the movement edge).
    # Movement input NEVER rides the tick's intent bus: it starts at the
    # edge, never at the next tick boundary.
    var stamp: int = at_step if at_step >= 0 else int(movement.step_index)
    movement.queue_move(StringName(actor_id), target, mode, stamp)

func add_actor(actor: SimActor) -> void:
    # leadership is the caller's to set (D-57): _player()/roster flows set the
    # flag; the sim never clears it on join (a leaderless party is PartyLogic's
    # downed_handoff domain, not the roster's).
    # D-28 rev 2: the ACTIVE party ceiling is 3 (FB-CBT-10) — a fourth party
    # join is refused loudly (an event, never a crash); the caller routes the
    # companion to the bench instead.
    if actor.is_party():
        var active_count := 0
        for a in actors:
            if a.is_party():
                active_count += 1
        if active_count >= 3:
            events_emit("intent_rejected", {"source": "party_join",
                "ability": String(actor.id), "reason": "BAD_SLOT"})
            return
    actors.append(actor)
    director.actors = actors

func spawn_hostile(creature_id: StringName, id: StringName, position: Vector3) -> SimActor:
    # Enemy from creature data (Ch8 §8; D-84): same machinery as companions.
    var c: CreatureData = db.resolve(creature_id)
    assert(c != null, "UNRESOLVED_ID: %s" % creature_id)
    var a := SimActor.new()
    a.id = id
    a.creature_id = creature_id
    a.faction = &"hostile"
    # r51: display from the data's name_key (localized by the TLK store);
    # the raw cre.* id on the target frame read as gibberish to players
    a.display = String(c.name_key) if String(c.name_key) != &"" else String(creature_id)
    a.stats = c.stats.duplicate()
    a.vp = c.vp
    a.init_vitality()
    a.xp_bounty = c.xp_bounty
    a.weapon_id = c.weapon
    a.position = position
    a.has_battery = c.battery
    actors.append(a)
    director.actors = actors
    return a

# --------------------------------------------------------------- the tick
func tick(intents: Array = [], bt: CompanionBT = null) -> Array:
    # One tick, phases 0-9 in fixed order (Ch1 §4 — a spec invariant).
    # Returns the flushed events for this tick (also appended to event_log).
    _in_tick = true
    _scratch_events.clear()
    tick_index += 1
    director.tick_index = tick_index          # the director stamps its events
    round_index = int((tick_index - 1) / 2) if not director.in_combat else director.round_index
    director.round_index = round_index
    _phase_trace.clear()
    tick_events.clear()
    events_emit("tick_started", {"tick": tick_index, "round": round_index})

    # combat-local round bookkeeping (D-142: combat-local parity, never global)
    if director.in_combat:
        director.round_index = int((tick_index - director.combat_start_tick) / 2)
        if (tick_index - director.combat_start_tick) % 2 == 0 and tick_index > director.combat_start_tick:
            events_emit("round_started", {"round": director.round_index})

    _phase(SimDefs.Phase.BOOKKEEPING); director.phase0_bookkeeping()
    # r22/D-150: the physics-step movement layer resolves this tick's 180-step
    # interval (input stamps, linear motion, quantized boundary positions,
    # `moved` records riding this tick's flush). Replaces the 2.0 m/tick
    # kinematic stand-in (E-106) with the real authority; the walk default
    # preserves the stand-in's displacement exactly.
    # r22/D-150: the movement & input authority. Batch (headless): the whole
    # 180-step window resolves here. Live (real-time, r46/E-178): the steps
    # advanced one per physics frame from the input host — settle only.
    movement.tick_advance(self)
    _phase(SimDefs.Phase.REMOVAL_SWEEP); director.phase1_removal_sweep()
    _phase(SimDefs.Phase.INTENT_INGEST)
    if dialogue_active:
        # Dialog resolves intents through the bridge (dialog_advance); the
        # tick machine is otherwise frozen (D-67) — but phase ordering holds.
        _route_dialogue_intents(intents)
    else:
        # r50: the D-23 "any intent releases the pause" edge is GONE —
        # paused orders ride ingest_paused (SPACE-only release, E-191).
        # A live tick still ingests its batch normally.
        director.phase2_intent_ingest(intents, self)
    _phase(SimDefs.Phase.PERCEPTION); director.phase3_perception(self)
    _phase(SimDefs.Phase.AI_STEP)
    if bt != null:
        director.phase4_ai_step(bt, party_ids(), db)
    _phase(SimDefs.Phase.ARBITRATION); director.phase5_arbitration(db, self)
    _phase(SimDefs.Phase.EFFECTS); director.phase6_effects(self)
    _phase(SimDefs.Phase.TRIGGERS); _triggers_pass()
    if world_hook != null:
        # Phase 4: heartbeats/leash/waves ride the tick's own event flow
        world_hook.call(self)
    if watches != null and not dialogue_active and not _cutscene_playing():
        # Ch5 §7: watches evaluate at phase 7 against the settled world —
        # never during Dialog (fired on the FIRST TICK AFTER Dialog exits)
        # and never during a cutscene (Ch12 §10: markers apply immediately,
        # once-watches fire on the first tick after the cutscene ends).
        # Their events_emit calls ride this tick's phase-8 flush like every
        # other emit — never appended twice.
        watches.evaluate(self, choice_memory if choice_memory != null else _cm_fallback(), [])
    # combat exit check (Ch2 §2): the last hostile death publishes VICTORY in
    # this tick's flush — run the check BEFORE phase 8 so exit events ride the
    # tick's single flush (removal sweep sweeps the corpse next tick, phase 1).
    if director.in_combat:
        if not _any_alive(&"hostile"):
            director.exit_combat("VICTORY", tick_index)
            state = "EXPLORATION"
        elif not _any_alive(&"party"):
            director.exit_combat("WIPE", tick_index)
    _phase(SimDefs.Phase.EVENT_FLUSH); _flush_events()
    _phase(SimDefs.Phase.JOURNAL_SYNC); _journal_sync()

    _in_tick = false
    # AC-1.12: the auto-pause check fires BETWEEN ticks — after the phase
    # machine completes (never mid-tick); its event rides the out-of-tick
    # emit path straight into the append-only log
    _tactical_autopause_check()
    return tick_events

func _phase(p: int) -> void:
    _phase_trace.append(p)

func phase_trace() -> Array:
    return _phase_trace.duplicate()

func _route_dialogue_intents(intents: Array) -> void:
    # while Dialog is active the ONLY intents are dialogue intents. Ch9 §3:
    # "the world goes deaf" — movement and world intents are DROPPED, not
    # queued, and there is no IN_DIALOG rejection code in D-144's closed
    # enum (Phase 7: the invented code is gone; dialogue intents resolve
    # through the bridge, everything else is silently dropped, exactly as
    # the spec's input-routing contract states).
    for intent in intents:
        var kind := String(intent.get("kind", "dialog_advance"))
        if kind == "dialog_advance":
            _dialogue_bridge.dialog_advance(self, int(intent.get("option_index", -1)))
        elif kind == "dialog_skip_line":
            pass      # pacing is presentation (FB-DLG); nothing to resolve
        # everything else: dropped, not queued (the world is deaf)

func _cutscene_playing() -> bool:
    # a cutscene's cursor exists and the composition's service reports playing
    return state == "CUTSCENE"

func _cm_fallback():
    # headless harnesses without an injected store: a fresh no-op store is
    # WRONG (writes would be lost) — return null and let watches skip flag
    # writes gracefully (they guard on it). The composition always injects.
    return null

func party_ids() -> Array:
    var out: Array = []
    for a in actors:
        if a.is_party():
            out.append(String(a.id))
    return out

func set_solo_mode(on: bool) -> void:
    # r22/D-148: entering stealth auto-switches to solo mode (companions
    # cannot stealth — KotOR drops them). The flag round-trips in the party
    # section (§4); the follow layer reads it (movement conformance).
    if bool(_party_meta.get("solo_mode", false)) == on:
        return
    _party_meta["solo_mode"] = on

func is_solo_mode() -> bool:
    # the read side of the D-58 flag (the toggle_solo intent's dedupe check;
    # the follow layer reads it directly)
    return bool(_party_meta.get("solo_mode", false))

func award_party_xp(amount: int, source: String) -> void:
    # D-27/AC-3.3: one award fans out — the Captain (leader) full, EVERY
    # companion (active or benched; the roster's bench members arrive with
    # PartyService wiring) floor(0.8×). No party present: the event only
    # (harness contexts). Shared by kills (director), watches, triggers,
    # cutscene markers (Phase 7 wiring — no more emit-only XP paths).
    if amount <= 0:
        return
    var captain: SimActor = null
    var companions: Array = []
    for a in actors:
        if a.is_party():
            if a.is_leader_flag:
                captain = a
            else:
                companions.append(a)
    if captain == null and companions.is_empty():
        events_emit("xp_gained", {"actor": "party", "amount": amount, "source": source})
        return
    if captain != null:
        Progression.award_xp(self, captain, amount, source)
    var share: int = RulesMath.companion_share(amount)
    for c in companions:
        Progression.award_xp(self, c, share, source)

func _any_alive(faction: StringName) -> bool:
    for a in actors:
        if a.faction == faction and not a.dead and not a.downed:
            return true
    return false

func _stub_event(name: String, data: Dictionary) -> SimEvent:
    # a standalone rejection event for intents resolved OUTSIDE the tick loop
    # (dialogue entry, item ops out of combat) — callers append it to their
    # returned event lists; the tick journal is untouched.
    return SimEvent.new(name, data, tick_index, round_index)

func _last_events() -> Array:
    # the events emitted since the last call, bridge-friendly: outside a tick
    # the scratch hands over AND CLEARS (each bridge call gets exactly its own
    # events back); during a tick the tick_events list is live (phase 8 owns it).
    if _in_tick:
        return tick_events
    var out := _scratch_events
    _scratch_events = []
    return out

var _scratch_events: Array = []
var _dialogue_bridge = null

func dialogue_bridge():
    if _dialogue_bridge == null:
        _dialogue_bridge = preload("res://src/sim/dialogue/dialogue_bridge.gd").new()
    return _dialogue_bridge

func events_emit(name: String, data: Dictionary) -> void:
    # Inside a tick: the event rides this tick's flush (phase 8). Outside one
    # (award_xp between ticks, restore bookkeeping): straight into the
    # append-only log — the next tick's tick_events.clear() must never eat it.
    var e := SimEvent.new(name, data, tick_index, round_index)
    tick_events.append(e)
    if not _in_tick:
        event_log.append(e)
        _scratch_events.append(e)

func _triggers_pass() -> void:
    # Phase 1: world triggers land with WorldService (Phase 4). Combat entry
    # via perception is checked here (Ch2 §2 (a)) — between ticks per §7's
    # pause semantics, we check at the tick boundary this tick consumed.
    # During Dialog, perception entry is SUPPRESSED (Ch5 §2 — nobody wanders
    # into a fight mid-sentence; force_combat is the deliberate exception).
    if not director.in_combat and not dialogue_active and Perception.any_combat_pair(actors):
        director.enter_combat(SimDefs.CombatReason.PERCEPTION, tick_index)
        state = "COMBAT"
        # r50/D-153 (the user's ruling): "enemy spotted" pauses the game —
        # the entry hands the player a frozen beat to target, switch
        # characters and queue actions; SPACE resumes. FB-CLK-09's round
        # pauses then repeat per round boundary. This is the ONE entry
        # pause per combat (never per perception tick).
        if combat_entry_autopause and tactical_autopause:
            state = "TACTICAL"
            frozen = true
            events_emit("sim_state_changed", {"from": "COMBAT", "to": "TACTICAL",
                "auto": true, "why": "enemy_spotted"})

func _flush_events() -> void:
    for e in tick_events:
        event_log.append(e)

var tactical_autopause: bool = true    # D-23 default ON; the settings profile owns it (Ch10 §13)
var combat_entry_autopause: bool = true  # r50/D-153: pause once when perception spots the enemy

func ingest_paused(intents: Array) -> Array:
    # r50/E-191: the paused-order path. While TACTICAL the player switches
    # characters (cycle_leader), sets stances and queues actions; the D-23
    # "releases on player input" edge used to burn the FIRST intent on the
    # release itself, so a queued fight plan could never be issued while
    # paused (the user's ruling: pause -> plan -> SPACE resumes). This runs
    # ONLY the intent phases - no clock, no perception, no arbitration - so
    # the frozen world holds while the queue fills. Events ride the
    # out-of-tick emit path (events_emit during no tick appends to the log
    # AND the scratch the presentation reads).
    if intents.is_empty():
        return []
    _in_tick = false
    for intent in intents:
        var kind := String(intent.get("kind", "action"))
        if kind == "action" or kind == "throw":
            # a queued action while paused needs its data resolved - the
            # quickbar/HUD attaches ability_data; a bare id would reject
            if not intent.has("ability_data") and intent.has("ability"):
                var data: Variant = db.resolve(StringName(String(intent["ability"])))
                if data != null:
                    (intent as Dictionary)["ability_data"] = data
        director.ingest_out_of_tick(intent, self)
    return _last_events()

func _journal_sync() -> void:
    # Phase 9's real content (Phase 7 wiring): tick-stamped combat log lines
    # in the Ch2 §12 shape — a sim-side projection list the HUD reads (zero
    # authoritative state; presentation owns rendering)
    for e in tick_events:
        var line := _log_line_of(e)
        if line != "":
            combat_log.append({"tick": e.tick, "round": e.round, "line": line})

func _log_line_of(e) -> String:
    # the narratable one-liner per event family (Ch2 §12's format; TLK keys
    # arrive with the translation store — Phase 12)
    match e.name:
        "action_resolved":
            var c: Dictionary = e.data.get("check", {})
            return "%s hits %s (%s, margin %d) for %d" % [e.data.get("actor", ""),
                e.data.get("target", ""), c.get("tier", ""), int(c.get("margin", 0)),
                int(e.data.get("damage", 0))]
        "kill_credit":
            return "%s kills %s" % [e.data.get("killer", ""), e.data.get("victim", "")]
        "downed":
            return "%s is downed" % e.data.get("actor", "")
        "revived":
            return "%s revives" % e.data.get("actor", "")
        "intent_rejected":
            return "%s refused (%s)" % [e.data.get("ability", ""), e.data.get("reason", "")]
        "combat_started":
            return "Combat begins (%s)" % e.data.get("reason", "")
        "combat_ended":
            return "Combat ends: %s" % e.data.get("outcome", "")
        _:
            return ""

func _tactical_autopause_check() -> void:
    # AC-1.12 (Phase 7): engages ONLY on combat-local round boundaries
    # ((tick − combat_start) % 2 == 0, D-142), BETWEEN ticks (journal sync —
    # phase 9 — is the spec's designated home for the check), never mid-tick.
    # Releases on SPACE (r50: the D-23 input-release edge is gone - see
    # ingest_paused; the pause tree holds until the player resumes).
    if not tactical_autopause or not director.in_combat:
        return
    if (tick_index - director.combat_start_tick) % 2 == 0 and tick_index > director.combat_start_tick:
        if state == "COMBAT":
            state = "TACTICAL"
            frozen = true
            events_emit("sim_state_changed", {"from": "COMBAT", "to": "TACTICAL",
                "auto": true})

# ------------------------------------------------------------------ dumps
func event_log_lines() -> Array:
    var out: Array = []
    for e in event_log:
        out.append(e.to_line())
    return out

func event_log_hash() -> String:
    var lines := event_log_lines()
    var h := 0
    for line in lines:
        for ch in line.to_utf8_buffer():
            h = (h + ch) * 31
    return "%08x" % (h & 0xFFFFFFFF)

func dump() -> Dictionary:
    # Ch13 §4 payload sections Phase 1 owns: clock, party, sheets (+ combat
    # when paused in fight — the R21 tactical-pause section).
    var party_ids_arr: Array = party_ids()
    var sheets: Dictionary = {}
    for a in actors:
        if a.is_party():
            sheets[String(a.id)] = a.dump()
    # the party section is REAL state (Ch13 §4 / AC-4.13): composition
    # (active ≤ 3 + bench), leader, per-companion stances, solo/auto flags.
    # Bench membership: actors not currently spawned (roster-tracked); the
    # spawned list is the active set. Leader: the flagged actor. Phase 7
    # replaced the hardcoded stub — this section now round-trips.
    var leader_id := ""
    var stances: Dictionary = {}
    var solo_mode := false
    for a in actors:
        if a.is_party():
            if a.is_leader_flag:
                leader_id = String(a.id)
            stances[String(a.id)] = int(a.stance)
    if _party_meta != null:
        # the composition's party metadata (bench roster, solo flag,
        # auto-level settings) — PartyService's sim-side projection
        leader_id = String(_party_meta.get("leader", leader_id))
        solo_mode = bool(_party_meta.get("solo_mode", false))
    var payload := {
        "clock": {"tick_index": tick_index, "run_seed": run_seed,
                  "rng_counters": rng.draws_count()},
        "party": {"active": party_ids_arr.slice(0, 3), "bench": _bench_roster.duplicate(),
                  "leader": leader_id, "stances": stances, "solo_mode": solo_mode,
                  "auto_level": _auto_level_flags.duplicate(true), "flags": {}},
        "sheets": sheets,
    }
    if director.in_combat:
        payload["combat"] = director.dump_combat(self)
    # Ch13 §5 (the braid's missing half, found by the Phase 6 fork corpus):
    # a dead hostile's state is a SOURCE once the fight ends — out-of-
    # combat saves must carry hostile vp/dead or the restore re-spawns
    # the world's actor list ALIVE (the resurrection bug: fork at T after
    # the mook's death loaded it back at full VP). The combat section
    # only exists mid-fight; this section carries the settled world.
    var hostile_state: Dictionary = {}
    for a in actors:
        if not a.is_party():
            hostile_state[String(a.id)] = {"vp": a.vp, "dead": a.dead,
                "position": [a.position.x, a.position.y, a.position.z],
                "nav_target": ([a.nav_target.x, a.nav_target.y, a.nav_target.z]
                               if a.nav_target is Vector3 else [])}
    if hostile_state.size() > 0:
        payload["world_actors"] = hostile_state
    return payload

func restore(payload: Dictionary, roster: Array = []) -> void:
    # Rebuild actors from the sheets dump (the party side); hostile actors
    # are world state (Phase 4's diff) — Phase 1 restore is the party + clock.
    tick_index = int(payload["clock"]["tick_index"])
    round_index = int((tick_index - 1) / 2)
    run_seed = int(payload["clock"]["run_seed"])
    rng = RngStreams.new(run_seed)
    rng.restore_counters(payload["clock"]["rng_counters"])
    director.rng = rng
    director.events = tick_events
    director.round_index = round_index
    event_log.clear()
    tick_events.clear()
    _in_tick = false
    _acc = 0.0
    # Party actors rebuild from sheets; WORLD actors (hostiles) are kept —
    # the world-builder spawned them fresh before restore was called. This is
    # the Ch13 §5 sources-vs-derived split: the sheet is the party's source;
    # the world diff (Phase 4) is the hostiles' source; the combat section
    # carries the mid-fight overlay for both.
    var world_actors: Array = []
    for a in actors:
        if not a.is_party():
            world_actors.append(a)
    actors.clear()
    actors.append_array(world_actors)
    for id_key in payload["sheets"]:
        var a := SimActor.new()
        a.restore(payload["sheets"][id_key])
        a.faction = &"party"
        actors.append(a)
    director.actors = actors
    director.in_combat = false
    # the party section round-trips (Phase 7): leader flag, stances, bench,
    # auto-level flags — composition and stance state survive save/load
    var party_sec: Dictionary = payload.get("party", {})
    _bench_roster = []
    for b in party_sec.get("bench", []):
        _bench_roster.append(String(b))
    _auto_level_flags = {}
    var al: Dictionary = party_sec.get("auto_level", {})
    for k in al:
        _auto_level_flags[String(k)] = bool(al[k])
    var leader_id := String(party_sec.get("leader", ""))
    if leader_id != "":
        for a in actors:
            if a.is_party():
                a.is_leader_flag = (String(a.id) == leader_id)
    var stances: Dictionary = party_sec.get("stances", {})
    for a in actors:
        if a.is_party() and stances.has(String(a.id)):
            a.stance = int(stances[String(a.id)])
    # a saved mid-fight payload carries the R21 `combat` section (tactical
    # pause): initiative/queues/threat/battery/telegraphs. Phase 1 restores
    # in_combat + round bookkeeping; full hostile reconstruction rides the
    # world diff (Phase 4) — the fork test re-spawns world actors from the
    # fixture and then applies the combat section.
    if payload.has("combat"):
        var cbt: Dictionary = payload["combat"]
        director.in_combat = true
        director.combat_start_tick = int(cbt.get("combat_start_tick", tick_index))
        # per-actor combat state: battery segments + threat tables + queues +
        # volatile VP (mid-fight damage state; Ch13 §4's combat section)
        for a in actors:
            var key := String(a.id)
            if cbt["battery"].has(key):
                a.battery.restore(int(cbt["battery"][key]))
            if cbt["threat"].has(key):
                a.threat.restore(cbt["threat"][key])
            if cbt["vp"].has(key):
                a.vp = int(cbt["vp"][key])
                if a.vp <= 0:
                    if a.is_party():
                        a.downed = true
                    else:
                        a.dead = true
        for a in actors:
            if cbt["queues"].has(String(a.id)):
                a.queue.restore(cbt["queues"][String(a.id)])
        # r22: the parked telegraphs + the spent grant keys round-trip (the
        # fork corpus caught their absence — one divergent event downstream)
        if cbt.has("telegraphs"):
            for k in cbt["telegraphs"].keys():
                var tg: Dictionary = cbt["telegraphs"][k]
                var slot: Dictionary = tg["slot"]
                director._telegraphs[StringName(String(k))] = {
                    "slot": {"ability": StringName(String(slot["ability"])),
                             "target": StringName(String(slot["target"])),
                             "granted_by": StringName(String(slot.get("granted_by", "")))},
                    "resolve_tick": int(tg["resolve_tick"])}
        if cbt.has("grant_fired"):
            for k in cbt["grant_fired"]:
                _grant_fired[String(k)] = true
    if payload.has("world_actors"):
        # the settled-world section: hostile vp/dead overlay the freshly
        # spawned world actors (Ch13 §5's sources-vs-derived split, closed
        # by Phase 6's corpus — the world-builder spawns, this settles)
        for id_key in payload["world_actors"]:
            var wa: SimActor = _find_actor(String(id_key))
            if wa != null:
                wa.vp = int(payload["world_actors"][id_key]["vp"])
                wa.dead = bool(payload["world_actors"][id_key]["dead"])
                var hpos: Array = payload["world_actors"][id_key].get("position", [])
                if hpos.size() == 3:
                    wa.position = Vector3(float(hpos[0]), float(hpos[1]), float(hpos[2]))
                var hnav: Array = payload["world_actors"][id_key].get("nav_target", [])
                wa.nav_target = Vector3(float(hnav[0]), float(hnav[1]), float(hnav[2])) if hnav.size() == 3 else null
    # r22/D-150: the movement clock is DERIVED (tick_index × 180 steps) —
    # the layer holds no independent time, so nothing extra round-trips
    movement.step_index = tick_index * _MovementLayer.STEPS_PER_TICK
    # r22 pass III (D-151): nav routes are derived too — rebuilt from the
    # restored position + target; the static map routes identically
    movement.rebuild_paths(self)
    if payload.has("combat") and payload["combat"].has("initiative"):
        # initiative scores restore BEFORE the world re-spawns hostiles (the
        # world-builder's spawn then slots reinforcements via _rebuild_order —
        # Ch2 §3: reinforcement rolls from the stream, order stays stable)
        var pos := 0
        for row in payload["combat"]["initiative"]:
            var act := _find_actor(String(row["actor"]))
            if act != null:
                act.initiative = int(row["score"])
                act.initiative_pos = pos
            pos += 1
        director._rebuild_order()
    else:
        # r22: an out-of-combat restore still needs an arbitration order —
        # the trunk keeps its post-exit _order (never cleared on combat end),
        # so a fork restored without one would skip queue pops entirely and
        # diverge one event later (the fork corpus caught it: a leftover
        # requeued slot survived in the trunk, never popped in the fork).
        # Rebuild from live actors; the sheets carry initiative.
        director._rebuild_order()

func _find_actor(id: String) -> SimActor:
    for a in actors:
        if String(a.id) == id:
            return a
    return null
