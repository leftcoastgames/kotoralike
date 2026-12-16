# test_ac_phase17.gd — the r22 conformance pass III: D-151 (Godot-native
# nav/LOS) + the per-step perception sweep (AC-1.16). Raycast LOS on real
# physics bodies, nav-map waypoints, step-stamped discoveries, the room
# pre-filter, the stealth LOS gate, and the nav-fork round-trip.
#
# The servers need their commit cycles: every suite that drives a world
# host awaits physics frames after setup (the area-load contract — Ch8
# §3's "registers at load, syncs once" is a few server cycles headless).
extends GdUnitTestSuite
## Test Suite for the D-151 nav/LOS pass

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")
const _World := preload("res://src/sim/world/world_service.gd")
const _WorldNav := preload("res://src/sim/world_nav.gd")
const _INV := preload("res://src/sim/items/inventory_service.gd")
const _EQP := preload("res://src/sim/items/equipment_service.gd")

const STEPS_PER_TICK := 180

func _make_db() -> Node:
    var s: GDScript = load("res://autoload/data_db.gd")
    var n: Node = s.new()
    n._ready()
    var ic: GDScript = load("res://src/data/item_content.gd")
    n.register_dictionary(ic.ITEMS)
    return n

func _player() -> SimActor:
    var p := _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
               "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 8}
    p.init_vitality()
    return p

# the crate-wall area: a 12×8 room split by a wall at x∈[-1.2,1.2] with a
# doorway gap at z∈[2,4] — E-105's segment (the phase10 geometry) as a
# full-height wall, plus the walkable nav polys (full-edge adjacency) and
# the two-room graph
const WALL_AREA := {
    "id": "test_walls", "name_key": "x",
    "nav_graph": {
        # the wall: ONE segment along Z at x=0, spanning z -4..2 — the
        # doorway is the gap z∈[2,4]. E-105's authored-segment form; the
        # host lifts it into a full-height wall body.
        "blockers": [
            {"p1": Vector3(0, 0, -4.0), "p2": Vector3(0, 0, 2.0)},
        ],
        "rooms": [
            {"id": "west", "center": Vector3(-3, 0, 0), "size": Vector3(6, 4, 8)},
            {"id": "east", "center": Vector3(3, 0, 0), "size": Vector3(6, 4, 8)},
        ],
        "doors": [
            {"id": "door.w", "between": ["west", "east"], "open": true},
        ],
        # walkable polygons (clockwise from +Y, FULL-EDGE adjacency):
        # west-bottom, west-top, doorway, east-top, east-bottom
        "polys": [
            [[-6.0, 0, -4.0], [-0.2, 0, -4.0], [-0.2, 0, 2.0], [-6.0, 0, 2.0]],
            [[-6.0, 0, 2.0], [-0.2, 0, 2.0], [-0.2, 0, 4.0], [-6.0, 0, 4.0]],
            [[-0.2, 0, 2.0], [0.2, 0, 2.0], [0.2, 0, 4.0], [-0.2, 0, 4.0]],
            [[0.2, 0, 2.0], [6.0, 0, 2.0], [6.0, 0, 4.0], [0.2, 0, 4.0]],
            [[0.2, 0, -4.0], [6.0, 0, -4.0], [6.0, 0, 2.0], [0.2, 0, 2.0]],
        ],
    },
    "instances": [],
    "triggers": [],
}

func _world_with_host(sim: Sim, area := WALL_AREA) -> _World:
    var w := _World.new()
    w.register_area(area)
    w.current_area = String(area["id"])
    sim.world_ref = w
    return w

func _nav_sim(seed_value := 71, area := WALL_AREA) -> Sim:
    var sim: Sim = _Sim.new(seed_value, _make_db())
    sim.add_actor(_player())
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 40))
    _world_with_host(sim, area)
    return sim

func _events_named(sim: Sim, name: String) -> Array:
    var out: Array = []
    for e in sim.event_log:
        if e.name == name:
            out.append(e)
    return out

