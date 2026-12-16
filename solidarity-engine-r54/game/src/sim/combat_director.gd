# combat_director.gd — Ch2 §2/§3/§6/§7 + Ch1 §4/§5 machinery
# Combat lifecycle (entry/exit atomicity), initiative, and the per-tick
# arbitration that resolves each claimed slot. Pure sim: emits SimEvents into
# an event sink; consumes intents. No presentation imports (AC-1.10/2.x).
class_name CombatDirector
extends RefCounted

var actors: Array = []            # SimActor list
var in_combat: bool = false
var combat_reason: int = -1
var combat_start_tick: int = -1
var rng: RngStreams              # not owned; passed in
var events: Array = []           # per-tick event sink (sim gathers + flushes)
var tick_index: int = 0
var round_index: int = 0
var difficulty: int = 1          # 0 story / 1 standard / 2 tactical (D-23)

# FB-CBT-09 (enemy->party only) reads the feel projection (Phase 7; the
# local const triple was a copy). Lazily built shared table.
static var _default_feel: FeelTable = null
var feel: FeelTable

func _difficulty_scale() -> float:
    if feel == null:
        if _default_feel == null:
            _default_feel = FeelTable.new()
        feel = _default_feel
    var v: Variant = feel.get_value("FB-CBT-09")
    var arr: Array = v if v is Array else [0.5, 1.0, 1.5]
    if difficulty >= 0 and difficulty < arr.size():
        return float(arr[difficulty])
    return 1.0

var _order: Array = []            # arbitration order: initiative desc, actor ID
var _damage_ledger: Dictionary = {}   # victim_id -> {attacker_id -> cumulative damage} (AC-8.7)
var _bt_claims: Dictionary = {}       # actor_id -> {ability, target} (D-59 empty-slot claims, per-tick)
var _telegraphs: Dictionary = {}      # actor_id -> {slot, resolve_tick} (AC-2.13 windup holds)
var _lead_memory: Dictionary = {}     # actor_id -> last threat lead (D-42 lead-change tracking)

# ---------------------------------------------------------------- entry/exit
func enter_combat(reason: int, tick: int) -> void:
    # Ch2 §2: atomic — snap ALL batteries FULL, roll initiative, emit, rate
    # switches to combat on the following bookkeeping.
    assert(not in_combat)
    in_combat = true
    combat_reason = reason
    combat_start_tick = tick
    tick_index = tick
    _damage_ledger.clear()        # per-combat kill-credit ledger (AC-8.7)
    var participants: Array = []
    for a in actors:
        if a.dead or a.downed:
            continue
        participants.append(String(a.id))
        if a.battery.snap_full():
            events.append(SimEvent.new("battery_changed", {"actor": String(a.id), "to": 6, "segments": 6}, tick, round_index))
    # STABLE PAYLOAD ORDER (the Phase 7 known-issue fix): insertion order
    # differs between a trunk (party spawned first) and a fork (restore
    # rebuilds world actors first) — the EVENT must not depend on list
    # construction history. Ch1 §6 determinism: participants sorts by id.
    participants.sort()
    _roll_initiative(tick)
    # r22/D-148: "Combat cancels Stealth mode" — entry flips every hider
    # VISIBLE (stealth_broken{COMBAT_ENTRY})
    for a in actors:
        _break_stealth(a, "COMBAT_ENTRY")
    events.append(SimEvent.new("combat_started",
        {"participants": participants, "reason": reason_name(reason)}, tick, round_index))
    _rebuild_order()

func exit_combat(outcome: String, tick: int) -> void:
    # Ch2 §2: publishes in the same tick's flush; battery rate switches on the
    # NEXT tick (bookkeeping reads in_combat afterwards). Called AFTER phase 8's
    # flush: append to both tick_events (this tick's return) and the log (truth).
    in_combat = false
    events.append(SimEvent.new("combat_ended", {"outcome": outcome}, tick, round_index))
    if outcome == "VICTORY":
        for a in actors:
            if a.downed and not a.dead:
                a.vp = int(round(float(a.max_vp) * 0.25))   # FB-CBT-22
                a.downed = false
                events.append(SimEvent.new("revived", {"actor": String(a.id), "vp_frac": 0.25}, tick, round_index))

func end_combat_area_transition(sim, tick: int) -> void:
    # r22/D-149: the zone transition is the one mid-fight escape. Called by
    # the world service OUT of a tick — the combat_ended event must ride
    # sim.events_emit (out-of-tick appends go straight to the log; a
    # tick_events append here would be eaten by the next tick's clear).
    # No auto-revive: that is VICTORY's alone; downed members travel with
    # the party (they are not "living" for the gather gate).
    in_combat = false
    _bt_claims.clear()
    _telegraphs.clear()
    if sim != null:
        # events_emit stamps the sim's current tick/round itself
        sim.events_emit("combat_ended", {"outcome": "AREA_TRANSITION"})

func _roll_initiative(tick: int) -> void:
    # Ch2 §3: 3d6 + best of (Interpersonal, Musical) − 10, once per combat,
    # stream purpose "initiative" (D-143). Order fixed for the whole combat;
    # ties broken by actor ID.
    for a in actors:
        if a.dead or a.downed:
            continue
        var r := rng.d6(String(a.id), "initiative") + rng.d6(String(a.id), "initiative") + rng.d6(String(a.id), "initiative")
        a.initiative = RulesMath.initiative_score(
            int(a.stats.get("INTERPERSONAL", 10)), int(a.stats.get("MUSICAL", 10)), r)
    _rebuild_order()
    # Ch2 §10's payload: initiative_rolled{actor, score, position} — position
    # is the arbitration rank (1-based, from the settled order; Phase 7 fix:
    # the field was always 0)
    var pos := 1
    for a in _order:
        if a.dead or a.downed:
            continue
        a.initiative_pos = pos
        events.append(SimEvent.new("initiative_rolled",
            {"actor": String(a.id), "score": a.initiative, "position": pos}, tick, round_index))
        pos += 1

func reinforcement_join(actor: SimActor, tick: int) -> void:
    # Ch2 §3: rolls and slots into the existing order by score — nobody re-rolls.
    var r := rng.d6(String(actor.id), "initiative") + rng.d6(String(actor.id), "initiative") + rng.d6(String(actor.id), "initiative")
    actor.initiative = RulesMath.initiative_score(
        int(actor.stats.get("INTERPERSONAL", 10)), int(actor.stats.get("MUSICAL", 10)), r)
    _rebuild_order()
    var pos_r := 1
    for a in _order:
        a.initiative_pos = pos_r
        pos_r += 1
    events.append(SimEvent.new("initiative_rolled",
        {"actor": String(actor.id), "score": actor.initiative,
         "position": actor.initiative_pos}, tick, round_index))

func _rebuild_order() -> void:
    _order = actors.duplicate()
    _order.sort_custom(func(a, b):
        if a.initiative != b.initiative:
            return a.initiative > b.initiative
        return String(a.id) < String(b.id))

func order() -> Array:
    return _order.duplicate()

func reason_name(reason: int) -> String:
    return ["PERCEPTION", "PLAYER_ATTACK", "SCRIPT", "RESTORE"][reason]

# ------------------------------------------------------------- the tick phases
func phase0_bookkeeping() -> void:
    # battery recharge (combat rate when in_combat), threat decay (FB-CBT-19)
    for a in actors:
        if a.dead:
            continue
        var ch: Dictionary = a.battery.recharge(in_combat)
        if not ch.is_empty():
            events.append(SimEvent.new("battery_changed",
                {"actor": String(a.id), "from": ch["from"], "to": ch["to"], "segments": ch["to"]},
                tick_index, round_index))
        a.threat.decay_tick()
        # proximity threat (Ch2 §6): un-engaged enemy within 10 m +1/tick
        if in_combat and not a.downed:
            for b in actors:
                if b.faction != a.faction and not b.dead and not b.downed:
                    if a.position.distance_to(b.position) <= a.threat.PROXIMITY_RADIUS():
                        a.threat.on_proximity(b.id)

func phase1_removal_sweep() -> void:
    # finalize deaths from the previous tick (Ch1 phase 1)
    for a in actors:
        if a.dead:
            continue
        if a.vp <= 0 and not a.is_party() and not a.dead:
            a.dead = true

