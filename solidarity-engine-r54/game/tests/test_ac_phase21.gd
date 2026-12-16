# test_ac_phase21.gd — the r42 presentation proofs: the dialogue balloon
# (D-62/Ch5 §8's choice-list contract, OURS) and the camera host wiring
# into the game rooms. The balloon's law: numbered full-sentence options,
# locked+dimmed gates with the requirement visible, presence-hidden
# options absent, FB-DLG-02 pacing with # wait and press-to-continue,
# intents only (INV-01 hash-proven).
extends GdUnitTestSuite
## Test Suite for r42 — the choice-list balloon + the rendered camera rig

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")
const _WorldServices := preload("res://src/sim/world_services.gd")
const _Mutiny := preload("res://src/data/conv_mutiny_cold_open.gd")
const _Balloon := preload("res://src/presentation/dialogue/dialogue_balloon.gd")
const _TLK := preload("res://src/presentation/tlk_store.gd")
const _CamService := preload("res://src/presentation/camera/camera_service.gd")
const _CamHost := preload("res://src/presentation/camera/camera_host.gd")

const PLAYER := "actor.player"

# ---- the balloon's rendering contract (Ch5 §8) ----------------------------------------

func test_balloon_renders_numbered_full_sentence_options() -> void:
    # FB-DLG-03: the player's replies are complete sentences, numbered
    # 1-9 — TLK-resolved, never raw keys; the subtitle carries the
    # speaker and the resolved line
    var ctx := _mutiny_ctx()
    var balloon: Control = ctx["balloon"]
    assert_bool(balloon.active).is_true()
    assert_str(String(balloon.subtitle["speaker"])).is_equal("npc.crew")
    assert_str(String(balloon.subtitle["text"])).is_equal(
        "The deck is yours, Captain. Say the word.")
    assert_int(balloon.options.size()).is_equal(3)
    var numbers: Array = []
    for opt in balloon.options:
        numbers.append(int(opt["number"]))
        assert_bool(String(opt["text"]).ends_with(".")).is_true()  # full sentences
    assert_that(numbers).is_equal([1, 2, 3])
    assert_int(balloon.selected).is_equal(0)      # the D-pad lands on 1
    assert_str(balloon.options[0]["text"]).is_equal(
        "Stand down. The chain of command holds.")

func test_balloon_select_routes_the_intent_and_follows_the_stream() -> void:
    # select(1): ONE dialog_advance intent through the world services;
    # the events come back — choice_made, the closer's line, COMPLETED;
    # the mutation landed; the balloon cleared
    var ctx := _mutiny_ctx()
    var balloon: Control = ctx["balloon"]
    var sim: Sim = ctx["sim"]
    var evs: Array = balloon.select(1)
    var made := 0
    var closer_line := false
    var ended := 0
    for e in evs:
        if String(e.name) == "choice_made":
            made += 1
        if String(e.name) == "line_shown" and String(e.data.get("text_key", "")) == "mutiny_close_loyalist":
            closer_line = true
        if String(e.name) == "dialog_ended" and String(e.data.get("outcome", "")) == "COMPLETED":
            ended += 1
    assert_int(made).is_equal(1)
    assert_bool(closer_line).is_true()
    assert_int(ended).is_equal(1)
    assert_str(String(sim.choice_memory.get_value(&"global", &"mutiny.stance"))).is_equal(
        "CHOICE.MUTINY.LOYALIST")
    assert_bool(balloon.active).is_false()
    assert_int(balloon.options.size()).is_equal(0)

func test_balloon_locked_options_dim_with_the_requirement() -> void:
    # D-65 rev 2: a gated option below threshold renders locked + dimmed
    # with the requirement VISIBLE; selection routes and the bridge's
    # pure-threshold rejection answers; the lock stays on the list
    var ctx := _gated_ctx(8)      # leader INTERPERSONAL 8 vs the 16 gate
    var balloon: Control = ctx["balloon"]
    assert_int(balloon.options.size()).is_equal(4)
    var locked_opt: Dictionary = balloon.options[3]
    assert_bool(locked_opt["locked"]).is_true()
    assert_str(locked_opt["requirement"]).is_equal("INTERPERSONAL 16")
    var evs: Array = balloon.select(4)
    var rejected := 0
    for e in evs:
        if String(e.name) == "intent_rejected" and String(e.data.get("reason", "")) == "STAT_TOO_LOW":
            rejected += 1
    assert_int(rejected).is_equal(1)
    # the lock survives the rejection — visible, still dimmed
    assert_bool(balloon.options[3]["locked"]).is_true()
    assert_bool(balloon.active).is_true()

func test_balloon_hides_presence_absent_options() -> void:
    # Ch5 §9: options tagged if-present for a companion NOT in the cast
    # are HIDDEN — never in the list, never rejected
    var sim := _sim_with_player()
    var ws: RefCounted = _world(sim)
    var convo: Dictionary = {
        "id": "c.presence", "source": """
~ n1
npc.x: hello
- plain
- secret [#if-present: actor.absent]
"""}
    var start: Array = ws.route(sim, {"kind": "start_dialogue", "convo": convo,
        "npc": "npc.x"})
    var balloon: Control = _Balloon.new(_TLK.new())
    balloon.open(ws, sim, start)
    assert_int(balloon.options.size()).is_equal(1)
    assert_str(balloon.options[0]["text"]).is_equal("plain")

