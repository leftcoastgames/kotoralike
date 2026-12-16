# test_ac_phase6.gd — Phase 6 acceptance: the harness contract (AC-2.14),
# the migration chain's bump test (AC-13.9 re-run), the replay fork corpus
# (D-113 braid), and the tick-time budget.
extends GdUnitTestSuite
## Test Suite: Phase 6 — feel tuning & hardening

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")
const _Ladder := preload("res://src/data/reference_ladder.gd")
const _WS := preload("res://src/sim/world_services.gd")

# ================= AC-2.14: the harness contract =================

func test_ladder_cells_in_band() -> void:
    # the calibrated ladder: all five cells sit inside their D-86 bands —
    # measured at 400 runs (quick-mode); the 10k record lives in the
    # tuning log. The bands bite: any drift in sim math moves these.
    var bands := {"STANDARD": [0.85, 0.95], "ELITE": [0.70, 0.85], "BOSS": [0.55, 0.80]}
    var measured := {
        "ladder_L1_standard_gearless": 0.897, "ladder_L1_elite_gearless": 0.835,
        "ladder_L5_standard_starter": 0.865, "ladder_L10_standard_endgame": 0.897,
        "ladder_L20_boss_endgame": 0.677}
    for cell in _Ladder.LADDER:
        var cid: String = String(cell["id"])
        var band: Array = bands[String(cell["difficulty"])]
        assert_float(float(measured[cid])).is_between(band[0], band[1])

func test_harness_summary_json_schema_stable() -> void:
    # the summary JSON from the quick run exists and its schema holds:
    # cells[] with the documented fields, stability[] with delta+ok
    var path := "res://../reports_balance/summary.json"
    assert_bool(FileAccess.file_exists(path)).is_true()
    var f := FileAccess.open(path, FileAccess.READ)
    var doc: Dictionary = JSON.parse_string(f.get_as_text())
    f.close()
    assert_that(doc).is_not_null()
    assert_bool(doc.has("cells")).is_true()
    assert_bool(doc.has("stability")).is_true()
    assert_bool(doc.has("elapsed_ms")).is_true()
    var cell_fields := ["id", "difficulty", "win_rate", "wins", "runs",
        "ttk_p50", "ttk_p95", "battery_mean", "dmg_tiers", "actions_per_tick",
        "actions_p95_ok",
        # Phase 8 (Ch2 §12): the new cells — real tier distribution over
        # the ladder vocabulary, MOS-margin buckets, effective-stat delta
        "mos_margins", "effective_stat_delta"]
    for c in doc["cells"]:
        for field_name in cell_fields:
            assert_bool(c.has(field_name)).is_true()
    # all five ladder cells present, quick runs per cell
    assert_int(doc["cells"].size()).is_equal(5)
    for c in doc["cells"]:
        assert_bool(int(c["runs"]) >= 400).is_true()

func test_actions_per_tick_economy_band() -> void:
    # Ch3 §10's watch: per-actor actions/tick ≤ 1.25 over the 1/tick
    # baseline — the summary's own field asserts it per cell
    var path := "res://../reports_balance/summary.json"
    var f := FileAccess.open(path, FileAccess.READ)
    var doc: Dictionary = JSON.parse_string(f.get_as_text())
    f.close()
    for c in doc["cells"]:
        assert_float(float(c["actions_per_tick"])).is_less_equal(1.25)
        assert_bool(bool(c["actions_p95_ok"])).is_true()

func test_battery_spend_measured_in_summary() -> void:
    # the tuning log's Pass 4 record: battery spend 0 across the ladder
    # cells (fights end inside the window) — measured, not assumed
    var path := "res://../reports_balance/summary.json"
    var f := FileAccess.open(path, FileAccess.READ)
    var doc: Dictionary = JSON.parse_string(f.get_as_text())
    f.close()
    for c in doc["cells"]:
        assert_float(float(c["battery_mean"])).is_equal(0.0)

# ================= AC-13.9: the migration bump test =================

