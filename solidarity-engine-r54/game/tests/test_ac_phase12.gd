# test_ac_phase12.gd — Phase 12: presentation media (Ch14 animation,
# Ch11 camera remainder, Ch15 audio remainder, TLK/loc lanes).
# The ONE timing source (AC-14.4/14.5), choreography + same-library
# (AC-14.6), lipsync (AC-14.7), hooks (AC-14.8), mid-contact guard
# (AC-14.10), locomotion (AC-14.3), camera comfort hot-apply (AC-11.12)
# + guard query, audio contact-window sync (AC-15.7) + earcone twins
# (AC-15.12), TLK coverage/interpolation (AC-16.11 lanes), hold-to-skip.
extends GdUnitTestSuite

const _Seq = preload("res://src/presentation/anim/anim_sequence.gd")
const _Registry: GDScript = preload("res://src/presentation/anim/anim_registry.gd")
const _Lipsync: GDScript = preload("res://src/presentation/anim/lipsync_driver.gd")
const _Hooks: GDScript = preload("res://src/presentation/anim/rig_hooks.gd")
const _Loco: GDScript = preload("res://src/presentation/anim/locomotion.gd")
const _Tlk: GDScript = preload("res://src/presentation/tlk_store.gd")
const _Camera: GDScript = preload("res://src/presentation/camera/camera_service.gd")
const _Audio: GDScript = preload("res://src/presentation/audio/audio_service.gd")
const _Narration: GDScript = preload("res://src/presentation/hud/narration_templates.gd")

# ---- the ONE timing source (AC-14.4/14.5) -----------------------------------------

func test_signature_draw_matches_spec() -> void:
    # Ch14 §12a's authored values, verbatim — the registry is the source
    var reg = _Registry.new()
    var seq = reg.sequence("seq.reignition_draw")
    assert_float(seq.windup_s).is_equal_approx(0.5, 0.001)
    assert_float(seq.contact_window.x).is_equal_approx(0.5, 0.001)
    assert_float(seq.contact_window.y).is_equal_approx(0.8, 0.001)
    assert_float(seq.recover_s).is_equal_approx(0.7, 0.001)
    assert_bool(seq.within_staging(0.8)).is_true()     # lands inside the gap
    assert_bool(seq.within_telegraph_span(1.0)).is_true()

func test_sequence_windows_well_formed() -> void:
    # every registry entry: windup >= 0, contact window ordered + sane
    var reg = _Registry.new()
    for id in reg.all_ids():
        var seq = reg.sequence(String(id))
        assert_float(seq.windup_s).is_greater_equal(0.0)
        assert_float(seq.contact_window.y).is_greater(seq.contact_window.x)
        assert_float(seq.recover_s).is_greater_equal(0.0)

func test_unknown_sequence_falls_back() -> void:
    # runtime fallback: unknown ids play the family default, logged, no error
    var reg = _Registry.new()
    var seq = reg.sequence("seq.does_not_exist")
    assert_str(String(seq.id)).is_equal("seq.does_not_exist")   # cached under the asked id
    assert_float(seq.windup_s).is_equal(reg.sequence(_Registry.FAMILY_DEFAULT).windup_s)
    # ability mapping resolves; unknown ability -> family default
    assert_str(reg.sequence_for_ability("ability.reignition").id).is_equal("seq.reignition_draw")
    assert_str(reg.sequence_for_ability("ability.unknown").id).is_equal(_Registry.FAMILY_DEFAULT)

func test_reduced_flash_dims_never_lengths() -> void:
    # FB-ANM-03's floor: intensity scales, windows do not move
    var seq = _Seq.new(&"t", &"rig", 0.5, Vector2(0.5, 0.8), 0.7, 1.0)
    var dimmed = seq.scaled(0.3)
    assert_float(dimmed.intensity).is_equal_approx(0.3, 0.001)
    # Vector2 fields are float32 — compare approx across the precision
    # domain (the module's own EPSILON discipline, test side)
    assert_float(dimmed.windup_s).is_equal_approx(0.5, 0.001)
    assert_float(dimmed.contact_window.y).is_equal_approx(0.8, 0.001)
    assert_float(dimmed.recover_s).is_equal_approx(0.7, 0.001)

# ---- choreography (AC-14.6) ---------------------------------------------------------

