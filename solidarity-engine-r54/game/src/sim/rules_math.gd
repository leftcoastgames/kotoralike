# rules_math.gd — the pure rules functions (Ch2 §4.2/§4.5; Ch3 §2-§3)
# PURE: no state, no streams here — callers pass their RNG. Every formula cites
# its anchor. All 216 3d6 rolls are enumerated by tests (mos_table parity).
class_name RulesMath
extends RefCounted

const STAT_NAMES: Array[StringName] = [
    &"PHYSICAL", &"SPATIAL", &"INTRAPERSONAL", &"INTERPERSONAL",
    &"LOGICAL", &"NATURAL", &"MUSICAL", &"LINGUISTIC",
]

# --- Ch2 §4.2: the single resolution primitive -------------------------------
static func stat_mod(v: int) -> int:
    return v - 10                                    # D-33: bonus = stat − 10

static func best_of(values: Dictionary, stats: Array, scope: String = "") -> int:
    # choose-best (D-34). values: stat -> int (bought, or effective when scope set).
    if stats.is_empty():
        return 10
    var best := -999
    for s in stats:
        var v: int = values.get(String(s), 10)
        if v > best:
            best = v
    return best

static func check(attack_stat_best: int, defense_best: int, roll_sum: int, mods: int) -> Dictionary:
    # Ch2 §4.2: total = 3d6 + (atk−10) + mods; margin = total − DC;
    # tier: margin<0 FAIL / ≤2 SUCCESS / ≤5 SUCCESS_PLUS / else CRITICAL (FB-CBT-13, D-31)
    var total := roll_sum + (attack_stat_best - 10) + mods
    var margin := total - defense_best
    var tier := 0
    if margin < 0:
        tier = 0
    elif margin <= 2:
        tier = 1
    elif margin <= 5:
        tier = 2
    else:
        tier = 3
    return {"total": total, "dc": defense_best, "margin": margin, "tier": tier,
            "tier_name": TIER_NAMES[tier]}

const TIER_NAMES: Array[String] = ["FAIL", "SUCCESS", "SUCCESS_PLUS", "CRITICAL"]

static func ladder_num(tier: int) -> int:
    # FB-CBT-13 ladder ×2/×3/×4 OVER 2 (Ch2 §4.5): FAIL and SUCCESS both ×1,
    # SUCCESS_PLUS ×1.5, CRITICAL ×2 — stored as num-over-2 so damage stays integer.
    return [2, 2, 3, 4][tier]

static func ladder_damage(base: int, tier: int) -> int:
    return int(base * ladder_num(tier)) / 2     # floor division, half-units

static func aoe_fail_damage(base: int) -> int:
    # FB-CBT-23: AoE FAIL tier ×1/2, minimum 1 — a grenade always singes
    return maxi(1, int(floor(float(base) / 2.0)))

static func aoe_ladder_damage(base: int, tier: int) -> int:
    # Ch2 §8 (D-40 rev 2): the AoE ladder maps tiers to item damage —
    # FAIL = 50% (minimum 1, FB-CBT-23) · SUCCESS = 100% · SUCCESS_PLUS =
    # 150% · CRITICAL = 200%. Half-unit integer math like ladder_damage.
    match tier:
        0:
            return aoe_fail_damage(base)
        1:
            return base
        2:
            return int(base * 3) / 2
        _:
            return base * 2

# --- Ch2 §3: initiative (D-37) -----------------------------------------------
static func initiative_score(interpersonal: int, musical: int, roll_sum: int) -> int:
    return roll_sum + maxi(interpersonal, musical) - 10

# --- Ch3 §3: point-buy (D-46; FB-PROG-06) ------------------------------------
static func point_cost_of(buying_value: int) -> int:
    # cost of THE POINT that raises you TO buying_value: 1/pt to 14, 2/pt 15-16, 3/pt 17-18
    if buying_value <= 14:
        return 1
    if buying_value <= 16:
        return 2
    return 3

static func stat_cost_from_base(v: int) -> int:
    var total := 0
    for x in range(9, v + 1):
        total += point_cost_of(x)
    return total

static func point_buy_total(stats: Dictionary) -> int:
    var total := 0
    for k in stats:
        total += stat_cost_from_base(int(stats[k]))
    return total

static func point_buy_valid(stats: Dictionary, budget: int = 30, base: int = 8, cap: int = 18) -> bool:
    # AC-3.1: every stat in [base, cap]; cost exactly budget
    for k in stats:
        var v := int(stats[k])
        if v < base or v > cap:
            return false
    return point_buy_total(stats) == budget

# --- Ch3 §2 / Ch2 §5: VP & XP (FB-CBT-21, FB-PROG-01..03) --------------------
static func max_vp(level: int, physical: int) -> int:
    return 20 + 5 * (level - 1) + 2 * physical      # FB-CBT-21

static func xp_threshold(level: int) -> int:
    return level * 1000                             # to NEXT level (FB-PROG-01)

static func xp_cumulative(level: int) -> int:
    return level * (level - 1) * 500                # L×(L−1)×500

static func companion_share(captain_award: int) -> int:
    return int(floor(0.8 * float(captain_award)))  # FB-PROG-03

const LEVEL_CAP := 20                                # FB-PROG-02
const STAT_GROWTH_LEVELS := [4, 8, 12, 16, 20]      # FB-PROG-07
const STAT_GROWTH_POINTS := 5                      # one per growth level
