#!/usr/bin/env python3
"""decisions_index.py — indexes the inline decision register (D-01…D-146) that
lives in the spec chapters (no DECISIONS.md exists in the archive; the
decisions are inline). Index-only, per the plan: id -> {file, line, context}.
The lint gate and the phased plan's cross-references consume the index; no
decision text is duplicated. Output: tools/decisions_index.json + a stdout
summary. R21 tool (Phase 0)."""
import re, pathlib, json, sys

BASE = pathlib.Path(__file__).resolve().parent.parent   # the spec repo root
SPECS = BASE / "specs"
OUT = BASE / "tools" / "decisions_index.json"

def main():
    index = {}
    contexts = {}
    for f in sorted(SPECS.glob("*.md")):
        for lineno, line in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
            # match D-123 with optional rev suffix; capture the owning file:line
            for m in re.finditer(r"\bD-(\d{1,3})\b(?:\s+rev\s+(\d))?", line):
                did = int(m.group(1))
                rev = int(m.group(2)) if m.group(2) else None
                key = f"D-{did:03d}"
                entry = index.setdefault(key, {"id": f"D-{did}", "revs": {}, "first_seen": None})
                rkey = f"rev {rev}" if rev else "base"
                if rkey not in entry["revs"]:
                    entry["revs"][rkey] = []
                loc = {"file": f.name, "line": lineno}
                if loc not in entry["revs"][rkey]:
                    entry["revs"][rkey].append(loc)
                if entry["first_seen"] is None:
                    entry["first_seen"] = loc
            # capture "Decision #N:" headers in the plan doc (the numbered decisions)
            hm = re.match(r"^###?\s+Decision\s+#(\d+)\b", line)
            if hm:
                contexts[f"D-#{hm.group(1)}"] = {"file": f.name, "line": lineno}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps({"comment": "Index-only: id -> locations in the inline corpus register. No decision text duplicated (R21 tools contract).",
                               "index": index, "numbered_decisions": contexts}, indent=2) + "\n")
    # summary
    n = len(index)
    highest = max(int(k[2:]) for k in index)
    with_rev = sum(1 for e in index.values() if len(e["revs"]) > 1 or "base" not in e["revs"])
    print(f"indexed {n} decision ids (D-001..D-{highest:03d}); {with_rev} carry rev markers")
    # gap check: the register should be dense (r20 review counted 144 distinct)
    ids = sorted(int(k[2:]) for k in index)
    gaps = [i for i in range(1, ids[-1] + 1) if i not in set(ids)]
    print(f"gap check: ids missing entirely: {gaps if gaps else 'none'}")
    return 0

if __name__ == "__main__":
    sys.exit(main())