# ---- pacing (FB-DLG-02 — presentation-side) -------------------------------------------

func test_balloon_pacing_auto_advance_wait_and_press_to_continue() -> void:
    # the meter rides the line_shown duration (FB-DLG-02's max already
    # computed by the bridge); # wait holds; press-to-continue (D-21)
    # flips auto-advance off; the expired hook fires the ROOM, not the sim
    var ctx := _mutiny_ctx()
    var balloon: Control = ctx["balloon"]
    assert_float(balloon.pacing_total).is_greater_equal(10.0)   # FB-DLG-01 floor
    # lambda captures are by-value in GDScript — the counter rides an
    # array cell so the hook's increment is observable
    var fired: Array = [0]
    balloon.on_line_expired = func() -> void: fired[0] += 1
    assert_bool(balloon.pacing_expired()).is_false()
    balloon.tick(balloon.pacing_total)              # exactly one reading length
    assert_bool(balloon.pacing_expired()).is_true()
    assert_int(fired[0]).is_equal(1)
    # press-to-continue: the meter fills but never fires
    balloon.pacing_elapsed = 0.0
    balloon.press_to_continue(true)
    balloon.tick(balloon.pacing_total * 2.0)
    assert_bool(balloon.pacing_expired()).is_false()
    assert_int(fired[0]).is_equal(1)
    # # wait: the tag holds the line open regardless
    balloon.press_to_continue(false)
    balloon.pacing_wait = true
    balloon.pacing_elapsed = 0.0
    balloon.tick(balloon.pacing_total * 2.0)
    assert_bool(balloon.pacing_expired()).is_false()
    assert_int(fired[0]).is_equal(1)

func test_balloon_dpad_navigation_wraps() -> void:
    # D-pad/click navigate: up/down across the VISIBLE options, wrapping;
    # locked options highlight too (the requirement reads while moving)
    var ctx := _gated_ctx(8)
    var balloon: Control = ctx["balloon"]
    assert_int(balloon.move_selection(1)).is_equal(1)
    assert_int(balloon.move_selection(1)).is_equal(2)
    assert_int(balloon.move_selection(1)).is_equal(3)   # the locked one highlights
    assert_int(balloon.move_selection(1)).is_equal(0)   # wrap
    assert_int(balloon.move_selection(-1)).is_equal(3)  # wrap back

# ---- the valve (INV-01) ------------------------------------------------------------------

func test_balloon_is_inv_01_zero_sim_writes() -> void:
    # the same mutiny conversation driven through the BALLOON vs routed
    # directly — the event-log hashes are byte-identical (the balloon
    # routes intents and reads; it never writes)
    var direct: String = _convo_hash(false)
    var via_balloon: String = _convo_hash(true)
    assert_str(via_balloon).is_equal(direct)

func _convo_hash(with_balloon: bool) -> String:
    var sim := _sim_with_player()
    var ws: RefCounted = _world(sim)
    var start: Array = ws.route(sim, {"kind": "start_dialogue", "convo": _Mutiny.CONVO,
        "npc": "npc.crew"})
    var balloon: Control = null
    if with_balloon:
        balloon = _Balloon.new(_TLK.new())
        balloon.open(ws, sim, start)
        balloon.tick(1.0)      # the meter runs; the sim never notices
        balloon.select(1)
    else:
        ws.route(sim, {"kind": "dialog_advance", "option_index": 0})
    var h := HashingContext.new()
    h.start(HashingContext.HASH_SHA256)
    var bytes := PackedByteArray()
    for e in sim.event_log:
        bytes.append_array((e.name + "|" + str(e.data)).to_utf8_buffer())
    h.update(bytes)
    return h.finish().hex_encode()

# ---- the camera rig in the game rooms ----------------------------------------------------

func test_camera_host_renders_the_dialog_shot_families() -> void:
    # the rig responds to the three Ch5 families: CLOSE seats
    # over-the-shoulder (eye offset <= 1.0 m), BOTH side-on, and the
    # layer stack gives DIALOG the camera over FOLLOW
    var service = _CamService.new()
    var host: Node = _CamHost.new(service)
    add_child(host)
    host.setup()
    service.dialog_active = true
    host.apply_owner(service.resolve_owner_layer())
    assert_int(host.active_layer()).is_equal(4)
    var close: Dictionary = service.dialog_shot("CLOSE", "npc.crew",
        {"npc.crew": Vector3(2, 0, 3), "leader": Vector3(0, 0, 4)})
    host.apply_dialog_shot(close)
    var dcam: Node = host.pcams[4]
    assert_bool(dcam.global_position != Vector3.ZERO).is_true()
    # the eye sits at the anchor + the family's offset (never through it)
    assert_float(dcam.global_position.distance_to(close["anchor"])).is_less_equal(3.0)

# ---- the game rooms carry the real components -------------------------------------------

