# world_service.gd — the area analog (Ch8 §3-§7; D-79/D-80/D-81/D-82/D-83)
# The world is AREAS + a DIFF: each area is authored data (instance list of
# creatures/doors/placeables/triggers with positions), and the runtime state
# is the instance list plus a diff (killed/looted/moved/triggered_once/doors)
# — the diff IS the save, rebuilt exactly by replaying the event stream.
# Transitions run the D-80 ordered contract with enter logic on FRESH LOAD
# ONLY (the enter-skip: restored saves never double-fire enter scripts).
# Nothing respawns in v1 (D-82): a cleared room stays cleared.
extends RefCounted

var ws_services = null                # the composition (world_services) — corpse declarations route through it

var areas: Dictionary = {}          # area_id -> AreaData dict (Ch8 §3 shape)
var current_area: String = ""       # the loaded area
const _WorldNav := preload("res://src/sim/world_nav.gd")

var _nav_hosts: Dictionary = {}     # area_id -> the area's D-151 host (r22 pass III)
var diffs: Dictionary = {}          # area_id -> {killed[], looted{}, moved{}, triggered_once[], doors{}, reaction_fired[]}
var loaded_enter_done: Dictionary = {}  # area_id -> true (fresh-load enter logic ran)
var active_triggers: Dictionary = {}    # trigger_id -> volume data (the loaded area's)
var _entered_this_load := false     # the §4 guard: enter logic once per load

const TRIGGER_EVENTS := ["ENTER", "EXIT", "HEARTBEAT"]

# r22/D-149: the transition's default activation radius — "every living
# party member inside the transition's activation radius" gates a mid-combat
# crossing. Per-area override rides the trigger's own data when authored.
const GATHER_RADIUS := 5.0

func _leader_position(sim) -> Vector3:
    for a in sim.actors:
        if a.is_party() and a.is_leader_flag:
            return a.position
    return Vector3.ZERO

func register_area(area: Dictionary) -> void:
    # AreaData (Ch8 §3): id, name_key, camera_style, layout (rooms/boxes +
    # portals), instances [{id, kind, ref_id, position, spawn_flags}],
    # triggers (volumes + the watch grammar), marks (entry points).
    areas[String(area.get("id", ""))] = area.duplicate(true)

func nav_host() -> _WorldNav:
    # the current area's D-151 host, built lazily once per area and cached:
    # walls space + nav map + the room graph. Null when the area authored no
    # nav/wall data — bare areas stay exactly as before (E-105's contract).
    # The host outlives area switches only per-area; switching frees the
    # previous host's server resources (spaces/maps are not save state —
    # they rebuild from the same authored data on restore).
    if current_area == "":
        return null
    if _nav_hosts.has(current_area):
        return _nav_hosts[current_area] as _WorldNav
    var host: _WorldNav = _WorldNav.new()
    if not host.setup_for_area(areas.get(current_area, {})):
        _nav_hosts[current_area] = null
        return null
    _nav_hosts[current_area] = host
    return host

func _free_nav_hosts() -> void:
    # an area switch tears down the previous hosts' server resources —
    # they rebuild from the same authored data when the area is revisited
    # (never save state; D-150 rebuild discipline)
    for host in _nav_hosts.values():
        if host != null:
            host.teardown()   # E-161: server RIDs freed, never .free() on RefCounted
    _nav_hosts.clear()

func nav_pump() -> void:
    # the per-tick commit check (E-152): until the servers answer, LOS falls
    # back to the authored segment math — byte-stable either way
    var host: Variant = nav_host() if current_area != "" else null
    if host != null:
        host.pump()

