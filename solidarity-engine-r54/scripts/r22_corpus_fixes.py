#!/usr/bin/env python3
"""r22_corpus_fixes.py — one-off corpus example repairs found by spec_check.

1. examples/save/first_planet_auto.json — the R21 re-derivation left the
   golden fixture with an ILLEGAL character (bought stats costing 14/30,
   AC-3.1 requires exactly 30) and without the `combat` section Ch13 §4's
   payload table declares (R21 added the row; the fixture never gained the
   key). Fix: legal 30-point array (r20's fixture values bumped to cost
   exactly 30) + `"combat": {}` (empty = no fight serialized — the engine's
   writer only emits the section for a paused fight).
2. examples/trees/v1_tree_wireframe.json — the R21 re-derivation changed the
   schema (flat `tiers`/`crossover_tiers` instead of r20's
   `height`/`crossover_bands` + per-tier node lists), which crashes
   check_wireframe. Fix: restore the r20 schema (the checker's contract);
   the engine's tree lint hardcodes the same numbers and never reads this
   file's keys, so nothing engine-side moves.
"""
import json
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FIXTURE = ROOT / "examples" / "save" / "first_planet_auto.json"
WIRE = ROOT / "examples" / "trees" / "v1_tree_wireframe.json"
R20_WIRE = Path("/home/z/my-project/kotoralike-spec/examples/trees/v1_tree_wireframe.json")


def cost(stat: int) -> int:
    above = stat - 8
    if above <= 6:
        return max(0, above)
    if above <= 8:                       # 15-16: 2/pt after 6 points to 14
        return 6 + (above - 6) * 2
    return 10 + (above - 8) * 3          # 17-18: 3/pt


def main() -> int:
    # 1. fixture
    d = json.loads(FIXTURE.read_text(encoding="utf-8"))
    sheets = d["payload"]["sheets"]
    # r20's fixture array, verified legal: 6+10+4+4+2+2+2+0 = 30/30
    bought = {"PHYSICAL": 14, "INTERPERSONAL": 16, "INTRAPERSONAL": 12,
              "NATURAL": 12, "LOGICAL": 10, "MUSICAL": 10, "SPATIAL": 10,
              "LINGUISTIC": 8}
    total = sum(cost(v) for v in bought.values())
    assert total == 30, f"array costs {total}, not 30"
    sheets["actor.player"]["bought"] = bought
    d["payload"]["combat"] = {}   # empty = no fight serialized (Ch13 §4's row)
    FIXTURE.write_text(json.dumps(d, indent=4, ensure_ascii=False) + "\n",
                       encoding="utf-8")
    print(f"fixture: bought -> legal 30-point array ({total}/30), combat section added (empty)")

    # 2. wireframe — restore the r20 schema the checker parses, keep a note
    wire = json.loads(R20_WIRE.read_text(encoding="utf-8"))
    wire["$comment"] = ("v1_tree_wireframe.json — r22 schema restoration: the R21 "
                        "re-derivation flattened this file (tiers/crossover_tiers) and "
                        "crashed the corpus checker; the r20 shape (height, "
                        "crossover_bands, per-tier node lists) is the checked contract. "
                        "The engine's tree lint hardcodes the same numbers and does not "
                        "read these keys.")
    WIRE.write_text(json.dumps(wire, indent=2, ensure_ascii=False) + "\n",
                    encoding="utf-8")
    print("wireframe: r20 schema restored (height/crossover_bands/node lists) + r22 note")
    return 0


if __name__ == "__main__":
    sys.exit(main())
