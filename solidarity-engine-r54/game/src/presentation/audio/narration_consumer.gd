# narration_consumer.gd — the F-19 narration queue policy (r22 pass IV)
# One TTS voice, so utterances queue. This is the consumer's queue
# discipline, stated as machinery (Ch10 §12, rev 6):
#   - PRIORITY CLASSES (high → low): 1 combat outcomes (damage, downed,
#     kills, refusals the player must react to); 2 state changes (stealth
#     flips, arming, battery, stance/target changes, discovery); 3
#     telemetry (queue mutations, follow teleports, bookkeeping). The
#     classes live on the TEMPLATES (each declares one — the lint asserts
#     it; coverage without law was the r20 gap).
#   - ONE UTTERANCE PER TICK PER ACTOR-GROUP: per combatant-subject, the
#     highest-class line speaks; several same-class damage-family lines
#     coalesce into one summary ("Two hits, nine total" — never "Hit for
#     five. Hit for four."). The player's own action lines always speak
#     (the controlled actor is never coalesced away).
#   - PRE-EMPTION: a new class-1 line cuts the currently-speaking class-2/3
#     line mid-utterance (the interruption IS the priority signal);
#     class-1 never pre-empts class-1 (queued). Dialogue lines bypass the
#     queue entirely — Dialog owns the voice while it runs.
#   - SUPPRESSION: intent_rejected repeats (the same reason code within
#     one tick) collapse to one; the terse register drops class-3 by
#     default (signal-rich, not chatty).
# Pacing model (E-157): one utterance STARTS per tick boundary — the 3 s
# tick is the line budget at rate 1.0; the runtime's duration-based pacing
# (Ch12 "pacing binds to audio length") refines it when audio exists.
# Same-class lines speak in event order; a class-N+1 utterance never
# pre-empts a queued class-N one (the queue is stable-sorted by class,
# arrival order preserved within).
# The consumer is PRESENTATION-LOCAL (INV-01): zero sim writes, zero
# staging — it hears exactly what the HUD hears, on the same flush, and
# returns the utterance plan. Profile flips apply mid-session (the
# register is read per batch, AC-10.12).
extends RefCounted

const _Templates: GDScript = preload("res://src/presentation/hud/narration_templates.gd")

# the combatant-subject each line is ABOUT — the coalescing group key.
# Unlisted/global events join the world group (one line, never coalesced).
# The player's own action lines (the actor param == the player) are
# exempt: they enqueue directly and are never rolled into a summary.
const SUBJECT := {
    "action_resolved": "target",
    "damage_applied": "target",
    "aoe_resolved": "thrower",
    "aoe_blocked": "target",
    "downed": "actor",
    "revived": "actor",
    "actor_died": "victim",
    "kill_credit": "victim",
    "telegraph_started": "actor",
    "arming_changed": "actor",
    "battery_changed": "actor",
    "stance_changed": "actor",
    "stealth_changed": "actor",
    "stealth_broken": "actor",
    "stealth_detected": "hider",
    "perceived": "discovered",
    "untargeted": "actor",
    "threat_lead_changed": "enemy",
    "queue_changed": "actor",
    "moved": "actor",
    "intent_rejected": "actor",
    "xp_gained": "actor",
    "level_up": "actor",
    "ability_learned": "actor",
    "stat_raised": "actor",
    "action_granted": "actor",
    "item_used": "actor",
    "item_equipped": "actor",
    "item_unequipped": "actor",
    "item_acquired": "holder",
    "item_removed": "holder",
    "item_crafted": "actor",
    "item_printed": "actor",
    "upgrade_affixed": "actor",
    "discovered": "object",
    "object_opened": "object",
    "object_unlocked": "object",
    "station_enabled": "station",
    "creature_heartbeat": "creature",
    "creature_leashed": "creature",
    "npc_barked": "npc",
    "reinforcements_arrived": "area",
    "journal_updated": "quest",
    "watch_fired": "watch",
    "trigger_fired": "trigger",
    "reaction_fired": "npc",
}

# the damage family — the coalescable hits (count + total summary)
const DAMAGE_FAMILY := ["action_resolved", "damage_applied"]

# dialogue owns the voice: these bypass the queue and speak while Dialog
# runs (prompt reads are Chapter 9's screen-reader surface, same rule)
const DIALOGUE_BYPASS := ["line_shown", "choice_made"]

var _queue: Array = []          # pending {text, class, subject, order}
var _speaking: Dictionary = {}  # {text, class} — the line on the air
var _order: int = 0             # the arrival counter (stable within class)

var _tmpl

func _init() -> void:
    _tmpl = _Templates.new()

