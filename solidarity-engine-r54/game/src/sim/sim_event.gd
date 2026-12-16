# sim_event.gd — the typed event record (Ch1 §8 + Ch2 §10 + Ch3/4 additions)
# One flat record type with a CLOSED event-name vocabulary — replay serializes
# these deterministically (sorted keys, no floats where ints suffice).
class_name SimEvent
extends RefCounted

const NAMES := {
    "tick_started": true, "tick_completed": true, "round_started": true,
    "combat_started": true, "combat_ended": true,
    "initiative_rolled": true, "battery_changed": true,
    "intent_rejected": true, "action_resolved": true, "action_granted": true,
    "queue_changed": true, "arming_changed": true,
    "damage_applied": true, "aoe_resolved": true,
    "threat_lead_changed": true, "stance_changed": true,
    "downed": true, "revived": true, "kill_credit": true,
    "telegraph_started": true, "leader_switched": true,
    "party_changed": true, "perception_changed": true,
    "xp_gained": true, "level_up": true, "stat_raised": true,
    "spend_pick": true, "sim_state_changed": true,
    "follow_teleported": true, "trigger_fired": true,
}

var tick: int = 0
var round: int = 0
var name: String = ""
var data: Dictionary = {}   # JSON-safe values only (int/String/bool/Array/Dictionary)

func _init(n: String = "", d: Dictionary = {}, t: int = 0, r: int = 0) -> void:
    tick = t; round = r; name = n; data = d

func to_line() -> String:
    # Replay-line form: deterministic (sorted data keys), used for the event-log
    # hash and golden replay byte-comparison.
    var parts: Array[String] = []
    for k in data.keys():
        parts.append("%s=%s" % [String(k), _fmt(data[k])])
    parts.sort()
    return "[%d|%d]%s{%s}" % [tick, round, name, ",".join(parts)]

func _fmt(v) -> String:
    if v is String:
        return '"' + String(v).replace('"', '\\"') + '"'
    if v is Array or v is Dictionary:
        var sub: Array[String] = []
        if v is Array:
            for x in v:
                sub.append(_fmt(x))
            return "[" + ",".join(sub) + "]"
        else:
            var keys := (v as Dictionary).keys()
            keys.sort()
            for k in keys:
                sub.append("%s:%s" % [String(k), _fmt(v[k])])
            return "{" + ",".join(sub) + "}"
    return str(v)

static func from_line(_line: String) -> SimEvent:
    # (Parsing back is only needed by the replay runner's loader; format is
    # write-oriented for Phase 1 — restore uses the structured dump instead.)
    return SimEvent.new()
