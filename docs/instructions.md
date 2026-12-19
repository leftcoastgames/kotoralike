# instructions.md — Agent Rules for kotoralike

**mode: archive**

class: game

gates: tests on, map on, comments on, a11y on, credits on

The universal law lives in `AGENTS.md` (the shared standards file this
repo symlinks): boot order, comment law, the gate, the deploy ritual,
secret law, memory duty, working agreements. This file adds kotoralike's
specifics. The repo sits in the speculative lane: mode `archive` —
read-only plus housekeeping unless the human revives it.

## Canon

- The numbered design sections under `docs/` are the canon —
  `10-game-design/`, `20-tutorial/`, `30-story-and-chapters/`,
  `40-setting/`, `50-characters/`, `60-factions-and-orgs/`,
  `70-locations-and-ships/`, `80-technology/`, `90-reference/` — plus
  `home.md`, the tour. Plain markdown, kebab-case dirs.

## The check verb

The docs gate — the markdown lint and the generated map (the archive
mode keeps everything read-only; the gate verifies, it never writes).
The vendored engine (`solidarity-engine-r54/`) is third-party — the
naming law cannot bind it, so the lint skips it:

    python3 tools/markdown_lint.py --skip solidarity-engine-r54
    python3 tools/docs_map.py --check
    python3 tools/shell_lint.py
    python3 tools/asset_attribution_check.py --generated solidarity-engine-r54

CI (`.github/workflows/ci.yml`) runs the same four steps. `tests` is
the lint (naming, links, structure), `a11y` is its alt-text and
heading rules, `map` is the generated `docs/PROJECT_MAP.md`,
`comments` passes vacuously (the vault itself carries no scripts —
the vendored engine's own conventions govern it), and `credits` is
the attribution check over the game's assets.

## Repo-specific laws

- Archive lane: read-only + housekeeping. Content changes need a human go.
- `solidarity-engine-r54/` is the vendored engine — its licensing is
  documented in `LICENSE.ASSETS`; it is never edited from this repo.