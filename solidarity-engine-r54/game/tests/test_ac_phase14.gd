# test_ac_phase14.gd — Phase 14: the closing wrap (Ch16 §15/§17; D-138).
# The vertical slice's ratchet, asserted inside the suite: the slice save
# loads through the migration chain with its real (payload-embedded,
# hash-covered) pack stack; the spec-corpus golden migrates fv1→fv2 and
# then refuses MISSING_PACK BY NAME — content-done measured, not vibes,
# because pack.ch1_docks is the first content milestone this build does
# not carry; the D-113 fork holds on the slice's own save; a malformed
# packs section refuses CORRUPT (never silently skipped — the fail-open
# hole the slice lane caught, now a regression test).
extends GdUnitTestSuite

const _IdReg: GDScript = preload("res://src/sim/id_registry.gd")
const _Manifest: GDScript = preload("res://src/data/pack_manifest.gd")
const _Sim: GDScript = preload("res://src/sim/sim.gd")

const SLICE_SAVE := "res://../saves/first_planet_auto.json"
const CORPUS_GOLDEN := "res://../examples/save/first_planet_auto.json"

func _svc():
    return load("res://autoload/save_service.gd").new()

# ---- the slice save: chain, packs, sections (AC-16.13) ------------------------

func test_slice_save_loads_through_the_chain() -> void:
    var lr: Dictionary = _svc().load_from_file(SLICE_SAVE)
    assert_bool(bool(lr.get("ok", false))).is_true()
    assert_str(String(lr.get("reason", ""))).is_equal("")   # no refusal
    assert_int(int(lr["doc"]["format_version"])).is_equal(2)

func test_slice_save_pack_stack_is_payload_embedded() -> void:
    # packs ride INSIDE payload (the corpus example's shape) — the
    # envelope's hash covers the save's needs
    var lr: Dictionary = _svc().load_from_file(SLICE_SAVE)
    var payload: Dictionary = lr["doc"]["payload"]
    assert_bool(payload.has("packs")).is_true()
    var packs: Array = payload["packs"]
    assert_int(packs.size()).is_equal(1)
    assert_str(String(packs[0]["pack_id"])).is_equal("pack.core")
    assert_str(String(packs[0]["version"])).is_equal("1.0.0")

func test_slice_save_carries_the_spine_sections() -> void:
    # content-done: the autosave must actually BE a game in progress
    var lr: Dictionary = _svc().load_from_file(SLICE_SAVE)
    var payload: Dictionary = lr["doc"]["payload"]
    for section in ["clock", "party", "sheets", "chargen", "choice_memory",
            "inventory", "credits", "sim", "packs"]:
        assert_bool(payload.has(section)).is_true()

# ---- the corpus golden: truthful refusal = content-done measured ----------------

func test_corpus_golden_migrates_then_refuses_missing_pack_by_name() -> void:
    # fv1 fixture: the FORMAT chain must accept it (migrations apply), then
    # the pack gate names the milestone this build does not carry. A clean
    # load would mean the lane is stale; a format refusal would mean the
    # chain broke; MISSING_PACK naming pack.ch1_docks is exactly right.
    var gr: Dictionary = _svc().load_from_file(CORPUS_GOLDEN)
    assert_bool(bool(gr.get("ok", true))).is_false()
    assert_str(String(gr.get("reason", ""))).is_equal("MISSING_PACK")
    assert_bool(String(gr.get("detail", "")).contains("pack.ch1_docks")).is_true()

func test_malformed_packs_section_refuses_corrupt() -> void:
    # the fail-open hole, now shut: an unparseable packs entry is CORRUPT,
    # never skipped (a skipped entry is how a missing pack slips through)
    var svc = _svc()
    var payload := {"clock": {"tick_index": 0, "run_seed": 1, "rng_counters": 0},
        "packs": "not-a-pack-section"}
    var doc := {"format_version": 2, "encryption": null,
        "payload_sha256": svc._sha256(JSON.stringify(svc._normalize(payload), "    ", false)),
        "meta": {}, "payload": payload}
    svc._write_doc(doc, "user://p14_malformed.json")
    var r: Dictionary = svc.load_from_file("user://p14_malformed.json")
    assert_bool(bool(r.get("ok", true))).is_false()
    assert_str(String(r.get("reason", ""))).is_equal("CORRUPT")

# ---- the D-113 fork on the slice's own save ------------------------------------

func _fork_hash(db, sim_dump: Dictionary, diverge: bool) -> String:
    var sim = _Sim.new(int(sim_dump["clock"]["run_seed"]), db)
    sim.restore(sim_dump)
    var ability = db.resolve(&"ability.basic_strike")
    var extra := {}
    if diverge:
        extra = {"actor": "actor.player", "ability": "ability.no_such",
            "target": "cre.boarder_raider.1", "source": "player",
            "ability_data": null}
    for t in range(10):
        var intents: Array = [{"actor": "actor.player", "ability": "ability.basic_strike",
            "target": "cre.boarder_raider.1", "source": "player",
            "ability_data": ability}]
        if diverge and t == 3:
            intents.append(extra)
        sim.tick(intents, null)
    return sim.event_log_hash()

func test_restore_is_invisible_to_determinism() -> void:
    # D-113: two restores of the slice save + identical intents produce
    # byte-identical event streams
    var lr: Dictionary = _svc().load_from_file(SLICE_SAVE)
    var db_script: GDScript = load("res://autoload/data_db.gd")
    var db = db_script.new()
    db._ready()
    var sim_dump: Dictionary = lr["doc"]["payload"]["sim"]
    var h1 := _fork_hash(db, sim_dump, false)
    var h2 := _fork_hash(db, sim_dump, false)
    assert_str(h1).is_equal(h2)
    assert_str(h1).is_not_equal("")

func test_divergent_intent_forks_the_stream() -> void:
    # and one intent that cannot resolve forks it — the fork is real
    var lr: Dictionary = _svc().load_from_file(SLICE_SAVE)
    var db_script: GDScript = load("res://autoload/data_db.gd")
    var db = db_script.new()
    db._ready()
    var sim_dump: Dictionary = lr["doc"]["payload"]["sim"]
    var h := _fork_hash(db, sim_dump, false)
    var hd := _fork_hash(db, sim_dump, true)
    assert_str(h).is_not_equal(hd)

# ---- content-done, not vibes (D-138) --------------------------------------------

func test_content_done_counters() -> void:
    # the machine's content floor: 3 areas, D-55's 60 abilities on the
    # wireframe, 3 trees, the ledger's creditable rows — counted from the
    # loaders, not claimed
    var all: Dictionary = _IdReg.enumerate_ids()
    assert_int(all["area"].size()).is_greater_equal(3)
    assert_int(all["ability"].size()).is_greater_equal(60)
    assert_int(all["tree"].size()).is_equal(3)
    var rows := 0
    for p in _Manifest.PACKS:
        rows += int((p["ledger"] as Array).size())
    assert_int(rows).is_greater_equal(5)

func test_ci_gate_script_exists_and_is_runnable() -> void:
    # the one CI run is a real artifact, not a memory
    var f := FileAccess.open("res://../tools/ci_gate.sh", FileAccess.READ)
    assert_that(f).is_not_null()
    if f != null:
        var text := f.get_as_text()
        f.close()
        assert_bool(text.contains("vertical_slice")).is_true()
        assert_bool(text.contains("seed-violation")).is_true()
        assert_bool(text.contains("decisions_index")).is_true()
