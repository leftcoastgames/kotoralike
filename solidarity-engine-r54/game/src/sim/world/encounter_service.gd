# encounter_service.gd — encounters as data over the instance list (Ch8 §9-§11)
# Placement groups, patrol routes, leash radii (the anti-kiting discipline:
# pursuit ends at radius + reset-to-anchor + heal-to-full out of perception),
# reinforcement waves entering by initiative score at TICK BOUNDARIES (D-37,
# never mid-tick), ambushes (force_combat → entry reason SCRIPT, D-67), and
# the reference ladder's data shape (calibration, not content).
extends RefCounted

var encounters: Dictionary = {}     # encounter_id -> data
var active_waves: Array = []       # pending reinforcement waves
var anchor_positions: Dictionary = {}  # creature_id -> anchor (leash reset point)

func register(enc: Dictionary) -> void:
    # {id, anchor: Vector3, budget: trash|standard|elite|boss, group: [creatures],
    #  patrol: [waypoints], leash: float, waves: [{delay_ticks, creatures}]}
    encounters[String(enc.get("id", ""))] = enc.duplicate(true)

func arm(sim, world, enc_id: String) -> void:
    # arm an encounter's placement group: record anchors (leash discipline)
    var enc: Dictionary = encounters.get(enc_id, {})
    if enc.is_empty():
        return
    for c in enc.get("group", []):
        anchor_positions[String(c.get("id", ""))] = enc.get("anchor", Vector3.ZERO)
    var waves: Array = enc.get("waves", [])
    for w in waves:
        var wave: Dictionary = w.duplicate(true)
        wave["spawn_at_tick"] = sim.tick_index + int(w.get("delay_ticks", 2))
        active_waves.append(wave)

func leash_check(sim, world) -> Array:
    # the leash discipline (§9): pursuit ends at the leash radius — the
    # creature resets to its anchor and heals to full OUT of perception.
    # Runs at tick boundaries (the phase-3 perception sweep's neighbor).
    var evs: Array = []
    var enc_ids: Array = encounters.keys()
    enc_ids.sort()
    for eid in enc_ids:
        var enc: Dictionary = encounters[eid]
        var leash: float = float(enc.get("leash", 0.0))
        if leash <= 0.0:
            continue
        var anchor: Vector3 = enc.get("anchor", Vector3.ZERO)
        var leader = _leader(sim)
        if leader == null:
            continue
        var leader_out_of_perception: bool = leader.position.distance_to(anchor) > 12.0
        for c in enc.get("group", []):
            var cid := String(c.get("id", ""))
            for a in sim.actors:
                if String(a.id) == cid and a.faction == &"hostile":
                    if a.position.distance_to(anchor) > leash:
                        # reset + heal to full (out of perception = out of mind)
                        a.position = anchor
                        a.vp = a.max_vp
                        world.record_move(sim, cid, anchor)
                        sim.events_emit("creature_leashed", {"creature": cid,
                            "reset_to": anchor})
                        evs.append_array(sim._last_events())
    return evs

func wave_check(sim, world) -> Array:
    # reinforcement waves enter by initiative score at tick boundaries
    # (D-37): a wave due this tick spawns its creatures and joins combat by
    # initiative — never mid-tick.
    var evs: Array = []
    if active_waves.is_empty():
        return evs
    var due: Array = []
    for w in active_waves:
        if int(w.get("spawn_at_tick", -1)) <= sim.tick_index:
            due.append(w)
    for w in due:
        active_waves.erase(w)
        for c in w.get("creatures", []):
            var cid := String(c.get("id", ""))
            if sim.director.in_combat:
                # joins by initiative (D-37): spawn then roll+slot via the
                # director's reinforcement_join — nobody re-rolls, tick-boundary only
                var spawned: SimActor = world._spawn_creature(sim, StringName(String(c.get("ref_id", ""))),
                    StringName(cid), c.get("position", Vector3.ZERO), &"hostile")
                sim.director.reinforcement_join(spawned, sim.tick_index)
            else:
                world._spawn_creature(sim, StringName(String(c.get("ref_id", ""))),
                    StringName(cid), c.get("position", Vector3.ZERO), &"hostile")
        sim.events_emit("reinforcements_arrived", {"count": w.get("creatures", []).size()})
        evs.append_array(sim._last_events())
    return evs

func _leader(sim) -> SimActor:
    for a in sim.actors:
        if a.is_party() and a.is_leader_flag and not a.dead and not a.downed:
            return a
    return null

func dump() -> Dictionary:
    return {"active_waves": active_waves.duplicate(true),
            "anchors": anchor_positions.duplicate(true)}

func restore(state: Dictionary) -> void:
    active_waves = state.get("active_waves", []).duplicate(true)
    anchor_positions = state.get("anchors", {}).duplicate(true)
