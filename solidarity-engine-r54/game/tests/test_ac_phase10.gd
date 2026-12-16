# test_ac_phase10.gd — Phase 10: world & interaction depth (Ch8/Ch10).
# AC-8.8 corpse containers, nav LOS for AoE, AC-8.10 NPC reactions.
extends GdUnitTestSuite

var _Sim: GDScript = preload("res://src/sim/sim.gd")
var _Actor: GDScript = preload("res://src/sim/sim_actor.gd")
var _WS: GDScript = preload("res://src/sim/world_services.gd")
var _WorldService: GDScript = preload("res://src/sim/world/world_service.gd")
var _BT: GDScript = preload("res://src/sim/companion_bt.gd")

func _db() -> Node:
    var db: Node = load("res://autoload/data_db.gd").new()
    db._ready()
    # the grenade + drop-table items live in item_content (registered by
    # the composition in game; bare tests register it themselves)
    var ic: GDScript = load("res://src/data/item_content.gd")
    db.register_dictionary(ic.ITEMS)
    return db

func _player() -> SimActor:
    var p: SimActor = _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 14, "SPATIAL": 12, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
               "LOGICAL": 13, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
    p.weapon_id = &"item.torchsword"
    p.init_vitality()
    return p

func _events_named(sim: Sim, name: String) -> Array:
    var out: Array = []
    for e in sim.event_log:
        if e.name == name:
            out.append(e)
    return out

# ---- AC-8.8: corpse containers --------------------------------------------------

func test_corpse_declared_with_drops_table() -> void:
    # a hostile with a drops table despawns into a corpse container: the
    # placeable declares + the inventory container carries the table
    var sim: Sim = _Sim.new(201, _db())
    var ws = _WS.new()
    ws.bind(sim, sim.db)
    sim.add_actor(_player())
    var hostile: SimActor = sim.spawn_hostile(&"cre.boarder_raider", &"raider_test", Vector3(0, 0, 3))
    assert_that(hostile).is_not_null()
    # the kill hook fires (the director's zero-VP path calls it)
    sim.kill_hook.call(sim, "raider_test")
    # the corpse placeable exists, at the death position
    var found := false
    for obj in ws.interaction.declared_objects():
        if String(obj.get("id", "")) == "corpse.raider_test":
            found = true
            assert_str(String(obj.get("kind", ""))).is_equal("CONTAINER")
            assert_str(String(obj.get("corpse_of", ""))).is_equal("raider_test")
    assert_bool(found).is_true()
    # the loot table opened ONCE draws from the stream (replay-stable)
    var evs: Array = ws.interaction.interact(sim, {"kind": "interact",
        "actor": "actor.player", "target": "corpse.raider_test"})
    var opened := false
    for e in evs:
        if e.name == "object_opened" and String(e.data.get("object", "")) == "corpse.raider_test":
            opened = true
    assert_bool(opened).is_true()

func test_corpse_loot_replay_stable() -> void:
    # the same seed draws the same loot on a forked save (D-143 discipline)
    var results: Array = []
    for run in range(2):
        var sim: Sim = _Sim.new(202, _db())
        var ws = _WS.new()
        ws.bind(sim, sim.db)
        sim.add_actor(_player())
        sim.spawn_hostile(&"cre.boarder_raider", &"raider_test", Vector3(0, 0, 3))
        sim.kill_hook.call(sim, "raider_test")
        var evs: Array = ws.interaction.interact(sim, {"kind": "interact",
            "actor": "actor.player", "target": "corpse.raider_test"})
        var loot: Array = []
        for e in evs:
            if e.name == "item_acquired":
                loot.append(String(e.data.get("item", "")))
        loot.sort()
        results.append(loot)
    assert_array(results[0]).is_equal(results[1])

func test_corpse_none_without_drops() -> void:
    # a creature with no drops table leaves NO corpse container (no empty
    # husks that read as lootable)
    var sim: Sim = _Sim.new(203, _db())
    var ws = _WS.new()
    ws.bind(sim, sim.db)
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"raider_test", Vector3(0, 0, 3))
    # strip the drops: use a fresh creature data with empty table
    var ws_world = sim.world_ref
    # simulate: declare a hostile whose creature has no drops — use the
    # world service directly with a hand-built victim
    var victim: SimActor = _Actor.new()
    victim.id = &"nodrops_victim"
    victim.creature_id = &""        # no creature data -> no corpse
    sim.actors.append(victim)
    ws_world.record_kill(sim, "nodrops_victim")
    for obj in ws.interaction.declared_objects():
        if String(obj.get("id", "")).begins_with("corpse.nodrops"):
            fail("corpse declared for a drops-less creature")
    assert_bool(true).is_true()

