# camera_service.gd — the D-98 priority stack as PURE MATH (Ch11 §3-§12)
# The camera is the cleanest valve proof: inputs are events + input devices;
# the output is a viewport transform nothing in the sim reads back. This
# service computes framing WITHOUT a viewport (AC-11.13 headless), and the
# rendered camera_host.gd applies the transform to the real Camera3D.
# Layers (highest wins, exactly one owner per frame):
#   6 MANUAL (orbit/zoom offset — EXPLORE/combat only) · 5 CUTSCENE (shot
#   lists) · 4 DIALOG (node # cam: families) · 3 COMBAT (zoom widen) ·
#   2 AREA (CameraStyle, portal-blended) · 1 FOLLOW (leader anchor — base).
extends RefCounted

# FB-CAM constants (the feel bible's block — [M] items are authored until
# measured, per the recipe discipline)
const FB_CAM_01 := 4.5          # follow distance (style-scaled)
const FB_CAM_04 := 0.6          # lateral shoulder bias [M]
const FB_CAM_08_CUT := true     # speaker change cuts hard
const FB_CAM_11 := 1.0          # manual offset ease-back (s) on movement
const FB_CAM_12_STEPS := 4      # discrete zoom steps
const FB_CAM_13_WIDEN := 1      # combat widen: one zoom step

# the six layers
const L_FOLLOW := 1
const L_AREA := 2
const L_COMBAT := 3
const L_DIALOG := 4
const L_CUTSCENE := 5
const L_MANUAL := 6

var game_state: String = "EXPLORATION"
var in_combat: bool = false
var dialog_active: bool = false
var cutscene_active: bool = false
var cold_open: bool = false
var manual_orbit: float = 0.0        # yaw offset, radians
var manual_zoom_step: int = 0        # 0..3 (persistent — rides the profile)
var manual_decay_timer: float = 0.0  # counts up while the leader moves
var orbit_ease_back: bool = true     # FB-CAM-11: orbit decays on movement (demo rigs set false — E-179)
var combat_widen_applied: bool = false
var area_style: Dictionary = {}       # the current CameraStyle (D-99)
var room_style_override: Dictionary = {}
var blend_t: float = 1.0             # current blend position (1 = settled)
var blend_from: Dictionary = {}      # parameters blending FROM
var blend_to: Dictionary = {}        # parameters blending TO
var blend_speed: float = 3.0         # 1/s (FB-CAM smoothing class)
var letterbox_on: bool = false
var last_speaker: String = ""
var current_shot: Dictionary = {}     # active dialog/cutscene shot

func resolve_owner_layer() -> int:
    # the pure resolution table (AC-11.2): deterministic and TOTAL — every
    # state has exactly one owner.
    if cutscene_active:
        return L_CUTSCENE            # MANUAL suppressed (D-100)
    if dialog_active:
        return L_DIALOG              # MANUAL suppressed
    if game_state == "MENU" or game_state == "TACTICAL":
        return L_AREA                 # frozen world camera (§10): area style holds
    return L_MANUAL if _manual_live() else (L_COMBAT if in_combat else L_AREA)

func _manual_live() -> bool:
    # orbit/zoom offsets apply ONLY in EXPLORE/combat (D-100); suppressed in
    # Dialog/Cutscene; the offset persists while stationary, eases back over
    # FB-CAM-11 once the leader moves (the decay timer drives the easing)
    if game_state != "EXPLORATION" and not in_combat:
        return false
    if manual_orbit == 0.0 and manual_zoom_step == 0:
        return false
    return true

func effective_zoom_steps() -> int:
    # zoom = the persistent step + the combat widen under it (D-101: the
    # widen applies to the baseline, manual rides ON TOP)
    var base: int = manual_zoom_step
    if combat_widen_applied:
        base += FB_CAM_13_WIDEN
    return clampi(base, 0, FB_CAM_12_STEPS + 1)

func on_combat_started() -> void:
    # widen one step (FB-CAM-13); no target-framing assist exists (§7)
    in_combat = true
    combat_widen_applied = true

func on_combat_ended(outcome: String) -> void:
    # revert at VICTORY; on WIPE the world camera freezes with the menus
    in_combat = false
    if outcome == "VICTORY":
        combat_widen_applied = false

# ---- follow math (Ch11 §5; FB-CAM-01/03/04/10) --------------------------------

