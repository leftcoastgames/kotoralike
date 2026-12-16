# compile_check.gd — Phase 1 boot check: load every sim class, build the bunk-room
# fight, run ticks headless, print the event log hash. Run via:
#   godot --headless --script tests/compile_check.gd
# (gdUnit4 suite lands next; this catches parse errors and wiring fast.)
extends SceneTree

func _init() -> void:
    var failures: Array = []
    var sim: Sim = _build_sim(1234)
    if sim == null:
        print("COMPILE FAIL: sim could not be built")
        quit(1)
        return
    # run 20 ticks with a scripted intent: player basic attack each tick
    var bt := CompanionBT.new()
    for i in range(20):
        var intents: Array = []
        if i == 2:
            intents.append({"actor": "actor.player", "ability": "ability.basic_strike",
                            "target": "cre.boarder_raider.1", "source": "player",
                            "ability_data": sim.db.resolve(&"ability.basic_strike")})
        sim.tick(intents, bt)
    print("ticks: ", sim.tick_index, " | events: ", sim.event_log.size())
    print("hash: ", sim.event_log_hash())
    print("hostile vp: ", sim.actors[1].vp if sim.actors.size() > 1 else "n/a")
    # determinism: rebuild + rerun must produce the identical hash
    var sim2: Sim = _build_sim(1234)
    for i in range(20):
        var intents: Array = []
        if i == 2:
            intents.append({"actor": "actor.player", "ability": "ability.basic_strike",
                            "target": "cre.boarder_raider.1", "source": "player",
                            "ability_data": sim2.db.resolve(&"ability.basic_strike")})
        sim2.tick(intents, bt)
    if sim2.event_log_hash() != sim.event_log_hash():
        failures.append("determinism: hashes differ: %s vs %s" % [sim.event_log_hash(), sim2.event_log_hash()])
    if failures.is_empty():
        print("COMPILE CHECK: PASS")
        quit(0)
    else:
        for f in failures:
            print("FAIL: ", f)
        quit(1)

func _build_sim(seed_value: int) -> Variant:
    var db_script: GDScript = load("res://autoload/data_db.gd")
    var db: Node = db_script.new()
    db._ready()
    var sim: Sim = Sim.new(seed_value, db)
    # the player (Captain, Ch4 §2 roster seed)
    var player := SimActor.new()
    player.id = &"actor.player"
    player.display = "The Captain"
    player.faction = &"party"
    player.is_leader_flag = true
    player.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
                    "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 10}
    player.level = 1
    player.learned = []
    player.weapon_id = &"item.torchsword"
    player.init_vitality()
    sim.add_actor(player)
    # the boarder (bunk-room fight, THE-SPIRE.md)
    var hostile := sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    if hostile == null:
        print("COMPILE FAIL: hostile spawn failed")
        return null
    return sim
