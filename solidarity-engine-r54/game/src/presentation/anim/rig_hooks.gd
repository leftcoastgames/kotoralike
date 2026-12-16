# rig_hooks.gd — the ONE named hook vocabulary (Ch14 §8, D-123 rev 2):
# standardized on the KotOR reference slot language — one hook per Chapter 7
# slot plus hook_mouth (the lipsync anchor). CLOSED by lint (ch14 set): an
# attachment referencing a hook outside the vocabulary fails the build.
#
# Rigs animate, attachments ride: a helmet never has its own
# AnimationPlayer — the head bone carries it. Equip/unequip attach and
# detach without rig reloads (AC-14.8); two-handed and off-hand states are
# rig-level flags the bridge sets from equipment events.
extends RefCounted

# the closed vocabulary (D-123 rev 2): Chapter 7's 9-slot table maps
# slot -> hook one-to-one, plus the lipsync anchor
const HOOKS := [
    "hook_head", "hook_body", "hook_hands",
    "hook_left_arm", "hook_right_arm",
    "hook_implant", "hook_belt",
    "hook_left_weapon", "hook_right_weapon",
    "hook_mouth",
]

# Chapter 7 slot -> hook (one-to-one; the lint asserts the mapping is total)
const SLOT_TO_HOOK := {
    "head": "hook_head",
    "body": "hook_body",
    "hands": "hook_hands",
    "arms": "hook_right_arm",     # default arm; off-hand flags below
    "implant": "hook_implant",
    "belt": "hook_belt",
    "weapon": "hook_right_weapon",
}

const RIG_FLAGS := ["two_handed", "off_hand"]   # bridge-set, not authored

static func hook_for_slot(slot: String) -> String:
    return String(SLOT_TO_HOOK.get(slot, ""))

static func is_valid_hook(hook: String) -> bool:
    return HOOKS.has(hook)

static func vocabulary() -> Array:
    return HOOKS.duplicate(true)

# an attachment: {item_id, hook} — attach/detach is idempotent per hook
static func attach(attachments: Dictionary, item_id: String, hook: String) -> bool:
    # returns false (and attaches nothing) on an out-of-vocabulary hook —
    # the closed set has no silent fallback
    if not is_valid_hook(hook):
        return false
    attachments[hook] = item_id
    return true

static func detach(attachments: Dictionary, hook: String) -> bool:
    if not is_valid_hook(hook) or not attachments.has(hook):
        return false
    attachments.erase(hook)
    return true

static func rig_flags_for(attachments: Dictionary) -> Dictionary:
    # two-handed when both weapon hooks carry the same item; off-hand when
    # the left carries and the right does not — the POSE is a presentation
    # consequence of the equipment facts (the sim's choose-better selector
    # is Chapter 7's rule, not ours)
    var flags: Dictionary = {}
    var left = attachments.get("hook_left_weapon", "")
    var right = attachments.get("hook_right_weapon", "")
    flags["two_handed"] = left != "" and String(left) == String(right)
    flags["off_hand"] = left != "" and String(left) != String(right)
    return flags
