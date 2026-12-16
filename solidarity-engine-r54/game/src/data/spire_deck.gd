# spire_deck.gd — Phase 4's content pass: three connected areas + the cold-open
# spine (Ch8 §3 shape; Ch12 §12's worked example as data). The bunk room is
# the Phase 1-3 fixture room; the corridor connects it to the armory behind
# the locked bulkhead; the armory carries the elite encounter + the printer.
extends Resource

const CAMERA_STYLES := {
    "style.bunk_indoor": {"distance": 4.5, "pitch": 0.55, "height": 2.2, "viewangle": 0.0},
    "style.corridor_tight": {"distance": 3.6, "pitch": 0.62, "height": 1.9, "viewangle": 0.0},
    "style.armory_wide": {"distance": 5.4, "pitch": 0.48, "height": 2.6, "viewangle": 0.2},
}

const AREAS := [
    {"id": "spire.bunk_room", "name_key": "area_bunk_room_name",
     "camera_style": "style.bunk_indoor",
     # r40 (E-160): the authored walkable surface + the room graph — the
     # pass-III world_nav host consumes these (NavigationServer3D map per
     # area; polygons clockwise from +Y, FULL-EDGE adjacency)
     "nav_graph": {
         "polys": [
             [[-6.0, 0, -6.0], [6.0, 0, -6.0], [6.0, 0, 6.0], [-6.0, 0, 6.0]],
         ],
         "rooms": [
             {"id": "bunk_main", "center": Vector3(0, 0, 0), "size": Vector3(12, 4, 12)},
         ],
     },
     "marks": [{"id": "entry_from_corridor", "position": Vector3(0, 0, 4.2)}],
     "instances": [
         {"id": "locker_a", "kind": "CONTAINER", "position": Vector3(-4.0, 0, 4.8),
          "contents": {"fixed": [{"item": "item.medpac", "count": 2}, {"item": "item.parts", "count": 3}]}},
         {"id": "locker_b", "kind": "CONTAINER", "position": Vector3(-1.8, 0, 4.8),
          "contents": {"table": [{"item": "item.chem_vial", "weight": 60, "count": 1},
                                   {"item": "item.reflex_coil", "weight": 30, "count": 1}]}},
         {"id": "bulkhead_to_corridor", "kind": "DOOR", "position": Vector3(0, 0, -5.8),
          "linked_to": {"area": "spire.corridor", "entry_point": "entry_from_bunk"}},
         {"id": "raider_bunk", "kind": "CREATURE", "ref_id": "cre.boarder_raider",
          "position": Vector3(2.5, 0, 1.5), "spawn_flags": {"faction": "hostile"},
          "heartbeat_cadence": 3},
     ],
     "triggers": []},
    {"id": "spire.corridor", "name_key": "area_corridor_name",
     "camera_style": "style.corridor_tight",
     "marks": [{"id": "entry_from_bunk", "position": Vector3(0, 0, 4.5)},
               {"id": "entry_from_armory", "position": Vector3(0, 0, -4.5)}],
     "nav_graph": {
         "polys": [
             [[-1.5, 0, -5.0], [1.5, 0, -5.0], [1.5, 0, 5.0], [-1.5, 0, 5.0]],
         ],
         "rooms": [
             {"id": "corridor_run", "center": Vector3(0, 0, 0), "size": Vector3(3, 4, 10)},
         ],
     },
     "instances": [
         {"id": "door_to_bunk", "kind": "DOOR", "position": Vector3(0, 0, 5.0),
          "linked_to": {"area": "spire.bunk_room", "entry_point": "entry_from_corridor"}},
         {"id": "bulkhead_to_armory", "kind": "DOOR", "position": Vector3(0, 0, -5.0),
          "lock": {"stat_pair": ["SPATIAL", "LOGICAL"], "threshold": 14, "pool": "LEADER"},
          "linked_to": {"area": "spire.armory", "entry_point": "entry_from_corridor"}},
         {"id": "medprinter", "kind": "STATION", "position": Vector3(2.0, 0, 0),
          "service_gate": {"stat_pair": ["LOGICAL"], "threshold": 12, "pool": "LEADER"}},
     ],
     "triggers": [
         # the corridor ambush: crossing the trigger volume mid-corridor with
         # the mutiny resolved REBEL-side wakes the watchman (force_combat →
         # SCRIPT, D-67's shape; the "conversation goes wrong" beat)
         {"id": "trig_corridor_ambush", "events": ["ENTER"], "once": true,
          "volume": {"center": Vector3(0, 0, 0), "half_extents": Vector3(1.5, 2.0, 1.5)},
          "when": {"choice": {"scope": "global", "id": "mutiny.stance",
                                   "token": "CHOICE.MUTINY.REBEL"}},
          "effects": [{"force_combat": {}}]},
     ]},
    {"id": "spire.armory", "name_key": "area_armory_name",
     "camera_style": "style.armory_wide",
     # AreaNavGraph (Ch8 §3, PTH analog): blockers are vertical wall
     # segments (p1->p2 on the XZ plane, infinite height) — LOS tests and
     # (Phase 12) pathfinding consume them. The crate wall splits the
     # armory: a grenade thrown past it does not contest what it shields.
     # r40 (E-160): the crate wall keeps E-105's exact segment; the polys
     # author the walkable surface AROUND it — near/far sheets (z offsets
     # -0.3/-0.7 leave the wall's band unwalkable) bridged by the left/right
     # bands (x beyond the wall's span), so paths route around the crates,
     # never through them. Full-edge adjacency throughout.
     "nav_graph": {"blockers": [
         {"p1": Vector3(-1.2, 0, -0.5), "p2": Vector3(1.2, 0, -0.5)},
     ],
     "polys": [
         # near sheet (entry side, z -0.3..6): left / mid / right
         [[-6.0, 0, -0.3], [-1.2, 0, -0.3], [-1.2, 0, 6.0], [-6.0, 0, 6.0]],
         [[-1.2, 0, -0.3], [1.2, 0, -0.3], [1.2, 0, 6.0], [-1.2, 0, 6.0]],
         [[1.2, 0, -0.3], [6.0, 0, -0.3], [6.0, 0, 6.0], [1.2, 0, 6.0]],
         # the left/right bands (the wall's z band, beyond its x span)
         [[-6.0, 0, -0.7], [-1.2, 0, -0.7], [-1.2, 0, -0.3], [-6.0, 0, -0.3]],
         [[1.2, 0, -0.7], [6.0, 0, -0.7], [6.0, 0, -0.3], [1.2, 0, -0.3]],
         # far sheet (crate-shielded side, z -6..-0.7): left / mid / right
         [[-6.0, 0, -6.0], [-1.2, 0, -6.0], [-1.2, 0, -0.7], [-6.0, 0, -0.7]],
         [[-1.2, 0, -6.0], [1.2, 0, -6.0], [1.2, 0, -0.7], [-1.2, 0, -0.7]],
         [[1.2, 0, -6.0], [6.0, 0, -6.0], [6.0, 0, -0.7], [1.2, 0, -0.7]],
     ],
     "rooms": [
         {"id": "armory_near", "center": Vector3(0, 0, 2.85), "size": Vector3(12, 4, 6.3)},
         {"id": "armory_far", "center": Vector3(0, 0, -3.35), "size": Vector3(12, 4, 5.3)},
     ]},
     "marks": [{"id": "entry_from_corridor", "position": Vector3(0, 0, 4.5)}],
     "instances": [
         {"id": "armory_locker", "kind": "CONTAINER", "position": Vector3(-3.0, 0, 4.8),
          "contents": {"fixed": [{"item": "item.torch_upgr", "count": 1},
                                   {"item": "item.plating_vest", "count": 1}]}},
         {"id": "armory_elite", "kind": "CREATURE", "ref_id": "cre.boarder_elite",
          "position": Vector3(0, 0, -2.0), "spawn_flags": {"faction": "hostile"},
          "heartbeat_cadence": 2},
     ],
     "triggers": []},
]

