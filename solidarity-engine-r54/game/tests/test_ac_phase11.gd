# test_ac_phase11.gd — Phase 11: player-facing UI (Ch9/Ch10 §12-13).
# Quickbar D-68 (AC-9.5), map datasource D-71 (AC-9.7), settings profile
# D-96 (AC-9.9), narration D-95 + TTS transport, InputRouter 1-7 unified,
# journal projection (AC-9.8), slot grid D-115/D-117, hub tabs render.
extends GdUnitTestSuite

const _Quickbar: GDScript = preload("res://src/presentation/hud/quickbar_service.gd")
const _MapSvc: GDScript = preload("res://src/presentation/hud/map_service.gd")
const _Profile: GDScript = preload("res://src/presentation/menus/settings_profile.gd")
const _Narration: GDScript = preload("res://src/presentation/hud/narration_templates.gd")
const _Journal: GDScript = preload("res://src/presentation/hud/journal_service.gd")
const _SlotGrid: GDScript = preload("res://src/presentation/menus/slot_grid.gd")
const _HubTabs: GDScript = preload("res://src/presentation/menus/hub_tabs.gd")
const _Focus: GDScript = preload("res://src/presentation/focus_orders.gd")
const _EventCatalog: GDScript = preload("res://src/sim/event_catalog.gd")

# ---- quickbar (AC-9.5) -----------------------------------------------------------

func test_quickbar_seven_slots_per_character_pages() -> void:
    var qb = _Quickbar.new()
    assert_int(qb.SLOTS).is_equal(7)
    assert_bool(qb.assign("captain", 0, {"kind": "ability", "id": "ability.basic_strike"})).is_true()
    assert_bool(qb.assign("witch", 3, {"kind": "item", "id": "item.medpac"})).is_true()
    # pages are per-character: the witch's page does not see the captain's slot
    var cap_page: Array = qb.page_of("captain")
    var witch_page: Array = qb.page_of("witch")
    assert_that(cap_page[0]).is_not_null()
    assert_that(witch_page[0]).is_null()
    assert_that(witch_page[3]).is_not_null()
    # bounds enforced
    assert_bool(qb.assign("captain", 7, {"kind": "ability", "id": "x"})).is_false()
    assert_bool(qb.assign("captain", -1, {"kind": "ability", "id": "x"})).is_false()

func test_quickbar_page_swaps_on_leader_switch() -> void:
    # D-68: leader switch swaps the visible page automatically (D-57 parity)
    var qb = _Quickbar.new()
    qb.assign("captain", 0, {"kind": "ability", "id": "ability.basic_strike"})
    qb.assign("witch", 0, {"kind": "item", "id": "item.medpac"})
    qb.set_active("captain")
    # lambdas capture locals by value in GDScript — a reference type holds
    # the signal's payload across the closure boundary
    var swapped_to: Array = []
    qb.page_swapped.connect(func(cid: String): swapped_to.append(cid))
    qb.set_active("witch")
    assert_array(swapped_to).is_equal(["witch"])
    # the active page IS the witch's now
    var active: Array = qb.active_page()
    assert_that(active[0]).is_not_null()
    assert_str(String(active[0]["id"])).is_equal("item.medpac")

func test_quickbar_invoke_emits_identical_intent() -> void:
    # AC-9.5's parity clause: a slot press emits the SAME intent a direct
    # click would — kind action, actor, ability/item; source carries the
    # origin but the sim-facing shape is identical
    var captured: Array = []
    var bus = RefCounted.new()
    # minimal intent-bus stand-in: the assert is on the emitted dictionary
    var qb = _Quickbar.new()
    qb.assign("captain", 2, {"kind": "ability", "id": "ability.basic_strike"})
    qb.set_active("captain")
    var intent: Dictionary = qb.invoke(2, "actor.player", null)
    assert_str(String(intent.get("kind", ""))).is_equal("action")
    assert_str(String(intent.get("actor", ""))).is_equal("actor.player")
    assert_str(String(intent.get("ability", ""))).is_equal("ability.basic_strike")
    # an empty slot commits nothing
    var empty: Dictionary = qb.invoke(5, "actor.player", null)
    assert_bool(empty.is_empty()).is_true()
    assert_int(captured.size()).is_equal(0)

