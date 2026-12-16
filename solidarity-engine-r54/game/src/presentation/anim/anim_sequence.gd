# anim_sequence.gd — the ONE timing source (Ch14 §5, D-120): every ability
# sequence is data {windup, contact_window, recover} whose authored frames
# land inside the round machine's staging delay and telegraph span. Audio
# reads the SAME registry for impact-cue scheduling (Ch15 §6 — the inverted
# dependency fixed: sound and skeleton share one "when", neither owns the
# other), and the camera asks it before cutting (§10's mid-contact guard).
#
# Sequences are pure data (D-04's no-VM rule, animation side — AC-14.5): no
# per-ability animation GDScript exists anywhere. Unknown ids at runtime
# fall back to the family default and log; at authoring time they are lint
# failures (AC-14.2).
extends RefCounted
class_name AnimSequenceData

var id: StringName = &""            # registry id ("seq.reignition_draw")
var rig: StringName = &""           # target rig ("humanoid_generic")
var windup_s: float = 0.0           # plays under the telegraph bar
var contact_window: Vector2 = Vector2.ZERO  # brackets the impact frame
var recover_s: float = 0.0          # tails freely — nothing waits on it
var intensity: float = 1.0          # tier/reduced-flash scale target

func _init(p_id: StringName = &"", p_rig: StringName = &"",
        p_windup: float = 0.0, p_contact: Vector2 = Vector2.ZERO,
        p_recover: float = 0.0, p_intensity: float = 1.0) -> void:
    id = p_id
    rig = p_rig
    windup_s = p_windup
    contact_window = p_contact
    recover_s = p_recover
    intensity = p_intensity

func total_s() -> float:
    return windup_s + recover_s

func contact_open_at(t: float) -> bool:
    # is time t (from sequence start) inside the contact window?
    return t >= contact_window.x and t <= contact_window.y

const EPSILON := 0.0001   # Vector2 stores float32; literals are float64 —
                           # exact <= across the two domains lies by 1e-8

func within_staging(staging_delay_s: float) -> bool:
    # AC-14.4: the contact window lands inside FB-CBT-06's staging delay
    # (the resolution event -> impact frame gap the director owns).
    # Tolerance-compensated: a window ENDING exactly at the delay lands
    # inside it — float32/64 rounding must not decide contact timing.
    return contact_window.y <= staging_delay_s + EPSILON

func within_telegraph_span(span_s: float) -> bool:
    # the windup lands inside the telegraph span (queue -> resolve_tick)
    return windup_s <= span_s + EPSILON

func scaled(p_scale: float) -> RefCounted:
    # reduced-flash dims intensity, never lengths (FB-ANM-03's floor)
    var out: RefCounted = get_script().new(id, rig, windup_s, contact_window,
        recover_s, intensity * p_scale)
    return out
