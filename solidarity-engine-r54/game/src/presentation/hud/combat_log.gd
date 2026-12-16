# combat_log.gd — the Messages feed (Ch9 §8; Ch2 §12)
# Tick-stamped, TLK-shaped lines (Ch2 §11 format). Bottom-left column; the
# Esc hub's Messages tab renders the same datasource (one source, no shadow).
extends Control

var hud: Node = null
var max_lines := 9

func _notification(what: int) -> void:
    if what == NOTIFICATION_DRAW:
        _draw_log()

func _draw_log() -> void:
    if hud == null:
        return
    var font := ThemeDB.fallback_font
    var lines: Array = hud.log_lines
    var start: int = maxi(0, lines.size() - max_lines)
    # E-190: the column sits ABOVE the party bars (bottom-left stack)
    var y := size.y - 236.0 - float(max_lines) * 17.0
    for i in range(start, lines.size()):
        var line: String = String(lines[i])
        var x := 16.0
        font.draw_string(get_canvas_item(), Vector2(x, y + float(i - start + 1) * 17.0),
            line.substr(0, mini(line.length(), 78)), HORIZONTAL_ALIGNMENT_LEFT, -1, 12,
            Color(0.78, 0.82, 0.85, 0.95))

func _process(_delta: float) -> void:
    queue_redraw()
