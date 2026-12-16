# inventory_service.gd — the list service (Ch7 §2/§3/§9-§11)
# Sim-side, behind the valve: intents in, events out. An inventory is a list
# of {item_id, count, upgrades} triples — stackables stack by id; the ONLY
# per-instance state anywhere is the affixed-upgrade list (D-78 rev 2).
# Moneyless (D-76): no value/cost/price field exists; the printer's stack_cap
# is the cap's ONLY jurisdiction — loot/grants/crafts stack without bound.
extends RefCounted

var records: Dictionary = {}       # holder -> {item_id -> {count, upgrades}}
var containers: Dictionary = {}     # container_id -> {records, emptied, resolved}
var rng                                    # the sim's stream registry (loot draws)
var db: Node

func _init(p_db = null, p_rng = null) -> void:
    db = p_db
    rng = p_rng

# ---- party/container records -------------------------------------------------

func acquire(holder: String, item_id: String, count: int, source: String, sim) -> Array:
    # item_acquired{holder, item, count, source} — source: LOOT|WATCH|GRANT|CRAFT|PRINT
    if not _resolves(item_id):
        return [sim._stub_event("intent_rejected", {"source": "inventory",
            "ability": item_id, "reason": "UNRESOLVED_ID"})]
    _holder(holder)[item_id] = _holder(holder).get(item_id, {"count": 0, "upgrades": []})
    _holder(holder)[item_id]["count"] = int(_holder(holder)[item_id]["count"]) + count
    sim.events_emit("item_acquired", {"holder": holder, "item": item_id,
        "count": count, "source": source})
    return sim._last_events()

func remove(holder: String, item_id: String, count: int, sim) -> Array:
    # key items are NOT_DROPPABLE — every exit path rejects (Ch7 §10)
    var data = _data_of(item_id)
    if data != null and String(data.get("slot_family", "")) == "key":
        return [sim._stub_event("intent_rejected", {"source": "inventory",
            "ability": item_id, "reason": "NOT_DROPPABLE"})]
    if int(_holder(holder).get(item_id, {}).get("count", 0)) < count:
        return [sim._stub_event("intent_rejected", {"source": "inventory",
            "ability": item_id, "reason": "OUT_OF_STOCK"})]
    _holder(holder)[item_id]["count"] -= count
    if _holder(holder)[item_id]["count"] <= 0:
        _holder(holder).erase(item_id)
    sim.events_emit("item_removed", {"holder": holder, "item": item_id, "count": count})
    return sim._last_events()

func transfer(from_h: String, to_h: String, item_id: String, count: int, sim) -> Array:
    # party <-> container; loot acquisition stacks WITHOUT bound (D-76 rev 3)
    var evs := remove(from_h, item_id, count, sim)
    if evs.size() == 1 and String(evs[0].name) == "intent_rejected":
        return evs
    evs.append_array(acquire(to_h, item_id, count, "LOOT", sim))
    # r50/E-199: a container whose holder just went empty is LOOTED — the
    # world diff marks it (the area's next spawn re-declares it empty; the
    # record had NO caller since Phase 10). Only real containers, and only
    # when the FROM side is the container.
    if evs.size() > 0 and from_h != "party" and containers.has(from_h) \
            and _holder(from_h).is_empty() and sim != null \
            and sim.world_ref != null and sim.world_ref.has_method("record_loot"):
        sim.world_ref.record_loot(sim, from_h)
    return evs

func count_of(holder: String, item_id: String) -> int:
    return int(_holder(holder).get(item_id, {}).get("count", 0))

func container_state(id: String) -> Dictionary:
    # read-only container state (the interaction service's ALREADY_OPEN
    # check reads this — an emptied container does not re-open, Ch10 §6)
    if not containers.has(id):
        return {}
    var c: Dictionary = containers[id]
    return {"emptied": bool(c.get("emptied", false)),
            "resolved": bool(c.get("resolved", false))}

func records_of(holder: String) -> Dictionary:
    return _holder(holder).duplicate(true)

# ---- containers & deterministic loot (Ch7 §11) --------------------------------

func declare_container(id: String, contents: Dictionary) -> void:
    # contents: {fixed: [{item, count}]} OR {table: [{item, weight, count}]}
    # A weighted table draws ONCE, on first open, from stream(container, "loot")
    containers[id] = {"contents": contents.duplicate(true), "resolved": false,
                      "emptied": false}

