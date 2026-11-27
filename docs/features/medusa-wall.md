---
title: Medusa wall (gorgon)
tags: [feature]
implemented: [levelgen-2020 (gorgon), sdl]
aliases: [gorgon]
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

Related: [[ice-tile]] · [[rule-variants]]
