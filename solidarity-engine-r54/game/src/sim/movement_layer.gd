# movement_layer.gd — the D-150 movement & input authority (r22, pass II)
# THE physics-step movement engine, headless:
#   - the clock: 60 Hz physics steps (FB-CLK-10), 180 per 3 s tick (FB-CLK-01)
#   - input samples at the movement edge: a step-stamped move input starts
#     motion AT its step, never at the next tick boundary (D-150's rule)
#   - motion is linear per physics step (speed × dt toward the current nav
#     waypoint); blocks between input stamps resolve analytically — same
#     continuous motion as 180 single-step advances, without float
#     accumulation drift, O(1) per actor per block (the balance harness
#     must not slow down)
#   - the sim owns QUANTIZED per-tick positions: every actor snaps to the
#     millimeter grid at the tick boundary; phases read boundary state
#   - the per-tick movement record joins the replay log (Ch1 §6.1): a
#     `moved` event {actor, from, to, mode} for every actor whose quantized
#     position changed, emitted through events_emit so it rides the tick's
#     single flush
#   - mode discipline (Ch2 §4.6): a HIDDEN actor moves at WALK speed only
#     (the stealth-walk cap); a RUN input while HIDDEN breaks the mode first
#     (stealth_broken{RUNNING}) and then runs; the record marks HIDDEN
#     movers as mode "stealth"
#   - frame independence: the layer holds NO frame state — only the step
#     counter. Rendered frames at any fps pass between physics steps; the
#     step sequence (and therefore everything below) never changes — that
#     is AC-1.15's whole proof, and this file is what it proves it about.
# r22 pass III (D-151, AC-1.16) adds two systems, both analytic:
#   - NAV WAYPOINTS: a committed nav target routes through the area's nav
#     map (world_nav.path_get); the walk follows the waypoint polyline,
#     popping arrivals mid-block. No nav data authored -> straight-line
#     walk, the pre-D-151 behavior, byte-identical.
#   - THE PER-STEP PERCEPTION SWEEP (AC-1.16): each block, every
#     cross-faction pair not yet mutually perceived is checked for the
#     first physics step where the pair is inside the sight radius — the
#     closed form of the per-step radius predicate (piecewise-linear
#     relative motion, a quadratic per piece — exact, not sampled). At
#     that step: the room pre-filter + LOS gate, then a `perceived` event
#     {observer, discovered, step} stamped with the GLOBAL step. The fold
#     stays phase 3's refresh (Ch1 §4, AC-1.16's "folded into AI behavior
#     at the next tick"). LOS re-checks for in-radius-but-blocked pairs
#     ride segment boundaries (E-151's cadence — never per-step raycasts).
# Speeds: FB-MOV-01/02 are [M] pending M-01's reference measurement; the
# engine defaults preserve E-106's documented stand-in exactly (2.0 m per
# tick walk, 2× run) so fight choreography and the balance bands do not
# move. M-01 replaces the two constants; nothing else changes.
class_name MovementLayer
extends RefCounted

const STEPS_PER_TICK := 180
const DT := 1.0 / 60.0
const WALK_MPS := 1.0              # FB-MOV-01 (r47 user ruling: 1.0 m/s)
const RUN_MPS := 6.0               # FB-MOV-02 (r47: 6.0 m/s — the player default)
const QUANTUM := 0.001
# ---- party follow (Ch4 §8; FB-MOV-05/09/10/11) ------------------------------
const FOLLOW_DISTANCE := 5.0     # FB-MOV-05: the trail distance behind the leader
const FOLLOW_LATERAL := 1.2      # FB-MOV-11: follower 1 +left-trail, follower 2 −right-trail
const FOLLOW_RUBBERBAND := 12.0  # FB-MOV-09: beyond this, teleport behind the leader
const FOLLOW_DEADBAND := 0.45    # r49: a settled follower doesn't re-path
# ---- blocking (E-188; the user's KotOR-feel ruling) --------------------------
const BLOCK_SEP := 0.9           # two standing creatures' no-go distance (r ≈ 0.45 each)
const DODGE_BUMP_S := 0.3        # the leader bumping a companion this long orders the dodge
const DODGE_LIFE_S := 1.0        # the dodge order's lifetime (the follow re-aim is suppressed)

