# overhead_menu.gd — r53/D-160: the actions menu above the targeted enemy.
# Ch9 §6 / AC-9.6 spec'd this from day one and NOTHING ever shipped it:
# "Overhead target icons — the signature KotOR gesture — hover the
# selected hostile: the icon of the head-of-queue ability floats above
# them with armed/battery state, so the player's next commitment is
# readable in the world, not just in chrome."
# This widget renders it above the SELECTED hostile's capsule: the
# head-of-queue ability (the leader's next commitment), its pre-spend
# odds REQUESTED from Rules (the HUD never computes — AC-9.4 parity),
# and the battery/armed state. Zero authoritative state: everything is
# passed in by the playground each frame.
extends Control

const COL: Color = Color(0.45, 1.0, 0.75)
const WARN: Color = Color(1.0, 0.86, 0.25)

var _sel_id: String = ""
var _actor = null            # SimActor (typed loosely; RefCounted)
var _leader = null
var _head: Dictionary = {}   # the leader's head-of-queue slot
var _cam: Camera3D = null
var _rules: Node = null

func track(sel_id: String, actor, leader, head: Dictionary, cam: Camera3D, rules: Node) -> void:
	_sel_id = sel_id
	_actor = actor
	_leader = leader
	_head = head
	_cam = cam
	_rules = rules
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAW:
		_draw_menu()

func _draw_menu() -> void:
	# only for the SELECTED hostile (Ch9 §6: never for non-targetable
	# actors — downed, corpses — and friendly targeting is the
	# portraits' business, not this)
	if _sel_id == "" or _actor == null or _cam == null:
		return
	if _actor.is_party() or _actor.dead or _actor.downed:
		return
	var cap: Node3D = _actor as Node3D
	# the menu rides the capsule's head: 1.9m over its position
	var top: Vector3 = _actor_position() + Vector3(0, 1.9, 0)
	if _cam.is_position_behind(top):
		return
	var sp: Vector2 = _cam.unproject_position(top)
	# the viewport's size, not this control's (a draw-only widget with no
	# anchors can have a 0x0 rect; its guards would reject everything)
	var vs: Vector2 = (get_viewport().get_visible_rect().size
		if get_viewport() != null else get_size())
	if sp.x < 40.0 or sp.x > vs.x - 40.0 or sp.y < 90.0:
		return
	var font := ThemeDB.fallback_font
	var panel_w: float = 250.0
	var panel_h: float = 64.0
	var px: float = clampf(sp.x - panel_w * 0.5, 12.0, vs.x - panel_w - 12.0)
	var py: float = clampf(sp.y - panel_h - 26.0, 60.0, vs.y - panel_h - 12.0)
	# the panel
	draw_rect(Rect2(Vector2(px, py), Vector2(panel_w, panel_h)), Color(0.07, 0.08, 0.11, 0.92))
	draw_rect(Rect2(Vector2(px, py), Vector2(panel_w, panel_h)), COL, false, 1.2)
	# the stalk down to the target
	var stalk_tip: Vector2 = Vector2(sp.x, sp.y - 18.0)
	draw_line(Vector2(px + panel_w * 0.5, py + panel_h), Vector2(px + panel_w * 0.5, clampf(py + panel_h + 22.0, 0.0, vs.y)), COL * 0.7, 1.5)
	draw_line(Vector2(px + panel_w * 0.5, clampf(py + panel_h + 22.0, 0.0, vs.y)), stalk_tip, COL * 0.7, 1.5)
	# line 1: the hostile's name
	var nm: String = String(_actor.display)
	nm = _tlk(nm)
	font.draw_string(get_canvas_item(), Vector2(px + 10.0, py + 20.0), nm,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.95, 0.92, 0.8))
	# line 2: the head-of-queue ability (the "next commitment") — the
	# leader's queue head aimed at THIS hostile; armed/battery state rides
	# the same line
	var line2: String = ""
	var col2: Color = COL
	if not _head.is_empty() and String(_head.get("target", "")) == _sel_id:
		var abl: String = String(_head.get("ability", ""))
		line2 = "> next: %s" % _ability_label(abl)
		# armed/battery state: the odds line, requested from Rules
		if _rules != null and _leader != null:
			var atk: int = RulesMath.best_of(_leader.stats, [&"PHYSICAL", &"NATURAL"])
			var def: int = RulesMath.best_of(_actor.stats, [&"PHYSICAL", &"SPATIAL"])
			var odds: Dictionary = _rules.odds_for(atk, def, 0)
			var hit: int = int(round((float(odds.get("SUCCESS", 0)) + float(odds.get("SUCCESS_PLUS", 0))) * 100.0))
			line2 += "  |  hit %d%%" % hit
			var crit: int = int(round(float(odds.get("CRITICAL", 0)) * 100.0))
			if crit > 0:
				line2 += "  crit %d%%" % crit
		col2 = WARN if String(_head.get("ability", "")).contains("overload") else COL
	else:
		line2 = "> next: basic_strike"
		if _rules != null and _leader != null:
			var atk: int = RulesMath.best_of(_leader.stats, [&"PHYSICAL", &"NATURAL"])
			var def: int = RulesMath.best_of(_actor.stats, [&"PHYSICAL", &"SPATIAL"])
			var odds: Dictionary = _rules.odds_for(atk, def, 0)
			var hit: int = int(round((float(odds.get("SUCCESS", 0)) + float(odds.get("SUCCESS_PLUS", 0))) * 100.0))
			line2 += "  |  hit %d%%" % hit
	# the battery state row: D-32's telegraph language — enemy battery
	# pips render for ELITES/BOSES ONLY; a non-elite (the boarder raider)
	# shows nothing (the spec's exact rule; hiding is the information)
	if _actor.elite:
		var segs: int = 6
		var seg_w: float = (panel_w - 24.0) / segs
		var battery_y: float = py + panel_h - 12.0
		var battery: int = _actor.battery.dump() if _actor.battery != null else 0
		for i in range(segs):
			var r := Rect2(Vector2(px + 12.0 + i * seg_w, battery_y - 4.0), Vector2(seg_w - 4.0, 6.0))
			draw_rect(r, WARN if i < battery else Color(0.3, 0.32, 0.36))
			draw_rect(r, Color(0.45, 0.46, 0.5), false, 1.0)
	# line 2 renders under the name
	font.draw_string(get_canvas_item(), Vector2(px + 10.0, py + 38.0), line2,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col2)

func _ability_label(abl: String) -> String:
	var raw := abl.replace("ability.", "")
	return raw.replace("_", " ")

func _tlk(k: String) -> String:
	return k.replace("cre.", "").replace("_", " ").capitalize()

func _actor_position() -> Vector3:
	var p = _actor.get("position")
	return p if p is Vector3 else Vector3.ZERO

func _process(_delta: float) -> void:
	queue_redraw()
