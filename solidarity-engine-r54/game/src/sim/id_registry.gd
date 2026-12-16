# id_registry.gd — the save-visible id contract (Ch16 §3, D-134/AC-16.3):
# areas, quests, items, flags, ability and tree keys are STABLE PUBLIC API
# once shipped. This module makes the contract checkable: it enumerates
# every save-visible id from content (single source — the loaders
# themselves), and owns the RENAME MIGRATION CHAIN (D-114): a rename is a
# migration entry mapping old -> new with its own fixture, never a silent
# break. Ids are grouped by namespace; the enumeration is what the
# namespace lint (D-146) and the id-stability test walk.
extends RefCounted

# namespaces of save-visible ids (every one is public API once shipped)
const NAMESPACES := ["area", "quest", "item", "flag", "ability", "tree", "cre"]

# old id -> new id, with the revision that introduced the rename. A save
# carrying an old id resolves through this chain AT LOAD (D-114's
# migration chain, id case); the golden-save fixtures prove each entry.
# EMPTY today — no shipped rename has happened (the rule runs from the
# first shipped byte, D-134) — but the MECHANISM is real and exercised:
# the id-stability test injects a scripted rename and proves a save's old
# id resolves to the live one. The first real rename lands here as a
# fixture-bearing entry, never as a silent break. static var (not const):
# the mechanism test appends + clears — const binding blocks instance
# mutation in 4.7's static context, and a rename chain that cannot be
# exercised is a chain that does not work.
static var RENAMES: Array = []

static func enumerate_ids() -> Dictionary:
    # every save-visible id, FROM THE LOADERS (never a second hand-list —
    # a hand-list drifts; the loaders cannot). This is AC-16.3's
    # enumeration surface. DataDB loads the .tres packs (the autoload in
    # a running game; a test instantiates it via its script); areas come
    # from the deck the world builder consumes.
    var out: Dictionary = {}
    for ns in NAMESPACES:
        out[ns] = []
    var db_ids: Array = _db_ids()
    for id in db_ids:
        var sid := String(id)
        # .tres ids carry their own namespace prefix (item./ability./
        # cre./tree. — D-146's rule); route by prefix, default to ability
        var ns := sid.get_slice(".", 0)
        if NAMESPACES.has(ns):
            _add(out, ns, sid)
        else:
            _add(out, "ability", sid)   # unprefixed db ids are abilities
    # areas: the deck's area table (the world builder's source)
    var deck = load("res://src/data/spire_deck.gd").new()
    for area in deck.AREAS:
        _add(out, "area", String(area.get("id", "")))
    # quests + flags: the journal/choice keys the save carries (D-134's
    # save-visible list) — sourced from the watch/mutation keys content
    # actually sets, never a hand-list
    var quest_keys := {}
    var flag_keys := {}
    _collect_watch_keys("res://src/data", quest_keys, flag_keys)
    for q in quest_keys:
        _add(out, "quest", String(q))
    for f in flag_keys:
        _add(out, "flag", String(f))
    return out

static func _collect_watch_keys(dir_path: String, quests: Dictionary, flags: Dictionary) -> void:
    # walk src/data for journal_set{quest} and choice_flag/flag mutation
    # keys — the save-visible strings the content writes
    var dir := DirAccess.open(dir_path)
    if dir == null:
        return
    dir.list_dir_begin()
    var fname := dir.get_next()
    while fname != "":
        var full := dir_path + "/" + fname
        if dir.current_is_dir() and not fname.begins_with("."):
            _collect_watch_keys(full, quests, flags)
        elif fname.ends_with(".gd"):
            var text := FileAccess.get_file_as_string(full)
            _collect_typed_key(text, "journal_set", "quest", quests, "quest.")
            _collect_typed_key(text, "flag_set", "id", flags, "flag.")
            _collect_typed_key(text, "set_choice", "id", flags, "flag.")
            # r40 (E-163): conversations author in DM syntax now — the
            # do-lines call the adapter positionally; scan that form too
            _collect_dm_choice_keys(text, flags)
        fname = dir.get_next()
    dir.list_dir_end()

