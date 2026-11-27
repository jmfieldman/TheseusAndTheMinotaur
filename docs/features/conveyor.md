---
title: Conveyor
tags: [feature]
implemented: [sdl]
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

Related: [[ice-tile]] · [[teleporter]]
