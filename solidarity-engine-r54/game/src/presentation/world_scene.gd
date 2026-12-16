# world_scene.gd — the composition root (Phase 2's spine)
# Binds the Phase 1 sim to presentation: drains IntentBus at the frame, ticks
# the clock (fixed 3 s accumulator), publishes the tick's events to EventBus
# (one bus, four consumers), feeds the HUD projections and the anim bridge,
# and maps sim actors to capsule actors (world-state reads only).
# The valve holds by construction: this scene calls sim.tick() and reads
# events; the sim never imports presentation (AC-1.10) and the presentation
# performs zero sim writes (AC-9.1) — intents are the only writes.
extends Node3D

var sim: Sim
var bt := preload("res://src/sim/companion_bt.gd").new()
var hud: Node                        # hud_root (injected by the game root)
var bridge                          # anim_bridge (RefCounted)
var capsules: Dictionary = {}       # sim actor id -> capsule_actor
var quickbar_pages: Dictionary = {} # D-68: character id -> 7 slots (profile data)
var selection_order: Array = []     # hostile cycle order (threat desc -> dist -> id)

const TICK_S := 3.0
var _acc: float = 0.0
var _elapsed: float = 0.0
var _pending_intents: Array = []     # the queued batch (phase 2 ingests once per tick)

func bind_sim(p_sim: Sim, p_hud: Node) -> void:
    sim = p_sim
    hud = p_hud
    # r51/E-202: party-state intents (Tab/stance/solo/stealth/untarget)
    # resolve the MOMENT they're emitted — the world scene's ingest entry
    # (the same paused-order path; idempotent for the tick's own drain)
    IntentBus.set_immediate_sink(Callable(self, "_ingest_immediate"))
    bridge = preload("res://src/presentation/anim_bridge/anim_bridge.gd").new()
    _build_capsules()
    _seed_hud()
    _build_selection_order()

func _build_capsules() -> void:
    for a in sim.actors:
        var cap := preload("res://src/presentation/anim_bridge/capsule_actor.gd").new()
        cap.setup(String(a.id), _display_of(a), a.position, a.is_party())
        capsules[String(a.id)] = cap
        add_child(cap)

func _display_of(a) -> String:
    return String(a.display) if String(a.display) != "" else String(a.id).replace("_", " ").capitalize()

func _seed_hud() -> void:
    # widgets under the hud root get their hud reference injected (the HUD owns
    # projections; widgets read — AC-9.1's zero-authoritative-state posture)
    for child in hud.get_children():
        if child.has_method("set") and "hud" in child:
            child.hud = hud
    for a in sim.actors:
        if a.is_party():
            hud.seed_actor(String(a.id), _display_of(a), a.vp, a.max_vp,
                a.battery.segments, a.stance, a.is_leader_flag, a.level)

func _build_selection_order() -> void:
    # hostile cycle: threat desc -> distance -> ID (Ch2 §9 — from the selected)
    selection_order.clear()
    for a in sim.actors:
        if not a.is_party():
            selection_order.append(String(a.id))
    selection_order.sort()   # stable id order; threat re-sort is Phase 3 polish

func _process(delta: float) -> void:
    if sim == null:
        return
    if sim.frozen or sim.state == "DIALOG" or sim.state == "CUTSCENE" \
            or sim.state == "MENU" or sim.state == "TACTICAL":
        # the pause tree owns the clock here as in advance() (Ch9 2):
        # a frozen sim eats the frame - no time passes. r50/E-191: while
        # TACTICAL the player PLANS: intents ingest through the paused path
        # (sim.ingest_paused - the same validation, no clock); in DIALOG/
        # CUTSCENE/MENU the world stays deaf (the intents queue for the
        # next live tick, D-67).
        _acc = 0.0
        if sim.state == "TACTICAL" and not IntentBus.pending.is_empty():
            var evs: Array = sim.ingest_paused(IntentBus.drain())
            for e in evs:
                EventBus.publish(String(e.name), e.data, int(e.tick), int(e.round))
                _apply_to_presentation(e)
        return
    # fixed-tick clock (SimClock's accumulator discipline — Ch1 §4)
    _acc += delta
    # the intent batch queues for the NEXT tick boundary (phase 2 ingests
    # once per tick) - draining mid-window and dropping the batch when no
    # boundary crossed this frame was a silent intent loss (the r44 fix:
    # a V/G/quickbar press between ticks used to evaporate)
    _pending_intents.append_array(IntentBus.drain())
    while _acc >= TICK_S:
        _acc -= TICK_S
        _consume(_pending_intents)
        _pending_intents = []
    # continuous world-state reads (locomotion is never quantized): since the
    # live movement mode (r46) the sim position updates every PHYSICS frame —
    # render frames INTERPOLATE between the last two steps (E-184: the
    # 60 Hz steps vs the render rate otherwise judder). A large jump
    # (transition, teleport) snaps instead of sweeping.
    var frac: float = Engine.get_physics_interpolation_fraction()
    for a in sim.actors:
        var cap: Node = capsules.get(String(a.id))
        if cap != null:
            var prev: Vector3 = sim.movement.render_prev.get(String(a.id), a.position)
            var jumped: bool = a.position.distance_to(prev) > 1.0
            cap.position = a.position if jumped else prev.lerp(a.position, frac)

