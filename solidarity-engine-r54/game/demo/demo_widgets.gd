# demo_widgets.gd — the playground's overlay widgets (draw-only, the rooms'
# drawing idiom): the key legend, the event ticker, the interaction prompt,
# the quickbar strip, and the map overlay. Zero sim writes: they read what
# the composition injects (AC-9.1's posture, applied to the demo host).
extends RefCounted


class KeyLegend:
	extends Control
	var lines: Array = []
	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAW:
			var font := ThemeDB.fallback_font
			var w := 430.0
			var h := 30.0 + lines.size() * 21.0
			var pos := Vector2(size.x - w - 16.0, 16.0)
			draw_rect(Rect2(pos, Vector2(w, h)), Color(0.07, 0.08, 0.11, 0.9))
			draw_rect(Rect2(pos, Vector2(w, h)), Color(0.5, 0.52, 0.6), false, 1.5)
			font.draw_string(get_canvas_item(), pos + Vector2(14, 22),
				"SOLIDARITY PLAYGROUND — keys", HORIZONTAL_ALIGNMENT_LEFT, -1, 15,
				Color(0.95, 0.9, 0.6))
			var y := 48.0
			for l in lines:
				font.draw_string(get_canvas_item(), pos + Vector2(14, y),
					String(l), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.82, 0.85, 0.9))
				y += 21.0
	func _process(_d: float) -> void:
		queue_redraw()


class EventTicker:
	extends Control
	var lines: Array = []
	const MAX_LINES := 9
	func push(text: String) -> void:
		lines.append(text)
		if lines.size() > MAX_LINES:
			lines.pop_front()
	func clear_all() -> void:
		lines.clear()
	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAW:
			var font := ThemeDB.fallback_font
			var w := 560.0
			var h := 26.0 + MAX_LINES * 18.0
			var pos := Vector2(size.x - w - 16.0, size.y - h - 16.0)
			draw_rect(Rect2(pos, Vector2(w, h)), Color(0.07, 0.08, 0.11, 0.88))
			draw_rect(Rect2(pos, Vector2(w, h)), Color(0.5, 0.52, 0.6), false, 1.5)
			font.draw_string(get_canvas_item(), pos + Vector2(14, 20),
				"sim events (rejections tell you WHY)", HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
				Color(0.95, 0.9, 0.6))
			var y := 42.0
			for l in lines:
				font.draw_string(get_canvas_item(), pos + Vector2(14, y),
					String(l).substr(0, 86), HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
					Color(0.78, 0.82, 0.86))
				y += 18.0
	func _process(_d: float) -> void:
		queue_redraw()


class PromptRing:
	extends Control
	var prompt := ""
	var requirement := ""
	var visible_flag := false
	func _notification(what: int) -> void:
		if what == Control.NOTIFICATION_DRAW and visible_flag and prompt != "":
			var font := ThemeDB.fallback_font
			var pos := Vector2(size.x * 0.5 - 150.0, size.y - 190.0)
			draw_rect(Rect2(pos, Vector2(300, 42)), Color(0.05, 0.06, 0.09, 0.92))
			draw_rect(Rect2(pos, Vector2(300, 42)), Color(0.35, 1.0, 0.55), false, 1.5)
			font.draw_string(get_canvas_item(), pos + Vector2(12, 27),
				"[R] " + prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.9, 0.95, 0.9))
			if requirement != "":
				font.draw_string(get_canvas_item(), pos + Vector2(310, 27), requirement,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.85, 0.55, 0.3))
	func _process(_d: float) -> void:
		if visible_flag:
			queue_redraw()