# the reference encounters (Ch8 §9 shape — armed by the area content)
const ENCOUNTERS := [
    {"id": "enc_corridor_ambush", "anchor": Vector3(0, 0, 0), "budget": "trash",
     "group": [], "leash": 6.0,
     "waves": [{"delay_ticks": 2, "creatures": [
         {"id": "reinf_watcher", "ref_id": "cre.boarder_raider",
          "position": Vector3(1.2, 0, 2.0)}]}]},
    {"id": "enc_armory_elite", "anchor": Vector3(0, 0, -2.0), "budget": "elite",
     "group": [{"id": "armory_elite"}], "leash": 7.0, "waves": []},
]

# the cold-open spine (Ch12 §12's worked example, as data — one timeline serves
# all three stances via `when`: the REBEL branch shows the corridor ambush
# firing; LOYALIST/STAND_DOWN skip it)
const COLD_OPEN := {
    "id": "cold_open", "skippable": false,      # COLD_OPEN ships non-skippable (D-108)
    "marks": {"crew_mark": {"position": Vector3(0, 0, 2.0)},
              "player_mark": {"position": Vector3(0, 0, 0)}},
    "steps": [
        {"kind": "shot", "framing": "BOTH", "duration": 2.0, "transition": "CUT"},
        {"kind": "letterbox", "on": true},
        {"kind": "stage", "actors": [{"who": "npc.crew", "mark": "crew_mark"},
                                      {"who": "player", "mark": "player_mark"}]},
        {"kind": "line", "speaker": "npc.crew", "text_key": "cold_open_line_1"},
        {"kind": "line", "speaker": "npc.crew", "text_key": "cold_open_line_2"},
        {"kind": "fade", "to": "BLACK", "hold": true},
        {"kind": "fade", "to": "CLEAR"},
        {"kind": "terminator", "exit": "advance_state", "state": "CHAR_GEN"},
    ],
}
