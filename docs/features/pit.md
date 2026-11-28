---
title: Pit
tags: [feature, mechanic]
aliases: [impassable tile, chasm]
status: rules agreed and implemented 2026-11-27
---

# Pit

An empty tile: a chasm cut into the floor. Part of the [[feature-catalog]].

## Rules (agreed with the user 2026-11-27)

1. **Walking into a pit is blocked, like a wall** (a free no-op for
   Theseus; a blocked step for the Minotaur, who never walks into pits).
2. **Pits come from the level editor**, or appear when a
   [[crumbling-floor]] collapses. The generator doesn't create pits on its
   own.
3. [[moving-platform|Moving floor tiles]] travel over pits; a platform
   tile is ordinary floor while it is there.

The only way into a pit is to be standing on a crumbling floor when it
gives way (waiting on it). Note that "blocked tiles become biome scenery"
([[voxel-art-study]]) covers tiles nobody can reach; a pit sits inside the
playable maze.

## Implementation (2026-11-27)

- **Model:** `TileFeatures.pit`. Moving-floor paths are pit tiles too.
- **Rules:** `CompiledLevel.isChasm` (a pit with no floor over it, or a
  collapsed crumbling floor) blocks Theseus (a free no-op) and the Minotaur.
- **Generator:** never places pits (the user's rule 2); it keeps the level's own.
- **Editor:** Pit tool; drawn as a dark hole.

Related: [[crumbling-floor]] · [[moving-platform]] · [[rule-variants]]
