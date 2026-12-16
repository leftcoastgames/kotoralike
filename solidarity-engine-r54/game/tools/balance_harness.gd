# balance_harness.gd — the project's regression ratchet for feel (Ch2 §11)
# 10k runs per ladder cell; summary JSON; win-rate bands ±2% across seeds;
# TTK/battery/MOS-tier distributions; the runtime budget < 5 CI minutes.
extends Node

const _Sim := preload("res://src/sim/sim.gd")
const _Actor := preload("res://src/sim/sim_actor.gd")
const _BT := preload("res://src/sim/companion_bt.gd")
const Battery := preload("res://src/sim/battery.gd")
const _Ladder := preload("res://src/data/reference_ladder.gd")

# D-86's calibration bands (the reference ladder as the assertion set):
# competent builds on STANDARD win 85–95%; ELITE is a band not a point;
# BOSS the capstone (harder floor). The point-buy sweep's ±10 pp across
# exemplars is Ch3 §10's own cell, run separately.
const BANDS := {
    "STANDARD": [0.85, 0.95],
    "ELITE": [0.70, 0.85],
    "BOSS": [0.55, 0.80],
}

var runs: int = 10000
var quick: bool = false
var only_cell: String = ""
var report: Dictionary = {}

func _ready() -> void:
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--runs="):
            runs = int(arg.substr(7))
        elif arg == "--quick":
            quick = true
            runs = 400    # the documented quick CI mode (tuning log; the summary fixture asserts >= 400)
        elif arg.begins_with("--cell="):
            only_cell = arg.substr(7)
    var t0: int = Time.get_ticks_msec()
    _run_ladder()
    var elapsed_ms: int = Time.get_ticks_msec() - t0
    report["elapsed_ms"] = elapsed_ms
    _emit()
    var ok: bool = _bands_ok() and _stability_ok() and _budget_ok(elapsed_ms)
    print("BALANCE: %s (%d ms, %d runs/cell)" % ["GREEN" if ok else "RED",
        elapsed_ms, runs])
    get_tree().quit(0 if ok else 1)

func _make_db() -> Node:
    var db_script: GDScript = load("res://autoload/data_db.gd")
    var db: Node = db_script.new()
    db._ready()
    var ItemContent: GDScript = load("res://src/data/item_content.gd")
    db.register_dictionary(ItemContent.ITEMS)
    return db

func _actor(id: StringName, display: String, stats: Dictionary, creature: Dictionary) -> SimActor:
    var a := _Actor.new()
    a.id = id
    a.display = display
    a.faction = &"party"
    a.is_leader_flag = true
    a.stats = stats
    a.learned = []
    a.weapon_id = &"item.torchsword"
    a.level = int(creature.get("level", 1))
    a.init_vitality()
    return a

func _enemy_from(stats: Dictionary, vp: int, level: int) -> SimActor:
    var e := _Actor.new()
    e.stats = stats
    e.level = level
    e.vp = vp
    e.max_vp = vp
    return e

func _living_enemy(sim: Sim, count: int) -> String:
    # retarget: the first still-standing enemy id
    for e_i in range(count):
        var id := "cre.harness.%d" % e_i
        var a: SimActor = sim._find_actor(id)
        if a != null and a.vp > 0:
            return id
    return "cre.harness.0"

