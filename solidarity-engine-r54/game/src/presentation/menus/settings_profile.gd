# settings_profile.gd — the D-96 settings profile: one versioned resource
# persisted in saves (Ch13 §10, D-116: in-save and authoritative; a boot
# cache seeds new games without overwriting a loaded character's settings),
# HOT-APPLIED — no setting waits for a restart (AC-9.9).
#
# Fields per Ch10 §13: input remaps per device + hold-vs-toggle per binding
# (FB-INP-13) · TTS (enable, terse/verbose register, rate) · subtitles
# (size, background opacity, speaker-color; auto-advance vs press-to-continue
# — D-130 rev 2 default: reading-paced auto-advance, click always works) ·
# vision (UI scale 75–150% FB-UI-05, high-contrast, colorblind palette,
# reduced flash) · gameplay (difficulty D-23, tactical auto-pause FB-CLK-09,
# command latency 0/1 tick FB-CLK-08). Defaults ship accessible (D-21).
extends RefCounted

const SCHEMA_VERSION := 1

# TTS register keys (D-95): the two narration profiles
const REGISTERS := ["terse", "verbose"]

const DEFAULTS := {
    # input (remaps live on InputRouter's map; the profile records them)
    "hold_bindings": {},                 # action -> "hold"|"toggle"
    # tts
    "tts_enabled": true,
    "tts_register": "terse",
    "tts_rate": 1.0,                     # 0.5–2.0
    # subtitles
    "subtitle_size": 1.0,                # 0.75–1.5 multiplier
    "subtitle_bg_opacity": 0.7,
    "speaker_color": true,
    "dialogue_auto_advance": true,       # D-130 rev 2 default
    # vision
    "ui_scale": 1.0,                     # 0.75–1.5 (FB-UI-05)
    "high_contrast": false,
    "colorblind_palette": "standard",    # standard | deuter | trit
    "reduced_flash": false,
    # gameplay
    "difficulty": "standard",            # story | standard | hard (D-23)
    "tactical_autopause": true,          # FB-CLK-09
    "command_latency_ticks": 0,          # 0|1 (FB-CLK-08)
}

var fields: Dictionary = DEFAULTS.duplicate(true)

signal field_changed(key: String, value: Variant)   # narrated (the settings
                                                    # screen obeys D-95 too)

func get_field(key: String, default: Variant = null) -> Variant:
    return fields.get(key, default)

func set_field(key: String, value: Variant) -> bool:
    # hot-apply entry: validates + clamps + emits. Returns false (and
    # changes nothing) on an unknown key or out-of-range value — AC-9.9's
    # "no restart" is pointless if garbage gets in.
    if not DEFAULTS.has(key):
        return false
    var v: Variant = _validate(key, value)
    if v == null:
        return false
    fields[key] = v
    field_changed.emit(key, v)
    return true

func _validate(key: String, value: Variant) -> Variant:
    # every field's clamp rule; null = rejected
    match key:
        "tts_register":
            return value if REGISTERS.has(String(value)) else null
        "tts_rate":
            var r := float(value)
            return clampf(r, 0.5, 2.0) if r >= 0.5 and r <= 2.0 else null
        "subtitle_size":
            var s := float(value)
            return clampf(s, 0.75, 1.5) if s >= 0.75 and s <= 1.5 else null
        "subtitle_bg_opacity":
            return clampf(float(value), 0.0, 1.0)
        "ui_scale":
            var u := float(value)
            return clampf(u, 0.75, 1.5) if u >= 0.75 and u <= 1.5 else null
        "colorblind_palette":
            return value if ["standard", "deuter", "trit"].has(String(value)) else null
        "difficulty":
            return value if ["story", "standard", "hard"].has(String(value)) else null
        "tactical_autopause":
            return bool(value)
        "dialogue_auto_advance":
            return bool(value)
        "speaker_color":
            return bool(value)
        "tts_enabled":
            return bool(value)
        "high_contrast":
            return bool(value)
        "reduced_flash":
            return bool(value)
        "command_latency_ticks":
            return int(value) if int(value) in [0, 1] else null
        "hold_bindings":
            return value if value is Dictionary else null
        _:
            return null

func reset_to_defaults() -> void:
    fields = DEFAULTS.duplicate(true)
    for k in fields:
        field_changed.emit(k, fields[k])

# ---- persistence (D-116) --------------------------------------------------------

func dump() -> Dictionary:
    return {"schema_version": SCHEMA_VERSION, "fields": fields.duplicate(true)}

func restore(state: Dictionary) -> void:
    # load applies THAT save's profile verbatim (D-116: the boot cache never
    # overwrites a character's settings); unknown keys from newer schemas are
    # dropped, missing keys keep current values (older saves)
    var f: Dictionary = state.get("fields", {})
    for k in f:
        if DEFAULTS.has(k):
            var v: Variant = _validate(k, f[k])
            if v != null:
                fields[k] = v
