# sfx_cue.gd — one SFX cue, schema seed (spec Chapter 15 §6; D-128)
# Game-repo home: src/data/sfx_cue.gd. Cues are DATA keyed by event (and by
# content id where item/ability data names one) — the audio twin of Chapter
# 14's bridge table. The registry is the ONLY timing source for impacts: an
# impact-family cue schedules against AnimSequenceData.contact_window in the
# ONE animation registry ("one registry, both consumers") — the sparker crack
# IS the window; neither layer commands the other. Positional cues emit at
# WORLD positions (camera-agnostic, Chapter 11: cues never assume framing).
class_name SfxCue
extends Resource

var id: StringName                    # e.g. &"sfx.reignition_sparker"
var bus: StringName = &"SFX"          # SFX | UI | Music (stingers) | Ambience (loops)

# Variant set keyed by intensity tier — the SAME tier data the animation
# bridge reads (one intensity field, two consumers); reduced-flash dims the
# variant choice, never the length (comfort: presence, never facts).
var streams_by_tier: Dictionary = {}  # {"BASE": <stream>, "MOS_3_5": <stream>, ...}
var positional: bool = true           # world-position emitters; false = UI/2D
var loop: bool = false                # equipment loops live on Ambience (§7)

# Cue discipline (D-131): concurrent-instance cap FB-AUD-06, retrigger
# replaces stacks instead of machine-gunning, cull reuses FB-MOV-06 distance.
var rate_cap: int = 3                 # FB-AUD-06 default
var retrigger_policy: StringName = &"replace_oldest"

# Impact-family cues sync to the one registry instead of carrying their own
# timing: sync_sequence names the AnimSequenceData id whose contact_window
# this cue lands in. A second timing source is a lint failure.
var sync_sequence: StringName = &""   # e.g. &"seq.reignition_draw"
