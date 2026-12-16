# bt_claim_empty_slot.gd — companion BT task seed (spec Chapter 4 §6; D-59)
# Game-repo home: src/sim/party_ai/bt_claim_empty_slot.gd. Claims an empty
# action-queue slot with the stance's default intent (Aggressive: basic attack
# the highest-threat target; Ranged: hold the 8 m band; Hold: nothing).
# R21 re-derivation (2026-11-23): the r20 export lacked this file; authored from the owning chapter.
class_name BTClaimEmptySlot
extends BTTask

func _tick(blackboard: BTBlackboard) -> int:
    var queue: Array = blackboard.get_value("queue_slots")
    for i in range(queue.size()):
        if queue[i] == null:
            var stance: int = blackboard.get_value("stance")
            if stance == 2:  # Hold — takes no auto-action (Ch2 §7)
                return FAILURE
            var target: StringName = blackboard.get_value("selected_target")
            if target == &"":
                return FAILURE
            IntentBus.emit(BasicAttackIntent.new(blackboard.get_value("actor_id"), target))
            return SUCCESS
    return FAILURE
