# battery.gd — the binary battery (Ch1 §5.1; D-14…D-17; FB-CLK-04..07)
# States: FULL / CHARGING(n). Spend -> CHARGING(0); +1 segment/combat tick,
# +3/explore tick; 6 segments -> FULL. Combat entry snaps to FULL (D-16).
# No partial spend exists in the API (AC-1.6).
class_name Battery
extends RefCounted

const SEGMENTS := 6            # FB-CLK-06
const RECHARGE_COMBAT := 1     # segment/tick in combat  (FB-CLK-04: 6 ticks)
const RECHARGE_EXPLORE := 3   # segment/tick exploring  (FB-CLK-05: 2 ticks)

var segments: int = SEGMENTS  # starts FULL

func is_full() -> bool:
    return segments >= SEGMENTS

func spend() -> bool:
    # D-14: full battery, binary. Returns false when not FULL (gate re-check at
    # resolution emits the event; no partial spend happens).
    if not is_full():
        return false
    segments = 0
    return true

func recharge(combat: bool) -> Dictionary:
    # Phase-0 bookkeeping. Returns {"from": n, "to": n, "segments": n} or {} when unchanged.
    if is_full():
        return {}
    var from := segments
    segments = mini(SEGMENTS, segments + (RECHARGE_COMBAT if combat else RECHARGE_EXPLORE))
    return {"from": from, "to": segments, "segments": segments}

func snap_full() -> bool:
    # D-16: combat entry snap. Returns true if state changed.
    if segments < SEGMENTS:
        segments = SEGMENTS
        return true
    return false

func dump() -> int:
    return segments

func restore(s: int) -> void:
    segments = clampi(s, 0, SEGMENTS)
