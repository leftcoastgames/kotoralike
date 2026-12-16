# intent_bus.gd — INV-01's write side (Ch1 §2)
# Presentation/UI/AI emit intents DOWN through this bus only; device-agnostic
# (keyboard, mouse/pad, touch — all just intent emitters, D-11/D-22; the AI is
# the fifth emitter, Ch4 §5). The sim ingests the drained batch at tick phase 2.
# Closed vocabulary, linted (D-133): action | set_stance | cycle_leader |
# untarget | toggle_stealth | toggle_solo | throw (+ the Chapter 10/5 families
# routed through the world services: interact, use_item, equip, dialog_*...).
extends Node

var pending: Array = []

func emit(intent: Dictionary) -> void:
    pending.append(intent)
    # r51/E-202: PARTY-STATE intents (leader cycle, stance, solo, stealth,
    # untarget) resolve IMMEDIATELY, out-of-tick — they rode the bus to the
    # next tick boundary (up to 3 s) and Tab's switch felt dead. The world
    # scene still drains them at the tick; the immediate call is idempotent
    # (the director's ingest no-ops an unchanged toggle) and event-sourced
    # (the same out-of-tick emit path as a paused order).
    if _immediate_sink.is_valid() and _is_party_state(intent):
        # resolved NOW — take it back out of the pending queue so the next
        # tick's drain never re-ingests it (a double cycle per key press)
        if pending.has(intent):
            pending.erase(intent)
        _immediate_sink.call([intent])

func _is_party_state(intent: Dictionary) -> bool:
    var k := String(intent.get("kind", ""))
    return k == "cycle_leader" or k == "set_stance" or k == "toggle_solo" \
        or k == "toggle_stealth" or k == "untarget"

var _immediate_sink: Callable = Callable()

func set_immediate_sink(cb: Callable) -> void:
    # the composition root installs this at bind (the world scene's
    # paused-ingest entry — the same validation path, no clock)
    _immediate_sink = cb

func drain() -> Array:
    var out := pending
    pending = []
    return out

func clear() -> void:
    pending = []
