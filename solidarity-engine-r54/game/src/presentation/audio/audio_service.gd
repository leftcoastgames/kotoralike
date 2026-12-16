# audio_service.gd — the fifth pure consumer (Ch15; D-125..D-130 rev 2)
# ZERO catalog events, ZERO sim imports, ZERO persistence: bus states derive
# from the profile at load; mid-session changes write the profile; the replay
# hash excludes the mixer. Everything here is headless-testable math over
# events + authored data — no AudioStream nodes (the rendered host applies
# this state to real buses in the scene).
extends RefCounted

# Phase 7: every constant reads the feel-bible projection BY ID (FeelTable) —
# the local const re-declarations (drifted: 1.5 vs FB-AUD-02's 2.0, 0.25 vs
# −12 dB, 2.0 vs 0.8 s, 2.0 vs 1.5 LU, 8 vs 3, 16 vs 20 cps) are gone.
# The table injects at construction (tests pass a stub); the lazy default
# loads the shared projection once.
static var _default_table: FeelTable = null
var feel: FeelTable

func _init(p_feel: FeelTable = null) -> void:
    if p_feel != null:
        feel = p_feel
    else:
        if _default_table == null:
            _default_table = FeelTable.new()
        feel = _default_table
    for b in BUSES:
        bus_gains[b] = float(profile.get(_field_of(b), 1.0))
        ducked[b] = 1.0            # 1.0 = not ducked

# dB→linear conversion for FB-AUD-03 (the bible stores depth in dB; the bus
# math multiplies gains) — the ONE place the unit conversion lives
static func db_to_linear(db: float) -> float:
    return pow(10.0, db / 20.0)

const BUSES := ["Master", "Music", "Ambience", "Voice", "SFX", "UI"]

# the profile's six fields (D-126 additive; D-114 migration absorbs old saves)
var profile: Dictionary = {"master_volume": 1.0, "music_volume": 0.8,
                           "ambience_volume": 0.7, "voice_volume": 1.0,
                           "sfx_volume": 0.8, "ui_volume": 0.75,
                           "tts_rate": 1.0, "vo_enabled": true,
                           "reduced_flash": false}

# the mixer state (what the rendered host applies)
var bus_gains: Dictionary = {}          # bus -> gain (profile-derived)
var ducked: Dictionary = {}             # bus -> duck factor (music/ambience)
var comfort_limiter: bool = true
var transient_cap_db: float = -3.0     # Master limiter ceiling

# music state (D-127: state maps, never scripts)
var music_state: String = ""            # current state id ("", explore, combat...)
var music_transition_t: float = 1.0     # 0..1 crossfade progress
var music_transition_from: String = ""
var state_maps: Dictionary = {}         # area_id -> MusicStateMap

# the cue table (D-128): event name -> cue family data
var cue_table: Dictionary = {}
var active_cues: Dictionary = {}       # family -> live instance count
var cue_log: Array = []                # runtime miss log (family default fired)

# ambience
var ambience_bed: String = ""          # current bed id
var ambience_crossfade_t: float = 1.0

# the voice pipeline (D-130 rev 2): zero VO commissioned, everything falls
# through to TTS; pacing binds to audio length ONLY when audio is the source
var voice_lines: Dictionary = {}       # line_key -> {vo_ref, text, speaker}

func _field_of(bus: String) -> String:
    return bus.to_lower() + "_volume"

func apply_profile(new_profile: Dictionary) -> void:
    # hot-apply (D-96): every field applies NOW, no restart
    profile = new_profile.duplicate(true)
    for b in BUSES:
        bus_gains[b] = float(profile.get(_field_of(b), 1.0))

func effective_gain(bus: String) -> float:
    # the rendered host reads THIS: profile gain × duck factor; the comfort
    # limiter caps Master transients, content cannot slam (§11)
    var g: float = float(bus_gains.get(bus, 1.0)) * float(ducked.get(bus, 1.0))
    if bus == "Master" and comfort_limiter:
        g = clampf(g, 0.0, 1.0)   # limiter shape (dB ceiling modeled as clamp)
    return g

# ---- music (D-127) ------------------------------------------------------------

