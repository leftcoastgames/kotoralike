# event_catalog.gd — the live event catalog, derived from src/ emit sites
# (events_emit("name" and SimEvent.new("name"). The ch9_narration_coverage
# lint walks THIS; a new event without narration templates fails the day
# it lands. Derived, not hand-maintained: the catalog can never drift from
# the emitters.
extends RefCounted

static func names() -> Array:
    var found: Dictionary = {}
    var dir_stack: Array = ["res://src"]
    while not dir_stack.is_empty():
        var dir_path: String = dir_stack.pop_back()
        var dir := DirAccess.open(dir_path)
        if dir == null:
            continue
        dir.list_dir_begin()
        var fname := dir.get_next()
        while fname != "":
            var full := dir_path + "/" + fname
            if dir.current_is_dir():
                if not fname.begins_with(".") and fname != ".godot":
                    dir_stack.push_back(full)
            elif fname.ends_with(".gd"):
                if full != "res://src/sim/event_catalog.gd":
                    # the catalog never scans itself (its doc comment's
                    # emit-site examples would become phantom events)
                    _scan_file(full, found)
            fname = dir.get_next()
        dir.list_dir_end()
    var out: Array = found.keys()
    out.sort()
    return out

static func _scan_file(path: String, found: Dictionary) -> void:
    var f := FileAccess.open(path, FileAccess.READ)
    if f == null:
        return
    var text := f.get_as_text()
    f.close()
    var re := RegEx.new()
    re.compile('(?:events_emit|SimEvent\\.new)\\("([a-z_]+)"')
    for m in re.search_all(text):
        found[m.get_string(1)] = true
