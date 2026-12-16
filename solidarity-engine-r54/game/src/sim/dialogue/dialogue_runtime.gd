# dialogue_runtime.gd — the DM-backed conversation walker (D-03 rev 2's
# port, E-163). The hand-rolled "DM-shaped" graph is REPLACED by the real
# Dialogue Manager: conversations author in DM syntax, the DM compiler
# builds the resource (create_resource_from_text — pure GDScript,
# headless), and this runtime walks it via get_next_dialogue_line. The
# BRIDGE's contract is unchanged (current_node/options/advance/done +
# line_duration pacing): the DM lines map onto the bridge's node shape
# (speaker, text_key, options with tags); the do-line mutations execute
# through the DM state adapter (the bridge's own mutation vocabulary —
# real writes, real events, never DM touching the sim).
# Deterministic by construction: no stream draws anywhere in the path.
extends RefCounted

const DM_SCRIPT := "res://addons/dialogue_manager/dialogue_manager.gd"

# A conversation is: {id, source: <DM-syntax text>}. Line text = TLK keys.
var data: Dictionary = {}
var node_id: String = ""
var convo_id: String = ""
var done: bool = false

var _dm: Node = null                  # the DialogueManager instance (headless)
var _resource: Resource = null        # the compiled DialogueResource
var _line_cache: Dictionary = {}      # node_id -> DialogueLine (mutations once)
var _adapter = null                   # the DMStateAdapter (set per advance)

static func parse_tags(raw) -> Dictionary:
    # "# cam: CLOSE · # wait" -> {"cam": "CLOSE", "wait": true} — accepts a
    # raw string or DM's PackedStringArray of tag strings
    var s := ""
    if raw is PackedStringArray or raw is Array:
        for part in raw:
            s += "#" + String(part)
    else:
        s = String(raw)
    var out: Dictionary = {}
    for part in s.split("#"):
        var p := part.strip_edges()
        if p == "":
            continue
        var seg := p.split(":")
        var key := seg[0].strip_edges().to_lower()
        var value: String = seg[1].strip_edges() if seg.size() > 1 else ""
        out[key] = value if value != "" else true
    return out

func load_conversation(convo: Dictionary) -> void:
    # compiles the DM-syntax source into the walkable resource
    data = convo
    node_id = ""
    convo_id = String(convo.get("id", ""))
    done = false
    _line_cache = {}
    if _dm == null:
        _dm = load(DM_SCRIPT).new()
    _resource = _dm.create_resource_from_text(String(convo.get("source", "")))
    assert(_resource != null, "DM_COMPILE_FAILED: %s" % convo_id)
    node_id = String(_resource.first_cue)
    _line_cache[node_id] = _dm.get_next_dialogue_line(_resource, node_id, [])

func dispose() -> void:
    # frees the DM instance (a Node — the RefCounted runtime dies with its
    # last reference)
    if _dm != null:
        _dm.free()
        _dm = null
    _resource = null
    _line_cache = {}

func current_node() -> Dictionary:
    # the bridge's node shape, mapped from the DM line (cached: a node's
    # line is fetched once — its mutations can never re-run on re-reads)
    var line: Variant = _line_cache.get(node_id, null)
    if line == null:
        line = _dm.get_next_dialogue_line(_resource, node_id, [])
        _line_cache[node_id] = line
    if line == null or not line is DialogueLine:
        return {}
    var tags := parse_tags(line.tags)
    var options: Array = []
    var responses: Array = line.responses if line.responses != null else []
    for i in range(responses.size()):
        var r = responses[i]
        var opt_tags := parse_tags(r.tags)
        _fold_gate_tag(opt_tags)
        var opt: Dictionary = {
            "text_key": String(r.text),
            "mutations": [],          # the do-lines: executed by DM via the adapter
            "goto": String(r.next_id),
            "tags": opt_tags,
        }
        options.append(opt)
    var node: Dictionary = {
        "speaker": String(line.character),
        "text_key": String(line.text),
        "options": options,
        "tags": tags,
    }
    # the bridge's pacing reads delay as a node field (the old format's
    # authoring); the DM tag carries it — fold it across
    if tags.has("delay"):
        node["delay"] = float(tags["delay"])
    return node

func options_for(_sheet: Dictionary, _present: Array) -> Array:
    # compat surface (the bridge reads current_node directly); gated
    # options render locked and dimmed with the requirement visible
    # (Ch5 §8/D-65 rev 2) — conditions resolve in the BRIDGE, never here
    return current_node().get("options", [])

func advance(option_index: int, adapter = null) -> Dictionary:
    # takes the option: DM executes the response's do-lines against the
    # adapter (the bridge's mutation vocabulary — the same writes as the
    # hand-rolled runtime), the graph moves to the response's goto.
    # Returns the option the bridge's flow expects ({} on terminal).
    _adapter = adapter
    var line: Variant = _line_cache.get(node_id, null)
    if line == null:
        line = _dm.get_next_dialogue_line(_resource, node_id, [])
        _line_cache[node_id] = line
    if line == null or not line is DialogueLine:
        done = true
        return {}
    var responses: Array = line.responses if line.responses != null else []
    if option_index < 0 or option_index >= responses.size():
        done = true
        return {}
    var r = responses[option_index]
    var opt: Dictionary = {"text_key": String(r.text), "goto": String(r.next_id)}
    var next_id := String(r.next_id)
    if next_id == "" or next_id == "END" or next_id.begins_with("!"):
        done = true
        return opt
    # the transition: DM resolves the goto AND fires the response's
    # mutations (via the adapter) as it fetches the next line — once
    var next_line: Variant = _dm.get_next_dialogue_line(_resource, next_id,
        [adapter] if adapter != null else [])
    _line_cache[next_id] = next_line
    if next_line == null or not next_line is DialogueLine:
        done = true
        return opt
    node_id = next_id
    # a terminal line (no responses): the bridge ends after its line plays
    if next_line.responses == null or next_line.responses.is_empty():
        done = false      # the bridge's closers' rule: the line plays, THEN _end
    return opt

func line_duration(text_len: int, delay: float, chars_per_sec: float, floor_s: float) -> float:
    # FB-DLG-02 (Ch5 §10): max(reading estimate, delay, FB-DLG-01 floor).
    # VO/TTS-sourced durations are FB-DLG-01's scope (rev 2) — presentation.
    return maxf(maxf(float(text_len) / chars_per_sec, delay), floor_s)

static func _fold_gate_tag(tags: Dictionary) -> void:
    # DM tags parse to strings; the bridge's gate wants a Dictionary
    # {stat, min} — "gate: INTERPERSONAL 16" folds across
    if tags.has("gate") and tags["gate"] is String:
        var parts: Array = String(tags["gate"]).split(" ")
        if parts.size() >= 2:
            tags["gate"] = {"stat": String(parts[0]).to_upper(),
                "min": int(parts[parts.size() - 1])}
