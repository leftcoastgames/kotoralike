# bt_policy_action.gd — a LimboAI custom action leaf for the companion
# policy tree (D-03 rev 2's port). One task class, parameterized by the
# CompanionBT leg it delegates to — the tree is the DRIVER; the legs stay
# the proven determinism surface (E-162: identical claims, byte-identical
# event stream). The leg is a no-op unless the blackboard carries the
# policy context (actor / director / db / policy).
extends BTAction

## The CompanionBT method to call: "_support_leg", "_ranged_leg", ...
@export var leg_method: StringName

func _tick(_delta: float) -> int:
	var policy = blackboard.get_var("policy")
	var actor = blackboard.get_var("actor")
	var director = blackboard.get_var("director")
	if policy == null or actor == null or director == null:
		return FAILURE
	var claim: Variant = policy.call(StringName(String(leg_method)), actor, director, blackboard.get_var("db"))
	if claim == null:
		return FAILURE
	blackboard.set_var("claim", claim)
	return SUCCESS
