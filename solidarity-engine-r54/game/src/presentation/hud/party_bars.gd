# party_bars.gd — the three party bars (Ch9 §4)
# One bar per ACTIVE member (FB-CBT-10): portrait, name, VP bar (single pool,
# D-44), battery as 6 SEGMENTS (D-15 — patterned, not color-only), stance glyph
# (leader shows the leader pip instead — D-57), downed overlay, level-up badge
# (a NUMBER of pending picks, not a dot). Draws from hud_root's projections.
extends Control

var hud: Node = null              # hud_root (injected by the composition)
var portrait_rects: Dictionary = {}   # r54/D-164: {actor_id: Rect2} — the clickable portrait boxes
const BAR_W := 260.0
const BAR_H := 46.0

func _notification(what: int) -> void:
    if what == NOTIFICATION_DRAW:
        _draw_bars()

func _draw_bars() -> void:
    if hud == null:
        return
    var order: Array = []
    for id in hud.projections:
        if hud.projections[id].get("is_leader", false):
            order.push_front(id)
        else:
            order.push_back(id)
    var font := ThemeDB.fallback_font
    # E-190: the stack grows UP from the bottom-left edge (the user's
    # KotOR layout ruling; FB-UI-01/M-04 placement settled)
    var base_y: float = size.y - 16.0
    portrait_rects = {}
    for i in range(order.size()):
        if i >= 3:     # three actives (FB-CBT-10)
            break
        var pos := Vector2(16.0, base_y - float(i + 1) * (BAR_H + 10.0))
        _draw_one_bar(String(order[i]), pos, font)
        # r54/D-164: the portrait hit rects (Ch9 §4 click-to-target) —
        # the playground's click path asks the widget FIRST (the bars
        # are draw-only, MOUSE_FILTER_IGNORE; routing the hit through
        # the world's click pipeline keeps ONE selection authority)
        var pid := String(order[i])
        if pid != String(hud.selection):
            portrait_rects[pid] = Rect2(pos + Vector2(0, 4.0), Vector2(50, BAR_H - 8.0))

func _draw_one_bar(id: String, pos: Vector2, font: Font) -> void:
    var p: Dictionary = hud.projections.get(id, {})
    if p.is_empty():
        return
    var shown: float = hud.shown_vp_frac(id)
    # portrait placeholder (E-190): a framed block with the member's
    # initial — real portraits are Chapter 16 art
    var name_txt := String(p.get("name", id))
    draw_rect(Rect2(pos, Vector2(BAR_W, BAR_H)), Color(0.08, 0.09, 0.12, 0.92))
    draw_rect(Rect2(pos + Vector2(5, 6), Vector2(38, BAR_H - 12)), Color(0.16, 0.18, 0.24))
    draw_rect(Rect2(pos + Vector2(5, 6), Vector2(38, BAR_H - 12)), Color(0.55, 0.58, 0.66), false, 1.2)
    font.draw_string(get_canvas_item(), pos + Vector2(15, 34),
        name_txt.substr(0, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 20,
        Color(0.95, 0.9, 0.6))
    var body := pos + Vector2(50, 0)
    # name
    font.draw_string(get_canvas_item(), body + Vector2(8, 18), name_txt,
        HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.85, 0.87, 0.9))
    # VP bar (single pool) — lerp shown value, event value underneath
    var vp_rect := Rect2(body + Vector2(8, 24), Vector2(BAR_W - 120.0, 12))
    draw_rect(vp_rect, Color(0.18, 0.2, 0.24))
    if shown > 0.0:
        var fill := Rect2(vp_rect.position, Vector2(vp_rect.size.x * shown, vp_rect.size.y))
        draw_rect(fill, Color(0.75, 0.28, 0.3) if not p.get("downed", false) else Color(0.5, 0.5, 0.55))
    draw_rect(vp_rect, Color(0.4, 0.42, 0.48), false, 1.0)
    # battery: 6 segments, patterned (filled = outlined+filled, empty = outline)
    var shown_b: int = hud.shown_battery(id)
    for s in range(6):
        var seg := Rect2(body + Vector2(BAR_W - 120.0 + s * 9.0, 12), Vector2(7, 12))
        if s < shown_b:
            draw_rect(seg, Color(0.95, 0.78, 0.25))
        else:
            draw_rect(seg, Color(0.35, 0.36, 0.4), false, 1.0)
    # stance glyph (companion) or leader pip (leader — D-57)
    if p.get("is_leader", false):
        draw_rect(Rect2(body + Vector2(BAR_W - 120.0, 28), Vector2(54, 10)), Color(0.3, 0.85, 0.5))
    else:
        var stance_names := ["MELEE", "RANGED", "GREN", "SUPP"]
        font.draw_string(get_canvas_item(), body + Vector2(BAR_W - 120.0, 38),
            stance_names[int(p.get("stance", 0))], HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
            Color(0.6, 0.75, 0.85))
    # downed overlay
    if p.get("downed", false):
        draw_rect(Rect2(pos, Vector2(BAR_W, BAR_H)), Color(0.5, 0.05, 0.05, 0.35))
        font.draw_string(get_canvas_item(), pos + Vector2(BAR_W * 0.5 - 36.0, 20), "DOWNED",
            HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.95, 0.4, 0.4))
    # level-up badge: pending picks as a NUMBER (Ch9 §4)
    var picks: int = int(p.get("pending_picks", 0))
    if picks > 0:
        draw_rect(Rect2(pos + Vector2(BAR_W - 16.0, 2), Vector2(14, 14)), Color(0.2, 0.5, 0.95))
        font.draw_string(get_canvas_item(), pos + Vector2(BAR_W - 16.0, 13), str(picks),
            HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1))

func _process(_delta: float) -> void:
    if hud != null:
        queue_redraw()
