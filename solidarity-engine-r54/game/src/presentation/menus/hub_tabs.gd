# hub_tabs.gd — the Esc hub's tab content (Ch9 §8): every tab renders from
# its OWNING system's data at open time — tabs hold no shadow state, so a
# tab left open across a save/load shows the new truth (AC-9.8).
#
# This is the headless contract layer: `render(tab) -> lines` returns the
# exact text the widget draws (esc_hub passes these to draw_string). The
# Journal renders QUEST STATES from the journal_updated projection, never
# raw ChoiceMemory flags (which stay debug); Characters/Abilities read the
# sim sheets read-only; Map renders map_service's snapshot; Messages
# renders the combat log; Options renders the profile + bindings.
extends RefCounted

var sim = null                    # read-only (AC-9.1: zero writes)
var map_svc = null                # map_service
var profile = null                # settings_profile
var journal = null                # journal_service projection (hud-owned)
var slots_provider: Callable = Callable()  # () -> Array of slot dicts
                                             # (save_service side, D-115)

func _init(p_sim = null, p_map = null, p_profile = null, p_journal = null) -> void:
    sim = p_sim
    map_svc = p_map
    profile = p_profile
    journal = p_journal

func render(tab: String) -> Array:
    # one line per row; the widget wraps/clamps. In combat the hub is
    # browse-only — rendering is identical, mutation is the widget's job
    # to refuse (esc_hub already carries browse_only).
    match tab:
        "Journal":
            return _journal_lines()
        "Characters":
            return _characters_lines()
        "Abilities":
            return _abilities_lines()
        "Map":
            return _map_lines()
        "Messages":
            return _messages_lines()
        "Options":
            return _options_lines()
        "Load":
            return _slot_grid_lines()
        "Equip", "Inventory":
            return _inventory_lines(tab)
        _:
            return ["%s tab" % tab]

# ---- Journal: quest states, never raw flags (AC-9.8) ----------------------------

func _journal_lines() -> Array:
    if journal == null:
        return ["No journal yet."]
    var out: Array = []
    var quests: Dictionary = journal.quest_states()
    var ids: Array = quests.keys()
    ids.sort()
    for q in ids:
        out.append("Quest %s — entry %d" % [String(q), int(quests[q])])
    if out.is_empty():
        out.append("No active quests.")
    return out

# ---- Characters: the D-33 sheet, no respec (D-52) --------------------------------

func _characters_lines() -> Array:
    if sim == null:
        return ["No party."]
    var out: Array = []
    for a in sim.actors:
        if not a.is_party():
            continue
        var stats: Dictionary = a.stats
        var stat_bits: Array = []
        for k in ["PHYSICAL", "SPATIAL", "INTRAPERSONAL", "INTERPERSONAL",
                  "LOGICAL", "NATURAL", "MUSICAL", "LINGUISTIC"]:
            stat_bits.append("%s %d" % [String(k).left(3).to_upper(), int(stats.get(k, 10))])
        out.append("%s — L%d  VP %d/%d  %s" % [String(a.id), int(a.level),
            int(a.vp), int(a.max_vp), " ".join(PackedStringArray(stat_bits))])
        out.append("  (stat points at 4/8/12/16/20 — no respec)")
    return out if not out.is_empty() else ["No party."]

# ---- Abilities: trees + chain inspector + auto-level toggle (D-56 rev 2) ----------

func _abilities_lines() -> Array:
    if sim == null:
        return ["No party."]
    var out: Array = []
    for a in sim.actors:
        if not a.is_party():
            continue
        var learned: Array = []
        for ab in a.learned:
            learned.append(String(ab))
        learned.sort()
        out.append("%s — learned: %s" % [String(a.id),
            ", ".join(PackedStringArray(learned)) if not learned.is_empty() else "(none)"])
        var chain := _chain_of(a)
        if chain != "":
            out.append("  chain: %s" % chain)
        var auto_on: bool = sim.is_auto_level(String(a.id)) if sim.has_method("is_auto_level") else false
        out.append("  auto-level: %s (default OFF — Captain always manual)" %
            ["ON" if auto_on else "OFF"])
    return out

