# creature_data.gd — CreatureData schema seed (spec Chapter 8 §8; D-84)
# Game-repo home: src/data/creature_data.gd. The UTC analog as a typed
# Resource. Enemies run the SAME machinery as companions (LimboAI BTs on the
# Chapter 4 §6 stack, D-59); only the trees differ. Faction is NOT here —
# it is a spawn_flags tag on the area instance list (one statblock, many
# dispositions).
class_name CreatureData
extends Resource

@export var id: StringName
@export var name_key: StringName            # TLK discipline (D-63)

@export var stats: Dictionary = {}          # the 8 intelligences, D-33 d20-like scale — authored, not point-bought
@export var vp: int = 0                     # from data (D-43 enemy side — no player formula)

@export var weapon: StringName              # item id — natural-weapon WeaponData for unarmed (Ch.7 §4);
                                             # equipped items ride the same slot model
@export var bt_tree: StringName             # LimboAI tree ref — content trees on the companion machinery (D-59)
@export var battery: bool = true            # per-actor battery (D-17); boss batteries telegraph (D-16)

@export var threat_params: Dictionary = {}  # overrides for the Ch.2 §6 table (proximity weight, decay)
@export var drops: Array[Dictionary] = []   # loot table — Ch.7 §11 container rules; stream(creature, "loot")
@export var xp_bounty: int = 0              # feeds Ch.3 §2 xp_gained; the D-27 curve applies unchanged

@export var perception: Dictionary = {}     # sight radius/cone, hearing radius — the Ch.2 §2 phase-3 parameters

# Two tick regimes (D-83): idle creatures run heartbeat-only cadence (a
# data-authored multiple of the base tick, scheduled on sim time); perception
# or force_combat promotes to full participation.
