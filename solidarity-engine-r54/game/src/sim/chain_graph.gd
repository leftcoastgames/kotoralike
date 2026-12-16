# chain_graph.gd — Ch3 §8 (D-51): the chain inspector's static-analysis API.
# Build-craft is arming chains, and chains must be visible. ChainGraph.build
# is deterministic from the actor's learned set; presentation renders it;
# nothing here mutates sim state (INV-01).
#
# nodes: [{ability_id, type, armed_state}]
# edges: [{from, to, trigger, label_key}] — X→Y iff Y has an arming trigger
#         whose event+predicate can be produced by X's resolution.
class_name ChainGraph
extends RefCounted

# which arming events an ability's resolution can PRODUCE (the edge
# producer side): a resolution makes a check (tier events), can kill, can
# spend VP. AC-3.9's scripted chain rides exactly this vocabulary.
const _PRODUCES := {
	"SELF_MISS": true, "SELF_CRIT": true, "SELF_KILL": true,
	"SELF_MOS_GE": true,           # with threshold — checked per-edge below
	"ALLY_MISS": false, "ALLY_DOWNED": false, "COMBAT_START": false, "ROUND_START": false,
}

static func build(actor: SimActor, db: DataDB) -> Dictionary:
	# deterministic from the learned set (pick order); the universal basic
	# attack is NOT a node (it sits on no tree and arms nothing) but IS a
	# valid grant target — the graph is about ARMING chains
	var nodes: Array = []
	var edges: Array = []
	var learned: Array = actor.learned.duplicate()
	for aid in learned:
		var resolved: Variant = db.resolve(StringName(String(aid)))
		if resolved == null or not (resolved is AbilityData):
			continue
		var ab: AbilityData = resolved
		nodes.append({
			"ability_id": String(aid),
			"type": ab.type,
			"armed_state": bool(actor.armed.get(String(aid), false)),
		})
	# X→Y iff Y has an arming trigger whose event X's resolution can produce
	for y_id in learned:
		var ry: Variant = db.resolve(StringName(String(y_id)))
		if ry == null or not (ry is AbilityData):
			continue
		var ab_y: AbilityData = ry
		if ab_y.arming_triggers.is_empty():
			continue
		for x_id in learned:
			var rx: Variant = db.resolve(StringName(String(x_id)))
			if rx == null or not (rx is AbilityData):
				continue
			var ab_x: AbilityData = rx
			for trig in ab_y.arming_triggers:
				var edge: Variant = _edge_for(String(x_id), String(y_id), ab_x, trig)
				if edge != null and not _has_edge(edges, edge):
					edges.append(edge)
	return {"nodes": nodes, "edges": edges}

static func _edge_for(x_id: String, y_id: String, x: AbilityData, trig: ArmingTrigger) -> Variant:
	# can X's resolution produce Y's trigger event? The damage-check events
	# (miss/crit/margin) come from X being an attack; kills come from damage.
	# SELF_MOS_GE thresholds: the edge exists for any attacking X (the
	# threshold is Y's design, the label carries it).
	var ev: int = trig.event
	match ev:
		ArmingTrigger.Event.SELF_MISS, ArmingTrigger.Event.SELF_CRIT, ArmingTrigger.Event.SELF_KILL:
			if _is_attack(x):
				return _mk(x_id, y_id, ev, trig)
		ArmingTrigger.Event.SELF_MOS_GE:
			if _is_attack(x):
				return _mk(x_id, y_id, ev, trig)
		ArmingTrigger.Event.COMBAT_START, ArmingTrigger.Event.ROUND_START:
			# environmental triggers: no producer edge (they fire from the
			# world, not from a sibling ability) — the node still shows
			return null
		_:
			return null
	return null

static func _mk(x_id: String, y_id: String, ev: int, trig: ArmingTrigger) -> Dictionary:
	return {"from": x_id, "to": y_id, "trigger": ev,
		"label_key": _label_key(ev, trig)}

static func _is_attack(ab: AbilityData) -> bool:
	# anything that rolls the damage ladder — BASIC and WEAPONSKILL by type,
	# plus explicit weapon attacks; BATTERY powers roll their own contests
	return ab.type != AbilityData.Type.BATTERY or ab.is_weapon_attack

static func _has_edge(edges: Array, edge: Dictionary) -> bool:
	for e in edges:
		if e["from"] == edge["from"] and e["to"] == edge["to"] and e["trigger"] == edge["trigger"]:
			return true
	return false

static func _label_key(ev: int, trig: ArmingTrigger) -> StringName:
	# plain-language edge labels (D-51); TTS-narratable (D-21/D-29)
	match ev:
		ArmingTrigger.Event.SELF_MISS:
			return &"chain_arms_on_miss"
		ArmingTrigger.Event.SELF_CRIT:
			return &"chain_arms_on_crit"
		ArmingTrigger.Event.SELF_KILL:
			return &"chain_arms_on_kill"
		ArmingTrigger.Event.SELF_MOS_GE:
			return StringName("chain_arms_on_mos_%d" % trig.threshold)
		ArmingTrigger.Event.COMBAT_START:
			return &"chain_arms_on_combat_start"
		ArmingTrigger.Event.ROUND_START:
			return &"chain_arms_on_round_start"
		ArmingTrigger.Event.ALLY_MISS:
			return &"chain_arms_on_ally_miss"
		ArmingTrigger.Event.ALLY_DOWNED:
			return &"chain_arms_on_ally_downed"
	return &"chain_arms"
