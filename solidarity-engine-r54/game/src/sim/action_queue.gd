# action_queue.gd — the 4-slot intent buffer (Ch2 §7; FB-CBT-01)
# Pending intents append; overflow REPLACES THE OLDEST (FIFO); per-slot clear
# and full clear; head fires at the actor's next arbitration; paused-issued
# commands flush at phase 2. Every mutation mirrors to queue_changed.
class_name ActionQueue
extends RefCounted

const CAPACITY := 4           # FB-CBT-01

# slot: {"ability": StringName, "target": StringName, "granted_by": StringName or ""}
# granted actions enter at the HEAD and are marked granted_by (Ch3 §7).
var _slots: Array = []

func size() -> int:
    return _slots.size()

func slots() -> Array:
    return _slots.duplicate()

func head() -> Variant:
    return _slots[0] if not _slots.is_empty() else null

func append(ability: StringName, target: StringName) -> bool:
    # Player/UI queue append with FIFO overflow. Returns true if appended
    # (vs replaced-oldest — both are successes; the mirror event says which).
    var replaced: bool = false
    if _slots.size() >= CAPACITY:
        _slots.remove_at(0)     # overflow replaces the OLDEST
        replaced = true
    _slots.append({"ability": ability, "target": target, "granted_by": StringName("")})
    return replaced

func grant_head(ability: StringName, target: StringName, source: StringName) -> void:
    # Ch3 §7: granted action enters at the HEAD, marked granted_by.
    _slots.insert(0, {"ability": ability, "target": target, "granted_by": source})

func pop_head() -> Variant:
    if _slots.is_empty():
        return null
    return _slots.pop_front()

func clear_slot(i: int) -> bool:
    if i >= 0 and i < _slots.size():
        _slots.remove_at(i)
        return true
    return false

func clear_all() -> void:
    _slots.clear()

func clear_granted() -> void:
    # THIS_ROUND expiry (R21): expired grants vanish at the round boundary.
    for i in range(_slots.size() - 1, -1, -1):
        if _slots[i]["granted_by"] != StringName(""):
            _slots.remove_at(i)

func has_granted() -> bool:
    for s in _slots:
        if s["granted_by"] != StringName(""):
            return true
    return false

func granted_sources() -> Array:
    var out: Array = []
    for s in _slots:
        if s["granted_by"] != StringName("") and not out.has(s["granted_by"]):
            out.append(s["granted_by"])
    return out

func dump() -> Array:
    var out: Array = []
    for s in _slots:
        out.append({"ability": String(s["ability"]), "target": String(s["target"]),
                    "granted_by": String(s["granted_by"])})
    return out

func restore(d: Array) -> void:
    _slots.clear()
    for s in d:
        _slots.append({"ability": StringName(String(s["ability"])),
                       "target": StringName(String(s["target"])),
                       "granted_by": StringName(String(s.get("granted_by", "")))})
