# dialogue_bridge.gd — the valve surface for conversations (Ch5 §3; D-67)
# Owns the Dialog state's sim-visible half: entry/exit state transitions,
# SimClock freeze between ticks, perception-combat-entry suppression, gate
# evaluation (leader's BOUGHT stats — D-65 rev 2), presence reads, mutations
# routed to ChoiceMemory. The UI is presentation like any other: it emits
# dialog_advance intents; this bridge resolves them and returns events.
# start_dialogue spelling per Phase 0 (lint key routing_effect_spelling).
extends RefCounted

# Phase 7: pacing reads the feel projection (FB-DLG-04 = 20 cps reading
# estimate; FB-DLG-01 = 10 s duration floor — the old 25.0/10.0 pair is gone)
static var _default_table: FeelTable = null
var feel: FeelTable

var runtime := preload("res://src/sim/dialogue/dialogue_runtime.gd").new()
var active: bool = false
var convo_id: String = ""
var npc_id: StringName = &""
var participants: Array = []     # npc + leader + present actives (§9 casting)
var gate_cache: Dictionary = {}  # recomputed at ENTRY (D-47 — never mid-convo)

const GATE_KEY := "gate"         # {stat, min} on reply lines (§5 convention)

const DMStateAdapter := preload("res://src/sim/dialogue/dm_state_adapter.gd")

func _adapter_for(sim) -> DMStateAdapter:
    # the DM expression surface routed to this bridge's mutation
    # vocabulary (E-163): DM's do-lines call these methods; the writes and
    # events land through _apply_mutation exactly as before
    return DMStateAdapter.new(self, sim)

func _init(p_feel: FeelTable = null) -> void:
    if p_feel != null:
        feel = p_feel
    else:
        if _default_table == null:
            _default_table = FeelTable.new()
        feel = _default_table

func start_dialogue(sim, convo: Dictionary, npc: StringName) -> Array:
    # Returns the entry events (dialog_started + first line_shown).
    # Rejected in combat with IN_COMBAT (AC-5.1); freezes the clock between
    # ticks; suppresses perception entry while active (the sim checks this).
    if sim.director.in_combat:
        return [sim._stub_event("intent_rejected", {"source": "start_dialogue",
            "ability": String(convo.get("id", "")), "reason": "IN_COMBAT"})]
    if active:
        return []
    runtime.load_conversation(convo)
    convo_id = String(convo.get("id", ""))
    npc_id = npc
    active = true
    var leader := _leader_of(sim)
    participants = [String(npc)]
    if leader != null:
        participants.append(String(leader.id))
        for a in sim.actors:
            if a.is_party() and not a.is_leader_flag and not a.downed and not a.dead:
                participants.append(String(a.id))
    # gates snapshot at entry (AC-5.7): availability recomputes per conversation
    gate_cache = {}
    var sheet: Dictionary = leader.stats if leader != null else {}
    for oid in range(runtime.current_node().get("options", []).size()):
        _cache_gate(oid, sheet)
    sim.state = "DIALOG"
    sim.frozen = true                      # SimClock frozen (D-67)
    sim.dialogue_active = true             # perception entry suppressed (AC-5.1)
    var evs: Array = []
    sim.events_emit("dialog_started", {"convo": convo_id, "npc": String(npc),
        "participants": participants})
    evs.append(sim._last_events()[0])
    _emit_line(sim, evs)
    return evs

func dialog_advance(sim, option_index: int) -> Array:
    # the intent resolution: validate availability, apply mutations to real
    # systems, emit choice_made, move, emit the next line (or end).
    # option_index indexes the VISIBLE option list (Phase 7: presence-tagged
    # options the casting lacks are HIDDEN, never rejected — Ch5 §9's rule;
    # the NOT_PRESENT invention is gone from the closed enum).
    if not active:
        return []
    var visible: Array = visible_options()
    if option_index < 0 or option_index >= visible.size():
        return []
    var opt: Dictionary = visible[option_index]
    # the generic exit (r51/D-154): end immediately — there is no authored
    # response for it in the runtime graph
    if bool(opt.get("generic_exit", false)):
        sim.events_emit("choice_made", {"convo": convo_id, "node": runtime.node_id,
            "option": -1, "generic_exit": true})
        return _end(sim, "ESCAPED")
    var real_index: int = int(opt.get("_index", option_index))
    # gate rejection (AC-5.6): locked options reject selection
    if gate_cache.has(real_index) and not bool(gate_cache[real_index]):
        return [sim._stub_event("intent_rejected", {"source": "dialog_advance",
            "ability": convo_id, "reason": "STAT_TOO_LOW"})]
    sim.events_emit("choice_made", {"convo": convo_id, "node": runtime.node_id,
        "option": real_index})
    # mutations apply immediately (§7 — mid-conversation, never deferred).
    # r40 (E-163): the mutations live in the DM source's do-lines — DM
    # executes them against the state adapter (which routes through
    # _apply_mutation below, the same vocabulary) as the runtime advances;
    # the option dicts carry no mutation data anymore (the loop stays as
    # the compat path for any hand-authored fixture)
    for mut in opt.get("mutations", []):
        _apply_mutation(sim, mut)
    runtime.advance(real_index, _adapter_for(sim))
    var evs: Array = sim._last_events()
    if runtime.done or runtime.current_node().get("options", []).is_empty():
        # a terminal node (no options): its line plays, THEN the conversation
        # completes — the closers' mutations have already landed (§2)
        if not runtime.done:
            _emit_line(sim, evs)
        evs.append_array(_end(sim, "COMPLETED"))
        return evs
    _emit_line(sim, evs)
    # gates re-cache for the new node (entry-rule applies per node;
    # availability cannot change mid-conversation — stats frozen)
    var leader := _leader_of(sim)
    gate_cache = {}
    for oid in range(runtime.current_node().get("options", []).size()):
        _cache_gate(oid, leader.stats if leader != null else {})
    return evs

