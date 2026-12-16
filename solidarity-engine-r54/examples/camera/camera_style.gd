# camera_style.gd — CameraStyle schema seed (spec Chapter 11 §4; D-99)
# Game-repo home: src/data/camera_style.gd. An area's camera feel is a data
# ref, not a script: AreaData.camera_style points here — the camerastyle.2da
# analog. Style families per §8: over-shoulder CLOSE (FB-CAM-05), FAR wide
# (behind_listener, FB-CAM-06), BOTH two-shot (lateral min(2.25*d, 4.0),
# FB-CAM-07); hard cut on speaker change (FB-CAM-08).
# R21 re-derivation (2026-11-23): the r20 export lacked this file; authored from the owning chapter.
class_name CameraStyle
extends Resource

@export var id: StringName                       # e.g. &"camera.style.docks"
@export var follow_defaults: Dictionary = {}     # M-02 measurement target (pending): {offset, lag, fov}

# Dialog shot families (§8) — parameters per FB-CAM-05..07.
@export var dialog_close: Dictionary = {}        # {eye_offset_max_m: 1.0} over-shoulder close
@export var dialog_far: Dictionary = {}           # {mode: "behind_listener"} wide
@export var dialog_two_shot: Dictionary = {}     # {lateral_rule: "min(2.25*distance, 4.0)"}
@export var cut_on_speaker_change: bool = true   # FB-CAM-08

# Combat framing (§7): widen_steps (FB-CAM-13) over the priority stack.
@export var combat_widen_steps: int = 1

# Room overrides blend on portal crossing (no cut) — the lint checks they
# reference rooms that exist in the area (Ch11 AC-11.3).
@export var room_overrides: Dictionary = {}      # {room_id: {blend_s: 0.35}}
