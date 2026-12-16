# test_ac_phase19.gd — the r40 pass: the vendored addons (D-03 rev 2), the
# authored placeholder content (the 60 tree abilities + the support battery
# kit), the support-battery resolution pipeline, and the spire nav/rooms
# authoring on the pass-III world_nav host.
extends GdUnitTestSuite
## Test Suite for r40 — vendors, placeholder content, support batteries, spire nav

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")
const _Spire := preload("res://src/data/spire_deck.gd")
const _Manifest := preload("res://src/data/pack_manifest.gd")

const PLAYER := "actor.player"

# ---- the vendored addons (D-03 rev 2) -----------------------------------------------

func test_vendored_addons_present_and_pinned() -> void:
    # the three trees exist under game/addons with their plugin manifests
    # at the pinned versions (VENDORED.md is the record)
    for pair in [["dialogue_manager", "4.2.0"], ["phantom_camera", "0.12"]]:
        var dir := "res://addons/%s" % pair[0]
        assert_bool(DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(dir))) \
            .is_true() if false else assert_bool(FileAccess.file_exists("%s/plugin.cfg" % dir)).is_true()
        var cfg := ConfigFile.new()
        cfg.load("%s/plugin.cfg" % dir)
        assert_str(String(cfg.get_value("plugin", "version", ""))).is_equal(String(pair[1]))
    # LimboAI is a GDExtension: version.txt + the linux x64 pair + the
    # .gdextension registration
    var vtxt := FileAccess.file_exists("res://addons/limboai/version.txt")
    assert_bool(vtxt).is_true()
    if vtxt:
        var f := FileAccess.open("res://addons/limboai/version.txt", FileAccess.READ)
        assert_str(f.get_as_text().strip_edges()).is_equal("v1.8.1")
    assert_bool(FileAccess.file_exists("res://addons/limboai/bin/liblimboai.linux.editor.x86_64.so")).is_true()
    assert_bool(FileAccess.file_exists("res://addons/limboai/bin/limboai.gdextension")).is_true()

func test_vendored_licenses_and_ledger() -> void:
    # each addon carries its license in-tree; the credits ledger has the row
    for addon in ["dialogue_manager", "limboai", "phantom_camera"]:
        var lic := FileAccess.open("res://addons/%s/LICENSE%s" % [addon,
            "" if addon != "limboai" else ".md"], FileAccess.READ)
        assert_that(lic).is_not_null()
        if lic != null:
            assert_bool(lic.get_as_text().find("MIT") >= 0).is_true()
            lic.close()
    var ledger: Array = _Manifest.PACKS[0]["ledger"]
    var ids := ledger.map(func(r): return String(r["asset"]))
    assert_bool(ids.has("addon.dialogue_manager")).is_true()
    assert_bool(ids.has("addon.limboai")).is_true()
    assert_bool(ids.has("addon.phantom_camera")).is_true()

func test_vendored_md_pins_checksums() -> void:
    # the vendoring record exists with a sha256 row per addon (provenance)
    var f := FileAccess.open("res://../VENDORED.md", FileAccess.READ)
    if f == null:
        f = FileAccess.open(ProjectSettings.globalize_path("res://") + "/../VENDORED.md", FileAccess.READ)
    assert_that(f).is_not_null()
    if f != null:
        var text := f.get_as_text()
        for sha in ["de456557a3d231f124c9b387a571e55ce2f8b390c8ae31a7b2681236874aa85a",
                    "0910411f8dbc0da8920f6c8bbbb6397c347cd9f2f193942468a702dfb11d5f0e",
                    "c4f4b0f579f8c9ab0ed60b4745aa39792e06bce142b78fc23553be92351a56c6"]:
            assert_bool(text.find(sha) >= 0).is_true()
        f.close()

# ---- the authored placeholder content (the 60 tree abilities) ------------------------

func test_tree_abilities_have_real_content() -> void:
    # every node of the three v1 trees resolves with REAL content: not the
    # type-0 stubs — a weaponskill or a battery, with a resolvable TLK name
    var db := _db()
    var tmpl = _tmpl()
    var counted := {"ws": 0, "bat": 0}
    for tid in ["soldier", "scientist", "engineer"]:
        var tree: Resource = load("res://content/core/trees/%s.tres" % tid)
        for n in tree.nodes:
            var aid := StringName(String(n["ability"]))
            var ab: Resource = db.resolve(aid)
            assert_that(ab).is_not_null()
            if ab == null:
                continue
            assert_int(ab.type).is_between(1, 2)   # BATTERY or WEAPONSKILL
            if ab.type == 1:
                counted["bat"] += 1
            else:
                counted["ws"] += 1
            # the name resolves in BOTH locales (the coverage gate's rule)
            tmpl.locale = "english"
            assert_str(tmpl.resolve(String(ab.name_key))).is_not_empty()
            tmpl.locale = "pirate"
            assert_str(tmpl.resolve(String(ab.name_key))).is_not_empty()
    assert_int(counted["ws"] + counted["bat"]).is_equal(60)

