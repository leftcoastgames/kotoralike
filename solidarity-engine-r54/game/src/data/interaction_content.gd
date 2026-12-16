# interaction_content.gd — the Spire bunk-room interactables (Ch10 §5 worked
# example + Ch7 container/printer content). The bulkhead is the canonical
# sealed-door gate: pair [Spatial, Logical], threshold 14. Lockers carry
# fixed + weighted loot; the medprinter is the license-gated station.
extends Resource

const INTERACTABLES := [
    {"id": "bulkhead_armory", "kind": "DOOR",
     "prompt_key": "prompt_open", "position": Vector3(0, 0, -5.5),
     "lock": {"stat_pair": ["SPATIAL", "LOGICAL"], "threshold": 14, "pool": "LEADER"},
     "flags": {"bashable": false}},
    {"id": "locker_a", "kind": "CONTAINER",
     "prompt_key": "prompt_open", "position": Vector3(-4.0, 0, 4.5),
     "contents": "fixed_locker_a"},
    {"id": "locker_b", "kind": "CONTAINER",
     "prompt_key": "prompt_open", "position": Vector3(-1.8, 0, 4.5),
     "contents": "weighted_locker_b"},
    {"id": "medprinter", "kind": "STATION",
     "prompt_key": "prompt_print", "position": Vector3(4.0, 0, 4.5),
     "service_gate": {"stat_pair": ["LOGICAL"], "threshold": 12, "pool": "LEADER"}},
]

const CONTAINER_CONTENTS := {
    "fixed_locker_a": {"fixed": [
        {"item": "item.medpac", "count": 2},
        {"item": "item.parts", "count": 3},
    ]},
    "weighted_locker_b": {"table": [
        {"item": "item.chem_vial", "weight": 60, "count": 1},
        {"item": "item.reflex_coil", "weight": 30, "count": 1},
        {"item": "item.torch_upgr", "weight": 10, "count": 1},
    ]},
}

# D-87 NPC reactions: ChoiceMemory conditions + watch-vocabulary effects.
# The docks quartermaster has heard about the mutiny (Phase 10's bridge/
# hold/docks content); stance decides the greeting. Once-rules persist in
# the world diff's reaction_fired; bark variants draw from stream(npc,"bark").
const REACTIONS := [
    {"id": "rx_quartermaster_cold", "npc": "npc.quartermaster", "once": true,
     "when": {"choice": {"scope": "global", "id": "mutiny.stance",
                         "token": "CHOICE.MUTINY.LOYALIST"}},
     "effects": [{"flag_set": {"scope": "npc", "id": "stock_locked", "value": true}}],
     "bark": {"variants": ["bark_qm_cold_1", "bark_qm_cold_2", "bark_qm_cold_3"]}},
    {"id": "rx_quartermaster_warm", "npc": "npc.quartermaster", "once": true,
     "when": {"choice": {"scope": "global", "id": "mutiny.stance",
                         "token": "CHOICE.MUTINY.REBEL"}},
     "effects": [{"grant_item": {"item": "item.medpac", "count": 1, "to": "party"}}],
     "bark": {"variants": ["bark_qm_warm_1", "bark_qm_warm_2"]}},
]