func ingest_out_of_tick(intent: Dictionary, sim = null) -> void:
    # r50/E-191: the paused-order path (sim.ingest_paused calls this per
    # intent). One intent at a time, out of a tick: the SAME validation as
    # phase2 (queue gates, stance, leader cycle, throw) but the events land
    # on the sim's out-of-tick emit path (events_emit outside a tick
    # appends to the log + scratch the presentation reads) instead of the
    # tick's flush list. A queue mutation here mirrors queue_changed the
    # same way (the HUD readout answers while the world is frozen).
    if sim == null:
        return
    var sink: Array = events          # keep phase2's shape: it appends to
    events = []                       # `events`; we re-emit through the sim
    _ingest_one(intent, sim)
    var produced: Array = events
    events = sink
    if not produced.is_empty() and sim != null:
        for e in produced:
            sim.events_emit(String(e.name), e.data)

func phase2_intent_ingest(intents: Array, sim = null) -> void:
    # Validated slot claims (Ch1 §4): gates run HERE — battery binary,
    # armed state, target validity. Rejections emit intent_rejected.
    # Non-action intents ride the same bus: set_stance (Ch2 §7), cycle_leader
    # (Ch4 §3, FB-INP-04), untarget (D-149's disengage — FB-INP-18),
    # toggle_stealth (D-148) and toggle_solo (FB-INP-05) — party state
    # mutations are intents.
    for intent in intents:
        _ingest_one(intent, sim)

func _ingest_one(intent: Dictionary, sim = null) -> void:
    # ONE intent (the phase2 loop's body, r50's extraction): validation and
    # queueing exactly as in-tick, so a paused order and a live order share
    # one code path (a divergence here would make pause-queued actions
    # resolve differently - the fork corpus would catch it).
    var kind: String = String(intent.get("kind", "action"))
    if kind == "set_stance":
        _ingest_set_stance(intent)
        return
    if kind == "cycle_leader":
        _ingest_cycle_leader(intent, sim)
        return
    if kind == "untarget":
        _ingest_untarget(intent)
        return
    if kind == "toggle_stealth":
        _ingest_toggle_stealth(intent, sim)
        return
    if kind == "toggle_solo":
        _ingest_toggle_solo(intent, sim)
        return
    if kind == "throw":
        # Ch2 §8 (D-40): a grenade throw is an attack intent carrying an
        # item — enqueues like any action; the throw auto-lands, the
        # CONTEST is per-target at resolve time (aoe_resolved)
        _ingest_throw(intent)
        return
    var actor := _by_id(intent["actor"])
    if actor == null:
        return
    var ability_id := StringName(String(intent["ability"]))
    var ability: AbilityData = intent.get("ability_data", null)
    if ability == null:
        events.append(SimEvent.new("intent_rejected",
            {"source": intent.get("source", "player"), "ability": String(ability_id),
             "reason": "UNRESOLVED_ID"}, tick_index, round_index))
        return
    var target_id := StringName(String(intent.get("target", "")))
    var target := _by_id(target_id)
    if target == null or target.dead or (target.downed and target.is_party()):
        events.append(SimEvent.new("intent_rejected",
            {"source": intent.get("source", "player"), "ability": String(ability_id),
             "reason": "TARGET_INVALID"}, tick_index, round_index))
        return
    # r22/D-147: an attack intent SETS the attacker's current_target —
    # "the opponent the player is targeting" is what the MELEE/RANGED
    # policies close on; r22/D-148: acting from stealth breaks the mode
    # first (the intent is still accepted and queued)
    actor.current_target = target_id
    _break_stealth(actor, "ACTION")
    # Ch2 §2 (b) PLAYER_ATTACK entry: an attack intent on a hostile while
    # out of combat ENTERS COMBAT first (reason PLAYER_ATTACK), then the
    # intent queues normally (Phase 7 — the enum value existed with no
    # code path)
    if not in_combat and not target.is_party():
        enter_combat(SimDefs.CombatReason.PLAYER_ATTACK, tick_index)
    match ability.type:
        AbilityData.Type.BATTERY:
            if not actor.battery.is_full():
                events.append(SimEvent.new("intent_rejected",
                    {"source": intent.get("source", "player"), "ability": String(ability_id),
                     "reason": "BATTERY_NOT_READY"}, tick_index, round_index))
                return
        AbilityData.Type.WEAPONSKILL:
            if not actor.armed.get(String(ability_id), false):
                events.append(SimEvent.new("intent_rejected",
                    {"source": intent.get("source", "player"), "ability": String(ability_id),
                     "reason": "NOT_ARMED"}, tick_index, round_index))
                return
    actor.queue.append(ability_id, target_id)
    _mirror_queue(actor)

func _ingest_throw(intent: Dictionary) -> void:
    # the throw enqueues as the actor's action (Ch2 §8: "throwing is an
    # attack intent carrying a grenade item"); gates: target must resolve
    # (point or actor), the item must be a grenade the party holds.
    # Ch2 §2 (b): a throw at a hostile out of combat ENTERS COMBAT first
    # (PLAYER_ATTACK — a grenade is an attack like any other)
    var actor := _by_id(String(intent.get("actor", "")))
    if actor == null:
        return
    var item_id := String(intent.get("item", ""))
    var target_id := String(intent.get("target", ""))
    var target := _by_id(target_id)
    if target == null:
        events.append(SimEvent.new("intent_rejected",
            {"source": intent.get("source", "player"), "ability": item_id,
             "reason": "TARGET_INVALID"}, tick_index, round_index))
        return
    # r22: a throw is an attack intent — targeting + stealth break apply
    actor.current_target = StringName(target_id)
    _break_stealth(actor, "ACTION")
    if not in_combat and not target.is_party():
        enter_combat(SimDefs.CombatReason.PLAYER_ATTACK, tick_index)
    actor.queue.append(StringName(item_id), StringName(target_id))
    _mirror_queue(actor)

func _ingest_untarget(intent: Dictionary) -> void:
    # r22/D-149 (FB-INP-18, the KotOR "cancel combat" key): the disengage
    # untarges the current enemy ONLY — combat does not end, pursuit
    # continues, the hostile's next arbitration still lands. The escape is
    # the zone transition (world service, party-gathered gate).
    var actor := _by_id(StringName(String(intent.get("actor", ""))))
    if actor == null:
        return
    actor.current_target = &""
    events.append(SimEvent.new("untargeted", {"actor": String(actor.id)},
        tick_index, round_index))

func _ingest_toggle_stealth(intent: Dictionary, sim) -> void:
    # r22/D-148 (FB-INP-10): player-only toggle. Gates: not in combat
    # ("Combat cancels Stealth mode" — the manual's rule), generator
    # equipped (belt slot). Entering auto-switches to solo mode (companions
    # cannot stealth — KotOR drops them).
    var actor := _by_id(StringName(String(intent.get("actor", ""))))
    if actor == null:
        return
    if in_combat:
        events.append(SimEvent.new("intent_rejected",
            {"source": intent.get("source", "player"), "ability": "toggle_stealth",
             "reason": "IN_COMBAT"}, tick_index, round_index))
        return
    if not _has_stealth_generator(actor):
        events.append(SimEvent.new("intent_rejected",
            {"source": intent.get("source", "player"), "ability": "toggle_stealth",
             "reason": "BAD_SLOT"}, tick_index, round_index))
        return
    if actor.stealth_mode == SimDefs.StealthMode.HIDDEN:
        _set_stealth(actor, SimDefs.StealthMode.VISIBLE, "")
    else:
        _set_stealth(actor, SimDefs.StealthMode.HIDDEN, "")
        if sim != null and actor.is_leader_flag:
            sim.set_solo_mode(true)   # auto-solo: stealth puts you alone

func _has_stealth_generator(actor: SimActor) -> bool:
    # the belt slot's equipped item IS the generator (Ch7 §7 — a pure
    # equipment check, no stats, no charges)
    if actor.equipment == null:
        return false
    var belt: String = String(actor.equipment.assignments.get(String(actor.id), {}).get("belt", ""))
    return belt == "item.stealth_field_generator"

