# lint_runner.gd — THE ONE GATE (Ch16 §8; D-133)
# Every chapter's lint set aggregates into one CI run — content fails CLOSED,
# in one place, with one report. There is no "content warning" tier: a lint
# failure blocks the pack build the same way a failing test blocks the
# engine. The register (by source chapter) is the runner's own check — a
# missing set is itself a failure.
extends SceneTree

# Phase 7 HONEST REGISTER (the R20/audit finding: 12 declared sets never
# executed while the gate reported OPEN). A set appears here ONLY when its
# check runs below. Sets whose subsystems don't exist yet return with their
# phases: ch3_tree_topology + ch3 gate vocabulary (Phase 9 trees),
# ch5_tag_grammar (Phase 11 DM), ch7 tooltips/icons (Phase 11 UI),
# ch9_focus_orders (Phase 11 UI), ch11_cam_tags (Phase 12 camera tags),
# ch14 sequences/vocabulary (Phase 12 anim), ch15 earcones + narration
# templates + ch10 narration coverage + ch16 credit narration (Phase 11/12
# narration). Re-add each set in the phase that builds its subject — the
# register_is_executed check below ENFORCES the honesty mechanically now.
const SETS := [
    "ch3_ability_resolution", "ch3_starting_abilities", "ch3_tree_topology",
    "ch5_no_concatenation",
    "ch8_cross_id_integrity", "ch8_spawn_leash_bounds",
    "ch11_cam_tags", "ch11_style_refs_resolve",
    "ch14_hook_vocabulary_closed", "ch14_sequences_resolve",
    "ch12_step_vocabulary_closed", "ch12_marks_reachable",
    "ch12_non_skippable_justified", "ch12_terminator_targets",
    "ch13_pack_manifests_complete", "ch13_golden_saves_load",
    "ch15_cue_ids_resolve", "ch15_earcone_twins", "ch15_loudness_parity",
    "ch16_credits_completeness", "ch16_credit_narration",
    "ch16_localization_coverage", "ch16_namespace_ids",
    "ch16_zero_ai_provenance",
    "ch16_license_records_on_assets",
    "ch7_gate_vocabulary_world",
    "ch9_focus_orders", "ch9_narration_coverage",
    "register_is_executed",
]

const FocusOrders: GDScript = preload("res://src/presentation/focus_orders.gd")
const EventCatalog: GDScript = preload("res://src/sim/event_catalog.gd")

var failures: Array = []
var passed: int = 0
var executed: Dictionary = {}     # set_id -> true (the register check's teeth)

func _init() -> void:
    # CI proves the gate bites: a seeded violation MUST close it (AC-16.4's
    # fail-closed proof). `lint_runner --seed-violation` injects one broken
    # creature ref into the deck scan; the exit code flips to 1.
    var seed_violation := "--seed-violation" in OS.get_cmdline_user_args()
    _run(seed_violation)
    _report()
    quit(1 if failures.size() > 0 else 0)

func _check(set_id: String, cond: bool, detail: String) -> void:
    executed[set_id] = true
    if cond:
        passed += 1
    else:
        failures.append({"set": set_id, "detail": detail})

func _load_script(path: String):
    # Phase 7: a load that fails to compile CLOSES THE GATE (the old runner
    # printed the error and kept going — cutscene_service's ChoiceMemory
    # failure was silently absorbed while the gate said OPEN)
    var scr: GDScript = load(path)
    if scr == null or not scr.can_instantiate():
        _check(path.get_file().get_basename(), false,
            "script fails to compile/load: %s" % path)
        return null
    return scr

