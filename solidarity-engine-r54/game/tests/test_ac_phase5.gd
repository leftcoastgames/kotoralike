# test_ac_phase5.gd — Phase 5 acceptance: Ch15 audio, Ch16 pipeline/credits,
# the chargen law (D-46), and the vertical slice's machine-level contract.
extends GdUnitTestSuite
## Test Suite: Phase 5 — content, polish & the vertical slice

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")
const _WS := preload("res://src/sim/world_services.gd")
const _Chargen := preload("res://src/sim/chargen_service.gd")
const _Audio := preload("res://src/presentation/audio/audio_service.gd")
const _Credits := preload("res://src/sim/credits_service.gd")
const _Manifest := preload("res://src/data/pack_manifest.gd")
const _Mutiny := preload("res://src/data/conv_mutiny_cold_open.gd")

func _make_sim(seed_value: int = 4) -> Sim:
    var db_script: GDScript = load("res://autoload/data_db.gd")
    var db: Node = db_script.new()
    db._ready()
    var sim: Sim = _Sim.new(seed_value, db)
    var p := _Actor.new()
    p.id = &"actor.player"
    p.display = "The Captain"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 14, "SPATIAL": 12, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
               "LOGICAL": 13, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
    p.learned = []
    p.weapon_id = &"item.torchsword"
    p.init_vitality()
    sim.add_actor(p)
    return sim

# ================= Ch15: the audio valve =================

func test_ac_15_1_no_sim_imports_no_catalog_events() -> void:
    # the valve's audio case: the service file imports nothing from sim
    var inst: RefCounted = _Audio.new()
    var src: String = inst.get_script().get_source_code()
    assert_bool(src.contains("preload(\"res://src/sim/")).is_false()
    assert_bool(src.contains("events_emit")).is_false()      # no sim event emission
    # zero catalog events: ducking/cues are PURE responses, never emissions
    assert_bool(src.contains("sim.")).is_false()

func test_ac_15_2_six_buses_hot_apply() -> void:
    var a: RefCounted = _Audio.new()
    assert_int(a.BUSES.size()).is_equal(6)      # exactly six
    assert_float(a.effective_gain("Voice")).is_equal(1.0)
    # hot-apply: no restart — the gain moves NOW
    var prof: Dictionary = a.profile.duplicate(true)
    prof["voice_volume"] = 0.5
    a.apply_profile(prof)
    assert_float(a.effective_gain("Voice")).is_equal(0.5)

func test_ac_15_4_music_ramps_bus_keyed() -> void:
    var a: RefCounted = _Audio.new()
    a.register_state_map("spire.bunk_room", {"explore": "music.spire_beds",
        "combat": "music.spire_combat", "dialog": "music.spire_dialog"})
    a.on_area_entered("spire.bunk_room")
    assert_str(a.music_state).is_equal("explore")
    # combat_started crossfades within FB-AUD-01 from ANY state
    a.on_combat_started()
    assert_str(a.music_state).is_equal("combat")
    assert_float(a.music_transition_t).is_equal(0.0)     # ramp starts at 0
    a.tick(0.6)
    assert_float(a.music_transition_t).is_less(1.0)      # still ramping
    a.tick(0.6)
    assert_float(a.music_transition_t).is_equal(1.0)     # arrived within 1.2 s
    # combat_ended releases on the SAME ramp
    a.on_combat_ended()
    assert_str(a.music_state).is_equal("explore")
    assert_float(a.music_transition_t).is_equal(0.0)
    # the dialog state: only where the map carries it
    a.on_dialog_active(true)
    assert_str(a.music_state).is_equal("dialog")
    a.on_dialog_active(false)
    assert_str(a.music_state).is_equal("explore")
    # an area WITHOUT a dialog state falls back to explore (R21)
    var b: RefCounted = _Audio.new()
    b.register_state_map("x", {"explore": "m1", "combat": "m2"})
    b.on_area_entered("x")
    b.on_dialog_active(true)
    assert_str(b.music_state).is_equal("explore")     # fell back

