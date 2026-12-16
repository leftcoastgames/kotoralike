# capsule_actor.gd — the placeholder actor (Ch14 §8 model hooks, D-123)
# Engine-generated geometry is an engine asset, not player-facing art (THE-SPIRE
# standing rules; D-137). A capsule + facing wedge with an event-driven visual
# state machine: idle (stance-mooded tint), windup, strike, hit, downed, dead,
# flourish (X — the grey-box weapon twirl: the wedge spins a full turn).
# The SIM never waits on any of it (Ch14 §5 — property-tested in the suite).
# Position is a world-state read (locomotion never quantized, Ch1 §3).
# MODEL FACING (r47): the whole rig yaws toward its own frame-to-frame
# displacement at FB-MOV-08's turn rate (demo value 12 rad/s — [M] pending),
# and a programmatic FRONT/RIGHT/BACK/LEFT word ring makes the facing
# readable from any angle (the testable facing bit — E-180).
extends Node3D

const TURN_RATE := 12.0        # rad/s demo value (FB-MOV-08 [M] pending)
const FLOURISH_S := 0.5        # one full wedge revolution

var actor_id: String = ""
var display_name: String = ""
var visual_state: String = "idle"        # idle|windup|strike|hit|downed|dead|flourish
var state_age: float = 0.0
var stance_tint: int = 0                  # the stance made visible (Ch14 §4)
var selection_highlight: bool = false
var facing_yaw: float = 0.0               # the model's current yaw (radians)

var _body: MeshInstance3D
var _wedge: MeshInstance3D
var _label: Label3D
var _last_pos: Vector3

func setup(p_actor_id: String, p_display: String, p_position: Vector3, party: bool) -> void:
    # r52/E-209: setup() is called BEFORE add_child() at the call sites
    # (the capsule exists, then enters the tree) — global_position is
    # empty there. Seed the local transform instead; the tree entry
    # makes it global for free.
    actor_id = p_actor_id
    display_name = p_display
    position = p_position
    _last_pos = p_position
    # capsule body
    var cap := CapsuleMesh.new()
    cap.radius = 0.4
    cap.height = 1.8
    _body = MeshInstance3D.new()
    _body.mesh = cap
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.25, 0.45, 0.8) if party else Color(0.8, 0.3, 0.28)
    _body.material_override = mat
    _body.position = Vector3(0, 0.9, 0)
    add_child(_body)
    # facing wedge
    var wedge := PrismMesh.new()
    wedge.size = Vector3(0.3, 0.5, 0.3)
    _wedge = MeshInstance3D.new()
    _wedge.mesh = wedge
    var wmat := StandardMaterial3D.new()
    wmat.albedo_color = Color(1, 0.9, 0.3)
    _wedge.material_override = wmat
    _wedge.position = Vector3(0, 0.9, 0.5)
    add_child(_wedge)
    # overhead label (nameplate hook; Ch2 §9 nameplate is the HUD's, this is world-space)
    _label = Label3D.new()
    _label.text = p_display
    _label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    _label.position = Vector3(0, 2.3, 0)
    _label.modulate = Color(0.9, 0.9, 0.95)
    _label.font_size = 48
    add_child(_label)
    # the facing word ring (E-180): four programmatic TextMesh words on the
    # capsule surface, FRONT on local +Z (the wedge's side) and the rest
    # every 90°. They yaw with the rig, so "FRONT" always names the facing.
    # r50: LEFT/RIGHT were mirrored — a right-handed rig facing +Z keeps its
    # RIGHT hand at −X (the user's display check)
    _add_facing_word("FRONT", 0.0)
    _add_facing_word("RIGHT", -PI * 0.5)
    _add_facing_word("BACK", PI)
    _add_facing_word("LEFT", PI * 0.5)

func _add_facing_word(word: String, yaw: float) -> void:
    var tm := TextMesh.new()
    tm.text = word
    tm.font_size = 48
    tm.pixel_size = 0.004
    tm.depth = 0.01
    var mi := MeshInstance3D.new()
    mi.mesh = tm
    mi.position = Vector3(sin(yaw) * 0.48, 1.1, cos(yaw) * 0.48)
    mi.rotation.y = yaw       # TextMesh reads from local +Z; yaw aims it outward
    add_child(mi)

func set_visual_state(s: String) -> void:
    visual_state = s
    state_age = 0.0

func _process(delta: float) -> void:
    state_age += delta
    if _body == null:
        return
    # model facing (E-180): yaw toward this frame's displacement at the
    # FB-MOV-08 demo turn rate; standstill keeps the last facing
    var disp := global_position - _last_pos
    _last_pos = global_position
    disp.y = 0.0
    if disp.length() > 0.0005:
        var target := atan2(disp.x, disp.z)
        rotation.y = rotate_toward(rotation.y, target, TURN_RATE * delta)
        facing_yaw = rotation.y
    var mat: StandardMaterial3D = _body.material_override
    var base := Color(0.25, 0.45, 0.8) if mat.albedo_color.b > 0.5 else Color(0.8, 0.3, 0.28)
    # stance mood tint (Ch14 §4: combat idles are the stance made visible)
    if stance_tint == 2:
        base = base.darkened(0.25)
    elif stance_tint == 1:
        base = base.lightened(0.08)
    match visual_state:
        "windup":
            base = base.lerp(Color(1.0, 0.75, 0.2), 0.5)
        "strike":
            base = base.lerp(Color(1.0, 0.45, 0.1), 0.7)
        "hit":
            base = base.lerp(Color(1.0, 0.25, 0.2), 0.6)
        "downed", "dead":
            base = Color(0.3, 0.3, 0.33)
    # selection highlight ring (Ch2 §9: world-space highlight moves WITH the frame)
    if selection_highlight:
        base = base.lerp(Color(0.35, 1.0, 0.55), 0.35)
    mat.albedo_color = base
    # simple pose lerp: downed/dead tilt the capsule
    var target_h := 0.9 if (visual_state == "downed" or visual_state == "dead") else 0.9
    var tilt := 1.2 if (visual_state == "downed" or visual_state == "dead") else 0.0
    _body.position = _body.position.lerp(Vector3(0, target_h, 0), clampf(delta * 8.0, 0, 1))
    _body.rotation = _body.rotation.lerp(Vector3(tilt, _body.rotation.y, 0), clampf(delta * 6.0, 0, 1))
    # strike lunge: forward nudge while state is fresh
    var lunge := 0.35 * exp(-state_age * 6.0) if visual_state == "strike" else 0.0
    scale = Vector3(1, 1, 1)
    _wedge.position = Vector3(0, 0.9, 0.5 + lunge)
    # flourish (E-181): the grey-box weapon twirl — one full wedge revolution
    # over FLOURISH_S, then back to idle. The real flourish is a Ch14 asset.
    if visual_state == "flourish":
        if state_age < FLOURISH_S:
            _wedge.rotation.y = TAU * (state_age / FLOURISH_S)
        else:
            _wedge.rotation.y = 0.0
            visual_state = "idle"