class QuickbarStrip:
	extends Control
	var hud: Node = null            # hud_root (reads quickbar pages through it)
	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAW:
			_draw_strip()
	func _draw_strip() -> void:
		if hud == null or hud.quickbar == null:
			return
		var font := ThemeDB.fallback_font
		var page: Array = hud.quickbar.page_of(hud.quickbar.active_character)
		var w := 7.0 * 118.0 + 16.0
		var pos := Vector2((size.x - w) * 0.5, size.y - 64.0)
		draw_rect(Rect2(pos + Vector2(-4, -22), Vector2(w + 8, 30)),
			Color(0.07, 0.08, 0.11, 0.85))
		font.draw_string(get_canvas_item(), pos + Vector2(0, -4),
			String(hud.quickbar.active_character).replace("actor.", "").replace("npc.", ""),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.95, 0.9, 0.6))
		for i in range(7):
			var r := Rect2(pos + Vector2(i * 118.0, 0), Vector2(110, 34))
			draw_rect(r, Color(0.1, 0.11, 0.14, 0.92))
			draw_rect(r, Color(0.4, 0.42, 0.48), false, 1.2)
			var label := "(empty)"
			var col := Color(0.45, 0.47, 0.5)
			if i < page.size() and page[i] != null and not (page[i] as Dictionary).is_empty():
				var e: Dictionary = page[i]
				label = String(e.get("id", "?")).replace("ability.", "").replace("item.", "")
				col = Color(0.95, 0.92, 0.75) if String(e.get("kind", "")) == "ability" \
					else Color(0.65, 0.9, 0.7)
			font.draw_string(get_canvas_item(), r.position + Vector2(8, 14),
				"%d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.85, 0.65, 0.25))
			font.draw_string(get_canvas_item(), r.position + Vector2(8, 28), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
	func _process(_d: float) -> void:
		queue_redraw()


class MapOverlay:
	extends Control
	var visible_flag := false
	var snap: Dictionary = {}          # map_service.snapshot(area, outlines)
	var area_name := ""
	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAW and visible_flag:
			_draw_map()
	func _draw_map() -> void:
		var font := ThemeDB.fallback_font
		var panel := Vector2(520, 520)
		var pos := Vector2((size.x - panel.x) * 0.5, (size.y - panel.y) * 0.5)
		draw_rect(Rect2(pos, panel), Color(0.07, 0.08, 0.11, 0.95))
		draw_rect(Rect2(pos, panel), Color(0.5, 0.52, 0.6), false, 2.0)
		font.draw_string(get_canvas_item(), pos + Vector2(16, 30),
			"MAP — %s  (M closes)" % area_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 16,
			Color(0.95, 0.9, 0.6))
		var rooms: Dictionary = snap.get("rooms", {})
		if rooms.is_empty():
			return
		var lo := Vector2(1e9, 1e9)
		var hi := Vector2(-1e9, -1e9)
		for id in rooms:
			var o: Dictionary = rooms[id]["outline"]
			var c: Vector3 = o["center"]
			var s: Vector3 = o["size"]
			lo = Vector2(minf(lo.x, c.x - s.x * 0.5), minf(lo.y, c.z - s.z * 0.5))
			hi = Vector2(maxf(hi.x, c.x + s.x * 0.5), maxf(hi.y, c.z + s.z * 0.5))
		var pad := 26.0
		var avail := panel - Vector2(pad * 2.0, pad * 2.0 + 40.0)
		var world_v := Vector2(maxf(1.0, hi.x - lo.x), maxf(1.0, hi.y - lo.y))
		var scale: float = minf(avail.x / world_v.x, avail.y / world_v.y)
		var origin := pos + Vector2(pad, pad + 40.0)
		for id in rooms:
			var room: Dictionary = rooms[id]
			var o: Dictionary = room["outline"]
			var c: Vector3 = o["center"]
			var s: Vector3 = o["size"]
			var tl: Vector2 = origin + Vector2(c.x - s.x * 0.5 - lo.x, c.z - s.z * 0.5 - lo.y) * scale
			var br: Vector2 = origin + Vector2(c.x + s.x * 0.5 - lo.x, c.z + s.z * 0.5 - lo.y) * scale
			var r := Rect2(tl, br - tl)
			if bool(room.get("visited", false)):
				draw_rect(r, Color(0.16, 0.19, 0.24, 0.9))
				draw_rect(r, Color(0.55, 0.6, 0.68), false, 1.5)
			else:
				draw_rect(r, Color(0.1, 0.1, 0.13, 0.4))
				draw_rect(r, Color(0.3, 0.32, 0.36), false, 1.0)   # the fog holds
		for aid in snap.get("party", {}):
			var p: Vector3 = snap["party"][aid]
			draw_circle(origin + Vector2(p.x - lo.x, p.z - lo.y) * scale
				+ (avail - world_v * scale) * 0.5, 5.0, Color(0.35, 0.7, 1.0))
		var hostiles: int = snap.get("hostiles", []).size()
		var objects: int = snap.get("discovered", {}).size()
		font.draw_string(get_canvas_item(), pos + Vector2(16, panel.y - 18),
			"%d hostile(s) on radar · %d discovery(ies) · visited-only fog" % [hostiles, objects],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.7, 0.72, 0.76))
	func _process(_d: float) -> void:
		if visible_flag:
			queue_redraw()


class Letterbox:
	extends Control
	# the cinematic bars (Ch5 §10: they ride BOTH edges of a node change)
	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAW and visible:
			var s := size
			var bar := maxf(40.0, s.y * 0.09)
			draw_rect(Rect2(Vector2.ZERO, Vector2(s.x, bar)), Color(0, 0, 0, 1))
			draw_rect(Rect2(Vector2(0, s.y - bar), Vector2(s.x, bar)), Color(0, 0, 0, 1))
	func _process(_d: float) -> void:
		if visible:
			queue_redraw()


class ContainerPanel:
	extends Control
	# r50: the loot panel (Ch9 §9) — container ↔ party columns; every move
	# routes a `transfer` intent through the valve (no UI-path spends).
	# Click an item row to move one across; TAKE ALL empties the container;
	# clicking outside any row closes the panel.
	var container_id := ""
	var pg: Node = null
	const COL_W := 330.0
	const ROW_H := 30.0
	const PANEL := Vector2(780, 470)
	var _container_rows: Array = []   # [{rect, item, count}]
	var _party_rows: Array = []
	var _take_all_rect: Rect2 = Rect2()

	func open(id: String) -> void:
		container_id = id
		visible = true
		queue_redraw()

	func close() -> void:
		container_id = ""
		visible = false

	func is_open() -> bool:
		return visible and container_id != ""

	func _inv():
		return pg.ws.interaction.inventory

	func _process(_d: float) -> void:
		if is_open():
			queue_redraw()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAW and is_open():
			_draw_panel()

	func _row_label(iid: String) -> String:
		return String(iid).replace("item.", "").replace("ability.", "").replace("_", " ")

	func _draw_panel() -> void:
		var inv = _inv()
		if inv == null:
			return
		var pos := Vector2((size.x - PANEL.x) * 0.5, (size.y - PANEL.y) * 0.5)
		draw_rect(Rect2(pos, PANEL), Color(0.06, 0.07, 0.1, 0.97))
		draw_rect(Rect2(pos, PANEL), Color(0.55, 0.58, 0.66), false, 2.0)
		var font := ThemeDB.fallback_font
		font.draw_string(get_canvas_item(), pos + Vector2(20, 34), "CONTAINER",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.95, 0.9, 0.6))
		font.draw_string(get_canvas_item(), pos + Vector2(PANEL.x - COL_W + 4, 34),
			"INVENTORY", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.95, 0.9, 0.6))
		_container_rows.clear()
		_party_rows.clear()
		var records: Dictionary = inv.records_of(container_id)
		var ids := records.keys()
		ids.sort()
		var y := 64.0
		for iid in ids:
			var count: int = int(records[iid].get("count", 0))
			if count <= 0:
				continue
			var r := Rect2(pos + Vector2(16, y), Vector2(COL_W - 24, ROW_H - 4))
			draw_rect(r, Color(0.12, 0.13, 0.17, 0.95))
			font.draw_string(get_canvas_item(), r.position + Vector2(8, 20),
				"%s  ×%d" % [_row_label(iid), count],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.85, 0.87, 0.9))
			_container_rows.append({"rect": r, "item": String(iid), "count": count})
			y += ROW_H
		var ta := Rect2(pos + Vector2(16, y + 8.0), Vector2(140, 34))
		draw_rect(ta, Color(0.16, 0.3, 0.22))
		draw_rect(ta, Color(0.45, 1.0, 0.7), false, 1.5)
		font.draw_string(get_canvas_item(), ta.position + Vector2(12, 22),
			"TAKE ALL", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.8, 1.0, 0.85))
		_take_all_rect = ta
		var precs: Dictionary = inv.records_of("party")
		var pids := precs.keys()
		pids.sort()
		var py := 64.0
		for iid in pids:
			var count: int = int(precs[iid].get("count", 0))
			if count <= 0:
				continue
			var pr := Rect2(pos + Vector2(PANEL.x - COL_W - 8, py),
				Vector2(COL_W - 16, ROW_H - 4))
			draw_rect(pr, Color(0.12, 0.13, 0.17, 0.95))
			font.draw_string(get_canvas_item(), pr.position + Vector2(8, 20),
				"%s  ×%d" % [_row_label(iid), count],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.8, 0.9, 0.95))
			_party_rows.append({"rect": pr, "item": String(iid), "count": count})
			py += ROW_H
		font.draw_string(get_canvas_item(), pos + Vector2(20, PANEL.y - 16),
			"click an item to move it across · click outside to close",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.6, 0.62, 0.68))

	func _gui_input(event: InputEvent) -> void:
		if not (event is InputEventMouseButton) or not event.pressed \
				or event.button_index != MOUSE_BUTTON_LEFT:
			return
		var p: Vector2 = event.position
		for r in _container_rows:
			if (r["rect"] as Rect2).has_point(p):
				pg.route_transfer(container_id, "party", r["item"], 1)
				return
		if _take_all_rect.has_point(p):
			for r in _container_rows:
				pg.route_transfer(container_id, "party", r["item"], int(r["count"]))
			return
		for r in _party_rows:
			if (r["rect"] as Rect2).has_point(p):
				pg.route_transfer("party", container_id, r["item"], 1)
				return
		close()   # a click outside every region closes the panel