func _set_stealth(actor: SimActor, mode: int, cause: String) -> void:
    if actor.stealth_mode == mode:
        return
    var from_mode: String = "HIDDEN" if actor.stealth_mode == SimDefs.StealthMode.HIDDEN else "VISIBLE"
    var to_mode: String = "HIDDEN" if mode == SimDefs.StealthMode.HIDDEN else "VISIBLE"
    actor.stealth_mode = mode
    events.append(SimEvent.new("stealth_changed",
        {"actor": String(actor.id), "from": from_mode, "to": to_mode},
        tick_index, round_index))
    if mode == SimDefs.StealthMode.VISIBLE and cause != "":
        events.append(SimEvent.new("stealth_broken",
            {"actor": String(actor.id), "cause": cause}, tick_index, round_index))

func _break_stealth(actor: SimActor, cause: String) -> void:
    # D-148's break conditions land here: ACTION intents, combat entry,
    # detection. (RUNNING joins with the movement layer's mode field.)
    if actor.stealth_mode == SimDefs.StealthMode.HIDDEN:
        _set_stealth(actor, SimDefs.StealthMode.VISIBLE, cause)

func _resolve_throw(actor: SimActor, slot: Dictionary, db: DataDB, sim) -> void:
    # D-40 rev 2 (Ch2 §8): the throw lands at the aimed location; the THROWER
    # contests every actor inside the item's radius — 3d6 + (Spatial − 10) +
    # item accuracy vs that target's best dodge stat (item defense_stats,
    # default [Spatial]) as the DC. One roll per target, stream purpose
    # "aoe:<target_id>" (D-143). FAIL = 50% damage (minimum 1), ladder
    # otherwise. FRIENDLY FIRE IS ON (FB-CBT-25): every actor in radius
    # contests, allies included — a grenade is a commitment.
    var item_id := String(slot["ability"])
    var item_data: Dictionary = _grenade_data(item_id, db)
    var target := _by_id(StringName(String(slot["target"])))
    if target == null:
        events.append(SimEvent.new("intent_rejected",
            {"source": "arbitration", "ability": item_id, "reason": "TARGET_INVALID"},
            tick_index, round_index))
        return
    # r22/D-147: "use grenades until the stack is empty" — a throw consumes
    # one grenade from the party stack when the inventory is wired (bare
    # harness sims without the service keep the pre-r22 behavior)
    if actor.inventory != null:
        actor.inventory.remove("party", item_id, 1, sim)
    var radius: float = float(item_data.get("radius", 3.0))    # FB-CBT-24
    var accuracy: int = int(item_data.get("accuracy", 0))
    var base: int = int(item_data.get("damage_base", 6))
    var def_pair: Array = item_data.get("defense_stats", [&"SPATIAL"])
    var center: Vector3 = target.position
    var hits: Array = []
    # stable order: sorted actor ids (E-102 — payload order is never
    # construction history)
    var in_radius: Array = []
    for a in actors:
        if a.dead or a.downed:
            continue
        if a.position.distance_to(center) <= radius:
            in_radius.append(a)
    in_radius.sort_custom(func(x, y): return String(x.id) < String(y.id))
    # navmesh LOS (Ch8 §3, deferred from Phase 8): a blocker wall between
    # the blast center and a target excludes that target from the contest —
    # cover breaks sightlines, the radius alone does not. Blockers come
    # from the current area's nav_graph through the sim's world ref (the
    # director stays content-blind); a missing world/no nav_graph means no
    # blockers (the harness's bare sims behave exactly as before — their
    # golden hashes depend on it).
    # r22 pass III (D-151): the SAME rule now rides the world nav host —
    # PhysicsDirectSpaceState3D raycasts against the authored full-height
    # wall bodies once the servers commit (E-152), E-105's authored segment
    # math until then (identical answers: the bodies are lifted from the
    # same segments). A missing world / no nav_graph still means no
    # blockers — bare sims stay byte-identical.
    var nav = _world_nav(sim)
    if nav != null and nav.has_occluders():
        var visible: Array = []
        for a in in_radius:
            if nav.los_clear(center, a.position):
                visible.append(a)
            else:
                events.append(SimEvent.new("aoe_blocked",
                    {"target": String(a.id), "by": "nav_blocker"},
                    tick_index, round_index))
        in_radius = visible
    for a in in_radius:
        var purpose := "aoe:" + String(a.id)
        var roll := rng.d6(String(actor.id), purpose) + rng.d6(String(actor.id), purpose) + rng.d6(String(actor.id), purpose)
        var thrower_stat: int = actor.effective(&"SPATIAL")
        var dc: int = _best_effective(a, def_pair, "DEFENSE")
        var check := RulesMath.check(thrower_stat, dc, roll, accuracy)
        var dmg: int = RulesMath.aoe_ladder_damage(base, check["tier"])
        hits.append({"target": String(a.id), "attack_margin": int(check["margin"]),
                     "tier": check["tier_name"], "damage": dmg})
    events.append(SimEvent.new("aoe_resolved",
        {"thrower": String(actor.id), "item": item_id,
         "center": [center.x, center.y, center.z], "radius": radius,
         "hits": hits}, tick_index, round_index))
    # the damage lands as NON-ACTION damage (Ch2 §10: damage_applied — DoTs,
    # AoE ticks) and rides the ledger (kill credit) + threat
    for h in hits:
        var victim := _by_id(StringName(String(h["target"])))
        if victim == null or victim.dead:
            continue
        var post := victim.spend_vitality(int(h["damage"]))
        victim.threat.on_damage(actor.id, int(h["damage"]))
        var victim_id := String(victim.id)
        if not _damage_ledger.has(victim_id):
            _damage_ledger[victim_id] = {}
        var ledger: Dictionary = _damage_ledger[victim_id]
        ledger[String(actor.id)] = int(ledger.get(String(actor.id), 0)) + int(h["damage"])
        events.append(SimEvent.new("damage_applied",
            {"target": victim_id, "source": String(actor.id),
             "amount": int(h["damage"]), "tier": String(h["tier"]),
             "after_vp": post}, tick_index, round_index))
        if victim.vp == 0:
            _on_actor_zeroed(victim, actor, sim)

func _grenade_data(item_id: String, db) -> Dictionary:
    # grenade items live as dict content (the item layer) — .tres WeaponData
    # is a different citizen; return {} when unresolved
    var data: Variant = db.resolve(StringName(item_id))
    if data is Dictionary:
        return data
    return {}

func _on_actor_zeroed(victim: SimActor, attacker: SimActor, sim) -> void:
    # shared zero-VP handling for non-queue damage paths (AoE today; DoTs
    # later): downed/kill_credit/actor_died/XP + the world kill hook — the
    # same writes _resolve makes for a queue action
    if victim.is_party():
        events.append(SimEvent.new("downed", {"actor": String(victim.id), "cause": "aoe"},
            tick_index, round_index))
        victim.queue.clear_all()
        _mirror_queue(victim)
    else:
        var victim_id := String(victim.id)
        # r22/F-32: the killer is the actor whose action resolved the kill —
        # here the thrower. The damage ledger is the FALLBACK (environment
        # deaths with no resolving action), not the primary rule.
        var killer := _kill_credit_for(victim_id, attacker)
        events.append(SimEvent.new("kill_credit", {"killer": killer, "victim": victim_id},
            tick_index, round_index))
        events.append(SimEvent.new("actor_died", {"actor": victim_id, "killer": killer},
            tick_index, round_index))
        _award_kill_xp(sim, victim)
        if sim.kill_hook != null:
            sim.kill_hook.call(sim, victim_id)

func _kill_credit_for(victim_id: String, attacker: SimActor) -> String:
    # Ch2 §5 (r22/F-32): killer = the resolving action's actor; the top-
    # cumulative-damage ledger breaks ties only for deaths with no resolving
    # action (environment/DoT) — and a death with NO contributor at all is
    # SELF_KILL (the victim did it to themselves). KotOR grants its extra
    # action on a kill to the actor that made it.
    if attacker != null and not attacker.dead:
        return String(attacker.id)
    var winner := _ledger_winner(victim_id)
    if winner != "":
        return winner
    return "SELF_KILL"

func _resolve_item_use(actor: SimActor, claim: Dictionary, db: DataDB, sim) -> void:
    # r22/D-147: the SUPPORT policy's item claim resolves through the item
    # pipeline (inventory_service.resolve_medical — the heal rolls on the
    # USER's item_heal stream, decrements the party stack, applies the VP).
    # The claim is per-tick like every BT claim (D-59); item resolution is
    # deterministic and stream-disciplined either way.
    var item_id := String(claim["ability"])
    var target_id := String(claim["target"])
    if actor.inventory == null:
        return    # bare harness: no inventory, no item resolution
    var target := _by_id(StringName(target_id))
    if target == null or target.dead:
        return
    # resolve_medical emits through sim.events_emit — inside a tick that
    # rides this tick's flush directly (director.events IS tick_events;
    # appending the returned array again would duplicate the events)
    actor.inventory.resolve_medical(String(actor.id), target_id, item_id, sim)

