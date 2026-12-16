# sim_actor.gd — one combatant (Ch2 §5-§8; Ch1 §5)
# Owns: bought/effective stats, VP (single pool, D-44), battery, queue,
# per-actor weaponskill arming instances, threat table, stance, perception
# fields, position (nav target continuous — locomotion never quantized, Ch1 §3).
class_name SimActor
extends RefCounted

var id: StringName
var display: String = ""
var faction: StringName = &"party"           # spawn_flags disposition (Ch8 §8)

# sheet
var stats: Dictionary = {}                    # bought (D-33)
var level: int = 1
var xp: int = 0
var learned: Array[StringName] = []          # ordered (Ch13 §4)
var stat_preference: Array = []   # D-56: creature-data stat preference order
var spent_stat_points: Array = []             # ordered history
var pending_picks: Array = []                # level-up + banked auto-level (source-tagged)

# combat state
var vp: int = 0
var max_vp: int = 0
var battery := Battery.new()
var elite := false              # r53/D-160: the creature's battery flag (D-32's telegraph marker) rides the actor
var queue := ActionQueue.new()
var threat := ThreatTable.new()
var stance: int = SimDefs.Stance.MELEE   # companions only (D-57: leader has none); r22/D-147 four policies
var downed: bool = false
var dead: bool = false
var initiative: int = 0
var initiative_pos: int = 0

# stealth (r22/D-148): the mode rides the actor; VISIBLE default
var stealth_mode: int = SimDefs.StealthMode.VISIBLE

# targeting (r22/D-149 + D-147): the player's current enemy selection — set
# by attack intents, cleared by the disengage (untarget) intent; the MELEE/
# RANGED policies target "the opponent the player is targeting"
var current_target: StringName = &""

# arming: ability id -> ARMED/DISARMED (per-actor weaponskill instances, D-25)
var armed: Dictionary = {}

# world (continuous; verified at tick boundaries — Ch1 §3)
var position := Vector3.ZERO
var nav_target: Variant = null               # Vector3 or null

# movement mode (r22/D-150 pass II): "walk" | "run" — the movement layer's
# speed key; a HIDDEN actor is capped at walk regardless (the stealth-walk)
var move_mode: String = "walk"

# nav route (r22 pass III, D-151): PackedVector3Array of waypoints or null.
# DERIVED state — never serialized; sim.restore rebuilds it from the
# position + target on the static map (identical routes, byte-stable)
var nav_path: Variant = null

# perception (phase 3 rebuilt)
var perceived: Dictionary = {}               # actor_id -> SEEN/HEARD

# creature hooks (Ch8): the same machinery runs enemies and companions (D-59)
var creature_id: StringName = &""            # "" for party actors (point-bought sheet)
var xp_bounty: int = 0
var weapon_id: StringName = &""               # equipped weapon (Phase 3 formalizes slots)
var is_leader_flag: bool = false              # D-57: exactly one leader; leaders have no stance
var has_battery: bool = true                  # D-17 per-actor; boss batteries telegraph (D-16/D-32)

# equipment service reference (injected by the composition; D-75 rev 2):
# effective stats route through it — bought stats still drive the sheet,
# dialogue gates (D-65) and world checks (D-90) read actor.stats directly.
var equipment = null

# inventory service reference (injected like equipment; r22/D-147): the
# GRENADIER and SUPPORT policies read grenade counts and support-item
# condition tables through it. Null in bare harness sims — the policies
# degrade to their no-inventory legs.
var inventory = null

func is_party() -> bool:
    return faction == &"party"

func is_hostile_toward(other: SimActor) -> bool:
    return faction != other.faction

func effective(stat: StringName, scope: String = "") -> int:
    # D-75 rev 2: gear adds to EFFECTIVE values only — combat assembly
    # (D-34 rev 3) reads these; the sheet/dialogue gates/world checks read
    # `stats` (bought) directly. Phase 7 wires the equipment service in.
    if equipment != null:
        if scope == "DEFENSE":
            return equipment.effective_defense(self, String(stat))
        return equipment.effective_stat(self, String(stat), scope if scope != "" else "ATTACK")
    return int(stats.get(String(stat), 10))

func granted_from_gear() -> Array:
    # D-75 rev 2: while equipped the character HAS the ability (quickbar/
    # queue/arming like learned). Empty without the equipment service.
    if equipment != null:
        return equipment.granted_abilities(String(id))
    return []

func init_vitality() -> void:
    # Party: FB-CBT-21. Enemies: creature data VP (D-43).
    if creature_id != StringName(""):
        max_vp = vp   # caller sets vp from data; max mirrors it
    else:
        max_vp = RulesMath.max_vp(level, effective(&"PHYSICAL"))
    vp = max_vp

