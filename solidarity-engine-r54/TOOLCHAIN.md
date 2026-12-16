# Toolchain lock (Phase 0 — R21; r22 re-baseline)

| Component | Pin | Notes |
|---|---|---|
| Godot | **4.7.2 stable** (2026-08-18) | `config/features=("4.7")`; vendored 2026-11-24 at `/home/z/my-project/tools/bin/Godot_v4.7.2-stable_linux.x86_64` (sha256 `8d106cbe6144c2dc7e881d61d2429c1a8a76e6b22ef48bd5e48dcf934953f71e`, reports `4.7.2.stable.official.ed1daf0bf`); import + smoke + ci_gate verified green on it |
| Dialogue Manager | **v4.2.0** (2026-10-30, targets Godot 4.6+) — r22 pin, verified 2026-11-24 | **Vendored per D-03 rev 2 (user ruling 2026-11-24): the hand-rolled dialogue runtime was a placeholder; the addon is the backend (Phase D port).** MIT. The v4 syntax rules verified in Ch5 §3 (conditions `- Text [if … /]`, mutations `$> …`, `{{…}}` interpolation) |
| LimboAI | **1.8.x** (GDExtension "4.6 or higher"; module builds 4.7) — r22 pin, verified 2026-11-24 | **Vendored per D-03 rev 2.** MIT-style (logo/demo art CC BY 4.0 — not shipped). `BTPlayer.update_mode = MANUAL` is spec law (Ch4 §5, F-23); LimboHSM for game states |
| Phantom Camera | **v0.12** (2026-11-17) — r22 pin, verified 2026-11-24 | **Vendored per D-03 rev 2: the hand-rolled camera rig is a placeholder; PC drives the Ch11 priority stack (Phase D port).** MIT |
| gloot | kickoff-pinned (4.4+ floor, spike on 4.7) | fallback: Ch7 plain item records (the schema is already gloot-free) |
| gdUnit4 | **v7.0.0 vendored** (r22 correction: the r20 "v6.2.3" figure was research-time) | running green on 4.7.2 (suite 319/319 at r44); the smoke test is vanilla GDScript |
| TTS | `DisplayServer.tts` (built-in, desktop) | the D-29/D-130 floor, zero external deps |
| Python tooling | 3.x stdlib only | scripts/mos_table.py, scripts/gen_feel_constants.py, tools/decisions_index.py; the corpus's scripts/spec_check.py runs as the ci_gate's SPEC_ROOT lane (E-133) |

Addon vendoring discipline (D-03 rev 2): each addon vendors at its pinned tag
with a recorded sha256, like the Godot binary; no forks; upgrades are
dependency bumps the bridges absorb (Ch5 §3 / Ch4 §5 / Ch11 own the seams).

## The one command
`ci/run-local.sh` — import, smoke, feel byte-equality, the spec's math, the
decisions index. Target ≤ 10 min; Phase 0's subset runs in seconds.