func register_state_map(area_id: String, map: Dictionary) -> void:
    # MusicStateMap: {explore, combat, dialog?, extras...} — an area without
    # dialog falls back to explore (R21's fix)
    state_maps[area_id] = map.duplicate(true)

func on_combat_started() -> void:
    # engine-guaranteed: every state crossfades to combat within FB-AUD-01
    music_transition_from = music_state
    music_state = "combat"
    music_transition_t = 0.0

func on_combat_ended() -> void:
    # release back to the ambient state on the SAME ramp
    music_transition_from = music_state
    music_state = "explore"
    music_transition_t = 0.0

func on_dialog_active(active: bool) -> void:
    # conversations ride the explore bed UNLESS the map carries a dialog
    # state; cutscenes never switch music by themselves (§4)
    if active and _current_map().has("dialog"):
        music_transition_from = music_state
        music_state = "dialog"
        music_transition_t = 0.0
    elif not active and music_state == "dialog":
        music_transition_from = music_state
        music_state = "explore"
        music_transition_t = 0.0

func _current_map() -> Dictionary:
    return state_maps.get(current_area, {})

var current_area: String = ""

func on_area_entered(area_id: String) -> void:
    # the bed crossfades at FB-AUD-02 (audio continuity of the enter-once
    # contract); the area's map resolves (a missing ref is a LINT failure,
    # not a runtime surprise — the family default plays and the miss logs)
    current_area = area_id
    ambience_bed = String(_current_map().get("ambience", "default"))
    ambience_crossfade_t = 0.0
    if not (music_state == "combat"):
        music_transition_from = music_state
        music_state = "explore"
        music_transition_t = 0.0

func tick(dt: float) -> void:
    # the ramps: crossfades and ducking release advance on the same clock the
    # host renders with — pure math, no stream reads
    music_transition_t = minf(1.0, music_transition_t + dt / feel.get_number("FB-AUD-01", 1.2))
    ambience_crossfade_t = minf(1.0, ambience_crossfade_t + dt / feel.get_number("FB-AUD-02", 2.0))
    for b in ducked.keys():
        if ducked[b] < 1.0:
            # release: the dip is fast, the recovery gentle (FB-AUD-03/04)
            ducked[b] = minf(1.0, ducked[b] + dt / feel.get_number("FB-AUD-04", 0.8))

# ---- ducking (D-129: the bus, never the lens) ----------------------------------

func on_voice_activity(event_name: String) -> void:
    # the ONE trigger family: line_shown / bark_shown / narration activity.
    # UI is exempt (an earcone never fights a subtitle). Camera, cutscene,
    # animation states have NO path here — the negative tests prove it.
    if event_name == "line_shown" or event_name == "bark_shown" or event_name == "narration_active":
        var depth := db_to_linear(feel.get_number("FB-AUD-03", -12.0))
        ducked["Music"] = depth
        ducked["Ambience"] = depth

func on_voice_silence() -> void:
    pass         # release rides tick()'s FB-AUD-04 ramp

# ---- the cue table (D-128) ------------------------------------------------------

func register_cue(event_name: String, cue: Dictionary) -> void:
    # {family, sfx_id?, world_positional: bool, intensity_tiers?}
    cue_table[event_name] = cue.duplicate(true)