func transition_to(sim, ws, area_id: String, entry_point: String, restore: bool = false, origin: Variant = null) -> Array:
    # D-80's ordered contract, traced as events (AC-8.2): loading → clear →
    # index → spawn (instance list + diff applied) → place party at entry →
    # enter logic on fresh load ONLY. Enemies never pursue across a boundary.
    #
    # r22/D-149 — the zone transition is the one mid-combat escape, gated on
    # the ENTIRE PARTY GATHERED: every living party member inside the
    # activation radius (default 5 m; `origin` = the transition point in the
    # current area — the leader's position when the caller doesn't know the
    # door's coordinates, since companions follow the leader to it). A
    # straggler blocks the exit (intent_rejected{PARTY_NOT_GATHERED}) until
    # recalled. A legal in-combat crossing publishes combat_ended{AREA_TRANSITION}
    # BEFORE the boundary — then the spawn below applies the diff, so the
    # living hostiles come back in their ORIGINAL state next entry (spawn
    # positions, full VP) while the diff's kills and loots persist (O-10,
    # confirmed 2026-11-24).
    assert(areas.has(area_id), "UNRESOLVED_AREA: %s" % area_id)
    var evs: Array = []
    if sim.director.in_combat:
        var gate: Vector3 = origin if origin is Vector3 else _leader_position(sim)
        var living: Array = []
        var gathered: Array = []
        for a in sim.actors:
            if a.is_party() and not a.dead:
                living.append(a)
                if a.position.distance_to(gate) <= GATHER_RADIUS:
                    gathered.append(a)
        if gathered.size() < living.size():
            sim.events_emit("intent_rejected", {"source": "transition",
                "ability": area_id, "reason": "PARTY_NOT_GATHERED",
                "gathered": gathered.size(), "living": living.size()})
            evs.append_array(sim._last_events())
            return evs
        sim.director.end_combat_area_transition(sim, sim.tick_index)
        evs.append_array(sim._last_events())
        if sim.state == "COMBAT" or sim.state == "TACTICAL":
            sim.state = "EXPLORATION"
    sim.events_emit("area_load_started", {"area": area_id, "from": current_area})
    evs.append_array(sim._last_events())
    _clear_scene(sim)
    sim.events_emit("area_cleared", {"area": current_area})
    evs.append_array(sim._last_events())
    current_area = area_id
    _free_nav_hosts()
    var diff := _diff_of(area_id)
    _spawn_instances(sim, ws, area_id, diff)
    sim.events_emit("area_spawned", {"area": area_id, "entry_point": entry_point,
        "applied_diff": {"killed": diff["killed"].size(),
                          "looted": diff["looted"].keys().size()}})
    evs.append_array(sim._last_events())
    var entry := _entry_of(area_id, entry_point)
    for a in sim.actors:
        if a.is_party():
            a.position = entry
    # enter logic: FRESH LOAD ONLY (the research-verified enter-skip — enter
    # scripts firing on top of a restored save was the classic double-fire)
    if not restore and not loaded_enter_done.get(area_id, false):
        loaded_enter_done[area_id] = true
        _entered_this_load = true
        sim.events_emit("area_enter_logic", {"area": area_id})
        evs.append_array(sim._last_events())
    else:
        _entered_this_load = false
        sim.events_emit("area_enter_skipped", {"area": area_id,
            "reason": "RESTORE" if restore else "RELOAD"})
        evs.append_array(sim._last_events())
    sim.events_emit("area_loaded", {"area": area_id, "entry_point": entry_point})
    evs.append_array(sim._last_events())
    return evs

func _clear_scene(sim) -> void:
    # hostiles are area-local: sweep them (the diff owns their state); the
    # party persists across the boundary
    var keep: Array = []
    for a in sim.actors:
        if a.is_party():
            keep.append(a)
    sim.actors = keep
    sim.director.actors = keep