func test_ac_15_8_ducking_bus_only_never_lens() -> void:
    var a: RefCounted = _Audio.new()
    # the ONE trigger family: voice-bus activity. FB-AUD-03 is −12 dB in the
    # bible; the bus math ducks to its LINEAR value (10^(−12/20) ≈ 0.251189)
    a.on_voice_activity("line_shown")
    var depth: float = pow(10.0, a.feel.get_number("FB-AUD-03", -12.0) / 20.0)
    assert_float(a.mixer_state()["ducked"]["Music"]).is_equal(depth)
    assert_float(a.mixer_state()["ducked"]["Ambience"]).is_equal(depth)
    # UI exempt
    assert_float(a.mixer_state()["ducked"]["UI"]).is_equal(1.0)
    # release rides FB-AUD-04 (0.8 s canonical): after 1 s the ramp completes
    a.tick(1.0)
    assert_float(a.mixer_state()["ducked"]["Music"]).is_equal(1.0)
    # negative tests: camera/cutscene/animation state NEVER duck — the
    # ducking API surface is exactly ONE method, and it takes ONLY the
    # voice-activity event names (no camera/cutscene/anim path exists)
    var script: GDScript = a.get_script()
    var methods: Array = []
    for m_i in script.get_script_method_list():
        methods.append(String(m_i.get("name", "")))
    var duck_paths: Array = []
    for mname in methods:
        if mname.begins_with("on_"):
            duck_paths.append(mname)
    # the on_* surface is only the documented bus/activity set — camera
    # state, cutscene flags, animation timing have NO entry points
    for mname in duck_paths:
        assert_bool(mname.contains("camera")).is_false()
        assert_bool(mname.contains("cutscene")).is_false()
        assert_bool(mname.contains("anim")).is_false()
    # and ducking itself accepts only the three voice-activity names
    a.on_voice_activity("camera_moved")      # an unknown name: no duck
    assert_float(a.mixer_state()["ducked"]["Music"]).is_equal(1.0)

func test_ac_15_9_tts_floor_pacing_laws() -> void:
    var a: RefCounted = _Audio.new()
    a.register_line("line.no_vo", {"text": "The mutiny is over; the ship is ours now.", "speaker": "npc.crew"})
    # un-VO'd: TTS floor at profile rate — a voice SUBSTITUTION, same bus
    var spoken: Dictionary = a.speak_line("line.no_vo")
    assert_str(String(spoken["source"])).is_equal("TTS")
    assert_str(String(spoken["bus"])).is_equal("Voice")
    # TTS length IS VO length when TTS is the source: 41 chars / (14 cps
    # × rate 1.0) ≈ 2.9 s
    var d: float = a.pace_duration("line.no_vo")
    assert_float(d).is_greater(2.0)
    assert_float(d).is_less(4.0)
    # VO mode on: a line WITH a ref plays the file's duration
    a.register_line("line.vo", {"text": "The mutiny is over.", "vo_ref": "vo/line_vo.ogg", "vo_duration": 3.5})
    assert_float(a.pace_duration("line.vo")).is_equal(3.5)
    # whole-game TTS mode = VO disabled: the VO line falls to TTS
    var prof: Dictionary = a.profile.duplicate(true)
    prof["vo_enabled"] = false
    a.apply_profile(prof)
    var spoken2: Dictionary = a.speak_line("line.vo")
    assert_str(String(spoken2["source"])).is_equal("TTS")
    # zero-VO builds need NO files: the un-VO'd pacing is the reader floor
    var prof2: Dictionary = a.profile.duplicate(true)
    prof2["vo_enabled"] = true
    a.apply_profile(prof2)
    var t: float = a.pace_duration("line.no_vo")
    assert_float(t).is_greater(1.5)      # FB-DLG-04 reading, click advances early

func test_ac_15_6_cue_table_family_default_and_miss_log() -> void:
    var a: RefCounted = _Audio.new()
    # unknown id: family default plays, the miss logs (fallback discipline)
    a.register_cue("telegraph_started", {"family": "telegraph"})    # no sfx_id
    var fired: Dictionary = a.on_event("telegraph_started", {})
    assert_bool(bool(fired.get("family_default", false))).is_true()
    assert_int(a.mixer_state()["cue_log"].size()).is_equal(1)
    # known id resolves
    a.register_cue("combat_started", {"family": "weapon_draw", "sfx_id": "sfx.draw.sparker"})
    var f2: Dictionary = a.on_event("combat_started", {})
    assert_str(String(f2.get("sfx_id", ""))).is_equal("sfx.draw.sparker")