var step_index: int = 0             # the global physics-step clock (ticks × 180)
var live := false                   # the real-time per-frame mode (r46/E-178):
var render_prev: Dictionary = {}    # actor_id -> the position BEFORE the last
                                    # advance (physics interpolation, E-184:
                                    # the renderer lerps between the steps)
                                    # advance_steps(1) per physics frame; the
                                    # batch (a whole window at tick time) stays
                                    # the headless default — both produce the
                                    # same step sequence, positions, and events
var _window_open := false
var _window_from: Dictionary = {}   # positions at the window start (the
                                    # per-tick `moved` records' "from")
var _pending_events: Array = []     # sweep discoveries buffered between
                                    # settles in live mode (the fold-at-tick)

var _inputs: Array = []             # pending {actor, target, mode, step}
var _path_targets: Dictionary = {}  # actor_id -> the Vector3 the cached path serves
var _last_dir: Dictionary = {}      # actor_id -> the last motion heading (the follow's forward)
var _follow_slot: Dictionary = {}   # actor_id -> 1|2 (the trail side, stable per composition)
var _bump_s: Dictionary = {}        # "leader|companion" -> accumulated bump seconds
var _dodge_until: Dictionary = {}   # companion id -> step (the dodge order's lifetime)
var _dodge_from: Dictionary = {}    # companion id -> its position when the dodge was ordered
var _window_pairs: Dictionary = {}  # pair key -> true (this window's fired discoveries)

func queue_move(actor_id: StringName, target: Vector3, mode: String, at_step: int) -> void:
    # the input port: a move input stamped by physics step (D-150 — "input
    # is sampled every physics step"). Applied at its step: motion starts
    # at the movement edge, never at the next tick.
    _inputs.append({"actor": actor_id, "target": target, "mode": mode, "step": at_step})

func cancel_moves(actor_id: String) -> void:
    # a teleport invalidates every queued stamp for the actor: applying a
    # pre-teleport stamp after the nav clear would drag the actor back to
    # the old destination (the r49 drift)
    _inputs = _inputs.filter(func(inp): return String(inp["actor"]) != actor_id)

func tick_advance(sim) -> void:
    # THE TICK-TIME ENTRY (sim.tick). Batch (headless): resolve the whole
    # 180-step window now, then settle. Live (real-time): the window's steps
    # were already advanced one per physics frame — settle only. Both emit
    # the same events in the same order (r46/E-178).
    if live:
        settle(sim)
    else:
        advance_steps(sim, STEPS_PER_TICK)
        settle(sim)


func advance(sim) -> void:
    # the headless batch alias (for callers outside the tick)
    advance_steps(sim, STEPS_PER_TICK)
    settle(sim)


func advance_steps(sim, n: int) -> void:
    # advance n physics steps NOW (the live mode calls this once per frame;
    # the batch calls it with a whole window). The window bookkeeping opens
    # on the first step of a window and closes at settle. Sweep discoveries
    # buffer in live mode and fold at the tick (the spec's fold-at-the-tick).
    # E-184: snapshot the pre-step positions for the renderer's
    # interpolation (a read-only mirror; the sim never consumes it)
    for a in sim.actors:
        render_prev[String(a.id)] = a.position
    # Ch4 §8: the followers' nav targets track the leader (live: every step)
    _reaim_followers(sim)
    if not _window_open:
        _window_open = true
        _window_pairs.clear()
        _window_from.clear()
        for a in sim.actors:
            _window_from[String(a.id)] = a.position
    var window_start := step_index
    var window_end := step_index + n
    _repath_stale(sim)
    # inputs stamped inside [window_start, window_end), stable by (step, queue order)
    var due: Array = []
    var kept: Array = []
    for inp in _inputs:
        if int(inp["step"]) >= window_end:
            kept.append(inp)
        else:
            due.append(inp)
    _inputs = kept
    due.sort_custom(func(x, y):
        if int(x["step"]) != int(y["step"]):
            return int(x["step"]) < int(y["step"])
        return false)   # stable within a step: queue order
    var cursor := window_start
    for inp in due:
        var at := maxi(int(inp["step"]), window_start)   # a late stamp applies now
        _advance_block(at - cursor, sim, cursor)
        _apply_input(inp, sim)
        cursor = at
    _advance_block(window_end - cursor, sim, cursor)
    step_index = window_end
    # the headings the follow formation reads next call (E-186's movement)
    for a in sim.actors:
        var disp: Vector3 = a.position - render_prev.get(String(a.id), a.position)
        disp.y = 0.0
        if disp.length_squared() > 0.0001:
            _last_dir[String(a.id)] = disp.normalized()


