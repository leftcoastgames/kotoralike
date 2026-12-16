# anim_bridge.gd — the one-way mapping table (Ch14 §3; D-118)
# Event families -> response kinds, as DATA. The bridge reads the event
# stream and world-state reads (positions) and writes NOTHING: no intents, no
# sim calls (the valve's third proof — replays stay byte-identical with the
# bridge disabled, D-97's animation case). Nothing persists (AC-14.12 absence).
# Placeholder Phase 2: responses drive capsule_actor visual states; rigs/clips
# are Chapter 16's import pipeline. Reduced-flash swaps intensity, never info.
extends RefCounted

# the mapping table (Ch14 §3 — families from the spec's own table)
const TABLE := {
    "action_resolved": "ability_sequence",
    "telegraph_started": "windup_overlay",
    "damage_applied": "hit_reaction",
    "downed": "downed_pose",
    "revived": "get_up",
    "actor_died": "downed_pose",
    "combat_started": "weapon_draw",
    "combat_ended": "weapon_stow",
    "stance_changed": "idle_set_swap",
    "line_shown": "talk_gesture",
    # deliberately NONE (Ch14 §3): choice_flag_set, journal, meta, save_*, UI
}

const FAMILY_DEFAULT_SEQUENCE := "generic_strike"   # unknown ability fallback

var reduced_flash: bool = false       # gates intensity, never information
var enabled: bool = true

func response_for(event_name: String, ability_id: String = "") -> String:
    # Unknown ability in the registry at RUNTIME: family default + log —
    # an un-animated ability still plays because the sim never waited (Ch14 §3).
    if not enabled:
        return ""
    var kind: String = String(TABLE.get(event_name, ""))
    if kind == "":
        return ""
    if kind == "ability_sequence":
        var seq := _registry_sequence(ability_id)
        return seq if seq != "" else FAMILY_DEFAULT_SEQUENCE
    return kind

func _registry_sequence(_ability_id: String) -> String:
    # The choreography registry (D-121) is authoring data (Ch16 pipeline).
    # Phase 2 placeholder: empty — every ability rides the family default.
    return ""

func intensity_scale(tier: String) -> float:
    # FB-ANM-03 floor discipline: reduced-flash DIMS, never lengthens.
    var base := {"FAIL": 0.4, "SUCCESS": 0.7, "SUCCESS_PLUS": 1.0, "CRITICAL": 1.2}
    var v := float(base.get(tier, 0.7))
    return 0.5 * v if reduced_flash else v
