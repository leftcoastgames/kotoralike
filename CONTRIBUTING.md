# Contributing to kotoralike

The fleet contributor guide lives in the standards repo and applies here
unchanged:
[standards/templates/CONTRIBUTING.md](https://github.com/leftcoastgames/standards/blob/main/templates/CONTRIBUTING.md).

Short version: kotoralike sits in **archive mode** (`mode: archive`,
class: game) — read-only plus housekeeping; content changes need the
human's go. Ride a feature branch, use conventional commits, no
secrets.

Repo specifics:

- **The canon**: the numbered design sections under `docs/`
  (`10-game-design/` … `90-reference/`) plus `Home.md` — plain
  markdown, kebab-case dirs.
- **The engine**: `solidarity-engine-r54/` is vendored, third-party-to-
  this-repo code — never edited here; its licensing is documented in
  `LICENSE.ASSETS`.
- **The gate**: no build, no tests — the leak scan and the conformance
  check (CI).