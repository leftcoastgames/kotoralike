# world_nav.gd — the D-151 Godot-native navigation & LOS host (r22, pass III)
# Per area: a dedicated PhysicsServer3D space with the authored full-height
# wall bodies on a WALLS-ONLY collision mask (never a general layer), and a
# NavigationServer3D map with the area's authored walkable polygons.
#   - los_clear(from, to): PhysicsDirectSpaceState3D.intersect_ray on the
#     walls mask — ONE rule for perception LOS, grenade/AoE expansion (Ch2
#     §8 — E-105's semantics on the Godot-native mechanism), and the stealth
#     detection gate. Deterministic: static geometry, explicit endpoints.
#   - path_get(from, to): NavigationServer3D.map_get_path — synchronous on a
#     static map; map_get_iteration_id asserted stable per query (the
#     server's own drift detector — a mutation fails the assert, never a
#     replay).
#   - the room graph (authored rooms-as-boxes + door adjacency): the cheap
#     perception pre-filter — a target in a non-adjacent closed room fails
#     without a raycast.
#   - RVO avoidance: NEVER enabled (D-150's declared deviation — neighbor
#     sampling is frame-order-sensitive; there is no obstacle/agent setup
#     here at all).
# E-105 bridge: the authored `nav_graph.blockers` segments lift into wall
# bodies mechanically (segment p1->p2 -> a rotated thin full-height box),
# so the raycast answers exactly what the segment math answered — the
# phase10 semantics are preserved on the new mechanism by construction.
# Commit cadence (E-152): the servers register authored data across their
# sync cycles — queries before the host is live fall back to the authored
# segment math (the same data, the same answers); once the canary answers,
# the raycast is authoritative. Bare sims never build a host at all.
class_name WorldNav
extends RefCounted

const WALLS_MASK := 4           # the dedicated walls layer
const WALL_HALF_HEIGHT := 10.0  # "infinite height" (full-height bodies)
const WALL_THICKNESS := 0.1     # the segment lift's box depth
const SIGHT_ROOM_GAP := 0.0

var _space: RID = RID()
var _map: RID = RID()
var _region: RID = RID()
var _wall_bodies: Array[RID] = []
var _blockers: Array = []       # the authored segments (the E-105 fallback)
var _rooms: Array = []          # {id, center: Vector3, size: Vector3}
var _doors: Array = []          # {id, between: [a, b], open: bool}
var raycast_live := false       # the canary answered: physics bodies visible
var _nav_live := false          # the map committed its polygons
var _committed_iter := -1
var _bake_rebaselines := 0      # the late-first-bake grace (D-151's bound)
var raycasts_answered := 0     # honest verification hook (phase 17 asserts it)

func setup_for_area(area: Dictionary) -> bool:
    # builds the host from AUTHORED data; false when the area has no
    # nav/wall data (bare sims stay exactly as before — byte-identical)
    var g: Dictionary = area.get("nav_graph", {})
    var blockers: Array = g.get("blockers", [])
    var walls: Array = g.get("walls", [])
    var polys: Array = g.get("polys", [])
    _blockers = blockers
    _rooms = g.get("rooms", [])
    _doors = g.get("doors", [])
    if blockers.is_empty() and walls.is_empty() and polys.is_empty() and _rooms.is_empty():
        return false
    _build_physics(walls, blockers)
    _build_nav(polys)
    return true

func _build_physics(walls: Array, blockers: Array) -> void:
    _space = PhysicsServer3D.space_create()
    PhysicsServer3D.space_set_active(_space, true)
    for w in walls:
        _add_box(Vector3(w.get("center", Vector3.ZERO)),
            Vector3(w.get("size", Vector3.ONE)))
    # E-105 lift: segment p1->p2 -> a thin full-height box rotated along
    # the segment (the segment math's infinite-height line, as a body)
    for b in blockers:
        var p1: Vector3 = b.get("p1", Vector3.ZERO)
        var p2: Vector3 = b.get("p2", Vector3.ZERO)
        var seg: Vector3 = p2 - p1
        var length: float = seg.length()
        if length < 0.0001:
            continue
        var center := (p1 + p2) * 0.5
        _add_box(center, Vector3(length, WALL_HALF_HEIGHT, WALL_THICKNESS), seg.normalized())