func test_choreography_steps_resolve() -> void:
    # every step's sequence_id resolves in the same registry — a stunt is
    # a stunt wherever it plays (DM tags and cutscene anim steps resolve
    # the SAME library; the cutscene service emits choreo ids verbatim)
    var reg = _Registry.new()
    for choreo_id in reg.choreo_ids():
        var data: Dictionary = reg.choreo(String(choreo_id))
        assert_int(data.get("steps", []).size()).is_greater(0)
        for stp in data["steps"]:
            assert_bool(reg.all_ids().has(String(stp["sequence_id"]))).is_true()
    # the captain's fall: three beats, the spec's offsets
    var fall: Dictionary = reg.choreo("mutiny_captain_fall")
    assert_int(fall["steps"].size()).is_equal(3)
    assert_float(float(fall["steps"][2]["offset_s"])).is_equal(1.1)

# ---- the mid-contact guard (D-124, AC-14.10) -------------------------------------------

func test_guard_clear_hold_blend() -> void:
    var reg = _Registry.new()
    # no window: clear
    assert_str(reg.guard_decision("captain", 0.0, 0.4)).is_equal("clear")
    # begin a contact window on the captain (reignition draw: ends at 0.8)
    reg.begin_contact("captain", "seq.reignition_draw", 0.0)
    # inside, plenty remaining past the cap -> blend (FB-ANM-06 exceeded)
    assert_str(reg.guard_decision("captain", 0.0, 0.4)).is_equal("blend")
    # inside, remaining within the cap -> hold
    assert_str(reg.guard_decision("captain", 0.5, 0.4)).is_equal("hold")
    # past the window: clear again (the strike landed)
    assert_str(reg.guard_decision("captain", 0.85, 0.4)).is_equal("clear")
    # another actor is never blocked by someone else's window
    assert_str(reg.guard_decision("witch", 0.0, 0.4)).is_equal("clear")

func test_camera_asks_the_guard() -> void:
    # the camera binds the registry and asks before cutting (D-124)
    var cam = _Camera.new()
    var reg = _Registry.new()
    cam.bind_anim_registry(reg)
    reg.begin_contact("captain", "seq.reignition_draw", 0.0)
    cam.advance_guard_clock(0.5)     # now inside with 0.3 remaining < 0.4 cap
    assert_str(cam.guard_before_cut("captain")).is_equal("hold")
    cam.advance_guard_clock(0.35)    # past the window
    assert_str(cam.guard_before_cut("captain")).is_equal("clear")

# ---- lipsync (AC-14.7) --------------------------------------------------------------------

func test_lipsync_source_agnostic_envelope() -> void:
    # the driver reads amplitude, never the asset list — VO and TTS both
    # provide the same sample stream, so both lipsync identically
    var driver = _Lipsync.new()
    driver.set_source_active(true)
    # silence below FB-ANM-05's gate: jaw closes even mid-source
    driver.tick(-45.0, 0.05)
    assert_float(driver.jaw_opening()).is_equal(0.0)
    # a loud sample opens the jaw (attack-paced)
    driver.tick(-10.0, 0.05)
    assert_float(driver.jaw_opening()).is_greater(0.0)
    # full-open from 0 dB takes ~attack_s
    var t := 0.0
    while t < 0.2:
        driver.tick(0.0, 0.05)
        t += 0.05
    assert_float(driver.jaw_opening()).is_greater_equal(0.99)
    # source ends: mouth closes (release-paced)
    driver.set_source_active(false)
    driver.tick(0.0, 0.05)
    assert_float(driver.jaw_opening()).is_less(1.0)

func test_unvoiced_lines_never_lipsync() -> void:
    # FB-DLG-04 reading pace: the talk gesture plays, the jaw rests
    var driver = _Lipsync.new()
    assert_float(driver.unvoiced_tick()).is_equal(0.0)
    assert_bool(driver.is_source_active()).is_false()

# ---- hooks (D-123 rev 2, AC-14.8) ------------------------------------------------------------

