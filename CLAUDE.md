# Theseus and the Minotaur: main hub

This repo is the **main development hub** for *Theseus and the Minotaur*
("Theseus"), a turn-based logic-maze game. Development is moving to an
**Apple-native** implementation (SceneKit or RealityKit; still undecided).

## Research wiki: `docs/`

`docs/` is the project's **research hub**: an Obsidian-style wiki of
markdown pages linked with `[[wikilinks]]`.

- **Start at `docs/index.md`.** Conventions are in `docs/README.md`.
- **Read the relevant pages before designing or coding.** The rules
  (`docs/game/core-rules.md`, `minotaur-ai.md`, `turn-resolution.md`), the
  open decisions (`docs/open-questions.md`) and the cross-implementation
  conflicts (`docs/game/rule-variants.md`) matter most.
- **Add to it.** When you research something new, make a decision, or find a
  behavior worth remembering, write or update a page:
  - Page names are unique across folders (links resolve by file name). Each
    page starts with front matter (`title`, `tags`).
  - Link new pages from a hub (`index.md`, `features/feature-catalog.md`,
    `codebases/codebases-overview.md`) and from related pages.
  - Cite sources with paths and line numbers. Keep fact (what code or docs
    say) separate from proposals.
  - Record decisions in `docs/open-questions.md` under **Decided**, with the
    date.
- Don't copy large chunks of the old repos into the wiki. Summarize and
  point to the source.

## Code: read `docs/engineering/ARCHITECTURE.md` first

The Swift code follows the WeatherShmeather architecture
(`~/Development/WeatherShmeather/docs/engineering/IOS-ARCHITECTURE.md`):
Velocity-generated modules, XcodeGen, `Inject`, and UIKit-hosted SwiftUI
screens. Keep `docs/engineering/ARCHITECTURE.md` current when the
architecture changes.

- Build and test: `make modules` (after adding modules or changing imports),
  `make project`, `make test` (Mac Catalyst), `make bench` (Release).
- **Engine modules (`Modules/Engine/`) must stay pure Swift**: no UIKit, no
  Inject, `Sendable` values. The games import them unchanged. Game rules live
  only in `GameRules`; the solver and generator are built on its primitives.
- **Performance style:** write hot paths close to C: integer states, flat
  tables, unsafe buffers, no existentials or ARC in inner loops.
- **Mechanics are added one at a time**, only after their rules are
  discussed and agreed with the user (`docs/features/mechanic-ratings.md`).
  Every mechanic needs rules tests and must keep the solver's
  reference-solver cross-check passing.

## Repository layout

| Path | What |
|---|---|
| `docs/` | research wiki (above); `docs/engineering/` is the code guide |
| `Modules/` | the Swift package: engine, foundation, managers, UI |
| `Apps/LevelEditor/` | thin app shell for the Mac Catalyst level editor |
| `Levels/` | level JSON files (optionally in subfolders, e.g. by biome), read and written by the editor and `theseus-level` |
| `Campaigns/` | the game's content: one folder per campaign (`campaign.json`, biome folders with `biome.json` and levels); `test/` is the test campaign (see `docs/design/game-structure.md`) |
| `Tools/LevelTool/` | the `theseus-level` command-line level tool (run `bin/theseus-level help`; see `docs/engineering/level-tool.md`) |
| `research/` | throwaway experiments and benchmarks |
| `SDL/` | **Abandoned** C11/SDL3/OpenGL voxel prototype, kept as reference. It has its own `SDL/CLAUDE.md` and design docs in `SDL/design/`. Don't extend it; port from it. Its git history is under the old root paths (moved in `03a872f`). |

## Related repositories (read-only references)

- `~/Development/theseustv`: shipped *Theseus Infinity* (tvOS + iOS,
  SceneKit, Swift 2) and the 2020 `LevelGen` macOS tool. See
  `docs/codebases/theseustv.md`.
- `~/Development/TheseusAdventure2025`: Obj-C `int64` state library,
  solver, and iPad level editor. See
  `docs/codebases/theseus-adventure-2025.md`.
- `~/Downloads/theseus.pdf`: ideas notebook. See `docs/ideas/ideas-pdf.md`.

Don't modify those repos from here unless asked.

## Invariants (all versions agree)

- The Minotaur takes **2 steps** per Theseus turn. Each step: move
  horizontally toward Theseus if not blocked, else vertically, else forfeit.
  No pathfinding.
- The Minotaur is never harmed by anything.
- The win is deferred: Theseus must survive the Minotaur's reply on the turn
  he reaches the exit.
- Grids are at most 16×16.
