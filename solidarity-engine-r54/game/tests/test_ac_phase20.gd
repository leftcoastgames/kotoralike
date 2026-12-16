# test_ac_phase20.gd — the r41 addon-port proofs: the LimboAI BT driver
# (MANUAL ticking + tree parity), the Dialogue Manager runtime (compile +
# walk + mutation identity), and the Phantom Camera host (the rig, the
# priority stack, INV-01's zero sim writes).
extends GdUnitTestSuite
## Test Suite for r41 — the addon ports (D-03 rev 2)

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")
const _Mutiny := preload("res://src/data/conv_mutiny_cold_open.gd")
const _CamService := preload("res://src/presentation/camera/camera_service.gd")
const _CamHost := preload("res://src/presentation/camera/camera_host.gd")

const PLAYER := "actor.player"

# ---- the LimboAI driver (E-162) ------------------------------------------------------

func test_policy_tree_loads_with_the_stance_structure() -> void:
    # the tree is DATA (content/core/ai): the guards, the enemy branch, the
    # four-stance switch — the port's structure is inspectable
    var tree: Resource = load("res://content/core/ai/companion_policy.tres")
    assert_that(tree).is_not_null()
    var root = tree.get_root_task()
    assert_int(root.get_child_count()).is_equal(3)   # queue, combat, policy
    var sel = root.get_child(2)
    assert_int(sel.get_child_count()).is_equal(2)    # enemy branch + stance switch
    var stance = sel.get_child(1)
    assert_int(stance.get_child_count()).is_equal(4) # SUPPORT, GRENADIER, RANGED, MELEE

func test_bt_player_manual_mode_is_law() -> void:
    # F-23 (Ch4 §5, D-03 rev 2): every companion BTPlayer ticks with
    # update_mode = MANUAL — the phase-4 driver fires update(delta) exactly
    # once per tick; the engine default (PHYSICS) is silently wrong for a
    # tick-quantized sim and is asserted against here
    var sim := _fight()
    var doc := _companion("actor.doctor", "ability.scientist_t0_b")
    sim.add_actor(doc)
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    sim.tick([{"actor": PLAYER, "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": basic}], bt)
    # the tree ran (a claim attempt happened): the player owns every tick,
    # so the claim is null — but the BTPlayer exists and is MANUAL
    var players: Array = bt._players.values()
    assert_int(players.size()).is_greater_equal(1)
    for p in players:
        assert_int(p.update_mode).is_equal(BTPlayer.UpdateMode.MANUAL)
    bt.dispose()

func test_tree_claims_match_the_legs_across_the_policy() -> void:
    # the parity battery: default_claim (the LimboAI tree) returns exactly
    # what the legs return when called directly, across the policy — the
    # tree is the DRIVER, the legs are the determinism surface (E-162)
    var cases := [
        {"queue_owned": false, "stance": 0, "enemy": false, "desc": "MELEE companion"},
        {"queue_owned": false, "stance": 1, "ranged": true, "enemy": false, "desc": "RANGED companion"},
        {"queue_owned": false, "stance": 3, "enemy": false, "desc": "SUPPORT companion (no kit)"},
        {"queue_owned": false, "stance": 0, "enemy": true, "desc": "an enemy (melee leg)"},
        {"queue_owned": true, "stance": 0, "enemy": false, "desc": "player owns the tick"},
    ]
    for c in cases:
        var sim := _fight(9300 + cases.find(c))
        var bt := _BT.new()
        var actor: SimActor
        if c.get("enemy", false):
            actor = sim.actors[1]      # the hostile
        else:
            actor = _companion("actor.witch", "ability.scientist_t1_c")
            actor.stance = int(c.get("stance", 0))
            sim.add_actor(actor)
        if c.get("queue_owned", false):
            actor.queue.append(&"ability.basic_strike", &"cre.boarder_raider.1")
        var basic: Resource = sim.db.resolve(&"ability.basic_strike")
        sim.tick([{"actor": PLAYER, "ability": "ability.basic_strike",
                   "target": "cre.boarder_raider.1", "source": "player",
                   "ability_data": basic}], bt)
        var via_tree: Variant = bt.default_claim(actor, sim.director, sim.db)
        var via_legs: Variant = _direct_claim(actor, sim.director, sim.db, bt)
        assert_str(_claim_key(via_tree)).is_equal(_claim_key(via_legs))
        bt.dispose()

func _direct_claim(actor: SimActor, director, db, bt) -> Variant:
    # the hand-rolled control flow the tree mirrors, called directly
    if actor.queue.size() > 0:
        return null
    if not director.in_combat:
        return null
    if not actor.is_party():
        return bt._melee_leg(actor, director)
    match actor.stance:
        3:   # SUPPORT
            var support: Variant = bt._support_leg(actor, director, db)
            return support if support != null else bt._ranged_leg(actor, director)
        2:   # GRENADIER
            return bt._grenadier_leg(actor, director)
        1:   # RANGED
            return bt._ranged_leg(actor, director)
        _:
            return bt._melee_leg(actor, director)