func _spawn_instances(sim, ws, area_id: String, diff: Dictionary) -> void:
    # instance list + diff: killed creatures stay dead (zero respawn, D-82),
    # looted containers restore their emptied state, moved creatures restore
    # their last position, doors restore their lock state.
    var area: Dictionary = areas[area_id]
    active_triggers.clear()
    for inst in area.get("instances", []):
        var iid := String(inst.get("id", ""))
        var kind := String(inst.get("kind", ""))
        var pos: Vector3 = inst.get("position", Vector3.ZERO)
        if kind == "CREATURE":
            if diff["killed"].has(iid):
                continue          # dead stays dead — no respawn path exists
            var moved: Dictionary = diff["moved"]
            if moved.has(iid):
                pos = moved[iid]
            # faction comes from spawn_flags (D-84): the same statblock is
            # hostile in one camp, neutral-with-barks in another
            var faction := &"hostile"
            var flags: Dictionary = inst.get("spawn_flags", {})
            if String(flags.get("faction", "hostile")) == "neutral":
                faction = &"neutral"
            _spawn_creature(sim, StringName(String(inst.get("ref_id", ""))),
                StringName(iid), pos, faction)
        elif kind == "DOOR":
            var door: Dictionary = {"id": iid, "kind": "DOOR",
                "prompt_key": String(inst.get("prompt_key", "prompt_open")),
                "position": pos}
            if diff["doors"].has(iid) and bool(diff["doors"][iid]):
                door["unlocked"] = true
            if inst.has("lock"):
                door["lock"] = inst["lock"]
            if inst.has("linked_to"):
                door["linked_to"] = inst["linked_to"]
            ws.interaction.declare(door)
        elif kind == "CONTAINER":
            var container: Dictionary = {"id": iid, "kind": "CONTAINER",
                "prompt_key": "prompt_open", "position": pos}
            ws.interaction.declare(container)
            var contents: Dictionary = inst.get("contents", {})
            if diff["looted"].has(iid):
                contents = {}       # looted stays looted (supply flows from printers)
            ws.inventory.declare_container(iid, contents)
        elif kind == "PLACEABLE" or kind == "TERMINAL" or kind == "STATION":
            ws.interaction.declare({"id": iid, "kind": kind,
                "prompt_key": String(inst.get("prompt_key", "prompt_open")),
                "position": pos})
    for trig in area.get("triggers", []):
        active_triggers[String(trig.get("id", ""))] = trig.duplicate(true)

func _spawn_creature(sim, creature_id: StringName, iid: StringName, pos: Vector3, faction: StringName) -> SimActor:
    var c = sim.db.resolve(creature_id)
    assert(c != null, "UNRESOLVED_CREATURE: %s" % creature_id)
    var a := SimActor.new()
    a.id = iid
    a.creature_id = creature_id
    a.faction = faction
    a.display = String(creature_id)
    if c is Resource:
        a.stats = c.stats.duplicate()
        a.vp = c.vp
        a.xp_bounty = c.xp_bounty
        a.weapon_id = StringName(String(c.weapon)) if c.weapon != null else &""
    else:
        a.stats = c["stats"].duplicate()
        a.vp = int(c["vp"])
        a.xp_bounty = int(c.get("xp_bounty", 0))
        a.weapon_id = StringName(String(c.get("weapon", "")))
    a.init_vitality()
    a.position = pos
    a.has_battery = true
    # r53/D-160: the creature's battery flag rides the actor (D-32's
    # telegraph marker — the overhead menu renders enemy battery pips
    # for elites only; the frame has the same rule)
    a.elite = bool(c.battery) if c is Resource else bool(c.get("battery", false))
    sim.actors.append(a)
    sim.director.actors = sim.actors
    return a

func current_area_style_ref() -> String:
    # D-99: the loaded area's camera_style id (Ch11 §4 reads this)
    return String(areas.get(current_area, {}).get("camera_style", ""))

func _entry_of(area_id: String, entry_point: String) -> Vector3:
    var area: Dictionary = areas[area_id]
    for m in area.get("marks", []):
        if String(m.get("id", "")) == entry_point:
            return m.get("position", Vector3.ZERO)
    return Vector3.ZERO

# ---- the diff (D-82 — the diff is the save) --------------------------------

func _diff_of(area_id: String) -> Dictionary:
    if not diffs.has(area_id):
        diffs[area_id] = {"killed": [], "looted": {}, "moved": {},
                          "triggered_once": [], "doors": {}, "reaction_fired": []}
    # older-save backfill: a restored diff predating D-87 reactions gets
    # the empty list (no fired reactions to replay)
    if not diffs[area_id].has("reaction_fired"):
        diffs[area_id]["reaction_fired"] = []
    return diffs[area_id]