func _reaim_followers(sim) -> void:
    # Ch4 §8: out of combat the two non-leaders trail the leader in a trail
    # formation — the ANCHOR recomputes per tick, but the nav target tracks
    # the leader's LIVE position every step (live mode) / every advance call
    # (batch: the harness's analytic contract — documented deviation).
    # Suspended in combat (stance movement owns) and solo mode (D-58: the
    # pinned companions stay put). A dodge order owns the target while live.
    if sim.director.in_combat or sim.is_solo_mode():
        return
    var leader = null
    for a in sim.actors:
        if a.is_party() and not a.dead and a.is_leader_flag:
            leader = a
            break
    if leader == null:
        return
    var fwd: Vector3 = _last_dir.get(String(leader.id), Vector3(0, 0, -1))
    var side: Vector3 = Vector3(-fwd.z, 0, fwd.x)   # the leader's left
    var idx := 0
    for a in sim.actors:
        if not a.is_party() or a.dead or a.downed or String(a.id) == String(leader.id):
            continue
        var cid := String(a.id)
        if int(_dodge_until.get(cid, -1)) > step_index:
            continue     # dodging: the move-out-of-the-way order owns the target
        idx += 1
        var lateral: float = FOLLOW_LATERAL if idx % 2 == 1 else -FOLLOW_LATERAL
        var anchor: Vector3 = leader.position - fwd * FOLLOW_DISTANCE + side * lateral
        var d: float = a.position.distance_to(anchor)
        if d > FOLLOW_RUBBERBAND:
            # FB-MOV-09: teleport behind the leader (out of camera) and say so
            var spot: Vector3 = leader.position - fwd * 2.0 + side * lateral
            a.position = spot
            a.nav_target = spot
            a.nav_path = null
            _path_targets.erase(cid)
            render_prev[cid] = spot          # the renderer interpolates — don't sweep
            _emit_event(sim, "follow_teleported", {"actor": cid})
            continue
        if d <= FOLLOW_DEADBAND:
            continue     # settled
        a.move_mode = "run" if d > 2.5 else "walk"
        if not (a.nav_target is Vector3) \
                or (a.nav_target as Vector3).distance_to(anchor) > 0.25:
            a.nav_target = anchor   # _repath_stale builds the route lazily


