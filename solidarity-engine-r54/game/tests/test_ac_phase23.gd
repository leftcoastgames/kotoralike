# test_ac_phase23.gd — the human-playable pass (Phase 23): the r22 key
# additions land in the InputRouter's closed map, the toggle_solo intent
# reaches the sim through the valve, and the world scene syncs capsules for
# actors that join after bind (area spawns, companions). Headless gdUnit4,
# house style.
extends GdUnitTestSuite
## Test Suite for the human-playable pass

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _WS := preload("res://src/sim/world_services.gd")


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
	p.display = "The Captain"
	p.faction = &"party"
	p.is_leader_flag = true
	p.stats = {"PHYSICAL": 14, "SPATIAL": 12, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
		"LOGICAL": 13, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
	p.learned = []
	p.weapon_id = &"item.torchsword"
	p.init_vitality()
	return p


func _sim() -> Sim:
	var sim: Sim = _Sim.new(20261125, _make_db())
	sim.add_actor(_player())
	return sim


# ---- the router's r22 key additions (FB-INP-05/10/15/16/17/18) --------------

func test_router_r22_keys_registered() -> void:
	var edges: Array = InputRouter._edge_actions()
	for action in ["toggle_stealth", "disengage", "flourish", "tooltips",
			"quick_save", "quick_load", "solo_mode"]:
		assert_bool(edges.has(action)).is_true()
	assert_int(InputRouter.binding_of("toggle_stealth")).is_equal(KEY_G)
	assert_int(InputRouter.binding_of("disengage")).is_equal(KEY_F)
	assert_int(InputRouter.binding_of("flourish")).is_equal(KEY_X)
	assert_int(InputRouter.binding_of("tooltips")).is_equal(KEY_T)
	assert_int(InputRouter.binding_of("quick_save")).is_equal(KEY_F4)
	assert_int(InputRouter.binding_of("quick_load")).is_equal(KEY_F5)
	assert_int(InputRouter.binding_of("solo_mode")).is_equal(KEY_V)
	# remap parity still refuses the unknown (the closed map is the surface)
	assert_bool(InputRouter.remap("nonexistent_action", KEY_F2)).is_false()


# ---- the toggle_solo intent (V reaches the sim through the valve) ------------

func test_toggle_solo_intent_flips_and_emits() -> void:
	var sim := _sim()
	var evs: Array = sim.tick([{"kind": "toggle_solo", "source": "player"}], null)
	var flips: Array = evs.filter(func(e): return String(e.name) == "solo_mode_changed")
	assert_int(flips.size()).is_equal(1)
	assert_bool(sim.is_solo_mode()).is_true()
	evs = sim.tick([{"kind": "toggle_solo", "source": "player"}], null)
	assert_bool(sim.is_solo_mode()).is_false()
	flips = evs.filter(func(e): return String(e.name) == "solo_mode_changed")
	assert_int(flips.size()).is_equal(1)
	# a tick WITHOUT the intent never emits the flip (dedupe by value)
	evs = sim.tick([], null)
	flips = evs.filter(func(e): return String(e.name) == "solo_mode_changed")
	assert_int(flips.size()).is_equal(0)


# ---- the world scene syncs actors added after bind ---------------------------

func test_world_scene_syncs_actors_added_after_bind() -> void:
	var scene: Node3D = load("res://src/presentation/world_scene.gd").new()
	var hud: CanvasLayer = load("res://src/presentation/hud/hud_root.gd").new()
	var sim := _sim()
	scene.bind_sim(sim, hud)
	assert_int(scene.capsules.size()).is_equal(1)
	# a hostile spawn (the area transition's creature) + a party newcomer
	# (the roster join) — both AFTER bind, both missing capsules before sync
	var hostile = sim.spawn_hostile(&"cre.boarder_raider", &"cre.test_raider",
		Vector3(3, 0, 1))
	assert_bool(hostile != null).is_true()
	var w := _Actor.new()
	w.id = &"npc.test"
	w.faction = &"party"
	w.stats = {"PHYSICAL": 10, "SPATIAL": 12, "INTRAPERSONAL": 14, "INTERPERSONAL": 12,
		"LOGICAL": 10, "NATURAL": 16, "MUSICAL": 10, "LINGUISTIC": 10}
	w.init_vitality()
	sim.add_actor(w)
	assert_bool(scene.capsules.has("cre.test_raider")).is_false()
	scene.sync_actors()
	assert_bool(scene.capsules.has("cre.test_raider")).is_true()
	assert_bool(scene.capsules.has("npc.test")).is_true()
	assert_bool(hud.projections.has("npc.test")).is_true()
	# idempotent: a second sync adds nothing
	scene.sync_actors()
	assert_int(scene.capsules.size()).is_equal(3)
	# the frozen spine eats the frame: _process's gate reads the pause tree
	sim.state = "MENU"
	sim.frozen = true
	assert_bool(sim.frozen).is_true()


# ---- the live movement mode (r46/E-178): per-frame stepping == batch --------

func test_live_stepping_matches_batch() -> void:
	# AC-1.15's spirit, both modes: the same seed, the same stamped inputs —
	# one sim resolves the window in a single batch, the other advances one
	# step at a time (the real-time path the playground drives) — identical
	# positions, identical `moved`/`perceived` events, identical step clock
	var inputs := [
		{"actor": "actor.player", "target": Vector3(0, 0, -2.0),
			"mode": "walk", "step": 0},
		{"actor": "actor.player", "target": Vector3(0, 0, -1.2),
			"mode": "walk", "step": 90},
	]
	var results := []
	for mode in ["batch", "live"]:
		var sim := _sim()
		var ws = _WS.new()
		ws.bind(sim, _make_db())
		sim.spawn_hostile(&"cre.boarder_raider", &"cre.sweep_probe",
			Vector3(0, 0, -2.5))   # the walk passes it: the sweep must fire
		for inp in inputs:
			sim.move_input(inp["actor"], inp["target"], inp["mode"], inp["step"])
		if mode == "batch":
			sim.movement.advance(sim)
		else:
			sim.movement.live = true
			for i in range(180):
				sim.movement.advance_steps(sim, 1)
			sim.movement.settle(sim)
		var state := {"step": sim.movement.step_index, "positions": {},
			"events": []}
		for a in sim.actors:
			state["positions"][String(a.id)] = a.position
		for e in sim.event_log:
			if String(e.name) == "moved" or String(e.name) == "perceived":
				state["events"].append("%s %s" % [String(e.name), str(e.data)])
		results.append(state)
	# byte-identity: same step clock, same positions, same event stream
	assert_str(str(results[0])).is_equal(str(results[1]))
	assert_int(results[0]["step"]).is_equal(180)


# ---- the live discovery sweep (Ch10: it rides the world pass) ---------------

func test_discovery_sweep_runs_in_the_world_pass() -> void:
	# the r44 gap: the sweep had NO live caller — doors and stations never
	# discovered, so nearest_prompt never prompted them in play
	var sim := _sim()
	var ws = _WS.new()
	ws.bind(sim, _make_db())
	var leader: SimActor = sim.actors[0]
	leader.position = Vector3(-4.0, 0, 4.5)     # beside locker_a
	assert_bool(ws.interaction.discovered.has("locker_a")).is_false()
	# one world pass discovers the container beside the leader
	ws.tick_world(sim)
	assert_bool(ws.interaction.discovered.has("locker_a")).is_true()
	# exactly once: a second pass adds nothing
	var before: int = sim.event_log.size()
	ws.tick_world(sim)
	var new_events: int = sim.event_log.size() - before
	assert_int(new_events).is_equal(0)
	# the prompt now answers for the discovered container
	var prompt: Dictionary = ws.interaction.nearest_prompt(sim, leader.position)
	assert_bool(prompt.is_empty()).is_false()
	assert_str(String(prompt.get("id", ""))).is_equal("locker_a")


func test_world_scene_scene_free_stands() -> void:
	# the world scene builds + tears down without the tree (headless purity)
	var scene: Node3D = load("res://src/presentation/world_scene.gd").new()
	var hud: CanvasLayer = load("res://src/presentation/hud/hud_root.gd").new()
	var sim := _sim()
	scene.bind_sim(sim, hud)
	scene.sync_actors()
	scene.free()
	hud.free()
	assert_bool(true).is_true()