func _ingest_toggle_solo(intent: Dictionary, sim) -> void:
    # FB-INP-05 (V key, r22 gap fix): solo mode is a party state mutation, and
    # party state mutations are intents (phase2's own header rule) — this is
    # the intent path the presentation router uses. The sim's set_solo_mode
    # stays the one writer; the event announces the flip (the HUD and any
    # legend read it from the stream, never from the sheet).
    if sim == null:
        return
    var current: bool = sim.is_solo_mode()
    sim.set_solo_mode(not current)      # no-ops when unchanged
    if sim.is_solo_mode() == current:
        return
    events.append(SimEvent.new("solo_mode_changed", {"to": not current},
        tick_index, round_index))

func _ingest_set_stance(intent: Dictionary) -> void:
    # Ch2 §7 stance set: party non-leader only (the leader has no stance, D-57);
    # closed set = D-147's four (MELEE/RANGED/GRENADIER/SUPPORT — replaces
    # Aggressive/Ranged/Hold, S-06).
    var actor := _by_id(StringName(String(intent.get("actor", ""))))
    if actor == null or not actor.is_party() or actor.is_leader_flag:
        return
    var to := int(intent.get("stance", 0))
    if to < 0 or to > 3:
        return
    var from := actor.stance
    if from == to:
        return
    actor.stance = to
    events.append(SimEvent.new("stance_changed",
        {"actor": String(actor.id), "from": from, "to": to},
        tick_index, round_index))

func _ingest_cycle_leader(intent: Dictionary, sim) -> void:
    # Ch4 §3 / FB-INP-04: Tab cycles leadership over living party members,
    # stable party order, downed members skipped (switch-onto-downed refused).
    var actors_of_party: Array = []
    for a in actors:
        if a.is_party() and not a.dead:
            actors_of_party.append(a)
    if actors_of_party.size() < 2:
        return
    var current: SimActor = null
    for a in actors_of_party:
        if a.is_leader_flag:
            current = a
    if current == null:
        return
    # next living member after the current one, wrapping (stable order)
    var idx := actors_of_party.find(current)
    var next_a: SimActor = actors_of_party[(idx + 1) % actors_of_party.size()]
    while next_a.downed or next_a.dead:
        idx += 1
        next_a = actors_of_party[(idx + 1) % actors_of_party.size()]
    if next_a == current:
        return
    current.is_leader_flag = false
    next_a.is_leader_flag = true
    # r22/D-147: a switched-away ex-leader takes the weapon-appropriate
    # default stance (KotOR's Default Attack uses the equipped weapon —
    # ranged weapon -> RANGED, else MELEE; GRENADIER/SUPPORT are explicit
    # player choices, never defaults)
    current.stance = _default_stance_for(current, sim)
    if sim != null:
        sim.events_emit("leader_switched", {"from": String(current.id),
            "to": String(next_a.id), "auto": false})
    else:
        events.append(SimEvent.new("leader_switched",
            {"from": String(current.id), "to": String(next_a.id), "auto": false},
            tick_index, round_index))

func _default_stance_for(actor: SimActor, sim) -> int:
    # weapon-appropriate default (Ch2 §7): the equipped right weapon's tags
    # carry melee/ranged/thrown (WeaponData.tags); dict-content weapons
    # without tags and unarmed actors default MELEE.
    var weapon_id: StringName = actor.weapon_id
    if actor.equipment != null:
        var right: String = String(actor.equipment.assignments.get(String(actor.id), {}).get("right_weapon", ""))
        if right != "":
            weapon_id = StringName(right)
    if sim == null or sim.db == null or weapon_id == StringName(""):
        return SimDefs.Stance.MELEE
    var data: Variant = sim.db.resolve(weapon_id)
    if data == null:
        return SimDefs.Stance.MELEE
    var tags: Variant = data.get("tags") if data is Dictionary else data.tags
    if tags is Array:
        for t in tags:
            if String(t) == "ranged" or String(t) == "thrown":
                return SimDefs.Stance.RANGED
    return SimDefs.Stance.MELEE

func _mirror_queue(actor: SimActor) -> void:
    # Ch2 §10: every queue mutation mirrors to queue_changed{actor, slots}.
    events.append(SimEvent.new("queue_changed",
        {"actor": String(actor.id), "slots": actor.queue.dump()},
        tick_index, round_index))

func phase3_perception(sim = null) -> void:
    # r22 pass III (D-151): sight now needs the LOS gate (room pre-filter +
    # raycast) when the area authored walls — the D-04 fold, walled. HEARD
    # stays radius-only (sound goes through walls).
    var los := _perception_los(sim)
    for a in actors:
        Perception.refresh(a, actors, los)
    # r22/D-148 rev 2: the stealth detection check — ONE roll per 6-tick
    # window (18 s ≙ 3 rounds, FB-CLK-11, the battery-recharge length), the
    # HIDER's roll from their check:STEALTH stream, compared against EACH
    # observing hostile's lower-of (Spatial, Musical) DC. Perception skips
    # HIDDEN actors (perception.gd); this is the only way back to sight.
    # LOS rides the radius gate until D-151's raycast sweep lands.
    _stealth_detection_window(sim)
    # D-42 (Phase 7): threat_lead_changed{enemy, new_leader} — each actor's
    # selection lead is tracked across ticks; a change publishes (the
    # "you have its attention" nameplate feed, Ch9)
    for a in actors:
        if a.dead or a.downed or a.threat.entries().is_empty():
            continue
        var lead: StringName = a.threat.select(_positions())
        var prev: Variant = _lead_memory.get(String(a.id), null)
        if prev != null and String(prev) != String(lead) and lead != StringName(""):
            events.append(SimEvent.new("threat_lead_changed",
                {"enemy": String(a.id), "new_leader": String(lead)},
                tick_index, round_index))
        if lead != StringName(""):
            _lead_memory[String(a.id)] = lead

func _stealth_detection_window(sim = null) -> void:
    # fires on 6-tick boundaries (tick % 6 == 0, tick > 0 — deterministic,
    # replay-stable); a hider entering mid-window waits for the boundary
    # (the check is time-boxed, not proximity-boxed). Noise-triggered
    # off-cadence checks arrive with the interaction layer's noise pings.
    if tick_index <= 0 or tick_index % 6 != 0:
        return
    var sight := Perception.SIGHT
    for hider in actors:
        if not hider.is_party() or hider.dead or hider.downed:
            continue
        if hider.stealth_mode != SimDefs.StealthMode.HIDDEN:
            continue
        var los := _perception_los(sim)
        var observers: Array = []
        for foe in actors:
            if foe.is_party() or foe.dead or foe.downed:
                continue
            if foe.position.distance_to(hider.position) <= sight:
                # r22 pass III (D-151): in-range AND unblocked — the sweep's
                # in-range+LOS gate; a hider behind a wall is not observed
                if los.is_valid() and not los.call(foe.position, hider.position):
                    continue
                observers.append(foe)
        if observers.is_empty():
            continue
        observers.sort_custom(func(x, y): return String(x.id) < String(y.id))
        # ONE roll (D-148 rev 2): the stealther's, vs each spotter's stat
        var purpose := "check:STEALTH"
        var roll := rng.d6(String(hider.id), purpose) \
            + rng.d6(String(hider.id), purpose) + rng.d6(String(hider.id), purpose)
        var mover_stat: int = maxi(int(hider.effective(&"INTERPERSONAL")),
            int(hider.effective(&"SPATIAL")))
        var total: int = roll + (mover_stat - 10)
        for foe in observers:
            # each observer's LOWER of (Spatial, Musical) — the one
            # choose-lower DC in the system
            var dc: int = mini(int(foe.effective(&"SPATIAL")),
                int(foe.effective(&"MUSICAL")))
            var margin: int = total - dc
            if margin >= 0:
                events.append(SimEvent.new("stealth_detected",
                    {"hider": String(hider.id), "observer": String(foe.id),
                     "margin": margin}, tick_index, round_index))
                _break_stealth(hider, "DETECTED")
                break   # one spotter's success ends the mode — one roll, done

