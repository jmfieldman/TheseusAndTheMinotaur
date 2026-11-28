---
title: Conveyor
tags: [feature]
implemented: [sdl]
status: rules agreed and implemented 2026-11-27
---

# Conveyor

A belt tile that pushes **any actor standing on it** one tile in its
`direction` during the environment phase. Part of the [[feature-catalog]].
The PDF lists it ("similar to moving floors") without a ✅.

## SDL behavior

- Env phase: Theseus first, then the Minotaur. If the actor is on this
  conveyor and wasn't conveyed yet this turn and the move is allowed, the
  actor moves one step via `grid_move_entity`, so **hooks fire**: it can arm
  spikes, use teleporters, lock gates, etc.
- Each actor is pushed at most once per env phase.
- **Bug:** that guard uses file-static globals that undo doesn't snapshot.
- A blocked conveyor does nothing. Being pushed into the other actor is a
  collision.

Visuals: a raised (0.10) platform with a scrolling belt shader, rails,
rollers and hazard-striped sides.

Not assigned to a biome yet ([[biomes]]).


## Rules for the Swift engine (agreed with the user 2026-11-27)

1. Works like the SDL version: in the environment phase it pushes each
   actor standing on it one tile in its direction, at most once per turn;
   tile features at the landing tile fire.
2. **If a push brings the two actors together, Theseus dies.**

## Implementation (2026-11-27)

- **Model:** `TileFeatures.conveyor` plus `FeatureGrid.conveyors`
  (`ConveyorBelt(tile, direction)`, stored as `"conveyor": "east"` on the tile).
- **Rules:** environment step 4: Theseus, then the Minotaur, one tile each
  (moves of kind `.conveyor`); walls, chasms and boxes block; pushed onto
  the other actor, Theseus dies; onto raised spikes, Theseus dies and the
  Minotaur isn't pushed. Arrival effects (teleporter, toggle plate) fire.
- **Generator:** within `featureLimits.conveyors`, with a random direction.
- **Editor:** Conveyor tool (click to place, again to turn); a dark belt
  with yellow chevrons.

Related: [[ice-tile]] · [[teleporter]]
