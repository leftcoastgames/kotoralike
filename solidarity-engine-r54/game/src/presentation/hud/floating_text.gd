# floating_text.gd — damage numbers, tier-colored (Ch2 §9; D-21 palette)
# Floating combat text staged per FB-CBT-06 (impact staging delay): the sim
# resolves at the tick; presentation reveals the number at the staged frame.
# Colorblind-safe: tier chooses VALUE+SHAPE suffix, not color alone.
extends Control

var entries: Array = []     # {text, pos, age, color, tier}
const LIFETIME := 1.4
const RISE := 60.0

func spawn_number(text: String, screen_pos: Vector2, tier: String) -> void:
    # tier palette D-21: distinct lightness + shape marker per tier
    var colors := {"FAIL": Color(0.7, 0.72, 0.75), "SUCCESS": Color(0.95, 0.85, 0.4),
                   "SUCCESS_PLUS": Color(0.4, 0.95, 0.55), "CRITICAL": Color(1.0, 0.5, 0.15)}
    var markers := {"FAIL": "x", "SUCCESS": "", "SUCCESS_PLUS": "+", "CRITICAL": "!!"}
    entries.append({"text": text + String(markers.get(tier, "")),
                    "pos": screen_pos, "age": 0.0,
                    "color": colors.get(tier, Color(1, 1, 1)), "tier": tier})

func _process(delta: float) -> void:
    for e in entries:
        e["age"] = float(e["age"]) + delta
    for i in range(entries.size() - 1, -1, -1):
        if float(entries[i]["age"]) > LIFETIME:
            entries.remove_at(i)
    queue_redraw()

func _notification(what: int) -> void:
    if what == NOTIFICATION_DRAW:
        var font := ThemeDB.fallback_font
        for e in entries:
            var t: float = float(e["age"])
            var alpha: float = clampf(1.0 - t / LIFETIME, 0.0, 1.0)
            var p: Vector2 = e["pos"] + Vector2(0, -RISE * t)
            font.draw_string(get_canvas_item(), p, String(e["text"]),
                HORIZONTAL_ALIGNMENT_CENTER, -1, 18 if String(e["tier"]) == "CRITICAL" else 15,
                Color(e["color"].r, e["color"].g, e["color"].b, alpha))