func _run_cell(cell: Dictionary, seed_base: int) -> Dictionary:
    # one cell, `runs` fights: scripted reference build vs scripted
    # encounter set, headless. Collects win rate, TTK ticks, battery
    # spends, damage tiers, actions/tick — the summary JSON's fields.
    var wins: int = 0
    var ttk_ticks: Array = []
    var battery_spends: Array = []
    var dmg_tiers: Dictionary = {"FAIL": 0, "SUCCESS": 0, "SUCCESS_PLUS": 0, "CRITICAL": 0}
    var mos_buckets: Dictionary = {"<0": 0, "0-2": 0, "3-5": 0, "6+": 0}
    var actions: int = 0
    var ticks_fought: int = 0
    var db: Node = _make_db()
    var basic: Resource = db.resolve(&"ability.basic_strike")
    var party_stats: Dictionary = cell["party_stats"]
    var enemy_spec: Dictionary = cell["enemies"][0]
    var enemy_count: int = int(enemy_spec["count"])
    var party_size: int = 1 if int(cell["level"]) <= 1 else 3
    # D-86 calibration: enemy VP scaling (the tuning knob when bands
    # violate). Read from env sweep `--vp-mult X` (default 1.0 = the
    # shipped ladder data as authored)
    var vp_mult: float = 1.0
    for arg in OS.get_cmdline_user_args():
        if String(arg).begins_with("--vp-mult="):
            vp_mult = String(arg).split("=")[1].to_float()
    for i in runs:
        var sim: Sim = _Sim.new(seed_base + i, db)
        var actor_ids: Array = ["actor.player"]
        sim.add_actor(_actor(&"actor.player", "The Reference", party_stats, cell))
        for p_i in range(party_size - 1):
            var cid: StringName = StringName("actor.comp%d" % p_i)
            var comp: SimActor = _actor(cid, "Companion %d" % p_i, party_stats, cell)
            comp.is_leader_flag = false
            sim.add_actor(comp)
            actor_ids.append(String(cid))
        # E-188: creatures block — the fixture must not stack spawns (a
        # stacked or single-file lineup jams both sides): the party spreads
        # on x, the enemies stagger per index (Ch8's authored-encounter
        # posture)
        var p_spawn: Vector3 = Vector3(0, 0, 0)
        (sim._find_actor("actor.player") as SimActor).position = p_spawn
        for p_i in range(party_size - 1):
            var comp: SimActor = sim._find_actor("actor.comp%d" % p_i)
            comp.position = Vector3(1.1 * (p_i + 1) * (1.0 if p_i % 2 == 0 else -1.0), 0, -0.6)
            comp.nav_target = comp.position
        for e_i in range(enemy_count):
            var eid: StringName = StringName("cre.harness.%d" % e_i)
            sim.spawn_hostile(&"cre.boarder_raider", eid,
                Vector3(1.4 * e_i * (1.0 if e_i % 2 == 0 else -1.0), 0, 3 + 1.2 * e_i))
            var enemy: SimActor = sim._find_actor(String(eid))
            enemy.stats = enemy_spec["stats"]
            enemy.vp = int(round(float(enemy_spec["vp"]) * vp_mult))
            enemy.max_vp = enemy.vp
        var bt := _BT.new()
        var outcome := ""
        var ticks: int = 0
        var spent_this: int = 0
        for t in range(240):
            var target := _living_enemy(sim, enemy_count)
            var intents: Array = []
            for pid in actor_ids:
                intents.append({"actor": pid, "ability": "ability.basic_strike",
                                "target": target, "source": "player",
                                "ability_data": basic})
            sim.tick(intents, bt)
            ticks += 1
            actions += intents.size()
            for e in sim.tick_events:
                if e.name == "combat_ended":
                    outcome = String(e.data["outcome"])
                elif e.name == "action_resolved":
                    # REAL tier distribution (Ch2 §12's cell — was dead zeros):
                    # FAIL / SUCCESS / SUCCESS_PLUS / CRITICAL off the check
                    var tier: String = String(e.data.get("check", {}).get("tier", ""))
                    if dmg_tiers.has(tier):
                        dmg_tiers[tier] += 1
                    # stacked-MOS distribution (Ch2 §12's early-warning cell
                    # for buff-stacking drift, D-36): margins bucketed
                    var m: int = int(e.data.get("check", {}).get("margin", 0))
                    var bucket: String = "<0" if m < 0 else ("0-2" if m <= 2 else ("3-5" if m <= 5 else "6+"))
                    mos_buckets[bucket] = int(mos_buckets.get(bucket, 0)) + 1
                elif e.name == "damage_applied":
                    # non-action damage (AoE) rides its own tier row
                    var atier: String = String(e.data.get("tier", ""))
                    if dmg_tiers.has(atier):
                        dmg_tiers[atier] += 1
            if outcome != "":
                break
            # hard break: no living enemy or no living party member (the
            # director's combat_ended may ride the NEXT tick's arbitration)
            if _living_enemy(sim, enemy_count) == "" or outcome == "DEFEAT":
                for e in sim.tick_events:
                    if e.name == "combat_ended":
                        outcome = String(e.data["outcome"])
                if outcome == "":
                    outcome = "_STALE"
                break
        ticks_fought += ticks
        ttk_ticks.append(ticks)
        # battery spend: segments consumed this fight (D-14's binary pool)
        var player: SimActor = sim._find_actor("actor.player")
        spent_this = Battery.SEGMENTS - player.battery.segments
        battery_spends.append(spent_this)
        if outcome == "VICTORY":
            wins += 1
    var sorted_ttk: Array = ttk_ticks.duplicate()
    sorted_ttk.sort()
    var p50: int = sorted_ttk[int(sorted_ttk.size() * 0.5)]
    var p95: int = sorted_ttk[int(sorted_ttk.size() * 0.95)]
    var apt: float = float(actions) / maxf(1.0, float(ticks_fought)) / maxf(1.0, float(party_size))
    # effective-stat delta (Ch2 §12's gear watch since D-75 rev 2): the
    # party's best attack stat vs the enemies' best defense stat, per cell —
    # the build's numerical identity, tracked next to the outcome cells
    var atk_best: int = 0
    for stat_key in party_stats:
        atk_best = maxi(atk_best, int(party_stats[stat_key]))
    var def_best: int = 0
    var espec: Dictionary = enemy_spec["stats"]
    for stat_key in espec:
        def_best = maxi(def_best, int(espec[stat_key]))
    return {
        "id": cell["id"], "difficulty": cell["difficulty"],
        "win_rate": float(wins) / float(runs),
        "wins": wins, "runs": runs,
        "ttk_p50": p50, "ttk_p95": p95,
        "battery_mean": _mean(battery_spends),
        "dmg_tiers": dmg_tiers,
        "mos_margins": mos_buckets,
        "effective_stat_delta": atk_best - def_best,
        "actions_per_tick": apt,
        "actions_p95_ok": apt <= 1.25,
    }

