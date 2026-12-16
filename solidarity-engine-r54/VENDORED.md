# VENDORED.md — the third-party addon record (D-03 rev 2)

The engine vendors its three runtime addons (D-03 rev 2, r22 user ruling:
the hand-rolled runtime/rig/BT were placeholders). Fetched 2026-11-24 from
the upstream GitHub releases, checksums recorded, licenses in-tree. The
plugin versions match the pins in `specs/00-research-and-references.md`
and `TOOLCHAIN.md`. **The ports landed (r41/r42):** Dialogue Manager
compiles and walks the conversations, LimboAI drives the companion
policies, and Phantom Camera renders the D-98 camera stack. `project.godot`
carries no `[editor_plugins]` enablement — none is needed: the GDScript
addons ride the bridges' preloads and LimboAI loads through its
GDExtension.

| Addon | Version | License | Upstream | sha256 of the fetched zip |
| --- | --- | --- | --- | --- |
| Dialogue Manager | v4.2.0 | MIT (Nathan Hoad and contributors) | github.com/nathanhoad/godot_dialogue_manager (release archive) | de456557a3d231f124c9b387a571e55ce2f8b390c8ae31a7b2681236874aa85a |
| LimboAI | v1.8.1 | MIT (Serhii Snitsaruk and contributors; logo/demo art CC BY 4.0 — not shipped) | github.com/limbonaut/limboai (gdextension-4.6 asset) | 0910411f8dbc0da8920f6c8bbbb6397c347cd9f2f193942468a702dfb11d5f0e |
| Phantom Camera | v0.12 | MIT (Marcus Skov) | github.com/ramokz/phantom-camera (release archive) | c4f4b0f579f8c9ab0ed60b4745aa39792e06bce142b78fc23553be92351a56c6 |

gdUnit4 was vendored earlier (r30, the CI's own test runner).

## Provenance and integrity

- Dialogue Manager and Phantom Camera vendor from the release **source
  archives** (both addons are pure GDScript — the source tree is the
  artifact; upstream ships no binary asset for either).
- LimboAI vendors from the release's **gdextension-4.6** asset — the
  "Godot 4.6 or higher" build the spec pins (the 1.8.x release also ships
  4.7.2-specific custom-editor builds; the GDExtension form is the
  addon-shaped one D-03 wants).
- **Binaries slimmed (E-159):** LimboAI's zip carries prebuilt libraries
  for every platform (88 MB extracted). The repo keeps the addon tree,
  the `.gdextension`, and the **linux x86_64** editor + template_release
  pair — the CI/dev platform. The other platforms' libraries are
  re-downloadable from the pinned release when the port/export needs
  them (the manifest above records the exact asset and checksum).

## Boot verification (2026-11-24, this sandbox)

- Godot 4.7.2 headless boots and runs the full suite with all three
  addon trees in `game/addons/` (no load errors, no script errors).
- After `--import`, the LimboAI GDExtension **loads live**: `BTPlayer`,
  `LimboHSM`, `Blackboard`, `BehaviorTree` all resolve in `ClassDB` —
  the port pass has a working native runtime to build against.
- CI lane `ci_gate.sh` runs GREEN with the vendored trees present.
