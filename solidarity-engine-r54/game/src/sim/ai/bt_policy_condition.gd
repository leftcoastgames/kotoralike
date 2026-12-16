# bt_policy_condition.gd — a LimboAI custom condition for the companion
# policy tree: delegates to a boolean CompanionBT helper (the policy
# context lives on the blackboard — actor / director / policy).
extends BTCondition

## The CompanionBT helper to call: "check_queue_empty", "check_in_combat", ...
@export var check_method: StringName

func _tick(_delta: float) -> int:
	var policy = blackboard.get_var("policy")
	var actor = blackboard.get_var("actor")
	var director = blackboard.get_var("director")
	if policy == null or actor == null or director == null:
		return FAILURE
	var ok: bool = policy.call(StringName(String(check_method)), actor, director)
	return SUCCESS if ok else FAILURE