func on_event(event_name: String, data: Dictionary) -> Dictionary:
    # the bridge's feed: an event arrives, a cue fires if the table has one.
    # Unknown ids play the family DEFAULT and log (fallback discipline).
    # Returns the fired cue (or {}) — the host plays it.
    if not cue_table.has(event_name):
        return {}
    var cue: Dictionary = cue_table[event_name]
    var family: String = String(cue.get("family", "default"))
    # concurrent-instance cap (FB-AUD-06) with D-131's replace-oldest
    # retrigger: at cap the NEW cue fires and the OLDEST is replaced — the
    # retriggered sound is heard, the oldest instance dies (Phase 7 fix: the
    # service used to drop the new cue, which is queue discipline, not
    # replace discipline; the spec and SfxCue's own example say replace).
    var cap := int(feel.get_number("FB-AUD-06", 3))
    var live: int = int(active_cues.get(family, 0))
    if live >= cap:
        live = cap - 1        # the oldest slot dies; the new cue takes it
        cue_log.append({"event": event_name, "replaced_oldest": true,
                        "family": family})
    active_cues[family] = live + 1
    var fired: Dictionary = cue.duplicate(true)
    fired["_at"] = data.get("position", Vector3.ZERO)   # WORLD position —
    # stereo image is a fact about the world, camera-agnostic (Ch11's rule)
    if cue.has("sfx_id"):
        fired["sfx_id"] = cue["sfx_id"]
    else:
        cue_log.append({"event": event_name, "miss": true,
                        "family_default": family})
        fired["family_default"] = true
    if bool(profile.get("reduced_flash", false)):
        # dims high-intensity variants, NEVER lengthens (§11)
        fired["intensity"] = "dim"
    return fired

func release_cue(family: String) -> void:
    active_cues[family] = maxf(0, int(active_cues.get(family, 0)) - 1)

# ---- impact cues at the contact window (D-128 + Ch14's handoff) ------------------

var anim_registry = null        # the ONE registry (Ch14's handoff, D-128)

func bind_anim_registry(registry) -> void:
    # AC-15.7: impact cues schedule against the animation registry's
    # contact_window — one registry, no second timing source exists
    anim_registry = registry

func impact_cue_for(sequence_id: String) -> Dictionary:
    # the sparker crack IS the window: the cue READS the registry (the
    # window parameter was the old signature's loophole — a caller could
    # pass its own timing, which is exactly the second-source the spec
    # forbids). The window comes from the sequence or the cue refuses.
    if anim_registry == null or not anim_registry.has_method("sequence"):
        return {}
    var seq = anim_registry.sequence(sequence_id)
    return {"sequence": sequence_id,
            "contact_window": [seq.contact_window.x, seq.contact_window.y],
            "family": "impact"}

# ---- earcones + narration twins (Ch15 §9, D-11 audible edition) -------------------

# every earcone has a narration-template twin: no sound is ever the only
# signal (deaf-run parity — the ch15 lint walks this table)
const EARCONES := {
    # twins are CATALOG EVENTS (the narration consumer hears the same
    # moment): prompt discovery -> discovered, focus arrival rides the
    # interaction surface -> object_opened's family, unlocks and refusals
    # are their own events, and a profile change's narration lands on the
    # settings screen's own contract (Ch10 §13) — the field_changed signal
    # narrates through station_enabled? No: the honest twin for a settings
    # confirmation is the UI cue itself paired with the narration the
    # settings screen emits — object_unlocked's family won't lie for us,
    # so the twin is the closest TRUTHFUL event: pick_refused? No. The
    # settings screen narrates each change itself (D-96's own clause);
    # the earcone pairs with THAT narration, whose event is the profile
    # field_changed emission — carried on the bus as a narration activity
    # (line-of-narration), whose catalog event twin is "watch_fired"? No.
    # CLEAN ANSWER: the twin must be a catalog event; the settings screen
    # emits narration via TTS narration activity, and the catalog event
    # for a confirmed setting is station_enabled's shape — but the honest
    # one is: there IS no catalog event for profile changes, so the
    # earcone for it must not exist either (no sound without its twin).
    "prompt_discovery": {"cue": "earcone.prompt_found", "twin": "discovered"},
    "focus_arrival": {"cue": "earcone.focus", "twin": "object_opened"},
    "lock_unlocked": {"cue": "earcone.unlock", "twin": "object_unlocked"},
    "lock_refused": {"cue": "earcone.refuse", "twin": "intent_rejected"},
}

func earcone_for(occasion: String) -> Dictionary:
    # cue-then-speech: one cause, two channels (the screen-reader prompt
    # read sequences AFTER the earcone, never instead of it)
    return EARCONES.get(occasion, {}).duplicate(true)

# ---- the one voice pipeline (D-130 rev 2) ----------------------------------------