func test_ac_15_11_concurrent_cap_and_reduced_flash() -> void:
    var a: RefCounted = _Audio.new()
    a.register_cue("x", {"family": "impacts"})
    # D-131 replace-oldest retrigger (Phase 7 canon): at cap the NEW cue
    # fires and the OLDEST dies — every retrigger is HEARD (12/12 fire) and
    # the live count never exceeds the cap (FB-AUD-06 reads the projection)
    var fired_count: int = 0
    for i in range(12):
        var f: Dictionary = a.on_event("x", {})
        if not f.is_empty():
            fired_count += 1
    assert_int(fired_count).is_equal(12)      # replace-oldest: retriggers fire
    var cap: int = int(a.feel.get_number("FB-AUD-06", 3))
    assert_int(int(a.active_cues.get("impacts", 0))).is_equal(cap)  # cap holds
    # reduced-flash: dims intensity, never length — release the family's
    # live slots first (the retrigger policy replaces, the cap still holds)
    for i in range(8):
        a.release_cue("impacts")
    var prof: Dictionary = a.profile.duplicate(true)
    prof["reduced_flash"] = true
    a.apply_profile(prof)
    var f3: Dictionary = a.on_event("x", {})
    assert_str(str(f3.get("intensity", ""))).is_equal("dim")

func test_ac_15_3_loudness_parity_tolerance() -> void:
    var a: RefCounted = _Audio.new()
    assert_bool(a.parity_loudness(-18.0, -17.0)).is_true()      # 1 LU apart
    assert_bool(a.parity_loudness(-18.0, -14.0)).is_false()     # 4 LU — QC fails

func test_ac_15_12_sparker_chain_one_window() -> void:
    var a: RefCounted = _Audio.new()
    var chain: Array = a.sparker_chain()
    assert_int(chain.size()).is_equal(4)      # telegraph → crack → hum → combat
    # the impact cue schedules against the ONE registry window — no second
    # timing source exists in the chain
    var contact: Dictionary = {}
    for step in chain:
        if String(step.get("step", "")) == "contact":
            contact = step
    assert_that(contact).is_not_null()
    assert_bool(contact.has("contact_window")).is_true()
    var arr: Array = contact["contact_window"]
    assert_float(float(arr[0])).is_equal(0.5)
    assert_float(float(arr[1])).is_equal(0.8)

# ================= Ch16: packs, credits, achievements =================

func test_ac_16_2_pack_manifests_and_refusal() -> void:
    # every pack ships id + version + ledger; the refusal is structural
    for p in _Manifest.PACKS:
        assert_bool(p.has("pack_id")).is_true()
        assert_bool(p.has("version")).is_true()
        assert_bool(p.has("ledger")).is_true()
    # an asset WITH a row passes; one WITHOUT is refused (the bool)
    assert_bool(_Manifest.asset_has_row("cre.boarder_raider")).is_true()
    assert_bool(_Manifest.asset_has_row("cre.unledgered_thing")).is_false()

func test_ac_16_12_zero_ai_provenance() -> void:
    # the ledger accepts humans/licenses only — "generated" is refused
    for p in _Manifest.PACKS:
        for row in p["ledger"]:
            var author: String = String(row.get("author", "")).to_lower()
            assert_bool(author.contains("generated")).is_false()
            assert_bool(author.contains("ai")).is_false()