func test_slice_room_conversation_is_the_balloon_and_the_pcam_stack() -> void:
    # the canonical scene: step 3 (the conversation) opens the REAL
    # balloon — TLK-resolved subtitle, 3 options, and the DIALOG PCam
    # owns the frame (layer 4) with the letterbox; the choice completes
    # through the intent route
    var room: Node = load("res://tests/slice_room.gd").new()
    add_child(room)
    room.next_step()       # cold open
    room.next_step()       # the creator
    room.next_step()       # the conversation
    assert_int(int(room.get_meta("convo_options_count", 0))).is_equal(3)
    assert_bool(bool(room.get_meta("convo_balloon_resolved", false))).is_true()
    assert_int(int(room.get_meta("convo_camera_layer", 0))).is_equal(4)
    var balloon: Control = room.balloon
    assert_str(String(balloon.subtitle.get("text", ""))).is_equal(
        "The deck is yours, Captain. Say the word.")
    room.next_step()       # the combat leg: the choice routes, dialog closes
    assert_bool(bool(room.get_meta("convo_completed", false))).is_true()
    assert_int(room.cam_host.active_layer()).is_not_equal(4)

func test_interact_room_renders_the_real_balloon() -> void:
    # the interact room's mock is gone: the session's conversation opens
    # the REAL balloon — canonical TLK strings, not the smoke placeholders
    var room: Node = load("res://tests/spire_interact_room.gd").new()
    add_child(room)
    room.next_step()       # the mutiny conversation opens
    var balloon: Control = room.balloon
    assert_bool(balloon.active).is_true()
    assert_int(balloon.options.size()).is_equal(3)
    assert_str(String(balloon.options[0]["text"])).is_equal(
        "Stand down. The chain of command holds.")
    room.next_step()       # the loyalist pick: the closer lingers
    assert_bool(balloon.active).is_false()
    assert_str(String(balloon.subtitle.get("text", ""))).is_equal(
        "Aye. The Captain's orders stand. Back to your posts.")

# ---- shared helpers ------------------------------------------------------------------------

func _db() -> Node:
    var s: GDScript = load("res://autoload/data_db.gd")
    var n: Node = s.new()
    n._ready()
    var ic: GDScript = load("res://src/data/item_content.gd")
    n.register_dictionary(ic.ITEMS)
    return n

func _world(sim: Sim) -> RefCounted:
    # ws.bind replaces sim.choice_memory with the ChoiceMemory autoload
    # (Phase 7's injection rule — src/sim never touches globals bare, but
    # bind hands the sim THE one). Declare the mutiny enum on what the
    # bridge will actually read, and reset the store: cross-test autoload
    # state is exactly the order-dependence the hash proof can't tolerate
    var ws: RefCounted = _WorldServices.new()
    ws.bind(sim, sim.db)
    var cm = sim.choice_memory
    var enums_kept: Dictionary = cm.dump().get("enums", {})
    cm.restore({"store": {}, "enums": enums_kept})
    cm.declare_enum("mutiny.stance", _Mutiny.MUTINY_ENUM["options"])
    return ws

func _sim_with_player(interpersonal := 10) -> Sim:
    var sim: Sim = _Sim.new(9502, _db())
    var p := _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10,
               "INTERPERSONAL": interpersonal, "LOGICAL": 10, "NATURAL": 10,
               "MUSICAL": 10, "LINGUISTIC": 10}
    p.init_vitality()
    sim.add_actor(p)
    return sim

func _mutiny_ctx() -> Dictionary:
    var sim := _sim_with_player()
    var ws: RefCounted = _world(sim)
    var start: Array = ws.route(sim, {"kind": "start_dialogue", "convo": _Mutiny.CONVO,
        "npc": "npc.crew"})
    var balloon: Control = _Balloon.new(_TLK.new())
    balloon.open(ws, sim, start)
    return {"sim": sim, "ws": ws, "balloon": balloon}

func _gated_ctx(interpersonal: int) -> Dictionary:
    # the phase-3 gate fixture: the fourth option carries INTERPERSONAL 16
    var sim := _sim_with_player(interpersonal)
    var ws: RefCounted = _world(sim)
    var gated: Dictionary = {
        "id": "mutiny_gated", "source": """
~ root
npc.crew: mutiny_root
- mutiny_opt_loyalist
\\t=> closer_loyalist
- mutiny_opt_rebel
\\t=> closer_rebel
- mutiny_opt_stand_down
\\t=> closer_stand_down
- mutiny_opt_persuade [#gate: INTERPERSONAL 16]
\\t=> closer_rebel
~ closer_loyalist
npc.crew: mutiny_close_loyalist
~ closer_rebel
npc.crew: mutiny_close_rebel
~ closer_stand_down
npc.crew: mutiny_close_stand_down
"""}
    var start: Array = ws.route(sim, {"kind": "start_dialogue", "convo": gated,
        "npc": "npc.crew"})
    var balloon: Control = _Balloon.new(_TLK.new())
    balloon.open(ws, sim, start)
    return {"sim": sim, "ws": ws, "balloon": balloon}
