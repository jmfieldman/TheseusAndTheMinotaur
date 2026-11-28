---
title: Teleporter (portals)
tags: [feature]
implemented: [sdl]
status: rules agreed and implemented 2026-11-27
---

# Teleporter

Paired tiles: entering one moves you to the other. The PDF suggested
**wall portals** ("I think walls makes more sense"); SDL implemented **tile
pairs**. Part of the [[feature-catalog]].

## SDL behavior

- `on_enter` for **both actors**: move to the tile sharing the same `pair_id`.
  No chaining (re-entrancy guard). Other features at the destination still
  fire (e.g. a spike gets armed).
- If the Minotaur steps onto a teleporter that Theseus is standing on, it
  doesn't teleport: the capture wins.
- No destination occupancy check. Teleporting onto the other actor is a
  collision (Theseus dies).
- Also triggered by conveyor pushes and by either Minotaur step.

## Design note

Because the Minotaur teleports too, his "greedy" approach can jump across
the map. That's powerful and also confusing. The view must show teleports
clearly (SDL: shrink and fade out, grow and fade in).


## Rules for the Swift engine (agreed with the user 2026-11-27)

1. Works like the SDL version: **both actors teleport** on entry to the
   paired tile, with no chaining.
2. **If a teleport lands an actor on the other actor, Theseus dies.**

## Implementation (2026-11-27)

- **Model:** `TileFeatures.teleporter` plus `FeatureGrid.teleporters`
  (`TeleporterPair`, stored as `"teleport": {x, y}` on each tile).
- **Rules:** arriving by any means (step, slide, belt) moves either actor to
  the partner (`.teleport`); no chaining; landing on the other actor kills
  Theseus. The Minotaur's second step starts from the partner.
- **Generator:** within `featureLimits.teleporters` (pairs).
- **Editor:** Teleporter tool (click two tiles); purple rings, numbered by pair.

Related: [[conveyor]]
