# cutscene_service.gd — data timelines, the pure cursor (Ch12 §3-§11; D-104)
# A cutscene is {id, skippable, steps: [...], marks: {name -> transform}}.
# Steps are dictionaries with a CLOSED vocabulary (§4): shot/stage/line/anim/
# fade/letterbox/wait/effect/terminator. The sim-side state is a CURSOR
# {cutscene_id, step_index, entered_from} — advancing is a pure function;
# SKIP IS JUMP-TO-END: end_state() folds every effect marker + terminator in
# order into the same writes playing would have made — identical ChoiceMemory
# mutations, identical relocation, identical exit state (the chapter's
# hardest invariant, AC-12.3). Zero RNG draws anywhere (AC-12.4).
extends RefCounted

# Phase 7: pacing constants read the feel projection by ID (FB-DLG-04 is
# 20 cps in the bible — the hardcoded 0.05 s/char was 20 cps by another
# name; FB-CUT-03's 3.0 s cinematic floor stays)
static var _default_table: FeelTable = null
var feel: FeelTable

const STEP_KINDS := ["shot", "stage", "line", "anim", "fade", "letterbox",
                     "wait", "effect", "terminator"]
const TERMINATOR_KINDS := ["return_to_dialog", "start_dialogue", "end",
                           "start_combat", "transition", "advance_state"]

var cursor: Dictionary = {}       # {cutscene_id, step_index, entered_from}
var playing: bool = false
var entered_from: String = ""     # DIALOG | ROUTE | FLOW (the three doors)

func _init(p_feel: FeelTable = null) -> void:
    if p_feel != null:
        feel = p_feel
    else:
        if _default_table == null:
            _default_table = FeelTable.new()
        feel = _default_table

func _reading_secs(text: String) -> float:
    # FB-DLG-04's reading estimate (chars/sec, from the projection)
    return float(text.length()) / feel.get_number("FB-DLG-04", 20.0)

func _line_floor() -> float:
    # FB-CUT-03: the cinematic line floor
    return feel.get_number("FB-CUT-03", 3.0)

func start(cutscene: Dictionary, from: String, resume: Dictionary = {}, sim = null) -> Array:
    # the three front doors (D-105): DIALOG (a node's # cutscene: tag), ROUTE
    # (a trigger's start_cutscene effect), FLOW (engine flow itself). All
    # three land in the same frozen state with the same cursor machinery.
    # Phase 7: the freeze is REAL — state CUTSCENE, SimClock frozen (Ch12 §2;
    # Ch1 §7's table), sim_state_changed published. Watches hold until the
    # first tick after exit (markers apply immediately — Ch12 §10's split).
    var steps: Array = cutscene.get("steps", [])
    assert(not steps.is_empty(), "EMPTY_CUTSCENE")
    playing = true
    entered_from = from
    if resume.is_empty():
        cursor = {"cutscene_id": String(cutscene.get("id", "")),
                  "step_index": 0, "entered_from": from}
    else:
        cursor = resume.duplicate(true)
        # restore resumes at a STEP BOUNDARY (D-106): steps are idempotent
        # from their own start, mid-step positions restart invisibly
        cursor["step_index"] = int(cursor.get("step_index", 0))
    var evs: Array = [{"name": "cutscene_started",
             "data": {"cutscene": cursor["cutscene_id"], "entered_from": from,
                      "skippable": bool(cutscene.get("skippable", true))}}]
    if sim != null:
        sim.state = "CUTSCENE"
        sim.frozen = true
        sim.events_emit("sim_state_changed", {"from": "EXPLORATION", "to": "CUTSCENE"})
        evs.append_array(sim._last_events())
    return evs

func step_duration(cutscene: Dictionary, index: int) -> float:
    # §6: line steps = max(reading estimate (FB-DLG-04), delay, FB-CUT-03
    # = 3.0 s cinematic floor — D-130 rev 3); shot/wait = authored duration;
    # else 0. Pure — no stream draws anywhere.
    var steps: Array = cutscene.get("steps", [])
    if index < 0 or index >= steps.size():
        return 0.0
    var s: Dictionary = steps[index]
    var kind := String(s.get("kind", ""))
    if kind == "line":
        var reading: float = maxf(_reading_secs(String(s.get("text_key", ""))), 1.5)
        return maxf(maxf(reading, float(s.get("delay", 0.0))), _line_floor())
    if kind == "shot" or kind == "wait":
        return float(s.get("duration", 1.0))
    return 0.0

