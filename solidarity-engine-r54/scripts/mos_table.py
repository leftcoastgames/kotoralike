#!/usr/bin/env python3
"""mos_table.py — the spec's self-claimed math, computed (feel bible §0 contract;
Ch2 §4/§5 cite this file). R21 re-derivation: the r20 export's scripts/ tree was
empty. Enumerates 3d6 over all 216 rolls; prints the cumulative table, equal-stat
invariance, initiative odds, point-buy exemplars + cost ladder, VP/XP tables.
Exit 0 with all assertions passing = the spec's math checks out exactly."""
from itertools import product
from fractions import Fraction

def d6_all():
    return product(range(1, 7), repeat=3)

# ---- cumulative 3d6 table ----------------------------------------------------
counts = {}
for roll in d6_all():
    counts[sum(roll)] = counts.get(sum(roll), 0) + 1

cum = {}
run = Fraction(0)
for s in range(18, 2, -1):
    run += counts.get(s, 0)
    cum[s] = run / 216

print("== 3d6 cumulative (sum >= s) ==")
for s in range(3, 19):
    pct = float(cum[s]) * 100
    print(f"  sum >= {s:2d}: {pct:6.1f} %")

# Spec's §4.5 reference row (Ch2 §4.5): 100 99.5 98.1 95.4 90.7 83.8 74.1 62.5
# 50.0 37.5 25.9 16.2 9.3 4.6 1.9 0.5 — rounded to 1dp.
SPEC_ROW = [100.0, 99.5, 98.1, 95.4, 90.7, 83.8, 74.1, 62.5,
            50.0, 37.5, 25.9, 16.2, 9.3, 4.6, 1.9, 0.5]
ours = [round(float(cum[s]) * 100, 1) for s in range(3, 19)]
assert ours == SPEC_ROW, f"cumulative row mismatch: {ours}"
print("  matches Ch2 §4.5's reference row exactly (16 cells, 1dp)")

# ---- equal-stat invariance (Ch2 §4.1, AC-2.16) --------------------------------
# attack stat S vs defense stat S: margin = 3d6 + (S-10) - S = 3d6 - 10
# hit (margin>=0) = sum>=10; +1 tier (margin>=3) = sum>=13; crit (margin>=6) = sum>=16
def p_ge(s):
    return float(cum[s])

eq = (p_ge(10), p_ge(13), p_ge(16))
print(f"\n== equal-stat invariance: hit/+1/crit = {eq[0]*100:.1f}/{eq[1]*100:.1f}/{eq[2]*100:.4f} %")
assert abs(eq[0] - 0.625) < 1e-9 and abs(eq[1] - 0.259259) < 1e-3 and abs(eq[2] - 0.046296) < 1e-3
assert round(eq[0]*100, 1) == 62.5 and round(eq[1]*100, 1) == 25.9 and round(eq[2]*100, 1) == 4.6
print("  matches the spec's 62.5 / 25.9 / 4.6 exactly")

# ---- initiative odds (Ch2 §3) -------------------------------------------------
# Initiative = 3d6 + (best of Interpersonal/Musical) − 10, once per combat.
# Ch2 §3's claim, computed over all 216×216 pairs: best-stat 14 (+4) acts
# before best-stat 10 (+0) 79.4% of the time, with 6.1% of pairs TIED (ID
# tiebreak); 14 vs 12 (+2) narrows to 63.7% / 8.4% ties. So the pair is
# (P(A strictly first), P(tie)) — that is what the spec claims and what we check.
def init_scores(bonus):
    d = {}
    for roll in d6_all():
        v = sum(roll) + bonus
        d[v] = d.get(v, 0) + 1
    return d

def first_and_tie(a_bonus, b_bonus):
    """(P(A > B), P(A == B)) over 216x216 pairs."""
    A, B = init_scores(a_bonus), init_scores(b_bonus)
    gt = Fraction(0)
    tie = Fraction(0)
    for av, ac in A.items():
        for bv, bc in B.items():
            pair_count = Fraction(ac * bc, 216 * 216)
            if av > bv:
                gt += pair_count
            elif av == bv:
                tie += pair_count
    return float(gt), float(tie)

