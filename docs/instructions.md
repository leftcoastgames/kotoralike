# instructions.md — Agent Rules for kotoralike

**mode: archive**

class: game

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

Archived game repo: no build, no tests. The gate is the leak scan and
the conformance check (CI), plus `git fsck`-level hygiene. Nothing else
applies.

## Repo-specific laws

- Archive lane: read-only + housekeeping. Content changes need a human go.
- `solidarity-engine-r54/` is the vendored engine — its licensing is
  documented in `LICENSE.ASSETS`; it is never edited from this repo.