func _resolve_blockers(traces: Array, n_steps: int, sim) -> void:
    # E-188 + r51/D-155 (the user's rulings, superseding Ch4 §8's party
    # pass-through): every living, standing creature blocks — a step can't
    # end inside another creature's no-go radius; the mover stops at contact
    # for the rest of the block. The player's leader bumping a PARTY member
    # ORDERS the companion out of the way (the shortest lateral exit, run
    # speed) — and that is ALL the help the leader gets (r51/D-155): the
    # phase-through is gone. A companion that can't clear holds the leader
    # blocked until the player switches characters and moves it by hand.
    if n_steps <= 0 or traces.size() < 2:
        return
    var pos: Array = []
    for tr in traces:
        pos.append(_walk_positions(tr, n_steps))
    var stopped := {}
    var bumped_this_pass := {}
    for s in range(1, n_steps + 1):
        for i in traces.size():
            if stopped.has(i):
                continue
            var tr_i: Dictionary = traces[i]
            var a = tr_i["actor"]
            if a.dead or a.downed:
                continue
            var cand: Vector3 = pos[i][s]
            var prev: Vector3 = pos[i][s - 1]
            var delta: Vector3 = cand - prev
            if delta.length_squared() < 0.000000001:
                continue     # stationary: an obstacle, never a mover
            for j in traces.size():
                if j == i:
                    continue
                var b = traces[j]["actor"]
                if b.dead or b.downed:
                    continue
                var other: Vector3 = pos[j][s]
                var sep_prev: float = prev.distance_to(other)
                if sep_prev < BLOCK_SEP and cand.distance_to(other) > sep_prev:
                    continue     # already overlapping and moving APART — unstacking is free
                if cand.distance_to(other) >= BLOCK_SEP:
                    continue
                var pair := "%s|%s" % [String(a.id), String(b.id)]
                var leader_bump: bool = a.is_leader_flag and b.is_party() \
                    and not b.is_leader_flag
                # r51/D-155 (the user's ruling, superseding E-188's
                # phase-through): NO phasing — blocked means blocked. The
                # mover stops at contact and STAYS stopped; ordering the
                # companion aside (below) is the only automatic relief,
                # and switching characters to move the blocker by hand is
                # the player's job (as in KotOR: no walking through anyone)
                var contact: Vector3 = _contact_point(prev, cand, other, BLOCK_SEP)
                pos[i][s] = contact
                for t in range(s + 1, n_steps + 1):
                    pos[i][t] = contact
                stopped[i] = true
                tr_i["end"] = contact
                tr_i["truncated"] = true
                if leader_bump:
                    bumped_this_pass[pair] = true
                    _escalate_bump(pair, a, b, delta, sim)
                break
    # CONSECUTIVE bumping (the user's ruling): a pair with no contact this
    # pass cools to zero — separate brushes never arm the dodge
    for key in _bump_s.keys():
        if not bumped_this_pass.has(key):
            _bump_s[key] = 0.0


func _escalate_bump(pair: String, a, b, travel: Vector3, sim) -> void:
    var bumped: float = float(_bump_s.get(pair, 0.0)) + DT
    var mover_dodge_live: bool = int(_dodge_until.get(String(a.id), -1)) > step_index
    if bumped >= DODGE_BUMP_S and not mover_dodge_live:
        if a.is_leader_flag and b.is_party() and not b.is_leader_flag:
            # the player's model: ORDER THE COMPANION OUT OF THE WAY — the
            # shortest lateral exit, perpendicular to the leader's travel on
            # the side the companion is already on. That is ALL the help the
            # leader gets (r51/D-155): the phase-through is gone — a
            # companion that can't clear holds the leader there until the
            # player switches characters and moves it by hand
            var perp := Vector3(-travel.z, 0, travel.x).normalized()
            var to_b: Vector3 = b.position - a.position
            to_b.y = 0.0
            if perp.dot(to_b) < 0.0:
                perp = -perp
            var exit_at: Vector3 = b.position + perp * (BLOCK_SEP + 0.35)
            b.nav_target = exit_at
            b.nav_path = null
            b.move_mode = "run"
            _path_targets.erase(cid_path(b))
            _dodge_until[String(b.id)] = step_index + int(DODGE_LIFE_S / DT)
            _dodge_from[String(b.id)] = b.position
            _bump_s[pair] = 0.0
            return
        # any OTHER blocked mover side-steps AROUND its blocker: the lateral
        # offset is applied to the mover's EXISTING nav target (the BT's
        # approach ring, the follow anchor) — PERSISTENT until the next
        # claim re-aims. A transient beside-point expired before the next
        # tick's re-claim and the mover stalled in the bump loop forever
        var perp2 := Vector3(-travel.z, 0, travel.x).normalized()
        var to_b2: Vector3 = b.position - a.position
        to_b2.y = 0.0
        if perp2.dot(to_b2) < 0.0:
            perp2 = -perp2
        var shift: Vector3 = perp2 * (BLOCK_SEP + 0.8)
        if a.nav_target is Vector3:
            a.nav_target = (a.nav_target as Vector3) + shift
        else:
            a.nav_target = b.position + perp2 * (BLOCK_SEP + 0.8)
        a.nav_path = null
        a.move_mode = "run"
        _path_targets.erase(String(a.id))
        _dodge_until[String(a.id)] = step_index + int(DODGE_LIFE_S / DT)
        _bump_s[pair] = 0.0
        return
    # r51/D-155: the phase-through escalation is DELETED. A companion that
    # had its dodge order and is still wedged simply KEEPS the leader
    # blocked — the dodge above is throttled by its own lifetime
    # (mover_dodge_live), so a stuck companion is not re-commanded every
    # pass; the rest is the player's to solve (Tab, move it by hand)