func phase4_ai_step(bt: CompanionBT, party: Array, db = null) -> void:
    # Ch1 §4: BTs tick for every non-player combatant; empty slots default
    # per the stance POLICY (D-147's four). Companions are AI unless directly
    # commanded (KotOR model). D-59 (Phase 7 fix): the BT CLAIMS the empty
    # arbitration slot — it never appends to (or clears) the player's 4-slot
    # queue. Claims are per-tick and vanish if the player claimed first.
    # r22 wiring fix: only the LEADER is player-directed (D-57) — the r3x
    # code skipped every party member (`party.has` with the full party list),
    # so companion policies never actually ran and companions fell to the
    # raw stance fallback; the BT is the policy engine and now ticks for
    # companions too (the `party` parameter is retained for call-site
    # compatibility and no longer gates).
    _bt_claims.clear()
    for a in actors:
        if a.dead or a.downed:
            continue
        if a.is_party() and a.is_leader_flag:
            continue   # the leader is player-directed (D-57)
        if a.queue.size() > 0:
            continue   # PlayerOwnsThisTick (D-59): a non-empty queue yields
        var claim: Variant = bt.default_claim(a, self, db)
        if claim != null:
            _bt_claims[String(a.id)] = claim

func _telegraph_due(actor: SimActor, ability_id: StringName, db: DataDB) -> int:
    # AC-2.13: enemy battery abilities and telegraphed:true abilities
    # telegraph — resolve >= 1 tick after the boundary they queue on.
    # Returns the resolve tick, or -1 when the ability does not telegraph.
    var resolved: Variant = db.resolve(ability_id)
    if resolved == null or not (resolved is AbilityData):
        return -1                  # items (grenades) and dict content don't telegraph
    var ability: AbilityData = resolved
    var is_enemy: bool = not actor.is_party()
    var battery: bool = ability.type == AbilityData.Type.BATTERY
    if ability.telegraphed or (is_enemy and battery):
        return tick_index + 1      # >= tick + 1 (AC-2.13's floor)
    return -1

func _pop_ready_slot(actor: SimActor, db: DataDB, sim) -> void:
    # arbitration's per-actor resolution with the telegraph hold: a
    # telegraphing ability parked in _telegraphs resolves on its tick; a
    # fresh one parks + emits telegraph_started NOW (the windup bar starts)
    var pending_id := String(actor.id)
    if _telegraphs.has(pending_id):
        var tg: Dictionary = _telegraphs[pending_id]
        if tick_index >= int(tg["resolve_tick"]):
            _telegraphs.erase(pending_id)
            var parked: Dictionary = tg["slot"]
            if String(parked["ability"]).begins_with("item."):
                _resolve_throw(actor, parked, db, sim)
            else:
                _resolve(actor, parked, db, sim)
        return                    # one action per tick regardless (FB-CBT-11)
    var slot: Variant = actor.queue.pop_head()
    if slot != null:
        _mirror_queue(actor)
        var due: int = _telegraph_due(actor, StringName(String(slot["ability"])), db)
        if due >= 0:
            _telegraphs[pending_id] = {"slot": slot, "resolve_tick": due}
            events.append(SimEvent.new("telegraph_started",
                {"actor": String(actor.id), "ability": String(slot["ability"]),
                 "resolve_tick": due}, tick_index, round_index))
            return
        if String(slot["ability"]).begins_with("item."):
            # Ch2 §8: a queued grenade (throw intent) — the item pipeline
            _resolve_throw(actor, slot, db, sim)
        else:
            _resolve(actor, slot, db, sim)
        return
    if _bt_claims.has(String(actor.id)):
        # D-59: the BT's empty-slot claim (never queued; per-tick only —
        # an out-of-range claim sets the approach and VANISHES; the BT
        # re-claims next tick; it never writes the player queue).
        # r22/D-147: claims route by kind — use_item (the SUPPORT policy's
        # medpac) resolves through the item pipeline; item.* abilities are
        # grenade throws (the GRENADIER policy); everything else is an
        # ability claim (MELEE's armed weaponskills, the basic).
        var btclaim: Dictionary = _bt_claims[String(actor.id)]
        if String(btclaim.get("kind", "action")) == "use_item":
            _resolve_item_use(actor, btclaim, db, sim)
        elif String(btclaim["ability"]).begins_with("item."):
            # the GRENADIER policy's throw claim — the item pipeline, same as
            # a queued grenade (Ch2 §8)
            _resolve_throw(actor, {"ability": String(btclaim["ability"]),
                "target": String(btclaim["target"]), "granted_by": "",
                "bt_claim": true}, db, sim)
        else:
            _resolve(actor, {"ability": String(btclaim["ability"]),
                "target": String(btclaim["target"]), "granted_by": "",
                "bt_claim": true}, db, sim)
    elif in_combat:
        # r22: the policy fallback when the BT did not claim (no target in
        # range, safe-cluster miss, bare harness) — and the LEADER's
        # auto-basic (F-11: an idle leader is never a statue; KotOR's
        # Default Attack applies to the player character too).
        var tid: StringName = _fallback_target(actor)
        if tid != StringName(""):
            _resolve(actor, {"ability": "ability.basic_strike",
                "target": String(tid), "granted_by": "", "bt_claim": true}, db, sim)

func phase5_arbitration(db: DataDB, sim) -> void:
    # In initiative order: each combatant's claimed head slot resolves once
    # (Ch1 §5.3). One attack per tick baseline (FB-CBT-11) — Phase 1 arbitration
    # resolves the head slot; granted actions resolve as EXTRAS after the
    # baseline (Ch3 §7: "does not consume the baseline action").
    for actor in _order:
        if actor.dead or actor.downed:
            continue
        # baseline (or the telegraph hold): head slot / BT claim / auto basic
        # per stance (D-24) — one action per tick (FB-CBT-11); a telegraphing
        # ability parks and resolves on its tick (AC-2.13)
        _pop_ready_slot(actor, db, sim)
        # granted actions: resolve every granted slot as an extra this tick
        while actor.queue.has_granted():
            var gslot: Variant = actor.queue.pop_head()
            if gslot == null:
                break
            _resolve(actor, gslot, db, sim)

func _fallback_target(actor: SimActor) -> StringName:
    # r22/D-147 policy fallback (replaces D-24's aggressive/hold
    # auto-basic): every policy's attack leg bottoms out in the basic —
    # MELEE/GRENADIER-empty/SUPPORT claim vs the highest-threat hostile;
    # RANGED holds fire unless a hostile is inside the band (the policy
    # never chases). The LEADER auto-basics against their current target,
    # highest-threat fallback (F-11 — the player character is never idle
    # in a fight). Enemies auto-basic vs threat, unchanged.
    if actor.is_party():
        if actor.is_leader_flag:
            if actor.current_target != StringName(""):
                var t := _by_id(actor.current_target)
                if t != null and not t.dead and not (t.downed and t.is_party()):
                    return actor.current_target
            return actor.threat.select(_positions())
        match actor.stance:
            SimDefs.Stance.RANGED:
                var tid := actor.threat.select(_positions())
                if tid == StringName(""):
                    return tid
                var t2 := _by_id(tid)
                if t2 != null and actor.position.distance_to(t2.position) <= 10.0:
                    return tid
                return StringName("")   # hold fire — never chase
            _, SimDefs.Stance.MELEE, SimDefs.Stance.GRENADIER, SimDefs.Stance.SUPPORT:
                return actor.threat.select(_positions())
    return actor.threat.select(_positions())

func phase6_effects(sim) -> void:
    # Arming evaluation (Ch1 §5.4) over this tick's resolution events, in
    # stable order; grant THIS_ROUND expiry at combat-local round boundary.
    _evaluate_arming(sim)
    _expire_grants()

func _positions() -> Dictionary:
    var out: Dictionary = {}
    for a in actors:
        out[String(a.id)] = a.position
    return out

func _by_id(id: StringName) -> SimActor:
    for a in actors:
        if a.id == id:
            return a
    return null