func test_scientist_kit_is_the_support_battery_source() -> void:
    # the Scientist tree (D-55's "support abilities") carries the kit: pure
    # HEAL/REVIVE battery utilities — the SUPPORT stance's battery leg
    # consumes exactly these
    var db := _db()
    var support: Array = []
    var tree: Resource = load("res://content/core/trees/scientist.tres")
    for n in tree.nodes:
        var ab: Resource = db.resolve(StringName(String(n["ability"])))
        if ab == null:
            continue
        if ab.type == 1 and ab.damage == null:
            for eff in ab.effects:
                if eff != null and (eff.kind == 4 or eff.kind == 5):
                    support.append(String(ab.id))
                    break
    assert_int(support.size()).is_greater_equal(10)
    # the kit spans both kinds: heal and revive
    var kinds := {"heal": false, "revive": false}
    for aid in support:
        var ab: Resource = db.resolve(StringName(aid))
        for eff in ab.effects:
            if eff.kind == 4:
                kinds["heal"] = true
            elif eff.kind == 5:
                kinds["revive"] = true
    assert_bool(kinds["heal"]).is_true()
    assert_bool(kinds["revive"]).is_true()

# ---- the support battery pipeline (E-160) ---------------------------------------------

func _db() -> Node:
    var s: GDScript = load("res://autoload/data_db.gd")
    var n: Node = s.new()
    n._ready()
    var ic: GDScript = load("res://src/data/item_content.gd")
    n.register_dictionary(ic.ITEMS)
    return n

func _tmpl():
    return load("res://src/presentation/tlk_store.gd").new()