func spend_vitality(amount: int) -> int:
    # Returns post-VP. Party 0 -> DOWNED (D-41); enemies 0 -> dead (removed next tick).
    vp = maxi(0, vp - amount)
    if vp == 0 and not dead:
        if is_party():
            downed = true
        else:
            dead = true
    return vp

func weaponskills() -> Array[StringName]:
    # arming candidates: learned abilities + gear-granted (D-75 rev 2 — while
    # equipped the character HAS the ability; weaponskills among them arm)
    var out: Array[StringName] = []
    for ab in learned:
        out.append(ab)
    for ab in granted_from_gear():
        if not out.has(StringName(String(ab))):
            out.append(StringName(String(ab)))
    return out

func dump() -> Dictionary:
    # The Ch13 §4 `sheets` row for a party actor. weapon_id rides the sheet
    # (the sheet IS the party actor's source, Ch13 §5 — the Phase 7 fork
    # corpus exposed its absence: a restored actor fought unarmed while the
    # trunk kept its weapon, and the check stream diverged).
    return {
        "id": String(id), "display": display, "level": level, "xp": xp,
        "stats": stats.duplicate(), "learned": learned.map(func(a): return String(a)),
        "spent_stat_points": spent_stat_points.duplicate(),
        "pending_picks": pending_picks.duplicate(),
        "vp_frac": float(vp) / float(maxi(1, max_vp)),
        "battery_segments": battery.dump(),
        "armed": armed.duplicate(),
        "weapon_id": String(weapon_id),
        # r22: initiative rides the sheet too — an out-of-combat restore
        # still arbitrates (queue pops) and the order must match the trunk's
        # post-exit order (the fork corpus: same seed, same order)
        "initiative": initiative,
        # r22: the queue round-trips on the SHEET — it is the player's
        # authored will (D-59), combat or not; a leftover requeued slot
        # (AC-1.13's out-of-range requeue) survived VICTORY in the trunk but
        # vanished in a fork saved out of combat (the combat section is only
        # written mid-fight). The combat section still overrides mid-fight.
        "queue": queue.dump(),
        # r22: current_target round-trips (the fork corpus exposed it — the
        # leader auto-basic reads "the player is targeting"; a fork that
        # restores it empty diverges from the trunk's stale-but-authoritative
        # selection). stealth_mode rides too (D-148: the mode persists in the
        # actor's save section).
        "current_target": String(current_target),
        "stealth_mode": int(stealth_mode),
        # r22 pass II (D-150): the movement mode round-trips — a fork must
        # keep running at run speed, not silently reset to walk
        "move_mode": String(move_mode),
        # r22 pass III (D-151): the perception map round-trips — the
        # per-step sweep reads it as the already-known state, so a fork
        # must not re-discover what the trunk already SEENs
        "perceived": perceived.duplicate(),
        # position + nav round-trip (Phase 7: the arrival step made position
        # combat-relevant — the range gate reads it; a fork that restores at
        # spawn positions while the trunk moved would diverge)
        "position": [position.x, position.y, position.z],
        "nav_target": ([nav_target.x, nav_target.y, nav_target.z]
                       if nav_target is Vector3 else []),
    }

func restore(d: Dictionary) -> void:
    id = StringName(String(d["id"]))
    display = String(d.get("display", ""))
    level = int(d.get("level", 1))
    xp = int(d.get("xp", 0))
    stats = d.get("stats", {})
    learned = []
    for a in d.get("learned", []):
        learned.append(StringName(String(a)))
    spent_stat_points = d.get("spent_stat_points", [])
    pending_picks = d.get("pending_picks", [])
    weapon_id = StringName(String(d.get("weapon_id", "")))
    initiative = int(d.get("initiative", 0))
    current_target = StringName(String(d.get("current_target", "")))
    move_mode = String(d.get("move_mode", "walk"))
    var per: Dictionary = d.get("perceived", {})
    perceived = {}
    for k in per.keys():
        perceived[String(k)] = String(per[k])
    stealth_mode = int(d.get("stealth_mode", SimDefs.StealthMode.VISIBLE))
    queue.restore(d.get("queue", []))
    var pos_arr: Array = d.get("position", [])
    if pos_arr.size() == 3:
        position = Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2]))
    var nav_arr: Array = d.get("nav_target", [])
    nav_target = Vector3(float(nav_arr[0]), float(nav_arr[1]), float(nav_arr[2])) if nav_arr.size() == 3 else null
    battery.restore(int(d.get("battery_segments", 6)))
    var ar: Dictionary = d.get("armed", {})
    armed.clear()
    for k in ar:
        armed[StringName(String(k))] = bool(ar[k])
    max_vp = RulesMath.max_vp(level, int(stats.get("PHYSICAL", 10))) if creature_id == StringName("") else maxi(vp, 1)
    vp = int(round(float(d.get("vp_frac", 1.0)) * float(max_vp)))
    downed = vp == 0 and is_party()
