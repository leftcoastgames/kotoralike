# vertical_slice.gd — the golden slice lane (Ch16 §15/§17 AC-16.13; D-138)
# The ratchet, run headless in ONE command: cold open → creator → first
# planet → first autosave plays through the same slice_room the rendered
# shots use; the save loads through the migration chain with its REAL pack
# stack; the replay fork proves D-113 on the slice's own save (restore is
# invisible to determinism, and a divergent intent forks the stream); the
# spec-corpus golden fixture migrates fv1→fv2 and then refuses
# MISSING_PACK by name — content-done measured, not vibes: pack.ch1_docks
# is the first content milestone this build honestly does not carry.
#
# Run: godot --headless --path game -s tools/vertical_slice.gd
# Exit 0 = the ratchet holds; 1 = it does not (fail closed, one report).
extends SceneTree

const LEG_METAS := ["cold_open_done", "mirror_confirmed", "mirror_spent",
    "mirror_double_refused", "credit_fired", "music_state_after",
    "duck_released", "creature_credit_fired", "autosave_written",
    "autosave_roundtrip"]

var _fails: Array = []


func _initialize() -> void:
    _run()


func _run() -> void:
    # ---- 1. play the slice (the room IS the run) --------------------------
    var room: Node = load("res://tests/slice_room.tscn").instantiate()
    root.add_child(room)
    for i in range(3):
        await process_frame          # the room's _ready boots sim/ws/credits
    for step in range(5):
        room.next_step()
        await process_frame
    var legs_green := 0
    for meta in LEG_METAS:
        var v = room.get_meta(meta, null)
        if not _truthy(v):
            _fail("leg %s not green (=%s)" % [meta, v])
        else:
            legs_green += 1
    print("SLICE legs: %d/%d green" % [legs_green, LEG_METAS.size()])

    # ---- 2. the autosave loads through the chain, packs and all -----------
    var SaveSvc: GDScript = load("res://autoload/save_service.gd")
    var svc = SaveSvc.new()
    var slice_path := "res://../saves/first_planet_auto.json"
    if not FileAccess.file_exists(slice_path):
        _fail("slice autosave missing: %s" % slice_path)
    else:
        var lr: Dictionary = svc.load_from_file(slice_path)
        if not bool(lr.get("ok", false)):
            _fail("slice autosave refused: %s %s" % [lr.get("reason", ""), lr.get("detail", "")])
        else:
            var doc: Dictionary = lr["doc"]
            var packs: Array = (doc["payload"] as Dictionary).get("packs",
                doc.get("packs", []))
            var ids := []
            for p in packs:
                ids.append(String(p.get("pack_id", "")))
            if ids != ["pack.core"]:
                _fail("slice save pack stack is %s (want [pack.core])" % str(ids))
            else:
                var sections: Array = (doc["payload"] as Dictionary).keys()
                sections.sort()
                print("SLICE save: fv%d, packs %s, sections %s" % [int(doc["format_version"]),
                    str(ids), str(sections)])

            # ---- 3. the replay fork (D-113) on the slice's own save --------
            # restore is invisible to determinism: two restores + identical
            # intents -> identical event streams; one divergent intent forks.
            var db_script: GDScript = load("res://autoload/data_db.gd")
            var db = db_script.new()
            db._ready()
            var sim_dump: Dictionary = doc["payload"]["sim"]
            var seed_value := int(sim_dump["clock"]["run_seed"])
            var h := _fork_hash(db, seed_value, sim_dump, false)
            var h2 := _fork_hash(db, seed_value, sim_dump, false)
            var hd := _fork_hash(db, seed_value, sim_dump, true)
            if h == "" or h != h2:
                _fail("D-113 fork: identical restores diverged (%s vs %s)" % [h, h2])
            elif hd == h:
                _fail("D-113 fork: the divergent intent did NOT fork the stream")
            else:
                print("SLICE fork: identical restores hash-equal; divergent intent forks (D-113)")

    # ---- 4. the corpus golden: migrate clean, refuse honestly --------------
    var golden := "res://../examples/save/first_planet_auto.json"
    if FileAccess.file_exists(golden):
        var gr: Dictionary = svc.load_from_file(golden)
        # the refusal we EXPECT: format chain applied (no NEWER_FORMAT, no
        # CORRUPT-on-format), then the pack gate names the missing milestone
        if bool(gr.get("ok", false)):
            _fail("corpus golden loaded fully — pack.ch1_docks exists now? update this lane")
        elif String(gr.get("reason", "")) != "MISSING_PACK":
            _fail("corpus golden refused '%s' (want MISSING_PACK after clean migration)" % gr.get("reason", ""))
        elif not String(gr.get("detail", "")).contains("pack.ch1_docks"):
            _fail("corpus golden refusal does not name pack.ch1_docks: %s" % gr.get("detail", ""))
        else:
            print("SLICE golden: fv1 migrates through the chain, then refuses by name —",
                " content-done measured (pack.ch1_docks is the first content milestone)")
    else:
        _fail("corpus golden fixture missing: %s" % golden)

    # ---- 5. content-done, not vibes ----------------------------------------
    var IdReg: GDScript = load("res://src/sim/id_registry.gd")
    var all: Dictionary = IdReg.enumerate_ids()
    var Manifest: GDScript = load("res://src/data/pack_manifest.gd")
    var ledger_rows: int = 0
    for p in Manifest.PACKS:
        ledger_rows += int((p["ledger"] as Array).size())
    print("SLICE content-done: areas=%d abilities=%d trees=%d items=%d creatures=%d quests=%d flags=%d ledger=%d" % [
        all["area"].size(), all["ability"].size(), all["tree"].size(), all["item"].size(),
        all["cre"].size(), all["quest"].size(), all["flag"].size(), ledger_rows])

    # ---- the verdict --------------------------------------------------------
    if _fails.is_empty():
        print("VERTICAL SLICE: GREEN (the ratchet holds)")
        quit(0)
    else:
        for f in _fails:
            printerr("SLICE FAIL: ", f)
        printerr("VERTICAL SLICE: RED (%d)" % _fails.size())
        quit(1)


func _fork_hash(db, seed_value: int, sim_dump: Dictionary, diverge: bool) -> String:
    # rebuild from the save (restore is the checkpoint's proof), run the
    # same post-save ticks; when diverge, inject one intent that cannot
    # resolve — the stream must fork, deterministically
    var Sim: GDScript = load("res://src/sim/sim.gd")
    var sim = Sim.new(seed_value, db)
    sim.restore(sim_dump)
    var intents := []
    var ability = db.resolve(&"ability.basic_strike")
    for t in range(10):
        intents.append({"actor": "actor.player", "ability": "ability.basic_strike",
            "target": "cre.boarder_raider.1", "source": "player",
            "ability_data": ability})
        if diverge and t == 3:
            intents.append({"actor": "actor.player", "ability": "ability.no_such",
                "target": "cre.boarder_raider.1", "source": "player",
                "ability_data": null})
    for t in range(10):
        sim.tick([intents[t]], null)
    return sim.event_log_hash()


func _fail(msg: String) -> void:
    _fails.append(msg)


func _truthy(v) -> bool:
    # leg metas are typed differently (bools, strings, numbers) — the
    # rendered harness prints them as-is; truth here is non-empty
    if v == null:
        return false
    if typeof(v) == TYPE_BOOL:
        return v
    if typeof(v) == TYPE_STRING:
        return String(v) != ""
    if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
        return float(v) != 0.0
    return true
