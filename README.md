# kotoralike

The kotoralike design vault (`docs/` — game design, tutorial, story,
setting, characters, factions, locations, technology, reference) plus
`solidarity-engine-r54/` — the Godot 4.7 engine built to run it (its own
README, gates, and phase reports live inside).

![The kotoralike design vault and its Godot proof engine](docs/assets/hero.png)

[![Documentation Status](https://readthedocs.org/projects/kotoralike/badge/?version=latest)](https://kotoralike.readthedocs.io/en/latest/)

Status: experimental · the design vault and its Godot proof engine

Speculative lane: the vault holds the canon; the engine is the playable
proof. If the project graduates to active development, it moves lanes and
the engine gets a proper repo of its own.

## Layout

- `docs/` — the numbered design sections (plain markdown:
  `10-game-design/` … `90-reference/`)
- `solidarity-engine-r54/` — the engine (Godot 4.7.2; `play.sh` launches it;
  its `ci/` and `tools/` hold its own gates)

## Credits

The kotoralike design vault and the solidarity engine are
Corey Dunaway's (corey@dunaway.io). The fleet conventions live in the
[standards repo](https://github.com/leftcoastgames/standards).

## License

- **Engine & tooling code**: GPL-3.0-or-later — see [`LICENSE`](LICENSE)
- **Design vault & creative content**: CC-BY-SA-4.0 — see
  [`LICENSE.ASSETS`](LICENSE.ASSETS)
