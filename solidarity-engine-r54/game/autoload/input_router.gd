# input_router.gd — the ~10 ms input loop (Ch1 §3/§4; Ch10 §3; FB-INP)
# Device-agnostic intent emission only: it NEVER touches sim state; it
# publishes intents the sim ingests at tick phase 2 (INV-01). Keyboard-first
# per Ch10's accessibility posture — full keyboard-only playability.
#
# Key map = the bible §6 FB-INP table (KotOR classic preset):
#   W/S forward/back · Z/C strafe (A/D are CAMERA pan — WASD+orbit posture)
#   Space pause · Tab leader cycle · V solo · 1/2/3 actions · 4/5/6/7 items
#   R interact · Q/E hostile target cycle (FB-INP-14) · Esc hub · M map
# Phase 2: actions, selection, pause/hub routing; movement flags feed the
# kinematic layer when it exists (Phase 4 — locomotion is never quantized).
extends Node

signal pause_requested
signal hub_requested
signal map_requested
signal selection_cycle(direction: int)     # +1 next (Q), -1 previous (E)
signal quickbar_slot(index: int)
signal interact_requested
signal solo_requested                      # V (FB-INP-05)
signal stealth_requested                   # G (FB-INP-10, r22)
signal disengage_requested                 # F (FB-INP-18, r22/D-149)
signal flourish_requested                  # X (FB-INP-15, r22)
signal tooltips_requested                  # T (FB-INP-16, r22)
signal quick_save_requested                # F4 (FB-INP-17, r22)
signal quick_load_requested                # F5 (FB-INP-17, r22)

const POLL_INTERVAL := 0.010   # ~10 ms (Ch1 §4)

var _acc: float = 0.0
var _prev: Dictionary = {}      # action -> bool (edge detection)
# read-only context, injected by the composition root (never sim internals)
var leader_id_getter: Callable = Callable()
var target_id_getter: Callable = Callable()

func _ready() -> void:
    _register_actions()

func _register_actions() -> void:
    _map_key("move_forward", KEY_W)
    _map_key("move_back", KEY_S)
    _map_key("strafe_left", KEY_Z)
    _map_key("strafe_right", KEY_C)
    _map_key("camera_left", KEY_A)
    _map_key("camera_right", KEY_D)
    _map_key("pause", KEY_SPACE)
    _map_key("leader_cycle", KEY_TAB)
    _map_key("solo_mode", KEY_V)
    # D-68 (Phase 11 unified): keys 1-7 are ONE semantic — immediate-invoke
    # quickbar slots (FB-INP-06/07). The old action_1-3/item_4-7 split was
    # drift: every slot press emits quickbar_slot(i); the quickbar service
    # decides what the slot holds (ability or use-item).
    for i in range(7):
        _map_key("quickbar_%d" % (i + 1), KEY_1 + i)
    _map_key("interact", KEY_R)
    _map_key("target_next", KEY_Q)
    _map_key("target_prev", KEY_E)
    _map_key("hub", KEY_ESCAPE)
    _map_key("map_toggle", KEY_M)
    # r22's table additions (F-36) — the router's map tracks the bible §6
    # FB-INP table; the presentation hosts subscribe to the signals.
    _map_key("toggle_stealth", KEY_G)      # FB-INP-10
    _map_key("disengage", KEY_F)           # FB-INP-18 (D-149)
    _map_key("flourish", KEY_X)            # FB-INP-15
    _map_key("tooltips", KEY_T)            # FB-INP-16
    _map_key("quick_save", KEY_F4)         # FB-INP-17
    _map_key("quick_load", KEY_F5)         # FB-INP-17


func remap(action: String, key: int) -> bool:
    # AC-9.9: remaps are hot-applied (no restart) — the action's events are
    # replaced wholesale. Unknown actions refuse (the closed map is the
    # lint's surface). The profile persists remaps (D-96); this applies.
    if not InputMap.has_action(action):
        return false
    InputMap.action_erase_events(action)
    var ev := InputEventKey.new()
    ev.physical_keycode = key
    InputMap.action_add_event(action, ev)
    return true

