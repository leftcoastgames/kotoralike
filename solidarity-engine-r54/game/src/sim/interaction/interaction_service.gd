# interaction_service.gd — the one interaction grammar (Ch10 §3-§5; D-81/D-88)
# Every interactive object is an INTERACTABLE with the same data component —
# no per-type systems: a container routes to InventoryService, an NPC routes
# start_dialogue, a station checks service_gate then routes print/craft/affix.
# Only the LEADER interacts (D-89); non-leader -> NOT_LEADER. Gates read
# bought stats (D-90 rev 2). Discovery is a sim fact: the sweep emits
# discovered{object, kind} exactly once per object (unconcealed by proximity).
extends RefCounted

const _Gates: GDScript = preload("res://src/sim/interaction/world_gates.gd")

const PROMPT_RANGE := 3.0      # FB-INT-01 (3.0 m target; M-11 pending)

var interactables: Dictionary = {}    # id -> interactable data (D-88 fields)
var discovered: Dictionary = {}       # id -> true (persists in the area diff)
var stations_enabled: Dictionary = {} # id -> true (D-94: written ONCE, permanently)
var inventory                           # InventoryService (containers route here)
var equipment                           # EquipmentService
var db: Node

func _init(p_inventory = null, p_equipment = null, p_db = null) -> void:
    inventory = p_inventory
    equipment = p_equipment
    db = p_db

func declared_objects() -> Array:
    # Phase 10 (D-87): the declared object list for NPC-presence checks
    return interactables.values()

func declare(data: Dictionary) -> void:
    # kind DOOR|CONTAINER|PLACEABLE|TERMINAL|STATION|NPC|TRANSITION|MINE
    interactables[String(data.get("id", ""))] = data.duplicate(true)

func interact(sim, intent: Dictionary) -> Array:
    # the R / FB-INP-08 path: leader-only, gate-check, route by kind.
    # Refusals ride intent_rejected{reason} with the closed vocabulary
    # (NOT_LEADER / STAT_TOO_LOW / ALREADY_OPEN / OUT_OF_RANGE).
    var actor_id := String(intent.get("actor", ""))
    var target := String(intent.get("target", ""))
    var leader := _leader(sim)
    if leader == null or String(leader.id) != actor_id:
        return [sim._stub_event("intent_rejected", {"source": "interact",
            "ability": target, "reason": "NOT_LEADER"})]
    if not interactables.has(target):
        return [sim._stub_event("intent_rejected", {"source": "interact",
            "ability": target, "reason": "UNRESOLVED_ID"})]
    var obj: Dictionary = interactables[target]
    var position: Vector3 = obj.get("position", Vector3.ZERO)
    var dist: float = leader.position.distance_to(position)
    if dist > PROMPT_RANGE:
        return [sim._stub_event("intent_rejected", {"source": "interact",
            "ability": target, "reason": "OUT_OF_RANGE"})]
    # the gate FIRST (D-90 rev 2 — the sheet, not dice; locked shows why)
    if obj.has("lock"):
        var gate: Dictionary = obj["lock"]
        var sheets: Array = [leader.stats]
        if String(gate.get("pool", "LEADER")) == "PARTY":
            for a in sim.actors:
                if a.is_party() and not a.is_leader_flag and not a.downed and not a.dead:
                    sheets.append(a.stats)
        var ok := false
        for sheet in sheets:
            if _Gates.passes(sheet, gate):
                ok = true
        if not ok:
            return [sim._stub_event("intent_rejected", {"source": "interact",
                "ability": target, "reason": "STAT_TOO_LOW",
                "requirement": _Gates.requirement_line(gate)})]
        # a passed gate unlocks (GATE method — Ch10 §10's enum)
        sim.events_emit("object_unlocked", {"object": target, "method": "GATE"})
        var unlock_evs: Array = sim._last_events()
        unlock_evs.append_array(_route(sim, obj, intent))
        return unlock_evs
    return _route(sim, obj, intent)

