# rules.gd — the public read-only math surface (Ch2 §4; D-72's odds read)
# Wraps the pure RulesMath (src/sim — the autoload is the public side; the HUD
# REQUESTS odds here, it never computes them). The odds read is exhaustive over
# the 216 3d6 sums — no sampling, no RNG: pure combinatorics.
extends Node

const RulesMath = preload("res://src/sim/rules_math.gd")

func stat_mod(v: int) -> int:
    return RulesMath.stat_mod(v)

func best_of(stats: Dictionary, pair: Array) -> int:
    return RulesMath.best_of(stats, pair)

func check(attack_best: int, defense_best: int, roll_sum: int, mods: int) -> Dictionary:
    return RulesMath.check(attack_best, defense_best, roll_sum, mods)

func ladder_damage(base: int, tier: int) -> int:
    return RulesMath.ladder_damage(base, tier)

func max_vp(level: int, physical: int) -> int:
    return RulesMath.max_vp(level, physical)

func odds(margin_offset: int) -> Dictionary:
    # D-72 / Ch2 §4.4 pre-commit odds: margin_offset K = (best attack − 10)
    # + mods − defense best. For each of the 216 equiprobable 3d6 sums s,
    # margin = s + K; tier by the FB-CBT-13 ladder. Returns the four tier
    # probabilities as exact fractions of 216 (floats).
    var counts := {"FAIL": 0, "SUCCESS": 0, "SUCCESS_PLUS": 0, "CRITICAL": 0}
    for a in range(1, 7):
        for b in range(1, 7):
            for c in range(1, 7):
                var m: int = a + b + c + margin_offset
                if m < 0:
                    counts["FAIL"] += 1
                elif m <= 2:
                    counts["SUCCESS"] += 1
                elif m <= 5:
                    counts["SUCCESS_PLUS"] += 1
                else:
                    counts["CRITICAL"] += 1
    var out := {}
    for k in counts:
        out[k] = float(counts[k]) / 216.0
    return out

func odds_for(attack_best: int, defense_best: int, mods: int) -> Dictionary:
    # The caller-facing form: pass the assembled numbers, get the read.
    return odds((attack_best - 10) + mods - defense_best)
