# world_gates.gd — pure threshold math (Ch10 §5; D-90 rev 2)
# The sheet, not the dice: environment gates read BOUGHT stats (D-75 rev 2 —
# gear shifts combat odds, never identity). Pass iff best of the declared pair
# >= threshold. No roll, no stream draw, no DC, nothing to log: availability
# is derivable from any save and recomputes at every prompt (stats move only
# at level-up, D-47).
extends Object

static func passes(sheet: Dictionary, gate: Dictionary) -> bool:
    # pair best-of at-or-above (mirrors examples/dialogue/dialogue_gate.gd)
    var pair: Array = gate.get("stat_pair", [])
    var a := int(sheet.get(String(pair[0]) if pair.size() > 0 else "", 0))
    var b := int(sheet.get(String(pair[1]) if pair.size() > 1 else "", 0))
    return maxi(a, b) >= int(gate.get("threshold", 99))

static func party_passes(sheets: Array, gate: Dictionary) -> bool:
    # pool: PARTY widens to best-of-present-actives (D-89) — the
    # lean-over-your-shoulder assist; solo mode narrows back to the leader.
    for sheet in sheets:
        if passes(sheet, gate):
            return true
    return false

static func requirement_line(gate: Dictionary) -> String:
    # the prompt shows the requirement, not odds — D-72's honesty rule, world-side
    var pair: Array = gate.get("stat_pair", [])
    var names: Array = []
    for p in pair:
        names.append(String(p).capitalize())
    return "%s %d" % [" or ".join(names), int(gate.get("threshold", 0))] if names.size() > 1 else "%s %d" % [String(pair[0]).capitalize() if pair.size() > 0 else "?", int(gate.get("threshold", 0))]