func cid_path(a) -> String:
    return String(a.id)


func _contact_point(prev: Vector3, cand: Vector3, other: Vector3, sep: float) -> Vector3:
    # the point on the prev→cand segment at sep distance from other; prev
    # already inside → hold at prev
    var d := cand - prev
    var f := prev - other
    var a := d.dot(d)
    if a < 0.000000001:
        return prev
    var bq := 2.0 * f.dot(d)
    var c := f.dot(f) - sep * sep
    var disc: float = bq * bq - 4.0 * a * c
    if disc < 0.0:
        return prev
    var sq := sqrt(disc)
    var t := (-bq - sq) / (2.0 * a)
    if t < 0.0:
        t = (-bq + sq) / (2.0 * a)
    t = clampf(t, 0.0, 1.0)
    return prev + d * t


func _walk_positions(tr: Dictionary, n_steps: int) -> Array:
    # per-step positions along the trace's pieces (the blocker pass reads
    # them; the sweep's own trace math stays untouched)
    var out: Array = []
    var pieces: Array = tr["pieces"]
    var pi := 0
    var consumed := 0.0
    var pos: Vector3 = tr["actor"].position
    out.append(pos)
    for s in range(1, n_steps + 1):
        var remain := 1.0
        while remain > 0.0001 and pi < pieces.size():
            var piece: Dictionary = pieces[pi]
            var p_len: float = float(piece["len"])
            var left: float = p_len - consumed
            if left > remain:
                consumed += remain
                pos = (piece["from"] as Vector3) + (piece["delta"] as Vector3) * consumed
                remain = 0.0
            else:
                pos = (piece["from"] as Vector3) + (piece["delta"] as Vector3) * p_len
                remain -= left
                consumed = 0.0
                pi += 1
        out.append(pos)
    return out


func settle(sim) -> void:
    # the tick-boundary snapshot (§6.1.1): quantized positions + the
    # per-tick movement records; buffered sweep discoveries fold here, in
    # the same order the batch emits them
    for ev in _pending_events:
        sim.events_emit(ev[0], ev[1])
    _pending_events.clear()
    for a in sim.actors:
        var q: Vector3 = a.position.snapped(Vector3(QUANTUM, QUANTUM, QUANTUM))
        a.position = q
        var from: Vector3 = _window_from.get(String(a.id), q)
        if not q.is_equal_approx(from):
            var mode := "stealth" if a.stealth_mode == SimDefs.StealthMode.HIDDEN else String(a.move_mode)
            sim.events_emit("moved",
                {"actor": String(a.id),
                 "from": [from.x, from.y, from.z],
                 "to": [q.x, q.y, q.z],
                 "mode": mode})
    _window_open = false
    _window_pairs.clear()
    _window_from.clear()


func _emit_event(sim, name: String, data: Dictionary) -> void:
    # sweep discoveries: direct in the batch (they ride the tick's flush);
    # buffered in live mode and folded at settle (the same order)
    if live:
        _pending_events.append([name, data])
    else:
        sim.events_emit(name, data)


func _advance_block(n_steps: int, sim, abs_start: int) -> void:
    # one sub-block: trace every actor's motion (piecewise-linear through
    # the nav waypoints), run the perception sweep on the traces (AC-1.16
    # — discoveries stamped with the global step), then apply the motion.
    if n_steps <= 0:
        return
    var traces: Array = []
    for a in sim.actors:
        traces.append(_trace(a, n_steps))
    _sweep_block(sim, traces, abs_start, n_steps)
    _resolve_blockers(traces, n_steps, sim)   # E-188: may truncate traces
    for tr in traces:
        _apply_motion(tr)