func advance(cutscene: Dictionary, cm) -> Dictionary:
    # walks steps in order, evaluating `when` conditions against ChoiceMemory
    # (the same language as watches); returns the next VISIBLE step or the
    # terminator. A false condition skips the step — one timeline serves all
    # three mutiny stances without three files (D-104).
    var steps: Array = cutscene.get("steps", [])
    var i: int = int(cursor.get("step_index", 0)) + 1     # advance PAST the
    # current step (the caller applies the current one; the cursor moves on)
    while i < steps.size():
        var s: Dictionary = steps[i]
        if s.has("when") and not _holds(s["when"], cm):
            i += 1
            continue          # condition false: skipped by the cursor
        cursor["step_index"] = i
        if String(s.get("kind", "")) == "terminator":
            return {"type": "terminator", "step": s, "index": i}
        return {"type": "step", "step": s, "index": i,
                "duration": step_duration(cutscene, i)}
    return {"type": "ended"}

func apply_step(sim, ws, step: Dictionary, evs: Array) -> void:
    # markers apply IMMEDIATELY mid-timeline (§10 — the dialogue split);
    # staging/anim/fade are presentation commands emitted as events (replays
    # re-stage identically, D-97); terminators are handled by terminate().
    var kind := String(step.get("kind", ""))
    if kind == "effect":
        _apply_effects(sim, ws, step.get("effects", []), evs)
    elif kind == "line":
        sim.events_emit("line_shown", {"speaker": String(step.get("speaker", "")),
            "text_key": String(step.get("text_key", "")),
            "duration": maxf(_reading_secs(String(step.get("text_key", ""))), _line_floor())})
        evs.append_array(sim._last_events())
    elif kind == "shot":
        sim.events_emit("cutscene_shot", {"framing": step.get("framing", "BOTH"),
            "duration": float(step.get("duration", 1.0)),
            "transition": String(step.get("transition", "CUT"))})
        evs.append_array(sim._last_events())
    elif kind == "stage":
        sim.events_emit("cutscene_stage", {"actors": step.get("actors", [])})
        evs.append_array(sim._last_events())
    elif kind == "anim":
        sim.events_emit("cutscene_anim", {"who": String(step.get("who", "")),
            "choreo": String(step.get("choreo_id", ""))})
        evs.append_array(sim._last_events())
    elif kind == "fade":
        sim.events_emit("cutscene_fade", {"to": String(step.get("to", "BLACK")),
            "hold": step.get("hold", false)})
        evs.append_array(sim._last_events())
    elif kind == "letterbox":
        sim.events_emit("cutscene_letterbox", {"on": bool(step.get("on", true))})
        evs.append_array(sim._last_events())
    elif kind == "wait":
        pass         # a beat of nothing — the cursor's duration covers it

func terminate(sim, ws, cutscene: Dictionary, evs: Array) -> Dictionary:
    # the terminator routes state / writes the world diff — the ONLY steps
    # that do (§4). relocate writes the leader's anchor into the diff
    # atomically at exit (D-107's sanctioned position write). Phase 7:
    # exit routing is real — advance_state/transition/start_combat/
    # return_to_dialog/end all route through the composition's surface
    # (the service stays pure: routing happens through ws/sim hooks).
    var steps: Array = cutscene.get("steps", [])
    var i: int = int(cursor.get("step_index", 0))
    var term: Dictionary = steps[i] if i < steps.size() else {"exit": "end"}
    var exit_kind := String(term.get("exit", "end"))
    var outcome := "COMPLETED"
    playing = false
    _exit_relocate(sim, ws, term, cutscene, evs)
    _exit_unfreeze(sim, exit_kind, term, evs)
    sim.events_emit("cutscene_ended", {"cutscene": cursor.get("cutscene_id", ""),
        "outcome": outcome})
    evs.append_array(sim._last_events())
    cursor = {}
    return {"exit": exit_kind, "payload": term}