func test_quickbar_gear_grant_lifecycle() -> void:
    # D-75 rev 2: gear-granted abilities disappear with the equip state
    var qb = _Quickbar.new()
    qb.assign("captain", 0, {"kind": "ability", "id": "ability.sparker_puncture",
        "granted_by": "item.spire_rod"})
    qb.assign("captain", 1, {"kind": "ability", "id": "ability.basic_strike"})
    # the grant goes away -> the slot clears; the learned ability stays
    qb.sync_granted("captain", [])
    var page: Array = qb.page_of("captain")
    assert_that(page[0]).is_null()
    assert_that(page[1]).is_not_null()

func test_quickbar_persist_restore() -> void:
    # pages persist save/restore (Ch13 §10: per-character data)
    var qb = _Quickbar.new()
    qb.assign("captain", 0, {"kind": "ability", "id": "ability.basic_strike"})
    qb.assign("witch", 6, {"kind": "item", "id": "item.frag_grenade"})
    qb.set_active("witch")
    var state: Dictionary = qb.dump()
    var qb2 = _Quickbar.new()
    qb2.restore(state)
    assert_str(qb2.active_character).is_equal("witch")
    assert_str(String(qb2.page_of("captain")[0]["id"])).is_equal("ability.basic_strike")
    assert_str(String(qb2.page_of("witch")[6]["id"])).is_equal("item.frag_grenade")

# ---- map datasource (AC-9.7) --------------------------------------------------------

func test_map_visited_only_fog() -> void:
    # unexplored rooms never render; a room visited appears in BOTH views
    # (one datasource — the property is that the same call serves both)
    var map = _MapSvc.new()
    map.visit_room("spire.bunk_room", "bunk")
    var outlines := {"bunk": {"center": Vector3(0, 0, 0), "size": Vector3(10, 3, 10)},
                     "corridor": {"center": Vector3(0, 0, -8), "size": Vector3(4, 3, 12)}}
    var snap: Dictionary = map.snapshot("spire.bunk_room", outlines)
    assert_bool(snap["rooms"]["bunk"]["visited"]).is_true()
    assert_bool(snap["rooms"]["corridor"]["visited"]).is_false()
    var unvisited: Array = map.unvisited_rooms("spire.bunk_room", outlines)
    assert_array(unvisited).is_equal(["corridor"])
    assert_bool(snap["north_up"]).is_true()

func test_map_hostile_dots_follow_perception() -> void:
    # dots appear/disappear EXACTLY with the phase-3 snapshot (wholesale set)
    var map = _MapSvc.new()
    map.set_perceived("spire.bunk_room", ["raider_1", "raider_2"])
    assert_array(map.snapshot("spire.bunk_room")["hostiles"]).is_equal(["raider_1", "raider_2"])
    # one breaks line of sight -> its dot breaks too
    map.set_perceived("spire.bunk_room", ["raider_1"])
    assert_array(map.snapshot("spire.bunk_room")["hostiles"]).is_equal(["raider_1"])
    # perception never persists across restore (it re-snapshots live)
    map.restore(map.dump())
    assert_array(map.snapshot("spire.bunk_room")["hostiles"]).is_equal([])

func test_map_journal_markers_replace_per_quest() -> void:
    var map = _MapSvc.new()
    map.set_journal_marker("docks", {"quest": "mutiny", "room": "hold", "label_key": "mark_mutiny"})
    map.set_journal_marker("docks", {"quest": "mutiny", "room": "bridge", "label_key": "mark_mutiny"})
    map.set_journal_marker("docks", {"quest": "spire", "room": "docks", "label_key": "mark_spire"})
    var markers: Array = map.snapshot("docks")["markers"]
    assert_int(markers.size()).is_equal(2)     # one per quest — updates replace

# ---- settings profile (AC-9.9) --------------------------------------------------------

