# event_bus.gd — the one-way valve's read side (Ch1 §2; INV-01)
# The sim's tick events publish here (phase 8 flush): one bus, four consumers —
# HUD feed, audio cue feed, TTS narration, replay log (D-21). Presentation
# observes TYPED PAYLOADS via the signal (plain dictionaries — presentation
# never touches SimEvent objects or src/sim internals). Append-only log keeps
# replay hashes covered (D-97).
extends Node

signal event_published(name: String, data: Dictionary, tick: int, round_idx: int)

var log: Array = []          # append-only {name, data, tick, round} dictionaries

func publish(event_name: String, data: Dictionary, tick: int, round_idx: int) -> void:
    var entry := {"name": event_name, "data": data, "tick": tick, "round": round_idx}
    log.append(entry)
    event_published.emit(event_name, data, tick, round_idx)

func publish_all(events: Array) -> void:
    for e in events:
        publish(String(e.name), e.data, int(e.tick), int(e.round))

func clear() -> void:
    log.clear()
