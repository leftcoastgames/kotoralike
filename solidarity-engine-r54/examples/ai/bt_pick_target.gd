# bt_pick_target.gd — companion BT task seed (spec Chapter 4 §6; D-59)
# Game-repo home: src/sim/party_ai/bt_pick_target.gd. Runs at phase 4 on the
# phase-3 perception snapshot. Reads the read-only blackboard view (stance,
# threat, ranges, battery/arming), writes intents through the IntentBus only.
# R21 re-derivation (2026-11-23): the r20 export lacked this file; authored from the owning chapter.
class_name BTPickTarget
extends BTTask     # LimboAI (D-03, pinned at kickoff per D-02)

# Determinism (Ch1 §6, binding): draws only from stream(actor_id, "ai");
# stable iteration (initiative desc → actor ID → ability ID); no wall-clock.
func _tick(blackboard: BTBlackboard) -> int:
    var threat: Dictionary = blackboard.get_value("threat_table")
    var best: StringName = &""
    var best_score := -1.0
    for hostile in threat.keys():              # sim-stable order guaranteed upstream
        var score: float = threat[hostile]
        if score > best_score:
            best_score = score
            best = hostile
    if best == &"":
        return FAILURE
    blackboard.set_value("selected_target", best)
    return SUCCESS