func follow_target(leader_position: Vector3, leader_moving: bool, dt: float) -> Dictionary:
    # the FOLLOW layer's framing: distance/pitch/height from the AREA style,
    # lateral shoulder bias FB-CAM-04, zoom steps as discrete distance
    # multipliers. Manual orbit offsets the yaw; when the leader moves, the
    # orbit eases back over FB-CAM-11 (the decay timer drives it) unless the
    # rig opted out (orbit_ease_back = false, E-179: the orbit persists until
    # the player orbits again).
    if leader_moving and orbit_ease_back:
        manual_decay_timer += dt
    else:
        manual_decay_timer = 0.0
    var orbit: float = manual_orbit
    if manual_decay_timer > 0.0:
        # ease-back: linear over FB_CAM_11 seconds to zero
        var k: float = clampf(manual_decay_timer / FB_CAM_11, 0.0, 1.0)
        orbit = manual_orbit * (1.0 - k)
    var estyle: Dictionary = _effective_style()
    var dist: float = float(estyle.get("distance", FB_CAM_01)) * _zoom_multiplier()
    var pitch: float = float(estyle.get("pitch", 0.55))
    var height: float = float(estyle.get("height", 2.2))
    var yaw: float = float(estyle.get("viewangle", 0.0)) + orbit
    var offset := Vector3(sin(yaw) * cos(pitch) * dist,
                          sin(pitch) * dist + height,
                          cos(yaw) * cos(pitch) * dist)
    offset.x += FB_CAM_04         # the lateral shoulder bias
    return {"camera_position": leader_position + offset,
            "look_at": leader_position + Vector3(0, 1.4, 0),
            "layer": resolve_owner_layer()}

func _zoom_multiplier() -> float:
    return 1.0 - 0.12 * effective_zoom_steps()

func follow_with_collision(leader_position: Vector3, desired: Vector3,
        ray_hit: Variant, hit_point: Vector3) -> Vector3:
    # FB-CAM-03 (locked behavior): pull in to the obstruction point, restore
    # on clear — never show through walls. ray_hit null = clear.
    if ray_hit == null:
        return desired
    var to_desired: Vector3 = desired - leader_position
    var to_hit: Vector3 = hit_point - leader_position
    if to_desired.length() > to_hit.length():
        # pull in toward the OBSTRUCTION point (a hair short of the wall) —
        # along the hit ray, so the pull-in never overshoots the wall
        var hit_len: float = to_hit.length()
        var safe_len: float = maxf(0.5, hit_len - 0.3)
        var safe: Vector3 = leader_position + to_hit.normalized() * safe_len
        return safe
    return desired

# ---- area styles (D-99) --------------------------------------------------------

func apply_area_style(style: Dictionary) -> void:
    # an area load is ALWAYS a cut (§10) — no blend across a world boundary
    area_style = style.duplicate(true)
    room_style_override = {}
    blend_t = 1.0
    blend_from = {}
    blend_to = {}

func apply_room_style(style: Dictionary) -> void:
    # portal crossing BLENDS to the room's style (never a cut — walking
    # through a door shouldn't snap the world, §4). Capture the CURRENT
    # effective style BEFORE the override lands, or from==to.
    blend_from = _effective_style().duplicate(true)
    room_style_override = style.duplicate(true)
    blend_to = style.duplicate(true)
    blend_t = 0.0

func _effective_style() -> Dictionary:
    if not room_style_override.is_empty() and blend_t >= 1.0:
        return room_style_override
    if blend_t < 1.0:
        # blend interpolation between styles (pure math, AC-11.3's blend leg)
        var out: Dictionary = {}
        for k in ["distance", "pitch", "height", "viewangle"]:
            out[k] = lerp(float(blend_from.get(k, FB_CAM_01 if k == "distance" else 0.0)),
                          float(blend_to.get(k, 0.0)), blend_t)
        return out
    return area_style

func tick_blend(dt: float) -> void:
    blend_t = minf(1.0, blend_t + blend_speed * dt)

# ---- dialogue shots (D-102; FB-CAM-05..08) --------------------------------------

const CAM_FAMILIES := ["CLOSE", "FAR", "BOTH"]

