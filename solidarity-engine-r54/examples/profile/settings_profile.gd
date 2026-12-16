# settings_profile.gd — the settings profile schema seed (spec Chapter 10 §13; D-96)
# Game-repo home: src/data/settings_profile.gd. One versioned resource,
# persisted in-save and authoritative (Ch13 §10): loading a save applies its
# profile verbatim; new games seed from the boot cache of the last applied
# profile. Fields per Ch10 §13 + Ch9 §12–13.
# R21 re-derivation (2026-11-23): the r20 export lacked this file; authored from the owning chapter.
class_name SettingsProfile
extends Resource

@export var schema_version: int = 1

# Gameplay (Ch9 §12): difficulty D-23 · tactical auto-pause (FB-CLK-09) ·
# command latency 0/0.5/1 tick (FB-CLK-08) · dialogue auto-advance vs press.
@export var difficulty: int = 1                 # 0 story / 1 standard / 2 tactical
@export var tactical_autopause: bool = true
@export var command_latency_ticks: float = 0.5   # R21 default
@export var dialogue_auto_advance: bool = false

# Narration & accessibility (D-21/D-29/D-95): narration register (terse/verbose),
# TTS rate, earcone pairs, remaps (full runtime all devices, FB-INP-11).
@export var narration_register: int = 0         # 0 terse / 1 verbose
@export var tts_rate: float = 1.0
@export var remaps: Dictionary = {}              # device -> action -> event
@export var narration_templates_version: int = 1

# Comfort (Ch11 §14): zoom_step and friends — camera comfort fields.
@export var comfort: Dictionary = {}            # {zoom_step: 4, head_bob: false, ...}

# UI (Ch9 §13): ui_scale within FB-UI-05's 0.75–1.5.
@export var ui_scale: float = 1.0