func _consume(intents: Array) -> void:
    var events: Array = sim.tick(intents, bt)
    # phase 8 flush -> the bus (one bus, four consumers — D-21)
    for e in events:
        EventBus.publish(String(e.name), e.data, int(e.tick), int(e.round))
        _apply_to_presentation(e)
    _after_tick()
    sync_actors()

func sync_actors() -> void:
    # capsules for actors that joined after bind (area spawns, companions,
    # reinforcement waves) — bind_sim's one-time build misses them. Party
    # newcomers seed the HUD once here; after that the projections are
    # event-only (AC-9.1). Idempotent: present actors are skipped.
    for a in sim.actors:
        var id := String(a.id)
        if capsules.has(id):
            continue
        var cap := preload("res://src/presentation/anim_bridge/capsule_actor.gd").new()
        cap.setup(id, _display_of(a), a.position, a.is_party())
        capsules[id] = cap
        add_child(cap)
        if a.is_party() and hud != null:
            hud.seed_actor(id, _display_of(a), a.vp, a.max_vp,
                a.battery.segments, a.stance, a.is_leader_flag, a.level)
    _build_selection_order()

func _ingest_immediate(intents: Array) -> Array:
    # r51/E-202: one intent, right now — no clock, no tick boundary. The
    # events ride the out-of-tick emit path (the presentation reads them
    # exactly like a paused order's).
    if sim == null or intents.is_empty():
        return []
    var evs: Array = sim.ingest_paused(intents)
    for e in evs:
        EventBus.publish(String(e.name), e.data, int(e.tick), int(e.round))
        _apply_to_presentation(e)
    return evs

func _apply_to_presentation(e) -> void:
    # HUD projection (the value is the event); queue_changed mirrors the
    # readout (r50: the paused orders must reach it too - the E-191 fix)
    hud.apply_event(String(e.name), e.data, int(e.tick))
    if String(e.name) == "queue_changed" and e.data.has("slots") \
            and hud != null and hud.has_node("QueueHud"):
        hud.get_node("QueueHud").set_queue(String(e.data.get("actor", "")), e.data["slots"])
    # queue_changed mirror (the queue readout)
    if String(e.name) == "queue_changed":
        pass     # handled via hud.apply_event's log path; queue widget reads on draw
    # floating combat text, staged per FB-CBT-06 (simplified: spawn on event)
    if String(e.name) == "action_resolved":
        var cap: Node = capsules.get(String(e.data.get("target", "")))
        if cap != null and hud != null and hud.has_node("FloatingText"):
            hud.get_node("FloatingText").spawn_number(
                str(int(e.data.get("damage", 0))),
                Vector2(cap.position.x * 40.0 + 200.0, 200.0 - cap.position.z * 30.0),
                String(e.data.get("check", {}).get("tier", "SUCCESS")))
    # sim_state_changed: the pause banner rides the HUD feed
    if String(e.name) == "sim_state_changed" and String(e.data.get("to", "")) == "TACTICAL":
        pass     # the playground's note() line announces it (ticker)
    # anim bridge responses (Ch14 §3 mapping table)
    var resp: String = bridge.response_for(String(e.name), String(e.data.get("ability", "")))
    if resp != "":
        _bridge_respond(e, resp)

func _bridge_respond(e, resp: String) -> void:
    match resp:
        "ability_sequence", "generic_strike":
            var attacker: Node = capsules.get(String(e.data.get("actor", "")))
            if attacker != null:
                (attacker as Node).set_visual_state("strike")
        "windup_overlay":
            var c: Node = capsules.get(String(e.data.get("actor", "")))
            if c != null:
                (c as Node).set_visual_state("windup")
        "hit_reaction":
            var h: Node = capsules.get(String(e.data.get("target", "")))
            if h != null:
                (h as Node).set_visual_state("hit")
        "downed_pose":
            var d: Node = capsules.get(String(e.data.get("actor", "")))
            if d != null:
                (d as Node).set_visual_state("downed")
        "get_up":
            var g: Node = capsules.get(String(e.data.get("actor", "")))
            if g != null:
                (g as Node).set_visual_state("idle")
        "weapon_draw":
            for cap in capsules.values():
                (cap as Node).set_visual_state("idle")
        "weapon_stow":
            for cap in capsules.values():
                (cap as Node).set_visual_state("idle")
        "idle_set_swap":
            var s: Node = capsules.get(String(e.data.get("actor", "")))
            if s != null:
                (s as Node).stance_tint = int(e.data.get("to", 0))
                (s as Node).set_visual_state("idle")
        _:
            pass

func _after_tick() -> void:
    # capsule states relax back to idle after a beat (the recover tails freely)
    for cap in capsules.values():
        var c: Node = cap
        if String((c as Node).visual_state) == "strike" or String((c as Node).visual_state) == "hit":
            (c as Node).set_visual_state("idle")
    # dead hostiles stop rendering (cull with the actor — Ch2 §9)
    for a in sim.actors:
        var cap: Node = capsules.get(String(a.id))
        if cap != null and a.dead:
            (cap as Node).visible = false