func record_kill(sim, actor_id: String) -> void:
    var d := _diff_of(current_area)
    if not d["killed"].has(actor_id):
        d["killed"].append(actor_id)
    # AC-8.8 (Ch8 §10): the creature despawns into a CORPSE CONTAINER —
    # same records and rules as any container (Ch7 §11), stream-disciplined
    # on the creature (stream(creature, "loot")), one draw on first open,
    # persisted as looted. The corpse declares ONLY for creatures with a
    # drops table (a table-less corpse is a non-interactable body; Ch8
    # never spawns empty husks that read as lootable). Corpses carry the
    # sim's CreatureData, not the instance list — a dynamically spawned
    # hostile (reinforcements, ambushes) leaves its body too.
    _declare_corpse(sim, actor_id)

func _declare_corpse(sim, actor_id: String) -> void:
    # the corpse placeable + container, at the death position; idempotent
    # (a re-recorded kill redeclares nothing — killed[] guard above)
    var victim = null
    for a in sim.actors:
        if String(a.id) == actor_id:
            victim = a
            break
    if victim == null:
        return
    var creature: Variant = sim.db.resolve(victim.creature_id) if victim.creature_id != StringName("") else null
    if creature == null or not (creature is CreatureData):
        return
    var drops: Array = creature.drops
    if drops.is_empty():
        return                     # no table, no corpse container
    var corpse_id := "corpse." + String(actor_id)
    var table: Array = []
    for dr in drops:
        table.append({"item": String(dr.get("item", "")),
                      "weight": int(dr.get("weight", 0)),
                      "count": int(dr.get("count", 1))})
    if ws_services == null:
        return
    var interaction = ws_services.interaction
    var inventory = ws_services.inventory
    if interaction == null or inventory == null:
        return
    interaction.declare({"id": corpse_id, "kind": "CONTAINER",
        "prompt_key": "prompt_search", "position": victim.position,
        "corpse_of": String(actor_id)})
    # the loot table draws from stream(creature_id, "loot") — the CONTAINER
    # id must carry the creature's stream: declare with the corpse id AND
    # re-key the stream by declaring under the creature's loot stream. The
    # inventory's drawf(corpse_id, "loot") uses the container id, so the
    # corpse id itself embeds the creature id (corpse.<actor>) — replay-
    # stable because actor ids are stable per area.
    inventory.declare_container(corpse_id, {"table": table})

func record_loot(sim, container_id: String) -> void:
    _diff_of(current_area)["looted"][container_id] = true

func record_move(sim, actor_id: String, position: Vector3) -> void:
    _diff_of(current_area)["moved"][actor_id] = position

func record_door(sim, door_id: String, unlocked: bool) -> void:
    _diff_of(current_area)["doors"][door_id] = unlocked

# ---- triggers (D-81: world-side watches over volume events) -----------------

func volume_event(sim, ws, event_name: String, leader_position: Vector3, cm) -> Array:
    # ENTER/EXIT/HEARTBEAT (§5): fire triggers whose volume contains the
    # position AND whose conditions hold; once-triggers consume into the diff.
    var evs: Array = []
    if not TRIGGER_EVENTS.has(event_name):
        return evs
    var ids: Array = active_triggers.keys()
    ids.sort()
    for tid in ids:
        var trig: Dictionary = active_triggers[tid]
        if not trig.get("events", ["ENTER"]).has(event_name):
            continue
        var d := _diff_of(current_area)
        if d["triggered_once"].has(tid):
            continue
        if not _volume_contains(trig.get("volume", {}), leader_position):
            continue
        if not _condition_holds(trig.get("when", {}), cm):
            continue
        # fire: the effect vocabulary is the watch grammar verbatim + routing
        # (force_combat, start_dialogue, start_cutscene — no second system)
        sim.events_emit("trigger_fired", {"trigger": tid, "event": event_name})
        evs.append_array(sim._last_events())
        _apply_effects(sim, ws, trig.get("effects", []), evs)
        if bool(trig.get("once", false)):
            d["triggered_once"].append(tid)
    return evs

func _volume_contains(volume: Dictionary, p: Vector3) -> bool:
    var center: Vector3 = volume.get("center", Vector3.ZERO)
    var half: Vector3 = volume.get("half_extents", Vector3(1, 1, 1))
    return absf(p.x - center.x) <= half.x and absf(p.z - center.z) <= half.z

