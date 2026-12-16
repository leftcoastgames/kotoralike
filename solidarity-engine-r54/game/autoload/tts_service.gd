# tts_service.gd — autoload (D-29; Ch10 §12 narration contract, Phase 11 real)
# The TTS floor over DisplayServer.tts — the narration consumer of the event
# stream (D-21): every event is narratable through the D-95 templates in two
# registers (terse/verbose). VO rides the same Voice bus via the one voice
# pipeline (Ch15 §5); TTS length is VO length when TTS is the source.
#
# The transport performs zero sim writes (INV-01), stages nothing, and hears
# exactly what the HUD hears (the same flush). Headless discipline:
# DisplayServer.tts is desktop-only; when the feature is unavailable the
# transport still queues lines (the queue is the test surface — determinism
# does not depend on a speech engine existing).
extends Node

var templates = null          # narration_templates (injected at bind)
var queue: Array = []         # [{text, register, tick}] — the assertion surface
var spoken: Array = []        # lines handed to the platform transport
var settings = null           # settings_profile ref (enable/register/rate)
var _paused: bool = false

func bind(p_templates, p_settings = null) -> void:
    templates = p_templates
    settings = p_settings

func narrate_event(event_name: String, data: Dictionary, tick: int = 0) -> void:
    # The event stream is the TTS script (D-95): one narrated line per event,
    # register from the profile (terse default), suppressed when disabled.
    if templates == null:
        return
    if settings != null and not bool(settings.get_field("tts_enabled", true)):
        return
    var register: String = "terse"
    if settings != null:
        register = String(settings.get_field("tts_register", "terse"))
    var line: String = templates.narrate(event_name, data, register)
    if line == "":
        return               # intentional silence (bookkeeping/visual events)
    speak(line, register, tick)

func speak(text: String, register: String = "terse", tick: int = 0) -> void:
    if text == "":
        return
    queue.append({"text": text, "register": register, "tick": tick})
    _drain()

func _drain() -> void:
    # hand queued lines to the platform transport; queue retention is the
    # deterministic record (the engine may drop, the record may not)
    if _paused:
        return
    while not queue.is_empty():
        var line: Dictionary = queue.pop_front()
        spoken.append(line)
        if ClassDB.class_has_method("DisplayServer", "tts_speak"):
            var rate := 1.0
            if settings != null:
                rate = float(settings.get_field("tts_rate", 1.0))
            DisplayServer.tts_speak(String(line["text"]), "en", rate, 0, false)

func set_paused(p: bool) -> void:
    # the pause tree (D-69): narration holds when the world holds
    _paused = p
    if not p:
        _drain()

func flush_log() -> Array:
    return spoken.duplicate(true)

func reset() -> void:
    queue.clear()
    spoken.clear()