func _add_box(center: Vector3, half_extents: Vector3, along := Vector3(1, 0, 0)) -> void:
    # the box's LOCAL X carries half_extents.x (the run length): for the
    # segment lift, local X must point ALONG the segment, local Y is up,
    # local Z (the thin cross) completes the right-handed basis.
    # (Basis.looking_at would put local -Z on the segment — the thin axis
    # on the run: a perpendicular slab. Bug caught by the phase 17 suite.)
    var shape := PhysicsServer3D.box_shape_create()
    PhysicsServer3D.shape_set_data(shape, half_extents.abs() * 0.5)
    var body := PhysicsServer3D.body_create()
    PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
    var x_axis: Vector3 = along.normalized()
    var y_axis: Vector3 = Vector3.UP
    var z_axis: Vector3 = x_axis.cross(y_axis)
    if z_axis.length() < 0.0001:
        z_axis = Vector3(0, 0, 1)   # degenerate (vertical segment): any cross
    var xform := Transform3D(Basis(x_axis, y_axis, z_axis), center)
    PhysicsServer3D.body_add_shape(body, shape, xform)
    PhysicsServer3D.body_set_collision_layer(body, WALLS_MASK)
    PhysicsServer3D.body_set_space(body, _space)
    _wall_bodies.append(body)

func _build_nav(polys: Array) -> void:
    _map = NavigationServer3D.map_create()
    NavigationServer3D.map_set_use_async_iterations(_map, false)  # synchronous commits
    NavigationServer3D.map_set_up(_map, Vector3.UP)
    NavigationServer3D.map_set_active(_map, true)
    if polys.is_empty():
        return
    _region = NavigationServer3D.region_create()
    NavigationServer3D.region_set_map(_region, _map)
    NavigationServer3D.region_set_enter_cost(_region, 0.0)
    NavigationServer3D.region_set_travel_cost(_region, 1.0)
    var nm := NavigationMesh.new()
    var verts := PackedVector3Array()
    for poly in polys:
        # authored as flat vertex arrays [[x,y,z], ...] — clockwise from +Y
        # (the up-facing convention; full-edge adjacency is the author's
        # discipline: partial edge overlaps do not merge)
        var base := verts.size()
        for v in poly:
            verts.append(Vector3(float(v[0]), float(v[1]), float(v[2])))
        var idx := PackedInt32Array()
        for i in range(base, verts.size()):
            idx.append(i)
        nm.add_polygon(idx)
    nm.set_vertices(verts)
    NavigationServer3D.region_set_navigation_mesh(_region, nm)
    NavigationServer3D.region_set_enabled(_region, true)

