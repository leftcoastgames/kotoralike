# weapon_data.gd — WeaponData class seed (stat-pair fields are rules-engine, Ch.2 §4.3 / Ch.3 §5;
# the full item schema — slots, equipping, bonuses — is Chapter 7)
class_name WeaponData
extends Resource

@export var id: StringName
@export var name_key: StringName            # flavor text lives in translations (TLK discipline)
@export var tags: Array[StringName] = []    # melee / ranged / thrown
# Choose-best stat pairs (D-34 rev 2). Canon example — the Torchsword:
#   attack PHYSICAL or NATURAL against an enemy's PHYSICAL or SPATIAL.
@export var attack_stats: Array[StringName] = [&"PHYSICAL"]
@export var defense_stats: Array[StringName] = [&"PHYSICAL", &"SPATIAL"]
@export var damage: DamageProfile
@export var accuracy: int = 0               # thrown items: adds to the thrower's contest roll (Ch.2 §8)