func _claim_key(claim: Variant) -> String:
    if claim == null:
        return "none"
    if claim is Dictionary:
        return "%s>%s" % [String(claim.get("ability", "")), String(claim.get("target", ""))]
    return "odd"

# ---- the Dialogue Manager runtime (E-163) ---------------------------------------------

func test_cold_open_is_dm_source_and_compiles() -> void:
    # the canon conversation authors in DM syntax (D-03 rev 2): the CONVO
    # carries {id, source} — no hand-rolled node dict; the DM compiler
    # builds the resource headless
    var convo: Dictionary = _Mutiny.CONVO
    assert_bool(convo.has("source")).is_true()
    assert_bool(convo.has("nodes")).is_false()
    var runtime = load("res://src/sim/dialogue/dialogue_runtime.gd").new()
    runtime.load_conversation(convo)
    assert_that(runtime._resource).is_not_null()
    var node: Dictionary = runtime.current_node()
    assert_str(node.get("speaker", "")).is_equal("npc.crew")
    assert_str(node.get("text_key", "")).is_equal("mutiny_root")
    assert_int(node.get("options", []).size()).is_equal(3)
    runtime.dispose()

func test_dm_walk_mutations_and_completion() -> void:
    # the walk: entry events, the choice's mutations land through the DM
    # adapter (set_choice + counter — the same ChoiceMemory writes), the
    # closer plays, the conversation completes — the event SHAPES the
    # bridge's contract pinned (phase 3/12's expectations, now over DM)
    var sim := _sim_with_player()
    var bridge: RefCounted = sim.dialogue_bridge()
    var evs: Array = bridge.start_dialogue(sim, _Mutiny.CONVO, &"npc.crew")
    var started := false
    var first_line := false
    for e in evs:
        if e.name == "dialog_started":
            started = true
        if e.name == "line_shown" and String(e.data.get("text_key", "")) == "mutiny_root":
            first_line = true
    assert_bool(started).is_true()
    assert_bool(first_line).is_true()
    assert_int(bridge.visible_options().size()).is_equal(3)
    # choice 0 (loyalist): the mutations fire via DM's do-lines
    var advance_evs: Array = bridge.dialog_advance(sim, 0)
    var cm = sim.choice_memory
    assert_str(String(cm.get_value(&"global", &"mutiny.stance"))).is_equal("CHOICE.MUTINY.LOYALIST")
    assert_int(int(cm.get_value(&"global", &"mutiny.supporters"))).is_equal(1)
    var choice_made := 0
    var closer_line := false
    var ended := 0
    for e in advance_evs:
        if e.name == "choice_made":
            choice_made += 1
        if e.name == "line_shown" and String(e.data.get("text_key", "")) == "mutiny_close_loyalist":
            closer_line = true
        if e.name == "dialog_ended" and String(e.data.get("outcome", "")) == "COMPLETED":
            ended += 1
    assert_int(choice_made).is_equal(1)
    assert_bool(closer_line).is_true()
    assert_int(ended).is_equal(1)
    var runtime: RefCounted = bridge.runtime
    runtime.dispose()

func test_dm_tags_carry_the_ch5_vocabulary() -> void:
    # response tags ([#if-present: x], [#gate: STAT MIN]) parse to the
    # bridge's dict shapes (presence hiding + the pure-threshold gate)
    var runtime = load("res://src/sim/dialogue/dialogue_runtime.gd").new()
    runtime.load_conversation({
        "id": "t.tags", "source": """
~ n1
npc.x: hello
- plain
- secret [#if-present: actor.absent]
- persuading [#gate: INTERPERSONAL 16]
"""})
    var node: Dictionary = runtime.current_node()
    var options: Array = node["options"]
    assert_int(options.size()).is_equal(3)
    assert_str(String(options[1]["tags"].get("if-present", ""))).is_equal("actor.absent")
    var gate: Dictionary = options[2]["tags"].get("gate", {})
    assert_str(String(gate.get("stat", ""))).is_equal("INTERPERSONAL")
    assert_int(int(gate.get("min", 0))).is_equal(16)
    runtime.dispose()

# ---- the Phantom Camera host (E-164) ---------------------------------------------------

func test_camera_host_builds_the_priority_stack() -> void:
    # the rig: a PhantomCameraHost + one PCam per D-98 layer (priority ==
    # the layer value — PC's "highest active priority owns" IS the stack);
    # the FOLLOW PCam runs FRAMED (dead-zone) follow
    var service = _CamService.new()
    var host: Node = _CamHost.new(service)
    add_child(host)
    host.setup()
    assert_int(host.pcams.size()).is_equal(6)
    var follow: Node = host.pcams[1]
    assert_int(follow.follow_mode).is_equal(5)   # FRAMED — the dead zone
    # the base state: FOLLOW owns, every other layer inactive
    assert_int(host.active_layer()).is_equal(1)
    for l in [2, 3, 4, 5, 6]:
        assert_int(host.pcams[l].priority).is_equal(0)   # inactive (PC's floor)

