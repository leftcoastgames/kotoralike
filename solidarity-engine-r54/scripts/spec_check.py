#!/usr/bin/env python3
"""spec_check.py — deterministic cross-document checker for the kotoralike-spec repo.

Replaces/upgrades scripts/verify_spec.py (string-presence) with structural,
computed, and closure checks over the whole corpus. Deterministic by
construction: no network, no time-dependence, no LLM, sorted output, stable
exit codes. Every vocabulary compared against is PARSED from the corpus at
runtime (locations cited in findings), except USER RULINGS recorded here:

  RULING-CADENCE (user, R19 review cycle, chat 2026-11-22): attack cadence is
    ONE ATTACK PER TICK (= 2 per 6 s round). FB-CBT-11's "actions per round,
    default 1" is an oversight to be corrected in the next spec revision.
    The checker reports every location that states a per-round action limit
    as a conflict against D-09 + this ruling.

Usage:
    python3 spec_check.py [--root PATH] [--json OUT.json] [--fail-on-errors]

Output: human report on stdout (+ optional JSON); exit 1 only with
--fail-on-errors and ERROR-severity findings present.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from fractions import Fraction
from itertools import product
from pathlib import Path

# ---------------------------------------------------------------- constants

SEV_ORDER = {"ERROR": 0, "WARN": 1, "INFO": 2, "PASS": 3}

# statuses/provenance the feel bible itself defines (§1 legend, bible rev 13)
BIBLE_STATUSES = {"locked", "tunable", "pending", "default", "removed", "locked_watch"}
BIBLE_PROV = {"R1", "R2", "R3", "SW", "M", "D", "A"}

# R20 laws (user rulings, DECISIONS.md D-142…D-146 + revision register)
LAW_CADENCE = ("D-142 (user ruling, R20): one attack per tick — 2 ticks = 1 round; "
               "durations may be denominated in ticks or rounds; round alignment "
               "is combat-local")
LAW_IDS = "D-146 (user ruling, R20): content ids are dotted family.name — item.<name>, ability.<name>"
LAW_CM = ("D-64 rev 3 (user ruling, R20): choice entries are readable enum tokens "
          "CHOICE.<CHOICE>.<OPTION>; bool flags and int counters remain for non-choice state")

REV_ROW_RE = re.compile(r"^\|\s*\d+\s*\|\s*\d{4}-\d{2}-\d{2}\s*\|")   # chapter revision-history rows
DECISION_RE = re.compile(r"^\s*-\s*\*\*D-\d+")                          # DECISIONS entry rows


def is_history_line(rel: str, line: str) -> bool:
    """Revision-history table rows and DECISIONS entries quote superseded text
    by design (the log IS the history) — they are not live spec statements."""
    return bool(REV_ROW_RE.match(line)) or (rel == "DECISIONS.md" and bool(DECISION_RE.match(line)))

RULING_CADENCE = ("user ruling (R19 review): one attack per tick "
                  "(2 actions per 6 s round); FB-CBT-11 'actions per round, "
                  "default 1' is an oversight")

PLACEHOLDER_RE = re.compile(r"TODO|FIXME|TBD\b|(?<![-\w])XXX(?![-\w])|\u3010|undefined|\bNaN\b|____")

MD_SKIP_PROSE = ("verify_spec.py",)  # the old checker's own strings are data about data


class Corpus:
    """All text files, classified, with line numbers preserved.

    r22 port note (E-133 — unification, not translation): in the r20 corpus
    the repo root *was* the corpus. In the engine tree the corpus lives
    beside the game (specs/, examples/, scripts/, the root README/DECISIONS
    and the resolutions registers), so the scan is scoped to exactly those —
    game/, tools/, docs/, tests/ are engine artifacts, not corpus text.
    """

    CORPUS_DIRS = ("specs/", "examples/", "scripts/")
    CORPUS_FILES = ("README.md", "DECISIONS.md",
                    "r21-resolutions.md", "r22-resolutions.md")

    def _in_corpus(self, rel: str) -> bool:
        return rel.startswith(self.CORPUS_DIRS) or rel in self.CORPUS_FILES

    def __init__(self, root: Path):
        self.root = root
        self.files: dict[str, list[str]] = {}      # relpath -> lines
        self.spec_chapters: dict[int, str] = {}    # chapter number -> relpath
        self.examples: list[str] = []
        for p in sorted(root.rglob("*")):
            if not p.is_file():
                continue
            rel = p.relative_to(root).as_posix()
            if rel.startswith(".git/") or rel.endswith((".zip", ".png", ".jpg")):
                continue
            if not self._in_corpus(rel):
                continue
            try:
                text = p.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            self.files[rel] = text.splitlines()
            if rel.startswith("specs/") and rel.endswith(".md"):
                m = re.match(r"(\d+)-", Path(rel).name)
                if m:
                    n = int(m.group(1))
                    # two files share 00 and 01; keep the FIRST (lower sort =
                    # research before feel-bible? no: 00-feel < 00-research)
                    self.spec_chapters.setdefault(n, rel)
            if rel.startswith("examples/"):
                self.examples.append(rel)
        # chapter map: keep BOTH 00/01 files addressable by name
        self.bible = "specs/00-feel-bible.md" if "specs/00-feel-bible.md" in self.files else None
        self.research = "specs/00-research-and-references.md"
        self.decisions = "DECISIONS.md" if "DECISIONS.md" in self.files else None
        self.readme = "README.md" if "README.md" in self.files else None
        self.fixture = "examples/save/first_planet_auto.json"
        self.manifest = "examples/pipeline/pack_manifest.json"
        self.feel_json = "examples/feel_constants.json"
        self.wireframe = "examples/trees/v1_tree_wireframe.json"

    # ---- helpers
    def lines(self, rel: str):
        return enumerate(self.files.get(rel, []), start=1)

    def prose_files(self):
        """md/gd/tres/json under specs/, examples/, root docs — not scripts/."""
        for rel in sorted(self.files):
            if rel.startswith("scripts/"):
                continue
            yield rel

    def find(self, needle: str, regex=False, scope=None):
        """All (rel, lineno, line) matching. scope: iterable of relpaths."""
        pat = re.compile(needle) if regex else None
        scope = scope if scope is not None else self.prose_files()
        for rel in scope:
            for i, line in self.lines(rel):
                if (pat.search(line) if pat else needle in line):
                    yield rel, i, line


class Findings:
    def __init__(self):
        self.items: list[tuple] = []  # (sev, code, rel, line, msg)

    def add(self, sev: str, code: str, rel: str, line: int, msg: str):
        self.items.append((sev, code, rel, line, msg))

    def count(self, sev: str) -> int:
        return sum(1 for f in self.items if f[0] == sev)

    def report(self, root: Path, show_pass: bool = True) -> str:
        out = [f"spec_check.py — deterministic spec verification — root: {root}",
               "=" * 100]
        for sev in ("ERROR", "WARN", "INFO"):
            rows = sorted([f for f in self.items if f[0] == sev],
                          key=lambda f: (f[1], f[2], f[3]))
            if not rows:
                continue
            out.append("")
            out.append(f"### {sev} ({len(rows)}) " + "#" * (80 - len(sev)))
            last_code = None
            for _, code, rel, line, msg in rows:
                if code != last_code:
                    out.append("")
                    out.append(f"[{code}]")
                    last_code = code
                loc = f"{rel}:{line}" if line else rel
                out.append(f"  {loc}  {msg}")
        if show_pass:
            passes = sorted({f[1] for f in self.items if f[0] == "PASS"})
            out.append("")
            out.append(f"### PASS families ({len(passes)}): " + ", ".join(passes))
        e, w, n = self.count("ERROR"), self.count("WARN"), self.count("INFO")
        out.append("")
        out.append("=" * 100)
        out.append(f"TOTALS: {e} errors, {w} warnings, {n} info")
        return "\n".join(out)


F = Findings()

# ------------------------------------------------------------------ 3d6 math

D6 = range(1, 7)
ROLLS = [a + b + c for a, b, c in product(D6, D6, D6)]
N = len(ROLLS)


def p_ge(k: int) -> Fraction:
    if k <= 3:
        return Fraction(1)
    if k > 18:
        return Fraction(0)
    return Fraction(sum(1 for r in ROLLS if r >= k), N)


def pct1(x: Fraction) -> float:
    return round(float(x) * 100, 1)


PGE_PCT = {k: pct1(p_ge(k)) for k in range(3, 19)}


def initiative_pair(ma: int, mb: int):
    a = t = 0
    for ra, rb in product(ROLLS, ROLLS):
        if ra + ma > rb + mb:
            a += 1
        elif ra + ma == rb + mb:
            t += 1
    return Fraction(a, N * N), Fraction(t, N * N)


INIT_FIGURES = {}
for _sa, _sb in ((14, 10), (18, 10), (14, 12)):
    _w, _t = initiative_pair(_sa - 10, _sb - 10)
    INIT_FIGURES[(_sa, _sb)] = (pct1(_w), pct1(_t))
INIT_DOMAIN = set(PGE_PCT.values()) | {v for pair in INIT_FIGURES.values() for v in pair}


def point_buy_cost(stat: int) -> int:
    """D-46 ladder from base 8: 1/pt to 14, 2/pt 15-16, 3/pt 17-18."""
    cost, esc = 0, {15: 2, 16: 2, 17: 3, 18: 3}
    for v in range(9, stat + 1):
        cost += esc.get(v, 1)
    return cost


def vp(level: int, physical: int) -> int:
    return 20 + 5 * (level - 1) + 2 * physical


# ------------------------------------------------------------- check helpers

def parse_bible(C: Corpus):
    """rows: id -> (name, value_cell, provenance, status, lineno, n_cells).
    The bible has two table shapes: 5-cell constant tables (value/prov/status)
    and 4-cell binding tables (FB-INP). All register as definitions; only
    5-cell rows are value-comparable."""
    rows = {}
    if not C.bible:
        return rows
    for i, line in C.lines(C.bible):
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.strip("|").split("|")]
        if not cells or not re.match(r"FB-[A-Z]{2,4}-\d{2}$", cells[0]):
            continue
        if len(cells) < 2 or cells[1].startswith("---") or cells[1] == "Constant" \
                or cells[1] == "Binding" or cells[1] == "ID":
            continue
        while len(cells) < 5:
            cells.append("")
        rows[cells[0]] = (cells[1], cells[2], cells[3], cells[4], i, len(cells))
    return rows


def parse_json_feel(C: Corpus):
    if C.feel_json not in C.files:
        return {}, None
    try:
        data = json.loads("\n".join(C.files[C.feel_json]))
    except json.JSONDecodeError as e:
        F.add("ERROR", "FEELJSON-PARSE", C.feel_json, 0, f"feel_constants.json does not parse: {e}")
        return {}, None
    flat = {}
    for group, entries in data.items():
        if isinstance(entries, dict):
            for fid, entry in entries.items():
                if isinstance(entry, dict):
                    flat[fid] = entry
    return flat, data


# =====================================================================
# CHECK FAMILIES
# =====================================================================

def check_file_references(C: Corpus):
    """Every examples/... or specs/... path cited in the corpus exists."""
    cited = set()
    for rel in C.prose_files():
        for _, line in C.lines(rel):
            for m in re.finditer(r"(?:examples|specs|scripts)/[\w\-./]+", line):
                # skip URL path fragments (e.g. .../specs/torlack/ncs.html)
                pre = line[:m.start()]
                if "://" in line and "://" in pre and pre.rfind("://") > line.rfind(" ", 0, m.start()):
                    continue
                # skip foreign-repo paths the line explicitly disclaims as non-local
                if re.search(r"no local copy|in that same tree|in-tree in", line, re.I):
                    continue
                path = m.group(0).rstrip(".,;:)")
                path = path.split("#")[0].rstrip(".,;:)")  # drop md anchors
                cited.add((rel, path))
    missing = {}
    for src, path in sorted(cited):
        if path in C.files:
            continue
        if path.endswith("/") and any(r.startswith(path) for r in C.files):
            continue  # directory reference; non-empty
        missing.setdefault(path, []).append(src)
    for path, srcs in sorted(missing.items()):
        sev = "ERROR" if path.startswith("examples/") else "WARN"
        F.add(sev, "FILE-MISSING", srcs[0], 0,
              f"cited path does not exist: {path} (cited in {len(srcs)} file(s); "
              f"first: {srcs[0]})")
    if not missing:
        F.add("PASS", "FILE-REFS", "-", 0, "all cited repo paths exist")


def check_chapter_numbering(C: Corpus):
    nums = sorted(n for n, rel in C.spec_chapters.items()
                  if "spec-plan" not in rel)
    gaps = [(a, b) for a, b in zip(nums, nums[1:]) if b - a > 1]
    for a, b in gaps:
        # 00 has two files legitimately
        if a == 0:
            continue
        # an acknowledged gap (README notes the skip) is a documented decision, not rot
        ack = any(re.search(rf"chapter\s+{a + 1}", l, re.I)
                  for _, l in C.lines(C.readme)) if C.readme else False
        if ack:
            F.add("PASS", "CHAPTER-GAP", C.spec_chapters.get(b, "?"), 1,
                  f"chapter numbering jumps {a} -> {b}, acknowledged in README (documented skip)")
        else:
            F.add("INFO", "CHAPTER-GAP", C.spec_chapters.get(b, "?"), 1,
                  f"chapter numbering jumps {a} -> {b}; no file, README row, or "
                  f"cross-reference for a chapter {a+1} exists anywhere in the corpus "
                  f"(unacknowledged gap — if decommissioned, say so in README)")
    if not gaps:
        F.add("PASS", "CHAPTER-NUMBERING", "-", 0, "chapter numbering contiguous (00 dual files expected)")


def check_placeholders(C: Corpus):
    hits = 0
    for rel in C.prose_files():
        for i, line in C.lines(rel):
            m = PLACEHOLDER_RE.search(line)
            if m:
                hits += 1
                F.add("WARN", "PLACEHOLDER", rel, i,
                      f"placeholder token {m.group(0)!r}")
    if not hits:
        F.add("PASS", "PLACEHOLDERS", "-", 0, "no TODO/XXX/TBD/FIXME/bracket placeholders")


def check_decisions(C: Corpus):
    if not C.decisions:
        F.add("ERROR", "NO-DECISIONS", "-", 0, "DECISIONS.md missing")
        return
    text = "\n".join(C.files[C.decisions])
    entries = {}          # D-xx -> (max_rev, classes)
    for i, line in C.lines(C.decisions):
        m = re.match(r"- \*\*D-(\d+)\s*\(([^)]+)\)\*\*", line)
        if m:
            did = f"D-{int(m.group(1))}"
            cls = m.group(2)
            rev_m = re.search(r"rev (\d+)", cls)
            rev = int(rev_m.group(1)) if rev_m else 1
            prev = entries.get(did, (0, set()))
            entries[did] = (max(prev[0], rev), prev[1] | {c.strip() for c in cls.split(",")})
    ids = {int(d.split("-")[1]) for d in entries}
    if ids:
        missing_nums = [n for n in range(1, max(ids) + 1) if n not in ids]
        if missing_nums:
            F.add("ERROR", "D-NUMBERING", C.decisions, 1,
                  f"D-01..D-{max(ids)} not contiguous; missing: "
                  + ", ".join(f"D-{n}" for n in missing_nums))
        else:
            F.add("PASS", "D-NUMBERING", C.decisions, 1, f"D-01..D-{max(ids)} contiguous")
    # citations across corpus (scripts/ included at INFO severity)
    dangling = {}
    for rel in sorted(C.files):
        for i, line in C.lines(rel):
            if rel == C.decisions:
                continue
            for m in re.finditer(r"\bD-(\d{1,3})\b", line):
                did = f"D-{int(m.group(1))}"
                if did not in entries:
                    dangling.setdefault(did, []).append(f"{rel}:{i}")
    for did, locs in sorted(dangling.items(), key=lambda kv: int(kv[0].split("-")[1])):
        sev = "INFO" if any(l.startswith("scripts/") for l in locs) and len(locs) == 1 else "ERROR"
        F.add(sev, "D-DANGLING", locs[0].rsplit(":", 1)[0], int(locs[0].rsplit(":", 1)[1]),
              f"{did} cited but never defined in DECISIONS.md ({len(locs)} citations; first {locs[0]})")
    if not dangling:
        F.add("PASS", "D-CITATIONS", C.decisions, 1, "every D-xx citation resolves")
    # open items
    open_ids = set(re.findall(r"\bO-(\d{2})\b", text))
    for rel in C.prose_files():
        if rel == C.decisions:
            continue
        for i, line in C.lines(rel):
            for m in re.finditer(r"\bO-(\d{2})\b", line):
                if m.group(1) not in open_ids:
                    F.add("ERROR", "O-DANGLING", rel, i, f"O-{m.group(1)} cited but not registered in DECISIONS.md")
    # rounds register
    rounds = set(re.findall(r"\bR(\d{1,2}) —", text))
    F.add("PASS" if rounds else "WARN", "R-REGISTER", C.decisions, 5,
          f"round register rows present: R1..R{max((int(r) for r in rounds), default=0)}" if rounds else "no round register found")


def _cell_numbers(cell: str) -> list[float]:
    """Numbers in a bible value cell. Unicode minus always signs; an ASCII
    hyphen signs only when not glued between word chars (so 'FB-DLG-04' is
    4.0, not -4.0, but 'Spatial - 10' is -10)."""
    out = []
    for m in re.finditer(r"((?<![\w])-|\u2212)?\s*(\d+(?:\.\d+)?)", cell):
        sign = -1.0 if m.group(1) else 1.0
        out.append(sign * float(m.group(2)))
    return out


def check_bible_vs_json(C: Corpus):
    bible = parse_bible(C)
    flat, data = parse_json_feel(C)
    if not bible:
        F.add("ERROR", "NO-BIBLE", C.bible or "-", 0, "feel bible not found/parsed")
        return
    only_bible = sorted(set(bible) - set(flat))
    only_json = sorted(set(flat) - set(bible))
    # bible §0 (rev 13) states the FB-INP projection rule: binding-table rows are
    # document-only except machine-consumable constants (FB-INP-11/12/13)
    subset_rule_stated = any("binding table" in l and "document-only" in l
                             for _, l in C.lines(C.bible))
    inp_only = [fid for fid in only_bible if fid.startswith("FB-INP")]
    for fid in only_bible:
        if fid.startswith("FB-INP"):
            continue
        F.add("ERROR", "FEEL-ONLY-BIBLE", C.bible, bible[fid][4],
              f"{fid} in bible but missing from feel_constants.json (bible §0: JSON is generated FROM the document)")
    if inp_only and subset_rule_stated:
        F.add("PASS", "FEEL-JSON-SUBSET", C.bible, 0,
              f"{len(inp_only)} FB-INP binding rows are document-only per the §0 projection "
              f"rule (stated, bible rev 13); the machine-consumable rows (FB-INP-11/12/13) project")
    elif inp_only:
        for fid in inp_only:
            F.add("INFO", "FEEL-JSON-SUBSET", C.bible, bible[fid][4],
                  f"{fid} in bible but not in feel_constants.json — §0 does not state the "
                  f"binding-table exclusion rule; state it or project the rows")
    for fid in only_json:
        F.add("ERROR", "FEEL-ONLY-JSON", C.feel_json, 0,
              f"{fid} in feel_constants.json but not in the bible (bible wins per §0; regenerate)")
    if not only_bible and not only_json:
        F.add("PASS", "FEEL-IDS", C.bible, 1, f"{len(bible)} FB ids match bidirectionally")
    # value/status/provenance comparison (5-cell constant rows only)
    mismatches = 0
    for fid, entry in sorted(flat.items()):
        if fid not in bible:
            continue
        name, cell, prov, status, ln, ncells = bible[fid]
        if ncells < 5:
            continue  # binding-table row: a definition, not a value-comparable constant
        jval, jstat, jprov = entry.get("value"), entry.get("status", ""), entry.get("provenance", "")
        # --- value
        if isinstance(jval, (int, float)) and not isinstance(jval, bool):
            cell_nums = _cell_numbers(cell)
            cell_none = bool(re.match(r"\s*\*\*none\*\*", cell)) or cell.strip().lower() == "none"
            if cell_none:
                mismatches += 1
                F.add("ERROR", "FEEL-VALUE-CONFLICT", C.bible, ln,
                      f"{fid}: bible says 'none' but JSON value = {jval!r} "
                      f"(bible §0: document wins — stale JSON row, regenerate)")
            elif cell_nums:
                v = abs(float(jval))
                ok = any(abs(abs(x) - v) < 1e-9 for x in cell_nums) \
                    or any(abs(abs(x) * 100 - v) < 1e-9 for x in cell_nums) \
                    or any(abs(abs(x) - v * 100) < 1e-9 for x in cell_nums)  # 25% vs 0.25
                if not ok:
                    mismatches += 1
                    F.add("WARN", "FEEL-VALUE-MISMATCH", C.bible, ln,
                          f"{fid}: bible cell numbers {cell_nums} vs JSON {jval} — verify (units may differ)")
        elif isinstance(jval, str):
            jnums = [float(x) for x in re.findall(r"\d+(?:\.\d+)?", jval)]
            cell_nums = _cell_numbers(cell)
            if jnums and not all(any(abs(abs(x) - abs(c)) < 1e-9 for c in cell_nums) for x in jnums):
                mismatches += 1
                F.add("WARN", "FEEL-VALUE-MISMATCH", C.bible, ln,
                      f"{fid}: JSON string {jval!r} numbers disagree with bible cell — verify")
            # digit-free identifier strings (snake_case encodings of prose) are fine
        # --- status vocabulary (empty status = binding-table padding, skip)
        base_status = status.split("(")[0].split(",")[0].strip().lower()
        if status and base_status not in BIBLE_STATUSES:
            F.add("WARN", "FEEL-STATUS-LEGEND", C.bible, ln,
                  f"{fid}: status {status!r} not in the bible's own legend "
                  f"(locked/tunable/pending; qualifiers like '(behavior)' ok)")
        if jstat and jstat.strip().lower() not in BIBLE_STATUSES:
            F.add("WARN", "FEEL-STATUS-LEGEND", C.feel_json, 0,
                  f"{fid}: JSON status {jstat!r} not in the bible's legend "
                  f"(locked/tunable/pending) — '{jstat}' is DECISIONS vocabulary")
        # --- provenance vocabulary (allow prose like 'R1 → R19 (D-130 rev 2)')
        codes = {c for c in re.findall(r"\b(?:R[123]|SW|M|D|A)\b", prov)}
        odd = [tok for tok in re.findall(r"\bR\d+\b", prov)
               if tok not in {"R1", "R2", "R3"}]
        if odd:
            F.add("INFO", "FEEL-PROV-NOMENCLATURE", C.bible, ln,
                  f"{fid}: provenance {prov!r} contains round numbers ({', '.join(odd)}) "
                  f"that collide with the R1/R2/R3 provenance code legend")
        if codes and not codes <= BIBLE_PROV:
            F.add("WARN", "FEEL-PROV-LEGEND", C.bible, ln,
                  f"{fid}: provenance codes {sorted(codes - BIBLE_PROV)} outside legend")
    if mismatches == 0:
        F.add("PASS", "FEEL-VALUES", C.bible, 1, "all comparable bible/JSON values agree")


def check_fb_citations(C: Corpus):
    bible = parse_bible(C)
    known = set(bible)
    used = set()
    for rel in C.prose_files():
        for i, line in C.lines(rel):
            for m in re.finditer(r"\bFB-[A-Z]{2,4}-\d{2}\b", line):
                fid = m.group(0)
                used.add(fid)
                if fid not in known:
                    F.add("ERROR", "FB-DANGLING", rel, i,
                          f"{fid} cited but not defined in the feel bible")
    orphans = sorted(known - used)
    for fid in orphans:
        F.add("INFO", "FB-ORPHAN", C.bible, bible[fid][4],
              f"{fid} defined in bible but never cited in any spec/example")
    if known and used <= known:
        F.add("PASS", "FB-CITATIONS", C.bible, 1,
              f"{len(used & known)}/{len(known)} FB ids cited, no dangling")


def check_figures(C: Corpus):
    """Every NN.N% in Ch2/Ch3 must be a computed 3d6/initiative figure."""
    # every one-decimal percentage in Ch2/Ch3 must be a computed 3d6/initiative
    # figure (integer percentages are multiplier/win-band prose, not claims)
    bad = 0
    for ch in ("specs/02-combat-director.md", "specs/03-progression-and-trees.md"):
        if ch not in C.files:
            continue
        for i, line in C.lines(ch):
            for m in re.finditer(r"(\d+\.\d+)\s*%", line):
                val = round(float(m.group(1)), 1)
                if val not in INIT_DOMAIN:
                    bad += 1
                    F.add("ERROR", "FIGURE-DOMAIN", ch, i,
                          f"percentage {m.group(1)}% does not match any computed "
                          f"3d6 cumulative or initiative figure (see scripts/mos_table.py)")
    if bad == 0:
        F.add("PASS", "FIGURE-DOMAIN", "specs/02-combat-director.md", 1,
              "every Ch2/Ch3 percentage is an exact computed 3d6/initiative value")
    # initiative prose figures vs computed (all one-decimal %s already covered
    # by FIGURE-DOMAIN above; no separate presence check needed)
    # point-buy ladder: AC-3.1 pairs
    ac31 = [l for _, l in C.lines("specs/03-progression-and-trees.md") if "AC-3.1" in l]
    for line in ac31:
        for m in re.finditer(r"(\d+)\s*→\s*(\d+)", line):
            stat, cost = int(m.group(1)), int(m.group(2))
            if point_buy_cost(stat) != cost:
                F.add("ERROR", "LADDER-MATH", "specs/03-progression-and-trees.md", 0,
                      f"AC-3.1: cost({stat}) stated {cost}, computed {point_buy_cost(stat)}")
    # exemplars: cost==30, and the '94 stat points' conflation
    ch3 = C.files.get("specs/03-progression-and-trees.md", [])
    sums = {}
    for i, line in enumerate(ch3, 1):
        m = re.match(r"\|\s*\*\*(.+?)\*\*\s*\|\s*([\d,\s]+)\|", line)
        if m and "," in m.group(2):
            arr = [int(x) for x in re.findall(r"\d+", m.group(2))][:8]
            if len(arr) == 8:
                cost = sum(point_buy_cost(s) for s in arr)
                sums[m.group(1).strip()] = sum(arr)
                if cost != 30:
                    F.add("ERROR", "EXEMPLAR-COST", "specs/03-progression-and-trees.md", i,
                          f"{m.group(1).strip()}: point-buy cost {cost} != 30")
    m94 = re.search(r"total (\d+) stat points at creation \(average ([\d.]+)\)", "\n".join(ch3))
    if m94:
        claimed, avg = int(m94.group(1)), float(m94.group(2))
        if sums and any(s != claimed for s in sums.values()):
            offender = ", ".join(f"{k}={v}" for k, v in sorted(sums.items()) if v != claimed)
            F.add("WARN", "STATPOINTS-CONFLATION", "specs/03-progression-and-trees.md", 0,
                  f"'total {claimed} stat points at creation' conflates budget with stat points: "
                  f"true only when no purchase exceeds 14 ({offender}); escalating-cost buys "
                  f"yield fewer stat points for the same 30 budget. mos_table.py prints the same "
                  f"conflation")
    # VP figures cited in Ch3 prose (two citation shapes)
    joined3 = "\n".join(ch3)
    checked = 0
    for i, line in enumerate(ch3, 1):
        for m in re.finditer(r"runs (\d+) VP \(Physical (\d+)\) to (\d+) \(Physical (\d+)\)", line):
            lvl = 1 if "level-1" in line else (20 if "level-20" in line else None)
            for phys, expect in ((int(m.group(2)), int(m.group(1))),
                                 (int(m.group(4)), int(m.group(3)))):
                checked += 1
                if lvl is not None and vp(lvl, phys) != expect:
                    F.add("ERROR", "VP-MATH", "specs/03-progression-and-trees.md", i,
                          f"VP({lvl},{phys}) stated {expect}, computed {vp(lvl, phys)}")
        for m in re.finditer(r"L(\d+) Physical (\d+) → (\d+)", line):
            checked += 1
            if vp(int(m.group(1)), int(m.group(2))) != int(m.group(3)):
                F.add("ERROR", "VP-MATH", "specs/03-progression-and-trees.md", i,
                      f"VP({m.group(1)},{m.group(2)}) stated {m.group(3)}, "
                      f"computed {vp(int(m.group(1)), int(m.group(2)))}")
    if checked == 0:
        F.add("INFO", "FIGURE-UNCHECKED", "specs/03-progression-and-trees.md", 0,
              "no VP figures found by parser — not machine-checked")
    else:
        F.add("PASS", "VP-MATH", "specs/03-progression-and-trees.md", 0,
              f"{checked} VP figures verified against FB-CBT-21")
    # battery arithmetic
    flat, _ = parse_json_feel(C)
    cl = flat.get("FB-CLK-01", {}).get("value")
    cr = flat.get("FB-CLK-02", {}).get("value")
    cb = flat.get("FB-CLK-04", {}).get("value")
    if None not in (cl, cr, cb):
        ok = (abs(cl * cr - 6.0) < 1e-9) and (cb == 6) and (cb * cl == 18.0)
        if not ok:
            F.add("ERROR", "CLOCK-MATH", C.feel_json, 0,
                  f"tick={cl} ticks/round={cr} battery={cb} — derived constants inconsistent")
        else:
            F.add("PASS", "CLOCK-MATH", C.feel_json, 0, "3s tick x 2 = 6s round; 6 ticks = 18s = 3 rounds")
    # XP curve
    if "190,000" in joined3 and 20 * 19 * 500 != 190000:
        F.add("ERROR", "XP-MATH", "specs/03-progression-and-trees.md", 0, "cumulative XP formula != 190,000 at L20")
    elif "190,000" in joined3:
        F.add("PASS", "XP-MATH", "specs/03-progression-and-trees.md", 0, "L(L-1)x500 = 190,000 at L20 ✓")


def check_cadence(C: Corpus):
    """LAW-CADENCE (D-142, user ruling): one attack per tick, 2 ticks = 1 round.
    Live text must not state a per-round action limit; revision-history rows and
    DECISIONS entries may quote the superseded phrasing (they are the record of
    the change). Positive check: the canonical statements exist (FB-CBT-11 row,
    Ch2 §7 baseline, combat-local alignment)."""
    patterns = [
        (re.compile(r"actions per round"), "states an actions-per-round economy"),
        (re.compile(r"1 action per round|one action per round"), "states 1 action/round baseline"),
        (re.compile(r"attacks per round"), "governs 'attacks per round'"),
        (re.compile(r"actions?/round"), "actions/round shorthand"),
    ]
    hits = []
    for rel in C.prose_files():
        if rel == "DECISIONS.md":
            continue  # the decision log quotes superseded phrasing by design
        for i, line in C.lines(rel):
            if is_history_line(rel, line):
                continue
            for pat, desc in patterns:
                if pat.search(line):
                    hits.append((rel, i, desc, line.strip()[:110]))
                    break
    for rel, i, desc, line in hits:
        F.add("ERROR", "CADENCE-CONFLICT", rel, i,
              f"{desc}; conflicts with {LAW_CADENCE}. Line: {line!r}")
    # positive verification of the consolidated law
    bible_ok = any("attacks per tick" in l and "FB-CBT-11" in l
                   for _, l in C.lines(C.bible) if not is_history_line(C.bible, l))
    ch2_ok = any("one attack per tick" in l
                 for _, l in C.lines("specs/02-combat-director.md") if not REV_ROW_RE.match(l))
    align_ok = any("combat-local" in l and ("% 2 == 0" in l or "combat_start_tick" in l)
                   for _, l in C.lines("specs/01-architecture-and-game-loop.md"))
    denom_ok = any("2 ticks = 1 round" in l
                   for rel in ("specs/02-combat-director.md", "specs/00-feel-bible.md", "DECISIONS.md")
                   for _, l in C.lines(rel))
    if not hits and bible_ok and ch2_ok and align_ok and denom_ok:
        F.add("PASS", "CADENCE", C.bible, 0,
              "D-142 consolidated: FB-CBT-11 = 1 attack/tick, Ch2 §7 baseline per-tick, "
              "combat-local round alignment, 2 ticks = 1 round stated — no live per-round limits")
    else:
        for name, ok in (("FB-CBT-11 bible row", bible_ok), ("Ch2 §7 baseline", ch2_ok),
                         ("combat-local alignment", align_ok), ("denomination law", denom_ok)):
            if not ok:
                F.add("ERROR", "CADENCE-LAW-MISSING", C.bible, 0,
                      f"D-142 consolidation incomplete: {name} not found in live text")


def check_round_alignment(C: Corpus):
    """Combat enters between ticks; auto-pause keys on global tick parity —
    is a combat-local round anchor defined anywhere?"""
    anchor = list(C.find(r"round_index|combat[- ]local round|rounds? since combat|round parit|combat-local parity|combat_start_tick", regex=True,
                         scope=[r for r in C.files if r.startswith("specs/")]))
    resets = [loc for loc in anchor if re.search(r"reset|combat[- _]start|entry|anchors?", loc[2], re.I)]
    entry_between = list(C.find("Entry happens between ticks", scope=["specs/02-combat-director.md"]))
    parity = list(C.find(r"tick_index % 2 == 0", regex=True, scope=["specs/00-feel-bible.md"]))
    if entry_between and parity and not resets:
        F.add("WARN", "ROUND-ALIGNMENT", "specs/02-combat-director.md", entry_between[0][1],
              "combat entry is between ticks while round-boundary logic (FB-CLK-09, "
              "per-round saves/effects) keys on GLOBAL tick parity — a fight starting after "
              "an odd tick gets a 1-tick first round; no combat-local round anchor/reset is "
              "defined anywhere (searched all specs for round_index reset semantics)")
    else:
        F.add("PASS", "ROUND-ALIGNMENT", "specs/02-combat-director.md", 0,
              f"round anchor handling defined ({len(resets)} anchor/reset mentions)")


# ------------------------------------------------------ events and intents

SYM_PAIR_RE = re.compile(r"`?([a-z][a-z0-9_]{3,})(?:/([a-z][a-z0-9_]{3,}))?\{")


def event_universe(C: Corpus):
    """declared: symbols on enumeration lines (>=2 backticked sym{} tokens, or
    an 'Intents in/out' line); used: every sym{} token anywhere. Slash pairs
    ('dialog_started/ended{') register BOTH composed names."""
    declared: dict[str, list[tuple[str, int]]] = {}
    used: dict[str, list[tuple[str, int]]] = {}

    def expand(m: re.Match) -> set[str]:
        out = {m.group(1)}
        if m.group(2):  # dialog_started/ended -> also dialog_ended
            out.add(m.group(1).rsplit("_", 1)[0] + "_" + m.group(2))
        return out

    for rel in C.prose_files():
        for i, line in C.lines(rel):
            toks: set[str] = set()
            for m in SYM_PAIR_RE.finditer(line):
                toks |= expand(m)
            for t in toks:
                used.setdefault(t, []).append((rel, i))
            backticked: set[str] = set()
            for m in re.finditer(r"`([a-z][a-z0-9_]{3,})(?:/([a-z][a-z0-9_]{3,}))?\{", line):
                backticked |= expand(m)
            # declaration lines: catalogs (>=2 syms), Intents in/out rows, and
            # explicit "catalog addition" declarations (Ch16 §12 / D-140 rev 2)
            if (len(backticked) >= 2 or re.match(r"\s*[-*]?\s*\*\*Intents (?:in|out)", line)
                    or re.search(r"catalog addition", line, re.I)):
                for t in backticked:
                    declared.setdefault(t, []).append((rel, i))
    return declared, used


def check_events(C: Corpus):
    declared, used = event_universe(C)
    # vocabulary sources beyond event catalogs: watch-grammar effects (Ch5 §7),
    # cutscene step kinds (cutscene_data.gd) — both closed sets in the spec
    declared |= {t: [("vocabulary", 0)] for t in parse_effect_vocab(C)}
    cs_text = "\n".join(C.files.get("examples/cutscene/cutscene_data.gd", []))
    m = re.search(r"KNOWN_KINDS\s*:=\s*\[(.*?)\]", cs_text, re.S)  # spans lines
    if m:
        declared |= {t: [("vocabulary", 0)]
                     for t in re.findall(r'"([a-z_]+)"', m.group(1))}
    undeclared = {s: locs for s, locs in used.items()
                  if s not in declared and not s.startswith(("bt_", "func"))}
    # payload-struct and save/diff field names that pattern-match sym{...} but
    # are not events (Ch1 action_resolved payload 'check{}', Ch8 world-diff
    # fields, Ch10/Ch13 save fields — verified by location)
    noise = ("payload", "reason", "outcome", "participants", "speaker", "target",
             "actor", "item", "count", "value", "scope", "watch", "trigger",
             "check", "looted", "moved", "unlocked", "armed", "rng_counters")
    for s, locs in sorted(undeclared.items()):
        if s in noise or s == "credit_shown":  # credit_shown has its own dedicated check
            continue
        first = locs[0]
        F.add("WARN", "SYM-UNDECLARED", first[0], first[1],
              f"symbol {s}{{...}} used {len(locs)}x but never appears on any "
              f"catalog/enumeration line (Ch1 §8 or a chapter event list)")
    # zero-new-events chapters must introduce no never-declared symbol
    zero_ch = [rel for rel in C.files if rel.startswith("specs/")
               and any("zero new events" in l for _, l in C.lines(rel))]
    for rel in sorted(zero_ch):
        own = {s for s, locs in used.items() if any(l[0] == rel for l in locs)}
        bad = {s for s in own if s in undeclared and s not in noise}
        if bad:
            F.add("ERROR", "ZERO-NEW-EVENTS", rel, 0,
                  f"chapter claims 'zero new events' but uses never-declared event "
                  f"symbols: {', '.join(sorted(bad))} (catalog-diff would fail)")
    # credit_shown: declared at Ch16 §12 (D-140 rev 2) — verify declaration exists
    cs_declared = "credit_shown" in declared
    cs_used = [loc for loc in used.get("credit_shown", [])]
    if not cs_declared and cs_used:
        F.add("ERROR", "CREDIT-EVENT-UNDECLARED", cs_used[0][0], cs_used[0][1],
              "`credit_shown` is emitted by credit_queue.gd but appears on no event-catalog "
              "declaration line — D-140 rev 2 declares it as Ch16's one catalog addition")
    elif cs_declared and cs_used:
        F.add("PASS", "CREDIT-EVENT", "specs/16-content-and-pipeline.md", 0,
              "`credit_shown` declared (Ch16 §12, D-140 rev 2) and emitted (credit_queue.gd)")
    # intent_rejected reason vocabulary. Canonical = the parenthesized list on
    # Ch1 §8's intent_rejected line. Uses = backticked ALL_CAPS codes on any
    # reject/refusal line corpus-wide. Other events' `{...reason: A|B}` payload
    # enums (combat_started, party_changed) are excluded — not reject codes.
    arming_events = {"SELF_MISS", "SELF_CRIT", "SELF_MOS_GE", "SELF_KILL",
                     "ALLY_MISS", "ALLY_DOWNED", "COMBAT_START", "ROUND_START"}
    game_states = {"BOOT", "WORLD", "EXPLORE", "COMBAT", "DIALOG", "CUTSCENE",
                   "MENU", "COLD_OPEN", "CHAR_GEN", "VICTORY", "WIPE"}
    payload_enums: set[str] = set()
    refusal_enum_uses: dict[str, tuple] = {}
    for rel in C.files:
        if not rel.startswith("specs/"):
            continue
        for i, line in C.lines(rel):
            for pm in re.finditer(r"([a-z_]+)\{[^}]*reason[s]?:\s*([A-Z_| ,/]+)", line):
                toks = {t.strip() for t in re.split(r"[|,/]", pm.group(2)) if t.strip()}
                if re.search(r"reject|refus", pm.group(1)):
                    # refusal events' own reason enums are genuine reject codes
                    for t in toks:
                        refusal_enum_uses.setdefault(t, (rel, i))
                else:
                    payload_enums |= toks
    canonical: set[str] = set()
    ch1_lines = C.files.get("specs/01-architecture-and-game-loop.md", [])
    # D-144: the closed enum lives in Ch1 §8's grouped bullet block under the
    # "reason-code vocabulary is closed" line; legacy inline lists still accepted
    try:
        start = next(i for i, l in enumerate(ch1_lines) if "reason-code vocabulary is closed" in l)
    except StopIteration:
        start = None
    if start is not None:
        for l in ch1_lines[start:start + 12]:
            canonical |= set(re.findall(r"`([A-Z_]{3,})`", l))
    for _, line in enumerate(ch1_lines):
        if "intent_rejected" in line and "reason" in line and "canonical" not in line:
            canonical |= set(re.findall(r"`([A-Z_]{3,})`", line))
    in_use: dict[str, tuple] = dict(refusal_enum_uses)
    for rel in C.prose_files():
        for i, line in C.lines(rel):
            if not re.search(r"intent_rejected|reject|refus", line, re.I):
                continue
            for m in re.finditer(r"`([A-Z_]{3,})`", line):
                tok = m.group(1)
                if tok in arming_events or tok in payload_enums or tok in game_states \
                        or tok.startswith("D-"):
                    continue
                in_use.setdefault(tok, (rel, i))
    undeclared = {t: loc for t, loc in in_use.items() if t not in canonical}
    if undeclared:
        listing = ", ".join(f"{t} ({loc[0]}:{loc[1]})" for t, loc in sorted(undeclared.items()))
        F.add("ERROR", "REASON-UNDECLARED", "specs/01-architecture-and-game-loop.md", 0,
              f"intent_rejected reason vocabulary is open: {len(undeclared)} codes in use "
              f"across chapters but absent from the canonical Ch1 §8 enumeration "
              f"({sorted(canonical)}). By D-133's own closed-vocabulary rule these must be "
              f"declared: {listing}")
    else:
        F.add("PASS", "REASON-VOCAB", "specs/01-architecture-and-game-loop.md", 0,
              "all reject reason codes declared")
    if declared:
        F.add("PASS", "EVENT-CATALOG", "specs/01-architecture-and-game-loop.md", 0,
              f"{len(declared)} symbols declared on enumeration lines; {len(undeclared)} used-elsewhere")


# ------------------------------------------------------ vocabularies/closure

def parse_effect_vocab(C: Corpus):
    """Watch-grammar effect kinds: the Ch5 §7 set (incl. D-145's open_door) plus
    the three routing intents (force_combat / start_dialogue / start_cutscene,
    D-81/D-95)."""
    allow = {"xp_award", "journal_set", "flag_set", "companion_recruit",
             "unlock_content", "grant_item", "open_door", "force_combat",
             "start_dialogue", "start_cutscene"}
    specs_text = "\n".join(l for rel in C.files if rel.startswith("specs/")
                           for _, l in C.lines(rel))
    return {t for t in allow if re.search(r"`" + t + r"\{", specs_text)}


def check_watch_grammar(C: Corpus):
    vocab = parse_effect_vocab(C)
    if not vocab:
        F.add("ERROR", "NO-EFFECT-VOCAB", "specs/05-dialogue-and-choicememory.md", 0,
              "could not parse the watch effect vocabulary from Ch5 §7")
        return
    bad = []
    for rel in C.examples:
        for i, line in C.lines(rel):
            for m in re.finditer(r"effect\s*=\s*\"([a-z_]+)\"", line):
                if m.group(1) not in vocab:
                    bad.append((rel, i, m.group(1)))
    for rel, i, kind in bad:
        F.add("ERROR", "EFFECT-UNKNOWN", rel, i,
              f"effect kind {kind!r} is not in the Ch5 §7 watch-grammar vocabulary "
              f"({sorted(vocab)}) — by D-81/D-133 the lint fails this file; if doors "
              f"need an open verb, the grammar must grow it first (spec change, not data)")
    if not bad:
        F.add("PASS", "EFFECT-VOCAB", "examples/", 0, "all example effect kinds are in the grammar")


def check_hooks(C: Corpus):
    # Ch14 closed vocabulary — live §8 text only (rev rows quote superseded names)
    ch14_lines = C.files.get("specs/14-animation.md", [])
    vocab = set()
    in_sec = False
    for line in ch14_lines:
        if re.match(r"## 8\.", line):
            in_sec = True
        elif re.match(r"## 9\.", line) and in_sec:
            break
        elif in_sec:
            for tok in re.findall(r"`(hook_[a-z_/]+)`", line):
                if "/" in tok:
                    stem = tok.split("/")[0]
                    vocab.add(stem)
                    vocab.add(stem.rsplit("_", 1)[0] + "_" + tok.split("/")[1])
                else:
                    vocab.add(tok)
    vocab = {v for v in vocab if v.startswith("hook_")}
    if not vocab:
        F.add("ERROR", "NO-HOOK-VOCAB", "specs/14-animation.md", 0, "cannot parse D-123 hook vocabulary")
        return
    # Ch7 slot table hook column (## 4 section, last table column) — each cell
    # may name one hook per slot ("`a` / `b`" for paired rows); validate tokens
    ch7_lines = C.files.get("specs/07-items-and-equipment.md", [])
    in_sec = False
    ch7_hooks: dict[str, tuple[int, str]] = {}
    for i, line in enumerate(ch7_lines, 1):
        if re.match(r"## 4\.", line):
            in_sec = True
        elif re.match(r"## 5\.", line) and in_sec:
            break
        elif in_sec and line.startswith("|") and "Slot" not in line and "---" not in line:
            cols = [c.strip() for c in line.strip("|").split("|")]
            if len(cols) >= 3:
                hook_cell = cols[-1]
                slot = cols[0].split("/")[0].strip()
                for tok in re.findall(r"`(hook_[a-z_]+)`", hook_cell):
                    ch7_hooks[tok] = (i, slot)
    for hook, (i, slot) in sorted(ch7_hooks.items()):
        if hook not in vocab:
            F.add("ERROR", "HOOK-VOCAB-MISMATCH", "specs/07-items-and-equipment.md", i,
                  f"slot table names hook {hook!r} for {slot!r}, outside the closed "
                  f"D-123 rev 2 vocabulary {sorted(vocab)} (Ch14 says 'Chapter 7's 9-slot table "
                  f"maps slot -> hook' and the lint closes this vocabulary)")
    # both directions: 9 slots all mapped?
    n_slots = len({s for _, (i, s) in ch7_hooks.items()})
    unmapped = [s for s, line in
                ((cols[0], line) for line in ch7_lines
                 if False)]  # placeholder; count rows with — below
    dash_rows = []
    in_sec = False
    for i, line in enumerate(ch7_lines, 1):
        if re.match(r"## 4\.", line):
            in_sec = True
        elif re.match(r"## 5\.", line) and in_sec:
            break
        elif in_sec and line.startswith("|") and "Slot" not in line and "---" not in line:
            cols = [c.strip() for c in line.strip("|").split("|")]
            if len(cols) >= 3 and cols[-1] == "—":
                dash_rows.append((i, cols[0]))
    for i, slot in dash_rows:
        F.add("WARN", "HOOK-UNMAPPED-SLOT", "specs/07-items-and-equipment.md", i,
              f"slot {slot!r} has no model hook, but Ch14/D-123 claim one vocabulary "
              f"covers the 9-slot table (hook_implant_slot/hook_belt exist unused)")
    F.add("PASS", "HOOK-VOCAB", "specs/14-animation.md", 0,
          f"parsed {len(vocab)} Ch14 hooks; Ch7 table maps {len(ch7_hooks)} hook names")


def check_cutscene_vocab(C: Corpus):
    kn = None
    cs_text = "\n".join(C.files.get("examples/cutscene/cutscene_data.gd", []))
    m = re.search(r"KNOWN_KINDS\s*:=\s*\[(.*?)\]", cs_text, re.S)
    if m:
        kn = set(re.findall(r'"([a-z_]+)"', m.group(1)))
    ch12 = "\n".join(C.files.get("specs/12-cutscenes.md", []))
    ch12_kinds = set(re.findall(r"`\s*([a-z_]+)\s*`\s*\|", ch12))
    ch12_kinds |= set(re.findall(r"\| `([a-z_]+)`", ch12))
    if kn and ch12_kinds:
        only_seed = kn - ch12_kinds
        only_spec = {k for k in ch12_kinds - kn
                     if k in {"shot", "stage", "line", "anim", "fade", "letterbox",
                              "wait", "effect", "terminator", "relocate", "music", "ambience", "cue"}}
        if only_seed or only_spec:
            F.add("WARN", "CUTSCENE-VOCAB", "examples/cutscene/cutscene_data.gd", 0,
                  f"step vocabulary drift — seed-only: {sorted(only_seed)}, "
                  f"spec-only: {sorted(only_spec)}")
        else:
            F.add("PASS", "CUTSCENE-VOCAB", "examples/cutscene/cutscene_data.gd", 0,
                  f"{len(kn)} step kinds agree with Ch12")
    # pacing: FB-DLG-02 reading term must appear wherever the line rule is restated
    dlg02 = next(C.find(r"FB-DLG-02", regex=True, scope=[C.bible] if C.bible else []), None)
    if dlg02 and "reading" not in dlg02[2].lower():
        F.add("ERROR", "PACING-LAW", C.bible, dlg02[1],
              "FB-DLG-02 does not contain a reading-estimate term (R19 reading-first law)")
    for rel, pat in (("specs/12-cutscenes.md", r"max\(VO length, delay, FB-CUT-03\)"),
                     ("specs/12-cutscenes.md", r"max\(vo_length, delay, feel\[\"FB-CUT-03\"\]\)"),
                     ("examples/cutscene/cutscene_runtime.gd", r"max\(vo_length, delay")):
        for rel_i, line_i, line in C.find(pat, regex=True, scope=[rel]):
            F.add("ERROR", "PACING-READING-OMITTED", rel_i, line_i,
                  f"line-step duration = max(VO, delay, floor) omits FB-DLG-02's "
                  f"reading-estimate term (FB-DLG-04 chars/sec) — under the R19 no-VO "
                  f"posture the reading estimate IS the default term; long cinematic "
                  f"lines auto-advance at the 3 s floor")
    ch12_lines = [l for _, l in C.lines("specs/12-cutscenes.md")]
    if not any("reading" in l.lower() and "FB-CUT-03" in l for l in ch12_lines):
        F.add("INFO", "PACING-CH12", "specs/12-cutscenes.md", 0,
              "no Ch12 line joins 'reading' with FB-CUT-03 — the R19 override rippled "
              "into Ch5/Ch10/Ch15 but not Ch12 (see PACING-READING-OMITTED)")
    # floor asymmetry is documented as deliberate — surface as a design note
    flat, _ = parse_json_feel(C)
    d1 = flat.get("FB-DLG-01", {}).get("value")
    c3 = flat.get("FB-CUT-03", {}).get("value")
    if isinstance(d1, (int, float)) and isinstance(c3, (int, float)) and d1 > c3:
        F.add("INFO", "PACING-FLOOR-ASYMMETRY", C.bible, 0,
              f"dialog floor FB-DLG-01 ({d1} s) vs cutscene line floor FB-CUT-03 "
              f"({c3} s) — the bible documents the rationale ('a staged line lands "
              f"shorter'), but under the reading-first posture a 10 s floor on short "
              f"dialogue replies is the one constant still fighting D-130 rev 2; "
              f"R20 could shrink it or move it to authored delay")


def check_seeds(C: Corpus):
    for rel in C.examples:
        if rel.endswith(".tres"):
            first = next(C.lines(rel))[1] if C.files.get(rel) else ""
            if not first.startswith("[gd_resource"):
                F.add("ERROR", "TRES-HEADER", rel, 1,
                      f"file does not start with '[gd_resource' — Godot cannot parse it "
                      f"(first line: {first[:60]!r})")
    for rel, i, line in C.find(r"ALLY_DOWED", regex=True, scope=list(C.prose_files())):
        F.add("WARN", "TYPO", rel, i, "'ALLY_DOWED' — enum is ALLY_DOWNED; comment typo")
    # stale D-49 rev-1 rule in the seed
    si = [loc for loc in C.find("tier-0 chain seed", scope=["examples/abilities/sparking_iron.tres"])]
    for rel, i, line in si:
        window = "\n".join(C.files[rel][i - 1:i + 2])
        if "must contain" in window and "D-49" in window and "rev 2" not in window:
            F.add("ERROR", "D49-STALE-RULE", rel, i,
                  "seed comment still asserts the rev-1 rule ('tier-0 chain seed every "
                  "tree must contain (D-49)') — D-49 rev 2 DELETED that requirement "
                  "(user correction R7); AC-3.7 asserts no tree-shape coupling. An "
                  "implementing agent re-introduces the bug from this comment")
    # battery/weaponskill invariants on ability tres
    for rel in C.examples:
        if not rel.endswith(".tres") or "/abilities/" not in rel:
            continue
        text = "\n".join(C.files[rel])
        aid = re.search(r'id\s*=\s*&?"([\w.]+)"', text)
        typ = re.search(r'type\s*=\s*(\d+)', text)
        cost = re.search(r'battery_cost\s*=\s*(\d+)', text)
        armed = re.search(r'arming_triggers\s*=\s*\[([^\]]*)\]', text)
        if typ and typ.group(1) == "1" and cost and int(cost.group(1)) <= 0:
            F.add("ERROR", "BATTERY-SEED", rel, 0, "type BATTERY but battery_cost <= 0")
    # assert-based gate failures in Ch1 pseudocode
    for rel, i, line in C.find(r"assert\(", regex=True, scope=["specs/01-architecture-and-game-loop.md"]):
        if "battery" in line.lower() or "armed" in line.lower():
            F.add("WARN", "ASSERT-GATE", rel, i,
                  "gate re-check at resolution uses assert() — a stale gate is a crash, "
                  "not an intent_rejected event; spec should name the failure mode")
    # dice pseudocode bug: '3 * d6(stream)' is one die x3 (uniform), not 3d6
    for rel, i, line in C.find(r"3 \* d6", regex=True,
                                scope=[r for r in C.files if r.startswith("specs/")]):
        if is_history_line(rel, line):
            continue  # revision rows quote the fixed bug as history
        F.add("ERROR", "DICE-PSEUDOCODE", rel, i,
              "'3 * d6(stream)' is one die multiplied by 3 (uniform 3,6,...,18), not "
              "3d6 (bell) — the adjacent comment says sequential draws; an agent "
              "implementing the pseudocode literally ships a flat distribution")


def check_rev1_leftovers(C: Corpus):
    """Named rev-1 artifacts the override rounds deleted but live text still
    carries (history rows in revision tables may quote them by design)."""
    # swap_weapons: D-74 rev 2 deleted the swap intent ('both slots live')
    swap_hits = [loc for loc in C.find("swap_weapons",
                 scope=[r for r in C.files if r.startswith("specs/")])
                 if not is_history_line(loc[0], loc[2])]
    for rel, i, line in swap_hits:
        F.add("ERROR", "SWAP-WEAPONS-LEFTOVER", rel, i,
              "`swap_weapons` survives here but D-74 rev 2 deleted the swap intent "
              "(both weapon slots live simultaneously; the choose-better selector is a "
              "sim rule, not a swap) and it appears in no intent catalog — dead rev-1 "
              "text or an unnamed inventory action")
    if not swap_hits:
        F.add("PASS", "REV1-CLEAN", "specs/", 0, "no live swap_weapons / dodge_margin rev-1 leftovers")
    # dodge_margin: D-40 rev 2 reoriented grenades — the thrower rolls; the AoE
    # payload still names the margin after the target's deleted dodge roll
    dodge_hits = [loc for loc in C.find("dodge_margin",
                  scope=[r for r in C.files if r.startswith("specs/")])
                  if not is_history_line(loc[0], loc[2])]
    for rel, i, line in dodge_hits:
        F.add("WARN", "DODGE-MARGIN-NAME", rel, i,
              "aoe_resolved payload field 'dodge_margin' is rev-1 vocabulary: D-40 rev 2 "
              "reoriented the contest (the thrower rolls; the margin is the attack "
              "margin vs the target's defense DC) — field name misleads implementers")


def check_out_of_combat_randomness(C: Corpus):
    """D-90 rev 3: the out-of-combat randomness enumeration is complete —
    loot, bash, and item_heal — and live text no longer claims 'sole randomness'."""
    d90_lines = [loc for loc in C.find("sole randomness",
                  scope=["DECISIONS.md", "specs/10-interaction-and-accessibility.md"])
                 if not is_history_line(loc[0], loc[2])]
    complete = any(all(t in loc[2] for t in ("loot", "bash", "item_heal"))
                   for loc in C.find("randomness enumeration", scope=["DECISIONS.md"]))
    heal_dice = list(C.find(r"heal_profile|item_heal", regex=True,
                            scope=["specs/07-items-and-equipment.md", "examples/items/"]))
    for rel, i, line in d90_lines:
        F.add("ERROR", "D90-RANDOMNESS-ENUM", rel, i,
              "live text claims 'sole randomness [outside combat] is loot + bash' — "
              "D-90 rev 3's complete enumeration is loot + bash + item_heal "
              "(medical heal rolls run outside combat too)")
    if complete and heal_dice and not d90_lines:
        F.add("PASS", "D90-ENUM", "DECISIONS.md", 0,
              "out-of-combat randomness enumeration complete: loot, bash, item_heal (D-90 rev 3)")


def check_stream_purposes(C: Corpus):
    """D-143: named-stream registry. Purposes in use must be members of Ch1 §6's
    closed vocabulary; fixture rng_counters keys are full '<purpose>:<owner>'."""
    purposes: dict[str, tuple] = {}
    for rel in C.prose_files():
        for i, line in C.lines(rel):
            for m in re.finditer(r"stream\([^)]*,\s*\"([a-z_]+)", line):
                purposes.setdefault(m.group(1), (rel, i))
    # registry declared in Ch1 §6 (D-143): the enumerated purpose families
    # (parameterized members like `check:<STAT>` / `aoe:<target>` count as their family)
    registry: set[str] = set()
    for _, line in C.lines("specs/01-architecture-and-game-loop.md"):
        if "purpose vocabulary" in line and "closed" in line:
            registry |= {m.group(1).lower() for m in re.finditer(
                r"`(initiative|check|aoe|ai|bark|item_heal|loot|bash)(?::[^`]*)?`", line)}
    fx = C.files.get(C.fixture, [])
    fx_text = "\n".join(fx)
    # fixture keys: "<purpose>:<owner>" -> draws
    fx_purposes = {m.group(1) for m in re.finditer(r"\"([a-z_]+):[\w.]+\"\s*:", fx_text)}
    if registry:
        unknown = sorted(set(purposes) - registry)
        if unknown:
            F.add("ERROR", "STREAM-PURPOSE-UNKNOWN", "specs/01-architecture-and-game-loop.md", 0,
                  f"stream purposes in use but not in D-143's Ch1 §6 registry: {unknown} "
                  f"(registry: {sorted(registry)}) — additions are spec revisions")
        else:
            F.add("PASS", "STREAM-REGISTRY", "specs/01-architecture-and-game-loop.md", 0,
                  f"D-143 registry closed ({sorted(registry)}); all corpus stream() purposes are members")
    else:
        F.add("ERROR", "STREAM-REGISTRY-MISSING", "specs/01-architecture-and-game-loop.md", 0,
              "D-143's closed purpose vocabulary not found in Ch1 §6")
    for p in sorted(fx_purposes):
        if registry and p not in registry:
            F.add("ERROR", "STREAM-PURPOSE-UNKNOWN", C.fixture, 0,
                  f"save fixture rng_counters uses purpose {p!r} outside D-143's registry "
                  f"({sorted(registry)})")


def check_save_fixture(C: Corpus):
    if C.fixture not in C.files:
        F.add("ERROR", "NO-FIXTURE", C.fixture, 0, "golden save fixture missing")
        return
    try:
        fx = json.loads("\n".join(C.files[C.fixture]))
    except json.JSONDecodeError as e:
        F.add("ERROR", "FIXTURE-PARSE", C.fixture, 0, f"fixture does not parse: {e}")
        return
    payload = fx.get("payload", {})

    # (a) ChoiceMemory typing (D-64 rev 3): enum choice tokens CHOICE.<C>.<O>,
    #     bool flags, int counters
    mem = payload.get("memory", {}).get("store", {})
    for scope, entries in mem.items():
        if not isinstance(entries, dict):
            continue
        for k, v in entries.items():
            legal = (isinstance(v, (bool, int)) and not isinstance(v, float)) or (
                isinstance(v, str) and re.fullmatch(r"CHOICE\.[A-Z0-9_]+\.[A-Z0-9_]+", v))
            if not legal:
                F.add("ERROR", "FIXTURE-CM-TYPE", C.fixture, 0,
                      f"memory {scope}.{k} = {v!r} — {LAW_CM}; bare strings/floats are illegal")

    # (b) point-buy legality (AC-3.1: spent == 30, stats in [8,18])
    for actor, sheet in payload.get("sheets", {}).items():
        bought = sheet.get("bought", {})
        if not bought:
            continue
        cost = sum(point_buy_cost(v) for v in bought.values())
        if cost != 30:
            F.add("ERROR", "FIXTURE-POINTBUY", C.fixture, 0,
                  f"{actor}: bought stats cost {cost}/30 points (AC-3.1 requires "
                  f"exactly 30; pending_picks={sheet.get('pending_picks')!r} so nothing "
                  f"is waiting) — the golden fixture encodes an illegal character")
        bad_stats = {k: v for k, v in bought.items() if not 8 <= v <= 18}
        if bad_stats:
            F.add("ERROR", "FIXTURE-STAT-RANGE", C.fixture, 0,
                  f"{actor}: stats outside [8,18]: {bad_stats}")

    # (c) learned[] must not contain the synthetic basic (D-53)
    for actor, sheet in payload.get("sheets", {}).items():
        for learned in sheet.get("learned", []):
            if learned.rstrip("}").endswith("basic_strike"):
                F.add("ERROR", "FIXTURE-BASIC-LEARNED", C.fixture, 0,
                      f"{actor}: learned[] contains {learned!r} — D-53: the universal "
                      f"basic attack is synthesized, 'never learned, never unlearned'; "
                      f"it must not ride the learned set")

    # (d) payload sections vs Ch13's nine-section table
    declared_sections = []
    for _, line in C.lines("specs/13-saves.md"):
        m = re.match(r"\|\s*`([a-z_]+)`\s*\|", line)
        if m and m.group(1) not in {"format_version", "encryption", "payload_sha256", "meta", "payload"}:
            declared_sections.append(m.group(1))
    fx_sections = set(payload)
    for sec in declared_sections:
        if sec not in fx_sections:
            F.add("WARN", "FIXTURE-SECTION-MISSING", C.fixture, 0,
                  f"Ch13 payload table declares section {sec!r}; fixture lacks it")
    for sec in sorted(fx_sections - set(declared_sections)):
        F.add("INFO", "FIXTURE-SECTION-EXTRA", C.fixture, 0,
              f"fixture section {sec!r} not in Ch13's payload table "
              f"(credits is D-141's additive section — expected)")


def check_id_namespaces(C: Corpus):
    """ids are stable public API (D-134) — manifest patterns, seed ids, and
    fixture ids must agree on spelling."""
    seed_ids: dict[str, str] = {}
    for rel in C.examples:
        if rel.endswith((".tres", ".gd")):
            for _, line in C.lines(rel):
                m = re.search(r'^\s*id\s*=\s*&?"([\w.]+)"', line)
                if m:
                    seed_ids.setdefault(m.group(1), rel)
    # manifest patterns
    if C.manifest in C.files:
        try:
            man = json.loads("\n".join(C.files[C.manifest]))
        except json.JSONDecodeError:
            man = {}
        ns = man.get("save_visible_namespaces", {})
        wf_ids = set()
        if C.wireframe in C.files:
            try:
                wf = json.loads("\n".join(C.files[C.wireframe]))
                wf_ids = {t.get("id") for t in wf.get("trees", []) if t.get("id")}
            except json.JSONDecodeError:
                pass
        roster_ids = set()
        for rel in ("examples/party/companion_roster.json", "examples/encounters/reference_ladder.json"):
            if rel in C.files:
                try:
                    data = json.loads("\n".join(C.files[rel]))
                    roster_ids |= {e.get("id") for e in data.get("entries", []) if e.get("id")}
                    for band in data.get("bands", []):
                        roster_ids |= set(band.get("enemies", {}))
                except json.JSONDecodeError:
                    pass
        all_ids = set(seed_ids) | set(parse_fixture_ids(C)) | wf_ids | roster_ids
        families = {i.split(".")[0] for i in all_ids if "." in i}
        for group, patterns in ns.items():
            if not isinstance(patterns, list):
                continue
            for pat in patterns:
                rx = re.compile("^" + re.escape(pat).replace(r"\*", ".*") + "$")
                matches = {i for i in all_ids if rx.match(i)}
                if not matches:
                    # static prefix (before the first wildcard): if other ids share
                    # it, the pattern is a spelling mismatch; if none do, the
                    # sub-family is simply not authored yet (wireframe stage)
                    static_prefix = re.escape(pat).replace(r"\*", ".*").split(".*")[0]
                    prefix_hits = [i for i in all_ids if i.startswith(static_prefix)]
                    if prefix_hits:
                        F.add("ERROR", "NS-MATCHES-NOTHING", C.manifest, 0,
                              f"save-visible namespace {group}: pattern {pat!r} matches no id "
                              f"though ids share its prefix (actual: {sorted(prefix_hits)[:8]})")
                    else:
                        F.add("INFO", "NS-UNPOPULATED", C.manifest, 0,
                              f"save-visible namespace {group}: pattern {pat!r} matches no id — "
                              f"no ids match its static prefix {static_prefix!r} yet "
                              f"(wireframe stage); becomes an error when content lands")
        # literal entries must exist as ids in some spelling
        for group, patterns in ns.items():
            if not isinstance(patterns, list):
                continue
            for pat in patterns:
                if "*" not in pat and pat not in seed_ids:
                    stem = pat.split(".", 1)[-1] if "." in pat else pat
                    if stem in seed_ids:
                        F.add("ERROR", "ID-SPELLING", C.manifest, 0,
                              f"manifest names {pat!r} but the seed's id is {stem!r} "
                              f"({seed_ids[stem]}) — D-134 makes ids public API; pick one "
                              f"spelling everywhere (manifest vs seed vs fixture)")
    # fixture quickbar/items vs seed spellings (sorted: set order is not stable)
    fx_ids = parse_fixture_ids(C)
    for fid in sorted(fx_ids):
        stem = fid.split(".", 1)[-1] if "." in fid else fid
        prefixed = fid.split(".", 1)[0] if "." in fid else None
        if stem in seed_ids and fid != stem:
            F.add("WARN", "ID-SPELLING", C.fixture, 0,
                  f"fixture uses {fid!r} while the seed id is {stem!r} — namespace "
                  f"prefix ({prefixed!r}) is not applied consistently across corpus")


def parse_fixture_ids(C: Corpus) -> set[str]:
    """Dotted ids the fixture (and example data files) name — every save-visible
    family (D-146), so manifest patterns are matched against real usage."""
    ids = set()
    families = r"(?:ability|item|abil|area|quest|entry|trg|mutiny|bulkhead|max|creature|encounter|tree|npc)"
    for rel in list(C.examples) + [C.fixture]:
        if not rel.endswith((".json", ".tres", ".gd")) or rel not in C.files:
            continue
        text = "\n".join(C.files[rel])
        for m in re.finditer(rf'"({families}\.[\w.]+)"', text):
            ids.add(m.group(1))
        for m in re.finditer(rf'id = &?"({families}\.[\w.]+)"', text):
            ids.add(m.group(1))
    return ids


def check_wireframe(C: Corpus):
    if C.wireframe not in C.files:
        F.add("WARN", "NO-WIREFRAME", C.wireframe, 0, "wireframe json missing")
        return
    wf = json.loads("\n".join(C.files[C.wireframe]))
    H = wf.get("height", 0)
    bands = wf.get("crossover_bands", [])
    import math
    exp_bands = sorted({max(0, round(H / 3)), max(0, round(2 * H / 3))})
    if bands != exp_bands:
        F.add("ERROR", "WIREFRAME-BANDS", C.wireframe, 0,
              f"crossover_bands {bands} != round(H/3), round(2H/3) = {exp_bands} for H={H}")
    trees = wf.get("trees", [])
    if len(trees) != 3:
        F.add("ERROR", "WIREFRAME-TREES", C.wireframe, 0, f"{len(trees)} trees, D-55 says 3")
    budget = wf.get("node_budget", 20)
    tol = wf.get("node_budget_tolerance", 1)
    bridges: set[tuple[str, str]] = set()
    for t in trees:
        total = 0
        for tier in t.get("tiers", []):
            n = len(tier.get("nodes", []))
            total += n
            for x in tier.get("crossovers", []):
                if tier["tier"] not in bands:
                    F.add("ERROR", "WIREFRAME-CROSS-BAND", C.wireframe, 0,
                          f"{t['id']}: crossover {x!r} outside bands {bands}")
                tgt = x.rsplit("_", 1)[-1]
                bridges.add((t["id"].split(".", 1)[-1], tgt))  # strip family prefix (tree.x -> x, D-146)
            if len(tier.get("crossovers", [])) > 0 and tier["tier"] in bands:
                pass
        if not abs(total - budget) <= tol:
            F.add("ERROR", "WIREFRAME-BUDGET", C.wireframe, 0,
                  f"{t['id']}: {total} nodes vs budget {budget}±{tol}")
        for b in bands:
            has = any(tier.get("crossovers") for tier in t.get("tiers", []) if tier["tier"] == b)
            if not has:
                F.add("ERROR", "WIREFRAME-BAND-MIN", C.wireframe, 0,
                      f"{t['id']}: no crossover in band tier {b} (per-band minimum >=1)")
    ids = {t["id"].split(".", 1)[-1] for t in trees}
    for a in sorted(ids):
        for b in sorted(ids):
            if a != b and (a, b) not in bridges:
                F.add("WARN", "WIREFRAME-ONE-WAY", C.wireframe, 0,
                      f"no crossover bridge {a} -> {b}")
    F.add("PASS", "WIREFRAME", C.wireframe, 0, "topology checks complete")


def check_cross_refs(C: Corpus):
    # headings per chapter
    headings: dict[str, set[int]] = {}
    for rel in C.files:
        if rel.startswith("specs/") and rel.endswith(".md"):
            hs = set()
            for _, line in C.lines(rel):
                m = re.match(r"## (\d+)\.", line)
                if m:
                    hs.add(int(m.group(1)))
            headings[rel] = hs
    ch_by_num = {}
    for n, rel in C.spec_chapters.items():
        ch_by_num[n] = rel
    ac_defined: set[str] = set()
    for rel in C.files:
        if rel.startswith("specs/"):
            for _, line in C.lines(rel):
                for m in re.finditer(r"\*?\*?AC-(\d+)-(\d+)\*?\*?", line):
                    ac_defined.add(f"AC-{m.group(1)}-{m.group(2)}")
    ac_cited: dict[str, tuple] = {}
    for rel in C.prose_files():
        for i, line in C.lines(rel):
            for m in re.finditer(r"\bAC-(\d+)-(\d+)\b", line):
                key = f"AC-{m.group(1)}-{m.group(2)}"
                # definitions look like '- **AC-2.3**' style or table rows
                if re.match(r"\s*[-*|].{0,12}AC-" + m.group(1) + r"-" + m.group(2), line):
                    continue
                ac_cited.setdefault(key, (rel, i))
    for key, (rel, i) in sorted(ac_cited.items(), key=lambda kv: (int(kv[0].split("-")[1]), int(kv[0].split("-")[2]))):
        if key not in ac_defined:
            F.add("ERROR", "AC-DANGLING", rel, i, f"{key} cited but never defined in any chapter's acceptance list")
    # chapter § references
    for rel in C.prose_files():
        if not rel.startswith("specs/"):
            continue
        for i, line in C.lines(rel):
            for m in re.finditer(r"(?:Chapter|Ch\.?|Ch)(\d{1,2})\s*§(\d+)", line):
                n, s = int(m.group(1)), int(m.group(2))
                if n == 0 and "feel" not in rel:
                    pass
                target = ch_by_num.get(n)
                if target is None:
                    F.add("ERROR", "CHAPTER-DANGLING", rel, i,
                          f"reference to Chapter {n} §{s} — no such chapter file")
                elif s not in headings.get(target, set()):
                    F.add("WARN", "SECTION-DANGLING", rel, i,
                          f"Chapter {n} §{s}: target has sections {sorted(headings.get(target, set()))}")
    # M-recipes
    m_defined = set()
    for _, line in C.lines(C.bible or "specs/00-feel-bible.md"):
        for m in re.finditer(r"\bM-(\d{2})\b", line):
            m_defined.add(f"M-{m.group(1)}")
    for rel in C.prose_files():
        for i, line in C.lines(rel):
            for m in re.finditer(r"\bM-(\d{2})\b", line):
                if f"M-{m.group(1)}" not in m_defined:
                    F.add("ERROR", "M-DANGLING", rel, i, f"M-{m.group(1)} cited but not in the bible's recipe list")
    if ac_defined:
        F.add("PASS", "AC-REFS", "-", 0, f"{len(ac_defined)} AC ids defined")


def check_readme_revs(C: Corpus):
    if not C.readme:
        return
    claimed: dict[str, int] = {}
    for _, line in C.lines(C.readme):
        m = re.search(r"(specs/[\w.-]+\.md).*?\(rev (\d+)\)", line)
        if m:
            claimed[m.group(1)] = int(m.group(2))
    for rel, want in sorted(claimed.items()):
        actual = 0
        in_hist = False
        for _, line in C.lines(rel):
            if re.match(r"## .*[Rr]evision history", line):
                in_hist = True
            elif in_hist and re.match(r"## ", line):
                in_hist = False
            elif in_hist:
                m = re.match(r"\|\s*(\d+)\s*\|", line)
                if m:
                    actual = max(actual, int(m.group(1)))
        if actual and actual != want:
            F.add("ERROR", "REV-DRIFT", C.readme, 0,
                  f"README says {rel} is (rev {want}) but the chapter's revision history "
                  f"has {actual} rows (rev {actual})")
        elif not actual:
            F.add("INFO", "REV-NOHISTORY", rel, 0, "no revision-history section parsed")


# ===================================================================== main

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=None)
    ap.add_argument("--json", default=None)
    ap.add_argument("--fail-on-errors", action="store_true")
    ap.add_argument("--quiet-pass", action="store_true")
    args = ap.parse_args()

    root = Path(args.root) if args.root else Path.cwd()
    if not (root / "DECISIONS.md").exists():
        for cand in (root / "kotoralike-spec",):
            if (cand / "DECISIONS.md").exists():
                root = cand
                break
    if not (root / "DECISIONS.md").exists():
        print(f"error: no DECISIONS.md under {root} (pass --root PATH to the spec repo)")
        return 2

    C = Corpus(root)
    for fn in (check_file_references, check_chapter_numbering, check_placeholders,
               check_decisions, check_bible_vs_json, check_fb_citations,
               check_figures, check_cadence, check_round_alignment,
               check_events, check_watch_grammar, check_hooks,
               check_cutscene_vocab, check_seeds, check_out_of_combat_randomness,
               check_stream_purposes, check_save_fixture, check_id_namespaces,
               check_wireframe, check_cross_refs, check_readme_revs,
               check_rev1_leftovers):
        try:
            fn(C)
        except Exception as e:  # a checker bug must be loud, never silent
            F.add("ERROR", "CHECKER-CRASH", fn.__name__, 0, f"{type(e).__name__}: {e}")

    print(F.report(root, show_pass=not args.quiet_pass))
    if args.json:
        Path(args.json).write_text(json.dumps(
            [{"severity": s, "code": c, "file": r, "line": l, "msg": m}
             for s, c, r, l, m in F.items], indent=1), encoding="utf-8")
    return 1 if (args.fail_on_errors and F.count("ERROR")) else 0


if __name__ == "__main__":
    sys.exit(main())
