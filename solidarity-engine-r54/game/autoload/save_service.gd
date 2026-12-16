# save_service.gd — the dump/restore surface (Ch13 §2-§6)
# Phase 1 implements the payload dump + restore of the party/clock sections and
# the atomic-write discipline; the slot grid/UI legality is Phase 3. The fork
# test (Ch13 §6) is the CI proof this format captures exactly what the sim needs.
extends Node

const FORMAT_VERSION := 2
const PackManifest = preload("res://src/data/pack_manifest.gd")

# D-114's linear chain of pure migrations: v1→v2→…, each old-dict →
# new-dict, each with its own fixture. Applied chain recorded in
# save_loaded{migrations[]}. Newer-than-build refuses NEWER_FORMAT.
const MIGRATIONS := {
    1: "_migrate_v1_to_v2",      # v2: chargen's derived VP preview moves
                                    # from 'vp_preview' to 'derived_vp'
    # (the chain grows: 2: "_migrate_v2_to_v3", ...)
}

func dump_payload(sim: Sim, meta: Dictionary, world = null) -> Dictionary:
    # Ch13 §3: {format_version, encryption, payload_sha256(null at dump),
    # meta, payload}. payload = sim.dump() (clock/party/sheets[+combat]) PLUS
    # the Phase 3 sections when a world_services spine is attached:
    # choice_memory, watches.consumed, inventory, equipment, interaction.
    var payload: Dictionary = sim.dump()
    if world != null:
        payload["world_services"] = world.dump()
    # the PACK STACK (D-114/AC-16.2): saves record every pack id + version
    # they were made with; load refuses missing/older packs BY NAME. The
    # stack rides INSIDE payload (the corpus golden's shape) so the
    # envelope's hash covers it — a save's needs are tamper-evident.
    payload["packs"] = PackManifest.pack_stack_snapshot()
    return {
        "format_version": FORMAT_VERSION,
        "encryption": null,
        "payload_sha256": null,
        "meta": meta,
        "payload": payload,
    }

# ---- save legality (Ch13 §9, root-action-row rules) ---------------------------
# Manual/autosave legality is the SERVICE's call, not the caller's honor:
# in-combat saves refuse IN_COMBAT (outside the tactical-pause exception —
# the R21 resolution: Save legal in Exploration AND tactical pause, and the
# paused fight carries the `combat` section). save_refused is loud.

func check_save_legal(sim: Sim) -> Dictionary:
    # returns {"ok": true} or {"ok": false, "reason": "IN_COMBAT"} — the
    # closed reason vocabulary (D-144; save refusals: CORRUPT/MISSING_PACK/
    # NEWER_FORMAT for LOAD, IN_COMBAT for legality)
    if sim.director.in_combat and not sim.frozen:
        # in a live fight (not tactical pause): refuse — the save would lie
        return {"ok": false, "reason": "IN_COMBAT"}
    return {"ok": true}

func save_to_file_checked(sim: Sim, meta: Dictionary, path: String, world = null) -> Dictionary:
    # the legality-checked surface: refuses BEFORE writing (a refused save
    # leaves no file behind); emits save_refused through the sim's log
    var legal: Dictionary = check_save_legal(sim)
    if not bool(legal["ok"]):
        sim.events_emit("save_refused", {"slot": String(meta.get("slot", "")),
            "reason": String(legal["reason"])})
        return {"ok": false, "reason": String(legal["reason"])}
    var doc := dump_payload(sim, meta, world)
    return _write_doc(doc, path)

func _normalize(v: Variant) -> Variant:
    # JSON round-trip turns int 5 into float 5.0; hashing must compare like
    # with like. Normalize int-valued floats back to int, recursively.
    if v is float and float(v) == floor(float(v)) and absf(float(v)) < 9007199254740992.0:
        return int(v)
    if v is Array:
        var out_a: Array = []
        for x in v:
            out_a.append(_normalize(x))
        return out_a
    if v is Dictionary:
        var out_d: Dictionary = {}
        for k in v:
            out_d[k] = _normalize(v[k])
        return out_d
    return v

func save_to_file(sim: Sim, meta: Dictionary, path: String) -> Dictionary:
    # Atomic (Ch13 §3): serialize -> write .tmp -> rename over target.
    # The hash covers payload ONLY (meta carries timestamps legitimately).
    # (Unchecked surface for harness use; the legality-checked entry point
    # is save_to_file_checked — game code uses that one.)
    var doc := dump_payload(sim, meta)
    return _write_doc(doc, path)

func _write_doc(doc: Dictionary, path: String) -> Dictionary:
    var payload_str := JSON.stringify(_normalize(doc["payload"]), "    ", false)
    doc["payload_sha256"] = _sha256(payload_str)
    var tmp := path + ".tmp"
    var f := FileAccess.open(tmp, FileAccess.WRITE)
    if f == null:
        return {"ok": false, "reason": "CORRUPT"}
    f.store_string(JSON.stringify(doc, "    ", false))
    f.close()
    # atomic rename (Ch13 §3). Phase 7 fix: DirAccess.open(dir).rename()
    # silently FAILS (err 1) for res://../ paths in Godot 4.7.2 — the
    # absolute variant works everywhere; relative-rename left .tmp orphans
    # and reported CORRUPT (the golden fixture regen caught it)
    var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp),
        ProjectSettings.globalize_path(path))
    if err != OK:
        return {"ok": false, "reason": "CORRUPT"}
    return {"ok": true, "doc": doc}

