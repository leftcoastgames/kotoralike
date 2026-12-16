# map_service.gd — the D-71 map datasource: ONE store both views read (the
# minimap and the full map cannot disagree because there is nothing to
# disagree about — AC-9.7's property test pins it).
#
# Reveal is VISITED-ONLY fog: the map records where the party has been,
# never what's behind doors. Hostile markers render only while currently
# perceived (the phase-3 snapshot — a patrol that breaks line of sight
# breaks its dot; no radar through walls). Waypoints come from journal
# state. Zero sim writes (AC-9.1): the service consumes events and
# read-only queries, nothing else.
extends RefCounted

var visited_rooms: Dictionary = {}     # area_id -> {room_id: true}
var discovered_objects: Dictionary = {} # area_id -> {object_id: kind} (seen
                                        # containers/doors — Ch8/10 discovery)
var journal_markers: Dictionary = {}   # area_id -> [{room, label_key, quest}]
var perceived_hostiles: Dictionary = {} # area_id -> [actor_id] (the CURRENT
                                         # phase-3 snapshot, replaced each sweep)
var party_positions: Dictionary = {}   # area_id -> {actor_id: Vector3}

func visit_room(area_id: String, room_id: String) -> void:
    if not visited_rooms.has(area_id):
        visited_rooms[area_id] = {}
    visited_rooms[area_id][room_id] = true

func discover_object(area_id: String, object_id: String, kind: String) -> void:
    if not discovered_objects.has(area_id):
        discovered_objects[area_id] = {}
    discovered_objects[area_id][object_id] = kind

func set_journal_marker(area_id: String, marker: Dictionary) -> void:
    # journal_set watch-effects land here (Ch5 §7): {room, label_key, quest}
    if not journal_markers.has(area_id):
        journal_markers[area_id] = []
    # one marker per quest (an update replaces, never stacks)
    var quest := String(marker.get("quest", ""))
    var kept: Array = []
    for m in journal_markers[area_id]:
        if String(m.get("quest", "")) != quest:
            kept.append(m)
    if quest != "":
        kept.append(marker)
    journal_markers[area_id] = kept

func set_perceived(area_id: String, hostiles: Array) -> void:
    # the phase-3 perception snapshot, wholesale: dots appear/disappear
    # EXACTLY with perception (AC-9.7)
    perceived_hostiles[area_id] = hostiles.duplicate(true)

func set_party_position(area_id: String, actor_id: String, pos: Vector3) -> void:
    if not party_positions.has(area_id):
        party_positions[area_id] = {}
    party_positions[area_id][actor_id] = pos

# ---- the one datasource --------------------------------------------------------

func snapshot(area_id: String, room_outlines: Dictionary = {}) -> Dictionary:
    # Both views render THIS (property-test surface: minimap_snapshot ==
    # fullmap_snapshot for the same area). room_outlines: {room_id: Rect2-ish
    # {center, size}} from area data (Ch8) — the caller passes the area's
    # geometry read-only; the service adds the fog truth.
    var rooms: Dictionary = {}
    var seen: Dictionary = visited_rooms.get(area_id, {})
    for room_id in room_outlines:
        rooms[String(room_id)] = {
            "outline": room_outlines[room_id],
            "visited": seen.has(String(room_id))}
    return {"area": area_id, "north_up": true, "rooms": rooms,
            "discovered": discovered_objects.get(area_id, {}).duplicate(true),
            "markers": journal_markers.get(area_id, []).duplicate(true),
            "hostiles": perceived_hostiles.get(area_id, []).duplicate(true),
            "party": party_positions.get(area_id, {}).duplicate(true)}

func unvisited_rooms(area_id: String, room_outlines: Dictionary) -> Array:
    # AC-9.7's fog assertion surface: rooms the party has NOT been to —
    # these never render content in either view
    var out: Array = []
    var seen: Dictionary = visited_rooms.get(area_id, {})
    for room_id in room_outlines:
        if not seen.has(String(room_id)):
            out.append(String(room_id))
    out.sort()
    return out

# ---- persistence (visited fog + discoveries ride the save) -----------------------

func dump() -> Dictionary:
    return {"visited": visited_rooms.duplicate(true),
            "discovered": discovered_objects.duplicate(true),
            "markers": journal_markers.duplicate(true)}

func restore(state: Dictionary) -> void:
    visited_rooms = state.get("visited", {}).duplicate(true)
    discovered_objects = state.get("discovered", {}).duplicate(true)
    journal_markers = state.get("markers", {}).duplicate(true)
    perceived_hostiles = {}     # perception re-snapshots live, never persists
    party_positions = {}
