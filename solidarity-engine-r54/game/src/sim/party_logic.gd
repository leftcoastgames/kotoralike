# party_logic.gd — Ch4 §2/§3/§9 headless (membership, leader, swap, handoff)
# PartyService owns membership state and nothing else. Phase 1 implements the
# sim-side logic; the autoload wires UI in Phase 3.
class_name PartyLogic
extends RefCounted

static func set_leader(sim: Sim, new_leader: StringName) -> bool:
    # D-57: exactly one leader; switch disallowed onto a downed member.
    var target := _find(sim, new_leader)
    if target == null or target.downed or target.dead:
        return false
    var old := current_leader(sim)
    for a in sim.actors:
        a.is_leader_flag = (a.id == new_leader)
    if old != null:
        sim.events_emit("leader_switched", {"from": String(old.id), "to": String(new_leader), "auto": false})
    return true

static func current_leader(sim: Sim) -> SimActor:
    for a in sim.actors:
        if a.is_party() and a.is_leader_flag:
            return a
    return null

static func downed_handoff(sim: Sim) -> void:
    # Ch4 §3: leader enters DOWNED -> auto-switch to living member with highest
    # current VP, tiebreak party order; emits leader_switched{auto:true}.
    var leader := current_leader(sim)
    if leader == null or not leader.downed:
        return
    var best: SimActor = null
    for a in sim.actors:
        if a.is_party() and not a.downed and not a.dead:
            if best == null or a.vp > best.vp:
                best = a
    if best != null:
        leader.is_leader_flag = false
        best.is_leader_flag = true
        sim.events_emit("leader_switched",
                        {"from": String(leader.id), "to": String(best.id), "auto": true})

static func swap(sim: Sim, out_id: StringName, in_id: StringName) -> bool:
    # Ch4 §9: out-of-combat only (IN_COMBAT reject); benching clears the queue;
    # armed states, cooldowns, and battery PERSIST.
    if sim.director.in_combat:
        return false   # caller emits intent_rejected{IN_COMBAT}
    var out_a := _find(sim, out_id)
    if out_a == null:
        return false
    out_a.queue.clear_all()
    sim.events_emit("party_changed",
                    {"active": sim.party_ids(), "bench": [], "swapped_out": String(out_id),
                     "swapped_in": String(in_id), "reason": "SWAP"})
    return true

static func _find(sim: Sim, id: StringName) -> SimActor:
    for a in sim.actors:
        if a.id == id:
            return a
    return null

# ---- D-54: companion join (Ch3 §5 / Ch4 handoff) -------------------------------

static func companion_join(sim: Sim, companion_id: StringName) -> SimActor:
    # builds the companion from the roster seed (examples/party/
    # companion_roster.json) and grants its starting_abilities wholesale —
    # OUTSIDE the pick economy (no pick_spent events; idempotent on
    # save/load because the learned set round-trips). Returns the actor, or
    # null when the roster has no such companion.
    var roster_path := "res://../examples/party/companion_roster.json"
    if not FileAccess.file_exists(roster_path):
        return null
    var doc: Dictionary = JSON.parse_string(FileAccess.open(roster_path, FileAccess.READ).get_as_text())
    if not doc.has("roster"):
        return null
    var entry: Dictionary = {}
    for r in doc["roster"]:
        if StringName(String(r.get("id", ""))) == companion_id:
            entry = r
            break
    if entry.is_empty():
        return null
    var actor := SimActor.new()
    actor.id = companion_id
    actor.faction = &"party"
    var stats: Dictionary = {}
    for k in entry.get("stats", {}):
        stats[String(k)] = int(entry["stats"][k])
    actor.stats = stats
    if entry.has("weapon"):
        actor.weapon_id = StringName(String(entry["weapon"]))
    actor.init_vitality()
    # stat preference order for D-56 auto-level (creature-data preference):
    # the roster entry's stat_pref if present, else theme order
    for sp in entry.get("stat_pref", []):
        actor.stat_preference.append(StringName(String(sp)))
    sim.add_actor(actor)
    # the D-54 grant — the identity kit arrives wholesale
    var ids: Array = []
    for sa in entry.get("starting_abilities", []):
        ids.append(String(sa))
    if not ids.is_empty():
        Progression.grant_starting_abilities(sim, actor, ids)
    return actor
