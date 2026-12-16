# sim_defs.gd — closed vocabularies & reason codes (Ch1 §4/§8; D-24/39/144)
# The reason-code enum is CLOSED (D-144): a chapter may not invent a code.
class_name SimDefs
extends RefCounted

# --- Ch1 §4 phase order (a spec invariant) -----------------------------------
enum Phase {
    BOOKKEEPING = 0, REMOVAL_SWEEP = 1, INTENT_INGEST = 2, PERCEPTION = 3,
    AI_STEP = 4, ARBITRATION = 5, EFFECTS = 6, TRIGGERS = 7, EVENT_FLUSH = 8,
    JOURNAL_SYNC = 9,
}
const PHASE_ORDER: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]

# --- D-24 trichotomy ---------------------------------------------------------
enum AbilityType { BASIC = 0, BATTERY = 1, WEAPONSKILL = 2 }

# --- Ch2 §7 stance set (closed; the leader has none — D-57) ------------------
# r22/D-147: the four policies REPLACE Aggressive/Ranged/Hold (S-06) — Hold
# is deleted. MELEE closes and uses melee weaponskills whenever they arm;
# RANGED plants feet and shoots in-range targets; GRENADIER empties the
# grenade stack at the best cluster then runs RANGED; SUPPORT spams support
# actions (items under family conditions, FB-CBT-30) and only attacks when
# nothing qualifies.
enum Stance { MELEE = 0, RANGED = 1, GRENADIER = 2, SUPPORT = 3 }

# --- Ch2 §4.6 stealth mode (D-148) ---------------------------------------------
enum StealthMode { VISIBLE = 0, HIDDEN = 1 }

# --- combat entry reasons (Ch2 §2) -------------------------------------------
enum CombatReason { PERCEPTION = 0, PLAYER_ATTACK = 1, SCRIPT = 2, RESTORE = 3 }

# --- combat exits (Ch2 §2, D-149: VICTORY · WIPE · AREA_TRANSITION) -----------
const COMBAT_OUTCOMES: Array[String] = ["VICTORY", "WIPE", "AREA_TRANSITION"]

# --- D-144 closed reason codes (r22 sync: F-28/F-51) ---------------------------
# ON_COOLDOWN removed (no cooldown system exists — the battery and arming are
# the timing economy); CARRY_CAP/LICENSE_REQUIRED adopted (E-104 printer
# refusals); PACK_TOO_OLD joins (E-122, the save chain's older-pack refusal);
# PARTY_NOT_GATHERED added (D-149's transition gate).
enum Reason {
    BATTERY_NOT_READY, NOT_ARMED, TARGET_INVALID, OUT_OF_RANGE,
    IN_COMBAT, NOT_LEADER, BAD_SLOT, NOT_DROPPABLE, NOT_UPGRADABLE, UNRESOLVED_ID,
    ALREADY_OPEN, STAT_TOO_LOW, SERVICE_GATE, CORRUPT, MISSING_PACK, NEWER_FORMAT,
    PACK_TOO_OLD, CARRY_CAP, LICENSE_REQUIRED, PARTY_NOT_GATHERED,
}
const REASON_NAMES := {
    Reason.BATTERY_NOT_READY: "BATTERY_NOT_READY", Reason.NOT_ARMED: "NOT_ARMED",
    Reason.TARGET_INVALID: "TARGET_INVALID", Reason.OUT_OF_RANGE: "OUT_OF_RANGE",
    Reason.IN_COMBAT: "IN_COMBAT", Reason.NOT_LEADER: "NOT_LEADER",
    Reason.BAD_SLOT: "BAD_SLOT", Reason.NOT_DROPPABLE: "NOT_DROPPABLE",
    Reason.NOT_UPGRADABLE: "NOT_UPGRADABLE", Reason.UNRESOLVED_ID: "UNRESOLVED_ID",
    Reason.ALREADY_OPEN: "ALREADY_OPEN", Reason.STAT_TOO_LOW: "STAT_TOO_LOW",
    Reason.SERVICE_GATE: "SERVICE_GATE", Reason.CORRUPT: "CORRUPT",
    Reason.MISSING_PACK: "MISSING_PACK", Reason.NEWER_FORMAT: "NEWER_FORMAT",
    Reason.PACK_TOO_OLD: "PACK_TOO_OLD", Reason.CARRY_CAP: "CARRY_CAP",
    Reason.LICENSE_REQUIRED: "LICENSE_REQUIRED",
    Reason.PARTY_NOT_GATHERED: "PARTY_NOT_GATHERED",
}

# --- tag -> stat-pair fill (Ch2 §4.3; R21 mental fill) ------------------------
static func fill_attack_stats(tags: Array, attack_stats: Array) -> Array:
    if not attack_stats.is_empty():
        return attack_stats
    if tags.has(&"melee"):
        return [&"PHYSICAL"]
    if tags.has(&"ranged"):
        return [&"SPATIAL"]
    if tags.has(&"tech"):
        return [&"LOGICAL"]
    if tags.has(&"mental"):
        return [&"INTERPERSONAL"]
    return [&"PHYSICAL"]

static func fill_defense_stats(defense_stats: Array) -> Array:
    return defense_stats if not defense_stats.is_empty() else [&"PHYSICAL", &"SPATIAL"]

# --- arming trigger events (Ch1 §5.2; ArmingTrigger.Event mirrored) ---------
enum ArmingEvent {
    SELF_MISS = 0, SELF_CRIT = 2, SELF_MOS_GE = 1, SELF_KILL = 3,
    ALLY_MISS = 4, ALLY_DOWNED = 5, COMBAT_START = 6, ROUND_START = 7,
}
