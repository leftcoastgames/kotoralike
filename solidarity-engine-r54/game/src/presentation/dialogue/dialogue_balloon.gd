# dialogue_balloon.gd — the KotOR-aesthetic choice list, OURS (D-62; Ch5
# §8; D-03 rev 2: DM's runtime is pull-based, the balloon is custom).
# The contract, whole: numbered full-sentence options (FB-DLG-03 — 1-9,
# D-pad/click navigate, number keys select); gated options render LOCKED
# and DIMMED with the requirement visible ("INTERPERSONAL 16" — D-65
# rev 2's no-dice discipline, the sheet is the whole predictor);
# presence-hidden options simply never appear (Ch5 §9 — hidden, never
# rejected); node pacing is presentation-side (FB-DLG-02: max(reading
# estimate at FB-DLG-04, node delay, FB-DLG-01 floor), auto-advance at
# duration unless the node is # wait, click/confirm always advances
# early; the accessibility setting flips auto-advance to
# press-to-continue globally — D-21).
# Valve discipline: the balloon routes dialog_advance INTENTS through
# the world services and reads the bridge's public surface — it never
# writes the sim (INV-01; the phase-21 suite hash-proves it).
class_name DialogueBalloon
extends Control

const TLKStore := preload("res://src/presentation/tlk_store.gd")

# the KotOR palette (the room panels' established idiom)
const COL_SUBTITLE := Color(0.92, 0.92, 0.95)
const COL_OPTION := Color(0.55, 0.85, 0.65)
const COL_OPTION_LOCKED := Color(0.38, 0.42, 0.38)
const COL_REQUIREMENT := Color(0.85, 0.65, 0.25)
const COL_HINT := Color(0.6, 0.6, 0.66)
const COL_BG := Color(0.08, 0.09, 0.12, 0.92)
const COL_BORDER := Color(0.75, 0.55, 0.2)

var tlk: RefCounted = null          # TLKStore — full-sentence resolution
var ws: RefCounted = null           # the world services (intent routing)
var sim: Variant = null             # read-only: the bridge's public surface

# the rendered state (what _draw paints; what the tests assert)
var subtitle: Dictionary = {}       # {speaker, text}
var options: Array = []             # [{number, text, locked, requirement, index}]
var selected: int = -1              # the D-pad/click highlight
var active: bool = false            # a conversation is showing
var hint: String = ""               # the footer hint (lock/pace state)

# pacing (FB-DLG-02 — presentation-side; the clock never touches this)
var pacing_total: float = 0.0       # seconds for the current line
var pacing_elapsed: float = 0.0
var pacing_wait: bool = false       # # wait: hold until confirm
var auto_advance: bool = true       # D-21's accessibility flip
var on_line_expired: Callable = Callable()   # the room's hook (never the sim's)

func _init(p_tlk: RefCounted = null) -> void:
    tlk = p_tlk if p_tlk != null else TLKStore.new()

# ---- the pull (the bridge's public surface, read-only) -------------------------------

func open(p_ws: RefCounted, p_sim, start_events: Array) -> void:
    # begins a conversation from start_dialogue's events: the subtitle and
    # options render from the bridge's CURRENT state, the pacing rides the
    # line_shown payload (duration already FB-DLG-02's max())
    ws = p_ws
    sim = p_sim
    active = true
    selected = -1
    _pull_state()
    _apply_events(start_events)
    if options.size() > 0:
        selected = 0

func refresh(evs: Array) -> void:
    # mid-conversation re-pull for step-driven rooms: rides the events the
    # bridge just emitted, re-renders the current node's list (the same
    # pull open() makes — for rooms that route the advance themselves)
    _apply_events(evs)
    _pull_state()
    if active and options.size() > 0 and (selected < 0 or selected >= options.size()):
        selected = 0

func _pull_state() -> void:
    # the choice list: visible_options() (presence-hidden already absent),
    # each gated option locked + dimmed with the requirement visible
    subtitle = {}
    options = []
    hint = ""
    if not active or sim == null:
        return
    var bridge: RefCounted = sim.dialogue_bridge()
    if not bridge.active:
        return
    var node: Dictionary = bridge.runtime.current_node()
    var speaker := String(node.get("speaker", ""))
    subtitle = {"speaker": speaker, "text": _resolve(String(node.get("text_key", "")))}
    var visible: Array = bridge.visible_options()
    var number := 1
    for i in range(visible.size()):
        var opt: Dictionary = visible[i]
        var real_index: int = int(opt.get("_index", i))
        var locked: bool = bridge.gate_cache.has(real_index) and not bool(bridge.gate_cache[real_index])
        options.append({
            "number": number,
            "text": _resolve(String(opt.get("text_key", ""))),
            "locked": locked,
            "requirement": String(bridge.gate_display(real_index)) if locked else "",
            "index": real_index,
        })
        number += 1
    if options.is_empty():
        hint = "(end of conversation)"       # the terminal node's confirm
    else:
        hint = "%d-%d select · up/down navigate" % [1, options.size()]

func _apply_events(evs: Array) -> void:
    # rides the event stream the bridge already emitted: the new line
    # (line_shown carries speaker/text_key/duration), the completion
    # (dialog_ended clears), the tag reads come from the bridge's node
    for e in evs:
        if String(e.name) == "line_shown":
            var d: Dictionary = e.data
            subtitle = {"speaker": String(d.get("speaker", "")),
                "text": _resolve(String(d.get("text_key", "")))}
            pacing_total = maxf(float(d.get("duration", 0.0)), 0.0)
            pacing_elapsed = 0.0
            var bridge: RefCounted = sim.dialogue_bridge() if sim != null else null
            var node: Dictionary = bridge.runtime.current_node() if bridge != null else {}
            pacing_wait = bool(node.get("tags", {}).get("wait", false))
        elif String(e.name) == "dialog_ended":
            # reading-first linger: the terminal node's line PLAYS, then
            # the conversation completes (Ch5 §2's order) — the last
            # subtitle stays readable until the room hides the balloon
            active = false
            options = []
            hint = "(end of conversation)"

