# effect_data.gd — EffectData class seed (spec Chapter 3 §7; threat effects: Chapter 2 §6)
# grant_action is the ONLY extra-action source in the game (D-38 rev 2, D-50),
# rate-limited to once per source ability per round (FB-CBT-29) — loop-proof by construction.
class_name EffectData
extends Resource

enum Kind { GRANT_ACTION, MOD_THREAT, SET_THREAT, APPLY_STATUS, HEAL, REVIVE }
enum Window { THIS_ROUND, NEXT_ARBITRATION }

@export var kind: Kind
# grant_action (D-50):
@export var count: int = 1
@export var action: StringName = &"BASIC"   # "BASIC" or an ability id
@export var window: Window = Window.THIS_ROUND
@export var trigger: ArmingTrigger          # null = IMMEDIATE; else the D-25 predicate vocabulary (e.g. SELF_KILL)
# mod_threat / set_threat (Ch.2 §6):
@export var threat_amount: float = 0.0
# apply_status / heal / revive:
@export var status_id: StringName = &""
@export var amount: int = 0