func open_container(id: String, holder: String, sim) -> Array:
    # object_opened + contents flow to the opener. Empty containers persist
    # as emptied (no respawn — supply flows from printers/benches).
    # r50/E-199 (the user's loot-panel ruling): the FIRST open SEEDS THE
    # CONTAINER's own holder — fixed lists land exactly as authored, tables
    # draw once from stream(id, "loot") — and the loot panel's clicks then
    # move them party-ward through `transfer` intents (Ch9 §9's take-one /
    # take-all, Ch7 §11's party<->container vocabulary). The old path
    # (fixed -> straight into party) left the panel's container column
    # forever empty — the panel shipped drawing zero rows.
    if not containers.has(id):
        return [sim._stub_event("intent_rejected", {"source": "inventory",
            "ability": id, "reason": "UNRESOLVED_ID"})]
    var c: Dictionary = containers[id]
    var evs: Array = []
    if not c["resolved"]:
        c["resolved"] = true
        if c["contents"].has("table"):
            for entry in c["contents"]["table"]:
                # counted draw (D-143): drawf advances the stream counter —
                # a save fork after loot stays byte-identical (Phase 7 fix)
                if rng.drawf(String(id), "loot") * 100.0 < float(entry.get("weight", 0)):
                    evs.append_array(acquire(id, String(entry.get("item", "")),
                        int(entry.get("count", 1)), "LOOT", sim))
    sim.events_emit("object_opened", {"object": id})
    evs.append_array(sim._last_events())
    # fixed contents SEED the container holder exactly as authored
    if c["contents"].has("fixed"):
        for entry in c["contents"]["fixed"]:
            evs.append_array(acquire(id, String(entry.get("item", "")),
                int(entry.get("count", 1)), "LOOT", sim))
        c["contents"]["fixed"] = []
    # emptied means OPENED-AND-DRAWN (the seed may still sit in the holder
    # until the player takes it; the ALREADY_OPEN gate reads this)
    c["emptied"] = true
    return evs

# ---- printing (moneyless, D-76 rev 2/rev 3) ------------------------------------

func print_item(station: String, item_id: String, count: int, holder: String, sim) -> Array:
    # Licenses are PERMANENT (never consumed); BASIC items print with no
    # license; the stack_cap's ONLY jurisdiction is the printer: at cap the
    # printer refuses. Prints cost nothing (crafting consumes materials, not
    # printing).
    var data = _data_of(item_id)
    if data == null:
        return [sim._stub_event("intent_rejected", {"source": "print",
            "ability": item_id, "reason": "UNRESOLVED_ID"})]
    if not _printable(holder, data):
        return [sim._stub_event("intent_rejected", {"source": "print",
            "ability": item_id, "reason": "LICENSE_REQUIRED"})]
    var cap: int = int(data.get("stack_cap", 99))
    var held: int = count_of(holder, item_id)
    if held >= cap:
        return [sim._stub_event("intent_rejected", {"source": "print",
            "ability": item_id, "reason": "CARRY_CAP"})]
    var room: int = cap - held
    var made: int = mini(count, room)
    if made <= 0:
        return [sim._stub_event("intent_rejected", {"source": "print",
            "ability": item_id, "reason": "CARRY_CAP"})]
    var evs := acquire(holder, item_id, made, "PRINT", sim)
    sim.events_emit("item_printed", {"station": station, "item": item_id, "count": made})
    evs.append_array(sim._last_events())
    return evs

func _printable(holder: String, data) -> bool:
    # basic (no license field) OR the party holds the item's license
    if not data.has("license_prints"):
        return true
    return count_of(holder, String(data.get("license_prints", ""))) > 0

# ---- crafting & upgrades (Ch7 §10) ----------------------------------------------

func craft(station: String, recipe: Dictionary, holder: String, sim) -> Array:
    # recipes consume EXACTLY their inputs and produce EXACTLY the output;
    # materials are the ONLY things crafting consumes; no license needed.
    for inp in recipe.get("inputs", []):
        if count_of(holder, String(inp.get("item", ""))) < int(inp.get("count", 1)):
            return [sim._stub_event("intent_rejected", {"source": "craft",
                "ability": String(recipe.get("id", "")), "reason": "OUT_OF_STOCK"})]
    for inp in recipe.get("inputs", []):
        remove(holder, String(inp.get("item", "")), int(inp.get("count", 1)), sim)
    var evs := acquire(holder, String(recipe.get("output", "")), 1, "CRAFT", sim)
    sim.events_emit("item_crafted", {"station": station,
        "recipe": String(recipe.get("id", "")), "item": String(recipe.get("output", ""))})
    evs.append_array(sim._last_events())
    return evs

func affix_upgrade(station: String, host_item: String, upgrade_item: String, holder: String, sim) -> Array:
    # the affixed list is an instance's ONLY state; slots are finite; the
    # affix stacks additively onto whatever the host already does (D-78 rev 2)
    var host = _data_of(host_item)
    var up = _data_of(upgrade_item)
    if host == null or up == null:
        return [sim._stub_event("intent_rejected", {"source": "affix",
            "ability": host_item, "reason": "UNRESOLVED_ID"})]
    if not bool(host.get("upgradable", false)):
        return [sim._stub_event("intent_rejected", {"source": "affix",
            "ability": host_item, "reason": "NOT_UPGRADABLE"})]
    var rec: Dictionary = _holder(holder).get(host_item, {"count": 0, "upgrades": []})
    if rec.get("upgrades", []).size() >= int(host.get("upgrade_slots", 0)):
        return [sim._stub_event("intent_rejected", {"source": "affix",
            "ability": host_item, "reason": "NO_UPGRADE_SLOT"})]
    rec["upgrades"].append(upgrade_item)
    _holder(holder)[host_item] = rec
    remove(holder, upgrade_item, 1, sim)
    sim.events_emit("upgrade_affixed", {"item": host_item, "upgrade": upgrade_item})
    return sim._last_events()

