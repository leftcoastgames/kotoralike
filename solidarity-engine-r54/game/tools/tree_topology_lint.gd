# tree_topology_lint.gd — Phase 9 (Ch3 §6, D-55): the machine-checked
# topology contract. Validates the registered trees against the v1
# wireframe: three trees, ~20 nodes (tolerance ±1) over tiers 0–5,
# crossovers ONLY at tiers 2–3, >= 1 per band per tree. Plus TreeData's
# own content validation (ids resolve, gates legal, crossovers lateral).
extends SceneTree

const WIRE_PATH := "res://../extracted_spec/examples/trees/v1_tree_wireframe.json"
const NODE_BUDGET := 20
const NODE_TOLERANCE := 1
const CROSSOVER_BANDS := [2, 3]

func _init() -> void:
    var db: Node = load("res://autoload/data_db.gd").new()
    db._ready()
    var failures: Array = []
    var trees: Array = TreeData.all_trees()

    # --- TreeData content validation (Ch3 §6) ---
    for err in TreeData.validate(db):
        failures.append("VALIDATE: %s" % err)

    # --- D-55 wireframe shape ---
    if trees.size() != 3:
        failures.append("WIREFRAME: expected 3 trees, found %d" % trees.size())
    for t in trees:
        var node_count: int = t.nodes.size()
        if absi(node_count - NODE_BUDGET) > NODE_TOLERANCE:
            failures.append("WIREFRAME: %s has %d nodes (budget %d ±%d)" % [
                t.id, node_count, NODE_BUDGET, NODE_TOLERANCE])
        var per_band := {2: 0, 3: 0}
        var tiers_seen := {}
        for n in t.nodes:
            var tier: int = int(n.get("tier", -1))
            tiers_seen[tier] = true
            if tier > 5:
                failures.append("WIREFRAME: %s node %s at tier %d > 5" % [t.id, n.get("id"), tier])
            if bool(n.get("crossover", false)):
                if not CROSSOVER_BANDS.has(tier):
                    failures.append("WIREFRAME: crossover %s at tier %d (bands are 2/3)" % [
                        n.get("id"), tier])
                else:
                    per_band[tier] += 1
        for band in CROSSOVER_BANDS:
            if per_band[band] < 1:
                failures.append("WIREFRAME: %s has no crossover in band %d" % [t.id, band])
        for tier in range(0, 6):
            if not tiers_seen.has(tier):
                failures.append("WIREFRAME: %s missing tier %d" % [t.id, tier])

    # --- all-pairs reachability (D-48: automatic via tree-agnostic gates) ---
    # every tree's crossover band gates must reference NO donor tree
    for t in trees:
        for n in t.nodes:
            if bool(n.get("crossover", false)):
                var gates: Dictionary = n.get("gates", {})
                if gates.has("in_tree_tier_ge"):
                    failures.append("CROSSOVER: %s/%s gates on the donor tree" % [t.id, n.get("id")])

    if failures.is_empty():
        print("TREE_TOPOLOGY: OPEN (%d trees)" % trees.size())
        quit(0)
    else:
        for f in failures:
            print("TREE_TOPOLOGY FAIL: %s" % f)
        print("TREE_TOPOLOGY: CLOSED (%d failures)" % failures.size())
        quit(1)
