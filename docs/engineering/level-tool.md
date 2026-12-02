---
title: Level tool (theseus-level)
tags: [engineering, tools, levels, generator]
status: built 2026-11-28
---

# Level tool: `theseus-level`

A command-line tool for creating, inspecting, solving, editing and
generating level files. It exists so an agent (Claude) can design and
curate levels in bulk by running commands and reading their text output,
without driving the editor's interface. People can use it too. Decided
2026-11-28 ([[open-questions#Decided]]), over an MCP server or
command-line flags on the Catalyst editor: a plain executable is the
simplest thing an agent can drive, and it needs no UIKit.

Every command reads and writes the **same JSON files, in the same
folders**, as the level editor ([[#Level folders]]), so whatever the tool
makes opens in the editor for playing and hand-tuning.

## Running it

```
bin/theseus-level help
bin/theseus-level help edit
```

`bin/theseus-level` builds the tool (`swift build -c release`,
incremental: about 1 s when nothing changed, about 20 s from clean) and
runs it. The level folder is `--levels DIR`, else `$THESEUS_LEVELS`, else
the repo's `Levels/` (found by walking up from the current directory).

Coordinates: `x,y` with x to the right and y up, from 0 (as in the level
files). An edge is `x,y,side` with side `n e s w`: `2,3,n` is the north
wall of tile 2,3. Moves are `n e s w`, and `.` waits.

| Command | Does |
|---|---|
| `list [FOLDER] [--json]` | Every level with its stored summary, grouped by folder |
| `show LEVEL [--key] [--route]` | ASCII board and a legend of what the glyphs can't show (plate links, Medusa faces, teleporter pairs, mechanisms). `--route` replays the optimal route turn by turn; `--key` explains the glyphs |
| `solve LEVEL… \| --all \| --folder F [--save] [--json] [--config FILE]` | Solves and reports: move count, interest, decisions, traps, Minotaur activity, doomed states, unused elements, the route, the best Minotaur starts. `--save` stores the summary in the file (as the editor's Save does) |
| `play LEVEL MOVES [--minotaur x,y]` | Replays moves through the rules engine, one line per turn (both actors' paths and events), then says whether the position is still winnable and the best next move |
| `new ID [--size WxH] [--folder F] [--entrance x,y,s] [--exit x,y,s] [--minotaur x,y] [--name TEXT]` | An empty level, saved and solved |
| `edit LEVEL OPERATION… [--dry-run] [--show]` | Applies operations in order, validates, re-solves and saves. Refuses to save an invalid result |
| `move LEVEL FOLDER` | Moves a level and its `.voxels` board (`.` is the top level) |
| `generate BASE [--config FILE] [--set k=v]… [--seed N] [--runs K] [--keep N] [--save-to FOLDER] [--prefix P] [--timeout S] [--show] [--json]` | Runs the generator from a base level K times (seeds N, N+1, …), pools the distinct results, ranks them by fitness and prints a table. `--save-to` writes the best as new levels (`<prefix>-01`, …) with their summary and generation info |
| `config [--config FILE] [--set k=v]…` | Prints the generator configuration: the defaults plus overrides. Its keys are what `--set` and `--config` accept |

`edit` operations: `wall`, `lock`, `clear-walls`, `spike`, `plate`, `pit`,
`crumbling`, `ice`, `clear`, `conveyor`, `teleport`, `link` (plate→wall),
`medusa`, `gate`, `tile-lock`, `minotaur`, `pin`, `entrance`, `exit`,
`resize`, `name`, `notes` (`help edit` gives the arguments). Toggle
plates, grooves, turnstiles, auto-turnstiles and moving floors are edited
in the JSON directly; then `solve LEVEL --save` refreshes the summary.

Configuration overrides are checked: an unknown key (a typo) is an error,
not silently ignored. Examples:

```
bin/theseus-level generate base-8x8 --set generations=200 \
    --set featureLimits.spikes.max=2 --runs 10 --keep 12 \
    --save-to drafts/spikes-1 --timeout 600
bin/theseus-level edit drafts/spikes-1/base-8x8-g-03.json wall 2,3,n off spike 5,5 on
bin/theseus-level play base-8x8-g-03 ennn.wss
```

## Climb maps

`theseus-level maps CAMPAIGN [--zone ID]... [--force] [--preview DIR]`
builds the climb's map segments, one per zone (`<zone>/map/`), that are
missing or stale; `--force` rebuilds all of them, `--preview` writes a
top-down PNG of the whole climb (`<slug>-climb.png`, segments stacked as
the game shows them). `make maps` runs it for every campaign. A zone's
segment depends on its own levels and on the zone below (its transition
band), so changing a zone's levels rebuilds that zone and the one above.
See [[the-climb#Data]]. `make maps` then bakes the climb's browsing
images (`make climb-images`, a Mac Catalyst test, since it renders with
RealityKit): [[the-climb#Images at browsing zoom]].

## Level folders

Decided 2026-11-28: `Levels/` may hold subfolders (by biome or any other
grouping), up to 4 deep. **Level ids stay unique across the whole tree**;
the folder is only where the file lives. Each level's `.voxels` board sits
beside its JSON. Folder names are letters, digits, spaces, dashes and
underscores. Hidden folders are skipped.

- One scanner, `LevelDirectory` (`Modules/Engine/LevelModel/LevelModel/LevelDirectory.swift`),
  is shared by the editor's library, `make voxels`, the game's level
  loading and this tool, so they agree on the layout.
- The editor's sidebar shows top-level levels first, then each folder as a
  collapsible section (open/closed state is remembered). The folder button
  beside the title creates a folder; a level's context menu has **Move To**;
  a folder header's context menu has **New Level Here**. New and Duplicate
  save into the current level's folder.
  (`LibrarySidebar.swift`, `LevelLibraryManager.folders`, `move`,
  `createFolder`, `save(_:inFolder:)`.)

## Code

- `Modules/Engine/LevelTool/`: the `LevelTool` engine module (pure Swift,
  tested by `make test`): `LevelTool.swift` (commands), `Arguments.swift`,
  `LevelStore.swift` (finding and writing files), `Analysis.swift` (the
  solve report), `BoardText.swift` (ASCII), `Editing.swift`,
  `Generation.swift` (configuration merging, multi-run generation),
  `Playback.swift`.
- `Tools/LevelTool/`: a separate SwiftPM package with the thin
  `theseus-level` executable, depending on `Modules` by path. This is why
  the module package also declares `.macOS(.v26)` (Makefile `package`
  target): the engine modules build for plain macOS; the UI modules are
  never built for it.
- `bin/theseus-level`: build-then-run wrapper.

## Curating levels: next step

The tool measures levels; deciding which are *good* needs criteria the
user sets: a difficulty curve, how each mechanic is introduced, what counts
as a cheap trick. Those should be written down (a `level-design-criteria`
page, not yet written) before generating levels in bulk, so picks can be
checked against them. The measures available are in [[decision-interest]]
and the `SolverSummary` fields.

Related: [[editor-generator-plan]] · [[decision-interest]] · [[feature-locks-and-limits]]
