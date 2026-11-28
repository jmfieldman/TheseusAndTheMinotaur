---
title: Groove box
tags: [feature]
implemented: [levelgen-2020 (free sokoban), adventure2025, sdl]
status: rules agreed and implemented 2026-11-27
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


## Rules for the Swift engine (agreed with the user 2026-11-27)

1. Theseus pushes along the groove; the box moves one tile and he steps
   into the vacated tile, using his turn. Off-axis pushes are blocked.
2. **A box can't be pushed into another box or into the Minotaur** (a
   blocked, free move). This fixes the SDL gap.
3. **Grooves never cross.**
4. The box **blocks the Minotaur** and **blocks Medusa's gaze**
   ([[medusa-wall]]).
5. **A box holds a [[weight-plate]] down.** A [[toggle-plate]] can't be
   placed in a groove.

## Implementation (2026-11-27)

- **Model:** `Mechanisms.grooves` (`Groove(start, direction, length, box)`).
- **Rules:** the box offset is in `mech`; pushes along the groove move it
  one tile and Theseus steps in (`.push`); off-axis, off the end, into the
  Minotaur or a wall is a blocked (free) move. The box blocks both actors and
  Medusa's gaze, and holds weight plates down.
- **Generator:** designer-placed only.
- **Editor:** Groove box tool (two clicks lay a groove; click a groove tile to
  move the box, the box to remove it); a trench and a crate.

Related: [[pressure-plate]] · [[rule-variants]]
