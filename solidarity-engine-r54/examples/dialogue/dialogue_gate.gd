# dialogue_gate.gd — gate availability (this spec: examples/dialogue/dialogue_gate.gd)
# D-65 rev 2: a gate is a pure threshold — no dice, no stream draw, nothing to log.
# R21 re-derivation: r20 export lacked the file; content is Ch5 §8's block verbatim.
class_name DialogueGate
extends RefCounted

static func available(stats: Dictionary, gate: Dictionary) -> bool:
    return stats[gate.stat] >= gate.min        # the ONE declared stat, at-or-above