func test_profile_fields_validate_and_hot_apply() -> void:
    var prof = _Profile.new()
    # valid set emits
    var changed: Array = []
    prof.field_changed.connect(func(k, v): changed.append(k))
    assert_bool(prof.set_field("ui_scale", 1.25)).is_true()
    assert_bool(prof.set_field("tts_register", "verbose")).is_true()
    assert_bool(prof.set_field("difficulty", "hard")).is_true()
    assert_array(changed).is_equal(["ui_scale", "tts_register", "difficulty"])
    # out-of-range refuses (nothing changes, nothing emits)
    assert_bool(prof.set_field("ui_scale", 2.0)).is_false()
    assert_bool(prof.set_field("ui_scale", 0.5)).is_false()
    assert_bool(prof.set_field("command_latency_ticks", 3)).is_false()
    assert_bool(prof.set_field("difficulty", "nightmare")).is_false()
    assert_bool(prof.set_field("unknown_field", 1)).is_false()
    assert_float(float(prof.get_field("ui_scale"))).is_equal(1.25)
    assert_int(changed.size()).is_equal(3)

func test_profile_persist_restore() -> void:
    var prof = _Profile.new()
    prof.set_field("tts_enabled", false)
    prof.set_field("subtitle_size", 1.2)
    var state: Dictionary = prof.dump()
    assert_int(int(state["schema_version"])).is_equal(1)
    var prof2 = _Profile.new()
    prof2.restore(state)
    assert_bool(bool(prof2.get_field("tts_enabled"))).is_false()
    assert_float(float(prof2.get_field("subtitle_size"))).is_equal(1.2)
    # D-116: a save's profile applies VERBATIM (unknown newer keys drop,
    # older saves keep current values for missing keys)
    prof2.restore({"fields": {"ui_scale": 0.9, "future_field": true}})
    assert_float(float(prof2.get_field("ui_scale"))).is_equal(0.9)
    assert_bool(prof2.get_field("future_field") == null).is_true()

# ---- narration (D-95) + TTS ---------------------------------------------------------

func test_narration_both_registers() -> void:
    var narr = _Narration.new()
    assert_str(narr.narrate("object_unlocked", {}, "terse")).is_equal("Door open.")
    assert_str(narr.narrate("xp_gained", {"actor": "Captain", "amount": 40}, "terse")).is_equal("XP.")
    assert_str(narr.narrate("xp_gained", {"actor": "Captain", "amount": 40}, "verbose")).is_equal("Captain gains 40 experience.")
    # bookkeeping events are intentionally silent
    assert_str(narr.narrate("tick_started", {}, "verbose")).is_equal("")
    # slot substitution never leaks "undefined" (missing params render empty)
    var dmg_line: String = narr.narrate("damage_applied", {}, "verbose")
    assert_bool(dmg_line.contains("undefined")).is_false()

func test_narration_covers_live_catalog() -> void:
    # the AC behind the lint: every catalog event carries both registers
    var narr = _Narration.new()
    var catalog: Array = _EventCatalog.names()
    assert_int(catalog.size()).is_greater_equal(60)
    # the lint is the enforcement; here the same walk as a test
    var missing: Array = []
    for ev in catalog:
        if not narr.covers(String(ev)):
            missing.append(ev)
    assert_array(missing).is_equal([])

func test_tts_transport_queues_and_pauses() -> void:
    # the TTSService autoload: narrated lines land in the spoken record;
    # the pause tree holds narration (D-69); disabled mutes
    var tts: Node = load("res://autoload/tts_service.gd").new()
    var narr = _Narration.new()
    var prof = _Profile.new()
    tts.bind(narr, prof)
    tts.narrate_event("xp_gained", {"actor": "Captain", "amount": 40}, 12)
    tts.narrate_event("combat_started", {"reason": "PERCEPTION"}, 13)
    var log: Array = tts.flush_log()
    assert_int(log.size()).is_equal(2)
    assert_str(String(log[0]["text"])).is_equal("XP.")
    # pause holds, resume drains
    tts.set_paused(true)
    tts.speak("held line", "terse", 14)
    assert_int(tts.flush_log().size()).is_equal(2)
    tts.set_paused(false)
    assert_int(tts.flush_log().size()).is_equal(3)
    # disabled mutes (a profile change is hot-applied — no restart)
    prof.set_field("tts_enabled", false)
    tts.narrate_event("downed", {"actor": "witch"}, 15)
    assert_int(tts.flush_log().size()).is_equal(3)

# ---- InputRouter 1-7 unified -----------------------------------------------------------

