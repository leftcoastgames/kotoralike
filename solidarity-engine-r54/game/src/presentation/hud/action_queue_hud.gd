# action_queue_hud.gd — the 4-slot queue readout (Ch9 §5; FB-UI-02)
# Above the party bars for the targeted member: 4 slots, the head highlighted,
# armed weaponskills badged, granted sources shown (D-50). Mirrors
# queue_changed events; right-click/hold a slot would emit the cancel intent —
# presentation only asks (cancellation rules are Ch2 §7's).
extends Control

var hud: Node = null
var queue_slots: Array = []      # [{ability, target, granted_by}]
var member_id: String = ""

func set_queue(actor_id: String, slots: Array) -> void:
    member_id = actor_id
    queue_slots = slots

func _notification(what: int) -> void:
    if what == NOTIFICATION_DRAW:
        _draw_queue()

func _draw_queue() -> void:
    if hud == null or member_id == "":
        return
    var font := ThemeDB.fallback_font
    # E-190 (the user's ruling): bottom-centre, ABOVE the quickbar strip —
    # the CONTROLLED member's queue only
    var slot_w := 150.0
    var total := 4.0 * (slot_w + 8.0) - 8.0
    var pos := Vector2((size.x - total) * 0.5, size.y - 176.0)
    for i in range(4):                             # FB-UI-02: 4 slots
        var r := Rect2(pos + Vector2(i * (slot_w + 8.0), 0), Vector2(slot_w, 30))
        var filled: bool = i < queue_slots.size()
        draw_rect(r, Color(0.1, 0.11, 0.14, 0.9) if filled else Color(0.06, 0.07, 0.09, 0.6))
        draw_rect(r, Color(0.75, 0.7, 0.3) if i == 0 and filled else Color(0.4, 0.42, 0.48), false, 1.2)
        if filled:
            var s: Dictionary = queue_slots[i]
            var label := String(s.get("ability", "?")).replace("ability.", "")
            if String(s.get("granted_by", "")) != "":
                label += " [G]"
            font.draw_string(get_canvas_item(), r.position + Vector2(8, 20), label,
                HORIZONTAL_ALIGNMENT_LEFT, -1, 12,
                Color(0.95, 0.92, 0.75) if i == 0 else Color(0.8, 0.82, 0.85))

func _process(_delta: float) -> void:
    queue_redraw()
