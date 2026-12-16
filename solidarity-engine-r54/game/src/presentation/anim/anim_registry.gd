# anim_registry.gd — the sequence + choreography registry (Ch14 §5/§6,
# D-120/D-121): one library both front doors fire — Dialogue Manager's
# `# anim:` tags and cutscene `anim` steps resolve the SAME ids (a stunt is
# a stunt wherever it plays, AC-14.6). Audio's impact cues schedule against
# the same sequences (Ch15 §7 — one registry, no second timing source).
#
# Content ships as dictionaries (GDScript seed data — Phase 13's migration
# moves them to pack resources under the same ids); the registry is the
# resolution point either way.
extends RefCounted

const AnimSequenceData = preload("res://src/presentation/anim/anim_sequence.gd")

# ---- sequences ----------------------------------------------------------------

# id -> {rig, windup_s, contact_window, recover_s, intensity}
const SEQUENCES := {
    # the signature draw (Ch14 §12a): the plasma-torch reignition. windup
    # lands inside FB-CBT-05's reaction room; the spark catches in the
    # contact window; recover tails freely.
    "seq.reignition_draw": {"rig": "humanoid_generic",
        "windup_s": 0.5, "contact_window": Vector2(0.5, 0.8),
        "recover_s": 0.7, "intensity": 1.0},
    # family default: a generic strike (unknown ability_id fallback)
    "seq.generic_strike": {"rig": "humanoid_generic",
        "windup_s": 0.3, "contact_window": Vector2(0.3, 0.5),
        "recover_s": 0.4, "intensity": 1.0},
    # the cold open's close (Ch14 §12b)
    "seq.stagger_heavy": {"rig": "humanoid_generic",
        "windup_s": 0.1, "contact_window": Vector2(0.1, 0.3),
        "recover_s": 0.6, "intensity": 1.0},
    "seq.flinch_small": {"rig": "humanoid_generic",
        "windup_s": 0.05, "contact_window": Vector2(0.05, 0.15),
        "recover_s": 0.2, "intensity": 0.6},
    "seq.fall_prone": {"rig": "humanoid_generic",
        "windup_s": 0.2, "contact_window": Vector2(0.2, 0.4),
        "recover_s": 0.0, "intensity": 1.0},
    # weapon family draws (combat_started fires draw_id per family)
    "seq.draw_sparker": {"rig": "humanoid_generic",
        "windup_s": 0.4, "contact_window": Vector2(0.4, 0.6),
        "recover_s": 0.3, "intensity": 0.9},
    "seq.stow_weapon": {"rig": "humanoid_generic",
        "windup_s": 0.3, "contact_window": Vector2(0.3, 0.45),
        "recover_s": 0.3, "intensity": 0.5},
    # interaction set (Ch14 §9): usepoint-facing, never gate the outcome
    "seq.bash_swing": {"rig": "humanoid_generic",
        "windup_s": 0.25, "contact_window": Vector2(0.25, 0.4),
        "recover_s": 0.3, "intensity": 1.0},
    "seq.slice_cut": {"rig": "humanoid_generic",
        "windup_s": 0.35, "contact_window": Vector2(0.35, 0.55),
        "recover_s": 0.4, "intensity": 1.0},
    "seq.repair_work": {"rig": "humanoid_generic",
        "windup_s": 0.2, "contact_window": Vector2(0.2, 0.3),
        "recover_s": 0.8, "intensity": 0.5},
    "seq.mine_recovery": {"rig": "humanoid_generic",
        "windup_s": 0.2, "contact_window": Vector2(0.2, 0.3),
        "recover_s": 0.5, "intensity": 0.5},
    # breakage variants (D-92 rev 2: intact-vs-broken debris — the roll
    # happened once, the shards merely obey)
    "seq.debris_intact": {"rig": "humanoid_generic",
        "windup_s": 0.0, "contact_window": Vector2(0.0, 0.2),
        "recover_s": 0.3, "intensity": 0.7},
    "seq.debris_broken": {"rig": "humanoid_generic",
        "windup_s": 0.0, "contact_window": Vector2(0.0, 0.3),
        "recover_s": 0.5, "intensity": 1.0},
    # lipsync's talk gesture is a sequence too (the jaw channel rides it)
    "seq.talk_gesture": {"rig": "humanoid_generic",
        "windup_s": 0.1, "contact_window": Vector2(0.1, 0.2),
        "recover_s": 0.1, "intensity": 0.4},
}

# ability/item -> sequence id (the by-id mapping AC-14.2's lint walks)
const ABILITY_SEQUENCE := {
    "ability.reignition": "seq.reignition_draw",
    "ability.basic_strike": "seq.generic_strike",
}