# ---- the LOS raycast (D-151's ONE rule) --------------------------------------------

func test_los_raycast_live_and_exact() -> void:
    # after the servers commit, the raycast answers: blocked through the
    # wall, clear through the doorway, clear around it. The host reports
    # the raycasts it actually answered (the honest-verification hook).
    var sim := _nav_sim()
    var host: _WorldNav = sim.world_ref.nav_host()
    await get_tree().physics_frame
    await get_tree().physics_frame
    await get_tree().physics_frame
    host.pump()
    assert_bool(host.raycast_live).is_true()
    # through the wall (west -> east at z=0): blocked
    assert_bool(host.los_clear(Vector3(-3, 0, 0), Vector3(3, 0, 0))).is_false()
    # through the doorway (z=3): clear
    assert_bool(host.los_clear(Vector3(-3, 0, 3), Vector3(3, 0, 3))).is_true()
    # same side: clear
    assert_bool(host.los_clear(Vector3(-5, 0, -3), Vector3(-2, 0, 1))).is_true()

func test_los_answers_identical_before_and_after_commit() -> void:
    # pre-commit (no frames awaited) the authored segment math answers;
    # post-commit the raycast answers — the same data, the same verdicts
    # (E-105's bridge: the swap is unobservable in the answers)
    var sim := _nav_sim()
    var host: _WorldNav = sim.world_ref.nav_host()
    var pre_blocked: bool = host.los_clear(Vector3(-3, 0, 0), Vector3(3, 0, 0))
    var pre_clear: bool = host.los_clear(Vector3(-3, 0, 3), Vector3(3, 0, 3))
    await get_tree().physics_frame
    await get_tree().physics_frame
    await get_tree().physics_frame
    host.pump()
    assert_bool(host.raycast_live).is_true()
    assert_bool(host.los_clear(Vector3(-3, 0, 0), Vector3(3, 0, 0))).is_false()
    assert_bool(host.los_clear(Vector3(-3, 0, 3), Vector3(3, 0, 3))).is_true()
    assert_bool(pre_blocked).is_false()
    assert_bool(pre_clear).is_true()

func test_aoe_blocked_by_raycast() -> void:
    # the phase10 semantics on the Godot-native mechanism: the blast
    # center to each radius-qualified target, walled = excluded +
    # aoe_blocked. The aimed target stands WEST near the wall; one victim
    # is EAST behind it (blocked), one is through the doorway (clear).
    var sim := _nav_sim(72)
    var host: _WorldNav = sim.world_ref.nav_host()
    var thrower: SimActor = sim.actors[0]
    thrower.position = Vector3(-3, 0, 0)
    var aimed: SimActor = sim.spawn_hostile(&"cre.boarder_raider", &"aimed", Vector3(-1, 0, 1.5))
    var behind: SimActor = sim.spawn_hostile(&"cre.boarder_raider", &"behind", Vector3(1.5, 0, 1.5))
    var near: SimActor = sim.spawn_hostile(&"cre.boarder_raider", &"near", Vector3(-2.5, 0, 1.6))
    var door_victim: SimActor = sim.spawn_hostile(&"cre.boarder_raider", &"door_victim", Vector3(0.5, 0, 3.2))
    await get_tree().physics_frame
    await get_tree().physics_frame
    await get_tree().physics_frame
    host.pump()
    var inv := _INV.new(sim.db, sim.rng)
    thrower.inventory = inv
    inv.acquire("party", "item.frag_grenade", 2, "seed", sim)
    sim.tick([{"kind": "throw", "actor": "actor.player",
               "item": "item.frag_grenade", "target": "aimed"}])
    for i in range(6):
        sim.tick([])
    var aoe: Dictionary = {}
    for e in sim.event_log:
        if e.name == "aoe_resolved":
            aoe = e.data
    assert_bool(aoe.is_empty()).is_false()
    var hits: Array = []
    for h in aoe.get("hits", []):
        hits.append(String(h["target"]))
    assert_bool(hits.has("aimed")).is_true()        # the blast center itself
    assert_bool(hits.has("near")).is_true()         # same side, clear LOS
    assert_bool(hits.has("door_victim")).is_true()  # through the open doorway
    assert_bool(hits.has("behind")).is_false()      # walled: excluded
    var blocked_target := ""
    for e in _events_named(sim, "aoe_blocked"):
        blocked_target = String(e.data.get("target", ""))
    assert_str(blocked_target).is_equal("behind")
    # the host actually raycast (not the authored fallback)
    assert_int(host.raycasts_answered).is_greater(0)