func _route(sim, obj: Dictionary, intent: Dictionary) -> Array:
    # one grammar: kind -> destination service (D-81 — no second system grows)
    var target := String(obj.get("id", ""))
    match String(obj.get("kind", "PLACEABLE")):
        "CONTAINER":
            if inventory == null:
                return []
            # ALREADY_OPEN (Ch10 §6's closed vocabulary): an emptied/looted
            # container does not re-open — the world remembers (no respawn,
            # Ch7 §11). The FIRST open routes to the inventory service.
            var cstate: Dictionary = inventory.container_state(target) if inventory.has_method("container_state") else {}
            if bool(cstate.get("emptied", false)):
                return [sim._stub_event("intent_rejected", {"source": "interact",
                    "ability": target, "reason": "ALREADY_OPEN"})]
            return inventory.open_container(target, "party", sim)
        "NPC":
            # NPC's effect is start_dialogue (Ch5 §2) — the bridge handles it
            if obj.has("convo"):
                return sim.dialogue_bridge().start_dialogue(sim, obj["convo"],
                    StringName(String(obj.get("npc_id", target))))
            return []
        "STATION":
            if obj.has("service_gate"):
                var gate: Dictionary = obj["service_gate"]
                var leader := _leader(sim)
                if leader == null or not _Gates.passes(leader.stats, gate):
                    return [sim._stub_event("intent_rejected", {"source": "station",
                        "ability": target, "reason": "SERVICE_GATE",
                        "requirement": _Gates.requirement_line(gate)})]
            # station enable (Ch10 §8 / D-94): the pass writes station_enabled
            # to the diff ONCE, PERMANENTLY — the world remembers; restore is
            # idempotent. Interacting with an already-enabled station does not
            # re-emit (the diff is the source, the event is the projection).
            if not stations_enabled.has(target):
                stations_enabled[target] = true
                sim.events_emit("station_enabled", {"station": target})
                return sim._last_events()
            return []
        "DOOR":
            # unlocked door: open through the one grammar (object_opened)
            sim.events_emit("object_opened", {"object": target})
            return sim._last_events()
        "MINE", "TERMINAL", "PLACEABLE", "TRANSITION":
            # TERMINAL routes start_dialogue with the terminal skin (content);
            # TRANSITION is Chapter 8 §4 (Phase 4); MINE Chapter 10 §7.
            if obj.has("convo"):
                return sim.dialogue_bridge().start_dialogue(sim, obj["convo"],
                    StringName(String(obj.get("npc_id", target))))
            sim.events_emit("object_opened", {"object": target})
            return sim._last_events()
        _:
            return []

func discovery_sweep(sim, leader_position: Vector3, sheets: Dictionary = {}) -> Array:
    # the phase-3 discovery sweep: unconcealed by proximity, concealed by
    # passive threshold (best of the concealed pair >= threshold — a pure
    # sheet read, never dice). Emits discovered{object, kind} EXACTLY ONCE
    # per object (instance-id order — stable by construction, Ch10 §11).
    var evs: Array = []
    var ids: Array = interactables.keys()
    ids.sort()
    for id in ids:
        var obj: Dictionary = interactables[id]
        if discovered.has(id):
            continue
        var pos: Vector3 = obj.get("position", Vector3.ZERO)
        var near: bool = leader_position.distance_to(pos) <= PROMPT_RANGE * 2.0
        if obj.has("concealed"):
            var c: Dictionary = obj["concealed"]
            var sheet: Dictionary = sheets.get("leader", {})
            var pair: Array = c.get("pair", [])
            var best := maxi(int(sheet.get(String(pair[0]) if pair.size() > 0 else "", 0)),
                             int(sheet.get(String(pair[1]) if pair.size() > 1 else "", 0)))
            if near and best >= int(c.get("threshold", 99)):
                discovered[id] = true
                sim.events_emit("discovered", {"object": id, "kind": String(obj.get("kind", ""))})
        elif near:
            discovered[id] = true
            sim.events_emit("discovered", {"object": id, "kind": String(obj.get("kind", ""))})
    evs = sim._last_events()
    return evs

func nearest_prompt(sim, leader_position: Vector3) -> Dictionary:
    # the PROMPT projection feed (Ch10 §4): nearest eligible interactable in
    # range + the ±60° facing cone (FB-INT-06). Read-only — zero sim writes.
    # r50/E-200: party_member-marked interactables (the demo's companion
    # chat spots, tracking the actors) NEVER auto-prompt — the leader's own
    # position overlaps them constantly; R must mean the WORLD behind, and
    # the companion chat stays a deliberate click-select (the two-step).
    var best: Dictionary = {}
    var best_d: float = PROMPT_RANGE + 1.0
    var ids: Array = interactables.keys()
    ids.sort()
    for id in ids:
        var obj: Dictionary = interactables[id]
        if bool(obj.get("party_member", false)):
            continue
        if not discovered.has(id) and not obj.has("lock") and String(obj.get("kind", "")) != "CONTAINER":
            continue        # undetcovered objects don't prompt (prompt == discovery for concealed)
        var d: float = leader_position.distance_to(obj.get("position", Vector3.ZERO))
        if d <= PROMPT_RANGE and d < best_d:
            best_d = d
            best = {"id": id, "kind": String(obj.get("kind", "")),
                    "prompt_key": String(obj.get("prompt_key", ""))}
            if obj.has("lock"):
                best["lock"] = obj["lock"]
    return best

func dump() -> Dictionary:
    # stations_enabled persists (D-94's diff write — once, permanently)
    return {"discovered": discovered.duplicate(true),
            "stations_enabled": stations_enabled.duplicate(true)}

func restore(state: Dictionary) -> void:
    discovered = state.get("discovered", {}).duplicate(true)
    stations_enabled = state.get("stations_enabled", {}).duplicate(true)

func _leader(sim) -> SimActor:
    for a in sim.actors:
        if a.is_party() and a.is_leader_flag and not a.dead and not a.downed:
            return a
    return null