func test_hook_vocabulary_closed() -> void:
    # one hook per Ch7 slot + hook_mouth; attachments refuse outsiders
    var hooks: Array = _Hooks.HOOKS
    assert_bool(hooks.has("hook_mouth")).is_true()
    assert_bool(hooks.has("hook_left_weapon")).is_true()
    assert_bool(hooks.has("hook_right_weapon")).is_true()
    for slot in _Hooks.SLOT_TO_HOOK:
        assert_bool(hooks.has(_Hooks.SLOT_TO_HOOK[slot])).is_true()
    # closed set: an out-of-vocabulary hook attaches nothing
    var attachments: Dictionary = {}
    assert_bool(_Hooks.attach(attachments, "item.helmet", "hook_head")).is_true()
    assert_bool(_Hooks.attach(attachments, "item.bad", "hook_tail")).is_false()
    assert_bool(attachments.has("hook_tail")).is_false()
    # detach without rig reload (AC-14.8's discipline)
    assert_bool(_Hooks.detach(attachments, "hook_head")).is_true()
    assert_bool(attachments.has("hook_head")).is_false()

func test_rig_flags_from_equipment() -> void:
    # two-handed/off-hand are rig-level flags derived from equip facts
    var a: Dictionary = {}
    _Hooks.attach(a, "item.spire_rod", "hook_left_weapon")
    _Hooks.attach(a, "item.spire_rod", "hook_right_weapon")
    var flags: Dictionary = _Hooks.rig_flags_for(a)
    assert_bool(flags["two_handed"]).is_true()
    assert_bool(flags["off_hand"]).is_false()
    var b: Dictionary = {}
    _Hooks.attach(b, "item.spire_rod", "hook_right_weapon")
    _Hooks.attach(b, "item.pistol", "hook_left_weapon")
    var flags_b: Dictionary = _Hooks.rig_flags_for(b)
    assert_bool(flags_b["two_handed"]).is_false()
    assert_bool(flags_b["off_hand"]).is_true()

# ---- locomotion (D-119, AC-14.3) ----------------------------------------------------------------

func test_locomotion_one_blend_all_actors() -> void:
    # one controller serves leader, follower, creature, NPC alike: the
    # ratio->state->crossfade path is actor-agnostic
    var loco = _Loco.new()
    assert_str(loco.state_for(0.0)).is_equal("Idle")
    assert_str(loco.state_for(0.5)).is_equal("Walk")
    assert_str(loco.state_for(0.8)).is_equal("Run")     # FB-MOV-04: >0.75
    # crossover boundary: exactly at 0.75 is still Walk (strictly greater)
    assert_str(loco.state_for(0.75)).is_equal("Walk")
    var step_a: Dictionary = loco.step("captain", 4.0, 5.0)
    var step_b: Dictionary = loco.step("raider_1", 4.0, 5.0)
    assert_str(step_a["state"]).is_equal(step_b["state"])   # same facts, same blend
    # state change flags the crossfade edge (FB-ANM-01)
    assert_bool(step_a["state_changed"]).is_true()
    assert_bool(loco.step("captain", 4.5, 5.0)["state_changed"]).is_false()

func test_travel_to_mark_settles_or_continues() -> void:
    # choreo's locomotion handoff: walks through the ONE system, settles
    # within the mark radius
    var loco = _Loco.new()
    var from := Vector3(0, 0, 0)
    var mark := Vector3(3, 0, 0)
    var r: Dictionary = loco.travel_to_mark(from, mark, 2.0, 1.0)
    assert_bool(r["arrived"]).is_false()
    assert_float(r["position"].x).is_equal(2.0)
    var r2: Dictionary = loco.travel_to_mark(r["position"], mark, 2.0, 1.0)
    assert_bool(r2["arrived"]).is_true()     # within the radius (overshoot clamps)
    assert_float(r2["position"].x).is_equal(3.0)

func test_head_tracking_clamped() -> void:
    # FB-MOV-07 limits: never an exorcist neck
    var loco = _Loco.new()
    var gaze: Dictionary = loco.head_gaze(Vector3.ZERO, Vector3(100, 100, 0), true)
    assert_float(gaze["yaw"]).is_less_equal(_Loco.HEAD_LIMITS["horizontal"] + 0.001)
    assert_float(gaze["pitch"]).is_less_equal(_Loco.HEAD_LIMITS["vertical"] + 0.001)
    assert_bool(gaze["tracking"]).is_true()
    # not tracking when no speaker
    assert_bool(loco.head_gaze(Vector3.ZERO, Vector3(1, 0, 0), false)["tracking"]).is_false()