func _fight(seed_value := 9201) -> Sim:
    var sim: Sim = _Sim.new(seed_value, _db())
    var p := _Actor.new()
    p.id = &"actor.player"
    p.faction = &"party"
    p.is_leader_flag = true
    p.stats = {"PHYSICAL": 12, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 10,
               "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 10}
    p.init_vitality()
    sim.add_actor(p)
    sim.spawn_hostile(&"cre.boarder_raider", &"cre.boarder_raider.1", Vector3(0, 0, 3))
    return sim

func _healer(id: String, ability_id: String) -> SimActor:
    var c := _Actor.new()
    c.id = StringName(id)
    c.faction = &"party"
    c.stance = SimDefs.Stance.SUPPORT
    c.stats = {"PHYSICAL": 10, "SPATIAL": 10, "INTRAPERSONAL": 10, "INTERPERSONAL": 12,
               "LOGICAL": 10, "NATURAL": 12, "MUSICAL": 10, "LINGUISTIC": 10}
    c.init_vitality()
    c.learned.append(StringName(ability_id))
    return c

func test_support_battery_claim_and_heal() -> void:
    # the SUPPORT stance's battery leg is LIVE (E-160): a healer with a
    # support battery, battery FULL, a needy ally (no medpacs — the battery
    # is what's left) claims the heal; the director resolves it: the battery
    # spends, the VP lands, heal_applied emits
    var sim := _fight()
    var doc := _healer("actor.doctor", "ability.scientist_t0_b")   # Field Patch: heal 6
    sim.add_actor(doc)
    var p: SimActor = sim.actors[0]
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    sim.tick([{"actor": PLAYER, "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": basic}], bt)
    assert_bool(sim.director.in_combat).is_true()
    p.vp = int(0.5 * p.max_vp)      # needy: below FB-CBT-30's 0.90
    var before := p.vp
    # the claim (db threaded — the battery leg scans the learned kit)
    var claim: Variant = bt.default_claim(doc, sim.director, sim.db)
    assert_that(claim).is_not_null()
    assert_str(String(claim["ability"])).is_equal("ability.scientist_t0_b")
    assert_str(String(claim["target"])).is_equal(PLAYER)
    assert_str(String(claim["stance"])).is_equal("SUPPORT")
    # resolve it through the arbitration pipeline (the claim is the tick's)
    sim.tick([], bt)
    var healed := _events_named(sim, "heal_applied")
    assert_int(healed.size()).is_greater_equal(1)
    if healed.size() > 0:
        assert_int(int(healed[0].data.get("amount", 0))).is_equal(6)
        assert_str(String(healed[0].data.get("target", ""))).is_equal(PLAYER)
    assert_int(p.vp - before).is_between(1, 6)   # clamped at max_vp
    # the binary battery is SPENT (D-14): no second heal while recharging
    assert_bool(doc.battery.is_full()).is_false()
    p.vp = int(0.5 * p.max_vp)
    sim.tick([], bt)
    assert_int(_events_named(sim, "heal_applied").size()).is_equal(healed.size())

func test_support_battery_revive_claims_first() -> void:
    # a DOWNED ally is the deepest need: the revive battery claims before
    # any heal (medpacs cannot revive) — and the resolution stands the
    # ally up with the effect's VP
    var sim := _fight()
    var doc := _healer("actor.doctor", "ability.scientist_t1_c")   # Defib Charge: revive 6
    doc.learned.append(&"ability.scientist_t0_b")                  # heal 6 (must NOT win)
    sim.add_actor(doc)
    var p: SimActor = sim.actors[0]
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    sim.tick([{"actor": PLAYER, "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": basic}], bt)
    p.vp = 0
    p.downed = true                 # the deepest need
    var claim: Variant = bt.default_claim(doc, sim.director, sim.db)
    assert_that(claim).is_not_null()
    assert_str(String(claim["ability"])).is_equal("ability.scientist_t1_c")
    assert_str(String(claim["target"])).is_equal(PLAYER)
    sim.tick([], bt)
    assert_bool(p.downed).is_false()
    assert_int(p.vp).is_equal(6)
    var revived := _events_named(sim, "revived")
    assert_int(revived.size()).is_greater_equal(1)

func test_hybrid_not_a_support_utility() -> void:
    # Borrowed Vigor (damage + heal) is NOT a support utility (E-160: pure
    # utilities only — hybrids ride the attack pipeline); the claim leg
    # never offers it
    var sim := _fight()
    var doc := _healer("actor.doctor", "ability.scientist_t2_x_engineer")
    sim.add_actor(doc)
    var p: SimActor = sim.actors[0]
    var bt := _BT.new()
    var basic: Resource = sim.db.resolve(&"ability.basic_strike")
    sim.tick([{"actor": PLAYER, "ability": "ability.basic_strike",
               "target": "cre.boarder_raider.1", "source": "player",
               "ability_data": basic}], bt)
    p.vp = int(0.5 * p.max_vp)
    var claim: Variant = bt.default_claim(doc, sim.director, sim.db)
    assert_str(String(claim["ability"]) if claim != null else "none") \
        .is_not_equal("ability.scientist_t2_x_engineer")

func _events_named(sim: Sim, name: String) -> Array:
    var out: Array = []
    for e in sim.event_log:
        if e.name == name:
            out.append(e)
    return out

# ---- the spire nav authoring (the r40 content on the pass-III host) -------------------

func test_spire_armory_nav_routes_around_the_crate_wall() -> void:
    # the armory's authored polys + rooms build on the world_nav host: the
    # map commits, a path from the entry side to the crate-shielded side
    # detours AROUND the wall (never through it), and the room graph
    # answers both rooms
    var sim := _fight(9202)
    var w = load("res://src/sim/world/world_service.gd").new()
    for area in _Spire.AREAS:
        w.register_area(area)
    w.current_area = "spire.armory"
    sim.world_ref = w
    var host: Variant = w.nav_host()
    await get_tree().physics_frame
    await get_tree().physics_frame
    await get_tree().physics_frame
    host.pump()
    assert_bool(host.raycast_live).is_true()
    assert_bool(host.path_get(Vector3(0, 0, 4.0), Vector3(0, 0, 0.0)).size() > 0).is_true()
    # through the crate wall: blocked (E-105's semantics on the new host)
    assert_bool(host.los_clear(Vector3(0, 0, 2.0), Vector3(0, 0, -2.0))).is_false()
    # the route from entry-side mid to shielded-side mid detours around
    # the wall's ends (x beyond ±1.2), never through the wall band
    var path: PackedVector3Array = host.path_get(Vector3(0, 0, 4.0), Vector3(0, 0, -4.0))
    assert_int(path.size()).is_greater(2)
    var passed_wall_band := false
    for i in range(path.size()):
        var pt: Vector3 = path[i]
        if absf(pt.z - (-0.5)) < 0.35 and absf(pt.x) <= 1.2:
            passed_wall_band = true
    assert_bool(passed_wall_band).is_false()
    # the room graph: entry side vs shielded side
    assert_str(host.room_of(Vector3(0, 0, 3.0))).is_equal("armory_near")
    assert_str(host.room_of(Vector3(0, 0, -3.0))).is_equal("armory_far")

func test_spire_areas_carry_the_nav_authoring() -> void:
    # all three spire areas author the walkable surface + rooms (the r40
    # content pass's contract with the host)
    for area in _Spire.AREAS:
        var g: Dictionary = area.get("nav_graph", {})
        assert_int(g.get("polys", []).size()).is_greater_equal(1)
        assert_int(g.get("rooms", []).size()).is_greater_equal(1)
    # the armory keeps E-105's blocker segment exactly
    var armory: Dictionary = {}
    for area in _Spire.AREAS:
        if String(area["id"]) == "spire.armory":
            armory = area
    var blockers: Array = armory["nav_graph"]["blockers"]
    assert_int(blockers.size()).is_equal(1)
    assert_bool(Vector3(-1.2, 0, -0.5) == blockers[0]["p1"]).is_true()