func _trace(a: SimActor, n_steps: int) -> Dictionary:
    # the actor's motion over the block as piecewise-linear pieces:
    # {actor, pieces: [{from, delta, len}], end, popped, cleared}
    # delta is PER STEP; position(s) = from + delta × min(s, len) chained.
    # The walk is exactly the single-target math generalized to waypoints:
    # travel consumed at speed × seconds, epsilon arrivals free.
    var pieces: Array = []
    var popped := 0
    var cleared := false
    var pos: Vector3 = a.position
    var speed_per_step := _speed_of(a) * DT
    var remaining := float(n_steps)
    var route: PackedVector3Array = a.nav_path if a.nav_path is PackedVector3Array else PackedVector3Array()
    var target: Variant = _target_after(route, popped, a.nav_target)
    while remaining > 0.0001:
        if target == null:
            pieces.append({"from": pos, "delta": Vector3.ZERO, "len": remaining})
            remaining = 0.0
            break
        var to: Vector3 = target - pos
        var dist: float = to.length()
        if dist < QUANTUM:
            # epsilon arrival: snap, no travel consumed (the E-106 shape)
            pos = target
            popped += 1
            target = _target_after(route, popped, a.nav_target)
            if target == null:
                cleared = true
            continue
        var steps_to_arrive := dist / speed_per_step
        if steps_to_arrive <= remaining:
            pieces.append({"from": pos, "delta": to / dist * speed_per_step, "len": steps_to_arrive})
            remaining -= steps_to_arrive
            pos = target
            popped += 1
            target = _target_after(route, popped, a.nav_target)
            if target == null:
                cleared = true
            continue
        pieces.append({"from": pos, "delta": to / dist * speed_per_step, "len": remaining})
        pos = pos + (to / dist) * (speed_per_step * remaining)
        remaining = 0.0
    return {"actor": a, "pieces": pieces, "end": pos, "popped": popped, "cleared": cleared}

func _apply_motion(tr: Dictionary) -> void:
    # the trace's end state becomes the actor's state (the sweep already
    # read the same motion — one truth, two consumers). A BLOCKER-TRUNCATED
    # trace applies the position only: the route stays queued and the
    # actor resumes from the contact point next block
    var a: SimActor = tr["actor"]
    a.position = tr["end"]
    if bool(tr.get("truncated", false)):
        return
    var popped: int = int(tr["popped"])
    if popped > 0:
        if bool(tr["cleared"]):
            _consume_waypoints(a, popped, true)
        else:
            _consume_waypoints(a, popped, false)

func _target_after(route: PackedVector3Array, popped: int, nav_target: Variant) -> Variant:
    # the walk target after `popped` consumed hops: the route's next
    # waypoint; a SPENT route is arrival (the last waypoint IS the
    # destination — path_get keeps it); a consumed straight-line target
    # (no route authored) is arrival too. Null = the walk is over.
    if route.size() > 0:
        return route[popped] if popped < route.size() else null
    return nav_target if popped == 0 else null

func _consume_waypoints(a: SimActor, popped: int, clear: bool) -> void:
    # apply the trace's pops: slice off consumed waypoints; when the whole
    # route is walked, the nav target clears (arrival)
    if a.nav_path is PackedVector3Array:
        var p: PackedVector3Array = a.nav_path
        var remaining: PackedVector3Array = p.slice(mini(popped, p.size()))
        if clear and remaining.size() == 0:
            a.nav_path = null
            a.nav_target = null
            _path_targets.erase(String(a.id))
            return
        a.nav_path = remaining
    if clear:
        a.nav_target = null
        _path_targets.erase(String(a.id))

func _repath(a: SimActor, sim) -> void:
    # query the nav route for a freshly committed target; no nav data -> no
    # route (the straight-line walk). Deterministic: static map, explicit
    # endpoints. The path is DERIVED state — never saved; restore rebuilds.
    var nav = _world_nav(sim)
    if nav == null or nav.path_get == null:
        a.nav_path = null
        _path_targets[String(a.id)] = a.nav_target
        return
    if a.nav_target is Vector3:
        a.nav_path = nav.path_get(a.position, a.nav_target)
        _path_targets[String(a.id)] = a.nav_target
    else:
        a.nav_path = null
        _path_targets.erase(String(a.id))