# ---- camera comfort (D-103, AC-11.12) ----------------------------------------------------------------

func test_camera_comfort_hot_applies() -> void:
    var cam = _Camera.new()
    cam.apply_comfort({"fov": 80.0, "smoothing": false, "steady_cam": false,
                       "zoom_step": 2})
    var fields: Dictionary = cam.comfort_fields()
    assert_float(fields["fov"]).is_equal(80.0)
    assert_bool(fields["smoothing"]).is_false()
    assert_bool(fields["steady_cam"]).is_false()
    assert_int(fields["zoom_step"]).is_equal(2)
    # clamps hold (the slider range is data, hot-applied, never restart)
    cam.apply_comfort({"fov": 500.0})
    assert_float(cam.comfort_fields()["fov"]).is_equal(100.0)
    # defaults are comfort-first: look-ahead off
    assert_bool(_Camera.new().comfort_fields()["look_ahead"]).is_false()

# ---- audio contact-window sync (AC-15.7) + earcones (AC-15.12) ---------------------------------------

func test_impact_cue_reads_the_one_registry() -> void:
    # the OLD signature took a contact_window parameter — the loophole is
    # closed: the cue READS the registry, no caller-supplied timing
    var audio = _Audio.new()
    # unbound: refuses (no second timing source exists)
    assert_bool(audio.impact_cue_for("seq.reignition_draw").is_empty()).is_true()
    var reg = _Registry.new()
    audio.bind_anim_registry(reg)
    var cue: Dictionary = audio.impact_cue_for("seq.reignition_draw")
    assert_str(String(cue["family"])).is_equal("impact")
    # THE registry's window (float32 storage — compare per-element approx)
    assert_float(float(cue["contact_window"][0])).is_equal_approx(0.5, 0.001)
    assert_float(float(cue["contact_window"][1])).is_equal_approx(0.8, 0.001)

func test_earcones_carry_twins() -> void:
    # no sound is ever the only signal: every earcone pairs with a
    # narratable catalog event
    var audio = _Audio.new()
    var narr = _Narration.new()
    for occasion in audio.EARCONES:
        var twin: String = String(audio.EARCONES[occasion]["twin"])
        assert_bool(narr.covers(twin)).is_true()

# ---- TLK store + locale lanes (D-63, AC-16.11) -----------------------------------------------------------

func test_tlk_coverage_complete_per_locale() -> void:
    # 100% coverage: every source-locale key exists in every other locale
    var tlk = _Tlk.new()
    assert_array(tlk.coverage_failures()).is_equal([])
    assert_int(tlk.locales().size()).is_greater_equal(2)

func test_tlk_resolve_and_interpolation() -> void:
    var tlk = _Tlk.new()
    assert_str(tlk.resolve("mutiny_root")).is_equal("The deck is yours, Captain. Say the word.")
    # named-parameter interpolation only (concatenation is banned)
    assert_str(tlk.resolve_f("item.medpac", {})).is_equal("Medpac")
    # locale switch resolves through the other lane; missing keys fall
    # back to source LOUDLY (never silently raw)
    tlk.locale = "pirate"
    assert_str(tlk.resolve("mutiny_root")).is_equal("Th' deck be yers, Cap'n. Say th' word.")
    # unresolved renders the key itself as the visible failure signal
    assert_str(tlk.resolve("key.that.does.not.exist")).is_equal("key.that.does.not.exist")

# ---- cutscene hold-to-confirm skip (FB-CUT-04) -----------------------------------------------------------

func test_hold_to_confirm_skip() -> void:
    # the skip BUTTON must be held 0.5 s; taps never commit the jump
    var cs = load("res://src/sim/cutscene/cutscene_service.gd").new()
    assert_bool(cs.skip_hold_tick(0.2)).is_false()     # a tap: not yet
    assert_bool(cs.skip_hold_tick(0.2)).is_false()     # 0.4 s: still holding
    assert_bool(cs.skip_hold_tick(0.2)).is_true()      # 0.6 s: committed
    # reset: the next hold starts from zero
    cs.skip_hold_reset()
    assert_bool(cs.skip_hold_tick(0.1)).is_false()
