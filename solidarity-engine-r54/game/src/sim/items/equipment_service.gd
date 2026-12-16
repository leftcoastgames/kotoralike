# equipment_service.gd — 9 slots + choose-better + effective stats (Ch7 §4-§6)
# Both weapon slots live — NO active/stowed split, NO swap intent (D-74 rev 2):
# the per-attack selector picks the better-odds weapon. Effective stats are
# combat-resolution only (D-34/D-75 rev 2): the sheet/dialogue gates/world
# checks read bought stats; VP reads bought Physical (D-43) — equipping full
# gear changes derived VP by 0.
extends RefCounted

const SLOTS := ["right_weapon", "left_weapon", "head", "body", "hands",
                "left_arm", "right_arm", "implant", "belt"]
const SLOT_HOOKS := {"right_weapon": "hook_right_weapon", "left_weapon": "hook_left_weapon",
                     "head": "hook_head", "body": "hook_body", "hands": "hook_hands",
                     "left_arm": "hook_left_arm", "right_arm": "hook_right_arm",
                     "implant": "hook_implant", "belt": "hook_belt"}
# family legality (both directions asserted in tests — AC-7.3)
const SLOT_FAMILIES := {"right_weapon": ["weapon"], "left_weapon": ["weapon"],
                        "head": ["armor-head"], "body": ["armor-body"], "hands": ["armor-hands"],
                        "left_arm": ["arm"], "right_arm": ["arm"],
                        "implant": ["implant"], "belt": ["belt"]}

var assignments: Dictionary = {}     # actor_id -> {slot -> item_id}
var inventory                          # the InventoryService (records)
var db: Node

func _init(p_inventory = null, p_db = null) -> void:
    inventory = p_inventory
    db = p_db

func equip(actor_id: String, item_id: String, slot: String, sim) -> Array:
    # Out-of-combat ONLY (D-74): in combat -> IN_COMBAT. Slot legality both
    # directions: family mismatch -> BAD_SLOT.
    if sim.director.in_combat:
        return [sim._stub_event("intent_rejected", {"source": "equip",
            "ability": item_id, "reason": "IN_COMBAT"})]
    # id resolution FIRST (Ch1 §4: UNRESOLVED_ID before legality gates)
    var data = _data_of(item_id)
    if data == null:
        return [sim._stub_event("intent_rejected", {"source": "equip",
            "ability": item_id, "reason": "UNRESOLVED_ID"})]
    if not SLOTS.has(slot):
        return [sim._stub_event("intent_rejected", {"source": "equip",
            "ability": item_id, "reason": "BAD_SLOT"})]
    # .tres WeaponData (Phase 1 content) predates the family field: a
    # resolved resource with weapon fields but no slot_family defaults to
    # "weapon" (the D-53 synthesis rule's citizen).
    var family := String(data.get("slot_family", ""))
    if family == "" and (data.has("attack_stats") or data.has("damage_base")):
        family = "weapon"
    if family == "" or not SLOT_FAMILIES[slot].has(family):
        return [sim._stub_event("intent_rejected", {"source": "equip",
            "ability": item_id, "reason": "BAD_SLOT"})]
    if inventory != null and inventory.count_of("party", item_id) <= 0:
        return [sim._stub_event("intent_rejected", {"source": "equip",
            "ability": item_id, "reason": "UNRESOLVED_ID"})]
    _slots(actor_id)[slot] = item_id
    sim.events_emit("item_equipped", {"actor": actor_id, "item": item_id, "slot": slot})
    return sim._last_events()

func unequip(actor_id: String, slot: String, sim) -> Array:
    if sim.director.in_combat:
        return [sim._stub_event("intent_rejected", {"source": "unequip",
            "ability": slot, "reason": "IN_COMBAT"})]
    if not SLOTS.has(slot) or not _slots(actor_id).has(slot):
        return [sim._stub_event("intent_rejected", {"source": "unequip",
            "ability": slot, "reason": "BAD_SLOT"})]
    var item_id := String(_slots(actor_id)[slot])
    _slots(actor_id).erase(slot)
    sim.events_emit("item_unequipped", {"actor": actor_id, "item": item_id, "slot": slot})
    return sim._last_events()

# ---- effective-stat assembly (D-75 rev 2; D-34 rev 3) --------------------------

func effective_stat(actor: SimActor, stat: String, scope: String) -> int:
    # BOUGHT base + item bonuses for that scope; the weapon pair contributes
    # choose-better on the DEFENSE side, never summed (D-74 rev 2).
    var total := int(actor.stats.get(stat, 0))
    for slot in SLOTS:
        var item_id := String(_slots(String(actor.id)).get(slot, ""))
        if item_id == "":
            continue
        for b in _bonuses_of(item_id):
            if String(b.get("stat", "")) == stat and String(b.get("scope", "")) == scope:
                total += int(b.get("amount", 0))
    return total