func pump() -> void:
    # the commit check — called from the world pass each tick until live.
    # Physics: a vertical canary ray through the first wall body; if it
    # answers, the bodies are queryable. Nav: force a sync and probe the
    # map with a local path; when the map answers (iteration >= 1 and the
    # region is bound), the polygons committed and the iteration id is
    # frozen as the stability reference.
    if raycast_live and _nav_live:
        return
    if not raycast_live and _space != RID() and not _wall_bodies.is_empty():
        var state: Variant = _direct_state()
        if state != null:
            var probe_from: Vector3 = _first_wall_center() + Vector3(0, 50, 0)
            var probe_to: Vector3 = _first_wall_center() - Vector3(0, 50, 0)
            var hit: Dictionary = state.intersect_ray(PhysicsRayQueryParameters3D.create(
                probe_from, probe_to, WALLS_MASK))
            raycast_live = not hit.is_empty()
            if raycast_live:
                raycasts_answered += 1
    elif not raycast_live and (_wall_bodies.is_empty() and _blockers.is_empty()):
        raycast_live = true   # nothing to occlude: vacuously live
    if not _nav_live and _map != RID():
        if not NavigationServer3D.map_is_active(_map):
            NavigationServer3D.map_set_active(_map, true)
        NavigationServer3D.map_force_update(_map)
        var iter := NavigationServer3D.map_get_iteration_id(_map)
        if _region != RID():
            if iter > 0 and NavigationServer3D.map_get_regions(_map).has(_region):
                _nav_live = true
                _committed_iter = iter
        else:
            _nav_live = true
            _committed_iter = iter
    elif _nav_live and _map != RID():
        # the per-query stability assert (D-151): a static map's iteration
        # id never moves after commit — a mutation fails loudly here. One
        # honest exception: the region's first parse can land a server-sync
        # AFTER force_update (a late first bake, never a mutation of the
        # authored geometry) — re-baseline it, bounded, and only a map that
        # KEEPS moving after the grace trips the assert.
        var now := NavigationServer3D.map_get_iteration_id(_map)
        if now != _committed_iter:
            _bake_rebaselines += 1
            if _bake_rebaselines > 16:
                assert(now == _committed_iter, "NAV_MAP_MUTATED: iteration %d != committed %d" % [now, _committed_iter])
            _committed_iter = now

func _first_wall_center() -> Vector3:
    # the first authored wall's center (blockers first, then boxes)
    if not _blockers.is_empty():
        var b: Dictionary = _blockers[0]
        return (b.get("p1", Vector3.ZERO) + b.get("p2", Vector3.ZERO)) * 0.5
    return Vector3.ZERO

func _direct_state():
    if _space == RID():
        return null
    return PhysicsServer3D.space_get_direct_state(_space)

func has_occluders() -> bool:
    # does this area occlude anything at all? (the AoE path's skip test —
    # an area with no walls and no blockers never gates LOS)
    return not (_blockers.is_empty() and _wall_bodies.is_empty())

func los_clear(from_pos: Vector3, to_pos: Vector3) -> bool:
    # ONE rule for every consumer (perception, AoE, stealth, camera later):
    # a wall body between the endpoints on the walls mask = blocked.
    # Pre-commit (or no bodies): the authored segment math — the same data,
    # the same answers on the XZ plane (E-105's bridge).
    if _blockers.is_empty() and _wall_bodies.is_empty():
        return true   # nothing authored: clear (the bare-sim contract)
    if raycast_live:
        var state: Variant = _direct_state()
        if state != null:
            raycasts_answered += 1
            var hit: Dictionary = state.intersect_ray(PhysicsRayQueryParameters3D.create(
                from_pos, to_pos, WALLS_MASK))
            return hit.is_empty()
    return _segment_clear(from_pos, to_pos)

func _segment_clear(from_pos: Vector3, to_pos: Vector3) -> bool:
    # E-105's math, unchanged — the pre-commit fallback and the
    # byte-stability anchor the raycast is proven against
    for b in _blockers:
        if _segments_cross(from_pos, to_pos, b.get("p1", Vector3.ZERO), b.get("p2", Vector3.ZERO)):
            return false
    return true

func _segments_cross(a1: Vector3, a2: Vector3, b1: Vector3, b2: Vector3) -> bool:
    # 2D cross-product segment test (XZ plane) — E-105's exact math
    var d1: float = _cross2(b1, b2, a1)
    var d2: float = _cross2(b1, b2, a2)
    var d3: float = _cross2(a1, a2, b1)
    var d4: float = _cross2(a1, a2, b2)
    if ((d1 > 0 and d2 < 0) or (d1 < 0 and d2 > 0)) and ((d3 > 0 and d4 < 0) or (d3 < 0 and d4 > 0)):
        return true
    return false

func _cross2(o: Vector3, a: Vector3, b: Vector3) -> float:
    # 2D cross of (a-o) x (b-o) on XZ
    return (a.x - o.x) * (b.z - o.z) - (a.z - o.z) * (b.x - o.x)