func binding_of(action: String) -> int:
    # the current physical key (the Options tab renders this; the profile
    # serializes it)
    if not InputMap.has_action(action):
        return -1
    for ev in InputMap.action_get_events(action):
        if ev is InputEventKey:
            return int(ev.physical_keycode)
    return -1

func _map_key(action: String, key: int) -> void:
    # r51/E-203: the project's [input] section is now the source of truth
    # for the actions it defines (WASD+arrows with BOTH spellings, the
    # camera pair). A blind map would ERASE the arrow events; only create
    # actions the project didn't author, and always keep the physical
    # letter as a fallback event for hand-authored test calls.
    if InputMap.has_action(action):
        for ev in InputMap.action_get_events(action):
            if ev is InputEventKey and (ev as InputEventKey).physical_keycode == key:
                return   # already bound
        var evk := InputEventKey.new()
        evk.physical_keycode = key
        InputMap.action_add_event(action, evk)
        return
    InputMap.add_action(action)
    var ev := InputEventKey.new()
    ev.physical_keycode = key
    InputMap.action_add_event(action, ev)

func _process(delta: float) -> void:
    _acc += delta
    while _acc >= POLL_INTERVAL:
        _acc -= POLL_INTERVAL
        poll()

func poll() -> void:
    # One input sample. Edge-triggered actions fire once per press; movement
    # is read as continuous flags (a getter for the kinematic layer, Phase 4).
    for action in _edge_actions():
        var pressed: bool = Input.is_action_pressed(action)
        var was: bool = _prev.get(action, false)
        _prev[action] = pressed
        if pressed and not was:
            _on_edge(action)

func _edge_actions() -> Array[String]:
    return ["pause", "leader_cycle", "solo_mode", "interact", "target_next",
            "target_prev", "hub", "map_toggle",
            "quickbar_1", "quickbar_2", "quickbar_3", "quickbar_4",
            "quickbar_5", "quickbar_6", "quickbar_7",
            "toggle_stealth", "disengage", "flourish", "tooltips",
            "quick_save", "quick_load"]

func move_vector() -> Vector2:
    # continuous flags — presentation-local; the kinematic layer (Phase 4)
    # consumes this. The sim never sees movement (locomotion never quantized).
    var v := Vector2.ZERO
    if Input.is_action_pressed("strafe_left"):
        v.x -= 1.0
    if Input.is_action_pressed("strafe_right"):
        v.x += 1.0
    if Input.is_action_pressed("move_forward"):
        v.y -= 1.0
    if Input.is_action_pressed("move_back"):
        v.y += 1.0
    return v

func _on_edge(action: String) -> void:
    match action:
        "pause":
            pause_requested.emit()
        "hub":
            hub_requested.emit()
        "map_toggle":
            map_requested.emit()
        "target_next":
            selection_cycle.emit(1)
        "target_prev":
            selection_cycle.emit(-1)
        "interact":
            interact_requested.emit()
        "solo_mode":
            solo_requested.emit()
        "toggle_stealth":
            stealth_requested.emit()
        "disengage":
            disengage_requested.emit()
        "flourish":
            flourish_requested.emit()
        "tooltips":
            tooltips_requested.emit()
        "quick_save":
            quick_save_requested.emit()
        "quick_load":
            quick_load_requested.emit()
        "leader_cycle":
            IntentBus.emit({"kind": "cycle_leader", "source": "player"})
        "quickbar_1", "quickbar_2", "quickbar_3", "quickbar_4", "quickbar_5", "quickbar_6", "quickbar_7":
            # immediate-invoke: the press commits at once (Ch9 §5's input
            # contract); resolution stays valve-disciplined downstream
            # r51/E-204: substr(-1) is NOT "last char" — it strips the FIRST
            # char ("uickbar_1"), int() -> 0, slot -1: EVERY key press read
            # the null 7th slot and the quickbar never invoked (dead since
            # the D-68 unification). The digit is the trailing char.
            var slot_i: int = int(action.substr(action.length() - 1, 1)) - 1
            quickbar_slot.emit(slot_i)
        _:
            pass