func effective_defense(actor: SimActor, stat: String) -> int:
    # best of {base + defense-scoped bonuses, each override}; weapon defensive
    # contributions take the better of the two weapons, never summed.
    var with_bonuses := effective_stat(actor, stat, "DEFENSE")
    var best := with_bonuses
    for slot in SLOTS:
        var item_id := String(_slots(String(actor.id)).get(slot, ""))
        if item_id == "":
            continue
        for o in _overrides_of(item_id):
            if String(o.get("stat", "")) == stat:
                best = maxi(best, int(o.get("value", 0)))
    return best

func weapon_pair_choose_better(actor: SimActor, target: SimActor, base_roll: int, mods: int) -> Dictionary:
    # D-74 rev 2: evaluate each equipped weapon's EXACT contest odds; roll with
    # the better-odds weapon; tie -> right slot (deterministic). Returns the
    # chosen {slot, item_id}.
    var right_id := String(_slots(String(actor.id)).get("right_weapon", ""))
    var left_id := String(_slots(String(actor.id)).get("left_weapon", ""))
    if right_id == "" or left_id == "" or right_id == left_id:
        return {"slot": "right_weapon", "item_id": right_id if left_id != "" else left_id}
    var right_odds := _contest_odds(actor, right_id, target, base_roll, mods)
    var left_odds := _contest_odds(actor, left_id, target, base_roll, mods)
    if left_odds > right_odds:
        return {"slot": "left_weapon", "item_id": left_id}
    return {"slot": "right_weapon", "item_id": right_id}      # tie -> right

func _contest_odds(actor: SimActor, weapon_id: String, target: SimActor, base_roll: int, mods: int) -> float:
    # the exact tier odds for THIS weapon's pairs against THIS target — the
    # Ch2 §9 math via Rules (the caller already has base_roll for the variant)
    var w = _weapon_of(weapon_id)
    if w == null:
        return 0.0
    # best-of each declared pair (Ch2 §4.3 choose-best) — never [0]-only
    var atk_best := _best_of_pair(actor.stats, w.get("attack_stats", [&"PHYSICAL"]))
    var def_best := _best_of_pair(target.stats, w.get("defense_stats", [&"PHYSICAL"]))
    # tier chance over the 216 equiprobable 3d6 sums (pure combinatorics —
    # the same math as Rules.odds; margin = sum + (atk_best - 10) + mods - def_best)
    var offset: int = (atk_best - 10) + mods - def_best
    var chance: int = 0
    for a in range(1, 7):
        for b in range(1, 7):
            for c in range(1, 7):
                var m: int = a + b + c + offset
                if m >= 0:      # SUCCESS or better
                    chance += 1
    return float(chance) / 216.0

static func _best_of_pair(stats: Dictionary, pair: Array) -> int:
    var best := 0
    for s in pair:
        best = maxi(best, int(stats.get(String(s), 0)))
    return best

func granted_abilities(actor_id: String) -> Array:
    # while equipped the character HAS the ability (quickbar/queue like learned)
    var out: Array = []
    for slot in SLOTS:
        var item_id := String(_slots(actor_id).get(slot, ""))
        if item_id == "":
            continue
        out.append_array(_granted_of(item_id))
    return out

# ---- serialization ---------------------------------------------------------------

func dump() -> Dictionary:
    return {"assignments": assignments.duplicate(true)}

func restore(state: Dictionary) -> void:
    assignments = state.get("assignments", {}).duplicate(true)

func _slots(actor_id: String) -> Dictionary:
    if not assignments.has(actor_id):
        assignments[actor_id] = {}
    return assignments[actor_id]

func _family_of(item_id: String) -> String:
    var data = _data_of(item_id)
    return String(data.get("slot_family", "")) if data != null else ""

func _data_of(item_id: String) -> Variant:
    if db == null:
        return null
    var res = db.resolve(StringName(item_id))
    if res == null:
        return null
    if res is Resource:
        var fam = res.get("slot_family")
        return {"slot_family": String(fam) if fam != null else "",
                "stat_bonuses": res.get("stat_bonuses") if res.get("stat_bonuses") != null else [],
                "stat_overrides": res.get("stat_overrides") if res.get("stat_overrides") != null else [],
                "granted_abilities": res.get("granted_abilities") if res.get("granted_abilities") != null else [],
                "attack_stats": res.get("attack_stats") if res.get("attack_stats") != null else [&"PHYSICAL"],
                "defense_stats": res.get("defense_stats") if res.get("defense_stats") != null else [&"PHYSICAL"]}
    return res

func _bonuses_of(item_id: String) -> Array:
    var data = _data_of(item_id)
    return data.get("stat_bonuses", []) if data != null else []

func _overrides_of(item_id: String) -> Array:
    var data = _data_of(item_id)
    return data.get("stat_overrides", []) if data != null else []

func _granted_of(item_id: String) -> Array:
    var data = _data_of(item_id)
    return data.get("granted_abilities", []) if data != null else []

func _weapon_of(item_id: String) -> Variant:
    return _data_of(item_id)
