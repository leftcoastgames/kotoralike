# esc_hub.gd — the Esc hub & pause tree (Ch9 §2/§8; D-69)
# Rectangular hub, tabs, D-pad-first. In combat: BROWSE-ONLY (mutating controls
# disabled at the presentation layer; surfaced, not offered-and-bounced) with
# the R21 amendment: Save visible during TACTICAL PAUSE only (a menu pause is
# not a tactical pause) — otherwise hidden, never a button that can only fail.
# Draws as a full-rect Control (parented under a CanvasLayer by the scene root).
extends Control

const TABS := ["Equip", "Inventory", "Journal", "Map", "Characters", "Abilities", "Messages", "Options"]
const ROOT_ROW := ["Resume", "Save", "Load", "Options", "Quit to Frontend"]

var open: bool = false
var browse_only: bool = false        # in combat (Ch9 §8)
var is_tactical_pause: bool = false  # R21: only this shows Save
var active_tab := 0
var tabs = null                    # hub_tabs (Phase 11) — injected by the host

signal resume_requested
signal save_requested
signal load_requested

func _ready() -> void:
    _fill_viewport()
    mouse_filter = Control.MOUSE_FILTER_IGNORE   # skeleton: no input capture yet

func _fill_viewport() -> void:
    # CanvasLayer children get no anchor layout — size explicitly from the
    # viewport (Ch9 §13's anchor discipline, made concrete)
    var vp := get_viewport()
    if vp != null:
        var vs: Vector2 = vp.get_visible_rect().size
        position = Vector2.ZERO
        size = vs
    else:
        set_anchors_preset(Control.PRESET_FULL_RECT)

func open_hub(in_combat: bool, tactical: bool) -> void:
    open = true
    browse_only = in_combat          # Ch9 §8: every tab renders, mutations disabled
    is_tactical_pause = tactical
    active_tab = 0
    _fill_viewport()      # size resolves even when open precedes tree entry
    visible = true
    queue_redraw()

func close_hub() -> void:
    open = false
    visible = false
    resume_requested.emit()

func _process(_delta: float) -> void:
    if open:
        queue_redraw()

func _notification(what: int) -> void:
    if what == Control.NOTIFICATION_DRAW and open:
        _draw_hub()

func _draw_hub() -> void:
    var font := ThemeDB.fallback_font
    var size_v := Vector2(820, 560)
    var pos := Vector2((get_size().x - size_v.x) * 0.5, (get_size().y - size_v.y) * 0.5)
    draw_rect(Rect2(pos, size_v), Color(0.07, 0.08, 0.11, 0.97))
    draw_rect(Rect2(pos, size_v), Color(0.5, 0.52, 0.6), false, 2.0)
    # tab row
    var x := 12.0
    for i in range(TABS.size()):
        var on := i == active_tab
        draw_string(font, pos + Vector2(x, 24), TABS[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 14,
            Color(0.95, 0.9, 0.6) if on else Color(0.65, 0.68, 0.72))
        x += font.get_string_size(TABS[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 22.0
    draw_line(pos + Vector2(12, 34), pos + Vector2(size_v.x - 12, 34), Color(0.4, 0.42, 0.5), 1.0)
    # browse-only banner (surfaced, not offered-and-bounced)
    if browse_only:
        draw_string(font, pos + Vector2(16, 58),
            "IN COMBAT - BROWSE ONLY (mutating controls disabled)",
            HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 0.55, 0.3))
    # root row: Resume always; Save ONLY in tactical pause (R21 amendment)
    var y := pos.y + size_v.y - 30.0
    var rx := pos.x + 16.0
    for item in ROOT_ROW:
        if item == "Save" and not is_tactical_pause:
            continue
        draw_string(font, Vector2(rx, y), item, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.8, 0.85, 0.9))
        rx += font.get_string_size(item, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 34.0
    # tab content (Phase 11): hub_tabs renders from the OWNING system at
    # open time — Journal quests, Characters/Abilities sheets, Map snapshot,
    # Messages log, Options profile, Load slot grid. No shadow state.
    if tabs != null:
        var lines: Array = tabs.render(TABS[active_tab])
        var ly := pos.y + 96.0
        for li in range(mini(lines.size(), 16)):
            draw_string(font, pos + Vector2(24, ly), String(lines[li]),
                HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.72, 0.75, 0.78))
            ly += 19.0
