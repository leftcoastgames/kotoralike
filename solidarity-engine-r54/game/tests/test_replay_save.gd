# test_replay_save.gd — the Phase 1 exit gates: golden replay + save fork test
# (Ch1 §6; Ch13 §6 braid; the plan's Phase 1 exit criteria)
extends GdUnitTestSuite
## Test Suite: replay determinism + save-as-verified-checkpoint

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")
const _Replay := preload("res://src/sim/replay_runner.gd")

func _make_db() -> Node:
    var s: GDScript = load("res://autoload/data_db.gd")
    var n: Node = s.new()
    n._ready()
    return n

func _build_bunk_room(seed_value: int) -> Sim:
    # THE-SPIRE.md Phase 1: the Captain alone vs one boarder in the bunk room
    var sim: Sim = _Sim.new(seed_value, _make_db())
    var p := _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
               "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 10}
    p.learned = []
    p.weapon_id = &"item.torchsword"
    p.init_vitality()
    sim.add_actor(p)
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    return sim

# THE-SPIRE.md Phase 1 script: the player swings every tick (the intent
# stream IS the player — the leader has no stance, D-57)
func _script_intents(sim: Sim, tick_no: int) -> Array:
    return [{"actor": "actor.player", "ability": "ability.basic_strike",
             "target": "cre.boarder_raider.1", "source": "player",
             "ability_data": sim.db.resolve(&"ability.basic_strike")}]

# ---- golden replay: same seed + same intents => byte-identical ------------------
func test_golden_replay_byte_identical() -> void:
    var hashes: Array = []
    for run in range(3):
        var sim := _build_bunk_room(20261123)
        var bt := _BT.new()
        for t in range(1, 21):
            sim.tick(_script_intents(sim, t), bt)
        hashes.append(sim.event_log_hash())
    assert_that(hashes[0]).is_equal(hashes[1])
    assert_that(hashes[1]).is_equal(hashes[2])
    # the fixture's own run (content/core/spire/bunk_room.json records the hash
    # at generation time; the runner recomputes from the same seed)

# ---- the fixture round-trips: json -> replay -> same hash -----------------------
func test_bunk_room_fixture_replays() -> void:
    var f := FileAccess.open("res://content/core/spire/bunk_room.json", FileAccess.READ)
    assert_that(f).is_not_null()
    var fixture: Dictionary = JSON.parse_string(f.get_as_text())
    assert_int(int(fixture["run_seed"])).is_equal(20261123)
    var sim: Sim = _build_bunk_room(int(fixture["run_seed"]))
    var bt := _BT.new()
    for tick_no in range(1, int(fixture["tick_cap"]) + 1):
        var intents: Array = []
        var tk := str(tick_no)
        if fixture["intents"].has(tk):
            for i in fixture["intents"][tk]:
                intents.append({"actor": i["actor"], "ability": i["ability"],
                                "target": i["target"], "source": i["source"],
                                "ability_data": sim.db.resolve(StringName(String(i["ability"])))})
        sim.tick(intents, bt)
    # deterministic: two fixture replays agree
    var sim2 := _build_bunk_room(int(fixture["run_seed"]))
    for tick_no in range(1, int(fixture["tick_cap"]) + 1):
        var intents: Array = []
        var tk := str(tick_no)
        if fixture["intents"].has(tk):
            for i in fixture["intents"][tk]:
                intents.append({"actor": i["actor"], "ability": i["ability"],
                                "target": i["target"], "source": i["source"],
                                "ability_data": sim2.db.resolve(StringName(String(i["ability"])))})
        sim2.tick(intents, _BT.new())
    assert_that(sim.event_log_hash()).is_equal(sim2.event_log_hash())
    # the fight resolves: mook dies inside 20 ticks (bunk-room reference cell)
    var hostile: SimActor = sim.actors[1]
    assert_bool(hostile.dead).is_true()