# ---- the push (intents only — the valve discipline) ------------------------------------

func select(number: int) -> Array:
    # number keys 1-9 (FB-DLG-03): the VISIBLE option's number selects;
    # locked options route anyway — the bridge's pure-threshold rejection
    # (STAT_TOO_LOW) is the answer, the lock stays visible on the list
    if not active:
        return []
    for opt in options:
        if int(opt["number"]) == number:
            selected = int(options.find(opt))
            return _advance(int(opt["index"]))
    return []

func confirm() -> Array:
    # click/confirm: the highlighted option (D-pad's landing), or the
    # terminal node's end-of-conversation confirm (no options)
    if not active:
        return []
    if selected >= 0 and selected < options.size():
        return _advance(int(options[selected]["index"]))
    return _advance(-1)

func move_selection(dir: int) -> int:
    # D-pad up/down navigation across the VISIBLE options (locked ones
    # highlight too — the requirement reads while navigating)
    if options.is_empty():
        return -1
    selected = wrapi(selected + dir, 0, options.size())
    return selected

func _advance(option_index: int) -> Array:
    # THE ONLY WRITE PATH: a dialog_advance intent through the world
    # services — the bridge resolves (validation, mutations, movement);
    # the balloon re-pulls its state from the events that come back
    if ws == null or sim == null:
        return []
    var evs: Array = ws.route(sim, {"kind": "dialog_advance",
        "option_index": option_index})
    _apply_events(evs)
    _pull_state()
    if active and options.size() > 0 and (selected < 0 or selected >= options.size()):
        selected = 0
    return evs

# ---- pacing (FB-DLG-02 — presentation-side) ---------------------------------------------

func tick(dt: float) -> void:
    # the reading meter: auto-advance at duration unless # wait or the
    # accessibility flip (press-to-continue — D-21). The hook fires the
    # ROOM's next beat; nothing here touches the sim.
    if not active:
        return
    pacing_elapsed += dt
    if pacing_expired() and on_line_expired.is_valid():
        on_line_expired.call()

func pacing_expired() -> bool:
    # expired = duration reached AND auto-advance AND not # wait; with
    # press-to-continue the meter fills but never fires
    return auto_advance and not pacing_wait and pacing_total > 0.0 \
        and pacing_elapsed >= pacing_total

func press_to_continue(enabled: bool) -> void:
    # D-21's accessibility setting: flips auto-advance off globally —
    # the line waits for confirm, always
    auto_advance = not enabled

# ---- rendering (the rooms' drawing idiom) ------------------------------------------------

func _notification(what: int) -> void:
    if what == Control.NOTIFICATION_DRAW:
        _draw_balloon()

func _draw_balloon() -> void:
    # the KotOR frame: subtitle bar + the numbered list + the footer hint
    var s := size
    draw_rect(Rect2(Vector2(0, 0), s), COL_BG)
    draw_rect(Rect2(Vector2(0, 0), Vector2(s.x, 2)), COL_BORDER)
    draw_rect(Rect2(Vector2(0, s.y - 2), Vector2(s.x, 2)), COL_BORDER)
    draw_rect(Rect2(Vector2(0, 0), Vector2(2, s.y)), COL_BORDER)
    draw_rect(Rect2(Vector2(s.x - 2, 0), Vector2(2, s.y)), COL_BORDER)
    var font := ThemeDB.fallback_font
    if font == null:
        return
    var y := 30.0
    if not subtitle.is_empty():
        var head := String(subtitle.get("speaker", "")) + ":"
        font.draw_string(get_canvas_item(), Vector2(18, y), head,
            HORIZONTAL_ALIGNMENT_LEFT, s.x - 36, 22, COL_REQUIREMENT)
        y += 34.0
        font.draw_string(get_canvas_item(), Vector2(18, y),
            String(subtitle.get("text", "")), HORIZONTAL_ALIGNMENT_LEFT,
            s.x - 36, 20, COL_SUBTITLE)
        y += 40.0
    for opt in options:
        var col: Color = COL_OPTION_LOCKED if bool(opt["locked"]) else COL_OPTION
        if options.find(opt) == selected:
            col = col.lightened(0.25)       # the highlight band
            draw_rect(Rect2(Vector2(10, y - 20), Vector2(s.x - 20, 28)), Color(1, 1, 1, 0.06))
        font.draw_string(get_canvas_item(), Vector2(18, y),
            "%d.  %s" % [int(opt["number"]), String(opt["text"])],
            HORIZONTAL_ALIGNMENT_LEFT, s.x - 36, 20, col)
        y += 28.0
        if bool(opt["locked"]):
            font.draw_string(get_canvas_item(), Vector2(36, y),
                "[%s]" % String(opt["requirement"]),
                HORIZONTAL_ALIGNMENT_LEFT, s.x - 36, 16, COL_REQUIREMENT)
            y += 22.0
    if hint != "":
        font.draw_string(get_canvas_item(), Vector2(18, s.y - 14), hint,
            HORIZONTAL_ALIGNMENT_LEFT, s.x - 36, 15, COL_HINT)

func _resolve(key: String) -> String:
    # TLK keys render through the store (D-63 — a missing key fails the
    # coverage gate, never renders raw); the key itself is the fallback
    # so the contract stays visible in tests
    if tlk != null and tlk.has(key):
        return String(tlk.resolve(key))
    return key
