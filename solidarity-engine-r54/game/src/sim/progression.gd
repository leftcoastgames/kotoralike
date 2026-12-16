# progression.gd — Ch3 §2-§3 headless (XP curve, pending picks, point-buy)
# Level-up is PENDING state, not instant mutation; picks wait as pending until
# spend_pick intents (Ch9's UI is later; the intent surface exists now).
class_name Progression
extends RefCounted

static func award_xp(sim: Sim, actor: SimActor, amount: int, source: String) -> void:
    # Captain earns full; every companion (active or benched) floor(0.8×) —
    # the caller loops companions; this is the per-actor award.
    if amount <= 0:
        return
    actor.xp += amount
    sim.events_emit("xp_gained", {"actor": String(actor.id), "amount": amount, "source": source})
    while actor.level < RulesMath.LEVEL_CAP and actor.xp >= RulesMath.xp_cumulative(actor.level + 1):
        actor.level += 1
        actor.pending_picks.append({"level": actor.level, "kind": "ability"})
        if RulesMath.STAT_GROWTH_LEVELS.has(actor.level):
            actor.pending_picks.append({"level": actor.level, "kind": "stat"})
        sim.events_emit("level_up", {"actor": String(actor.id), "level": actor.level,
                                     "picks_pending": actor.pending_picks.size()})
        # VP max recomputes immediately; NO free heal (Ch3 §2)
        if actor.creature_id == StringName(""):
            actor.max_vp = RulesMath.max_vp(actor.level, actor.effective(&"PHYSICAL"))
        # D-56 rev 2: an opted-in companion auto-spends the fresh picks now
        # (events tagged AUTO_LEVEL; the Captain never auto-levels)
        if not actor.is_leader_flag and sim.is_auto_level(String(actor.id)):
            auto_level_spend(sim, actor, sim.db)

static func spend_stat_pick(sim: Sim, actor: SimActor, stat: StringName, source: String = "PLAYER") -> bool:
    # spend_pick intents only (AC-3.13); stat picks at levels 4/8/12/16/20.
    for i in range(actor.pending_picks.size()):
        var p: Dictionary = actor.pending_picks[i]
        if p["kind"] == "stat":
            actor.pending_picks.remove_at(i)
            var from := actor.effective(stat)
            actor.stats[String(stat)] = from + 1
            actor.spent_stat_points.append("%s@%d" % [String(stat), actor.level])
            # derived numbers recompute immediately (Ch3 §2) — no free heal:
            # max grows, current VP unchanged
            actor.max_vp = RulesMath.max_vp(actor.level, actor.effective(&"PHYSICAL"))
            sim.events_emit("stat_raised", {"actor": String(actor.id), "stat": String(stat),
                                            "from": from, "to": from + 1, "source": source})
            return true
    return false

static func spend_ability_pick(sim: Sim, actor: SimActor, ability_id: StringName, source: String = "PLAYER") -> bool:
    # Phase 9 (Ch3 §4/§6): a pick must pass its node's row gate — D-48's
    # "any tree whose gates pass". GATE_FAIL refuses the pick (the pending
    # pick stays); no gate (tier 0, or an ability off every tree) is open.
    var node_gate: Variant = _find_gate(ability_id)
    if node_gate != null and not node_gate["tree"].gates_satisfied(node_gate["node"], actor):
        sim.events_emit("pick_refused", {"actor": String(actor.id),
            "ability": String(ability_id), "reason": "GATE_FAIL", "source": source})
        return false
    for i in range(actor.pending_picks.size()):
        var p: Dictionary = actor.pending_picks[i]
        if p["kind"] == "ability":
            actor.pending_picks.remove_at(i)
            actor.learned.append(ability_id)
            sim.events_emit("spend_pick", {"actor": String(actor.id),
                                           "ability": String(ability_id), "source": source})
            sim.events_emit("ability_learned", {"actor": String(actor.id),
                                                "ability": String(ability_id)})
            return true
    return false

static func _find_gate(ability_id: StringName) -> Variant:
    # the {tree, node} hosting this ability, or null when off every tree
    var homes: Array = TreeData.by_ability(ability_id)
    if homes.is_empty():
        return null
    return homes[0]

static func grant_starting_abilities(sim: Sim, actor: SimActor, ids: Array) -> void:
    # D-54: chargen/companion-join grants, OUTSIDE the pick economy — no
    # pick_spent, no cost; idempotent on save/load (already-learned ids skip)
    for raw in ids:
        var aid := StringName(String(raw))
        if actor.learned.has(aid):
            continue
        actor.learned.append(aid)
        sim.events_emit("ability_learned", {"actor": String(actor.id),
                                            "ability": String(aid), "source": "STARTING"})

static func auto_level_spend(sim: Sim, actor: SimActor, db: DataDB) -> void:
    # D-56 rev 2: pending picks auto-spent along recommended_for paths
    # (stat points along the creature's preference order), per-companion
    # opt-in, Captain always manual. Every spend emits the normal events
    # tagged source: AUTO_LEVEL. Called at level-up time by the sim when
    # the flag is on.
    if actor.is_leader_flag:
        return                     # the Captain is always manual
    # stat picks first (the preference order: theme stats then the rest)
    var pref: Array = actor.stat_preference if actor.stat_preference.size() > 0 else [
        &"PHYSICAL", &"SPATIAL", &"LOGICAL", &"NATURAL", &"INTRAPERSONAL", &"INTERPERSONAL", &"MUSICAL", &"LINGUISTIC"]
    while actor.pending_picks.any(func(p): return p["kind"] == "stat"):
        var spent := false
        for stat in pref:
            if spend_stat_pick(sim, actor, StringName(String(stat)), "AUTO_LEVEL"):
                spent = true
                break
        if not spent:
            break
    # ability picks: the first recommended_for-marked ability whose gate
    # passes, else the first open-tier ability in the actor's signature tree
    while actor.pending_picks.any(func(p): return p["kind"] == "ability"):
        var picked: StringName = StringName("")
        for aid in actor.learned.duplicate():
            pass
        for cand in _recommended_candidates(actor, db):
            if spend_ability_pick(sim, actor, StringName(String(cand)), "AUTO_LEVEL"):
                picked = StringName(String(cand))
                break
        if picked == StringName(""):
            break                  # nothing eligible — the pick stays pending

static func _recommended_candidates(actor: SimActor, db: DataDB) -> Array:
    # recommended_for-marked abilities the actor doesn't hold yet, in tree
    # + tier order (stable); off-tree candidates ride last
    var out: Array = []
    for tree in TreeData.all_trees():
        for n in tree.nodes:
            var aid := StringName(String(n.get("ability", "")))
            if actor.learned.has(aid):
                continue
            var resolved: Variant = db.resolve(aid)
            if resolved == null or not (resolved is AbilityData):
                continue
            var ab: AbilityData = resolved
            if ab.recommended_for.has(StringName(String(actor.id))):
                out.append(String(aid))
    # fallback: this tree's tier-0/1 open nodes (any AbilityData)
    if out.is_empty():
        for tree in TreeData.all_trees():
            for n in tree.nodes:
                if int(n.get("tier", 0)) <= 1:
                    var aid := StringName(String(n.get("ability", "")))
                    if not actor.learned.has(aid) and db.resolve(aid) != null:
                        out.append(String(aid))
    return out