func _exit_relocate(sim, ws, term: Dictionary, cutscene: Dictionary, evs: Array) -> void:
    # relocate: the one sanctioned world-position write, at exit only —
    # SHARED by terminate() and skip() (D-106: skip and play make the same
    # writes; the relocate always lands, however the cutscene ended)
    if term.has("relocate") and cutscene.has("marks"):
        var mark: Dictionary = cutscene["marks"].get(String(term["relocate"]), {})
        if not mark.is_empty():
            for a in sim.actors:
                if a.is_party():
                    a.position = mark.get("position", a.position)
            evs.append_array(ws.route(sim, {"kind": "note_relocate",
                "mark": String(term["relocate"])}))

func _exit_unfreeze(sim, exit_kind: String, term: Dictionary, evs: Array) -> void:
    # the cutscene state clears (Ch12 §2/§7): SimClock runs again. Where the
    # flow goes next is the TERMINATOR's exit — the composition routes
    # transition/start_combat/return_to_dialog via start_cutscene_requested-
    # style hooks; advance_state is the FSM edge (COLD_OPEN → CHAR_GEN, the
    # v1-legal edge). State returns to EXPLORATION unless a route says
    # otherwise; the event carries the exit for the router.
    if not sim.state == "CUTSCENE" and not sim.frozen:
        pass
    sim.state = "EXPLORATION"
    sim.frozen = false
    sim.events_emit("sim_state_changed", {"from": "CUTSCENE", "to": "EXPLORATION",
        "exit": exit_kind})
    evs.append_array(sim._last_events())
    if exit_kind == "advance_state":
        # v1's single legal flow edge (Ch12 §4): COLD_OPEN → CHAR_GEN
        sim.events_emit("advance_state", {"state": String(term.get("state", "CHAR_GEN"))})
        evs.append_array(sim._last_events())
    elif exit_kind == "start_combat":
        # combat entry reason SCRIPT at the terminator (Ch2 §2)
        sim.events_emit("start_combat_requested",
            {"encounter": String(term.get("encounter", ""))})
        evs.append_array(sim._last_events())
    elif exit_kind == "transition":
        sim.events_emit("transition_requested", {"area": String(term.get("area", "")),
            "entry_point": String(term.get("entry_point", ""))})
        evs.append_array(sim._last_events())
    elif exit_kind == "return_to_dialog":
        sim.events_emit("return_to_dialog_requested", {"node": String(term.get("node", ""))})
        evs.append_array(sim._last_events())

var skip_hold_s := 0.0            # FB-CUT-04: accumulated hold time

func skip_hold_tick(dt: float) -> bool:
    # HOLD-TO-CONFIRM SKIP (FB-CUT-04, 0.5 s): the skip button must be
    # HELD, not tapped — a tap resumes watching, a hold commits the jump.
    # Returns true when the hold completes and skip() may fire. Non-
    # skippable scenes (COLD_OPEN, D-108) never enter this path.
    skip_hold_s += dt
    return skip_hold_s >= 0.5

func skip_hold_reset() -> void:
    skip_hold_s = 0.0