# weapon family -> draw_id (combat_started fires the equipped family's draw)
const WEAPON_DRAW := {
    "sparker": "seq.draw_sparker",
    "melee": "seq.generic_strike",
}

const FAMILY_DEFAULT := "seq.generic_strike"

var _cache: Dictionary = {}     # id -> AnimSequenceData instance

func sequence(id: String) -> AnimSequenceData:
    # resolution with fallback: unknown ids log and fall back to the family
    # default — an un-animated ability still plays (the sim never depended
    # on the animation in the first place)
    if _cache.has(id):
        return _cache[id]
    var data: Dictionary = SEQUENCES.get(id, {})
    if data.is_empty():
        push_warning("anim_registry: unknown sequence '%s' — family default" % id)
        data = SEQUENCES[FAMILY_DEFAULT]
    var seq = AnimSequenceData.new(StringName(id), StringName(String(data.get("rig", "humanoid_generic"))),
        float(data.get("windup_s", 0.0)),
        Vector2(float(data.get("contact_window", {}).x if data.get("contact_window", {}) != null else 0.0),
                float(data.get("contact_window", {}).y if data.get("contact_window", {}) != null else 0.0)),
        float(data.get("recover_s", 0.0)), float(data.get("intensity", 1.0)))
    _cache[id] = seq
    return seq

func sequence_for_ability(ability_id: String) -> AnimSequenceData:
    return sequence(String(ABILITY_SEQUENCE.get(ability_id, FAMILY_DEFAULT)))

func draw_for_weapon_family(family: String) -> AnimSequenceData:
    return sequence(String(WEAPON_DRAW.get(family, "seq.stow_weapon")) if WEAPON_DRAW.has(family) else FAMILY_DEFAULT)

func all_ids() -> Array:
    return SEQUENCES.keys()

# ---- choreography (D-121) ------------------------------------------------------

# id -> {steps: [{actor_slot, sequence_id, offset_s, mark?}]}
const CHOREOGRAPHY := {
    # the captain's fall (Ch14 §12b): three beats, one registry entry,
    # marks none (staging already parked them, D-107)
    "mutiny_captain_fall": {"steps": [
        {"actor_slot": "captain", "sequence_id": "seq.stagger_heavy", "offset_s": 0.0},
        {"actor_slot": "crew.*", "sequence_id": "seq.flinch_small", "offset_s": 0.3},
        {"actor_slot": "captain", "sequence_id": "seq.fall_prone", "offset_s": 1.1},
    ]},
    # the signature draw staged as choreography (a stunt is a stunt)
    "reignition_draw_stunt": {"steps": [
        {"actor_slot": "speaker", "sequence_id": "seq.reignition_draw", "offset_s": 0.0},
    ]},
}

func choreo(id: String) -> Dictionary:
    # resolution mirrors sequences: unknown ids return empty (the caller —
    # DM tag or cutscene step — logs and continues; the sim never cared)
    return CHOREOGRAPHY.get(id, {}).duplicate(true)

func choreo_ids() -> Array:
    return CHOREOGRAPHY.keys()

# ---- the mid-contact guard (D-124) ----------------------------------------------

var _active_windows: Array = []   # [{actor, seq_id, ends_at}] — wall-clock

func window_open(actor_id: String, now: float) -> bool:
    # the camera asks; it is not told. Any active contact window for the
    # actor blocks a cut until it closes or the FB-ANM-06 cap blends.
    for w in _active_windows:
        if String(w["actor"]) == actor_id and now <= float(w["ends_at"]):
            return true
    return false

func begin_contact(actor_id: String, seq_id: String, now: float) -> void:
    var seq := sequence(seq_id)
    _active_windows.append({"actor": actor_id, "seq_id": seq_id,
        "ends_at": now + seq.contact_window.y})

func sweep_expired(now: float) -> void:
    _active_windows = _active_windows.filter(func(w): return now <= float(w["ends_at"]))

func guard_decision(actor_id: String, now: float, cap_s: float) -> String:
    # "clear" | "hold" | "blend": a cut inside a contact window waits up to
    # the cap (FB-ANM-06), past which the camera BLENDS instead of cutting
    # — cinematic pace degrades gracefully rather than stuttering.
    if not window_open(actor_id, now):
        return "clear"
    for w in _active_windows:
        if String(w["actor"]) == actor_id:
            var remaining: float = float(w["ends_at"]) - now
            return "hold" if remaining <= cap_s else "blend"
    return "clear"

func reset() -> void:
    _active_windows.clear()
    _cache.clear()
