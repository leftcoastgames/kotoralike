# selection_brackets.gd — r53/D-159: the screen-space corner brackets.
# The user's ruling: the highlight is "a couple of box corners", never a
# filled silhouette. The world-space L-marks ride the target (occlude
# honestly, KotOR's look); THIS widget is the screen-space pair that
# tracks the selection's projected box every frame — a thin rectangle of
# corner ticks that follows actors and objects alike, clamps to the
# viewport edge when the target is off-view (the edge marker's job
# stayed with the target frame; the brackets here track geometry).
# Zero authoritative state: it only renders what the playground passes.
extends Control

const EDGE: float = 36.0            # border clamp for off-view targets
const TICK: float = 18.0            # corner tick length
const COL: Color = Color(1.0, 0.86, 0.25)

var _sel_id: String = ""
var _node: Node3D = null
var _cam: Camera3D = null
var _target_aabb: AABB = AABB()
var _has_box: bool = false

func track(sel_id: String, node: Node3D, cam: Camera3D, _leader) -> void:
	# called every frame by the playground AFTER the camera settles
	_sel_id = sel_id
	_node = node
	_cam = cam
	_has_box = false
	if _node == null or _cam == null:
		return
	# r54/E-213: local box (the single source) -> WORLD box through the
	# target's own global transform — the r53 code never applied it, so
	# the projected rect sat at the parent's origin for any target that
	# didn't idle near it
	var box: AABB = _node.global_transform * box_local(_node)
	if box.size == Vector3.ZERO:
		return
	_target_aabb = box
	_has_box = true

static func box_local(target: Node3D) -> AABB:
	# r54/E-213: the SINGLE source for the selection box — the box that
	# wraps the target, in the TARGET'S OWN LOCAL frame. get_aabb() is
	# MESH-local (centered on the mesh); each child's box must be
	# transformed by that child's full LOCAL transform, and the target's
	# own transform is applied by the CALLER (global_transform) — the
	# r53 code skipped both, so every box landed around the parent's
	# origin (the user: "stuck at 0,0 on multiple targets").
	var out := AABB()
	if target is MeshInstance3D and (target as MeshInstance3D).mesh != null:
		out = (target as MeshInstance3D).get_aabb()
	for c in target.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		# skip the bracket meshes themselves (they are children of the
		# target once attached — including them would grow the box on
		# every recompute: a feedback loop)
		if mi.has_meta("selection_bracket"):
			continue
		var a: AABB = mi.transform * mi.get_aabb()
		if out.size == Vector3.ZERO:
			out = a
		else:
			out = out.merge(a)
	if out.size == Vector3.ZERO:
		out = AABB(Vector3(-0.45, 0, -0.45), Vector3(0.9, 1.9, 0.9))
	return out

func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAW:
		_draw_brackets()

func _draw_brackets() -> void:
	if not _has_box or _cam == null or _sel_id == "":
		return
	# project the box's 8 corners; off-view (behind the camera) clamps
	# to the border — the brackets NEVER disappear, they point
	# the viewport's size (this widget can carry a 0x0 rect)
	var vs: Vector2 = (get_viewport().get_visible_rect().size
		if get_viewport() != null else get_size())
	var pts: Array = []
	for c in _eight_corners(_target_aabb):
		if _cam.is_position_behind(c):
			return   # fully behind: the target frame's edge marker speaks
		pts.append(_cam.unproject_position(c))
	var min_x: float = INF
	var max_x: float = -INF
	var min_y: float = INF
	var max_y: float = -INF
	for p in pts:
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_y = minf(min_y, p.y)
		max_y = maxf(max_y, p.y)
	# pad around the box so the ticks never overlap the art
	var pad: float = 8.0
	min_x -= pad; max_x += pad; min_y -= pad; max_y += pad
	# clamp to the viewport border (an off-view edge track, not a vanish)
	min_x = clampf(min_x, EDGE * 0.5, vs.x - EDGE * 0.5)
	max_x = clampf(max_x, EDGE * 0.5, vs.x - EDGE * 0.5)
	min_y = clampf(min_y, EDGE * 0.5 + 40.0, vs.y - EDGE * 0.5)
	max_y = clampf(max_y, EDGE * 0.5 + 40.0, vs.y - EDGE * 0.5)
	if max_x - min_x < TICK * 2.2:
		var cx := (min_x + max_x) * 0.5
		min_x = cx - TICK * 1.1
		max_x = cx + TICK * 1.1
	if max_y - min_y < TICK * 2.2:
		var cy := (min_y + max_y) * 0.5
		min_y = cy - TICK * 1.1
		max_y = cy + TICK * 1.1
	# the four corner Ls (thin, 2px) — KotOR's brackets
	for s in [_corner(min_x, min_y, 1, 1), _corner(max_x, min_y, -1, 1),
			_corner(min_x, max_y, 1, -1), _corner(max_x, max_y, -1, -1)]:
		for seg in s:
			draw_line(seg[0], seg[1], COL, 2.0)

func _corner(x: float, y: float, sx: float, sy: float) -> Array:
	return [[Vector2(x, y), Vector2(x + TICK * sx, y)],
		[Vector2(x, y), Vector2(x, y + TICK * sy)]]

func _eight_corners(aabb: AABB) -> Array:
	var p := aabb.position
	var s := aabb.size
	return [p, p + Vector3(s.x, 0, 0), p + Vector3(0, s.y, 0), p + Vector3(0, 0, s.z),
		p + Vector3(s.x, s.y, 0), p + Vector3(s.x, 0, s.z), p + Vector3(0, s.y, s.z),
		p + s]

func _process(_delta: float) -> void:
	queue_redraw()
