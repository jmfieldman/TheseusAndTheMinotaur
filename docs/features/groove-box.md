---
title: Groove box
tags: [feature]
implemented: [levelgen-2020 (free sokoban), adventure2025, sdl]
---

# Groove box

A heavy box that slides only along a **fixed straight track** (groove). The
Ideas PDF marks sokoban as ✅ "only if we consider boxes in a fixed groove
like some Zelda puzzles": the groove keeps the state small. Part of the
[[feature-catalog]].

## Rules (consensus)

- Theseus pushes by moving into the box **along the groove axis**. The box
  moves one tile and Theseus steps into the vacated tile, using his turn.
- Pushing off-axis is blocked (a free move). The box can't leave the track or
  go through walls.
- **Blocks the Minotaur**, which can't push. Also blocks Theseus except by
  pushing.

## Differences

| | LevelGen 2020 | Adventure2025 | SDL |
|---|---|---|---|
| Track | none (free sokoban, ≤ 8 boxes) | maximal run of ≥ 2 flagged tiles, one box per run | explicit `groove` list (≤ 32), `initial_pos` |
| Push onto the Minotaur | illegal | illegal | **allowed (bug)** |
| Push into another box | illegal | not checked (crossing grooves undefined) | illegal |
| State | 8 × position bytes | offset, ⌈log₂ len⌉ bits | position |

## Future ideas (PDF)

Boxes as weights on [[pressure-plate|pressure plates]]; boxes **filling holes**
(pits). Neither is implemented.

## Visuals (SDL)

Groove tracks are recessed trenches. A failed push plays a "bump"
animation. The box and Theseus move together over 0.15 s.

Related: [[pressure-plate]] · [[rule-variants]]