func _condition_holds(when: Dictionary, cm) -> bool:
    # the SAME condition language as watches (Ch5 §7): choice/flag/counter_gte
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
    if when.has("counter_gte"):
        var g: Dictionary = when["counter_gte"]
        if int(cm.get_value(StringName(String(g.get("scope", "global"))),
                StringName(String(g.get("id", ""))), 0)) < int(g.get("value", 1)):
            return false
    return true

func _apply_effects(sim, ws, effects: Array, evs: Array) -> void:
    for e in effects:
        if e.has("force_combat"):
            # the authored ambush: dialog_ended{INTERRUPTED} first if talking,
            # cutscene_ended{INTERRUPTED} first if a cutscene plays (D-109 —
            # the only thing that can break one), then combat entry reason
            # SCRIPT (D-67's exact shape)
            if sim.dialogue_active:
                sim.dialogue_bridge().force_combat_interrupt(sim)
            elif sim.state == "CUTSCENE" and ws != null and ws.cutscenes != null and ws.cutscenes.playing:
                ws.cutscenes.interrupt(sim)
            sim.director.enter_combat(SimDefs.CombatReason.SCRIPT, sim.tick_index)
            sim.state = "COMBAT"
            sim.frozen = false
            sim.dialogue_active = false
            sim.events_emit("combat_started", {"reason": "SCRIPT"})
            evs.append_array(sim._last_events())
        elif e.has("start_dialogue"):
            var d: Dictionary = e["start_dialogue"]
            evs.append_array(ws.route(sim, {"kind": "start_dialogue",
                "convo": d.get("convo", {}), "npc": String(d.get("npc", ""))}))
        elif e.has("start_cutscene"):
            var d: Dictionary = e["start_cutscene"]
            sim.events_emit("start_cutscene_requested", {"cutscene": String(d.get("id", ""))})
            evs.append_array(sim._last_events())
        elif e.has("grant_item"):
            var d: Dictionary = e["grant_item"]
            evs.append_array(ws.inventory.acquire("party", String(d.get("item", "")),
                int(d.get("count", 1)), "WATCH", sim))
        elif e.has("journal_set"):
            var d: Dictionary = e["journal_set"]
            sim.events_emit("journal_updated", {"quest": String(d.get("quest", "")),
                "entry": int(d.get("entry", 0))})
            evs.append_array(sim._last_events())
        elif e.has("flag_set"):
            var d: Dictionary = e["flag_set"]
            # through the injected store (Phase 7: no bare autoload refs)
            if sim.choice_memory != null:
                sim.choice_memory.set_flag(StringName(String(d.get("scope", "global"))),
                    StringName(String(d.get("id", ""))), bool(d.get("value", true)))
        elif e.has("xp_award"):
            var d: Dictionary = e["xp_award"]
            # through the pipeline (D-27): captain full + companions 80%
            sim.award_party_xp(int(d.get("amount", 0)), "TRIGGER")
            evs.append_array(sim._last_events())

# ---- activation (D-83: idle heartbeats vs active BT) -------------------------

func heartbeat_sweep(sim) -> Array:
    # idle creatures: heartbeat-only (patrol waypoints, idle barks) at a
    # data-authored cadence, on SIM TIME (never wall-clock). Active creatures
    # are the phase-4 BT's business — this pass never touches threat/combat.
    var evs: Array = []
    var area: Dictionary = areas.get(current_area, {})
    for inst in area.get("instances", []):
        if String(inst.get("kind", "")) != "CREATURE":
            continue
        var iid := String(inst.get("id", ""))
        var d := _diff_of(current_area)
        if d["killed"].has(iid):
            continue
        var cadence: int = int(inst.get("heartbeat_cadence", 3))
        if cadence <= 0 or sim.tick_index % cadence != 0:
            continue
        var route: Array = inst.get("patrol", [])
        if not route.is_empty():
            var wp: Vector3 = route[sim.tick_index / cadence % route.size()]
            for a in sim.actors:
                if String(a.id) == iid and a.faction != &"party":
                    a.position = wp
                    record_move(sim, iid, wp)
        sim.events_emit("creature_heartbeat", {"creature": iid, "tick": sim.tick_index})
    evs.append_array(sim._last_events())
    return evs


