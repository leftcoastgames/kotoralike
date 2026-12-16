# item_content.gd — the Phase 3 item families (Ch7 §3/§7/§8): consumables,
# armor, upgrades, recipes, the printer license. Slot families per §4; gear
# power vocabulary per D-75 rev 2 (bonuses/overrides/grants/reactions).
# Registered into DataDB by the composition root.
extends Resource

const ITEMS := {
    "item.medpac": {"slot_family": "consumable", "class": "MEDICAL",
        "name_key": "item_medpac_name", "stack_cap": 10,
        "heal_profile": {"dice": 2, "flat": 4},
        "license_prints": "item.medprinter_license"},
    "item.stim_canister": {"slot_family": "consumable", "class": "FRIENDLY_POWER",
        "name_key": "item_stim_name", "stack_cap": 10},
    "item.mine_frag": {"slot_family": "consumable", "class": "MINE",
        "name_key": "item_mine_name", "stack_cap": 5},
    # the grenade (Ch2 §8 / D-40 rev 2): thrown items are grenades — accuracy
    # feeds the contest, radius/damage from item data, friendly fire ON
    "item.frag_grenade": {"slot_family": "consumable", "class": "GRENADE",
        "name_key": "item_grenade_name", "stack_cap": 5,
        "accuracy": 0, "radius": 3.0, "damage_base": 8,
        "defense_stats": [&"SPATIAL"]},
    "item.parts": {"slot_family": "material", "tags": ["material"],
        "name_key": "item_parts_name", "stack_cap": 99},
    "item.chem_vial": {"slot_family": "material", "tags": ["material"],
        "name_key": "item_chem_name", "stack_cap": 99},
    "item.reflex_coil": {"slot_family": "arm", "name_key": "item_coil_name",
        "stack_cap": 99, "stat_bonuses": [{"stat": "SPATIAL", "amount": 1, "scope": "DEFENSE"}]},
    "item.plating_vest": {"slot_family": "armor-body", "name_key": "item_vest_name",
        "stack_cap": 1, "stat_overrides": [{"stat": "PHYSICAL", "value": 14}]},
    "item.work_gloves": {"slot_family": "armor-hands", "name_key": "item_gloves_name",
        "stack_cap": 1, "stat_bonuses": [{"stat": "PHYSICAL", "amount": 1, "scope": "DEFENSE"}]},
    "item.torch_upgr": {"slot_family": "upgrade", "name_key": "item_torch_upgr_name",
        "stack_cap": 9, "applies": {"stat_bonuses": [{"stat": "PHYSICAL", "amount": 1, "scope": "ATTACK"}]}},
    "item.medprinter_license": {"slot_family": "key", "name_key": "item_license_name",
        "license_prints": "item.medpac", "stack_cap": 1},
    # r22/D-148 (Ch7 §7's Belt convention): the stealth mode's required
    # equipment — a pure check, no stats, no charges (the KotOR generator's
    # shape)
    "item.stealth_field_generator": {"slot_family": "belt",
        "name_key": "item_stealth_gen_name", "stack_cap": 1},
    "item.spire_rod": {"slot_family": "weapon", "name_key": "item_rod_name",
        "stack_cap": 2, "attack_stats": [&"SPATIAL"], "defense_stats": [&"PHYSICAL", &"LOGICAL"],
        "damage_base": 4},
}

const RECIPES := [
    {"id": "recipe_stim", "inputs": [{"item": "item.chem_vial", "count": 1},
        {"item": "item.parts", "count": 1}], "output": "item.stim_canister"},
]
