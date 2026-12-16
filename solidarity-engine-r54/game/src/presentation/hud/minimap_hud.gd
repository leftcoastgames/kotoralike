# minimap_hud.gd — r54/D-163: the corner minimap (Ch9 §7, AC-9.7).
# Spec'd from day one; only the full-map overlay ever shipped. ONE
# datasource with the full map (map_service.snapshot — the property
# surface: the two views cannot disagree because they render the same
# dictionary): north-up, the player arrow, VISITED-ONLY fog (unexplored
# rooms never render), hostile dots ONLY while currently perceived
# (the phase-3 snapshot — no radar through walls), discovered doors and
# containers once seen. Zero authoritative state: `snap` is the service
# snapshot; `feed` is the per-frame side-channel the playground fills
# (leader id/yaw, hostile positions, object positions) — read-only.
extends Control

var snap: Dictionary = {}          # map_service.snapshot(area, outlines)
var feed: Dictionary = {}          # {leader_id, leader_yaw, hostiles:{id:pos}, objects:{oid:{pos,kind}}}
var area_name := ""
const PANEL: Vector2 = Vector2(210, 210)
const PAD: float = 14.0

var _lo := Vector2.ZERO
var _hi := Vector2.ZERO
var _scale := 1.0
var _origin := Vector2.ZERO

func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAW:
		_draw_minimap()

func _bounds() -> void:
	var rooms: Dictionary = snap.get("rooms", {})
	_lo = Vector2(1e9, 1e9)
	_hi = Vector2(-1e9, -1e9)
	for id in rooms:
		var o: Dictionary = rooms[id]["outline"]
		var c: Vector3 = o["center"]
		var s: Vector3 = o["size"]
		_lo = Vector2(minf(_lo.x, c.x - s.x * 0.5), minf(_lo.y, c.z - s.z * 0.5))
		_hi = Vector2(maxf(_hi.x, c.x + s.x * 0.5), maxf(_hi.y, c.z + s.z * 0.5))
	var pos := Vector2(size.x - PANEL.x - PAD, PAD + 52.0)
	var avail := PANEL - Vector2(PAD * 2.0, PAD * 2.0 + 26.0)
	var world_v := Vector2(maxf(1.0, _hi.x - _lo.x), maxf(1.0, _hi.y - _lo.y))
	_scale = minf(avail.x / world_v.x, avail.y / world_v.y)
	_origin = pos + Vector2(PAD, PAD + 26.0)

func _to_map(w: Vector3) -> Vector2:
	return _origin + Vector2(w.x - _lo.x, w.z - _lo.y) * _scale

func _draw_minimap() -> void:
	if snap.is_empty():
		return
	var font := ThemeDB.fallback_font
	var pos := Vector2(size.x - PANEL.x - PAD, PAD + 52.0)
	draw_rect(Rect2(pos, PANEL), Color(0.07, 0.08, 0.11, 0.92))
	draw_rect(Rect2(pos, PANEL), Color(0.5, 0.52, 0.6), false, 1.5)
	font.draw_string(get_canvas_item(), pos + Vector2(10, 20),
		"MINIMAP — %s" % area_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12,
		Color(0.95, 0.9, 0.6))
	var rooms: Dictionary = snap.get("rooms", {})
	if rooms.is_empty():
		return
	_bounds()
	# rooms: VISITED fill + outline; unvisited draw NOTHING (the fog —
	# unexplored rooms never render, AC-9.7)
	for id in rooms:
		var room: Dictionary = rooms[id]
		if not bool(room.get("visited", false)):
			continue
		var o: Dictionary = room["outline"]
		var c: Vector3 = o["center"]
		var s: Vector3 = o["size"]
		var tl := _to_map(Vector3(c.x - s.x * 0.5, 0, c.z - s.z * 0.5))
		var br := _to_map(Vector3(c.x + s.x * 0.5, 0, c.z + s.z * 0.5))
		draw_rect(Rect2(tl, br - tl), Color(0.16, 0.19, 0.24, 0.9))
		draw_rect(Rect2(tl, br - tl), Color(0.55, 0.6, 0.68), false, 1.2)
	# discovered objects (doors amber, containers grey, stations teal) —
	# at their real positions from the feed; only ids the SERVICE marks
	# discovered (seen once) render
	var discovered: Dictionary = snap.get("discovered", {})
	for oid in discovered:
		var of: Dictionary = feed.get("objects", {}).get(oid, {})
		if not of.has("pos"):
			continue
		var kind := String(discovered.get(oid, of.get("kind", "")))
		var col := Color(0.75, 0.55, 0.2)
		if kind == "CONTAINER":
			col = Color(0.6, 0.62, 0.68)
		elif kind == "STATION":
			col = Color(0.2, 0.55, 0.5)
		var mp := _to_map(of["pos"])
		draw_rect(Rect2(mp - Vector2(3, 3), Vector2(6, 6)), col)
	# perceived hostiles: red dots at their CURRENT positions — ONLY the
	# phase-3 snapshot; a broken LOS breaks the dot (no radar through
	# walls, AC-9.7)
	var hpos: Dictionary = feed.get("hostiles", {})
	for hid in snap.get("hostiles", []):
		if hpos.has(hid):
			draw_circle(_to_map(hpos[hid]), 3.5, Color(0.9, 0.3, 0.25))
	# the party: the leader arrow (NORTH-UP — the map never rotates, the
	# arrow carries the world yaw) + companion dots
	var party: Dictionary = snap.get("party", {})
	var leader_id := String(feed.get("leader_id", ""))
	for pid in party:
		var pp: Vector3 = party[pid]
		if String(pid) == leader_id:
			draw_arrow(_to_map(pp), float(feed.get("leader_yaw", 0.0)))
		else:
			draw_circle(_to_map(pp), 3.0, Color(0.35, 0.75, 1.0))
	# the N marker (north-up's promise, explicit)
	font.draw_string(get_canvas_item(), pos + Vector2(PANEL.x * 0.5 - 3, PAD + 42),
		"N", HORIZONTAL_ALIGNMENT_CENTER, -1, 11, Color(0.7, 0.72, 0.78))

func draw_arrow(at: Vector2, yaw: float) -> void:
	# the player arrow, north-up: yaw is the world facing; screen-up is
	# world -z, so the arrow points up at yaw 0
	var dir := Vector2(sin(yaw), cos(yaw))
	var tip := at - Vector2(dir.x, -dir.y) * 7.0
	var left := at + Vector2(dir.y, -dir.x) * 4.0 + Vector2(dir.x, -dir.y) * 3.0
	var right := at - Vector2(dir.y, -dir.x) * 4.0 + Vector2(dir.x, -dir.y) * 3.0
	draw_colored_polygon(PackedVector2Array([tip, left, right]),
		Color(0.35, 0.9, 1.0))

func _process(_delta: float) -> void:
	queue_redraw()
