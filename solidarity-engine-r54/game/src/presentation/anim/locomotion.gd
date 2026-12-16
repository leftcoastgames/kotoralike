# locomotion.gd — one AnimationTree for every actor that moves (Ch14 §4,
# D-119): leader, followers on trail anchors, creatures under idle/active
# regimes, NPCs on authored patrols, actors traveling to cutscene marks.
# A 1D BlendSpace over the speed ratio current/runSpeed with the walk/run
# crossover at FB-MOV-04 (animSpeed > 0.75, the KotOR rule) and crossfades
# at FB-ANM-01. The ratio comes from the same nav-target velocities the
# movement systems already compute — no per-character locomotion code
# exists anywhere (AC-14.3's arch test).
#
# This is the stateless controller core: given a speed ratio it yields the
# blend, state, and crossfade the tree applies. Head tracking (FB-MOV-07
# limits) and idle breathing (FB-ANM-02) ride the same read-only surface.
extends RefCounted

const CROSSOVER := 0.75      # FB-MOV-04 (the KotOR walk/run rule)
const CROSSFADE_S := 0.2     # FB-ANM-01
const IDLE_VARIATION_S := 12.0   # FB-ANM-02 (idle additives cycle)
const HEAD_LIMITS := {"horizontal": 0.5236, "vertical": 1.0472}  # FB-MOV-07

var _last_state: Dictionary = {}    # actor_id -> state name (crossfade edge)

# ---- the one blend ----------------------------------------------------------------

func speed_ratio(current: float, run_speed: float) -> float:
    if run_speed <= 0.0:
        return 0.0
    return clampf(current / run_speed, 0.0, 1.0)

func state_for(ratio: float) -> String:
    # three states on the 1D blend: idle, walk, run — the crossover is the
    # authored constant, never a per-character tuning
    if ratio <= 0.0:
        return "Idle"
    if ratio > CROSSOVER:
        return "Run"
    return "Walk"

func blend_for(ratio: float) -> Dictionary:
    # the BlendSpace position + state + crossfade the tree consumes
    var state := state_for(ratio)
    var blend_pos: float = ratio       # 1D position = the ratio itself
    var crossfade: float = CROSSFADE_S
    return {"state": state, "blend_pos": blend_pos, "crossfade_s": crossfade}

func step(actor_id: String, current_speed: float, run_speed: float) -> Dictionary:
    # one actor's per-frame locomotion read: state change triggers the
    # crossfade, same-state motion is a pure blend update
    var ratio := speed_ratio(current_speed, run_speed)
    var out := blend_for(ratio)
    out["ratio"] = ratio
    out["state_changed"] = String(_last_state.get(actor_id, "")) != out["state"]
    _last_state[actor_id] = out["state"]
    return out

# ---- idle breathing (FB-ANM-02) ------------------------------------------------------

func idle_variant(actor_id: String, time_s: float, authored_count: int) -> int:
    # cycles authored idle additives per rig — weight shifts, tool fidgets —
    # never mid-motion (call only when the state is Idle)
    if authored_count <= 0:
        return -1
    var cycle := int(time_s / IDLE_VARIATION_S)
    return (cycle + actor_id.hash()) % authored_count if actor_id != "" else cycle % authored_count

# ---- head tracking (FB-MOV-07 limits) --------------------------------------------------

func head_gaze(current_facing: Vector3, toward_target: Vector3, speaker_active: bool) -> Dictionary:
    # turns gazes toward the current speaker during Dialog and the leader
    # during formation follow — a presentation read, zero sim writes. The
    # rotation is CLAMPED to the authored limits (never exorcist necks).
    if not speaker_active:
        return {"yaw": 0.0, "pitch": 0.0, "tracking": false}
    var to_target := toward_target - current_facing
    var yaw: float = clampf(atan2(to_target.x, to_target.z),
        -HEAD_LIMITS["horizontal"], HEAD_LIMITS["horizontal"])
    var pitch: float = clampf(atan2(to_target.y, Vector2(to_target.x, to_target.z).length()),
        -HEAD_LIMITS["vertical"], HEAD_LIMITS["vertical"])
    return {"yaw": yaw, "pitch": pitch, "tracking": true}

# ---- culling (FB-MOV-06 distance) -------------------------------------------------------

func should_cull(distance: float, cull_distance: float = 50.0) -> bool:
    # animation culling rides the movement system's distance constant —
    # far actors hold their last pose instead of ticking skeletons
    return distance > cull_distance

# ---- travel-to-mark (ChoreoData's locomotion handoff) ------------------------------------

const MARK_RADIUS := 0.5     # settle tolerance (D-107's restore-or-ratify)

func travel_to_mark(from: Vector3, mark: Vector3, speed: float, dt: float) -> Dictionary:
    # a choreo step with a mark walks the actor there through THIS system
    # (one locomotion, no cutscene-local movement code). The settled
    # position restores on cutscene end or ratifies via relocate.
    var to_mark := mark - from
    var dist: float = to_mark.length()
    if dist <= MARK_RADIUS:
        return {"position": from, "arrived": true, "ratio": 0.0}
    var step_v := to_mark.normalized() * speed * dt
    if step_v.length() >= dist:
        return {"position": mark, "arrived": true, "ratio": speed_ratio(speed, speed)}
    return {"position": from + step_v, "arrived": false,
        "ratio": speed_ratio(speed, maxf(speed, 0.001))}

func reset() -> void:
    _last_state.clear()
