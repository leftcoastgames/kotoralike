# tlk_store.gd — the TLK discipline's store (D-63): text lives outside data
# files — names, item/ability text, journal titles, bark keys, UI strings
# all resolve through TLK keys; conversational prose localizes through DM
# export instead (two lanes, one boundary — Ch16 §63's rule). The store is
# data + resolution with the CI gates as methods: 100% key coverage per
# locale (a missing key fails the build, never renders raw) and no string
# concatenation (interpolation with named parameters only).
extends RefCounted

# locale -> key -> string (with {param} slots). English is the source
# locale; other locales must cover 100% of its keys or the coverage gate
# fails closed.
const TABLES := {
    "en": {
        # --- the mutiny cold open (conv_mutiny_cold_open.gd's keys) ---
        "mutiny_root": "The deck is yours, Captain. Say the word.",
        "mutiny_opt_loyalist": "Stand down. The chain of command holds.",
        "mutiny_opt_rebel": "The chain held us back. Take the spire.",
        "mutiny_opt_stand_down": "Enough. Blades down before someone does something stupid.",
        "mutiny_close_loyalist": "Aye. The Captain's orders stand. Back to your posts.",
        "mutiny_close_rebel": "Then the spire is ours. We take the bridge at next watch.",
        "mutiny_close_stand_down": "Fine. No knife moves tonight. But the Captain owes this crew an answer.",
        # --- companion placeholder chats (r50; real writing is Ch5 content) ---
        "comp_witch_line": "The spire hums tonight, Captain. Keep your bulkhead keys close.",
        "comp_engineer_line": "If a bulkhead refuses you, bring it to me — LOGICAL opens doors.",
        # --- narration template twins (the D-95 seeds live in
        #     narration_templates.gd; these are the UI-facing strings) ---
        "ui.journal": "Journal",
        "ui.characters": "Characters",
        "ui.abilities": "Abilities",
        "ui.map": "Map",
        "ui.messages": "Messages",
        "ui.options": "Options",
        "ui.load": "Load",
        "ui.save": "Save",
        "ui.quit": "Quit to Frontend",
        # --- bark keys (the docks quartermaster, Phase 10's content) ---
        "bark.qm_cold": "Stock's locked. Captain's orders.",
        "bark.qm_warm": "Medpacs, on the house. For the spire.",
        "dlg.generic_exit": "I'll be going now.",
        "cre.boarder_raider": "Boarder Raider",
        "cre.boarder_elite": "Boarder Elite",
        # --- item/ability names (Ch7's name_keys) ---
        "item.medpac": "Medpac",
        "item.frag_grenade": "Frag Grenade",
        "ability.basic_strike": "Basic Strike",
        "ability.reignition": "Reignition",
        # --- the 60 v1 tree abilities (r40 content pass, [P] placeholder names) ---
        "ability.engineer_t0_a": "Arc Lash",
        "ability.engineer_t0_b": "Interface Jam",
        "ability.engineer_t0_c": "Coolant Vent",
        "ability.engineer_t1_a": "Overcharge Loop",
        "ability.engineer_t1_b": "Circuit Snare",
        "ability.engineer_t1_c": "Ground Fault",
        "ability.engineer_t1_d": "Power Draw",
        "ability.engineer_t2_a": "Arc Cascade",
        "ability.engineer_t2_b": "Lockout Spike",
        "ability.engineer_t2_x_soldier": "Breacher's Insight",
        "ability.engineer_t3_a": "Chain Discharge",
        "ability.engineer_t3_b": "Magnetic Slam",
        "ability.engineer_t3_c": "System Shock",
        "ability.engineer_t3_x_scientist": "Field Triage",
        "ability.engineer_t4_a": "Meltdown Sequence",
        "ability.engineer_t4_b": "Overclock Sheath",
        "ability.engineer_t4_c": "Static Prison",
        "ability.engineer_t5_a": "Reactor Purge",
        "ability.engineer_t5_b": "Ion Wave",
        "ability.engineer_t5_c": "Ghost Protocol",
        "ability.scientist_t0_a": "Steady Pulse",
        "ability.scientist_t0_b": "Field Patch",
        "ability.scientist_t0_c": "Pain Buffer",
        "ability.scientist_t1_a": "Neural Dampener",
        "ability.scientist_t1_b": "Field Sutures",
        "ability.scientist_t1_c": "Defib Charge",
        "ability.scientist_t1_d": "Sedative Cloud",
        "ability.scientist_t2_a": "Second Wind",
        "ability.scientist_t2_b": "Neural Lash",
        "ability.scientist_t2_x_engineer": "Borrowed Vigor",
        "ability.scientist_t3_a": "Mass Field Patch",
        "ability.scientist_t3_b": "Guardian Reflex",
        "ability.scientist_t3_c": "Chemical Edge",
        "ability.scientist_t3_x_soldier": "Adrenal Backlash",
        "ability.scientist_t4_a": "Full Resuscitation",
        "ability.scientist_t4_b": "Restorative Field",
        "ability.scientist_t4_c": "Neural Overload",
        "ability.scientist_t5_a": "Miracle Worker",
        "ability.scientist_t5_b": "Rebirth Protocol",
        "ability.scientist_t5_c": "Field Commander",
        "ability.soldier_t0_a": "Riposte Line",
        "ability.soldier_t0_b": "Point Blank",
        "ability.soldier_t0_c": "Shoulder the Line",
        "ability.soldier_t1_a": "Breach Jab",
        "ability.soldier_t1_b": "Braced Volley",
        "ability.soldier_t1_c": "Follow Through",
        "ability.soldier_t1_d": "Cover Fire",
        "ability.soldier_t2_a": "Focused Onslaught",
        "ability.soldier_t2_b": "Guardbreak",
        "ability.soldier_t2_x_scientist": "Sparring Instincts",
        "ability.soldier_t3_a": "Point Strike",
        "ability.soldier_t3_b": "Sweeping Arc",
        "ability.soldier_t3_c": "Marksman's Hold",
        "ability.soldier_t3_x_engineer": "Field Expedience",
        "ability.soldier_t4_a": "Executioner's Bearing",
        "ability.soldier_t4_b": "Iron Tempo",
        "ability.soldier_t4_c": "Suppressing Volley",
        "ability.soldier_t5_a": "Decapitating Blow",
        "ability.soldier_t5_b": "Last Line",
        "ability.soldier_t5_c": "Vanguard Doctrine",
    },
    # a second locale demonstrates the coverage gate: complete or fails
    "pirate": {
        "mutiny_root": "Th' deck be yers, Cap'n. Say th' word.",
        "mutiny_opt_loyalist": "Stand down. Th' chain holds.",
        "mutiny_opt_rebel": "Th' chain held us back. Take th' spire.",
        "mutiny_opt_stand_down": "Enough. Blades down afore someone does somethin' stupid.",
        "mutiny_close_loyalist": "Aye. Th' Captain's orders stand. Back to yer posts.",
        "mutiny_close_rebel": "Then th' spire be ours. We take th' bridge at next watch.",
        "mutiny_close_stand_down": "Fine. No knife moves tonight. But th' Captain owes this crew an answer.",
        "dlg.generic_exit": "I'll be off, then.",
        "cre.boarder_raider": "Boarder Raider",
        "cre.boarder_elite": "Boarder Elite",
        # --- companion placeholder chats (r50) ---
        "comp_witch_line": "Th' spire hums tonight, Captain. Keep yer bulkhead keys close.",
        "comp_engineer_line": "If a bulkhead says no, fetch me — LOGICAL opens doors.",
        "ui.journal": "Log",
        "ui.characters": "Crew",
        "ui.abilities": "Tricks",
        "ui.map": "Chart",
        "ui.messages": "Signals",
        "ui.options": "Settings",
        "ui.load": "Load",
        "ui.save": "Save",
        "ui.quit": "Quit t' Frontend",
        "bark.qm_cold": "Stock's locked. Cap'n's orders.",
        "bark.qm_warm": "Medpacs, gratis. Fer th' spire.",
        "item.medpac": "Medpac",
        "item.frag_grenade": "Frag Grenade",
        "ability.basic_strike": "Basic Strike",
        "ability.reignition": "Reignition",
        # --- the 60 v1 tree abilities (r40 content pass, [P] placeholder names) ---
        "ability.engineer_t0_a": "Arc Lash",
        "ability.engineer_t0_b": "Interface Jam",
        "ability.engineer_t0_c": "Coolant Vent",
        "ability.engineer_t1_a": "Overcharge Loop",
        "ability.engineer_t1_b": "Circuit Snare",
        "ability.engineer_t1_c": "Ground Fault",
        "ability.engineer_t1_d": "Power Draw",
        "ability.engineer_t2_a": "Arc Cascade",
        "ability.engineer_t2_b": "Lockout Spike",
        "ability.engineer_t2_x_soldier": "Breacher's Insight",
        "ability.engineer_t3_a": "Chain Discharge",
        "ability.engineer_t3_b": "Magnetic Slam",
        "ability.engineer_t3_c": "System Shock",
        "ability.engineer_t3_x_scientist": "Field Triage",
        "ability.engineer_t4_a": "Meltdown Sequence",
        "ability.engineer_t4_b": "Overclock Sheath",
        "ability.engineer_t4_c": "Static Prison",
        "ability.engineer_t5_a": "Reactor Purge",
        "ability.engineer_t5_b": "Ion Wave",
        "ability.engineer_t5_c": "Ghost Protocol",
        "ability.scientist_t0_a": "Steady Pulse",
        "ability.scientist_t0_b": "Field Patch",
        "ability.scientist_t0_c": "Pain Buffer",
        "ability.scientist_t1_a": "Neural Dampener",
        "ability.scientist_t1_b": "Field Sutures",
        "ability.scientist_t1_c": "Defib Charge",
        "ability.scientist_t1_d": "Sedative Cloud",
        "ability.scientist_t2_a": "Second Wind",
        "ability.scientist_t2_b": "Neural Lash",
        "ability.scientist_t2_x_engineer": "Borrowed Vigor",
        "ability.scientist_t3_a": "Mass Field Patch",
        "ability.scientist_t3_b": "Guardian Reflex",
        "ability.scientist_t3_c": "Chemical Edge",
        "ability.scientist_t3_x_soldier": "Adrenal Backlash",
        "ability.scientist_t4_a": "Full Resuscitation",
        "ability.scientist_t4_b": "Restorative Field",
        "ability.scientist_t4_c": "Neural Overload",
        "ability.scientist_t5_a": "Miracle Worker",
        "ability.scientist_t5_b": "Rebirth Protocol",
        "ability.scientist_t5_c": "Field Commander",
        "ability.soldier_t0_a": "Riposte Line",
        "ability.soldier_t0_b": "Point Blank",
        "ability.soldier_t0_c": "Shoulder the Line",
        "ability.soldier_t1_a": "Breach Jab",
        "ability.soldier_t1_b": "Braced Volley",
        "ability.soldier_t1_c": "Follow Through",
        "ability.soldier_t1_d": "Cover Fire",
        "ability.soldier_t2_a": "Focused Onslaught",
        "ability.soldier_t2_b": "Guardbreak",
        "ability.soldier_t2_x_scientist": "Sparring Instincts",
        "ability.soldier_t3_a": "Point Strike",
        "ability.soldier_t3_b": "Sweeping Arc",
        "ability.soldier_t3_c": "Marksman's Hold",
        "ability.soldier_t3_x_engineer": "Field Expedience",
        "ability.soldier_t4_a": "Executioner's Bearing",
        "ability.soldier_t4_b": "Iron Tempo",
        "ability.soldier_t4_c": "Suppressing Volley",
        "ability.soldier_t5_a": "Decapitating Blow",
        "ability.soldier_t5_b": "Last Line",
        "ability.soldier_t5_c": "Vanguard Doctrine",
    },
}