# ---- nav LOS for AoE --------------------------------------------------------------

func test_los_blocks_aoe_contest() -> void:
    # a blocker wall between the blast and a target excludes the target
    # (aoe_blocked event; the contest list fragments)
    var sim: Sim = _Sim.new(204, _db())
    sim.add_actor(_player())
    # geometry: the blast lands at the AIMED target (center = target
    # position). Put the wall BETWEEN the blast center and one victim:
    # center (0,0,2) [the aimed target]; covered victim at (0,0,-2) behind
    # the crate wall at z=0 (span -1.2..1.2 — the line (0,0,2)->(0,0,-2)
    # crosses z=0 at x=0, inside the span -> BLOCKED); exposed victim at
    # (3,0,-2): line (0,0,2)->(3,0,-2) crosses z=0 at x=1.5 > 1.2 -> clear.
    var aimed: SimActor = sim.spawn_hostile(&"cre.boarder_raider", &"aimed", Vector3(0, 0, 2.0))
    var covered: SimActor = sim.spawn_hostile(&"cre.boarder_raider", &"covered", Vector3(0, 0, -0.5))
    # within the 3 m radius, on the near side of the wall (z=1): the
    # sightline from center (0,0,2) never crosses z=0 -> clear
    var exposed: SimActor = sim.spawn_hostile(&"cre.boarder_raider", &"exposed", Vector3(2.2, 0, 1.0))
    var world = _WorldService.new()
    world.register_area({"id": "test_los", "name_key": "x",
        "nav_graph": {"blockers": [
            {"p1": Vector3(-1.2, 0, 0), "p2": Vector3(1.2, 0, 0)}]}})
    world.current_area = "test_los"
    sim.world_ref = world
    sim.tick([{"kind": "throw", "actor": "actor.player",
               "item": "item.frag_grenade", "target": "aimed"}])
    # run ticks until the throw resolves
    for i in range(6):
        sim.tick([])
    var aoe: Dictionary = {}
    for e in sim.event_log:
        if e.name == "aoe_resolved":
            aoe = e.data
    assert_bool(aoe.is_empty()).is_false()
    var hit_ids: Array = []
    for h in aoe.get("hits", []):
        hit_ids.append(String(h["target"]))
    # aimed (center) + exposed contest; covered is excluded by the wall
    assert_bool(hit_ids.has("aimed")).is_true()
    assert_bool(hit_ids.has("exposed")).is_true()
    assert_bool(hit_ids.has("covered")).is_false()
    var blocked := false
    for e in _events_named(sim, "aoe_blocked"):
        if String(e.data.get("target", "")) == "covered":
            blocked = true
    assert_bool(blocked).is_true()

func test_los_absent_world_means_no_blockers() -> void:
    # bare sims (no world ref) behave exactly as before — golden hashes
    # depend on it
    var sim: Sim = _Sim.new(205, _db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"victim", Vector3(0, 0, 2))
    assert_that(sim.world_ref).is_null()
    sim.tick([{"kind": "throw", "actor": "actor.player",
               "item": "item.frag_grenade", "target": "victim"}])
    for i in range(6):
        sim.tick([])
    var aoe: Dictionary = {}
    for e in sim.event_log:
        if e.name == "aoe_resolved":
            aoe = e.data
    assert_bool(aoe.is_empty()).is_false()
    var blocked := _events_named(sim, "aoe_blocked").size()
    assert_int(blocked).is_equal(0)

func test_segments_cross_geometry() -> void:
    # the pure geometry: crossing, parallel, and touching cases. The math
    # moved to world_nav (r22 pass III, E-105's bridge) — the director no
    # longer carries it; the host owns the identical functions.
    var wn: GDScript = load("res://src/sim/world_nav.gd")
    var host = wn.new()
    assert_bool(host._segments_cross(
        Vector3(0, 0, 0), Vector3(0, 0, -2),
        Vector3(-1, 0, -1), Vector3(1, 0, -1))).is_true()
    assert_bool(host._segments_cross(
        Vector3(0, 0, 0), Vector3(2, 0, -2),
        Vector3(-1, 0, -1), Vector3(1, 0, -1))).is_false()   # crosses z=-1 at x=1.25, outside the wall
    assert_bool(host._segments_cross(
        Vector3(0, 0, 0), Vector3(3, 0, 0),
        Vector3(1, 0, -1), Vector3(1, 0, 1))).is_true()      # perpendicular cross

