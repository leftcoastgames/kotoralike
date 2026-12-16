# ability.gd — AbilityData class seed (spec Chapter 1 §5, Chapter 3 §5)
# Game-repo home: src/data/ability.gd — this copy is the spec's schema demonstration.
# Every field is specified in specs/03-progression-and-trees.md §5; comments cite the rule.
class_name AbilityData
extends Resource

enum Type { BASIC, BATTERY, WEAPONSKILL }   # D-24 trichotomy

@export var id: StringName
@export var name_key: StringName            # TLK discipline: text lives outside data
@export var type: Type
@export var tags: Array[StringName] = []    # melee / ranged / tech / mental — drive pair defaults (Ch.2 §4.3)
@export var is_weapon_attack: bool = false  # if true and no explicit pairs: inherit the equipped weapon's
@export var attack_stats: Array[StringName] = []   # choose-best pair (D-34 rev 2); empty = tag defaults
@export var defense_stats: Array[StringName] = []  # choose-best pair; empty = [PHYSICAL, SPATIAL] or weapon's
@export var mods: int = 0                   # +MOS on this ability's own rolls (uncapped, D-36 rev 2)
@export var damage: DamageProfile           # null for pure utility (taunt, heal, buff)
@export var effects: Array[EffectData] = [] # grant_action / mod_threat / set_threat / apply_status / heal / revive
@export var arming_triggers: Array[ArmingTrigger] = []  # weaponskills only (D-25), OR-combined
@export var starts_armed: bool = false      # one-free-use designs; granted via starting abilities (D-54), never tree-shape-required (D-49 rev 2)
@export var telegraphed: bool = false       # forces telegraph_started (Ch.2 §9)
@export var recommended_for: Array[StringName] = []  # companion signature marking (Ch.3 §3)
