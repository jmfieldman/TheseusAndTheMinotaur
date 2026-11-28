---
title: Toggle plate
tags: [feature, mechanic]
status: rules agreed and implemented 2026-11-27
---

# Toggle plate

A floor plate that **sets** linked walls when pressed, and they stay set
after the actor steps off. It's the latching cousin of the [[weight-plate]]
and the Swift engine's version of the SDL [[pressure-plate]]. Part of the
[[feature-catalog]].

## Rules (agreed with the user 2026-11-27)

1. **Plates come alone or in pairs.** Each plate drives its linked edges in
   **one direction only**. A pair is colour-coded so the player can tell
   which plate raises and which lowers.
2. **Pressing a plate again does nothing**: it is already the last one
   pressed. A **lone plate is one-touch**: after it's pressed it never does
   anything else.
3. **Both Theseus and the Minotaur press plates.**
4. **Links are edges only** for now (no bridges or tiles).
5. A plate may **raise some edges and lower others**. Level design will
   usually have one plate lower everything and its partner raise everything.
6. **One controller per edge.** An edge linked to a toggle plate can't also
   be linked to a weight plate.
7. **No toggle plate inside a groove** ([[groove-box]]), so boxes never
   press toggle plates.
8. The editor must draw toggle plates **distinctly** from weight plates
   (different tool, different look).
9. **A group is one plate or a pair, never more**, and both plates of a
   pair control the **same set of edges**, each choosing raise or lower for
   every edge.
10. **State:** per group, *which plate was pressed last* (none, A or B): at
    most 2 bits per pair, 1 bit for a lone plate. The level starts with every
    edge at its drawn (rest) state.
11. **Pressed on any arrival**: a step by either actor (the Minotaur's first
    step included), or being carried there by a conveyor, teleporter or
    moving floor. Like weight plates, the edges change before the next
    movement.

## Implementation (2026-11-27)

- **Model:** `TileFeatures.toggle` plus `FeatureGrid.togglePlates`
  (`TogglePlate(tile, group, role)`) and `Mechanisms.toggleLinks`
  (`ToggleLink(group, edge, wallWhenA)`; B sets the opposite).
- **Rules:** 2 bits per group (rest / A / B pressed last); pressed on any
  arrival by either actor; walls change before the next movement.
- **Generator:** designer-placed only; their edges are off-limits to it.
- **Editor:** Toggle plate tool; round plates with ▼ (A) and ▲ (B) in a group
  tint, linked edges in the same tint with square caps.

Related: [[weight-plate]] · [[pressure-plate]] · [[mechanic-ratings]]
