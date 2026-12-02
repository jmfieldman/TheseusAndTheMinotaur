---
title: Progression & overworld
tags: [design, progression]
sources: [SDL/design/04-overworld.md, SDL/design/03-level-design.md, SDL/design/05-ui-ux.md, theseus.pdf]
---

# Progression & overworld

> **Superseded 2026-12-01** by [[the-climb]]: the overworld is one scrolling climb of every level with blended zones and a single unlock window.

> **Current direction (2026-11-27):** a seamless zoom between the live level and a grid map of level snapshots. See [[zoom-overworld]]. The SDL diorama-map design below is kept for reference.

How the player moves between levels. Three models exist:

| Model | Where | Summary |
|---|---|---|
| **Endless numbered levels** | [[theseustv]] (shipped) | Levels come from a generator and are picked by number or difficulty. See that page. |
| **Biome overworld graph** | [[sdl-prototype]] design (not built) | Per-biome diorama maps in the style of Super Mario World / Baba Is You, with star gates and secret levels |
| **Multiple exits pick the route** | [[ideas-pdf]] idea | The exits you reach decide which overworld paths open |

## SDL overworld design (most detailed)

- Each [[biomes|biome]] has a **static diorama map** that fits on one screen.
  **Level nodes are low-detail mini-dioramas of the real puzzles.**
- Navigation is a **graph**: each node has at most one exit per cardinal
  direction, so pressing a direction follows that path. Paths can wind as
  much as the art needs.
- Node types: **level**, **transition** (to another biome), **star gate**,
  **secret**.
- Rule: from an *unsolved* level you can only retreat to *solved* neighbors.
  Solving unlocks forward movement.
- Graphs can branch and merge; secrets branch off the main path.
- Transitions zoom the orthographic camera from the overworld into the
  puzzle, crossfading the mini-diorama into the full one. Puzzle-to-puzzle
  auto-progression zooms out, pans, and zooms back in.
- Data lived in `overworld.yml`, `overworld_scenery.yml` and
  `scenery_library.yml`; see `SDL/design/09-content-pipeline.md` §7.

### Stars

| Stars | Requirement |
|---|---|
| 0 | not completed |
| 1 | completed |
| 2 | completed in the **optimal** turn count (from the [[level-generation-and-solving|solver]]) |

- Stars are per-biome (they count toward that biome's star gates) and global
  (some secrets use the total).
- Gates should be tuned so that solving most levels is enough to progress.
  Getting optimal on every level is for completionists.
- Secret reveal triggers: a biome star threshold, a global star threshold, or
  an optimal solve of a specific level.

### Tutorial

New games start on the **Ship of Theseus** tutorial biome (at most 3 levels,
4×4 or 5×5): (1) movement to the exit with the Minotaur walled off,
(2) how the Minotaur moves, (3) the Wait action. After that, the player walks
down the gangplank to Crete (Stone Labyrinth).

## Save system (SDL design)

> **Decided 2026-11-28:** three iCloud-synced slots per campaign. See [[game-structure#Save data]].

- 3 save slots, autosave. Settings live in a separate global file.
- YAML on desktop. On Apple platforms, consider `Codable` + iCloud key-value
  or CloudKit. See [[apple-native-port]].

## Open questions

- Endless generated levels (theseustv) or a curated, authored campaign (SDL)?
  Or both, e.g. a campaign plus a "daily/infinite" mode?
- Optional pickups and multiple exits, from the [[ideas-pdf]].

Tracked in [[open-questions]].

Related: [[game-structure]] · [[biomes]] · [[ui-and-input]] · [[visual-style]]
