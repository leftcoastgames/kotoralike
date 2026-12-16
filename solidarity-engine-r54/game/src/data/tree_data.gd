# tree_data.gd — Ch3 §6 (D-48): trees are pure data. Nodes tiered 0..N with
# ROW-GATE prerequisites ({in_tree_tier_ge: T, count: M} — "M abilities from
# this tree at tier >= T"), never parent chains. Crossover nodes (D-26,
# FB-PROG-05) sit at tier >= 2 and gate ONLY on the taker's own progression
# ({any_tree_tier_ge / level}) — never a donor-tree reference.
class_name TreeData
extends Resource

@export var id: StringName = &""
@export var name_key: StringName = &""
@export var theme_stats: Array[StringName] = []   # informational only
@export var nodes: Array[Dictionary] = []         # {id, ability, tier, gates?, crossover?}

func node_by_id(node_id: StringName) -> Dictionary:
    for n in nodes:
        if StringName(String(n.get("id", ""))) == node_id:
            return n
    return {}

func gates_satisfied(node: Dictionary, actor) -> bool:
    # Row gates (D-48): in_tree_tier_ge asks "does the actor hold >= count
    # learned abilities from THIS tree at tier >= T"; any_tree_tier_ge asks
    # it over ALL trees (the crossover form); level is the raw level gate.
    # The learned set is the actor's ordered list (pick order, Ch3 §4).
    var gates: Dictionary = node.get("gates", {})
    if gates.is_empty():
        return true      # tier 0 is open (D-49 rev 2)
    var level_req: int = int(gates.get("level", 0))
    if actor.level < level_req:
        return false
    var count: int = int(gates.get("count", 1))
    if gates.has("in_tree_tier_ge"):
        return _count_at_tier(actor, [self], int(gates["in_tree_tier_ge"])) >= count
    if gates.has("any_tree_tier_ge"):
        return _count_at_tier(actor, _all(), int(gates["any_tree_tier_ge"])) >= count
    return false

func _count_at_tier(actor, trees: Array, tier_min: int) -> int:
    # how many of the actor's learned abilities sit in the given trees at
    # tier >= tier_min — the row-gate's "qualifying nodes" count
    var total := 0
    var learned: Array = actor.learned
    for tree in trees:
        for n in tree.nodes:
            if int(n.get("tier", 0)) >= tier_min:
                for a in learned:
                    if StringName(String(n.get("ability", ""))) == StringName(String(a)):
                        total += 1
    return total

static var _tree_registry: Array = []   # composition root registers all TreeData (static: crossovers span trees)

static func register(tree: TreeData) -> void:
    # the static registry (all trees) — crossover gates and the topology
    # lint consume it; the composition root registers at boot
    for t in _all():
        if t.id == tree.id:
            return
    _tree_registry.append(tree)

static func _all() -> Array:
    return _tree_registry

static func all_trees() -> Array:
    return _all().duplicate()

static func by_ability(ability_id: StringName) -> Array:
    # every {tree, node} hosting the ability — a crossover node's home
    var out: Array = []
    for t in _all():
        for n in t.nodes:
            if StringName(String(n.get("ability", ""))) == ability_id:
                out.append({"tree": t, "node": n})
    return out

static func validate(db: DataDB) -> Array:
    # content CI (Ch3 §6): unique node ids, abilities resolve, gate keys
    # legal, crossovers tier >= 2 with no donor references
    var errors: Array = []
    var seen := {}
    for t in _all():
        for n in t.nodes:
            var nid := String(n.get("id", ""))
            if seen.has(nid):
                errors.append("duplicate node id: %s" % nid)
            seen[nid] = true
            var ab := StringName(String(n.get("ability", "")))
            if db.resolve(ab) == null:
                errors.append("node %s: ability %s unresolved" % [nid, ab])
            var gates: Dictionary = n.get("gates", {})
            for k in gates:
                if not ["in_tree_tier_ge", "any_tree_tier_ge", "count", "level"].has(k):
                    errors.append("node %s: illegal gate key %s" % [nid, k])
            if bool(n.get("crossover", false)):
                if int(n.get("tier", 0)) < 2:
                    errors.append("crossover %s at tier < 2" % nid)
                if gates.has("in_tree_tier_ge"):
                    errors.append("crossover %s gates on donor tree" % nid)
    return errors
