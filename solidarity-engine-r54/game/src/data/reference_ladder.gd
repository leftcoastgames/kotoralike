# reference_ladder.gd — the balance harness's calibration input (Ch8 §11; D-86)
# L1/L5/L10/L20 × difficulty × gear-tier cells, each an encounter budget the
# CI harness fights headless. Enemy stat blocks are built from the SAME laws
# as the party (D-33 scale arrays, natural-weapon WeaponData, D-84 shape), so
# a band failure indicts the RULES, not the fixture.
extends Resource

const LADDER := [
    # L1 standard gearless — the opening-deck baseline cell (tuning log r27:
    # mooks PHYSICAL+SPATIAL +1 each (11) at VP 12 — both pair members
    # nudge; the VP knob alone cliffs 0.99→0.84)
    {"id": "ladder_L1_standard_gearless", "level": 1, "difficulty": "STANDARD",
     "gear": "GEARLESS", "party_stats": {"PHYSICAL": 12, "SPATIAL": 12, "INTRAPERSONAL": 10,
        "INTERPERSONAL": 10, "LOGICAL": 12, "NATURAL": 12, "MUSICAL": 10, "LINGUISTIC": 10},
     "enemies": [{"count": 2, "stats": {"PHYSICAL": 11, "SPATIAL": 11, "INTRAPERSONAL": 10,
        "INTERPERSONAL": 10, "LOGICAL": 10, "NATURAL": 10, "MUSICAL": 10, "LINGUISTIC": 10},
        "vp": 12}]},
    # L1 elite gearless — one elite vs the pair (tuning log r27: elite VP
    # 24→26 measured 0.835 — mid-band for ELITE [0.70, 0.85]; 28 → 0.575
    # the cliff's other side)
    {"id": "ladder_L1_elite_gearless", "level": 1, "difficulty": "ELITE",
     "gear": "GEARLESS", "party_stats": {"PHYSICAL": 12, "SPATIAL": 12, "INTRAPERSONAL": 10,
        "INTERPERSONAL": 10, "LOGICAL": 12, "NATURAL": 12, "MUSICAL": 10, "LINGUISTIC": 10},
     "enemies": [{"count": 1, "stats": {"PHYSICAL": 15, "SPATIAL": 12, "INTRAPERSONAL": 10,
        "INTERPERSONAL": 10, "LOGICAL": 10, "NATURAL": 12, "MUSICAL": 10, "LINGUISTIC": 10},
        "vp": 27}]},
    # L5 standard starter — the mid-deck cell (tuning log r27: 3-mook VP
    # 20→86 against the 3-party measured 0.905 — in band; party cells
    # need the full party_size=3 reference, not the solo deck numbers.
    # Tuning log r49: creature blocking jams the mooks' swings (12 in 20
    # ticks) — VP 86→120 measured 0.953, mid-band again)
    {"id": "ladder_L5_standard_starter", "level": 5, "difficulty": "STANDARD",
     "gear": "STARTER", "party_stats": {"PHYSICAL": 15, "SPATIAL": 14, "INTRAPERSONAL": 12,
        "INTERPERSONAL": 12, "LOGICAL": 14, "NATURAL": 15, "MUSICAL": 10, "LINGUISTIC": 10},
     "enemies": [{"count": 3, "stats": {"PHYSICAL": 13, "SPATIAL": 12, "INTRAPERSONAL": 10,
        "INTERPERSONAL": 10, "LOGICAL": 12, "NATURAL": 12, "MUSICAL": 10, "LINGUISTIC": 10},
        "vp": 120}]},
    # L10 standard endgame (tuning log r27: 4-mook PHYSICAL 16→17 + VP
    # 30→62 measured 0.897 — mid-band; VP alone cliffs 0.983 (66) /
    # 0.838 (70). Tuning log r49: creature blocking jams the mooks'
    # swings — VP 66→120 recalibrated mid-band again)
    {"id": "ladder_L10_standard_endgame", "level": 10, "difficulty": "STANDARD",
     "gear": "ENDGAME", "party_stats": {"PHYSICAL": 18, "SPATIAL": 17, "INTRAPERSONAL": 14,
        "INTERPERSONAL": 14, "LOGICAL": 17, "NATURAL": 18, "MUSICAL": 12, "LINGUISTIC": 12},
     "enemies": [{"count": 4, "stats": {"PHYSICAL": 17, "SPATIAL": 15, "INTRAPERSONAL": 12,
        "INTERPERSONAL": 12, "LOGICAL": 15, "NATURAL": 15, "MUSICAL": 10, "LINGUISTIC": 10},
        "vp": 88}]},
    # L20 boss endgame — the endgame capstone cell (tuning log r27: boss
    # VP 90→1080 measured 0.67 vs the 3-party — the BOSS band [0.55, 0.80]
    # demands the long fight; solo-authored 90 was a party-scale typo)
    {"id": "ladder_L20_boss_endgame", "level": 20, "difficulty": "BOSS",
     "gear": "ENDGAME", "party_stats": {"PHYSICAL": 22, "SPATIAL": 20, "INTRAPERSONAL": 16,
        "INTERPERSONAL": 16, "LOGICAL": 20, "NATURAL": 22, "MUSICAL": 15, "LINGUISTIC": 15},
     "enemies": [{"count": 1, "stats": {"PHYSICAL": 22, "SPATIAL": 20, "INTRAPERSONAL": 16,
        "INTERPERSONAL": 16, "LOGICAL": 18, "NATURAL": 20, "MUSICAL": 14, "LINGUISTIC": 14},
        "vp": 1080}]},
]
