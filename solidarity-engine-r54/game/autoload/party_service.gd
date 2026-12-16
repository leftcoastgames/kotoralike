# party_service.gd — autoload stub (Ch4 §2; D-28/D-60)
# Membership state only — no combat logic, no AI. Active party ceiling 3
# (FB-CBT-10), roster Captain + 4 companions (companion_roster.json seed),
# one leader (D-57), bench with XP share 0.8 (FB-PROG-03). Mutations emit
# party_changed and persist in saves (Ch13 §4). Phase 1 implements.
extends Node

var active: Array = []   # actor ids, length <= 3
var bench: Array = []
var leader: StringName = &""