# ---- NPC reactions (D-87: consequences with a face) ----------------------------

var reaction_rules: Array = []            # {id, npc, when, effects, once}
var _bark_last_tick: Dictionary = {}      # npc -> tick of last bark (FB-DLG-06 cooldown)

func register_reactions(rules: Array) -> void:
    # content registers its reaction rules (the trigger grammar pointed at
    # NPCs: ChoiceMemory conditions + events, effects in the watch vocab)
    for r in rules:
        reaction_rules.append(r.duplicate(true))

func reaction_sweep(sim, cm) -> Array:
    # evaluated on the world pass: a rule whose ChoiceMemory condition holds
    # and whose NPC is present fires ONCE (once-rules persist in the diff's
    # reaction_fired; always-on rules re-evaluate but their bark draws stay
    # under the FB-DLG-06 cooldown). Bark variants draw from
    # stream(npc, "bark") — seeded, never global RNG.
    var evs: Array = []
    var d := _diff_of(current_area)
    for rule in reaction_rules:
        var rid := String(rule.get("id", ""))
        var npc := String(rule.get("npc", ""))
        if rid != "" and d["reaction_fired"].has(rid):
            continue                       # once-rules stay consumed (§6)
        if not _npc_present(npc):
            continue
        if not _condition_holds(rule.get("when", {}), cm):
            continue
        # fire: effects in the watch vocabulary + the bark (if any)
        var fired_evs: Array = []
        _apply_effects(sim, ws_services, rule.get("effects", []), fired_evs)
        if rule.has("bark"):
            var now: int = sim.tick_index
            var last: int = int(_bark_last_tick.get(npc, -1000))
            if now - last >= BARK_COOLDOWN_TICKS:
                _bark_last_tick[npc] = now
                var variants: Array = rule["bark"].get("variants", [])
                if not variants.is_empty():
                    var pick: int = sim.rng.drawi_range(npc, "bark", 0, variants.size() - 1)
                    sim.events_emit("npc_barked", {"npc": npc,
                        "bark_key": String(variants[pick])})
            else:
                # cooldown suppressed — the reaction still fired (effects
                # landed); only the bark is throttled
                sim.events_emit("bark_suppressed", {"npc": npc, "cooldown": true})
        if rid != "" and bool(rule.get("once", true)) and not d["reaction_fired"].has(rid):
            d["reaction_fired"].append(rid)
        sim.events_emit("reaction_fired", {"npc": npc, "rule": rid})
    evs.append_array(sim._last_events())
    return evs

func _npc_present(npc_id: String) -> bool:
    # NPCs are interaction objects of kind NPC in the current area (plus
    # the world service's own declared set)
    if ws_services == null or ws_services.interaction == null:
        return false
    var svc = ws_services.interaction
    if svc.has_method("declared_objects"):
        for obj in svc.declared_objects():
            if String(obj.get("id", "")) == npc_id and String(obj.get("kind", "")) == "NPC":
                return true
    return false

const BARK_COOLDOWN_TICKS := 2      # FB-DLG-06 wall-clock cooldown's sim-time proxy

# ---- serialization (Ch13 carries; this defines Ch8's fields) ------------------

func dump() -> Dictionary:
    return {"current_area": current_area,
            "diffs": diffs.duplicate(true),
            "loaded_enter_done": loaded_enter_done.duplicate(true)}

func restore(state: Dictionary, sim, ws) -> void:
    # the enter-skip: restored areas NEVER re-run enter logic (§4's guard)
    current_area = String(state.get("current_area", ""))
    diffs = state.get("diffs", {}).duplicate(true)
    loaded_enter_done = state.get("loaded_enter_done", {}).duplicate(true)
    _entered_this_load = false
    _clear_scene(sim)
    if areas.has(current_area):
        _spawn_instances(sim, ws, current_area, _diff_of(current_area))
