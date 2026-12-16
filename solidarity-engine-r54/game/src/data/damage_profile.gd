# damage_profile.gd — DamageProfile class seed (base + type; full schema is Chapter 7)
# Ladder multipliers are engine constants (FB-CBT-13) — profiles never encode them.
class_name DamageProfile
extends Resource

@export var base: int = 0
@export var type: StringName = &"energy"    # damage-type resistances are item/effect data (Ch.2 §5, Ch.7)