func test_input_router_quickbar_unified() -> void:
    # the closed edge-action set: 7 quickbar keys, one semantic; no
    # action_N/item_N split remains
    var router: Node = load("res://autoload/input_router.gd").new()
    var edges: Array = router._edge_actions()
    for i in range(1, 8):
        assert_bool(edges.has("quickbar_%d" % i)).is_true()
    assert_bool(edges.has("action_1")).is_false()
    assert_bool(edges.has("item_4")).is_false()
    # remap: hot-applied, closed set refuses unknown actions
    assert_bool(router.remap("quickbar_1", KEY_F1)).is_true()
    assert_int(router.binding_of("quickbar_1")).is_equal(KEY_F1)
    assert_bool(router.remap("nonexistent_action", KEY_F2)).is_false()

# ---- journal projection (AC-9.8) --------------------------------------------------------

func test_journal_tracks_quest_states() -> void:
    var journal = _Journal.new()
    journal.apply_event("journal_updated", {"quest": "mutiny", "entry": 1}, 10)
    journal.apply_event("journal_updated", {"quest": "mutiny", "entry": 2}, 20)
    journal.apply_event("journal_updated", {"quest": "spire", "entry": 1}, 30)
    var quests: Dictionary = journal.quest_states()
    assert_int(int(quests["mutiny"])).is_equal(2)     # latest entry wins
    assert_int(int(quests["spire"])).is_equal(1)
    # raw ChoiceMemory flags never appear (they stay debug)
    assert_bool(quests.has("mutiny.stance")).is_false()

# ---- slot grid (D-115/D-117) --------------------------------------------------------------

func test_slot_grid_scan_badges() -> void:
    # with no save files: 10 manual + 3 ring rows, all "empty"
    var grid = _SlotGrid.new(null)
    var rows: Array = grid.scan()
    assert_int(rows.size()).is_equal(13)
    assert_str(String(rows[0]["badge"])).is_equal("empty")
    assert_str(String(rows[12]["slot"])).is_equal("autosave ring 2")

func test_slot_grid_recovery_offer_only_after_unclean() -> void:
    var grid = _SlotGrid.new(null)
    assert_bool(grid.recovery_offer().is_empty()).is_true()   # clean exit: nothing
    grid.mark_unclean_exit()
    # no readable autosaves exist -> still nothing offered (never auto-load)
    assert_bool(grid.recovery_offer().is_empty()).is_true()

# ---- hub tabs render (AC-9.8) ----------------------------------------------------------------

func test_hub_tabs_render_from_owning_systems() -> void:
    var map = _MapSvc.new()
    map.visit_room("spire.bunk_room", "bunk")
    var prof = _Profile.new()
    var journal = _Journal.new()
    journal.apply_event("journal_updated", {"quest": "mutiny", "entry": 1}, 5)
    var tabs = _HubTabs.new(null, map, prof, journal)
    # Journal: quest states
    var jlines: Array = tabs.render("Journal")
    assert_bool(String(jlines[0]).contains("mutiny")).is_true()
    assert_bool(String(jlines[0]).contains("entry 1")).is_true()
    # Map: the datasource snapshot
    var mlines: Array = tabs.render("Map")
    assert_bool(String(mlines[0]).contains("spire.bunk_room")).is_true()
    # Options: profile fields render
    var olines: Array = tabs.render("Options")
    assert_int(olines.size()).is_greater_equal(5)
    # Load: the slot grid surface
    var llines: Array = tabs.render("Load")
    assert_bool(String(llines[0]).contains("slot") or String(llines[0]).contains("autosave")).is_true()

# ---- focus orders (D-21) -----------------------------------------------------------------------

func test_focus_orders_walk() -> void:
    # next/prev wrap along the authored order; every required screen exists
    assert_str(_Focus.next_after("quickbar", "quickbar_slot_1")).is_equal("quickbar_slot_2")
    assert_str(_Focus.next_after("quickbar", "quickbar_slot_7")).is_equal("quickbar_slot_1")  # wraps
    assert_str(_Focus.prev_before("quickbar", "quickbar_slot_1")).is_equal("quickbar_slot_7")
    assert_str(_Focus.next_after("esc_hub", "unknown_element")).is_equal("root_resume")       # unknown lands on first
    # no duplicates anywhere (the D-pad walk must never loop short)
    for screen in _Focus.ORDERS:
        var order: Array = _Focus.ORDERS[screen]
        var unique: Dictionary = {}
        for el in order:
            unique[el] = true
        assert_int(unique.size()).is_equal(order.size())