func _repath_stale(sim) -> void:
    # at window start: any actor whose nav target changed outside the input
    # port (BT approach claims, arbitration movement claims) gets its route
    # built lazily — every commit path is covered
    for a in sim.actors:
        if a.nav_target is Vector3:
            var cached: Variant = _path_targets.get(String(a.id), null)
            if cached == null or not (cached is Vector3) or (cached as Vector3) != a.nav_target:
                _repath(a, sim)
        elif _path_targets.has(String(a.id)):
            _path_targets.erase(String(a.id))
            a.nav_path = null

func rebuild_paths(sim) -> void:
    # after a restore: routes are derived state — rebuild from the restored
    # position + target (the static map routes identically; the fork test
    # asserts the suffix stays byte-identical)
    _path_targets.clear()
    for a in sim.actors:
        a.nav_path = null
        if a.nav_target is Vector3:
            _repath(a, sim)

func _world_nav(sim):
    if sim == null or sim.world_ref == null:
        return null
    var w = sim.world_ref
    if not w.has_method("nav_host"):
        return null
    return w.nav_host()

func _speed_of(a: SimActor) -> float:
    # Ch2 §4.6: a hider moves at walk speed only — the stealth-walk cap.
    # (A RUN input while HIDDEN breaks the mode at the input edge and then
    # runs; see _apply_input.)
    if a.stealth_mode == SimDefs.StealthMode.HIDDEN:
        return WALK_MPS
    return RUN_MPS if String(a.move_mode) == "run" else WALK_MPS

func _apply_input(inp: Dictionary, sim) -> void:
    var a: SimActor = sim._find_actor(String(inp["actor"]))
    if a == null:
        return
    var mode := String(inp.get("mode", "walk"))
    if mode == "run" and a.stealth_mode == SimDefs.StealthMode.HIDDEN:
        # D-148: "running while HIDDEN breaks the mode immediately" — the
        # intent is accepted, the mode breaks first (the ACTION-break shape)
        sim.director._break_stealth(a, "RUNNING")
    a.nav_target = inp["target"]
    a.move_mode = mode
    _repath(a, sim)

# ---- the per-step perception sweep (AC-1.16, D-150/D-151) --------------------------

func _sweep_block(sim, traces: Array, abs_start: int, n_steps: int) -> void:
    # every cross-faction pair not yet mutually perceived: the FIRST step
    # in this block where the pair's distance <= sight radius (the closed
    # form of the per-step predicate — piecewise-linear relative motion),
    # then the room pre-filter + LOS gate at that step's positions, then
    # the discovery event stamped with the global step. The fold is phase
    # 3's refresh (which runs after this advance, same tick).
    var radius := Perception.SIGHT
    var parties: Array = []
    var hostiles: Array = []
    for tr in traces:
        var a: SimActor = tr["actor"]
        if a.dead or a.downed:
            continue
        if a.stealth_mode == SimDefs.StealthMode.HIDDEN and a.is_party():
            continue   # invisible to the sweep (D-148: the opposed check is the only way back)
        if a.is_party():
            parties.append(tr)
        elif not a.is_party():
            hostiles.append(tr)
    if parties.is_empty() or hostiles.is_empty():
        return
    var nav = _world_nav(sim)
    for pt in parties:
        var pa: SimActor = pt["actor"]
        for ht in hostiles:
            var ph: SimActor = ht["actor"]
            if ph.stealth_mode == SimDefs.StealthMode.HIDDEN:
                continue
            var key := "%s>%s" % [String(pa.id), String(ph.id)]
            if _window_pairs.has(key):
                continue
            # the skip reads the OBSERVER's (party) map only: the fold
            # rebuilt it from the last boundary, and it round-trips on the
            # sheet — a fork's world actors never gate the sweep (their
            # maps are pure phase-3 output, rebuilt every tick)
            if String(pa.perceived.get(String(ph.id), "")) == "SEEN":
                continue   # the fold already SEENs this pair (HEARD still earns sight)
            var hit := _first_in_radius_step(pt, ht, radius, n_steps)
            if hit < 0:
                continue
            # the positions AT the discovery step (the traces are the truth)
            var pos_a: Vector3 = _position_at(pt, hit)
            var pos_b: Vector3 = _position_at(ht, hit)
            if nav != null and not nav.perception_los(pos_a, pos_b):
                continue   # walled or room-filtered: no discovery this segment
            _window_pairs[key] = true
            _emit_event(sim, "perceived",
                {"observer": String(pa.id), "discovered": String(ph.id),
                 "step": abs_start + hit})

