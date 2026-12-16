# world_gate.gd — WorldGate schema seed (spec Chapter 10 §5; D-90 rev 2 / D-91 rev 2)
# Game-repo home: src/data/world_gate.gd. An environment gate is dialogue's
# D-65 discipline pointed at the world: a PURE THRESHOLD on the bought sheet
# — pass iff best of the declared pair >= threshold. No roll, no stream
# draw, no DC, nothing to log. Dice live in combat only; outside combat the
# sole randomness anywhere is Ch.7 §11's loot draws (and bash breakage,
# which is a loot draw, not a check). Availability is derivable from any
# save, recomputes at every prompt, and NOTHING can be re-rolled (D-91
# rev 2) — the sheet changes at level-up, and a gate that blocks today may
# open after the +1 growth picks (levels 4/8/12/16/20).
class_name WorldGate
extends Resource

enum Pool { LEADER, PARTY }                 # D-89: leader-only default; PARTY = best of present
                                             # actives (solo mode narrows to the leader; benched
                                             # actives never contribute) — lint-discouraged default

@export var id: StringName
@export var stat_pair: Array[StringName] = [&"SPATIAL", &"LOGICAL"]  # choose-best threshold read;
                                                                     # §6's skill-correspondence rows are
                                                                     # authoring conventions, not engine
@export var threshold: int = 14             # Ch.5 §8 bands: 12 leaned-at-creation · 14 creation
                                             # specialist / mid growth · 16 dedicated build ·
                                             # 18 endgame; above 18 = trophy content
@export var pool: Pool = Pool.LEADER

# Evaluation contract (Chapter 10 §5) — mirrors dialogue_gate.gd verbatim
# in spirit; evaluated WITH the intent at phase 2, like leadership/range:
static func passes(sheet: Dictionary, gate: WorldGate) -> bool:
    return maxi(sheet[gate.stat_pair[0]], sheet[gate.stat_pair[1]]) >= gate.threshold
    # bought stats (D-75 rev 2: gear never matters here); PARTY gates widen
    # to best-of-present-actives before the read (D-89)

# Fail-forward is SCOPED (D-91 rev 2): the content lint requires an
# alternative route behind every gate on a REQUIRED path; OPTIONAL content
# (side rooms, optional chests, secrets) may hard-gate with no alternative
# — identity stays bought. Effects live on the INTERACTABLE (watch
# grammar, Ch.5 §7), fired by the opening method; traps are open-triggered
# watches, not gate-fail results.