const SOURCE_LOCALE := "en"
const DEFAULT_LOCALE := "en"

var locale: String = DEFAULT_LOCALE

func resolve(key: String) -> String:
    # resolution: current locale -> source locale -> the key itself AS THE
    # FAILURE SIGNAL (never silent: an unresolved key renders visibly raw
    # so the coverage gate's build failure is never a surprise in play)
    var table: Dictionary = TABLES.get(locale, {})
    if table.has(key):
        return String(table[key])
    if locale != SOURCE_LOCALE:
        var src: Dictionary = TABLES.get(SOURCE_LOCALE, {})
        if src.has(key):
            push_warning("tlk_store: key '%s' missing in locale '%s' — source fallback" % [key, locale])
            return String(src[key])
    push_warning("tlk_store: unresolved key '%s'" % key)
    return key

func resolve_f(key: String, params: Dictionary) -> String:
    # interpolation with NAMED parameters only — concatenation is banned
    # (the same lint as DM export, both lanes)
    var out := resolve(key)
    for p in params:
        out = out.replace("{%s}" % String(p), str(params[p]))
    return out

func has(key: String, loc: String = "") -> bool:
    var l := loc if loc != "" else locale
    return TABLES.get(l, {}).has(key)

# ---- CI gates ---------------------------------------------------------------------

func coverage_failures() -> Array:
    # 100% coverage per locale: every source-locale key must exist in
    # every other locale (a missing key fails the build, never renders raw)
    var failures: Array = []
    var source: Dictionary = TABLES.get(SOURCE_LOCALE, {})
    for loc in TABLES:
        if loc == SOURCE_LOCALE:
            continue
        var table: Dictionary = TABLES[loc]
        for key in source:
            if not table.has(key):
                failures.append({"locale": loc, "key": String(key)})
    return failures

func concatenation_violations(texts: Array) -> Array:
    # the concatenation ban's scanner: a text that JOINS two translated
    # fragments reads wrong in every locale but English — interpolation
    # with named parameters is the only legal composition
    var violations: Array = []
    var markers := [" + ", "\" + \""]
    for t in texts:
        var s := String(t)
        for m in markers:
            if s.contains(m):
                violations.append(s)
                break
    return violations

func locales() -> Array:
    return TABLES.keys()