# ---- use-items (Ch7 §8; out-of-combat path) --------------------------------------

func use_item(actor_id: String, item_id: String, sim, in_combat: bool) -> Array:
    # In combat use_item ENQUEUES as an action (the director's queue — the
    # caller routes there; FB-CBT-04's rescale is Phase-1's constant). Out of
    # combat it resolves NOW: medical heals roll on the user's stream.
    var data = _data_of(item_id)
    if data == null:
        return [sim._stub_event("intent_rejected", {"source": "use_item",
            "ability": item_id, "reason": "UNRESOLVED_ID"})]
    if in_combat:
        return []       # the combat path enqueues via the director (AC-7.7)
    var evs: Array = []
    var klass: String = String(data.get("class", "OTHER"))
    if klass == "MEDICAL":
        evs = resolve_medical(actor_id, actor_id, item_id, sim)
    return evs

func resolve_medical(user_id: String, target_id: String, item_id: String, sim) -> Array:
    # r22/D-147: the SUPPORT policy's medpac leg — same math as the
    # out-of-combat use (heal roll on the USER's item_heal stream, count
    # draw D-143), but the TARGET is the qualifying ally, not the user.
    # Called by the director's in-combat item-claim resolution AND by
    # use_item's out-of-combat path (self-targeted). Returns the events.
    var data = _data_of(item_id)
    if data == null:
        return [sim._stub_event("intent_rejected", {"source": "use_item",
            "ability": item_id, "reason": "UNRESOLVED_ID"})]
    var target: SimActor = _actor(sim, target_id)
    if target == null:
        return []
    var profile: Dictionary = data.get("heal_profile", {})
    var heal_die: int = int(profile.get("dice", 1))
    var roll: int = int(profile.get("flat", 0))
    for i in range(heal_die):
        # counted draw (D-143): item_heal advances the stream counter
        roll += rng.drawi_range(String(user_id), "item_heal", 1, 6)
    remove("party", item_id, 1, sim)
    # the heal lands (r22: the SUPPORT policy's combat claims made the gap
    # visible — the out-of-combat path emitted the roll without applying it)
    if target.vp < target.max_vp:
        target.vp = mini(target.vp + roll, target.max_vp)
    # D-42 threat: an enemy who heals a target this combatant is
    # attacking gains +0.5/pt healed — the healer lands on the healed
    # ally's threat entries (the exact contested-target shape needs
    # the heal-effect pipeline; recorded in DECISIONS-ENGINE.md)
    if target.is_party():
        for foe in sim.actors:
            if not foe.is_party() and not foe.dead:
                foe.threat.on_heal(StringName(user_id), roll)
    sim.events_emit("item_used", {"actor": user_id, "item": item_id,
        "target": target_id, "heal": roll})
    return sim._last_events()

# ---- serialization ----------------------------------------------------------------

func dump() -> Dictionary:
    var out := {"records": records.duplicate(true), "containers": {}}
    for id in containers:
        out["containers"][id] = containers[id].duplicate(true)
    return out

func restore(state: Dictionary) -> void:
    records = state.get("records", {}).duplicate(true)
    containers = {}
    for id in state.get("containers", {}):
        containers[id] = state["containers"][id].duplicate(true)

func _holder(holder: String) -> Dictionary:
    if not records.has(holder):
        records[holder] = {}
    return records[holder]

func _resolves(item_id: String) -> bool:
    return _data_of(item_id) != null

func _data_of(item_id: String) -> Variant:
    if db == null:
        return null
    var res = db.resolve(StringName(item_id))
    if res == null:
        return null
    if res is Resource:
        return {"id": String(res.id), "slot_family": String(res.get("slot_family") if res.get("slot_family") != null else ""),
                "stack_cap": int(res.get("stack_cap") if res.get("stack_cap") != null else 99),
                "upgradable": bool(res.get("upgradable") if res.get("upgradable") != null else false),
                "upgrade_slots": int(res.get("upgrade_slots") if res.get("upgrade_slots") != null else 0),
                "license_prints": String(res.get("license_prints") if res.get("license_prints") != null else ""),
                "class": String(res.get("class") if res.get("class") != null else ""),
                "heal_profile": res.get("heal_profile") if res.get("heal_profile") != null else {}}
    return res

func _actor(sim, id: String) -> SimActor:
    for a in sim.actors:
        if String(a.id) == id:
            return a
    return null