func dialog_shot(family: String, speaker: String, participants: Dictionary) -> Dictionary:
    # the three families over conversation participants; speaker change cuts
    # HARD (FB-CAM-08 — the only mandatory cut in the game); same-speaker
    # transitions blend. Anchors: leader, NPC, present actives, usepoints.
    var cut := speaker != last_speaker     # FB-CAM-08
    last_speaker = speaker
    var shot: Dictionary = {"family": family, "cut": cut, "speaker": speaker}
    match family:
        "CLOSE":
            # over-the-shoulder, eye offset ≤ 1.0 m toward the speaker
            shot["anchor"] = participants.get(speaker, Vector3.ZERO)
            shot["eye_offset"] = Vector3(0.9, 0, 0)      # toward the speaker, ≤ 1.0 m
            shot["distance"] = 1.6
        "FAR":
            # behind the listener, both subjects framed
            var listener: String = String(participants.get("listener", ""))
            shot["anchor"] = participants.get(listener, Vector3.ZERO)
            shot["eye_offset"] = Vector3(0, 0, 1.2)
            shot["distance"] = 3.4
        "BOTH":
            # side-on two-shot; lateral = min(2.25 × distance, 4.0 m)
            var leader_pos: Vector3 = participants.get("leader", Vector3.ZERO)
            var npc_pos: Vector3 = participants.get("npc", Vector3.ZERO)
            var d: float = leader_pos.distance_to(npc_pos)
            shot["anchor"] = (leader_pos + npc_pos) * 0.5
            shot["lateral"] = minf(2.25 * d, 4.0)
            shot["distance"] = maxf(d * 0.9, 2.2)
        _:
            # the default when no tag is present: BOTH
            shot["family"] = "BOTH"
            var leader_pos2: Vector3 = participants.get("leader", Vector3.ZERO)
            var npc_pos2: Vector3 = participants.get("npc", Vector3.ZERO)
            shot["anchor"] = (leader_pos2 + npc_pos2) * 0.5
            shot["distance"] = maxf(leader_pos2.distance_to(npc_pos2) * 0.9, 2.2)
    current_shot = shot
    return shot

# ---- the sequencer API (Ch12's side of the fence, §9) ---------------------------

func play_shot_list(shots: Array) -> Dictionary:
    # a shot is {framing (FB-CAM-05..07 family | free angle), duration,
    # transition: CUT | BLEND} — while a list plays, the rig reports CUTSCENE
    # ownership with MANUAL suppressed; COLD_OPEN lists are input-locked.
    cutscene_active = true
    current_shot = shots[0].duplicate(true) if not shots.is_empty() else {}
    return {"ownership": L_CUTSCENE, "shots": shots.duplicate(true)}

func end_shot_list() -> void:
    cutscene_active = false
    current_shot = {}

# ---- letterbox (Ch5 §10 rides Dialog entry/exit; Ch12 §8's ease) -----------------

func set_letterbox(on: bool) -> void:
    letterbox_on = on

# ---- the comfort suite's state surface (D-103/AC-11.12: hot-applied later) ------

var comfort := {"zoom_step": 1, "look_ahead": false, "smoothing": true,
    "steady_cam": true, "fov": 65.0}
var anim_registry = null      # the mid-contact guard's owner (D-124)
var _guard_clock := 0.0

func comfort_fields() -> Dictionary:
    # the profile's camera entries (Ch13 carries them): zoom_step persists
    # across area transitions; defaults are comfort-first (look-ahead off)
    var out: Dictionary = comfort.duplicate(true)
    out["zoom_step"] = manual_zoom_step
    return out

func apply_comfort(profile_fields: Dictionary) -> void:
    # AC-11.12: FOV slider, smoothing toggle, steady-cam, and shake-via-
    # reduced-flash all HOT-APPLY from the profile (D-96) — no restart.
    # Camera shake rides reduced_flash: one switch silences shake, flashes,
    # and strobes together (nobody should meet them separately).
    if profile_fields.has("fov"):
        comfort["fov"] = clampf(float(profile_fields["fov"]), 50.0, 100.0)
    if profile_fields.has("smoothing"):
        comfort["smoothing"] = bool(profile_fields["smoothing"])
    if profile_fields.has("steady_cam"):
        comfort["steady_cam"] = bool(profile_fields["steady_cam"])
    if profile_fields.has("zoom_step"):
        manual_zoom_step = clampi(int(profile_fields["zoom_step"]), 0, 3)

func bind_anim_registry(registry) -> void:
    # D-124: the camera asks the bridge before cutting; the bridge answers
    # clear/hold/blend — the strike's contact window is sacred
    anim_registry = registry

func guard_before_cut(actor_id: String, cap_s: float = 0.4) -> String:
    # FB-ANM-06 cap: past it the camera BLENDS instead of cutting —
    # cinematic pace degrades gracefully rather than stuttering
    if anim_registry == null or not anim_registry.has_method("guard_decision"):
        return "clear"
    return String(anim_registry.guard_decision(actor_id, _guard_clock, cap_s))

func advance_guard_clock(dt: float) -> void:
    _guard_clock += dt
    if anim_registry != null and anim_registry.has_method("sweep_expired"):
        anim_registry.sweep_expired(_guard_clock)