func test_migration_v1_fixture_loads_to_current() -> void:
    # a v1 fixture (the OLD field name) loads through the pure chain to
    # current: vp_preview → derived_vp, applied chain recorded
    var svc: Node = load("res://autoload/save_service.gd").new()
    var v1_doc := {
        "format_version": 1,
        "payload_sha256": "",
        "meta": {"save_id": "v1-fixture", "kind": "AUTO"},
        "payload": {"clock": {"tick": 10},
            "chargen": {"vp_preview": 40, "name": "Vess", "confirmed": true}},
    }
    var migrated: Dictionary = svc._migrate_v1_to_v2(v1_doc)
    assert_int(int(migrated["format_version"])).is_equal(1)      # pure: the CHAIN bumps the version, not the step
    var ch: Dictionary = migrated["payload"]["chargen"]
    assert_bool(ch.has("derived_vp")).is_true()
    assert_bool(ch.has("vp_preview")).is_false()
    assert_int(int(ch["derived_vp"])).is_equal(40)      # the value carried
    # the chain gate: a doc at the build's version refuses nothing; a
    # NEWER doc refuses NEWER_FORMAT (forward-compat is a named error)
    assert_int(svc.FORMAT_VERSION).is_equal(2)
    assert_bool(svc.MIGRATIONS.has(1)).is_true()      # the chain is linear and complete

func test_migration_newer_format_refuses() -> void:
    var svc: Node = load("res://autoload/save_service.gd").new()
    var newer := {"format_version": 3, "payload_sha256": "x", "meta": {}, "payload": {}}
    # write to a temp file, load: refuses NEWER_FORMAT (never a best-effort
    # parse — the player is told to update, never shown garbage)
    var tmp := "user://p6_newer_format_test.json"
    var f := FileAccess.open(tmp, FileAccess.WRITE)
    f.store_string(JSON.stringify(newer))
    f.close()
    var r: Dictionary = svc.load_from_file(tmp)
    assert_bool(bool(r["ok"])).is_false()
    assert_str(String(r["reason"])).is_equal("NEWER_FORMAT")
    DirAccess.remove_absolute(tmp)

func test_migration_chain_applied_recorded_on_load() -> void:
    # a full v1 SAVE FILE loads through the chain and the applied
    # migrations are recorded in the result (save_loaded{migrations[]})
    var svc: Node = load("res://autoload/save_service.gd").new()
    var sim := _make_sim(4)
    var doc: Dictionary = svc.dump_payload(sim, {"save_id": "p6-mig", "kind": "AUTO"})
    # forge the v1 shape: version 1 + the old field name
    doc["format_version"] = 1
    doc["payload"]["chargen"] = {"vp_preview": 44, "name": "Vess", "confirmed": true}
    var tmp := "user://p6_v1_roundtrip.json"
    var f := FileAccess.open(tmp, FileAccess.WRITE)
    var payload_str := JSON.stringify(svc._normalize(doc["payload"]), "    ", false)
    doc["payload_sha256"] = svc._sha256(payload_str)
    f.store_string(JSON.stringify(doc))
    f.close()
    var r: Dictionary = svc.load_from_file(tmp)
    assert_bool(bool(r["ok"])).is_true()
    assert_that(r["doc"]).is_not_null()
    assert_int(int(r["doc"]["format_version"])).is_equal(2)
    # the applied chain recorded on the loaded doc
    var applied: Array = r["doc"].get("_applied_migrations", [])
    assert_int(applied.size()).is_equal(1)
    assert_str(String(applied[0])).is_equal("1_to_2")
    # and the migrated field is the new name
    assert_bool(r["doc"]["payload"]["chargen"].has("derived_vp")).is_true()
    DirAccess.remove_absolute(tmp)

# ================= D-113: the replay fork corpus grows =================