class PauseBanner:
	# r50/E-197: the "ENEMY SPOTTED — PAUSED" banner (the user's ruling: the
	# auto-pause must ANNOUNCE itself; a silent freeze reads as a hang). Top
	# centre under the target frame while TACTICAL, the reason line rides the
	# sim_state_changed payload's `why`.
	extends Control
	var line1 := "PAUSED"
	var line2 := "SPACE resumes"
	var accent := Color(0.85, 0.55, 0.3)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAW and visible:
			var font := ThemeDB.fallback_font
			var w := maxf(360.0, s(line1) + 40.0)
			var pos := Vector2((size.x - w) * 0.5, 84.0)
			draw_rect(Rect2(pos, Vector2(w, 46)), Color(0.07, 0.08, 0.11, 0.92))
			draw_rect(Rect2(pos, Vector2(w, 46)), accent, false, 1.5)
			font.draw_string(get_canvas_item(), pos + Vector2(14, 19), line1,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.95, 0.9, 0.6))
			font.draw_string(get_canvas_item(), pos + Vector2(14, 38), line2,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.8, 0.82, 0.88))

	func s(text: String) -> float:
		return ThemeDB.fallback_font.get_string_size(text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x

	func _process(_d: float) -> void:
		if visible:
			queue_redraw()