func test_ac_16_14_credits_first_encounter_queue_and_rearm() -> void:
    var c: RefCounted = _Credits.new()
    c.bind_ledger([
        {"asset": "cre.boarder_raider", "title": "Boarder Raider", "author": "Solidarity Studio", "license": "original work", "priority": "P1"},
        {"asset": "music.spire_beds", "title": "Spire Beds", "author": "Solidarity Studio", "license": "original work", "priority": "P2"},
        {"asset": "amb.hull_hum", "title": "Hull Hum", "author": "Solidarity Studio", "license": "original work", "priority": "P3"},
    ])
    # first encounter: P1 music preempts P2 — one at a time
    c.on_event("cue_played", {"sfx_id": "amb.hull_hum"}, 0.0)     # P3 queued
    c.on_event("cue_played", {"sfx_id": "music.spire_beds"}, 0.0)   # P2 queued
    c.on_event("spawn_hostile", {"creature": "cre.boarder_raider"}, 0.0)   # P1 queued
    c.tick(0.0)      # start the P1 (highest priority)
    assert_str(c.current).is_equal("cre.boarder_raider")
    # min display before seen: a tick at 2.0 does NOT release
    c.tick(2.0)
    assert_str(c.current).is_equal("cre.boarder_raider")
    # dropped P3 re-arms: fire it, then drop while busy, then re-encounter
    c.drop_p3_if_busy(2.5)
    assert_int(c.queue.size()).is_equal(1)      # the P3 dropped, P2 remains
    # min display honored at 3.5 → seen
    c.tick(3.6)
    assert_str(c.current).is_not_equal("cre.boarder_raider")      # released
    # the same asset NEVER re-credits (first encounter only)
    c.tick(4.0)
    c.tick(8.0)
    var shown: int = 0
    for e in c.events:
        if String(e.get("asset", "")) == "cre.boarder_raider":
            shown += 1
    assert_int(shown).is_equal(1)
    # the dropped P3 re-armed: a NEW encounter re-queues it
    c.on_event("cue_played", {"sfx_id": "amb.hull_hum"}, 8.0)
    assert_int(c.queue.size()).is_greater_equal(1)

func test_ac_16_16_achievements_are_queries() -> void:
    var c: RefCounted = _Credits.new()
    var ledger: Array = _Manifest.PACKS[0]["ledger"]
    c.bind_ledger(ledger)
    # nothing seen: incomplete
    var q: Dictionary = c.achievement_query("see_all", ledger)
    assert_bool(bool(q["complete"])).is_false()
    # see everything: complete — the query, not an event, did it
    for row in ledger:
        c.seen[String(row["asset"])] = true
    q = c.achievement_query("see_all", ledger)
    assert_bool(bool(q["complete"])).is_true()
    assert_int(int(q["total"])).is_equal(ledger.size())

func test_ac_16_credits_save_section_additive() -> void:
    # a save WITHOUT the section loads as an empty seen-set (D-114-safe)
    var c: RefCounted = _Credits.new()
    c.restore({})
    assert_int(c.seen.size()).is_equal(0)
    # the dump/restore round-trip holds the seen-set
    c.seen["item.torchsword"] = true
    var d: Dictionary = c.dump()
    var c2: RefCounted = _Credits.new()
    c2.restore(d)
    assert_bool(c2.seen.has("item.torchsword")).is_true()

# ================= D-46: the chargen law (engine-exact) =================

func test_chargen_escalating_cost_law() -> void:
    # the law's canonical sums: base 8 → 14 = 6, → 16 = 10, → 18 = 16
    assert_int(_Chargen.point_cost(8, 14)).is_equal(6)
    assert_int(_Chargen.point_cost(8, 16)).is_equal(10)
    assert_int(_Chargen.point_cost(8, 18)).is_equal(16)
    # per-point ladder: 14→15 costs 2, 16→17 costs 3
    assert_int(_Chargen.point_cost(14, 15)).is_equal(2)
    assert_int(_Chargen.point_cost(16, 17)).is_equal(3)
    # exactly 30: the Spike exemplar from the spec
    var c: RefCounted = _Chargen.new()
    c.buy("PHYSICAL", 16)      # 10
    c.buy("NATURAL", 15)       # 8
    c.buy("SPATIAL", 14)       # 6
    c.buy("LOGICAL", 12)       # 4
    c.buy("INTRAPERSONAL", 9)  # 1
    c.buy("MUSICAL", 9)        # 1 → 30
    assert_int(c.spent).is_equal(30)
    # over-budget refused: one more point does not fit
    assert_bool(c.buy("LINGUISTIC", 9)).is_false()
    # over-cap refused
    var c3: RefCounted = _Chargen.new()
    assert_bool(c3.buy("PHYSICAL", 19)).is_false()
    assert_bool(c3.buy("PHYSICAL", 8)).is_false()      # below base refused