static func _collect_dm_choice_keys(text: String, flags: Dictionary) -> void:
    # do set_choice("global", "mutiny.stance", "TOKEN") -> flag.mutiny.stance:
    # the save-visible id is the second positional argument
    var re := RegEx.create_from_string('do set_choice\\s*\\(\\s*"[^"]+"\\s*,\\s*"(?<id>[^"]+)"')
    for m in re.search_all(text):
        if m.names.has("id"):
            var id := String(m.strings[m.names["id"]])
            if id != "":
                flags["flag." + id] = true

static func _collect_typed_key(text: String, marker: String, key: String,
        sink: Dictionary, prefix: String) -> void:
    # find marker occurrences, then the '"key": "value"' pair inside the
    # following window — the VALUE is the save-visible id
    var idx := 0
    while true:
        idx = text.find(marker, idx)
        if idx < 0:
            break
        var window := text.substr(idx, 160)
        var pat := '"%s":' % key
        var at := window.find(pat)
        if at >= 0:
            var rest := window.substr(at + pat.length()).lstrip(" ")
            if rest.begins_with('"'):
                var val := rest.get_slice('"', 1)
                if val != "":
                    sink[prefix + val] = true
        idx += 1

static func _db_ids() -> Array:
    # DataDB in a test has no autoload; read the same dirs it loads
    var ids: Array = []
    for dir_path in ["res://content/core/abilities", "res://content/core/items",
            "res://content/core/creatures", "res://content/core/trees"]:
        var dir := DirAccess.open(dir_path)
        if dir == null:
            continue
        for f in dir.get_files():
            if f.ends_with(".tres"):
                var r: Resource = load(dir_path + "/" + f)
                if r != null and "id" in r:
                    ids.append(String(r.id))
    return ids

static func _add(out: Dictionary, ns: String, id: String) -> void:
    if id != "" and not out[ns].has(id):
        out[ns].append(id)

static func resolve(id: String) -> String:
    # a save's id resolves through the rename chain AT LOAD — old ids map
    # forward, current ids pass through, unknown ids return themselves
    # (the loader's own unknown-id refusal handles those)
    var current := id
    var guard := 0
    while guard < 8:      # chained renames resolve; cycles can't (guarded)
        var stepped := false
        for entry in RENAMES:
            if String(entry["old"]) == current:
                current = String(entry["new"])
                stepped = true
                break
        if not stepped:
            break
        guard += 1
    return current

static func is_save_visible(id: String) -> bool:
    # an id is save-visible if any namespace enumerates it (or a rename
    # maps to something that does)
    var resolved := resolve(id)
    var all: Dictionary = enumerate_ids()
    for ns in NAMESPACES:
        if all[ns].has(resolved) or all[ns].has(id):
            return true
    return false

static func rename_fixture() -> Dictionary:
    # the scripted rename test's data (AC-16.3: the MECHANISM is
    # demonstrated, not claimed): a save carrying an OLD id resolves
    # through the chain to the LIVE one. Uses a live quest id so the
    # fixture proves forward-resolution against real content.
    return {"old": "quest.mutiny_old", "new": "quest.mutiny",
            "save_id": "quest.mutiny_old", "expected": "quest.mutiny"}

static func validate_namespaces() -> Array:
    # D-146: every save-visible id carries its namespace prefix and no id
    # appears in two namespaces (a collision is a silent break waiting to
    # happen). Returns the violation list (empty = clean).
    var violations: Array = []
    var all: Dictionary = enumerate_ids()
    var seen: Dictionary = {}
    # the area namespace ships as "spire." (the world's own prefix — the
    # deck's ids predate the lint and ARE the stable API; the rule is
    # prefix discipline, and spire.* is theirs)
    var ns_prefix := {"area": "spire."}
    for ns in NAMESPACES:
        var prefix: String = String(ns_prefix.get(ns, ns + "."))
        for id in all[ns]:
            var sid := String(id)
            if not sid.begins_with(prefix):
                violations.append({"id": sid, "problem": "missing namespace prefix '%s'" % prefix})
            if seen.has(sid):
                violations.append({"id": sid, "problem": "present in both '%s' and '%s'" % [seen[sid], ns]})
            else:
                seen[sid] = ns
    # renames must resolve to LIVE ids (a rename to a dead id is a broken
    # migration — the fixture would fail closed at load)
    for entry in RENAMES:
        var new_id := String(entry["new"])
        var found := false
        for ns in NAMESPACES:
            if all[ns].has(new_id):
                found = true
                break
        if not found:
            violations.append({"id": new_id, "problem": "rename target is not a live id"})
    return violations