func consume(events: Array, profile: Dictionary, player_id: String,
        dialogue_active := false) -> Dictionary:
    # one tick's flush -> the utterance plan. Returns:
    #   spoken:   [text]   — lines that STARTED this tick (one from the
    #                        queue head; bypass lines ride along)
    #   bypassed: [text]   — the dialogue-flow lines that own the voice
    #   cut:      String   — the line a class-1 arrival interrupted ("" none)
    #   dropped:  int      — suppressed lines (terse class-3, repeats)
    # Pure: no sim state is touched anywhere below.
    var register := String(profile.get("tts_register", "terse"))
    var spoken: Array = []
    var bypassed: Array = []
    var cut := ""
    var dropped := 0

    # 1. dialogue owns the voice: bypass lines pass, the queue holds
    var batch: Array = []
    for e in events:
        if DIALOGUE_BYPASS.has(_name(e)):
            bypassed.append(_render(_name(e), _data(e), register))
            continue
        batch.append(e)
    if dialogue_active:
        return {"spoken": spoken, "bypassed": bypassed, "cut": cut,
                "dropped": dropped, "queued": _queue.size()}

    # 2. suppression: intent_rejected repeats (same reason, one tick)
    var seen_reasons: Dictionary = {}
    var kept: Array = []
    for e in batch:
        if _name(e) == "intent_rejected":
            var r := String(_data(e).get("reason", ""))
            if seen_reasons.has(r):
                dropped += 1
                continue
            seen_reasons[r] = true
        kept.append(e)

    # 3. class-3 drops in the terse register (the accessibility default)
    var register_lines: Array = []
    for e in kept:
        var cls := _class_of(_name(e))
        if register != "verbose" and cls == 3:
            dropped += 1
            continue
        register_lines.append(e)

    # 4. the plan: group by subject; the player's own action lines are
    #    exempt (enqueue directly); per subject the highest-class line
    #    speaks — the damage family coalesces into one summary
    var planned: Array = []
    var by_subject: Dictionary = {}
    for e in register_lines:
        var data := _data(e)
        var actor := str(data.get("actor", ""))
        if actor == player_id and actor != "":
            planned.append(_plan_line(e, register, data))
            continue
        var subj := _subject_of(e, data)
        if not by_subject.has(subj):
            by_subject[subj] = []
        by_subject[subj].append(e)
    for subj in by_subject:
        var group: Array = by_subject[subj]
        # the highest class in the group wins (stable: first in event order)
        var best: Variant = null
        var best_cls := 9
        for e in group:
            var cls := _class_of(_name(e))
            if cls < best_cls:
                best_cls = cls
                best = e
        var winners: Array = []
        for e in group:
            if _class_of(_name(e)) == best_cls:
                winners.append(e)
        if winners.size() > 1 and DAMAGE_FAMILY.has(_name(winners[0])) and best_cls == 1:
            planned.append(_coalesced_line(winners, subj, register))
        else:
            planned.append(_plan_line(winners[0], register, _data(winners[0])))

    # 5. pre-emption: a class-1 arrival cuts the speaking class-2/3 line
    var has_class1 := false
    for p in planned:
        if int(p["class"]) == 1:
            has_class1 = true
            break
    if has_class1 and not _speaking.is_empty() and int(_speaking["class"]) >= 2:
        cut = String(_speaking["text"])
        _speaking = {}

    # 6. enqueue (stable class order), then the head starts if the air is
    #    clear — one utterance per tick boundary (E-157's pacing model)
    for p in planned:
        p["order"] = _order
        _order += 1
        _queue.append(p)
    _queue.sort_custom(func(x, y):
        if int(x["class"]) != int(y["class"]):
            return int(x["class"]) < int(y["class"])
        return int(x["order"]) < int(y["order"]))
    # the boundary: whatever was speaking finished within the tick budget
    # (or was cut above); the queue head starts — ONE utterance per tick
    # boundary, every boundary (E-157's pacing model)
    _speaking = {}
    if not _queue.is_empty():
        var head: Dictionary = _queue.pop_front()
        _speaking = {"text": head["text"], "class": head["class"]}
        spoken.append(String(head["text"]))
    return {"spoken": spoken, "bypassed": bypassed, "cut": cut,
            "dropped": dropped, "queued": _queue.size()}

# ---- the plan helpers ---------------------------------------------------------------

func _plan_line(e, register: String, data: Dictionary) -> Dictionary:
    return {"text": _render(_name(e), data, register),
            "class": _class_of(_name(e)),
            "subject": _subject_of(e, data)}

func _coalesced_line(winners: Array, subject: String, register: String) -> Dictionary:
    # "Two hits, nine total." — the damage family's summary line: the
    # count of hits + the total damage, one utterance
    var count := winners.size()
    var total := 0
    for w in winners:
        var d := _data(w)
        total += int(d.get("damage", d.get("amount", 0)))
    return {"text": _tmpl.narrate("hits_taken",
            {"count": count, "total": total}, register),
            "class": 1, "subject": subject}

func _name(e) -> String:
    if e is Dictionary:
        return String(e.get("name", ""))
    return String(e.name)

func _data(e) -> Dictionary:
    if e is Dictionary:
        return e.get("data", {})
    return e.data

func _class_of(event_name: String) -> int:
    var t: Dictionary = _Templates.TEMPLATES.get(event_name, {})
    return int(t.get("class", 3))   # unknown events: the lint's business

func _subject_of(e, data: Dictionary) -> String:
    var param := str(SUBJECT.get(_name(e), "world"))
    var subj := str(data.get(param, ""))
    if subj == "":
        subj = "world"
    return subj

func _render(event_name: String, data: Dictionary, register: String) -> String:
    return _tmpl.narrate(event_name, data, register)

# ---- the inspection surface (tests + the HUD read the same state) -------------------

func speaking() -> Dictionary:
    return _speaking.duplicate()

func queue_size() -> int:
    return _queue.size()

func queue_snapshot() -> Array:
    return _queue.duplicate(true)
