# target_frame.gd — top-center frame + pre-commit odds (Ch9 §6; Ch2 §9; D-72)
# Binds to the current selection: name, VP, battery pips FOR ELITES ONLY
# (D-32's telegraph language — non-elite enemy batteries hidden), status, and
# THE ODDS LINE: head-of-queue ability tier chances REQUESTED FROM Rules —
# the HUD never computes them (AC-9.4 parity is against Rules output).
# r52/D-157: also owns the OFF-SCREEN edge marker — an arrow at the viewport
# border pointing toward the selected target with its name (the world
# outline is invisible when the target is off-view; that read as "Q/E did
# nothing" whenever the target idled behind the resting party).
extends Control

var hud: Node = null
var odds_read: Callable = Callable()     # injected: rules.odds_for(assembled)
var target_display: String = ""
var target_max_vp: int = 1
var _last_odds: Dictionary = {}
var _edge_marker_pos: Vector2 = Vector2.ZERO
var target_is_elite: bool = false       # r53/D-161: the frame's elite pips gate
var elite_battery_segments: int = 0

func set_target(display: String, max_vp: int) -> void:
    target_display = display
    target_max_vp = maxi(1, max_vp)

func set_odds_line(ability_display: String, odds: Dictionary) -> void:
    _last_odds = {"ability": ability_display, "odds": odds}

func set_edge_marker(screen_pos_or_zero: Vector2) -> void:
    # the playground recomputes this whenever the selection changes or the
    # camera moves: project the target's capsule; ZERO = on-screen, the
    # world outline carries the reticle and no marker is drawn
    _edge_marker_pos = screen_pos_or_zero

func _notification(what: int) -> void:
    if what == NOTIFICATION_DRAW:
        _draw_frame()

func _draw_frame() -> void:
    if target_display == "":
        return
    var font := ThemeDB.fallback_font
    var size_v := Vector2(360, 64)
    var pos := Vector2((get_size().x - size_v.x) * 0.5, 10.0)
    draw_rect(Rect2(pos, size_v), Color(0.08, 0.09, 0.12, 0.92))
    draw_rect(Rect2(pos, size_v), Color(0.55, 0.58, 0.66), false, 1.5)
    font.draw_string(get_canvas_item(), pos + Vector2(10, 20), target_display,
        HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.9, 0.9, 0.95))
    # VP fraction line
    var shown: float = hud.shown_vp_frac(String(hud.selection)) if hud != null and String(hud.selection) != "" else 1.0
    var vp_rect := Rect2(pos + Vector2(10, 28), Vector2(size_v.x - 24, 10))
    draw_rect(vp_rect, Color(0.18, 0.2, 0.24))
    draw_rect(Rect2(vp_rect.position, Vector2(vp_rect.size.x * shown, vp_rect.size.y)), Color(0.8, 0.35, 0.25))
    draw_rect(vp_rect, Color(0.4, 0.42, 0.48), false, 1.0)
    # r53/D-161: the ELITE battery pips (Ch9 §6 — "enemy battery pips
    # render for elites/bosses only", D-32's telegraph language; nothing
    # ever drew them). Six segments at the frame's right edge, drawn only
    # when the frame says the target is elite.
    if target_is_elite:
        var pip_w: float = 7.0
        for i in range(6):
            var pr := Rect2(pos + Vector2(size_v.x - 10.0 - (6 - i) * (pip_w + 3.0), 14.0),
                Vector2(pip_w, 8.0))
            draw_rect(pr, Color(1.0, 0.86, 0.25) if i < elite_battery_segments
                else Color(0.3, 0.32, 0.36))
            draw_rect(pr, Color(0.45, 0.46, 0.5), false, 1.0)
    # the odds line (D-72): tier chances legible BEFORE commitment
    if not _last_odds.is_empty():
        var o: Dictionary = _last_odds["odds"]
        var txt := "%s  |  hit %d%%  +  %d%%  crit %d%%" % [
            String(_last_odds["ability"]),
            int(round(float(o.get("SUCCESS", 0)) * 100.0 + float(o.get("SUCCESS_PLUS", 0)) * 100.0 + float(o.get("CRITICAL", 0)) * 100.0)),
            int(round(float(o.get("SUCCESS_PLUS", 0)) * 100.0)),
            int(round(float(o.get("CRITICAL", 0)) * 100.0))]
        font.draw_string(get_canvas_item(), pos + Vector2(10, 54), txt,
            HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 0.9, 0.6))
    # r52/D-157: the OFF-SCREEN edge marker — an arrow at the border
    # pointing toward the target, with its name plate beside it
    if _edge_marker_pos != Vector2.ZERO:
        var m := _edge_marker_pos
        var col := Color(0.45, 1.0, 0.75)
        var dir: Vector2 = (m - get_size() * 0.5).normalized()
        var tip: Vector2 = m
        var left: Vector2 = tip - dir * 14.0 + Vector2(-dir.y, dir.x) * 9.0
        var right: Vector2 = tip - dir * 14.0 - Vector2(-dir.y, dir.x) * 9.0
        draw_line(tip, left, col, 3.0)
        draw_line(tip, right, col, 3.0)
        var anchor_x: float = clampf(m.x + (dir.x * 46.0), 12.0, get_size().x - 160.0)
        var anchor_y: float = clampf(m.y + (dir.y * 46.0) + 24.0, 70.0, get_size().y - 40.0)
        draw_rect(Rect2(Vector2(anchor_x, anchor_y - 18.0), Vector2(150.0, 24.0)),
            Color(0.08, 0.09, 0.12, 0.92))
        draw_rect(Rect2(Vector2(anchor_x, anchor_y - 18.0), Vector2(150.0, 24.0)), col, false, 1.0)
        font.draw_string(get_canvas_item(), Vector2(anchor_x + 8.0, anchor_y),
            target_display, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)

func _process(_delta: float) -> void:
    queue_redraw()