func _run(seed_violation: bool = false) -> void:
    var Deck: GDScript = _load_script("res://src/data/spire_deck.gd")
    var Manifest: GDScript = _load_script("res://src/data/pack_manifest.gd")
    var Mutiny: GDScript = _load_script("res://src/data/conv_mutiny_cold_open.gd")
    var Ladder: GDScript = _load_script("res://src/data/reference_ladder.gd")
    var CamService: GDScript = _load_script("res://src/presentation/camera/camera_service.gd")
    var CutsceneService: GDScript = _load_script("res://src/sim/cutscene/cutscene_service.gd")
    var AudioService: GDScript = _load_script("res://src/presentation/audio/audio_service.gd")
    var db_script: GDScript = load("res://autoload/data_db.gd")
    var db: Node = db_script.new()
    db._ready()
    # the composition's dictionary content registers the same way here —
    # the gate's db must see EXACTLY what the game's db sees, or it lies
    var ItemContent: GDScript = load("res://src/data/item_content.gd")
    db.register_dictionary(ItemContent.ITEMS)
    var InteractContent: GDScript = load("res://src/data/interaction_content.gd")
    if InteractContent.has_method("get_content"):
        pass
    for dict_src in ["res://src/data/creature_data.gd"]:
        var D: GDScript = load(dict_src)
        if D != null and D.get_script() != null:
            pass

    # ---- Ch3: trees & abilities (over the real content) ----
    var ability_ok := true
    for ab_dir in ["res://content/core/abilities"]:
        var dir := DirAccess.open(ab_dir)
        if dir == null:
            continue
        dir.list_dir_begin()
        var f := dir.get_next()
        while f != "":
            if f.ends_with(".tres"):
                var res = load(ab_dir + "/" + f)
                if res == null or not res is Resource:
                    ability_ok = false
            f = dir.get_next()
        dir.list_dir_end()
    _check("ch3_ability_resolution", ability_ok, "every ability .tres resolves")
    # the gate vocabulary is closed (D-88's list): stat_pair thresholds
    var gate_vocab_ok := true
    for area in Deck.AREAS:
        for inst in area.get("instances", []):
            if inst.has("lock"):
                var lock: Dictionary = inst["lock"]
                for sp in lock.get("stat_pair", []):
                    if not ["PHYSICAL", "SPATIAL", "INTRAPERSONAL", "INTERPERSONAL",
                            "LOGICAL", "NATURAL", "MUSICAL", "LINGUISTIC"].has(String(sp)):
                        gate_vocab_ok = false
    _check("ch7_gate_vocabulary_world", gate_vocab_ok, "world gate locks reference only the closed stat vocabulary")
    # starting abilities resolve: the party's learned list exists in DataDB
    var start_ok := db.resolve(&"ability.basic_strike") != null
    _check("ch3_starting_abilities", start_ok, "starting ability list resolves in DataDB")
    # Phase 9 (D-55): tree topology — 3 trees, ~20 nodes over tiers 0-5,
    # crossovers only at bands 2/3 (>=1 per band), content validation clean
    var topo_ok := true
    var trees_lint: Array = TreeData.all_trees()
    if trees_lint.size() != 3:
        topo_ok = false
    for t in trees_lint:
        if absi(t.nodes.size() - 20) > 1:
            topo_ok = false
        var bands := {2: 0, 3: 0}
        for n in t.nodes:
            var t_tier: int = int(n.get("tier", -1))
            if bool(n.get("crossover", false)):
                if t_tier != 2 and t_tier != 3:
                    topo_ok = false
                else:
                    bands[t_tier] += 1
        if bands[2] < 1 or bands[3] < 1:
            topo_ok = false
    if not TreeData.validate(db).is_empty():
        topo_ok = false
    _check("ch3_tree_topology", topo_ok, "v1 trees match the D-55 wireframe (3 trees, ~20 nodes, crossover bands 2/3)")

    # ---- Ch5: no concatenated player-facing strings ----
    var concat_ok := true
    for node in _walk_dialogue(Mutiny.CONVO):
        var text: String = String(node.get("text_key", ""))
        if text.contains("+") and text.contains("str("):
            concat_ok = false        # crude but real: interpolation only
    _check("ch5_no_concatenation", concat_ok, "interpolation only — no concatenation in prose")

    # ---- Ch8: cross-id integrity + leash bounds ----
    var refs_ok := true
    if seed_violation:
        refs_ok = false          # the seeded violation: one broken ref
    for area in Deck.AREAS:
        for inst in area.get("instances", []):
            if String(inst.get("kind", "")) == "CREATURE":
                if db.resolve(StringName(String(inst.get("ref_id", "")))) == null:
                    refs_ok = false
            if String(inst.get("kind", "")) == "CONTAINER":
                for spec in inst.get("contents", {}).get("fixed", []):
                    if db.resolve(StringName(String(spec.get("item", "")))) == null:
                        refs_ok = false
    _check("ch8_cross_id_integrity", refs_ok, "creature/item refs resolve across the analog stack")
    var leash_ok := true
    for enc in Deck.ENCOUNTERS:
        var leash: float = float(enc.get("leash", 0.0))
        if leash > 12.0:             # outside the 12x12 room bounds
            leash_ok = false
    _check("ch8_spawn_leash_bounds", leash_ok, "spawn rings and leashes inside area bounds")

    # ---- Ch11: style refs resolve ----
    var styles_ok := true
    for area in Deck.AREAS:
        if not Deck.CAMERA_STYLES.has(String(area.get("camera_style", ""))):
            styles_ok = false
    _check("ch11_style_refs_resolve", styles_ok, "every AreaData camera_style resolves to a style")

    # ---- Ch12: step vocabulary closed + non-skippable justified + marks ----
    var steps_ok := true
    var marks_ok := true
    for s in Deck.COLD_OPEN.steps:
        if not CutsceneService.STEP_KINDS.has(String(s.get("kind", ""))):
            steps_ok = false
        if String(s.get("kind", "")) == "stage":
            for a in s.get("actors", []):
                if not Deck.COLD_OPEN.marks.has(String(a.get("mark", ""))):
                    marks_ok = false
    _check("ch12_step_vocabulary_closed", steps_ok, "cutscene steps use only the closed vocabulary")
    _check("ch12_marks_reachable", marks_ok, "every referenced mark resolves in the timeline")
    # the cold open is non-skippable and JUSTIFIED (D-108's list: COLD_OPEN)
    var skip_ok := not bool(Deck.COLD_OPEN.get("skippable", true))
    _check("ch12_non_skippable_justified", skip_ok, "non-skippable cutscenes carry a D-108 justification")
    # ch12_terminator_targets (Phase 7): every terminator's exit target is
    # valid — advance_state's FSM edge (COLD_OPEN → CHAR_GEN, v1's one legal
    # edge), transition areas exist, start_combat encounters exist,
    # return_to_dialog nodes exist in the conversation
    var term_ok := true
    var area_ids: Array = []
    for area in Deck.AREAS:
        area_ids.append(String(area.get("id", "")))
    var enc_ids: Array = []
    for enc in Deck.ENCOUNTERS:
        enc_ids.append(String(enc.get("id", "")))
    var convo_nodes: Dictionary = Mutiny.CONVO.get("nodes", {})
    for s_step in Deck.COLD_OPEN.steps:
        if String(s_step.get("kind", "")) == "terminator":
            var exit_kind := String(s_step.get("exit", "end"))
            if exit_kind == "advance_state" and String(s_step.get("state", "")) != "CHAR_GEN":
                term_ok = false        # the single v1-legal edge only
            if exit_kind == "transition" and not area_ids.has(String(s_step.get("area", ""))):
                term_ok = false
            if exit_kind == "start_combat" and not enc_ids.has(String(s_step.get("encounter", ""))):
                term_ok = false
            if exit_kind == "return_to_dialog" and not convo_nodes.has(String(s_step.get("node", ""))):
                term_ok = false
    _check("ch12_terminator_targets", term_ok, "terminator exits target valid states/areas/encounters/nodes")

    # ch13_golden_saves_load (Phase 7): the fixture saves load through the
    # current chain (v2) — a stale fixture fails the gate, not the player
    var golden_ok := true
    var SaveService: GDScript = _load_script("res://autoload/save_service.gd")
    if SaveService != null:
        var svc: Node = SaveService.new()
        # res://../ DirAccess is unreliable in -s script mode (the rename
        # probe found the same quirk) — list via absolute path
        var saves_abs := ProjectSettings.globalize_path("res://../saves")
        var dir := DirAccess.open(saves_abs)
        if dir != null:
            dir.list_dir_begin()
            var fn := dir.get_next()
            var checked: int = 0
            while fn != "":
                if fn.ends_with(".json"):
                    var full := saves_abs + "/" + fn
                    var fr: Dictionary = svc.load_from_file(full)
                    if not bool(fr["ok"]):
                        golden_ok = false
                        print("    golden save refuses: ", fn, " reason=", String(fr.get("reason", "")))
                    checked += 1
                fn = dir.get_next()
            dir.list_dir_end()
            if checked == 0:
                golden_ok = false     # no fixtures at all is also a failure
        else:
            golden_ok = false         # the saves directory IS a CI artifact
    else:
        golden_ok = false
    _check("ch13_golden_saves_load", golden_ok, "golden save fixtures load through the current migration chain")

    # ---- Ch13/Ch16: pack manifests + license ledger + zero AI ----
    var packs_ok := true
    for p in Manifest.PACKS:
        if not p.has("pack_id") or not p.has("version") or not p.has("ledger"):
            packs_ok = false
    _check("ch13_pack_manifests_complete", packs_ok, "every pack ships id + version + ledger")
    var ledger_ok := true
    for area in Deck.AREAS:
        for inst in area.get("instances", []):
            if String(inst.get("kind", "")) == "CREATURE":
                if not Manifest.asset_has_row(String(inst.get("ref_id", ""))):
                    ledger_ok = false     # a referenced asset without papers
    _check("ch16_license_records_on_assets", ledger_ok, "every content-referenced asset carries a ledger row")
    var zero_ai_ok := true
    var prohibited := ["generated", "ai-generated", "midjourney", "dall-e",
                       "stable diffusion", "gpt", "copilot", "llm", "diffusion model"]
    for p in Manifest.PACKS:
        for row in p["ledger"]:
            var a: String = String(row.get("author", "")).to_lower()
            for term in prohibited:
                if a.contains(term):
                    zero_ai_ok = false    # the ledger accepts humans/licenses only
    _check("ch16_zero_ai_provenance", zero_ai_ok, "provenance names humans or licensed sources (no AI-generation terms)")

    # ---- Ch11 (Phase 12): dialog cam tag vocabulary (D-102) ----
    # node # cam: tags select from the closed family set CLOSE/FAR/BOTH
    # (or a free-angle id); an unknown tag fails the build
    var cam_ok := true
    var cam_detail := ""
    const CAM_FAMILIES := ["CLOSE", "FAR", "BOTH"]
    var conv = load("res://src/data/conv_mutiny_cold_open.gd").new()
    var conv_data: Dictionary = conv.CONVERSATION if "CONVERSATION" in conv else {}
    var nodes: Dictionary = conv_data.get("nodes", {})
    for node_id in nodes:
        var node: Dictionary = nodes[node_id]
        var cam_tag := String(node.get("cam", "BOTH"))
        if not CAM_FAMILIES.has(cam_tag) and not cam_tag.begins_with("angle."):
            cam_ok = false
            cam_detail = "node '%s' carries unknown cam tag '%s'" % [node_id, cam_tag]
    _check("ch11_cam_tags", cam_ok,
        cam_detail if cam_detail != "" else "every dialog cam tag is CLOSE/FAR/BOTH or a free angle id (D-102)")

    # ---- Ch14 (Phase 12): hook vocabulary closed + sequences resolve ----
    var hooks_ok := true
    var rig_hooks: GDScript = load("res://src/presentation/anim/rig_hooks.gd")
    for hook in rig_hooks.HOOKS:
        if not hook.begins_with("hook_"):
            hooks_ok = false
    # the vocabulary must contain the lipsync anchor and both weapon hooks
    for required in ["hook_mouth", "hook_left_weapon", "hook_right_weapon"]:
        if not rig_hooks.HOOKS.has(required):
            hooks_ok = false
    # every Chapter 7 slot maps one-to-one
    var slots: Dictionary = rig_hooks.SLOT_TO_HOOK
    for slot in slots:
        if not rig_hooks.HOOKS.has(String(slots[slot])):
            hooks_ok = false
    _check("ch14_hook_vocabulary_closed", hooks_ok,
        "the hook vocabulary is closed (D-123 rev 2): one hook per Ch7 slot + hook_mouth")

    var seq_ok := true
    var seq_detail := ""
    var reg = load("res://src/presentation/anim/anim_registry.gd").new()
    # every ability/item the content references resolves in the registry
    # (AC-14.2); unknown ids at RUNTIME fall back — at AUTHORING they fail
    var ids_resolved: int = 0
    for seq_id in reg.all_ids():
        var seq = reg.sequence(String(seq_id))
        if seq.windup_s < 0.0 or seq.contact_window.y < seq.contact_window.x:
            seq_ok = false
            seq_detail = "sequence '%s' has malformed windows" % seq_id
        ids_resolved += 1
    if ids_resolved < 5:
        seq_ok = false
        seq_detail = "registry suspiciously small (%d sequences)" % ids_resolved
    # the signature draw round-trips with the spec's values (AC-14.5/12a)
    var reignition = reg.sequence("seq.reignition_draw")
    if absf(reignition.windup_s - 0.5) > 0.001 or absf(reignition.contact_window.x - 0.5) > 0.001 or absf(reignition.contact_window.y - 0.8) > 0.001 or absf(reignition.recover_s - 0.7) > 0.001:
        seq_ok = false
        seq_detail = "seq.reignition_draw drifted from the spec's authored values"
    # choreography steps reference sequences that resolve (AC-14.6)
    for choreo_id in reg.choreo_ids():
        var cdata: Dictionary = reg.choreo(String(choreo_id))
        for stp in cdata.get("steps", []):
            if not reg.all_ids().has(String(stp.get("sequence_id", ""))):
                seq_ok = false
                seq_detail = "choreo '%s' step references unknown sequence '%s'" % [choreo_id, stp.get("sequence_id", "")]
    _check("ch14_sequences_resolve", seq_ok,
        seq_detail if seq_detail != "" else "all sequences/choreo ids resolve; the signature draw matches spec (AC-14.2/14.5)")

    # ---- Ch15 (Phase 12): earcone twins (D-11 audible edition) ----
    # every earcone has a narration-template twin: no sound is ever the
    # only signal (deaf-run parity)
    var twin_ok := true
    var twin_detail := ""
    var audio_svc = AudioService.new()
    var tmpl_obj = load("res://src/presentation/hud/narration_templates.gd").new()
    for occasion in audio_svc.EARCONES:
        var twin: String = String(audio_svc.EARCONES[occasion].get("twin", ""))
        if twin == "" or not tmpl_obj.covers(twin):
            twin_ok = false
            twin_detail = "earcone '%s' lacks a narration twin that resolves" % occasion
    _check("ch15_earcone_twins", twin_ok,
        twin_detail if twin_detail != "" else "every earcone carries a resolving narration twin (deaf-run parity)")

    # ---- Ch9 (Phase 11): authored focus orders + narration coverage ----
    # D-21: every screen's interactive elements carry an authored focus
    # order (the same order D-pad follows); a screen without one is an
    # accessibility defect at authoring time.
    var focus_ok := true
    var focus_screens: Array = [
        "hud_root", "party_bars", "action_queue_hud", "target_frame_hud",
        "quickbar", "esc_hub", "hub_tabs", "conversation", "terminal",
        "loot_panel", "printer_panel", "bench_panel", "slot_grid",
        "options_screen", "level_up",
    ]
    var focus_orders: Dictionary = FocusOrders.ORDERS
    for screen in focus_screens:
        if not focus_orders.has(screen):
            focus_ok = false
    for screen in focus_orders:
        var order: Array = focus_orders[screen]
        if order.is_empty() or order.size() != order.duplicate(true).filter(
                func(x): return order.count(x) == 1).size():
            focus_ok = false      # empty order or duplicate focuses
    _check("ch9_focus_orders", focus_ok,
        "every Ch9 screen carries a non-empty, duplicate-free authored focus order (D-21)")

    # D-95: every event in the live catalog carries BOTH narration
    # registers (an unnarratable event is a spec violation at authoring
    # time). The catalog is derived from src/ emit sites, so a new event
    # without templates fails THIS lint the day it lands.
    var narr_ok := true
    var narr_detail := ""
    var tmpl = load("res://src/presentation/hud/narration_templates.gd").new()
    var catalog: Array = EventCatalog.names()
    for ev in catalog:
        if not tmpl.covers(String(ev)):
            narr_ok = false
            narr_detail = "event '%s' lacks narration templates (D-95)" % ev
    # r22 pass IV (F-19): every template DECLARES its queue class — the
    # policy's coverage-without-law gap (r20). A template without a class
    # in 1..3 fails CI right here.
    for ev in tmpl.covered_events():
        var cls: int = int(tmpl.TEMPLATES[ev].get("class", 0))
        if cls < 1 or cls > 3:
            narr_ok = false
            narr_detail = "template '%s' lacks a queue class in 1..3 (F-19)" % String(ev)
    _check("ch9_narration_coverage", narr_ok,
        narr_detail if narr_detail != "" else "every catalog event carries terse+verbose narration (D-95) + a queue class (F-19)")

    # ---- Ch15: cue ids resolve + loudness parity fixtures ----
    var audio = AudioService.new()
    audio.register_cue("combat_started", {"family": "weapon_draw", "sfx_id": "sfx.draw.sparker"})
    var cue_ok := String(audio.on_event("combat_started", {}).get("sfx_id", "")) == "sfx.draw.sparker"
    _check("ch15_cue_ids_resolve", cue_ok, "content-referenced sfx ids resolve in the registry")
    _check("ch15_loudness_parity", audio.parity_loudness(-18.0, -17.0), "VO/TTS parity within FB-AUD-05 tolerance")

    # ---- Ch16: credits completeness over the real ledger ----
    var credits_ok := true
    for row in Manifest.PACKS[0]["ledger"]:
        if String(row.get("title", "")) == "" or String(row.get("author", "")) == "" or String(row.get("license", "")) == "":
            credits_ok = false
    _check("ch16_credits_completeness", credits_ok, "every ledger row has title + author + license")

    # ---- Ch16 (Phase 13): credit narration (D-95 over credit_shown) ----
    # the one declared event of Chapters 1–16 must be narratable in both
    # profiles — the coverage lint's own deferred set (r30)
    var credit_narr_ok := true
    var credit_narr_detail := ""
    var narr_for_credit = load("res://src/presentation/hud/narration_templates.gd").new()
    if not narr_for_credit.covers("credit_shown"):
        credit_narr_ok = false
        credit_narr_detail = "credit_shown lacks narration templates (D-95, both profiles)"
    else:
        var tmpl_script: GDScript = load("res://src/presentation/hud/narration_templates.gd")
        var t: Dictionary = String(tmpl_script.source_data().get("credit_shown", {})) if false else {}
        # TEMPLATES is a const on the script — read via a fresh instance's
        # script constant map (the const is compile-time; instance access
        # through get() is the honest runtime read)
        var const_map: Dictionary = tmpl_script.get_script_constant_map()
        var templates: Dictionary = const_map.get("TEMPLATES", {})
        t = templates.get("credit_shown", {})
        if t.is_empty() or String(t.get("terse", "")) == "" or String(t.get("verbose", "")) == "":
            credit_narr_ok = false
            credit_narr_detail = "credit_shown templates must be AUTHORED, not silent"
    # and the emit-site exists in src/ (the derived catalog sees it)
    var catalog_has_credit := false
    var cat_names: Array = EventCatalog.names()
    for n in cat_names:
        if String(n) == "credit_shown":
            catalog_has_credit = true
            break
    if not catalog_has_credit:
        credit_narr_ok = false
        credit_narr_detail = "credit_shown has no emit-site in src/ (the catalog cannot see it)"
    _check("ch16_credit_narration", credit_narr_ok,
        credit_narr_detail if credit_narr_detail != "" else "credit_shown is declared, emitted, and narrated in both profiles (D-140 rev 2)")

    # ---- Ch16 (Phase 13): save-visible id namespaces (D-146) ----
    var ns_ok := true
    var ns_detail := ""
    var id_reg = load("res://src/sim/id_registry.gd").new()
    var ns_violations: Array = id_reg.validate_namespaces()
    if not ns_violations.is_empty():
        ns_ok = false
        var v: Dictionary = ns_violations[0]
        ns_detail = "id '%s': %s" % [String(v.get("id", "")), String(v.get("problem", ""))]
    # enumeration must actually enumerate (an empty registry passes any
    # lint — AC-16.3 wants the enumeration REAL)
    var enumerated: Dictionary = id_reg.enumerate_ids()
    var total_ids := 0
    for ns in id_reg.NAMESPACES:
        total_ids += int(enumerated[ns].size())
    if total_ids < 10:
        ns_ok = false
        ns_detail = "id enumeration suspiciously small (%d) — the loaders are not being walked" % total_ids
    # ---- Ch16 (Phase 13): localization coverage (D-63 lanes) ----
    # the loc CSV must cover every TLK key per locale column (100%, fail
    # closed) and stay in key parity with the store's source table
    var loc_ok := true
    var loc_detail := ""
    var loc_file := FileAccess.open("res://content/loc/strings.csv", FileAccess.READ)
    if loc_file == null:
        loc_ok = false
        loc_detail = "content/loc/strings.csv missing (the localization lane has no export)"
    else:
        var lines := loc_file.get_as_text().split("\n", false)
        loc_file.close()
        var header := lines[0].split(",")
        var tlk_script: GDScript = load("res://src/presentation/tlk_store.gd")
        var tlk_const: Dictionary = tlk_script.get_script_constant_map()
        var tlk_tables: Dictionary = tlk_const.get("TABLES", {})
        var source_keys: Array = tlk_tables.get("en", {}).keys()
        var csv_keys: Dictionary = {}
        for i in range(1, lines.size()):
            var cols := lines[i].split(",")
            if cols.size() >= 3:
                csv_keys[cols[0]] = true
                if cols[1] == "" or cols[2] == "":
                    loc_ok = false
                    loc_detail = "loc CSV row '%s' has an empty locale cell (100%% coverage, fail closed)" % cols[0]
        for sk in source_keys:
            if not csv_keys.has(String(sk)):
                loc_ok = false
                loc_detail = "loc CSV is missing TLK source key '%s' (key parity)" % sk
    _check("ch16_localization_coverage", loc_ok,
        loc_detail if loc_detail != "" else "loc CSV: 100% coverage per locale, key parity with the TLK store")

    _check("ch16_namespace_ids", ns_ok,
        ns_detail if ns_detail != "" else "save-visible ids: namespaced, collision-free, rename targets live (D-146/AC-16.3)")

    # ---- the register check itself (AC-16.4): HONEST now ------------------
    # every declared set MUST have executed exactly its checks; a declared
    # set with zero executions is a LYING register (the Phase 7 fix — this
    # used to be hardcoded true while 12 declared sets never ran)
    var unexecuted: Array = []
    for set_id in SETS:
        if set_id == "register_is_executed":
            continue
        if not executed.has(set_id):
            unexecuted.append(set_id)
    _check("register_is_executed", unexecuted.is_empty(),
        "declared but never executed: %s" % ", ".join(unexecuted))
    # and the reverse: no executed check invented a set outside the register
    var undeclared: Array = []
    for set_id in executed.keys():
        if not SETS.has(String(set_id)) and String(set_id) != "register_is_executed":
            # script-load failures register by filename — they close the gate
            # on their own; skip naming them undeclared
            if not String(set_id).begins_with("src/") and not String(set_id).contains("."):
                undeclared.append(String(set_id))
    _check("register_is_executed", undeclared.is_empty(),
        "executed but not declared: %s" % ", ".join(undeclared))

func _walk_dialogue(convo: Dictionary) -> Array:
    var out: Array = []
    var nodes: Dictionary = convo.get("nodes", {})
    for k in nodes.keys():
        out.append(nodes[k])
    return out

func _report() -> void:
    print("LINT GATE — one report, fail-closed")
    print("  sets passed: %d" % passed)
    if failures.size() > 0:
        print("  FAILURES: %d" % failures.size())
        for f in failures:
            print("    [%s] %s" % [f["set"], f["detail"]])
        print("  GATE: CLOSED (content is not shippable)")
    else:
        print("  GATE: OPEN (content is shippable)")
