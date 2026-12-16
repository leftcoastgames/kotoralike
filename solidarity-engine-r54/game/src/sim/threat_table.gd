# threat_table.gd — per-combatant threat over its enemies (Ch2 §6; D-42)
# +1/point damage received · +0.5/point healed an attacked target · +1/tick
# un-engaged enemy within 10 m · decay ×0.90 per tick (phase 0). All floats
# internally but NEVER branch on float equality; lead change emits
# threat_lead_changed. Deterministic: stable key order (id-sorted on read).
class_name ThreatTable
extends RefCounted

# Phase 7: weights read the feel projection (FB-CBT-20's row: damage 1.0/pt,
# heal 0.5/pt, proximity +1/tick within 10 m; decay FB-CBT-19 = 0.90/tick).
# Statics keep the API stable for existing callers; the values come from
# the table (the composition's shared FeelTable, injected at construction,
# defaults to the projection).
static var _default_table: FeelTable = null
var feel: FeelTable

func _init(p_feel: FeelTable = null) -> void:
    if p_feel != null:
        feel = p_feel
    else:
        if _default_table == null:
            _default_table = FeelTable.new()
        feel = _default_table

func PROXIMITY_RADIUS() -> float:
    return 10.0    # FB-CBT-20's proximity clause (within 10 m — the row's own unit)

func _row() -> Dictionary:
    # FB-CBT-20's dict value {damage_per_point, heal_per_point, proximity_per_tick_within_10m}
    var v: Variant = feel.get_value("FB-CBT-20")
    return v if v is Dictionary else {}

func _decay() -> float:
    return float(feel.get_number("FB-CBT-19", 0.90))

func _damage_weight() -> float:
    return float(_row().get("damage_per_point", 1.0))

func _heal_weight() -> float:
    return float(_row().get("heal_per_point", 0.5))

func _proximity_per_tick() -> float:
    return float(_row().get("proximity_per_tick_within_10m", 1.0))

var _entries: Dictionary = {}   # actor_id -> float

func entries() -> Dictionary:
    return _entries.duplicate()

func on_damage(actor_id: StringName, amount: int) -> void:
    _add(actor_id, _damage_weight() * amount)

func on_heal(healer_id: StringName, amount: int) -> void:
    _add(healer_id, _heal_weight() * amount)

func on_proximity(actor_id: StringName, within: bool = true) -> void:
    if within:
        _add(actor_id, _proximity_per_tick())

func decay_tick() -> void:
    for k in _entries:
        _entries[k] = _entries[k] * _decay()

func _add(actor_id: StringName, v: float) -> void:
    _entries[actor_id] = _entries.get(actor_id, 0.0) + v

func best_target() -> StringName:
    # AI selection: highest threat -> nearest -> actor ID (stated stable;
    # nearest is resolved by the caller passing positions, so Phase 1 sorts
    # by (threat, then id) with position tiebreak injected as (threat*1e6 - dist)).
    var best: StringName = &""
    var best_v := -1.0
    var ids := _entries.keys()
    ids.sort()   # stable ID order for exact ties
    for k in ids:
        if float(_entries[k]) > best_v:
            best_v = float(_entries[k])
            best = StringName(String(k))
    return best

func select(positions: Dictionary) -> StringName:
    # threat desc -> distance asc -> actor ID (Ch2 §6). positions: id -> Vector3.
    var best: StringName = &""
    var best_key: Array = []   # [-threat, dist, id]
    var ids := _entries.keys()
    ids.sort()
    for k in ids:
        var id := StringName(String(k))
        var dist := 9999.0
        if positions.has(id):
            dist = float((positions[id] as Vector3).length())
        var key: Array = [-float(_entries[k]), dist, String(k)]
        if best_key.is_empty() or _lex_less(key, best_key):
            best_key = key
            best = id
    return best

func _lex_less(a: Array, b: Array) -> bool:
    for i in range(mini(a.size(), b.size())):
        if a[i] < b[i]:
            return true
        if a[i] > b[i]:
            return false
    return false

func dump() -> Dictionary:
    var out: Dictionary = {}
    for k in _entries:
        out[String(k)] = snappedf(float(_entries[k]), 0.0001)   # stable serialization
    return out

func restore(d: Dictionary) -> void:
    _entries.clear()
    for k in d:
        _entries[StringName(String(k))] = float(d[k])
