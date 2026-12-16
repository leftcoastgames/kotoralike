# quickbar_service.gd — the D-68 quickbar: 7 immediate-invoke slots,
# per-character pages, persisted as profile data (Ch13 §10 — the page tuned
# for that fighter loads with that fighter).
#
# AC-9.1 posture: this service holds NO sim state. Pages are a convenience
# mapping (character id -> 7 slots) that touches the sim only at INVOKE
# time, when a slot press emits the same intent a direct click would —
# "immediate" is an input contract, not a resolution path (Ch9 §5): the
# press commits at once, resolution stays valve-disciplined.
extends RefCounted

const SLOTS := 7                      # keys 1–7 (FB-UI-03, FB-INP-06/07)

# character id -> Array[7]; a slot is null or
# {kind: "ability"|"item", id: String, granted_by: String ("" = learned;
# item id when gear-granted — D-75 rev 2 badge source)}
var pages: Dictionary = {}
var active_character: String = ""

signal page_swapped(character_id: String)   # leader_switched parity (D-57)

func _init(seed_pages: Dictionary = {}) -> void:
    pages = seed_pages.duplicate(true)

# ---- page management ----------------------------------------------------------

func ensure_page(character_id: String) -> Array:
    if not pages.has(character_id):
        pages[character_id] = []
        for i in range(SLOTS):
            pages[character_id].append(null)
    return pages[character_id]

func set_active(character_id: String) -> void:
    # leader switch swaps the visible page automatically (Tab parity)
    if active_character != character_id:
        active_character = character_id
        ensure_page(character_id)
        page_swapped.emit(character_id)

func assign(character_id: String, slot: int, entry: Dictionary) -> bool:
    # pick-assign/drag-in: slot bounds enforced; abilities and use-items only
    if slot < 0 or slot >= SLOTS:
        return false
    if not ["ability", "item"].has(String(entry.get("kind", ""))):
        return false
    ensure_page(character_id)[slot] = {"kind": String(entry["kind"]),
        "id": String(entry.get("id", "")),
        "granted_by": String(entry.get("granted_by", ""))}
    return true

func clear_slot(character_id: String, slot: int) -> void:
    if slot < 0 or slot >= SLOTS:
        return
    ensure_page(character_id)[slot] = null

func page_of(character_id: String) -> Array:
    return ensure_page(character_id).duplicate(true)

func active_page() -> Array:
    return page_of(active_character)

# ---- invocation ---------------------------------------------------------------

func invoke(slot: int, actor_id: String, intent_bus, extras: Dictionary = {}) -> Dictionary:
    # A slot press emits the SAME intent a direct click would (AC-9.5's
    # parity clause): {"kind": "action", "actor", "ability"|"item", ...}.
    # r50/E-193: `extras` carries the press context the director's ingest
    # reads (target; ability_data attaches at ingest time from the id) —
    # the emitted intent stays a plain action intent, exactly the direct
    # click's shape.
    # Returns the emitted intent (or {} when the slot is empty/out of
    # bounds — an empty slot commits nothing, emits nothing).
    if slot < 0 or slot >= SLOTS:
        return {}
    var page := ensure_page(active_character)
    var entry = page[slot]        # untyped: a null slot reads as null
    if entry == null or entry.is_empty():
        return {}
    var intent: Dictionary = {"kind": "action", "actor": actor_id,
        "source": "quickbar", "slot": slot}
    if String(entry["kind"]) == "ability":
        intent["ability"] = entry["id"]
    else:
        intent["item"] = entry["id"]
    for k in extras:
        intent[k] = extras[k]
    if intent_bus != null:
        intent_bus.emit(intent)
    return intent

# ---- gear-grant lifecycle (D-75 rev 2) -----------------------------------------

func sync_granted(character_id: String, granted: Array) -> void:
    # granted: [{id, granted_by}] — gear-granted abilities appear/disappear
    # with equip state. A slot holding a granted ability whose grant is gone
    # clears; a newly granted ability is NOT auto-placed (the player curates
    # — D-68's drag-from-Abilities is the one path in).
    var page := ensure_page(character_id)
    var live_ids: Dictionary = {}
    for g in granted:
        live_ids[String(g.get("id", "")) + "@" + String(g.get("granted_by", ""))] = true
    for i in range(SLOTS):
        var entry = page[i]        # untyped: a cleared slot reads as null
        if entry == null or String(entry.get("kind", "")) != "ability":
            continue
        if entry.get("granted_by", "") != "":
            var key := String(entry["id"]) + "@" + String(entry["granted_by"])
            if not live_ids.has(key):
                page[i] = null

# ---- persistence (Ch13 §10 rides the save as per-character data) ----------------

func dump() -> Dictionary:
    return {"pages": pages.duplicate(true), "active_character": active_character}

func restore(state: Dictionary) -> void:
    pages = state.get("pages", {}).duplicate(true)
    # every page normalizes to SLOTS (older/short pages pad with nulls)
    for k in pages:
        while pages[k].size() < SLOTS:
            pages[k].append(null)
        pages[k] = pages[k].slice(0, SLOTS)
    active_character = String(state.get("active_character", ""))
