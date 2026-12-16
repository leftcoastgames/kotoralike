# data_db.gd — the content id resolver (Ch1 §9; D-134 ids are public API)
# Loads content/core .tres resources at boot. Id fidelity is absolute; an
# unresolved id is a refused reason code (UNRESOLVED_ID), never a crash.
# Phase 1 loads abilities/items/creatures; trees/dialogues land in later phases.
extends Node

var _entries: Dictionary = {}

func _ready() -> void:
    _load_dir("res://content/core/abilities")
    _load_dir("res://content/core/items")
    _load_dir("res://content/core/creatures")
    # Phase 9 (Ch3 §6): trees load + register in TreeData's static registry
    # (crossover gates + topology lint consume it)
    _load_dir("res://content/core/trees")
    for id in _entries:
        if _entries[id] is TreeData:
            TreeData.register(_entries[id])
    print("DataDB: %d entries" % _entries.size())

func _load_dir(path: String) -> void:
    var dir := DirAccess.open(path)
    if dir == null:
        push_warning("DataDB: missing content dir %s" % path)
        return
    for f in dir.get_files():
        if f.ends_with(".tres"):
            var r: Resource = load(path + "/" + f)
            if r == null:
                push_error("DataDB: failed to load %s/%s" % [path, f])
                continue
            _entries[String(r.id)] = r

func register_dictionary(entries: Dictionary) -> void:
    # Phase 3: content authored as GDScript dictionaries (item_content,
    # interaction_content) registers alongside .tres resources — the
    # services' _data_of() adapts both shapes to one data surface.
    for id in entries:
        if _entries.has(String(id)):
            continue          # .tres wins on collision (id fidelity)
        var e: Dictionary = entries[String(id)] if entries[String(id)] is Dictionary else {}
        _entries[String(id)] = e

func resolve(id: StringName) -> Variant:
    if id == StringName(""):
        return null
    if not _entries.has(String(id)):
        push_error("UNRESOLVED_ID: %s" % id)
        return null
    return _entries[String(id)]

func has(id: StringName) -> bool:
    return _entries.has(String(id))

func ids() -> Array:
    return _entries.keys()
