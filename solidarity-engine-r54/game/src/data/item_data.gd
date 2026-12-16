# item_data.gd — ItemData base schema seed (spec Chapter 7 §3; D-73, D-75 rev 2)
# Game-repo home: src/data/item_data.gd. Items are data, not programs: no
# scripts, and the ONLY per-instance state is the affixed-upgrade list
# (D-78 rev 2) — an inventory record is {item_id, count, upgrades:[ids]}.
# No currency/value/cost field exists anywhere (D-76 rev 2 — moneyless).
class_name ItemData
extends Resource

@export var id: StringName
@export var name_key: StringName            # TLK discipline (D-63): text never sits in data files
@export var desc_key: StringName
@export var flavor_key: StringName
@export var tags: Array[StringName] = []    # ability weapon-requirements, material: parts|chemicals, container legality
@export var slot_family: StringName         # weapon / armor-head / armor-body / armor-hands / arm / implant / belt (Ch.7 §4)

# Economy fields (D-76/D-78 rev 2):
@export var stack_cap: int = 99             # carry cap per item id — printer refuses at cap; balanced by item power (O-08)
@export var upgradable: bool = false        # upgrade bench accepts this item or rejects NOT_UPGRADABLE
@export var upgrade_slots: int = 0          # how many upgradables may affix

# Gear power vocabulary (D-75 rev 2) — items add NO +MOS (only abilities do, D-36 rev 3).
# Effective stats are COMBAT-RESOLUTION ONLY: the sheet, dialogue gates (D-65),
# and world checks read bought stats. Identity stays bought; gear shifts odds.
@export var stat_bonuses: Array[Dictionary] = []    # {stat, amount, scope: ATTACK|DEFENSE} — add to effective values; different items stack additively
@export var stat_overrides: Array[Dictionary] = []  # {stat, value} — flat defensive score used instead of a bonus; best of {base+bonuses, each override}
@export var granted_abilities: Array[StringName] = []  # while equipped the character HAS the ability (hotbar/queue like a learned pick; D-24 type/cost)
@export var reaction_triggers: Array[Dictionary] = []  # {event, predicate, effect} — auto-fire in combat, D-25 grammar; never player-invoked

# Two-weapon rule (D-74 rev 2): with both weapon slots filled, the attack
# selector rolls the BETTER-ODDS weapon (exact contest odds, tie → right slot);
# weapon defensive contributions take the better of the two, never summed.
#
# Family subclasses (Ch.7 §3): WeaponData (attack/defense pairs, damage,
# accuracy — examples/items/weapon_data.gd) · ArmorData (wears this base
# vocabulary; conventions are §7 guidance) · ConsumableData (MEDICAL |
# FRIENDLY_POWER | MINE | OTHER; heal_profile; queue action at FB-CBT-04)
# · KeyItemData (license_prints — permanent, never consumed; droppable: false)
# · UpgradeData (applies: stat_bonuses/damage/effects — affixes additively,
# D-78 rev 2). Materials are ordinary tagged items (placeholder parts /
# chemicals, O-08); recipes are RecipeData {inputs, output}.
