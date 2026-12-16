# credits_service.gd — the valve's sixth pure consumer (Ch16 §12–§13)
# D-139/D-140: every player-facing asset earns its credit the FIRST time the
# player encounters it — a lower third (title · author · license), one at a
# time, P1 visual > P2 music > P3 ambience/SFX, min display before *seen*,
# dropped P3 re-arms on next encounter. FIRST-ENCOUNTER DETECTION ADDS ZERO
# SIM WRITES: existing events arrive, the seen-set decides. The ONE declared
# presentation event of the whole spec lands here: credit_shown{asset,
# title, author, license, priority} (D-140 rev 2). Achievements are QUERIES
# over the seen-sets, never an event taxonomy. Persistence: the additive
# `credits` save section (a save without it = an empty seen-set).
extends RefCounted

# Phase 7: the feel-bible projection by ID (FB-CRD-01's 2.5 s replaces the
# drifted 3.5 s hardcoded MIN_DISPLAY; FB-CRD-02 is the queue capacity).
static var _default_table: FeelTable = null
var feel: FeelTable
const PRIORITIES := {"P1": 3, "P2": 2, "P3": 1}

func _init(p_feel: FeelTable = null) -> void:
    if p_feel != null:
        feel = p_feel
    else:
        if _default_table == null:
            _default_table = FeelTable.new()
        feel = _default_table

func _min_display() -> float:
    return feel.get_number("FB-CRD-01", 2.5)

var seen: Dictionary = {}          # asset_id -> true (first encounter done)
var displayed: Dictionary = {}    # asset_id -> display start (sim-time)
var queue: Array = []             # pending lower thirds (one at a time)
var current: String = ""          # the credit on screen now
var current_started: float = 0.0
var ledger_rows: Dictionary = {}  # asset_id -> {title, author, license}
var events: Array = []            # the emitted credit_shown log (projection)

func bind_ledger(rows: Array) -> void:
    for row in rows:
        ledger_rows[String(row.get("asset", ""))] = {
            "title": String(row.get("title", "")),
            "author": String(row.get("author", "")),
            "license": String(row.get("license", "")),
            "priority": String(row.get("priority", "P3"))}

func on_event(event_name: String, data: Dictionary, now: float) -> void:
    # the consumer's whole intake: EXISTING events only (area_entered,
    # cue_played, music state change, spawn/encounter, item_acquired) — an
    # asset is "first encountered" when its id is not yet in the seen-set
    match event_name:
        "area_loaded":
            _encounter(String(data.get("area", "")), "P2", now, "music")
        "item_acquired":
            _encounter(String(data.get("item", "")), "P1", now, "visual")
        "combat_started":
            for p in String(data.get("participants", "")):
                pass
        "spawn_hostile":
            _encounter(String(data.get("creature", "")), "P1", now, "visual")
        "cue_played":
            _encounter(String(data.get("sfx_id", "")), "P3", now, "sfx")

func _encounter(asset_id: String, priority: String, now: float, kind: String) -> void:
    if not ledger_rows.has(asset_id):
        return         # not a player-facing creditable asset
    if seen.has(asset_id):
        return         # first encounter only
    if queue.has(asset_id) or current == asset_id:
        return
    queue.append(asset_id)
    _sort_queue()

func _sort_queue() -> void:
    # P1 visual > P2 music > P3 ambience/SFX — explicit pass (lambda
    # comparators over consts are a silent-failure hazard in 4.7)
    var order: Array = []
    var pending: Dictionary = {}
    for id in queue:
        pending[id] = _row_priority(id)
    for tier in ["P1", "P2", "P3"]:
        for id in queue:
            if String(pending[id]) == tier and not order.has(id):
                order.append(id)
    queue = order

func _row_priority(asset_id: String) -> String:
    # content data decides the class (visual model > music bed > ambience)
    var row: Dictionary = ledger_rows.get(asset_id, {})
    return String(row.get("priority", "P3"))

func tick(now: float) -> void:
    # one lower third at a time; min display honored before *seen*
    if current != "":
        if now - current_started >= _min_display():
            seen[current] = true
            current = ""
    if current == "" and not queue.is_empty():
        current = queue.pop_front()
        current_started = now
        var row: Dictionary = ledger_rows[current]
        events.append({"asset": current, "title": row["title"],
            "author": row["author"], "license": row["license"],
            "priority": _row_priority(current)})
        # the DECLARED presentation event (D-140 rev 2 — the whole spec's
        # one granted addition): the lower third reached display. Emitted
        # through the same bus every consumer hears; the narration lint's
        # catalog scan finds this emit-site and D-95 coverage applies.
        _emit_credit_shown(current, row)

# a P3 credit with no idle window is DROPPED, not backlogged — and re-arms
func drop_p3_if_busy(now: float) -> void:
    if current != "" and not queue.is_empty():
        for asset_id in queue:
            if _row_priority(asset_id) == "P3":
                queue.erase(asset_id)      # dropped; re-fires next encounter

var bus_sink: Callable = Callable()   # test/host binding (the sim never
                                     # owns the bus; the sink keeps this a
                                     # projection, not a sim write)
var event_emitter: Callable = Callable()   # optional sim-bus binding; when
                                     # unset the event is projection-only

func _emit_credit_shown(asset_id: String, row: Dictionary) -> void:
    # credit_shown{asset, title, author, license, priority} — the declared
    # event (D-140 rev 2). When the composition root binds the sim bus the
    # event rides it like every other consumer's report; the sink stays
    # the test surface. Either way this is a pure report — the valve's
    # sixth consumer never commands.
    var payload := {"asset": asset_id, "title": String(row.get("title", "")),
        "author": String(row.get("author", "")),
        "license": String(row.get("license", "")),
        "priority": _row_priority(asset_id)}
    if event_emitter.is_valid():
        event_emitter.call("credit_shown", payload)
    if bus_sink.is_valid():
        bus_sink.call("credit_shown", payload)
    events.append({"event": "credit_shown", "payload": payload})

func bind_sim(sim) -> void:
    # the composition root's binding: the declared event rides the sim's
    # own bus (events_emit — the catalog's emit-site scan sees the literal
    # call below; the event is DECLARED by being emitted, exactly like
    # every other event in the machine)
    if sim == null or not sim.has_method("events_emit"):
        return
    event_emitter = func(name: String, payload: Dictionary) -> void:
        sim.events_emit("credit_shown", payload) if name == "credit_shown" else sim.events_emit(name, payload)

func dump() -> Dictionary:
    # the additive `credits` section: seen-set + achievements state derives
    # from it — per-save, a new game rediscovers every asset
    return {"seen": seen.duplicate(true)}

func restore(state: Dictionary) -> void:
    # D-114-safe: a save without the section loads as an empty seen-set
    seen = state.get("seen", {}).duplicate(true)

# ---- achievements: queries over the seen-sets (D-141) — no new machinery ----

func achievement_query(achievement_id: String, ledger: Array) -> Dictionary:
    # principal: see every credit in the pack stack. Category achievements
    # are content-space queries over the same sets. v1 is local facts: no
    # online layer, the ratchet is the save.
    var total: int = ledger.size()
    var seen_count: int = 0
    for row in ledger:
        if seen.has(String(row.get("asset", ""))):
            seen_count += 1
    return {"id": achievement_id, "seen": seen_count, "total": total,
            "complete": seen_count >= total and total > 0}