func test_chargen_validation_and_confirm_once() -> void:
    var c: RefCounted = _Chargen.new()
    # unspent budget: validation refuses
    var v: Dictionary = c.validate()
    assert_bool(bool(v["ok"])).is_false()
    # spend exactly 30 + a valid name: confirm fires
    c.buy("PHYSICAL", 16)
    c.buy("NATURAL", 15)
    c.buy("SPATIAL", 14)
    c.buy("LOGICAL", 12)
    c.buy("INTRAPERSONAL", 9)
    c.buy("MUSICAL", 9)
    assert_int(c.spent).is_equal(30)
    # name TLK-safe: letters, spaces, hyphens, apostrophes — 1..24 chars
    assert_bool(_Chargen.valid_name("Vess")).is_true()
    assert_bool(_Chargen.valid_name("Anne-Marie O'Nara")).is_true()
    assert_bool(_Chargen.valid_name("")).is_false()
    assert_bool(_Chargen.valid_name("x\ny")).is_false()
    c.name = "Vess"
    v = c.validate()
    assert_bool(bool(v["ok"])).is_true()
    # confirm fires EXACTLY once; the second is refused
    var r: Dictionary = c.confirm()
    assert_bool(bool(r["ok"])).is_true()
    var r2: Dictionary = c.confirm()
    assert_bool(bool(r2["ok"])).is_false()
    assert_bool(bool(r2["already"])).is_true()
    assert_int(c.confirm_count).is_equal(1)
    # the escalating-cost table is VISIBLE (the UI reads it)
    var table: Dictionary = c.cost_table_visible()
    assert_that(table.keys()).is_not_empty()

func test_chargen_restore_carries_confirm_once() -> void:
    var c: RefCounted = _Chargen.new()
    c.buy("PHYSICAL", 16)
    c.buy("NATURAL", 15)
    c.buy("SPATIAL", 14)
    c.buy("LOGICAL", 12)
    c.buy("INTRAPERSONAL", 9)
    c.buy("MUSICAL", 9)
    c.name = "Vess"
    c.confirm()
    var d: Dictionary = c.dump()
    var c2: RefCounted = _Chargen.new()
    c2.restore(d)
    assert_int(c2.confirm_count).is_equal(1)      # restored = confirmed once
    assert_bool(c2.confirmed).is_true()

# ================= the vertical slice's machine contract =================

func test_slice_autosave_round_trip() -> void:
    # the golden autosave exists, loads, and its sections are complete
    var path := "res://../saves/first_planet_auto.json"
    assert_bool(FileAccess.file_exists(path)).is_true()
    var f := FileAccess.open(path, FileAccess.READ)
    var doc: Dictionary = JSON.parse_string(f.get_as_text())
    f.close()
    assert_that(doc).is_not_null()
    # Phase 7: the golden autosave carries Ch13 §3's ENVELOPE (format_version
    # + payload_sha256 + meta + payload) — the bare section dump is gone
    assert_int(int(doc.get("format_version", 0))).is_equal(2)
    var loaded: Dictionary = doc["payload"]
    # the slice's sections: sim + world services + chargen + credits
    assert_bool(loaded.has("sim")).is_true()
    assert_bool(loaded.has("chargen")).is_true()
    assert_bool(loaded.has("credits")).is_true()
    # the chargen section carries the confirmed sheet
    var ch: Dictionary = loaded["chargen"]
    assert_bool(bool(ch.get("confirmed", false))).is_true()
    assert_int(int(ch.get("spent", 0))).is_equal(30)
    assert_str(String(ch.get("name", ""))).is_equal("Vess")
    # the credits section is additive-safe (seen-set present)
    assert_bool(loaded["credits"].has("seen")).is_true()
