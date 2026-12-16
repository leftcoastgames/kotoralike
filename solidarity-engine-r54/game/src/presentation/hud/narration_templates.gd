# narration_templates.gd — the D-95 narration contract: EVERY event in the
# combined catalog maps to narration templates in two profiles, terse and
# verbose, TLK-keyed with event-parameter slots (D-63 discipline). The CI
# lint (ch9_narration_coverage) walks the live catalog and fails any event
# lacking both profiles — an unnarratable event is a spec violation at
# authoring time (D-21's policy).
#
# Template slots use {param} substitution against the event payload. The
# narration consumer performs zero sim writes (INV-01) and stages nothing —
# it hears exactly what the HUD hears, on the same flush.
extends RefCounted

# event -> {terse: key, verbose: key}. Keys resolve through the TLK store
# (D-63); the templates below are the v1 English seed strings inline so the
# transport has text on day one — Ch16's migration moves them to TLK files.
const TEMPLATES := {
    # --- combat core (Ch2) ---
    "combat_started": {"terse": "Fight.", "verbose": "Combat begins — {reason}.", "class": 1},
    "combat_ended": {"terse": "Fight over.", "verbose": "Combat ends — {outcome}.", "class": 1},
    "round_started": {"terse": "Round {round}.", "verbose": "Round {round} begins.", "class": 2},
    "initiative_rolled": {"terse": "Initiative.", "verbose": "{actor} rolls initiative {score}.", "class": 3},
    "action_resolved": {"terse": "{actor} hits.", "verbose": "{actor}'s {ability} {tier} on {target} — {damage} damage.", "class": 1},
    "damage_applied": {"terse": "{target} hurt.", "verbose": "{target} takes {amount} damage.", "class": 1},
    "aoe_resolved": {"terse": "Blast.", "verbose": "{thrower}'s {item} bursts — {hits} contested.", "class": 1},
    "aoe_blocked": {"terse": "Cover.", "verbose": "The blast never reaches {target} — cover holds.", "class": 2},
    "downed": {"terse": "{actor} down.", "verbose": "{actor} is down and needs revival.", "class": 1},
    "revived": {"terse": "{actor} up.", "verbose": "{actor} is back on their feet.", "class": 1},
    "actor_died": {"terse": "{actor} dead.", "verbose": "{actor} dies.", "class": 1},
    "kill_credit": {"terse": "Kill.", "verbose": "{killer} takes the kill on {victim}.", "class": 1},
    "telegraph_started": {"terse": "Incoming.", "verbose": "{actor} winds up — {ability} incoming.", "class": 2},
    "arming_changed": {"terse": "Armed.", "verbose": "{actor} arms {ability}.", "class": 2},
    "battery_changed": {"terse": "Battery.", "verbose": "{actor}'s battery at {segments}.", "class": 2},
    "stance_changed": {"terse": "Stance.", "verbose": "{actor} shifts stance.", "class": 2},
    "solo_mode_changed": {"terse": "Solo.", "verbose": "You walk alone.", "class": 2},
    "queue_changed": {"terse": "Queue.", "verbose": "{actor}'s queue changes.", "class": 3},
    "threat_lead_changed": {"terse": "Threat.", "verbose": "{actor} now leads the threat table.", "class": 2},
    "intent_rejected": {"terse": "Refused.", "verbose": "Refused — {reason}.", "class": 1},
    # --- r22: stealth (Ch2 §4.6, D-148) + the disengage (D-149) ---
    "stealth_changed": {"terse": "Stealth {to}.", "verbose": "{actor} is {to}.", "class": 2},
    "stealth_detected": {"terse": "Spotted.", "verbose": "{observer} spots {hider}.", "class": 2},
    # --- r40 (E-160): the support battery's heal record ---
    "heal_applied": {"terse": "{target} patched.", "verbose": "{actor} patches {target} — {amount} restored.", "class": 2},
    # --- r22 pass IV (F-19): the coalesced damage summary — several
    # class-1 hits on one subject speak as ONE line (count + total),
    # never "Hit for five. Hit for four." ---
    "hits_taken": {"terse": "{count} hits, {total}.", "verbose": "{count} hits — {total} total.", "class": 1},
    # --- r22 pass III (D-151/AC-1.16): the per-step sweep's discovery record —
    # a party actor's sight of a hostile, stamped with the physics step ---
    "perceived": {"terse": "Contact.", "verbose": "{observer} sees {discovered}.", "class": 2},
    "stealth_broken": {"terse": "Stealth broken.", "verbose": "{actor}'s stealth breaks — {cause}.", "class": 2},
    "untargeted": {"terse": "Untargeted.", "verbose": "{actor} breaks off — the fight continues.", "class": 2},
    # --- r22 pass II (D-150): the per-tick movement record joins the replay;
    # the narration queue policy (Ch10 §12) puts these in the suppressed
    # lowest class — coverage is the D-95 contract, spam is the consumer's
    # to filter, not the template's to omit
    "moved": {"terse": "Moved.", "verbose": "{actor} moves.", "class": 3},
    # --- progression (Ch3) ---
    "xp_gained": {"terse": "XP.", "verbose": "{actor} gains {amount} experience.", "class": 2},
    "level_up": {"terse": "Level up.", "verbose": "{actor} reaches level {to}.", "class": 2},
    "ability_learned": {"terse": "Learned.", "verbose": "{actor} learns {ability}.", "class": 2},
    "spend_pick": {"terse": "Pick spent.", "verbose": "{actor} spends a pick on {ability}.", "class": 2},
    "pick_refused": {"terse": "Refused.", "verbose": "Pick refused — {reason}.", "class": 1},
    "stat_raised": {"terse": "Raised.", "verbose": "{actor}'s {stat} rises to {to}.", "class": 2},
    "action_granted": {"terse": "Granted.", "verbose": "{actor} is granted {ability}.", "class": 2},
    # --- party (Ch4) ---
    "party_changed": {"terse": "Party.", "verbose": "The active party changes.", "class": 2},
    "leader_switched": {"terse": "Lead.", "verbose": "{to} takes the lead.", "class": 2},
    "companion_joined": {"terse": "Joined.", "verbose": "{companion} joins the party.", "class": 2},
    # --- dialogue & choice (Ch5) ---
    "dialog_started": {"terse": "Talk.", "verbose": "Conversation begins with {npc}.", "class": 2},
    "dialog_ended": {"terse": "Done.", "verbose": "Conversation ends — {outcome}.", "class": 2},
    "line_shown": {"terse": "{speaker}.", "verbose": "{speaker}: {text_key}.", "class": 2},
    "choice_made": {"terse": "Chose.", "verbose": "Choice made — {option}.", "class": 2},
    "choice_flag_set": {"terse": "Noted.", "verbose": "The world notes your choice.", "class": 2},
    "journal_updated": {"terse": "Journal.", "verbose": "Journal updated — {quest}.", "class": 2},
    "watch_fired": {"terse": "Watch.", "verbose": "A watch fires.", "class": 2},
    "trigger_fired": {"terse": "Trigger.", "verbose": "A trigger fires.", "class": 2},
    "reaction_fired": {"terse": "Reaction.", "verbose": "{npc} reacts.", "class": 2},
    "npc_barked": {"terse": "Bark.", "verbose": "{npc}: {bark_key}.", "class": 2},
    "bark_suppressed": {"terse": "", "verbose": "", "class": 3},   # cooldown telemetry — silence is correct
    # --- items (Ch7) ---
    "item_acquired": {"terse": "Got.", "verbose": "Acquired {item}.", "class": 2},
    "item_removed": {"terse": "Lost.", "verbose": "Removed {item}.", "class": 2},
    "item_used": {"terse": "Used.", "verbose": "{actor} uses {item}.", "class": 2},
    "item_equipped": {"terse": "On.", "verbose": "{actor} equips {item}.", "class": 2},
    "item_unequipped": {"terse": "Off.", "verbose": "{actor} unequips {item}.", "class": 2},
    "item_crafted": {"terse": "Crafted.", "verbose": "Crafted {item}.", "class": 2},
    "item_printed": {"terse": "Printed.", "verbose": "Printed {item}.", "class": 2},
    "upgrade_affixed": {"terse": "Upgraded.", "verbose": "{upgrade} affixed to {item}.", "class": 2},
    # --- world (Ch8) ---
    "area_load_started": {"terse": "Loading.", "verbose": "Entering {area}.", "class": 3},
    "area_loaded": {"terse": "Arrived.", "verbose": "{area} loads.", "class": 3},
    "area_enter_logic": {"terse": "", "verbose": "", "class": 3},   # bookkeeping — silence
    "area_enter_skipped": {"terse": "", "verbose": "", "class": 3}, # restore-path — silence
    "area_spawned": {"terse": "", "verbose": "", "class": 3},       # bookkeeping — silence
    "area_cleared": {"terse": "Cleared.", "verbose": "The area falls silent.", "class": 3},
    "transition_requested": {"terse": "Door.", "verbose": "A transition approaches.", "class": 3},
    "creature_heartbeat": {"terse": "", "verbose": "", "class": 3}, # ambient tick — silence
    "creature_leashed": {"terse": "Reset.", "verbose": "{creature} returns to post.", "class": 3},
    "reinforcements_arrived": {"terse": "More!", "verbose": "Reinforcements arrive.", "class": 1},
    "discovered": {"terse": "Found.", "verbose": "{object} discovered.", "class": 2},
    "object_opened": {"terse": "Open.", "verbose": "{object} opens.", "class": 2},
    "object_unlocked": {"terse": "Door open.", "verbose": "{object} unlocked — {requirement}.", "class": 2},
    "station_enabled": {"terse": "On.", "verbose": "{station} is enabled.", "class": 2},
    # --- cutscene (Ch12) ---
    "cutscene_shot": {"terse": "", "verbose": "{shot}.", "class": 3},
    "cutscene_stage": {"terse": "", "verbose": "Cinematic: {stage}.", "class": 3},
    "cutscene_anim": {"terse": "", "verbose": "", "class": 3},      # anim detail — silence
    # --- credits (Ch16 §12; D-140 rev 2 — the one declared event) ---
    "credit_shown": {"terse": "Credit: {title}.",
        "verbose": "Credit — {title} by {author}, {license}.", "class": 2},
    "cutscene_fade": {"terse": "", "verbose": "", "class": 3},      # visual-only — silence
    "cutscene_letterbox": {"terse": "", "verbose": "", "class": 3}, # visual-only — silence
    "cutscene_ended": {"terse": "Scene.", "verbose": "The scene ends — {outcome}.", "class": 3},
    "cutscene_terminated": {"terse": "", "verbose": "The scene terminates.", "class": 3},
    "start_cutscene_requested": {"terse": "", "verbose": "", "class": 3},
    "start_combat_requested": {"terse": "", "verbose": "", "class": 3},
    "return_to_dialog_requested": {"terse": "", "verbose": "", "class": 3},
    "advance_state": {"terse": "", "verbose": "", "class": 3},      # FSM bookkeeping — silence
    "sim_state_changed": {"terse": "", "verbose": "", "class": 3},  # FSM bookkeeping — silence
    "tick_started": {"terse": "", "verbose": "", "class": 3},       # the stream's clock — silence
}

# --- the render -------------------------------------------------------------------

func narrate(event_name: String, data: Dictionary, register: String = "terse") -> String:
    # Returns the narrated line ("" = intentional silence). Slots substitute
    # from the payload; a missing param renders empty (never "undefined").
    if not TEMPLATES.has(event_name):
        return ""     # unknown events are the LINT's business, not runtime's
    var key := "terse" if register != "verbose" else "verbose"
    var t: String = TEMPLATES[event_name][key]
    if t == "":
        return ""
    for param in data:
        t = t.replace("{%s}" % String(param), _fmt(data[param]))
    return t

func _fmt(v: Variant) -> String:
    # str() over String() — String(Variant) resolves no constructor for
    # int payloads in Godot 4.7 script mode; str() is the universal one
    if v == null:
        return ""
    if v is float:
        return String.num(v, 1) if v == roundf(v) else String.num(v, 2)
    return str(v)

# --- the coverage surface (the lint walks this) -------------------------------------

func covered_events() -> Array:
    return TEMPLATES.keys()

func covers(event_name: String) -> bool:
    return TEMPLATES.has(event_name)