# ---- the nav map: pathing, waypoints, the iteration assert -------------------------

func test_path_routes_around_wall() -> void:
    # the nav map routes west→east through the doorway — never through
    # the wall; the route's waypoints are walkable
    var sim := _nav_sim()
    var host: _WorldNav = sim.world_ref.nav_host()
    await get_tree().physics_frame
    await get_tree().physics_frame
    await get_tree().physics_frame
    host.pump()
    var p: PackedVector3Array = host.path_get(Vector3(-4, 0, 0), Vector3(4, 0, 0))
    assert_int(p.size()).is_greater_equal(2)
    var doorway_wp := false
    for wp in p:
        # none inside the wall footprint (x∈[-0.2,0.2], z<2)
        assert_bool(not (absf(wp.x) < 0.25 and wp.z < 2.0)).is_true()
        if absf(wp.x) < 0.5 and wp.z >= 1.5:
            doorway_wp = true
    assert_bool(doorway_wp).is_true()   # the detour goes through the door

func test_movement_follows_waypoints() -> void:
    # an actor committed to a far target behind the wall routes through
    # the doorway: after enough walk ticks it arrives EAST without ever
    # penetrating the wall footprint (positions recorded per tick)
    var sim := _nav_sim()
    var host: _WorldNav = sim.world_ref.nav_host()
    await get_tree().physics_frame
    await get_tree().physics_frame
    await get_tree().physics_frame
    host.pump()
    var p: SimActor = sim.actors[0]
    p.position = Vector3(-4, 0, 0)
    sim.move_input("actor.player", Vector3(4, 0, 0), "walk")
    var bt := _BT.new()
    var crossed_wall := false
    for i in range(30):
        sim.tick([], bt)
        if absf(p.position.x) < 0.3 and p.position.z < 2.0:
            crossed_wall = true
        if p.nav_target == null:
            break
    assert_bool(p.nav_target == null or p.position.distance_to(Vector3(4, 0, 0)) < 0.1).is_true()
    assert_bool(crossed_wall).is_false()
    assert_float(p.position.x).is_equal_approx(4.0, 0.05)

func test_no_nav_data_means_straight_line() -> void:
    # an area without polys: the walk is the straight-line pre-D-151
    # behavior (byte-identical contract)
    var sim := _nav_sim(73, {
        "id": "test_bare_nav", "name_key": "x",
        "nav_graph": {"blockers": []},
        "instances": [], "triggers": []})
    await get_tree().physics_frame
    var p: SimActor = sim.actors[0]
    sim.move_input("actor.player", Vector3(10, 0, 0), "walk")
    sim.tick([], _BT.new())
    assert_float(p.position.x).is_equal_approx(3.0, 0.01)

# ---- the per-step sweep (AC-1.16) --------------------------------------------------