func visible_options() -> Array:
    # Ch5 §9 presence casting: options tagged if-present for a companion NOT
    # in the conversation's cast are HIDDEN (not rejected, not shown greyed).
    # Each visible option carries its real index (_index) for mutation and
    # advance bookkeeping.
    var out: Array = []
    if not active:
        return out
    var options: Array = runtime.current_node().get("options", [])
    for i in range(options.size()):
        var opt: Dictionary = options[i]
        var tags: Dictionary = opt.get("tags", {})
        if tags.has("if-present"):
            var want := String(tags["if-present"])
            if not participants.has(want):
                continue          # hidden — the cast lacks them
        var copy: Dictionary = opt.duplicate(true)
        copy["_index"] = i
        out.append(copy)
    # r51/D-154 (the user's ruling, the Witch soft-lock): a node with NO
    # options can never be advanced — the balloon shows nothing to confirm
    # and the conversation hangs with the world frozen. EVERY node offers
    # the generic KotOR exit as its last option; choosing it ends the
    # conversation (outcome ESCAPED). Authored options keep their own
    # endings — this only ever APPENDS, never replaces.
    if out.is_empty() and active:
        out.append({"text_key": "dlg.generic_exit", "goto": "END",
            "_index": options.size(), "generic_exit": true})
    return out

func force_combat_interrupt(sim) -> Array:
    # script ambush mid-dialog: dialog_ended{INTERRUPTED} publishes FIRST,
    # then combat entry with reason SCRIPT (Ch5 §2, AC-5.1).
    return _end(sim, "INTERRUPTED")

func _end(sim, outcome: String) -> Array:
    active = false
    convo_id = ""
    runtime.done = true
    sim.state = "EXPLORATION"
    sim.frozen = false
    sim.dialogue_active = false
    sim.events_emit("dialog_ended", {"convo": convo_id, "outcome": outcome})
    return sim._last_events()

func _emit_line(sim, evs: Array) -> void:
    var node := runtime.current_node()
    var text_key := String(node.get("text_key", ""))
    # FB-DLG-04's reading estimate (chars/sec from the projection — the old
    # ×6 proxy and 25.0 hardcoded rate were drift); FB-DLG-01 floors at 10 s
    var cps := feel.get_number("FB-DLG-04", 20.0)
    var delay: float = float(node.get("delay", 0.0))
    var dur := runtime.line_duration(text_key.length(), delay, cps, feel.get_number("FB-DLG-01", 10.0))
    sim.events_emit("line_shown", {"speaker": String(node.get("speaker", npc_id)),
        "text_key": text_key, "duration": dur})
    evs.append_array(sim._last_events())

func _cache_gate(option_index: int, sheet: Dictionary) -> void:
    var node := runtime.current_node()
    var options: Array = node.get("options", [])
    var opt: Dictionary = options[option_index] if option_index < options.size() else {}
    var tags: Dictionary = opt.get("tags", {})
    if tags.has(GATE_KEY):
        var gate: Dictionary = tags[GATE_KEY] if tags[GATE_KEY] is Dictionary else {}
        # pure threshold (D-65 rev 2): leader's BOUGHT stat at-or-above min
        gate_cache[option_index] = int(sheet.get(String(gate.get("stat", "")), 0)) >= int(gate.get("min", 99))

func _apply_mutation(sim, mut: Dictionary) -> void:
    # mutation vocabulary (the bridge's whole job — real writes, real systems):
    #   {set_choice: {scope, id, token}} · {set_flag: {scope, id, value}}
    #   {counter: {scope, id, delta}} · {quest: {quest, entry}}
    # ChoiceMemory comes from the sim's injected store (Phase 7: no bare
    # autoload identifiers in src/sim — script-mode compile safety).
    var cm = sim.choice_memory
    if cm == null:
        return
    if mut.has("set_choice"):
        var d: Dictionary = mut["set_choice"]
        cm.set_choice(StringName(String(d.get("scope", "global"))),
            StringName(String(d.get("id", ""))), StringName(String(d.get("token", ""))))
    elif mut.has("set_flag"):
        var d: Dictionary = mut["set_flag"]
        cm.set_flag(StringName(String(d.get("scope", "global"))),
            StringName(String(d.get("id", ""))), bool(d.get("value", false)))
    elif mut.has("counter"):
        var d: Dictionary = mut["counter"]
        cm.counter(StringName(String(d.get("scope", "global"))),
            StringName(String(d.get("id", ""))), int(d.get("delta", 0)))
    elif mut.has("quest"):
        var d: Dictionary = mut["quest"]
        sim.events_emit("journal_updated", {"quest": String(d.get("quest", "")),
            "entry": int(d.get("entry", 0))})

func _leader_of(sim) -> SimActor:
    for a in sim.actors:
        if a.is_party() and a.is_leader_flag:
            return a
    return null

func gate_display(option_index: int) -> String:
    # the locked option's visible requirement ("Interpersonal 16" — D-72)
    if not gate_cache.has(option_index) or bool(gate_cache[option_index]):
        return ""
    var node := runtime.current_node()
    var options: Array = node.get("options", [])
    if option_index >= options.size():
        return ""
    var tags: Dictionary = options[option_index].get("tags", {})
    if tags.has(GATE_KEY) and tags[GATE_KEY] is Dictionary:
        var g: Dictionary = tags[GATE_KEY]
        return "%s %d" % [String(g.get("stat", "?")), int(g.get("min", 0))]
    return ""
