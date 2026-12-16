# arming_trigger.gd — ArmingTrigger class seed (spec Chapter 1 §5.2, D-25)
# Triggers are data on weaponskills: event + optional predicate, OR-combined.
# The event vocabulary is the Chapter 1 §8 event catalog's resolution subset:
#   SELF_MISS, SELF_CRIT, SELF_MOS_GE (threshold), SELF_KILL,
#   ALLY_MISS, ALLY_DOWNED, COMBAT_START, ROUND_START ...
# A trigger firing while already ARMED is a no-op (Ch.1 §5.2).
class_name ArmingTrigger
extends Resource

enum Event { SELF_MISS, SELF_CRIT, SELF_MOS_GE, SELF_KILL, ALLY_MISS, ALLY_DOWNED, COMBAT_START, ROUND_START }

@export var event: Event
@export var threshold: int = 0   # SELF_MOS_GE predicate (e.g. 4 = "a cut deep enough to matter")