func skip(sim, ws, cutscene: Dictionary) -> Dictionary:
    # SKIP IS JUMP-TO-END (D-106): end_state folds every effect marker and
    # the terminator IN ORDER into the same writes playing would have made.
    # The ONLY difference is cutscene_ended{SKIPPED} vs {COMPLETED} (telemetry,
    # never state). Phase 7 fix: the terminator's RELOCATE and the exit
    # routing land identically to terminate() — skip-through and play-through
    # end in the same world state. Assert skippable — COLD_OPEN ships
    # non-skippable (D-108).
    assert(bool(cutscene.get("skippable", true)), "NON_SKIPPABLE")
    var evs: Array = []
    var steps: Array = cutscene.get("steps", [])
    var i: int = int(cursor.get("step_index", 0))
    var terminator: Dictionary = {}
    while i < steps.size():
        var s: Dictionary = steps[i]
        if s.has("when") and not _holds(s["when"], _cm_of(sim)):
            i += 1
            continue
        if String(s.get("kind", "")) == "effect":
            _apply_effects(sim, ws, s.get("effects", []), evs)
        elif String(s.get("kind", "")) == "terminator":
            terminator = s
            break
        i += 1
    playing = false
    skip_hold_s = 0.0
    _exit_relocate(sim, ws, terminator, cutscene, evs)
    _exit_unfreeze(sim, String(terminator.get("exit", "end")), terminator, evs)
    sim.events_emit("cutscene_ended", {"cutscene": cursor.get("cutscene_id", ""),
        "outcome": "SKIPPED"})
    evs.append_array(sim._last_events())
    cursor = {}
    return {"exit": String(terminator.get("exit", "end")), "payload": terminator,
            "events": evs}

func _cm_of(sim):
    # ChoiceMemory access without the bare autoload identifier (script-mode
    # compile safety — the lint runner loads this file in -s mode): the
    # composition injects the store at bind(); harnesses pass a stub.
    return sim.choice_memory if sim.choice_memory != null else null

func interrupt(sim) -> Array:
    # force_combat during a cutscene: cutscene_ended{INTERRUPTED} publishes
    # FIRST, then combat entry reason SCRIPT (D-67/D-109). Pending markers
    # that had not yet played are lost — staging restores (no relocate ran).
    playing = false
    sim.state = "COMBAT"
    sim.frozen = false
    sim.events_emit("sim_state_changed", {"from": "CUTSCENE", "to": "COMBAT",
        "interrupted": true})
    sim.events_emit("cutscene_ended", {"cutscene": cursor.get("cutscene_id", ""),
        "outcome": "INTERRUPTED"})
    var evs: Array = sim._last_events()
    cursor = {}
    return evs

func _holds(when: Dictionary, cm) -> bool:
    # the watch grammar's condition language (Ch5 §7) — same as triggers
    if when.has("choice"):
        var c: Dictionary = when["choice"]
        if not cm.read_token(StringName(String(c.get("scope", "global"))),
                StringName(String(c.get("id", ""))), StringName(String(c.get("token", "")))):
            return false
    if when.has("flag"):
        var f: Dictionary = when["flag"]
        if not bool(cm.get_value(StringName(String(f.get("scope", "global"))),
                StringName(String(f.get("id", ""))), false)):
            return false
    return true

func _apply_effects(sim, ws, effects: Array, evs: Array) -> void:
    # effect markers are the watch grammar verbatim — no cutscene-only kind
    var cm = sim.choice_memory if sim != null and sim.choice_memory != null else null
    for e in effects:
        if e.has("flag_set"):
            var d: Dictionary = e["flag_set"]
            if cm != null:
                cm.set_flag(StringName(String(d.get("scope", "global"))),
                    StringName(String(d.get("id", ""))), bool(d.get("value", true)))
        elif e.has("journal_set"):
            var d: Dictionary = e["journal_set"]
            sim.events_emit("journal_updated", {"quest": String(d.get("quest", "")),
                "entry": int(d.get("entry", 0))})
            evs.append_array(sim._last_events())
        elif e.has("grant_item"):
            var d: Dictionary = e["grant_item"]
            evs.append_array(ws.inventory.acquire("party", String(d.get("item", "")),
                int(d.get("count", 1)), "WATCH", sim))
        elif e.has("xp_award"):
            var d: Dictionary = e["xp_award"]
            # through the pipeline (D-27): captain full + companions 80%
            sim.award_party_xp(int(d.get("amount", 0)), "CUTSCENE")
            evs.append_array(sim._last_events())

func dump() -> Dictionary:
    return {"cursor": cursor.duplicate(true), "playing": playing,
            "entered_from": entered_from}

func restore(state: Dictionary) -> void:
    cursor = state.get("cursor", {}).duplicate(true)
    playing = bool(state.get("playing", false))
    entered_from = String(state.get("entered_from", ""))