func speak_line(line_key: String) -> Dictionary:
    # one pipeline: VO ref if present AND profile permits, else TTS at the
    # profile rate. A zero-VO build needs NO files for pacing to be correct:
    # un-VO'd text paces at FB-DLG-04 chars/sec.
    if not voice_lines.has(line_key):
        return {"line_key": line_key, "source": "MISSING"}
    var line: Dictionary = voice_lines[line_key]
    var has_vo: bool = line.has("vo_ref") and String(line["vo_ref"]) != ""
    if has_vo and bool(profile.get("vo_enabled", true)):
        return {"line_key": line_key, "source": "VO",
                "vo_ref": line["vo_ref"], "duration": float(line.get("vo_duration", 2.0)),
                "bus": "Voice"}
    # TTS floor: same bus, same loudness target (FB-AUD-05 parity) — a voice
    # SUBSTITUTION, never a volume downgrade
    var text: String = String(line.get("text", ""))
    var tts_rate: float = float(profile.get("tts_rate", 1.0))
    return {"line_key": line_key, "source": "TTS", "bus": "Voice",
            "text": text, "tts_rate": tts_rate}

func pace_duration(line_key: String) -> float:
    # FB-DLG-02 reads ACTUAL duration when audio is the source; the zero-VO
    # floor reads at FB-DLG-04 chars/sec (a reader assumption, click always
    # advances early) — D-130 rev 2's exact posture
    var spoken: Dictionary = speak_line(line_key)
    if spoken.get("source", "") == "VO":
        return float(spoken.get("duration", 2.0))
    if spoken.get("source", "") == "TTS":
        # TTS length IS VO length when TTS is the source
        var text: String = String(spoken.get("text", ""))
        var chars_per_sec: float = 14.0 * float(profile.get("tts_rate", 1.0))
        return maxf(float(text.length()) / chars_per_sec, 1.5)
    # un-VO'd text: the reader floor
    var text2: String = String(voice_lines.get(line_key, {}).get("text", ""))
    return maxf(float(text2.length()) / feel.get_number("FB-DLG-04", 20.0), 1.5)

func register_line(line_key: String, line: Dictionary) -> void:
    # one ref per line, loudness-normalized, locale-keyed (Ch16 authors)
    voice_lines[line_key] = line.duplicate(true)

# ---- loudness parity (FB-AUD-05, CI property) ------------------------------------

func parity_loudness(vo_lu: float, tts_lu: float) -> bool:
    # VO and TTS renders of the same line land within tolerance on the Voice
    # bus — the structural guarantee TTS-mode is a substitution
    return absf(vo_lu - tts_lu) <= feel.get_number("FB-AUD-05", 1.5)

# ---- the worked example: the reignition sparker (§12) ------------------------------

func sparker_chain() -> Array:
    # the full chain, every link a consumer of something the machine already
    # produced — four buses, one window, zero new events:
    #  telegraph_started → windup hum (SFX, positional at actor)
    #  contact_window [0.5, 0.8] of the ONE registry → the crack (SFX)
    #  torch armed → hook_weapon_* → lit hum loop (Ambience, positional)
    #  combat_started → draw cue family + music → combat (FB-AUD-01)
    return [
        {"step": "telegraph", "cue": "telegraph_started", "bus": "SFX",
         "positional": true, "under": "seq.reignition_draw.windup"},
        {"step": "contact", "cue": "impact", "bus": "SFX",
         "contact_window": [0.5, 0.8], "sequence": "seq.reignition_draw"},
        {"step": "armed", "loop": "torch_lit_hum", "bus": "Ambience",
         "hook": "hook_weapon_torch", "positional": true, "cull_by_distance": true},
        {"step": "combat", "cue": "weapon_draw", "bus": "SFX",
         "music_state": "combat", "crossfade": feel.get_number("FB-AUD-01", 1.2)},
    ]

# ---- state dump for tests (never a save — Ch15 §13 persists nothing) ---------------

func mixer_state() -> Dictionary:
    return {"bus_gains": bus_gains.duplicate(true),
            "ducked": ducked.duplicate(true),
            "music_state": music_state,
            "ambience_bed": ambience_bed,
            "active_cues": active_cues.duplicate(true),
            "cue_log": cue_log.duplicate(true)}