# ---- AC-8.10: NPC reactions --------------------------------------------------------

func _reaction_sim(seed: int) -> Array:
    # a sim + composition with the quartermaster declared and the mutiny
    # stance set to the given token
    var sim: Sim = _Sim.new(seed, _db())
    var ws = _WS.new()
    ws.bind(sim, sim.db)
    sim.add_actor(_player())
    ws.interaction.declare({"id": "npc.quartermaster", "kind": "NPC",
        "prompt_key": "prompt_talk", "position": Vector3(1, 0, 1),
        "npc_id": "npc.quartermaster"})
    return [sim, ws]

func test_reaction_fires_on_choice_memory() -> void:
    # LOYALIST stance: the cold bark fires + stock_locked flag lands +
    # reaction_fired persists in the diff
    var sim: Sim = _reaction_sim(207)[0]
    sim.choice_memory.set_choice("global", "mutiny.stance", "CHOICE.MUTINY.LOYALIST")
    sim.world_ref.reaction_sweep(sim, sim.choice_memory)
    var fired := false
    for e in _events_named(sim, "reaction_fired"):
        if String(e.data.get("rule", "")) == "rx_quartermaster_cold":
            fired = true
    assert_bool(fired).is_true()
    var barked := false
    for e in _events_named(sim, "npc_barked"):
        if String(e.data.get("npc", "")) == "npc.quartermaster":
            barked = true
    assert_bool(barked).is_true()
    # the flag effect landed (scope "npc", id "stock_locked")
    assert_bool(bool(sim.choice_memory.get_value(&"npc", &"stock_locked", false))).is_true()
    # once: the second sweep does not re-fire
    sim.world_ref.reaction_sweep(sim, sim.choice_memory)
    var count := 0
    for e in _events_named(sim, "reaction_fired"):
        if String(e.data.get("rule", "")) == "rx_quartermaster_cold":
            count += 1
    assert_int(count).is_equal(1)

func test_reaction_bark_cooldown() -> void:
    # FB-DLG-06: barks under cooldown suppress — effects still fire
    var sim: Sim = _Sim.new(208, _db())
    var ws = _WS.new()
    ws.bind(sim, sim.db)
    sim.add_actor(_player())
    ws.interaction.declare({"id": "npc.quartermaster", "kind": "NPC",
        "prompt_key": "prompt_talk", "position": Vector3(1, 0, 1)})
    sim.choice_memory.set_choice("global", "mutiny.stance", "CHOICE.MUTINY.LOYALIST")
    # fire once (bark lands), then re-arm the rule by clearing its
    # once-record and re-sweeping within the cooldown
    sim.world_ref.reaction_sweep(sim, sim.choice_memory)
    sim.world_ref._diff_of(sim.world_ref.current_area)["reaction_fired"].clear()
    sim.world_ref._bark_last_tick["npc.quartermaster"] = sim.tick_index   # simulate immediate re-fire
    sim.world_ref.reaction_sweep(sim, sim.choice_memory)
    var suppressed := 0
    for e in _events_named(sim, "bark_suppressed"):
        if String(e.data.get("npc", "")) == "npc.quartermaster":
            suppressed += 1
    assert_int(suppressed).is_equal(1)

func test_reaction_absent_npc_does_not_fire() -> void:
    # no quartermaster in the area: the rule holds fire
    var sim: Sim = _Sim.new(209, _db())
    var ws = _WS.new()
    ws.bind(sim, sim.db)
    sim.add_actor(_player())
    sim.choice_memory.set_choice("global", "mutiny.stance", "CHOICE.MUTINY.LOYALIST")
    sim.world_ref.reaction_sweep(sim, sim.choice_memory)
    assert_int(_events_named(sim, "reaction_fired").size()).is_equal(0)

func test_reaction_bark_variant_stream() -> void:
    # bark variants draw from stream(npc, "bark") — same seed, same variant
    var picks: Array = []
    for run in range(2):
        var sim: Sim = _reaction_sim(210)[0]
        sim.choice_memory.set_choice("global", "mutiny.stance", "CHOICE.MUTINY.LOYALIST")
        sim.world_ref.reaction_sweep(sim, sim.choice_memory)
        for e in _events_named(sim, "npc_barked"):
            picks.append(String(e.data.get("bark_key", "")))
    assert_str(picks[0]).is_equal(picks[1])     # deterministic draw