func test_discovery_stamped_with_step() -> void:
    # AC-1.16: an actor entering another's sight radius is discovered on
    # the PHYSICS STEP boundary — the event carries the global step. The
    # player stands at the far east; a hostile walks west toward them and
    # crosses the 12 m radius MID-TICK: the discovery step is the analytic
    # crossing, not the tick boundary.
    var sim := _nav_sim(74)
    var host: _WorldNav = sim.world_ref.nav_host()
    await get_tree().physics_frame
    await get_tree().physics_frame
    await get_tree().physics_frame
    host.pump()
    var p: SimActor = sim.actors[0]
    p.position = Vector3(6, 0, 3)          # in the doorway's east room
    var walker: SimActor = sim.actors[1]   # the far hostile at (0,0,40)
    walker.position = Vector3(6, 0, 3 + 20.0)  # 20 m away, walking south (z-)
    # walk 1.0 m/s from step 0: 12 m radius crossed at 8 m traveled = 8 s
    # = 480 steps = 2.67 ticks; stamp mid-window instead: start at step 90
    sim.move_input(String(walker.id), Vector3(6, 0, 3), "walk", 90)
    var bt := _BT.new()
    sim.tick([], bt)   # window 1: the walker starts at step 90, walks 1.5 m
    var evs := _events_named(sim, "perceived")
    assert_int(evs.size()).is_equal(0)     # 19 m apart still
    # 7 more ticks: walker covers 8 m from step 90 → crosses 12 m at
    # 8 m traveled = step 90 + 480 = 570 → tick 4's window (steps 540..720)
    for i in range(7):
        sim.tick([], bt)
    evs = _events_named(sim, "perceived")
    assert_int(evs.size()).is_equal(1)
    var e = evs[0]
    assert_int(int(e.data.get("step", -1))).is_between(540, 720)
    assert_str(String(e.data.get("observer", ""))).is_equal("actor.player")
    assert_str(String(e.data.get("discovered", ""))).is_equal(String(walker.id))
    # the fold: phase 3 SEENs the pair the same tick the discovery lands
    assert_bool(p.perceived.has(String(walker.id))).is_true()

func test_walled_pair_not_discovered() -> void:
    # the room pre-filter + the raycast: a hostile in-radius but behind
    # the wall is NOT discovered; the same pair in the doorway IS
    var sim := _nav_sim(75)
    var host: _WorldNav = sim.world_ref.nav_host()
    await get_tree().physics_frame
    await get_tree().physics_frame
    await get_tree().physics_frame
    host.pump()
    var p: SimActor = sim.actors[0]
    p.position = Vector3(-3, 0, 0)      # west room
    var walled: SimActor = sim.actors[1]
    walled.position = Vector3(3, 0, 0)   # east room: 6 m — IN radius, walled
    var bt := _BT.new()
    sim.tick([], bt)
    assert_int(_events_named(sim, "perceived").size()).is_equal(0)
    assert_bool(not p.perceived.has(String(walled.id))).is_true()
    # the hostile steps into the doorway (z=3): sight clears
    walled.position = Vector3(0, 0, 3)
    sim.tick([], bt)
    assert_int(_events_named(sim, "perceived").size()).is_equal(1)

func test_closed_room_pre_filters_without_raycast() -> void:
    # a CLOSED door: rooms fail without a raycast (the cheap pre-filter —
    # asserted by the room graph's own answer)
    var sim := _nav_sim(76)
    var host: _WorldNav = sim.world_ref.nav_host()
    assert_bool(host.rooms_allow(Vector3(-3, 0, 0), Vector3(3, 0, 0))).is_true()
    # close the door: not allowed — and perception follows
    host.set_door_open("door.w", false)
    assert_bool(host.rooms_allow(Vector3(-3, 0, 0), Vector3(3, 0, 3))).is_false()
    assert_bool(host.perception_los(Vector3(-3, 0, 0), Vector3(3, 0, 3))).is_false()
    host.set_door_open("door.w", true)
    assert_bool(host.rooms_allow(Vector3(-3, 0, 3), Vector3(3, 0, 3))).is_true()

# ---- the stealth LOS gate -----------------------------------------------------------