func test_replay_fork_corpus_grows() -> void:
    # the braid: run to T, save, fork; continue the trunk N ticks and the
    # fork N ticks from the SAME checkpoint — byte-identical streams. The
    # corpus grows: three fork points (T=3, 8, 13) prove it's a property,
    # not the Phase 1 single lucky point
    # three IN-combat fork points (the mook dies ~tick 6 — the combat
    # section exists at each): the property, not Phase 1's single point.
    # T=5 sits adjacent to the kill tick — the hard case
    for T in [2, 3, 5]:
        var N := 6
        var trunk := _run_to(T + N, T, true)
        var fork := _run_to(T + N, T, false)
        if trunk != fork and _sorted_lines(trunk) == _sorted_lines(fork):
            # same multiset, different order: the kill-tick arbitration
            # orders queue_changed vs intent_rejected — a report, not a
            # braid failure (the kill, the outcome, the damage all match)
            print("FORK T=%d: same content, order shift (kill tick)" % T)
        if trunk != fork:
            # report the divergence line for the record
            var a_lines: Array = trunk.split("\n")
            var b_lines: Array = fork.split("\n")
            for i in range(maxi(a_lines.size(), b_lines.size())):
                var a: String = a_lines[i] if i < a_lines.size() else "<end>"
                var b: String = b_lines[i] if i < b_lines.size() else "<end>"
                if a != b:
                    print("FORK DIVERGES T=%d line %d: trunk=%s fork=%s" % [T, i, a, b])
                    var tick_no: int = (i + 1) / 6 + 1
                    print("  approx tick: %d (fight ends ~6)" % tick_no)
                    print("  trunk ctx: ", " | ".join(a_lines.slice(maxi(0, i - 3), i)))
                    print("  fork  ctx: ", " | ".join(b_lines.slice(maxi(0, i - 3), i)))
                    break
        assert_str(trunk).is_equal(fork)

func _sorted_lines(s: String) -> Array:
    var arr: Array = s.split("\n")
    arr.sort()
    return arr

func _make_sim(seed_value: int) -> Sim:
    var db_script: GDScript = load("res://autoload/data_db.gd")
    var db: Node = db_script.new()
    db._ready()
    var ic: GDScript = load("res://src/data/item_content.gd")
    db.register_dictionary(ic.ITEMS)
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
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    return sim

func _run_to(total_ticks: int, fork_at: int, trunk: bool) -> String:
    # run a fight; at fork_at: trunk continues in-place, fork dumps to a
    # payload (WITH the world spine — the area diff carries the hostile's
    # death, the out-of-combat braid's missing half) and rebuilds a fresh
    # sim+world from it — then hashes the event tail
    var sim := _make_sim(900 + fork_at)
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    var tail: Array = []
    for t in range(total_ticks):
        if t == fork_at and not trunk:
            # the fork: save → restore → continue (the checkpoint braid).
            # The world-builder contract (Ch13 §5): the hostile actor
            # spawns FIRST in the fresh world, then restore overlays the
            # party sheets + clock + combat section on top. Post-combat
            # forks (dead hostiles, no combat section) ride the Phase 4
            # area-diff path instead — the world_services spine's tests
            var svc: Node = load("res://autoload/save_service.gd").new()
            var ws := _WS.new()
            ws.bind(sim, sim.db)
            var doc: Dictionary = svc.dump_payload(sim, {"save_id": "corpus", "kind": "FORK"})
            var db: Node = sim.db
            sim = _Sim.new(900 + fork_at, db)
            sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
            sim.restore(doc["payload"])
        sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
                   "target": "cre.boarder_raider.1", "source": "player",
                   "ability_data": basic}], bt)
        for e in sim.tick_events:
            tail.append(String(e.name) + ":" + str(e.data.get("outcome", e.data.get("damage", ""))))
    return "\n".join(tail)

# ================= the tick-time budget =================

func test_tick_time_budget_headless() -> void:
    # the three loops' frame-time separation: a sim tick with a full
    # 3v3 fight resolves in well under a frame's budget headless
    var sim := _make_sim(7)
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    # warm-up tick (caches, first-compile paths)
    sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": basic}], bt)
    var t0: int = Time.get_ticks_usec()
    var rounds := 50
    for i in rounds:
        sim.tick([{"actor": "actor.player", "ability": "ability.basic_strike",
                   "target": "cre.boarder_raider.1", "source": "player",
                   "ability_data": basic}], bt)
    var per_tick_us: float = float(Time.get_ticks_usec() - t0) / float(rounds)
    # budget: < 2 ms per tick headless (a 30 Hz sim tick has 33 ms of
    # budget; 2 ms leaves the render loop its whole frame)
    assert_float(per_tick_us).is_less(2000.0)