func test_camera_host_layer_transitions() -> void:
    # the service's resolve_owner_layer drives PCam ownership; the dialog
    # shot seats the DIALOG PCam at the family's framing
    var service = _CamService.new()
    var host: Node = _CamHost.new(service)
    add_child(host)
    host.setup()
    service.dialog_active = true
    service.in_combat = false
    host.apply_owner(service.resolve_owner_layer())
    assert_int(host.active_layer()).is_equal(4)   # DIALOG over FOLLOW
    var shot: Dictionary = service.dialog_shot("CLOSE", "npc.crew",
        {"npc.crew": Vector3(2, 0, 3), "leader": Vector3(0, 0, 4)})
    host.apply_dialog_shot(shot)
    var dcam: Node = host.pcams[4]
    assert_bool(dcam.global_position != Vector3.ZERO).is_true()
    # dialog closes: the exploration standing owner is AREA (the layer
    # table's law — style holds; FOLLOW stays the base under it)
    service.dialog_active = false
    host.apply_owner(service.resolve_owner_layer())
    assert_int(host.active_layer()).is_equal(2)

func test_camera_host_is_inv_01_zero_sim_writes() -> void:
    # the port's INV-01 proof with teeth: the SAME fight run twice — the
    # camera host attached and driven vs detached — the event-log hashes
    # are byte-identical (presentation never writes the sim)
    var hash_detached: String = _fight_hash(false)
    var hash_attached: String = _fight_hash(true)
    assert_str(hash_attached).is_equal(hash_detached)

func _fight_hash(with_host: bool) -> String:
    var sim := _fight(9417)
    var bt := _BT.new()
    var host: Node = null
    if with_host:
        var service = _CamService.new()
        host = _CamHost.new(service)
        add_child(host)
        host.setup()
        # PC's per-frame follow logic waits for wiring that only completes
        # in-game (the manager's deferred activation); the hash proof here
        # covers OUR host's writes, so the PCams idle in this headless run
        for l in host.pcams.keys():
            host.pcams[l].process_mode = Node.PROCESS_MODE_DISABLED
        var leader_marker: Node = null
        for a in sim.actors:
            if a.is_leader_flag:
                leader_marker = Marker.new()
                leader_marker.position = a.position
                host.add_child(leader_marker)
                host.set_leader(leader_marker)
                break
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    for i in range(12):
        var intents: Array = [{"actor": PLAYER, "ability": "ability.basic_strike",
            "target": "cre.boarder_raider.1", "source": "player",
            "ability_data": basic}] if i == 0 else []
        sim.tick(intents, bt)
        if host != null and i % 3 == 0:
            # the presentation rig consumes the sim's state read-only
            var leader: SimActor = sim.actors[0]
            host.apply_follow({"camera_position": leader.position + Vector3(0, 3, 5),
                "look_at": leader.position})
    var h := HashingContext.new()
    h.start(HashingContext.HASH_SHA256)
    var bytes := PackedByteArray()
    for e in sim.event_log:
        bytes.append_array((e.name + "|" + str(e.data)).to_utf8_buffer())
    h.update(bytes)
    return h.finish().hex_encode()

class Marker extends Node3D:
    # a scene-tree marker the host can track as the follow target
    pass

# ---- shared helpers ---------------------------------------------------------------------

func _db() -> Node:
    var s: GDScript = load("res://autoload/data_db.gd")
    var n: Node = s.new()
    n._ready()
    var ic: GDScript = load("res://src/data/item_content.gd")
    n.register_dictionary(ic.ITEMS)
    return n

func _fight(seed_value := 9201) -> Sim:
    var sim: Sim = _Sim.new(seed_value, _db())
    var p := _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 12, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
               "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 10}
    p.init_vitality()
    sim.add_actor(p)
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    return sim

func _companion(id: String, ability_id: String) -> SimActor:
    var c := _Actor.new()
    c.id = StringName(id)
    c.faction = &"party"
    c.stance = 0
    c.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
               "LOGICAL": 10, "NATURAL": 12, "MUSICAL": 10, "LINGUISTIC": 10}
    c.init_vitality()
    if ability_id != "":
        c.learned.append(StringName(ability_id))
    return c

func _sim_with_player() -> Sim:
    var sim: Sim = _Sim.new(9301, _db())
    var p := _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
               "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 10}
    p.init_vitality()
    sim.add_actor(p)
    sim.choice_memory = load("res://autoload/choice_memory.gd").new()
    sim.choice_memory.declare_enum("mutiny.stance", _Mutiny.MUTINY_ENUM["options"])
    return sim
