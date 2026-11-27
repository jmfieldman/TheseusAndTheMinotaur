---
title: Medusa wall (gorgon)
tags: [feature, mechanic]
implemented: [levelgen-2020 (gorgon), sdl, swift-engine]
aliases: [gorgon]
status: rules agreed and implemented 2026-11-27
---

# Medusa wall

A Medusa face on a wall. **Moving toward it while in its line of sight kills
Theseus.** Moving away, moving sideways and waiting are all safe. The
Minotaur is immune. Part of the [[feature-catalog]].

## Variants

| | LevelGen 2020 "gorgon" | SDL code |
|---|---|---|
| Placement | on a tile, forcing a north wall; looks south | `side` (visual), `facing` (line-of-sight direction) |
| Effect | Theseus **can't move north** while in line of sight (a block) | moving opposite `facing` while in line of sight → **killed** before moving (`on_pre_move` KILL) |
| Line of sight | until a wall | from its own cell until a wall or the edge. Impassable tiles and actors **don't** block it |
| When checked | each move | only at the start of Theseus's own move (not during ice slides or when carried) |

Stateless, so it costs nothing in the solver. The PDF's **Basilisk** and
**spitting snake** are line-of-sight variants; see [[enemy-ideas]].

No 3D visual existed yet. The planned petrification death is a grey wave
over Theseus's voxels, reversible on undo.

## Rules for the Swift engine (agreed with the user 2026-11-27)

1. **Placement.** A face hangs on one side of a wall (interior, or the
   outer wall but never a door) and looks straight out from it. A wall may
   carry a face on either side or both. A wall under a face can't be
   removed while the face is there, and a face can't hang on a plate's
   linked edge.
2. **Line of sight.** From the tile in front of the face, straight out
   until a wall. Plate doors count at their live state (an opened door lets
   the gaze through). **The Minotaur's body blocks the gaze**, so Theseus
   can hide behind him.
3. **Petrification.** If Theseus moves *toward* a face while in its line of
   sight, he is turned to stone: a loss (`GameStatus.petrified`), undoable.
   Moving sideways, moving away and waiting are safe. A move into the wall
   itself is just blocked. The Minotaur is immune.
4. **When.** Checked once, at the start of Theseus's move, from where he
   stands (before he moves).
5. **Interest.** A *gaze turn* scores when, on the route, a face takes away
   a move that walls alone would allow. A face that never does is
   *unused* and docked like unused spikes and plates.
6. **Generator.** Places, moves and removes faces on walls within
   `featureLimits.medusas` (default 0…0). A face is locked when its edge
   is locked or the tile it looks into is locked.

**Look:** a stone gorgon medallion on the wall, facing the tile, with a
faint gaze beam on the floor. Petrified Theseus turns grey, cracks and
crumbles like stone (the user's request).

## Implementation (2026-11-27)

- **Model:** `MedusaFace(tile, side)` in `FeatureGrid.medusas`, stored per
  tile in level files (`"medusa": ["east"]`). Validation rejects faces
  without a wall, on a door, or on a plate's linked edge.
- **Rules:** `CompiledLevel.faceMasks`, a precomputed `gazeTargets` table
  for walls at rest, and `petrifyingFace(theseus:direction:minotaur:)`
  (a live scan when plates exist). `GameState.isPetrified` marks the
  terminal state; `GameStatus.petrified` is a loss.
- **Solver:** petrifying moves are fatal edges; a state where a face
  forbids a wall-legal move carries `ChoiceInfo.gazeBit`, scored by
  `InterestWeights.gaze` (default 3). `ElementUsage` counts a face as used
  when it does that on the route; `unusedMedusa` (default 8) docks unused
  faces.
- **Generator:** up to 8 face genes on *mounts* (soft interior walls and
  the outer wall, unlocked tiles, never a door); a face forces its soft
  wall on; faces on a plate's links are dropped; locked faces and their
  walls are fixed.
- **Editor:** Medusa tool (click near a wall inside the tile she should
  watch; placing builds the wall, removing a wall takes faces down), a
  medallion drawn on the wall, a faint gaze band (live on the play board,
  stopping at the Minotaur), "gaze turns" stat, Medusa dials, and the stone
  death: Theseus greys, cracks and crumbles into rubble.

Related: [[ice-tile]] · [[rule-variants]] · [[weight-plate]]