# ------------------------------------------------------------ action resolution
func _resolve(actor: SimActor, slot: Dictionary, db: DataDB, sim) -> void:
    var ability_id := StringName(String(slot["ability"]))
    var ability: AbilityData = db.resolve(ability_id)
    if ability == null:
        events.append(SimEvent.new("intent_rejected",
            {"source": "arbitration", "ability": String(ability_id), "reason": "UNRESOLVED_ID"},
            tick_index, round_index))
        return
    # r40 (E-160): BATTERY support utilities (pure HEAL/REVIVE effects)
    # resolve outside the attack pipeline — no contest, no threat retarget;
    # the target is an ALLY (the SUPPORT claim leg chose the neediest)
    if _is_support_utility(ability):
        _resolve_support_utility(actor, ability, slot, sim)
        return
    # gate re-check at resolution (Ch1 §5.3)
    if ability.type == AbilityData.Type.BATTERY and not actor.battery.spend():
        events.append(SimEvent.new("intent_rejected",
            {"source": "arbitration", "ability": String(ability_id), "reason": "BATTERY_NOT_READY"},
            tick_index, round_index))
        return
    if ability.type == AbilityData.Type.WEAPONSKILL:
        var was_armed: bool = actor.armed.get(String(ability_id), false)
        if not was_armed:
            events.append(SimEvent.new("intent_rejected",
                {"source": "arbitration", "ability": String(ability_id), "reason": "NOT_ARMED"},
                tick_index, round_index))
            return
        actor.armed[String(ability_id)] = false   # spent -> DISARMED (D-25)

    var target := _by_id(StringName(String(slot["target"])))
    if target == null or target.dead or target.downed:
        # dead/fled retargets per stance; Phase 1: retarget highest threat
        target = _by_id(actor.threat.select(_positions()))
    if target == null or target.dead or target.downed:
        events.append(SimEvent.new("intent_rejected",
            {"source": "arbitration", "ability": String(ability_id), "reason": "TARGET_INVALID"},
            tick_index, round_index))
        return
    # AC-1.13 (Phase 7): an attack on an out-of-range target becomes an
    # APPROACH — nav target set, the slot REQUEUES at the head (OUT_OF_RANGE
    # is the requeued reason code, D-144), resolving on the first tick the
    # actor is within FB-CBT-12 (2.0 m, [M] pending M-07 — the mocked range)
    if ability.is_weapon_attack:
        var engage_range := 2.0    # FB-CBT-12's [M] placeholder until M-07 measures
        if actor.position.distance_to(target.position) > engage_range:
            # approach first (KotOR: click attack = approach + strike). The
            # nav target is a point ON the engage ring (0.8 × range), not the
            # target's center: at FB-MOV-02's ruled run speed a center-target
            # walk could cover the whole gap in one tick — two mutual
            # approaches SWAPPED positions every tick and never engaged
            # (the r47 probe; E-182)
            var gap: float = actor.position.distance_to(target.position)
            var standoff: Vector3 = actor.position + (target.position - actor.position).normalized() * maxf(0.0, gap - engage_range * 0.8)
            actor.nav_target = standoff
            if bool(slot.get("bt_claim", false)):
                # a BT claim is ephemeral (D-59): set the approach, vanish —
                # the tree re-claims when in range; NEVER write the queue
                return
            # a player slot REQUEUES at the head (AC-1.13): resolves on the
            # first tick the actor is within range
            actor.queue.grant_head(ability_id, StringName(String(target.id)),
                StringName(String(slot.get("granted_by", ""))))
            _mirror_queue(actor)
            events.append(SimEvent.new("intent_rejected",
                {"source": "arbitration", "ability": String(ability_id),
                 "reason": "OUT_OF_RANGE", "requeued": true},
                tick_index, round_index))
            return

    # pair assembly (AC-2.2): declared pairs override; tag fills; weapon inheritance
    # (D-34 rev 3 / D-74 rev 2): BOTH weapon slots live — when both are equipped
    # the choose-better selector picks the weapon whose contest odds win; ties
    # break to the right slot. The chosen weapon supplies the pairs (when the
    # ability doesn't declare its own) and the damage base (D-53 synthesis).
    var attack_stats := SimDefs.fill_attack_stats(ability.tags, ability.attack_stats)
    var defense_stats := SimDefs.fill_defense_stats(ability.defense_stats)
    var weapon = null
    if ability.is_weapon_attack:
        weapon = _choose_weapon(actor, target, db)
        if weapon != null:
            var w_atk: Array = weapon.attack_stats if weapon is WeaponData else weapon.get("attack_stats", [])
            var w_def: Array = weapon.defense_stats if weapon is WeaponData else weapon.get("defense_stats", [])
            var w_tags: Array = weapon.tags if weapon is WeaponData else weapon.get("tags", [])
            if not ability.attack_stats.is_empty():
                attack_stats = ability.attack_stats
            else:
                attack_stats = SimDefs.fill_attack_stats(w_tags, w_atk)
            if not ability.defense_stats.is_empty():
                defense_stats = ability.defense_stats
            elif not w_def.is_empty():
                defense_stats = w_def

    # effective assembly (D-34 rev 3): attacker rolls with best EFFECTIVE of
    # the pair (bought + item contributions, D-75 rev 2); the defender's best
    # EFFECTIVE of the pair IS the DC — bought stats still drive sheet/gates.
    var atk_best := _best_effective(actor, attack_stats, "ATTACK")
    var def_best := _best_effective(target, defense_stats, "DEFENSE")
    # stream purpose "check:<STAT>" (D-143): keyed by the stat ACTUALLY used —
    # the best-of-pair winner that rolls, not the first declared member
    var roll_stat := _roll_stat(actor, attack_stats, "ATTACK")
    var purpose := "check:" + roll_stat
    var roll := rng.d6(String(actor.id), purpose) + rng.d6(String(actor.id), purpose) + rng.d6(String(actor.id), purpose)
    var check := RulesMath.check(atk_best, def_best, roll, ability.mods)
    # D-53: a weapon attack's damage base is the WEAPON's (synthesized from
    # the equipped weapon): .tres WeaponData carries DamageProfile (.damage.base),
    # dict-content weapons carry damage_base directly. Non-weapon abilities
    # use their own base.
    var damage_base: int = _weapon_damage_base(weapon, ability)
    var damage := RulesMath.ladder_damage(damage_base, check["tier"])
    # difficulty scale ONLY on enemy->party damage (D-23)
    if in_combat and not actor.is_party() and target.is_party():
        damage = int(round(float(damage) * _difficulty_scale()))
    var post := target.spend_vitality(damage)
    target.threat.on_damage(actor.id, damage)
    actor.threat.on_damage(target.id, 0)   # hmm — see note below
    # damage ledger (AC-8.7): kill credit = HIGHEST CUMULATIVE DAMAGE, ties by
    # actor ID — deterministic. Keyed by victim.
    var victim_id := String(target.id)
    if not _damage_ledger.has(victim_id):
        _damage_ledger[victim_id] = {}
    var ledger: Dictionary = _damage_ledger[victim_id]
    ledger[String(actor.id)] = int(ledger.get(String(actor.id), 0)) + damage
    events.append(SimEvent.new("action_resolved",
        {"actor": String(actor.id), "target": String(target.id), "ability": String(ability_id),
         "check": {"total": check["total"], "dc": check["dc"], "margin": check["margin"], "tier": check["tier_name"]},
         "damage": damage, "post_vp": post, "killed": target.vp == 0},
        tick_index, round_index))
    # the hybrid heal (E-167): a damage+HEAL crossover riding the attack
    # pipeline — on a DAMAGING hit the HEAL effects land on the caster
    # (KotOR's Drain Life discipline: strike the enemy, the caster heals;
    # a 0-damage miss drains nothing). Same event shape and D-42
    # threat-on-heal discipline as the support utility path — one heal
    # semantics everywhere. Pure support utilities never reach here
    # (_is_support_utility routed them); REVIVE on a hybrid is authored
    # nonsense (self-revive mid-fight) and is ignored by design.
    if damage > 0:
        _apply_hit_heal_effects(actor, ability, sim)
    if target.vp == 0:
        if target.is_party():
            events.append(SimEvent.new("downed", {"actor": String(target.id), "cause": "damage"}, tick_index, round_index))
            target.queue.clear_all()   # slots cleared (Ch2 §5)
            _mirror_queue(target)
        else:
            # kill credit (r22/F-32): the killer is the actor whose action
            # resolved the kill — the attacker here. The ledger is the
            # environment fallback (see _kill_credit_for), not the rule.
            var killer := _kill_credit_for(victim_id, actor)
            events.append(SimEvent.new("kill_credit", {"killer": killer, "victim": victim_id}, tick_index, round_index))
            events.append(SimEvent.new("actor_died", {"actor": victim_id, "killer": killer}, tick_index, round_index))
            _apply_grant_effects(actor, ability, db, sim, "SELF_KILL")
            # XP through the pipeline (D-27/AC-8.7): captain full + every
            # companion (active OR benched) at floor(0.8×) — the award fires
            # once, credited to the ledger winner's side (the party)
            _award_kill_xp(sim, target)
            # Phase 4: deaths record into the area diff (the composition's
            # hook — the sim owns it, the world service consumes; events stay
            # the single truth, this is a projection)
            if sim.kill_hook != null:
                sim.kill_hook.call(sim, victim_id)

    # effects with IMMEDIATE trigger fire on resolution
    _apply_grant_effects(actor, ability, db, sim, "")