for (a_bonus, b_bonus), spec_pair in [((4, 0), (79.4, 6.1)), ((4, 2), (63.7, 8.4))]:
    a, t = first_and_tie(a_bonus, b_bonus)
    print(f"\n== initiative +{a_bonus} vs +{b_bonus}: first {a*100:.1f}% / tie {t*100:.1f}%  (spec: {spec_pair[0]}/{spec_pair[1]})")
    assert abs(a * 100 - spec_pair[0]) < 0.15 and abs(t * 100 - spec_pair[1]) < 0.15, (a, t, spec_pair)

# ---- point-buy (Ch3 §3, FB-PROG-06) --------------------------------------------
# base 8 each, budget 30, cap 18; cost ladder: 9-14 → 1/pt, 15-16 → 2/pt, 17-18 → 3/pt.
def cost_of(buying_value):   # cost of the point that RAISES you TO buying_value
    if buying_value <= 14:
        return 1
    if buying_value <= 16:
        return 2
    return 3

def build_cost(stats):
    total = 0
    for v in stats:
        total += sum(cost_of(x) for x in range(9, v + 1))
    return total

def total_cost(values):
    return build_cost(values)

# Spec exemplars (Ch3 §3's own table): the Spike / the Pair / the Generalist,
# each spending exactly 30. Costs: Spike 10+6+4+2 = 22? No — computed below.
EXEMPLARS = {
    "spike_88":     [18, 14, 12, 10, 10, 8, 8, 8],
    "pair_90":      [16, 16, 14, 12, 8, 8, 8, 8],
    "generalist_94": [14, 14, 14, 14, 14, 8, 8, 8],
}
print("\n== point-buy exemplars (budget 30) ==")
for name, stats in EXEMPLARS.items():
    c = total_cost(stats)
    s = sum(stats)
    print(f"  {name}: total {s}, cost {c}")
    assert c == 30, (name, c, s)
    assert s in (88, 90, 94), (name, s)
print("  all three spend exactly 30; totals 88/90/94 (Ch3 §3's own arrays)")

# cost ladder for a single stat from base 8 (Ch3 §3 / AC-3.1: 14→6, 15→8,
# 16→10, 17→13, 18→16)
ladder = {v: sum(cost_of(x) for x in range(9, v + 1)) for v in range(8, 19)}
LADDER_SPEC = {14: 6, 15: 8, 16: 10, 17: 13, 18: 16}
print(f"\n== single-stat cost ladder from base 8: " +
      " ".join(f"{v}→{ladder[v]}" for v in sorted(LADDER_SPEC)))
for v, expect in LADDER_SPEC.items():
    assert ladder[v] == expect, (v, ladder[v], expect)
print("  matches AC-3.1's ladder exactly (6/8/10/13/16)")

# ---- VP / XP (Ch3 §2, FB-CBT-21, FB-PROG-01) -----------------------------------
print("\n== VP (20 + 5*(L-1) + 2*Physical) ==")
# The corpus's own VP anchors: the mook/level-1 baseline P10 → 40, the
# Generalist exemplar P14 → 48, the Pair P16 → 52, the Spike P18 → 56;
# L2 P10 → 45 (growth pacing, Ch3 §3).
for L, phys, spec in [(1, 10, 40), (1, 14, 48), (1, 16, 52), (1, 18, 56), (2, 10, 45)]:
    vp = 20 + 5 * (L - 1) + 2 * phys
    print(f"  L{L} P{phys} → {vp}")
    assert vp == spec
print("  baseline 40 and the exemplar VP values check out (48/52/56 on the Generalist/Pair/Spike Physical)")

print("\n== XP thresholds (level*1000; cumulative L*(L-1)*500) ==")
cum20 = sum(l * 1000 for l in range(1, 20))   # thresholds for levels 1..19
print(f"  level-20 cumulative XP: {cum20}")
assert cum20 == 190000 and 20 * 19 // 2 * 1000 == 190000
print("  190,000 exact (L×(L−1)×500 at L=20 — matches Ch3 §2/AC-3.2)")

print("\nALL MATH CHECKS PASS — the spec's self-claimed numbers are exact.")
