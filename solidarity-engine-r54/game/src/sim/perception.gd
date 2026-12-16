# perception.gd — phase-3 sight/hearing refresh (Ch2 §2 entry (a); D-04 taxonomy)
# Perception-based combat entry: a hostile and a party actor perceive each
# other. Enemies idle at heartbeat cadence until perception promotes them
# (Ch8 §8 two regimes). Positions only — no presentation.
class_name Perception
extends RefCounted

# returns { actor_id -> "SEEN" | "HEARD" } of hostiles perceived by `observer`
const SIGHT := 12.0   # the perception radius (the sweep and the window share it)
const HEARING := 6.0

static func refresh(observer: SimActor, others: Array, los: Callable = Callable()) -> Dictionary:
    var out: Dictionary = {}
    var sight := SIGHT  # Phase 1 default radii; creature-authored radii ride DataDB (Ch8)
    var hearing := HEARING
    for other in others:
        if other.id == observer.id:
            continue
        if not observer.is_hostile_toward(other):
            continue
        # r22/D-148: a HIDDEN party actor is invisible to hostile perception —
        # the opposed check (Ch2 §4.6, run by the director at FB-CLK-11's
        # cadence) flips the mode, and only then does sight resume
        if other.stealth_mode == SimDefs.StealthMode.HIDDEN and other.is_party():
            continue
        var dist: float = observer.position.distance_to(other.position)
        if dist <= sight:
            # r22 pass III (D-151): SEEN needs the gate — the room
            # pre-filter + the raycast, when the area authored walls. A
            # walled in-sight target falls through to the hearing check
            # (sound goes through walls; HEARD stays radius-only).
            if los.is_valid() and not los.call(observer.position, other.position):
                if dist <= hearing:
                    out[String(other.id)] = "HEARD"
                continue
            out[String(other.id)] = "SEEN"
        elif dist <= hearing:
            out[String(other.id)] = "HEARD"
    observer.perceived = out
    return out

# Combat-entry predicate (Ch2 §2): any party-hostile pair mutually perceived?
# A HIDDEN party side never counts (r22/D-148) — prowling past a guard does
# not open the fight.
static func any_combat_pair(actors: Array) -> bool:
    # r22 pass III (D-151): the entry reads the PHASE-3 MAPS — radius AND
    # the LOS gate — never the raw radius: a walled pair does not start a
    # fight on geometry alone (the crate-wall armory, the closed-room
    # pre-filter). Mutual: both sides hold the entry (any tier — a HEARD
    # pair in the open still opens combat exactly as before).
    for a in actors:
        if a.dead or a.downed:
            continue
        for b in actors:
            if b.id == a.id or b.dead or b.downed:
                continue
            if a.is_hostile_toward(b):
                if b.stealth_mode == SimDefs.StealthMode.HIDDEN and b.is_party():
                    continue
                if a.stealth_mode == SimDefs.StealthMode.HIDDEN and a.is_party():
                    continue
                if a.perceived.has(String(b.id)) and b.perceived.has(String(a.id)):
                    return true
    return false
