# pack_manifest.gd — the pack stack's papers (Ch16 §3; D-134/D-137)
# Every pack ships id + version + license ledger; the build refuses an asset
# without a ledger row; ids are save-visible API (stability rule). Zero
# AI-generated player-facing content: provenance must name a human author or
# a licensed source — "generated" is not an answer the ledger accepts.
extends Resource

const PACKS := [
    {"pack_id": "pack.core", "version": "1.0.0",
     "name_key": "pack_core_name",
     # the license ledger: every player-facing asset referenced by content
     # carries a row (title · author · license) — in-house credits the studio
     "ledger": [
         {"asset": "cre.boarder_raider", "title": "Boarder Raider", "author": "Solidarity Studio", "license": "original work"},
         {"asset": "cre.boarder_elite", "title": "Boarder Elite", "author": "Solidarity Studio", "license": "original work"},
         {"asset": "item.torchsword", "title": "The Torchsword", "author": "Solidarity Studio", "license": "original work"},
         {"asset": "music.spire_beds", "title": "Spire Ambient Beds", "author": "Solidarity Studio", "license": "original work"},
         {"asset": "amb.spire_hull_hum", "title": "Hull Hum Bed", "author": "Solidarity Studio", "license": "original work"},
         # vendored third-party addons (D-03 rev 2 — see VENDORED.md)
         {"asset": "addon.dialogue_manager", "title": "Dialogue Manager", "author": "Nathan Hoad and contributors", "license": "MIT"},
         {"asset": "addon.limboai", "title": "LimboAI", "author": "Serhii Snitsaruk and contributors", "license": "MIT"},
         {"asset": "addon.phantom_camera", "title": "Phantom Camera", "author": "Marcus Skov", "license": "MIT"},
     ]},
]

static func pack_stack_snapshot() -> Array:
    # what saves record (D-114): every pack id + version in this build
    return PACKS.map(func(p): return {"pack_id": String(p["pack_id"]),
        "version": String(p["version"])})

static func ledger_of(pack_id: String) -> Array:
    for p in PACKS:
        if String(p["pack_id"]) == pack_id:
            return p["ledger"]
    return []

static func asset_has_row(asset_id: String) -> bool:
    # the build refuses an asset lacking a ledger entry (AC-16.2)
    for p in PACKS:
        for row in p["ledger"]:
            if String(row["asset"]) == asset_id:
                return true
    return false
