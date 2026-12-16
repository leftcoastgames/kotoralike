# replay_runner.gd — the golden replay machinery (Ch1 §6; Ch13 §6 braid)
# Records (run_seed, world description, ordered intent stream) and replays it
# through a fresh Sim: same seed + same intents => byte-identical event stream.
# This is the master determinism test, the balance-harness driver (Ch2 §12),
# and the save fork-test's backbone (Ch13 §6: save at T, replay to T, both
# event streams must be byte-identical).
class_name ReplayRunner
extends RefCounted

# ---- recording side ----------------------------------------------------------
static func record(sim: Sim, intents_by_tick: Dictionary) -> Dictionary:
    # intents_by_tick: tick# -> [ {actor, ability, target, source} ]
    return {
        "run_seed": sim.run_seed,
        "actor_count": sim.actors.size(),
        "intents": _scrub_intents(intents_by_tick),
        "final_hash": sim.event_log_hash(),
    }

static func _scrub_intents(d: Dictionary) -> Dictionary:
    var out: Dictionary = {}
    for k in d:
        var arr: Array = []
        for i in d[k]:
            var e: Dictionary = i.duplicate()
            e.erase("ability_data")   # runtime refs don't serialize
            arr.append(e)
        out[k] = arr
    return out

# ---- replay side --------------------------------------------------------------
static func replay(fixture: Dictionary, build_sim: Callable) -> Dictionary:
    # build_sim(seed) -> Sim configured with actors (the test/world provides).
    var sim: Sim = build_sim.call(fixture["run_seed"])
    var bt := CompanionBT.new()
    for tick_no in range(1, 10000):
        var intents: Array = []
        var tk := str(tick_no)
        if fixture["intents"].has(tk):
            for i in fixture["intents"][tk]:
                var e: Dictionary = (i as Dictionary).duplicate()
                e["ability_data"] = sim.db.resolve(StringName(String(i["ability"])))
                intents.append(e)
        sim.tick(intents, bt)
        if _done(sim):
            break
    return {"hash": sim.event_log_hash(), "sim": sim, "ticks": sim.tick_index}

static func _done(sim: Sim) -> bool:
    var hostile_alive := false
    var party_alive := false
    for a in sim.actors:
        if a.is_party() and not a.dead and not a.downed:
            party_alive = true
        if not a.is_party() and not a.dead:
            hostile_alive = true
    return (not hostile_alive) or (not party_alive)
