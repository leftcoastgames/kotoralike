# interactable.gd — Interactable component seed (spec Chapter 10 §3; D-88)
# Game-repo home: src/data/interactable.gd. ONE contract for every
# interactive world instance in the area list (Chapter 8 §3): doors,
# containers, placeables, terminals, stations (printers/benches), NPCs,
# transitions, placed mines. There are no per-type systems — routing effects
# are D-81's grammar (start_dialogue / start_cutscene / force_combat), and a
# transition's effect is Chapter 8 §4's contract wholesale. An interaction
# the grammar cannot express does not exist in v1; the lint says so.
class_name Interactable
extends Resource

enum Kind { DOOR, CONTAINER, PLACEABLE, TERMINAL, STATION, NPC, TRANSITION, MINE }

@export var id: StringName
@export var kind: Kind = Kind.DOOR
@export var prompt_key: StringName = &"prompt.open"   # TLK (D-63) — the verb, not the object name

@export var usepoint: Dictionary = {}   # {position: Vector3, facing: float} — where the leader
                                        # stands and looks; prompt = nearest eligible within
                                        # FB-INT-01 (3.0 m target, M-11) + FB-INT-06 (±60° cone)
@export var lock: WorldGate             # optional (Chapter 10 §5) — doors/containers/terminals/mines;
                                        # a PURE THRESHOLD (D-90 rev 2: dice live in combat only)
@export var service_gate: WorldGate    # optional station enable (D-94) — a dead printer stays
                                        # dark until a sheet that meets it fixes it; the pass writes
                                        # stations_enabled to the world diff, once, permanently.
                                        # The transactions inside (print/craft/affix_upgrade) never
                                        # gate and never roll (D-94)
@export var effects: Array[Dictionary] = []  # watch-grammar rules (Chapter 5 §7) keyed on
                                             # interaction outcomes — same vocabulary as triggers

# Concealment (D-89): a PASSIVE THRESHOLD, never dice — the D-65 discipline,
# world-side. Absent = discoverable by proximity (the phase-3 sweep emits
# discovered{object} exactly once per object; concealed objects need best of
# the pair >= threshold first, or a reveal effect from a watch).
@export var concealed: Dictionary = {}  # {threshold: int, pair: [NATURAL, SPATIAL]} — §6's
                                        # Awareness row

@export var bashable: bool = false      # D-92 rev 2: INSTANT SUCCESS — the bash intent opens any
                                        # bashable object, no roll, always. The price is KotOR 2's
                                        # random breakage: bash_breaks items break at FB-INT-07
                                        # (0.50 default, per-item override), drawn once from
                                        # stream(container, "bash"); key items (droppable: false)
                                        # never break. K2 loot tables declined — loot stays
                                        # authored (Ch.7 §11). Loud: FB-INT-05 ping, both
                                        # directions. No XP; a queue action in combat (FB-CBT-04)
@export var once: bool = false          # one-shot interactables persist consumed in the diff
@export var linked_to: Dictionary = {}  # TRANSITION only: {area, entry_point} — Chapter 8 §4's
                                        # contract (loading → clear → index → spawn → place →
                                        # enter-once) is not restated here
