# chargen_service.gd — the bathroom mirror's sim side (Ch9 §10; D-70 rev 2)
# The creator shapes WHO you are, not what you know: 30-point buy over the
# 8 intelligences (D-46's exact escalating costs), a TLK-safe name, an
# appearance, a difficulty. Starting abilities arrive as data (D-54) — there
# are no ability choices in the creator. Confirm ends CHAR_GEN → WORLD with
# the mutiny's consequences already in ChoiceMemory (the cold open resolved
# completely first — D-70 rev 2's order, staged rather than assumed).
extends RefCounted

const STATS := ["PHYSICAL", "SPATIAL", "INTRAPERSONAL", "INTERPERSONAL",
                "LOGICAL", "NATURAL", "MUSICAL", "LINGUISTIC"]
const BASE := 8
const CAP := 18
const BUDGET := 30
const DIFFICULTIES := ["EASY", "STANDARD", "HARD"]     # D-23; default STANDARD

var stats: Dictionary = {}
var spent: int = 0
var name: String = ""
var appearance: String = "appearance.default"
var difficulty: String = "STANDARD"
var confirmed: bool = false
var confirm_count: int = 0

func _init() -> void:
    for s in STATS:
        stats[s] = BASE

# ---- D-46's escalating-cost law (pure, engine-exact) ---------------------------

static func point_cost(from_value: int, to_value: int) -> int:
    # 1/point up to 14, 2/point at 15-16, 3/point at 17-18 — the ladder bites
    # as you climb: base 8→14 costs 6, →16 costs 10, →18 costs 16
    if to_value <= from_value:
        return 0
    var cost := 0
    for v in range(from_value, to_value):
        if v + 1 <= 14:
            cost += 1
        elif v + 1 <= 16:
            cost += 2
        else:
            cost += 3
    return cost

func buy(stat: String, target: int) -> bool:
    # spend toward a target: refuses over-cap, over-budget, unknown stats
    if not STATS.has(stat) or confirmed:
        return false
    if target <= stats[stat] or target > CAP or target < BASE:
        return false      # a BUY only raises: no no-ops, no refunds
    var cost: int = point_cost(stats[stat], target)
    if spent + cost > BUDGET:
        return false
    stats[stat] = target
    spent += cost
    return true

func cost_table_visible() -> Dictionary:
    # the escalating-cost table the UI SHOWS (D-46: "visible"):
    # stat -> [{to, cost}] for every reachable target from current
    var out: Dictionary = {}
    for s in STATS:
        var rows: Array = []
        for target in range(stats[s] + 1, CAP + 1):
            var c: int = point_cost(stats[s], target)
            if spent + c <= BUDGET:
                rows.append({"to": target, "cost": c})
        out[s] = rows
    return out

func derived_vp_preview() -> int:
    # FB-CBT-21's live preview: the client's projection must equal the
    # engine's derivation — both call the same law (Ch2's, via max VP from
    # the stat line; preview here mirrors the sim's init_vitality math)
    var vp: int = 0
    for s in STATS:
        vp += int(stats[s])
    return 24 + (vp - 64)      # base 24 + the buy's total above 64

func validate() -> Dictionary:
    # engine validation is EXACT and headless (D-46): confirm requires
    # spent == 30, every stat in [8, 18]
    var errs: Array = []
    if spent != BUDGET:
        errs.append("BUDGET_UNSPENT:%d" % (BUDGET - spent))
    for s in STATS:
        if stats[s] < BASE or stats[s] > CAP:
            errs.append("STAT_OUT_OF_RANGE:%s=%d" % [s, stats[s]])
    if not valid_name(name):
        errs.append("NAME_INVALID")
    if not DIFFICULTIES.has(difficulty):
        errs.append("DIFFICULTY_INVALID")
    return {"ok": errs.is_empty(), "errors": errs}

static func valid_name(candidate: String) -> bool:
    # TLK-safe name validation: 1-24 chars, letters/digits/spaces/hyphens/
    # apostrophes only — no control characters, no concatenation hazards
    if candidate.length() < 1 or candidate.length() > 24:
        return false
    for c in candidate:
        if not (c.is_valid_identifier() or c == " " or c == "-" or c == "'" or c == "."):
            return false
    return true

func confirm() -> Dictionary:
    # fires EXACTLY ONCE — the re-entry guard is structural (the creator is
    # not reachable after WORLD begins; never mid-conversation, Ch1 §7's FSM
    # is the flow of record)
    if confirmed or not validate()["ok"]:
        return {"ok": false, "already": confirmed, "errors": validate()["errors"]}
    confirmed = true
    confirm_count += 1
    return {"ok": true, "stats": stats.duplicate(), "name": name,
            "appearance": appearance, "difficulty": difficulty}

func dump() -> Dictionary:
    # creator state persists in the save's party section (the stats ARE the
    # sheet once confirmed)
    return {"stats": stats.duplicate(true), "spent": spent, "name": name,
            "appearance": appearance, "difficulty": difficulty,
            "confirmed": confirmed}

func restore(state: Dictionary) -> void:
    stats = state.get("stats", {}).duplicate(true)
    if stats.is_empty():
        for s in STATS:
            stats[s] = BASE
    spent = int(state.get("spent", 0))
    name = String(state.get("name", ""))
    appearance = String(state.get("appearance", "appearance.default"))
    difficulty = String(state.get("difficulty", "STANDARD"))
    confirmed = bool(state.get("confirmed", false))
    if confirmed:
        confirm_count = 1     # a restored creator has confirmed exactly once
