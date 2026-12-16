# credit_queue.gd — the inline credits system's queue, seed (spec Chapter 16 §12; D-139/D-140/D-141)
# Game-repo home: src/presentation/credits/credit_queue.gd. Every player-facing
# asset earns ONE lower third (title · author · license) the FIRST time the
# player encounters it — in addition to (never replacing) the end credits.
#
# Zero new events: this is the valve's SIXTH pure consumer. First encounter =
# an existing event arriving (area_entered, cue_played, music state change on
# the bus, spawn/encounter, item_acquired) while the asset id is NOT yet in the
# seen-set. The seen-set persists in the additive `credits` save section
# (D-114-safe: a save without it loads as an empty set — old saves unchanged).
class_name CreditQueue
extends RefCounted

enum Priority { P1_VISUAL, P2_MUSIC, P3_AMBIENCE_SFX }  # preemption order; P3 is opportunistic-only

const MIN_DISPLAY_S := 2.5        # holds before a credit counts as seen (comfort-safe, tunable in feel pass)
const QUEUE_CAP := 3              # no backlog: overflow drops P3 first, then oldest P3

# ledger row shape (D-140 — the ledger IS the credit; no second database):
# { "asset": id, "credit_title": str, "author": str, "license": str, "priority": Priority }
var _queue: Array = []
var _current: Dictionary = {}
var _current_elapsed := 0.0
var seen: Dictionary = {}         # asset_id -> true (persisted in save section `credits`)
var achievements: Dictionary = {} # achievement_id -> query result cache (D-141; queries over seen)

# An existing event arrived naming asset `id`. If unseen, enqueue its credit.
# Returns true if a credit was queued (caller emits credit_shown{asset, title,
# author, license} when it reaches display — narration template applies, D-95).
func on_encounter(id: String, ledger_row: Dictionary) -> bool:
	if seen.get(id, false):
		return false
	_enqueue(ledger_row)
	return true

# Display lifecycle: one at a time; a credit counts as seen ONLY after the full
# min display; a dropped (never-displayed) credit re-arms — it fires again on
# the asset's next encounter, because the achievement counts seen, not attempted.
func tick(delta: float) -> void:
	if _current.is_empty():
		_pop_next()
		return
	_current_elapsed += delta
	if _current_elapsed >= MIN_DISPLAY_S:
		seen[_current["asset"]] = true
		_check_achievements()
		_current = {}
		_current_elapsed = 0.0
		_pop_next()

# Preemption: P1 visual preempts P2 music preempts P3 ambience/SFX. A P3 credit
# only ever shows opportunistically — nothing higher-priority may be displaced
# by it, and it is dropped (re-arming) if no idle window arrives.
func _pop_next() -> void:
	if _queue.is_empty():
		return
	_queue.sort_custom(func(a, b): return a["priority"] < b["priority"])
	_current = _queue.pop_front()
	_current_elapsed = 0.0

func _enqueue(row: Dictionary) -> void:
	var prio: int = row.get("priority", Priority.P3_AMBIENCE_SFX)
	if _queue.size() >= QUEUE_CAP:
		if prio == Priority.P3_AMBIENCE_SFX:
			return  # overflow drops the newcomer P3 outright — it re-arms on the next encounter
		# make room for a preempting credit: evict the oldest queued P3 (dropped, not backlogged)
		_queue.sort_custom(func(a, b): return a["priority"] < b["priority"])
		for i in range(_queue.size()):
			if _queue[i]["priority"] == Priority.P3_AMBIENCE_SFX:
				_queue.remove_at(i)
				break
	_queue.append(row)

# D-141: achievements are QUERIES over the seen-sets, never a new event
# taxonomy. The principal achievement: every creditable asset in the pack
# stack has been seen — the player has experienced all of the content.
func _check_achievements() -> void:
	var all_assets := get_all_creditable_asset_ids()  # from the pack manifests' ledgers
	achievements["see_every_credit"] = all_assets.size() > 0 \
			and all(all_assets.map(func(a): return seen.get(a, false)))

func get_all_creditable_asset_ids() -> Array:
	return []  # wired to the pack stack at runtime (manifest license_ledger rows)
