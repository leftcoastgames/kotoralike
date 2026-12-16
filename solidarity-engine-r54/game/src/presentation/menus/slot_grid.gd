# slot_grid.gd — the D-115/D-117 slot grid's data provider: 10 manual slots
# + a 3-ring autosave, per-slot integrity from the load path's own refusals
# (verified / CORRUPT / NEWER_FORMAT / MISSING_PACK / empty), the recovery
# offer (newest READABLE autosave after an unclean exit — offered, never
# auto-loaded), and boot-time .tmp orphan cleanup. No file is ever
# auto-deleted or auto-repaired (D-117).
extends RefCounted

const MANUAL_SLOTS := 10
const AUTOSAVE_RING := 3
const SLOT_DIR := "user://saves/"
const SLOT_BASE := "slot_%02d.json"           # manual 1..10
const AUTO_BASE := "autosave_ring%d.json"     # ring 0=newest, 1, 2=oldest

var save_service = null        # the autoload (load_from_file's refusals)
var _saw_unclean_exit: bool = false

func _init(p_save_service = null) -> void:
    save_service = p_save_service

func slot_path(kind: String, number: int) -> String:
    if kind == "autosave":
        return SLOT_DIR + (AUTO_BASE % number)
    return SLOT_DIR + (SLOT_BASE % number)

func scan() -> Array:
    # The grid renders from META + integrity alone — no shadow state
    # (Ch13 §9). Each row: {slot, kind, badge, meta?}.
    var rows: Array = []
    for i in range(1, MANUAL_SLOTS + 1):
        rows.append(_probe("manual", i))
    for r in range(AUTOSAVE_RING):
        rows.append(_probe("autosave", r))
    return rows

func _probe(kind: String, number: int) -> Dictionary:
    var path := slot_path(kind, number)
    if not FileAccess.file_exists(path):
        return {"slot": _label(kind, number), "kind": kind, "badge": "empty"}
    if save_service == null:
        return {"slot": _label(kind, number), "kind": kind, "badge": "unreadable"}
    var result: Dictionary = save_service.load_from_file(path)
    var badge := "verified" if bool(result.get("ok", false)) else String(result.get("reason", "CORRUPT"))
    var row: Dictionary = {"slot": _label(kind, number), "kind": kind, "badge": badge}
    if result.has("doc"):
        var meta: Dictionary = result["doc"].get("meta", {})
        row["meta"] = {"area": String(meta.get("area", "")),
                       "leader": String(meta.get("leader", "")),
                       "level": int(meta.get("level", 0)),
                       "playtime_s": int(meta.get("playtime_s", 0))}
    return row

func _label(kind: String, number: int) -> String:
    if kind == "autosave":
        return "autosave ring %d" % number
    return "slot %d" % number

# ---- recovery (D-117) --------------------------------------------------------

func mark_unclean_exit() -> void:
    # called at boot when the previous session did not write its clean-exit
    # marker; the offer becomes live
    _saw_unclean_exit = true

func recovery_offer() -> Dictionary:
    # newest READABLE autosave, named with trigger + tick; {} when nothing
    # to offer or the exit was clean. OFFERED — the frontend asks, never
    # auto-loads (AC: "offers, never auto-loads").
    if not _saw_unclean_exit:
        return {}
    for r in range(AUTOSAVE_RING):
        var row := _probe("autosave", r)
        if String(row["badge"]) == "verified":
            return {"slot": row["slot"], "kind": "recovery",
                    "label": "Recovered: %s, tick %d" % [
                        String(row.get("meta", {}).get("area", "area transition")),
                        int(row.get("meta", {}).get("playtime_s", 0))]}
    return {}

func clean_tmp_orphans() -> int:
    # the .tmp an interrupted write leaves behind is cleaned AT BOOT (D-117)
    var dir := DirAccess.open(SLOT_DIR)
    if dir == null:
        return 0
    var cleaned: int = 0
    for fname in dir.get_files():
        if fname.ends_with(".tmp"):
            dir.remove(fname)
            cleaned += 1
    return cleaned