func _chain_of(a) -> String:
    # the D-51 chain inspector: ChainGraph.build derives X->Y edges from
    # arming triggers (miss->reignition and friends); we render the edges
    # among the learned set (read-only — the same API the inspector uses)
    if a.learned.is_empty() or sim == null or sim.db == null:
        return ""
    var graph: Dictionary = ChainGraph.build(a, sim.db)
    var edges: Array = []
    for e in graph.get("edges", []):
        edges.append("%s -> %s" % [String(e.get("from", "")), String(e.get("to", ""))])
    edges.sort()
    return ", ".join(PackedStringArray(edges)) if not edges.is_empty() else "(no edges among learned)"

# ---- Map: the one datasource (D-71) -----------------------------------------------

func _map_lines() -> Array:
    if map_svc == null:
        return ["No map data."]
    var out: Array = []
    for area_id in map_svc.visited_rooms:
        var seen: int = map_svc.visited_rooms[area_id].size()
        var dots: int = map_svc.perceived_hostiles.get(area_id, []).size()
        out.append("%s — %d room(s) visited, %d hostile(s) on radar" %
            [String(area_id), seen, dots])
    if out.is_empty():
        out.append("Nothing explored yet — the fog holds.")
    return out

# ---- Messages: the tick-stamped combat log (Ch2 §12) -------------------------------

func _messages_lines() -> Array:
    if sim == null or sim.combat_log.is_empty():
        return ["The log is quiet."]
    var lines: Array = sim.combat_log
    var tail: Array = lines.slice(maxi(0, lines.size() - 14), lines.size())
    var out: Array = []
    for l in tail:
        out.append("[t%d] %s" % [int(l.get("tick", 0)), String(l.get("line", ""))])
    return out

# ---- Options: the profile fields + bindings (AC-9.9 surface) ------------------------

func _options_lines() -> Array:
    if profile == null:
        return ["No profile."]
    var f: Dictionary = profile.fields
    return [
        "TTS: %s — %s register, rate %.1f" % [
            "on" if bool(f.get("tts_enabled", true)) else "off",
            String(f.get("tts_register", "terse")), float(f.get("tts_rate", 1.0))],
        "Subtitles: size %.0f%%, bg %.0f%%, speaker color %s, auto-advance %s" % [
            float(f.get("subtitle_size", 1.0)) * 100.0,
            float(f.get("subtitle_bg_opacity", 0.7)) * 100.0,
            "on" if bool(f.get("speaker_color", true)) else "off",
            "on" if bool(f.get("dialogue_auto_advance", true)) else "press-to-continue"],
        "Vision: UI scale %.0f%%, high contrast %s, palette %s, reduced flash %s" % [
            float(f.get("ui_scale", 1.0)) * 100.0,
            "on" if bool(f.get("high_contrast", false)) else "off",
            String(f.get("colorblind_palette", "standard")),
            "on" if bool(f.get("reduced_flash", false)) else "off"],
        "Gameplay: difficulty %s, tactical auto-pause %s, command latency %d tick(s)" % [
            String(f.get("difficulty", "standard")),
            "on" if bool(f.get("tactical_autopause", true)) else "off",
            int(f.get("command_latency_ticks", 0))],
        "Keys 1-7: quickbar immediate-invoke · remap in the bindings sub-screen",
    ]

# ---- Load/Save slot grid: D-115 + D-117 integrity ------------------------------------

func _slot_grid_lines() -> Array:
    if slots_provider.is_valid():
        var slots: Array = slots_provider.call()
        if not slots.is_empty():
            var out: Array = []
            for s in slots:
                out.append("Slot %s — %s" % [String(s.get("slot", "?")),
                    String(s.get("badge", "empty"))])
            return out
    return ["10 manual slots + 3-ring autosave — no saves found."]

# ---- Equip/Inventory (read-only listing; mutation is the widget's gated path) --------

func _inventory_lines(tab: String) -> Array:
    if sim == null:
        return ["No party."]
    var out: Array = []
    for a in sim.actors:
        if not a.is_party():
            continue
        if tab == "Equip":
            out.append("%s — weapon %s" % [String(a.id), String(a.weapon_id)])
        else:
            out.append("%s — inventory via the inventory service" % String(a.id))
    return out if not out.is_empty() else ["No party."]