func _position_at(tr: Dictionary, step: int) -> Vector3:
    # the actor's position at an integer step inside the block (the trace
    # chain: each piece covers [acc, acc+len); position = from + delta × u)
    var pieces: Array = tr["pieces"]
    var acc := 0.0
    for pc in pieces:
        var ln: float = pc["len"]
        if float(step) < acc + ln:
            return (pc["from"] as Vector3) + (pc["delta"] as Vector3) * (float(step) - acc)
        acc += ln
    return tr["end"] as Vector3

func _pos_at(tr: Dictionary, t: float) -> Vector3:
    # the exact position at a FRACTIONAL step (segment boundaries land
    # between integer steps)
    var pieces: Array = tr["pieces"]
    var acc := 0.0
    for pc in pieces:
        var ln: float = pc["len"]
        if t < acc + ln:
            return (pc["from"] as Vector3) + (pc["delta"] as Vector3) * (t - acc)
        acc += ln
    return tr["end"] as Vector3

func _first_in_radius_step(tr_a: Dictionary, tr_b: Dictionary, radius: float, n_steps: int) -> int:
    # the first integer step in [0, n_steps) where |pa(s) - pb(s)| <= R.
    # The relative motion is piecewise linear (segments = the union of both
    # traces' piece boundaries); per segment the predicate is the quadratic
    # |A + B·u|² <= R² solved exactly. Returns -1 when never in-radius.
    var bounds := _merged_bounds(tr_a, tr_b, n_steps)
    for i in range(bounds.size() - 1):
        var b0: float = bounds[i]
        var b1: float = bounds[i + 1]
        var seg: float = b1 - b0
        if seg <= 0.0:
            continue
        var A: Vector3 = _pos_at(tr_a, b0) - _pos_at(tr_b, b0)
        var B: Vector3 = _delta_at(tr_a, b0) - _delta_at(tr_b, b0)
        var c2: float = B.dot(B)
        var c1: float = 2.0 * A.dot(B)
        var c0: float = A.dot(A) - radius * radius
        var entry := 0.0
        var u_out := seg
        if c2 < 0.000000001:
            if c0 > 0.0:
                continue   # stationary and out of radius: nothing this segment
            entry = 0.0
        else:
            var disc: float = c1 * c1 - 4.0 * c2 * c0
            if disc < 0.0:
                continue
            var root: float = sqrt(disc)
            var u_in: float = (-c1 - root) / (2.0 * c2)
            u_out = (-c1 + root) / (2.0 * c2)
            if u_out < 0.0 or u_in >= seg:
                continue
            entry = maxi(u_in, 0.0)
        # the first integer step at/after the entry, still inside the
        # in-radius interval and this segment
        var k := int(ceil(b0 + entry))
        if float(k) >= b1:
            continue   # the discovery belongs to a later segment (its own solve)
        if c2 >= 0.000000001 and float(k) > b0 + u_out + 0.000001:
            continue   # the in-radius interval closed before the first integer step
        return k
    return -1

func _merged_bounds(tr_a: Dictionary, tr_b: Dictionary, n_steps: int) -> Array:
    # the sorted union of both traces' piece boundaries + the block ends
    var marks: Array = [0.0, float(n_steps)]
    for tr in [tr_a, tr_b]:
        var acc := 0.0
        for pc in tr["pieces"]:
            acc += float(pc["len"])
            if acc > 0.000000001 and acc < float(n_steps) - 0.000000001:
                marks.append(acc)
    marks.sort()
    return marks

func _delta_at(tr: Dictionary, t: float) -> Vector3:
    # the actor's per-step velocity at fractional step t
    var acc := 0.0
    for pc in tr["pieces"]:
        var ln: float = pc["len"]
        if t < acc + ln:
            return pc["delta"]
        acc += ln
    return Vector3.ZERO