# ---- save at tick T, restore, identical event log from T onward ------------------
func test_save_fork_test_byte_identical_from_T() -> void:
    # Ch13 §6 fork test: (a) run to T, save; continue N ticks -> stream A.
    # (b) restore the save, run N ticks -> stream B. A == B byte-identical.
    # T must fall INSIDE the fight (the mook dies ~tick 6): T=3, N=12.
    var T := 3
    var N := 12
    var s1 := _run_to(T, N, true)     # continue (with the save in between)
    var s2 := _run_to(T, N, false)    # fork: fresh sim from the dumped payload
    assert_str(s1).is_equal(s2)

func _run_to(t: int, n: int, continuous: bool) -> String:
    var save_script: GDScript = load("res://autoload/save_service.gd")
    var svc: Node = save_script.new()
    var sim := _build_bunk_room(20261123)
    var bt := _BT.new()
    for t_i in range(1, t + 1):
        sim.tick(_script_intents(sim, t_i), bt)
    # save at T (the dump is the payload contract; writing to disk optional here)
    var doc: Dictionary = svc.dump_payload(sim, {"save_id": "fork-T", "kind": "AUTO"})
    if continuous:
        # (a) continue the ORIGINAL sim
        for t_i in range(t + 1, t + n + 1):
            sim.tick(_script_intents(sim, t_i), bt)
        return _suffix_lines(sim, t)
    # (b) restore into a fresh sim and continue. The world (hostile actors)
    # spawns FIRST (the world-builder), then restore overlays party sheets +
    # clock + the combat section (initiative/threat/battery/queues land on the
    # spawned hostile — Ch13 §5's sources-vs-derived split, Phase 1 form).
    var sim2: Sim = _Sim.new(int(doc["payload"]["clock"]["run_seed"]), _make_db())
    sim2.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    sim2.restore(doc["payload"])
    for t_i in range(t + 1, t + n + 1):
        sim2.tick(_script_intents(sim2, t_i), bt)
    return _suffix_lines(sim2, t)

func _damage_done_to_hostile(sim: Sim, upto_tick: int) -> int:
    var total := 0
    for e in sim.event_log:
        if e.tick <= upto_tick and e.name == "action_resolved" and e.data.get("target", "") == "cre.boarder_raider.1":
            total += int(e.data.get("damage", 0))
    return total

func _suffix_lines(sim: Sim, from_tick: int) -> String:
    var lines: Array = []
    for e in sim.event_log:
        if e.tick > from_tick:
            lines.append(e.to_line())
    return "\n".join(PackedStringArray(lines))

# ---- file save/load with hash + atomic rename ------------------------------------
func test_save_file_round_trip_and_hash() -> void:
    var save_script: GDScript = load("res://autoload/save_service.gd")
    var svc: Node = save_script.new()
    var sim := _build_bunk_room(20261123)
    var bt := _BT.new()
    for t in range(1, 6):
        sim.tick(_script_intents(sim, t), bt)
    var path := "user://test_save_slot.json"
    var res: Dictionary = svc.save_to_file(sim, {"save_id": "s1", "kind": "MANUAL"}, path)
    assert_bool(res["ok"]).is_true()
    var loaded: Dictionary = svc.load_from_file(path)
    assert_bool(loaded["ok"]).is_true()
    assert_int(int(loaded["doc"]["payload"]["clock"]["tick_index"])).is_equal(5)
    # tamper: corrupt the payload -> refuse CORRUPT, never partially trust
    var f := FileAccess.open(path, FileAccess.READ)
    var raw: String = f.get_as_text()
    f.close()
    raw = raw.replace("\"tick_index\": 5", "\"tick_index\": 99")
    var f2 := FileAccess.open(path, FileAccess.WRITE)
    f2.store_string(raw)
    f2.close()
    var refused: Dictionary = svc.load_from_file(path)
    assert_bool(refused["ok"]).is_false()
    assert_that(refused["reason"]).is_equal("CORRUPT")
    # cleanup
    DirAccess.remove_absolute(path)