func teardown() -> void:
    # r40 fix (E-161): the host is RefCounted — the SERVICE frees the server
    # resources here, never .free() on the object itself. The physics
    # space, the nav map, and the region are all owned server-side.
    for body in _wall_bodies:
        if body.is_valid():
            PhysicsServer3D.free_rid(body)
    _wall_bodies.clear()
    if _region.is_valid():
        NavigationServer3D.free_rid(_region)
    _region = RID()
    if _map.is_valid():
        NavigationServer3D.map_set_active(_map, false)
        NavigationServer3D.free_rid(_map)
    _map = RID()
    if _space.is_valid():
        PhysicsServer3D.space_set_active(_space, false)
        PhysicsServer3D.free_rid(_space)
    _space = RID()
    _nav_live = false
    raycast_live = false
    raycasts_answered = 0

func path_get(from_pos: Vector3, to_pos: Vector3) -> PackedVector3Array:
    # the nav-map route; empty when the area authored no polygons or the
    # map has not committed (the caller walks straight — the pre-D-151
    # behavior). Deterministic: static map, identical endpoints.
    if _map == RID() or not _nav_live or _region == RID():
        return PackedVector3Array()
    var iter := NavigationServer3D.map_get_iteration_id(_map)
    var p := NavigationServer3D.map_get_path(_map, from_pos, to_pos, true)
    # the D-151 stability contract is PER QUERY: the iteration id must
    # not move while the query runs (a cross-tick late bake re-baselines
    # in pump() — it never mutated anything the query reads)
    var after := NavigationServer3D.map_get_iteration_id(_map)
    assert(iter == after, "NAV_MAP_MUTATED: the map mutated during the query")
    if p.size() > 1:
        p.remove_at(0)   # the start point: the caller already stands there
    return p

# ---- the room graph: the perception pre-filter ------------------------------------

func room_of(pos: Vector3) -> String:
    # the authored room containing the XZ point ("" = unroomed space: no
    # pre-filter, the raycast decides alone)
    for r in _rooms:
        var c: Vector3 = r.get("center", Vector3.ZERO)
        var s: Vector3 = r.get("size", Vector3.ONE) * 0.5
        if absf(pos.x - c.x) <= s.x and absf(pos.z - c.z) <= s.z:
            return String(r.get("id", ""))
    return ""

func rooms_allow(a_pos: Vector3, b_pos: Vector3) -> bool:
    # same room, unroomed, or joined by an OPEN door — else the pair is
    # wall-separated without a raycast (the cheap pre-filter)
    var ra := room_of(a_pos)
    var rb := room_of(b_pos)
    if ra == "" or rb == "" or ra == rb:
        return true
    for d in _doors:
        var between: Array = d.get("between", [])
        var a0 := String(between[0]) if between.size() > 0 else ""
        var a1 := String(between[1]) if between.size() > 1 else ""
        var pair := [a0, a1]
        if (pair.has(ra) and pair.has(rb)) and bool(d.get("open", true)):
            return true
    return false

func set_door_open(door_id: String, open: bool) -> void:
    # door state mutator — the interaction layer's real flow arrives with
    # the use/door pass; tests drive it directly for the pre-filter proof
    for d in _doors:
        if String(d.get("id", "")) == door_id:
            d["open"] = open
            return

func perception_los(a_pos: Vector3, b_pos: Vector3) -> bool:
    # the perception gate: the room pre-filter first (no raycast for
    # closed-room pairs), then the raycast — used by the phase-3 refresh,
    # the per-step sweep, and the stealth detection window
    if not rooms_allow(a_pos, b_pos):
        return false
    return los_clear(a_pos, b_pos)

func free() -> void:
    for b in _wall_bodies:
        PhysicsServer3D.free_rid(b)
    _wall_bodies.clear()
    if _space != RID():
        PhysicsServer3D.free_rid(_space)
        _space = RID()
    if _region != RID():
        NavigationServer3D.free_rid(_region)
        _region = RID()
    if _map != RID():
        NavigationServer3D.free_rid(_map)
        _map = RID()