func _apply_hit_heal_effects(actor: SimActor, ability: AbilityData, sim) -> void:
    # E-167: the hybrid's HEAL rider, fired only from a damaging hit. The
    # discipline mirrors _resolve_support_utility's HEAL leg line for line:
    # the VP rises only below max (clamped), but the threat entry and the
    # heal_applied event fire regardless — one heal semantics everywhere,
    # so the HUD/ledger/replay never see two kinds of heal.
    for eff in ability.effects:
        if eff == null or eff.kind != EffectData.Kind.HEAL:
            continue
        if actor.vp < actor.max_vp:
            actor.vp = mini(actor.vp + int(eff.amount), actor.max_vp)
        # D-42: the healer lands on the HEALED's threat entries — the
        # healed is the caster here (0.5 threat per point healed)
        if actor.is_party():
            for foe in sim.actors:
                if not foe.is_party() and not foe.dead:
                    foe.threat.on_heal(StringName(String(actor.id)), int(eff.amount))
        events.append(SimEvent.new("heal_applied",
            {"actor": String(actor.id), "ability": String(ability.id),
             "target": String(actor.id), "amount": int(eff.amount)},
            tick_index, round_index))

func _resolve_basic(actor: SimActor, target_id: StringName, db: DataDB, sim) -> void:
    _resolve(actor, {"ability": "ability.basic_strike", "target": String(target_id), "granted_by": ""}, db, sim)

func _is_support_utility(ability: AbilityData) -> bool:
    # the SUPPORT battery kit's predicate (E-160): battery type, no damage
    # (pure support — hybrids with damage ride the attack pipeline), and a
    # HEAL or REVIVE effect. The BT's support leg scans with the same rule.
    if ability == null or ability.type != AbilityData.Type.BATTERY:
        return false
    if ability.damage != null:
        return false
    for eff in ability.effects:
        if eff != null and (eff.kind == EffectData.Kind.HEAL or eff.kind == EffectData.Kind.REVIVE):
            return true
    return false

func _resolve_support_utility(actor: SimActor, ability: AbilityData, slot: Dictionary, sim) -> void:
    # the support battery's resolution (E-160): target validation FIRST
    # (an invalid target never burns the battery), then the binary spend
    # (D-14), then the effects. HEAL mirrors resolve_medical exactly (VP
    # clamp + D-42 threat-on-heal); REVIVE mirrors the combat-end auto-
    # revive's event shape. Deterministic: no rolls anywhere.
    var target := _by_id(StringName(String(slot["target"])))
    var wants_revive := false
    for eff in ability.effects:
        if eff != null and eff.kind == EffectData.Kind.REVIVE:
            wants_revive = true
    if target == null or not target.is_party() or target.id == actor.id:
        events.append(SimEvent.new("intent_rejected",
            {"source": "arbitration", "ability": String(ability.id), "reason": "TARGET_INVALID"},
            tick_index, round_index))
        return
    var target_ok := (target.dead or (target.downed and not wants_revive)) == false
    if not target_ok or (wants_revive and not target.downed):
        events.append(SimEvent.new("intent_rejected",
            {"source": "arbitration", "ability": String(ability.id), "reason": "TARGET_INVALID"},
            tick_index, round_index))
        return
    if not actor.battery.spend():
        events.append(SimEvent.new("intent_rejected",
            {"source": "arbitration", "ability": String(ability.id), "reason": "BATTERY_NOT_READY"},
            tick_index, round_index))
        return
    for eff in ability.effects:
        if eff == null:
            continue
        if eff.kind == EffectData.Kind.HEAL:
            if target.vp < target.max_vp:
                target.vp = mini(target.vp + int(eff.amount), target.max_vp)
            # D-42: the healer lands on the healed ally's threat entries
            if target.is_party():
                for foe in sim.actors:
                    if not foe.is_party() and not foe.dead:
                        foe.threat.on_heal(StringName(String(actor.id)), int(eff.amount))
            events.append(SimEvent.new("heal_applied",
                {"actor": String(actor.id), "ability": String(ability.id),
                 "target": String(target.id), "amount": int(eff.amount)},
                tick_index, round_index))
        elif eff.kind == EffectData.Kind.REVIVE:
            if target.downed:
                target.downed = false
                target.vp = maxi(1, int(eff.amount))
                events.append(SimEvent.new("revived",
                    {"actor": String(target.id),
                     "vp_frac": float(target.vp) / float(maxi(target.max_vp, 1))},
                    tick_index, round_index))

func _apply_grant_effects(actor: SimActor, ability: AbilityData, db: DataDB, sim, mode: String) -> void:
    # grant_action effects (Ch3 §7; D-50): the only extra-action source.
    # mode "SELF_KILL" -> only effects whose trigger matches kill; "" -> IMMEDIATE.
    for eff in ability.effects:
        if eff == null:
            continue
        if eff.kind != EffectData.Kind.GRANT_ACTION:
            continue
        var fire: bool = false
        if mode == "":
            fire = eff.trigger == null
        elif eff.trigger != null and String(eff.trigger.event_name()) == mode:
            fire = true
        if not fire:
            continue
        # rate limit: at most once per source ability per round (FB-CBT-29).
        # The key is combat-scoped (combat_start_tick) — round indices RESTART
        # per combat, so an unscoped "ability@round" key would silently
        # suppress a grant in a later combat's same-numbered round (Phase 7
        # fix; fires reset with each combat, as the rule intends).
        var key := "%s@%d@%d" % [String(ability.id), round_index, combat_start_tick]
        if sim._grant_fired.has(key):
            continue
        sim._grant_fired[key] = true
        var action_id := "ability.basic_strike" if String(eff.action) == "BASIC" else String(eff.action)
        var target := actor.threat.select(_positions())
        actor.queue.grant_head(StringName(action_id), target, ability.id)
        _mirror_queue(actor)
        events.append(SimEvent.new("action_granted",
            {"actor": String(actor.id), "source_ability": String(ability.id), "count": eff.count},
            tick_index, round_index))

func _world_nav(sim):
    # the current area's D-151 nav host via the sim's world ref (null in
    # bare harness sims — no LOS gate, byte-identical to before)
    if sim == null or sim.world_ref == null:
        return null
    var w = sim.world_ref
    if not w.has_method("nav_host"):
        return null
    return w.nav_host()

func _perception_los(sim) -> Callable:
    # the perception gate (room pre-filter + raycast) for phase 3 and the
    # stealth window; a no-op truth when no host exists
    var nav = _world_nav(sim)
    if nav == null:
        return Callable()
    return Callable(nav, "perception_los")

func _weapon_damage_base(weapon, ability) -> int:
    # both weapon shapes: .tres WeaponData (DamageProfile) and dict content
    # (damage_base). Falls back to the ability's own base (or 6, the ladder's
    # canonical half-unit anchor) when no weapon supplies one.
    if weapon != null:
        if weapon is WeaponData:
            if weapon.damage != null:
                return int(weapon.damage.base)
        else:
            var w: Dictionary = weapon if weapon is Dictionary else {}
            if w.has("damage_base"):
                return int(w["damage_base"])
    return int(ability.damage.base) if ability.damage != null else 6

func _equipped_weapon(actor: SimActor, db: DataDB) -> WeaponData:
    # single-slot legacy read (creature weapon_id); party actors route through
    # the equipment service's choose-better (D-74 rev 2) via _choose_weapon
    var wid := sim_weapon_id(actor)
    if wid == StringName(""):
        return null
    var w = db.resolve(wid)
    return w if w is WeaponData else null

