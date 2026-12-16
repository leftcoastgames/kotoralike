# watches.gd — declarative consequence rules (Ch5 §7)
# A watch is DATA, never a script: {id, once, when: <condition over
# ChoiceMemory>, effects: [...]}. Effects: xp_award / journal_set / flag_set /
# companion_recruit / unlock_content / grant_item / open_door (D-145 — one
# grammar with Chapter 10). Watches evaluate at phase 7 against the settled
# world — never during Dialog; a condition a dialogue mutation satisfies
# fires on the FIRST TICK after Dialog exits (the engine enforces this).
# once:true consumes itself and persists as consumed in saves.
extends RefCounted

var rules: Array = []            # the declared watch resources
var consumed: Dictionary = {}    # id -> true (persisted)

func load_rules(list: Array) -> void:
    rules = list.duplicate(true)

func evaluate(sim, cm, evs: Array) -> void:
    # phase 7 — the trigger/script pass, post-resolution world
    if sim.dialogue_active:
        return                    # never during Dialog (Ch5 §7)
    for w in rules:
        var wid := String(w.get("id", ""))
        if consumed.has(wid):
            continue
        if not _holds(w.get("when", {}), cm):
            continue
        _fire(sim, w, evs)
        if bool(w.get("once", false)):
            consumed[wid] = true

func _holds(when: Dictionary, cm) -> bool:
    # condition vocabulary: {choice: {scope,id,token}} · {flag: {scope,id}}
    # · {counter_gte: {scope,id,value}} — all ANDed
    if when.has("choice"):
        var d: Dictionary = when["choice"]
        if not cm.read_token(StringName(String(d.get("scope", "global"))),
                StringName(String(d.get("id", ""))), StringName(String(d.get("token", "")))):
            return false
    if when.has("flag"):
        var d: Dictionary = when["flag"]
        if not bool(cm.get_value(StringName(String(d.get("scope", "global"))),
                StringName(String(d.get("id", ""))), false)):
            return false
    if when.has("counter_gte"):
        var d: Dictionary = when["counter_gte"]
        if int(cm.get_value(StringName(String(d.get("scope", "global"))),
                StringName(String(d.get("id", ""))), 0)) < int(d.get("value", 1)):
            return false
    return true

func _fire(sim, w: Dictionary, evs: Array) -> void:
    sim.events_emit("watch_fired", {"watch": String(w.get("id", ""))})
    evs.append_array(sim._last_events())
    # the injected store (Phase 7): evaluate() passes it down — no bare
    # autoload identifiers in src/sim
    var cm = sim.choice_memory
    for e in w.get("effects", []):
        if e.has("xp_award"):
            var d: Dictionary = e["xp_award"]
            # through the pipeline (D-27): captain full + companions 80% —
            # Progression.award_xp emits xp_gained per actor (Phase 7 wiring)
            sim.award_party_xp(int(d.get("amount", 0)), "WATCH")
        elif e.has("journal_set"):
            var d: Dictionary = e["journal_set"]
            sim.events_emit("journal_updated", {"quest": String(d.get("quest", "")),
                "entry": int(d.get("entry", 0))})
        elif e.has("flag_set"):
            var d: Dictionary = e["flag_set"]
            if cm != null:
                cm.set_flag(StringName(String(d.get("scope", "global"))),
                    StringName(String(d.get("id", ""))), bool(d.get("value", true)))
        elif e.has("grant_item"):
            var d: Dictionary = e["grant_item"]
            sim.events_emit("item_acquired", {"holder": "party",
                "item": String(d.get("item", "")), "count": int(d.get("count", 1)),
                "source": "WATCH"})
        elif e.has("companion_recruit"):
            var d: Dictionary = e["companion_recruit"]
            sim.events_emit("companion_joined", {"id": String(d.get("id", ""))})
        elif e.has("open_door"):
            var d: Dictionary = e["open_door"]
            sim.events_emit("object_opened", {"object": String(d.get("target", ""))})

func _leader(sim) -> SimActor:
    for a in sim.actors:
        if a.is_party() and a.is_leader_flag and not a.dead and not a.downed:
            return a
    return null

func dump() -> Dictionary:
    return {"consumed": consumed.duplicate(true)}

func restore(state: Dictionary) -> void:
    consumed = state.get("consumed", {}).duplicate(true)
