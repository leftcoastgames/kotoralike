# choice_memory.gd — autoload (Ch5 §6; D-64/D-30)
# Typed key-value store, two scopes (global/per-NPC), three entry kinds:
# enum choices as readable CHOICE.<CHOICE>.<OPTION> tokens (D-64 rev 3),
# bool flags, int counters. Every write emits choice_flag_set — one event,
# four consumers (HUD toast, TTS, replay, save-diff). Pure data, no scripts
# attach (no VM — D-04): deterministic, serializable, diffable. Saves
# dump/restore the whole store (Ch13).
extends Node

var _store: Dictionary = {}      # scope -> {id -> token|bool|int}
var _enums: Dictionary = {}     # choice id -> [declared option tokens] (content lint surface)
var sim_emit_hook: Callable = Callable()   # Phase 7: the composition wires this — every
                                           # write ALSO journals into the sim event log
                                           # (Ch5 §6: replay is one of the four consumers;
                                           # the write was EventBus-only before)

func declare_enum(id: String, options: Array) -> void:
    # Enum choices declare their option set at authoring (D-64 rev 3) — an
    # undeclared token fails the build, never surprises at runtime.
    _enums[id] = options.duplicate()

func enum_options(id: String) -> Array:
    return _enums.get(id, []).duplicate()

func set_choice(scope: StringName, id: StringName, token: StringName) -> bool:
    # token must be a declared option of id's enum; readable form is
    # CHOICE.<CHOICE>.<OPTION> — e.g. CHOICE.MUTINY.LOYALIST
    var declared: Array = _enums.get(String(id), [])
    if not declared.has(String(token)):
        push_error("undeclared choice token: %s for %s" % [token, id])
        return false
    _scope(scope)[id] = token
    _publish(scope, id, token)
    return true

func set_flag(scope: StringName, id: StringName, v: bool) -> void:
    _scope(scope)[id] = v
    _publish(scope, id, v)

func counter(scope: StringName, id: StringName, delta: int) -> int:
    var v: int = int(get_value(scope, id, 0)) + delta
    _scope(scope)[id] = v
    _publish(scope, id, v)
    return v

func get_value(scope: StringName, id: StringName, default: Variant = null) -> Variant:
    return _store.get(scope, {}).get(id, default)

func has(scope: StringName, id: StringName) -> bool:
    return _store.get(scope, {}).has(id)

func read_token(scope: StringName, id: StringName, token: StringName) -> bool:
    # token equality reads (the §11 downstream pattern: ~ mutiny.stance ==
    # CHOICE.MUTINY.LOYALIST)
    return String(get_value(scope, id, "")) == String(token)

func dump() -> Dictionary:
    return {"store": _store.duplicate(true), "enums": _enums.duplicate(true)}

func restore(state: Dictionary) -> void:
    # idempotent (fresh-spawn vs restore, D-06 era)
    _store = state.get("store", {}).duplicate(true)
    _enums = state.get("enums", {}).duplicate(true)

func _scope(scope: StringName) -> Dictionary:
    if not _store.has(scope):
        _store[scope] = {}
    return _store[scope]

func _publish(scope: StringName, id: StringName, value: Variant) -> void:
    # choice_flag_set{scope,id,value} rides the global EventBus (one write,
    # one event) — and, when the composition attached a sim, into the sim's
    # event log (Phase 7: the replay consumer sees writes; restore-path
    # writes are exempt — they replay what the log already contains)
    EventBus.publish("choice_flag_set",
        {"scope": String(scope), "id": String(id), "value": value}, 0, 0)
    if sim_emit_hook.is_valid():
        sim_emit_hook.call(scope, id, value)