func _choose_weapon(actor: SimActor, target: SimActor, db: DataDB):
    # D-74 rev 2: both weapon slots live; when both are equipped the engine
    # picks the better-odds weapon per attack (exact contest odds; tie ->
    # right). One or zero equipped: that weapon (or none). Creatures with a
    # weapon_id route through the legacy single slot. Returns WeaponData
    # (.tres) or a dict-content weapon — the caller reads both shapes.
    if actor.equipment != null:
        var right_id := String(actor.equipment.assignments.get(String(actor.id), {}).get("right_weapon", ""))
        var left_id := String(actor.equipment.assignments.get(String(actor.id), {}).get("left_weapon", ""))
        if right_id == "" and left_id == "":
            return _equipped_weapon(actor, db)
        if right_id != "" and left_id != "" and right_id != left_id:
            var choice: Dictionary = actor.equipment.weapon_pair_choose_better(actor, target, 0, 0)
            return db.resolve(StringName(String(choice.get("item_id", ""))))
        var wid := right_id if right_id != "" else left_id
        return db.resolve(StringName(wid))
    return _equipped_weapon(actor, db)

func _best_effective(actor: SimActor, pair: Array, scope: String) -> int:
    # best of the pair over EFFECTIVE values (D-34 rev 3): bought + item
    # contributions (D-75 rev 2). The defender's best IS the DC.
    var best := 0
    for s in pair:
        best = maxi(best, actor.effective(StringName(String(s)), scope))
    return best

func _roll_stat(actor: SimActor, pair: Array, scope: String) -> String:
    # D-143: the check stream is keyed by the stat ACTUALLY used in the roll —
    # the pair's best-effective winner (stable: first declarer wins ties)
    var best := -1
    var best_stat := String(pair[0]) if pair.size() > 0 else "PHYSICAL"
    for s in pair:
        var v := actor.effective(StringName(String(s)), scope)
        if v > best:
            best = v
            best_stat = String(s)
    return best_stat

func _ledger_winner(victim_id: String) -> String:
    # AC-8.7: highest cumulative damage, ties by actor ID (lexicographic)
    var ledger: Dictionary = _damage_ledger.get(victim_id, {})
    var winner := ""
    var best := -1
    var ids := ledger.keys()
    ids.sort()
    for k in ids:
        if int(ledger[k]) > best:
            best = int(ledger[k])
            winner = String(k)
    return winner

func _award_kill_xp(sim, victim: SimActor) -> void:
    # D-27/AC-8.7: kill XP fans out through the pipeline (captain full,
    # companions 80%) — sim.award_party_xp owns the routing
    sim.award_party_xp(victim.xp_bounty, "kill")

func sim_weapon_id(actor: SimActor) -> StringName:
    return actor.weapon_id

# ------------------------------------------------------------- arming evaluation
func _evaluate_arming(sim) -> void:
    # Ch1 §5.4: after arbitration, stable order (initiative, then actor ID,
    # then ability ID); OR-combine first-match-wins; already ARMED is no-op.
    for actor in _order:
        if actor.dead or actor.downed:
            continue
        var ws_list: Array = actor.weaponskills()
        ws_list.sort_custom(func(a, b): return String(a) < String(b))
        for ab_id in ws_list:
            if actor.armed.get(String(ab_id), false):
                continue
            var ability: AbilityData = sim.db.resolve(ab_id)
            if ability == null:
                continue
            for trig in ability.arming_triggers:
                if _trigger_matches(trig, actor, ability, sim):
                    actor.armed[String(ab_id)] = true
                    events.append(SimEvent.new("arming_changed",
                        {"actor": String(actor.id), "ability": String(ab_id),
                         "from": "DISARMED", "to": "ARMED"}, tick_index, round_index))
                    break

func _trigger_matches(trig: ArmingTrigger, actor: SimActor, ability: AbilityData, sim) -> bool:
    # The D-25 vocabulary over this tick's resolution events (phase 6).
    if trig == null:
        return false
    var ev := trig.event
    match ev:
        ArmingTrigger.Event.SELF_MISS:
            for e in sim.tick_events:
                if e.name == "action_resolved" and e.data.get("actor", "") == String(actor.id):
                    if e.data["check"]["tier"] == "FAIL":
                        return true
        ArmingTrigger.Event.SELF_CRIT:
            for e in sim.tick_events:
                if e.name == "action_resolved" and e.data.get("actor", "") == String(actor.id):
                    if e.data["check"]["tier"] == "CRITICAL":
                        return true
        ArmingTrigger.Event.SELF_MOS_GE:
            for e in sim.tick_events:
                if e.name == "action_resolved" and e.data.get("actor", "") == String(actor.id):
                    if int(e.data["check"]["margin"]) >= trig.threshold:
                        return true
        ArmingTrigger.Event.SELF_KILL:
            for e in sim.tick_events:
                if e.name == "kill_credit" and e.data.get("killer", "") == String(actor.id):
                    return true
        ArmingTrigger.Event.ALLY_MISS:
            for e in sim.tick_events:
                if e.name == "action_resolved" and e.data.get("actor", "") != String(actor.id):
                    if _same_side(actor, String(e.data.get("actor", ""))) and e.data["check"]["tier"] == "FAIL":
                        return true
        ArmingTrigger.Event.ALLY_DOWNED:
            for e in sim.tick_events:
                if e.name == "downed" and _same_side(actor, String(e.data.get("actor", ""))):
                    return true
        ArmingTrigger.Event.COMBAT_START:
            return in_combat and tick_index == combat_start_tick
        ArmingTrigger.Event.ROUND_START:
            return _is_combat_local_round_boundary(tick_index)
    return false

func _same_side(a: SimActor, other_id: String) -> bool:
    for b in actors:
        if String(b.id) == other_id:
            return b.faction == a.faction
    return false

func _expire_grants() -> void:
    # R21 (Ch3 §7): THIS_ROUND grants that cannot resolve before the round
    # boundary expire AT the boundary (action_granted{...expired:true}).
    if not _is_combat_local_round_boundary(tick_index):
        return
    for actor in _order:
        if not actor.queue.has_granted():
            continue
        var sources: Array = actor.queue.granted_sources()
        actor.queue.clear_granted()
        _mirror_queue(actor)
        for s in sources:
            events.append(SimEvent.new("action_granted",
                {"actor": String(actor.id), "source_ability": String(s), "expired": true},
                tick_index, round_index))

func _is_combat_local_round_boundary(tick: int) -> bool:
    # Ch1 §4 phase 6: (tick_index − combat_start_tick) % 2 == 0, combat-local (D-142)
    if not in_combat:
        return false
    return (tick - combat_start_tick) % 2 == 0

func dump_combat(sim = null) -> Dictionary:
    # The R21 `combat` save section (tactical-pause save; Ch13 §4).
    # r22: telegraphs and the grant rate-limit ledger round-trip — the fork
    # corpus caught both omissions (a parked telegraph and a spent grant key
    # vanished at restore, diverging the streams one event later).
    var initiative: Array = []
    for a in _order:
        initiative.append({"actor": String(a.id), "score": a.initiative, "position": a.initiative_pos})
    var queues: Dictionary = {}
    var threat: Dictionary = {}
    var battery: Dictionary = {}
    var vp: Dictionary = {}
    for a in actors:
        queues[String(a.id)] = a.queue.dump()
        threat[String(a.id)] = a.threat.dump()
        battery[String(a.id)] = a.battery.dump()
        vp[String(a.id)] = a.vp
    var telegraphs: Dictionary = {}
    for k in _telegraphs.keys():
        var tg: Dictionary = _telegraphs[k]
        telegraphs[String(k)] = {"slot": {"ability": String(tg["slot"]["ability"]),
                "target": String(tg["slot"]["target"]),
                "granted_by": String(tg["slot"].get("granted_by", ""))},
            "resolve_tick": int(tg["resolve_tick"])}
    var grant_fired: Array = []
    if sim != null:
        for k in sim._grant_fired.keys():
            grant_fired.append(String(k))
    return {"initiative": initiative, "queues": queues, "threat": threat,
            "battery": battery, "telegraphs": telegraphs,
            "combat_start_tick": combat_start_tick, "vp": vp,
            "grant_fired": grant_fired}