func test_hidden_actor_behind_wall_not_observed() -> void:
    # D-148 rev 2's observer set rides the in-range+LOS gate: a HIDDEN
    # actor in-radius but behind the wall is not an observer — the window
    # passes without a detection
    var sim := _nav_sim(77)
    var host: _WorldNav = sim.world_ref.nav_host()
    await get_tree().physics_frame
    await get_tree().physics_frame
    await get_tree().physics_frame
    host.pump()
    var p: SimActor = sim.actors[0]
    p.stats["INTERPERSONAL"] = 20    # certain detection: the roll always clears the DC
    var inv := _INV.new(sim.db, sim.rng)
    var eqp := _EQP.new(inv, sim.db)
    p.equipment = eqp
    p.inventory = inv
    inv.acquire("party", "item.stealth_field_generator", 1, "seed", sim)
    eqp.equip("actor.player", "item.stealth_field_generator", "belt", sim)
    p.position = Vector3(-3, 0, 0)
    var guard: SimActor = sim.actors[1]
    guard.position = Vector3(5, 0, 0)   # 8 m: in sight radius, walled, past hearing
    var bt := _BT.new()
    sim.tick([], bt)
    sim.tick([{"kind": "toggle_stealth", "actor": "actor.player", "source": "player"}], bt)
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.HIDDEN)
    for i in range(18):   # three full 6-tick windows
        sim.tick([], bt)
    assert_int(p.stealth_mode).is_equal(SimDefs.StealthMode.HIDDEN)
    var detected := false
    for e in _events_named(sim, "stealth_detected"):
        if String(e.data.get("hider", "")) == "actor.player":
            detected = true
    assert_bool(detected).is_false()
    # the guard rounds the doorway: the next window detects
    guard.position = Vector3(0, 0, 3)
    for i in range(7):
        sim.tick([], bt)
    detected = false
    for e in _events_named(sim, "stealth_detected"):
        if String(e.data.get("hider", "")) == "actor.player":
            detected = true
    assert_bool(detected).is_true()

# ---- the nav fork round-trip (AC-1.15 discipline) -----------------------------------

func test_nav_route_forks_byte_identical() -> void:
    # derived routes: a save mid-walk restores, rebuilds the route from
    # the restored position on the same static map — the suffix streams
    # stay byte-identical
    var T := 3
    var N := 6
    var s1: String = await _run_nav_walk(T, N, true)
    var s2: String = await _run_nav_walk(T, N, false)
    assert_str(s1).is_equal(s2)

func _run_nav_walk(t: int, n: int, continuous: bool) -> String:
    var save_script: GDScript = load("res://autoload/save_service.gd")
    var svc: Node = save_script.new()
    var sim := _nav_sim(20261125)
    var host: _WorldNav = sim.world_ref.nav_host()
    await get_tree().physics_frame
    await get_tree().physics_frame
    await get_tree().physics_frame
    host.pump()
    var p: SimActor = sim.actors[0]
    p.position = Vector3(-4, 0, 0)
    sim.move_input("actor.player", Vector3(4, 0, 0), "walk")
    var bt := _BT.new()
    for i in range(t):
        sim.tick([], bt)
    var doc: Dictionary = svc.dump_payload(sim, {"save_id": "nav-fork", "kind": "AUTO"})
    if continuous:
        for i in range(n):
            sim.tick([], bt)
        return _suffix(sim, t)
    var sim2: Sim = _Sim.new(int(doc["payload"]["clock"]["run_seed"]), _make_db())
    sim2.add_actor(_player())
    sim2.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 40))
    _world_with_host(sim2)
    var host2: _WorldNav = sim2.world_ref.nav_host()
    await get_tree().physics_frame
    await get_tree().physics_frame
    await get_tree().physics_frame
    host2.pump()
    sim2.actors[0].position = Vector3(-4, 0, 0)
    sim2.actors[0].nav_target = Vector3(4, 0, 0)
    sim2.restore(doc["payload"])
    for i in range(n):
        sim2.tick([], bt)
    return _suffix(sim2, t)

func _suffix(sim: Sim, from_tick: int) -> String:
    var lines: Array = []
    for e in sim.event_log:
        if e.tick > from_tick:
            lines.append(e.to_line())
    return "\n".join(PackedStringArray(lines))
