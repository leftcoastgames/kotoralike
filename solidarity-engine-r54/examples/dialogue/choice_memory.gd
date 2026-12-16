# choice_memory.gd — autoload seed (this spec: examples/dialogue/choice_memory.gd)
# Game-repo home: autoload/choice_memory.gd; saves dump/restore the whole
# store (Chapter 13). This block is the API contract; the seed file matches it.
# R21 re-derivation: r20 export lacked the file; content is Ch5 §6's block verbatim.
class_name ChoiceMemory
extends Node

var _store := {}        # scope -> { id -> value(CHOICE.* token | bool | int) }
                        # choice enums are declared content: { id -> [options] },
                        # linted closed — an undeclared token fails the build.

func set_choice(scope: StringName, id: StringName, token: StringName) -> void:
    # token must be a declared option of id's enum (content lint); the readable
    # form is CHOICE.<CHOICE>.<OPTION> — e.g. CHOICE.MUTINY.LOYALIST
    _scope(scope)[id] = token
    EventBus.emit(ChoiceFlagSet.new(scope, id, token))  # choice_flag_set{scope,id,value}

func set_flag(scope: StringName, id: StringName, v: bool) -> void:
    _scope(scope)[id] = v
    EventBus.emit(ChoiceFlagSet.new(scope, id, v))      # choice_flag_set{scope,id,value}

func counter(scope: StringName, id: StringName, delta: int) -> int:  # returns new value
    var v: int = get_value(scope, id, 0) + delta
    _scope(scope)[id] = v
    EventBus.emit(ChoiceFlagSet.new(scope, id, v))
    return v

func get_value(scope: StringName, id: StringName, default: Variant = null) -> Variant:
    return _store.get(scope, {}).get(id, default)

func has(scope: StringName, id: StringName) -> bool:
    return _store.get(scope, {}).has(id)

func dump() -> Dictionary:
    return _store.deep_duplicate()

func restore(state: Dictionary) -> void:
    _store = state.duplicate(true)   # idempotent (fresh-spawn vs restore, D-06 era)

func _scope(scope: StringName) -> Dictionary:
    if not _store.has(scope):
        _store[scope] = {}
    return _store[scope]