func load_from_file(path: String) -> Dictionary:
    # Refuse loudly on hash mismatch (Ch13 §3): never partially trusted.
    var f := FileAccess.open(path, FileAccess.READ)
    if f == null:
        return {"ok": false, "reason": "CORRUPT"}
    var parsed = JSON.parse_string(f.get_as_text())
    f.close()
    if parsed == null or not (parsed is Dictionary):
        return {"ok": false, "reason": "CORRUPT"}
    var doc: Dictionary = parsed
    if int(doc.get("format_version", 0)) > FORMAT_VERSION:
        return {"ok": false, "reason": "NEWER_FORMAT"}
    var applied: Array = []
    var fv: int = int(doc.get("format_version", 0))
    while fv < FORMAT_VERSION:
        if not MIGRATIONS.has(fv):
            # Chain gap (a BUILD defect hit only by fixtures): the save's
            # format predates a step this build can't apply. D-144's closed
            # enum has no MIGRATION_MISSING code — Phase 7 ruling: the
            # refusal is NEWER_FORMAT-class ("this build cannot load this
            # save") with the chain gap named as DETAIL (recorded in
            # DECISIONS-ENGINE.md as a proposed spec addition).
            return {"ok": false, "reason": "NEWER_FORMAT",
                    "detail": "chain_gap:%d" % fv}
        doc = call(MIGRATIONS[fv], doc)
        fv += 1
        applied.append("%d_to_%d" % [fv - 1, fv])
    if applied.size() > 0:
        doc["format_version"] = FORMAT_VERSION
        # the migrated doc's hash re-derives over the normalized payload
        var migrated_str := JSON.stringify(_normalize(doc["payload"]), "    ", false)
        doc["payload_sha256"] = _sha256(migrated_str)
    doc["_applied_migrations"] = applied
    # the PACK CHECK (D-114, made real): every pack the save names must be
    # present in this build's stack, and no older. Refusals name the pack.
    # The packs section is normalized at read: fv1 saves carry a dict
    # {pack_id: version} (the corpus golden's shape), fv2 an array of
    # {pack_id, version}; anything else is malformed -> CORRUPT (the
    # check never SKIPS an entry it cannot parse — skipping is how a
    # missing pack slips through)
    var payload_dict: Dictionary = doc.get("payload", {}) if doc.get("payload", {}) is Dictionary else {}
    var packs_raw = payload_dict.get("packs", doc.get("packs", []))
    var packs_norm: Array = []
    if packs_raw is Dictionary:
        for k in (packs_raw as Dictionary).keys():
            packs_norm.append({"pack_id": String(k),
                "version": String((packs_raw as Dictionary)[k])})
    elif packs_raw is Array:
        packs_norm = packs_raw
    else:
        return {"ok": false, "reason": "CORRUPT",
                "detail": "packs section is neither dict nor array"}
    var pack_fail: Array = _check_pack_stack(packs_norm)
    if not pack_fail.is_empty():
        return {"ok": false, "reason": String(pack_fail[0]), "detail": String(pack_fail[1])}
    var payload_str := JSON.stringify(_normalize(doc["payload"]), "    ", false)
    if String(doc.get("payload_sha256", "")) != _sha256(payload_str):
        return {"ok": false, "reason": "CORRUPT"}
    return {"ok": true, "doc": doc}

func _check_pack_stack(save_packs: Array) -> Array:
    # returns [] when the stack satisfies, else [reason, detail]. The
    # save's pack list is advisory truth (what the SAVE needs); this
    # build's stack is PackManifest's. Semver-lite: older minor/patch of
    # a NAMED pack is a refusal (the save was made with content this
    # build cannot guarantee); newer is fine (additive).
    var installed: Dictionary = {}
    for p in PackManifest.PACKS:
        installed[String(p["pack_id"])] = String(p["version"])
    for entry in save_packs:
        if not (entry is Dictionary):
            return ["CORRUPT", "packs entry is not an object: %s" % str(entry)]
        var pid := String(entry.get("pack_id", ""))
        var pver := String(entry.get("version", ""))
        if not installed.has(pid):
            return ["MISSING_PACK", "pack '%s' (save needs %s) is not in this build's stack" % [pid, pver]]
        if _version_older(String(installed[pid]), pver):
            # the INSTALLED pack is older than the save's need
            return ["PACK_TOO_OLD", "pack '%s' is %s here; the save needs %s+" % [pid, installed[pid], pver]]
    return []

static func _version_older(a: String, b: String) -> bool:
    # is a older than b? (maj.min.patch, missing parts = 0)
    var pa := a.split(".")
    var pb := b.split(".")
    for i in 3:
        var va := int(pa[i]) if i < pa.size() else 0
        var vb := int(pb[i]) if i < pb.size() else 0
        if va != vb:
            return va < vb
    return false

static func _migrate_v1_to_v2(doc: Dictionary) -> Dictionary:
    # the first real migration: chargen's live preview field renames
    # vp_preview → derived_vp (v2). Pure: old-dict in, new-dict out,
    # never touches the filesystem, re-runnable (idempotent on v2 docs
    # is guarded by the chain's version gate)
    var out: Dictionary = doc.duplicate(true)
    var payload: Dictionary = out.get("payload", {})
    if payload.has("chargen"):
        var ch: Dictionary = payload["chargen"]
        if ch.has("vp_preview") and not ch.has("derived_vp"):
            ch["derived_vp"] = ch["vp_preview"]
            ch.erase("vp_preview")
    return out

func _sha256(s: String) -> String:
    # SHA-256 via HashingContext (streamed) — engine-native, no external dep
    var ctx := HashingContext.new()
    ctx.start(HashingContext.HASH_SHA256)
    ctx.update(s.to_utf8_buffer())
    return ctx.finish().hex_encode()
