# bt_follow_leader.gd — companion BT task seed (spec Chapter 4 §8; FB-MOV-05/09/10/11)
# Game-repo home: src/sim/party_ai/bt_follow_leader.gd. Out-of-combat trail
# formation: lateral offsets ±1.2 m, rubber-band teleport at 12 m, stuck
# window 3 ticks. Combat suspends following (§8); solo mode pins (§4).
# R21 re-derivation (2026-11-23): the r20 export lacked this file; authored from the owning chapter.
class_name BTFollowLeader
extends BTTask

func _tick(blackboard: BTBlackboard) -> int:
    if blackboard.get_value("in_combat") or blackboard.get_value("solo_mode"):
        return FAILURE      # following is suspended in combat; solo pins
    var leader_pos: Vector3 = blackboard.get_value("leader_position")
    var my_anchor: Vector3 = blackboard.get_value("trail_anchor")
    if leader_pos.distance_to(my_anchor) > 12.0:   # FB-MOV-09 rubber band
        blackboard.set_value("movement_claim", leader_pos - blackboard.get_value("formation_offset"))
        return SUCCESS
    return FAILURE
