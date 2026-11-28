---
title: Conveyor
tags: [feature]
implemented: [sdl]
status: rules agreed 2026-11-27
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

Related: [[ice-tile]] · [[teleporter]]