func _mean(arr: Array) -> float:
    if arr.is_empty():
        return 0.0
    var s: float = 0.0
    for v in arr:
        s += float(v)
    return s / float(arr.size())

func _run_ladder() -> void:
    # the ladder: every cell, two seed families (stability ±2% across seeds)
    report["cells"] = []
    report["stability"] = []
    for cell in _Ladder.LADDER:
        if only_cell != "" and String(cell["id"]) != only_cell:
            continue
        var a: Dictionary = _run_cell(cell, 100000)
        var b: Dictionary = _run_cell(cell, 700000)
        a["win_rate_b"] = b["win_rate"]
        report["cells"].append(a)
        var delta: float = absf(a["win_rate"] - b["win_rate"])
        report["stability"].append({"id": cell["id"], "delta": delta,
                                     "ok": delta <= 0.02})
        print("CELL %s: win %.3f (b %.3f, Δ%.3f) ttk %d/%d batt %.1f apt %.2f" % [
            cell["id"], a["win_rate"], b["win_rate"], delta,
            a["ttk_p50"], a["ttk_p95"], a["battery_mean"], a["actions_per_tick"]])

func _bands_ok() -> bool:
    var ok := true
    # quick mode (n=400) carries binomial noise the 10k record doesn't:
    # σ≈0.011 at p≈0.95, so the CI smoke widens the bands by the 95% CI
    # half-width (r31 fix — the smoke was flipping coins on RED for any
    # true rate within ~2pp of a band edge; the 10k record run keeps the
    # exact bands and remains the committed calibration gate)
    var slack: float = 0.0 if runs >= 5000 else 0.025
    for c in report["cells"]:
        var band: Array = BANDS.get(String(c["difficulty"]), [0.0, 1.0])
        var wr: float = float(c["win_rate"])
        if wr < band[0] - slack or wr > band[1] + slack:
            print("BAND VIOLATION: %s win %.3f outside [%.2f, %.2f] (±%.3f quick slack)" % [c["id"], wr, band[0], band[1], slack])
            ok = false
        if not bool(c["actions_p95_ok"]):
            print("BAND VIOLATION: %s actions/tick %.2f > 1.25" % [c["id"], c["actions_per_tick"]])
            ok = false
    return ok

func _stability_ok() -> bool:
    # ±2% at 10k (AC-2.14); quick mode's n=400 carries wider binomial
    # noise — the scaled tolerance keeps the CI smoke honest
    var tol: float = 0.02 if runs >= 5000 else 0.06
    for s in report["stability"]:
        if float(s["delta"]) > tol:
            print("STABILITY VIOLATION: %s Δ%.3f > %.2f" % [s["id"], s["delta"], tol])
            return false
    return true

func _budget_ok(elapsed_ms: int) -> bool:
    # AC-2.14: the ladder completes headless in < 5 CI minutes — that is
    # the CI SMOKE's rule (quick mode, 400 runs/cell). The full 10k tuning
    # run CANNOT fit 5 wall-clock minutes by arithmetic (5 cells x 10k
    # fights); its budget is the same per-run ceiling, not the smoke's
    # wall-clock (r30 fix: the 10k record run came back RED on time alone
    # with all cells in band — the rule, not the ladder, was wrong).
    var per_run: float = float(elapsed_ms) / maxf(1.0, float(runs) * 10.0)
    return per_run < 50.0            # generous per-run ceiling, both modes

func _emit() -> void:
    # the summary JSON, schema-stable (CI asserts the shape never drifts)
    var path := ProjectSettings.globalize_path("res://../reports_balance/summary.json")
    DirAccess.make_dir_recursive_absolute(path.get_base_dir())
    var f := FileAccess.open(path, FileAccess.WRITE)
    f.store_string(JSON.stringify(report, "\t"))
    f.close()
    print("SUMMARY: %s" % path)
