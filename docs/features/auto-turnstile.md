---
title: Auto-turnstile (rotating platform)
tags: [feature]
implemented: [sdl]
status: rules agreed and implemented 2026-11-27
---

# Auto-turnstile

A 2×2 block of tiles around a **junction** (shared corner) that **rotates 90°
every environment phase**, carrying walls, actors and other features. The
closest implementation of the PDF's "moving tiles / moving walls". Part of
the [[feature-catalog]].

## SDL behavior

- Junction `(jc, jr)` = the vertex shared by NW `(jc-1,jr)`, NE `(jc,jr)`,
  SE `(jc,jr-1)`, SW `(jc-1,jr-1)`. `direction`: `cw` / `ccw`.
- Each env phase, **all four walls of each of the 4 tiles** (including the
  outer perimeter edges) are rotated onto the destination tile.
- Actors on those tiles are carried (no `on_enter`/`on_leave` hooks fire),
  and **other features on those tiles move too**.
- No collision check inside the rotation itself. The env-phase checks catch
  the outcome.

## Visuals

`SDL/design/13-auto-turnstile-animations.md`: a raised 12-sided metal
diamond-plate platform, a rotation direction marker, **gears below the floor**
spinning at different ratios, actors following an **arc**, 0.25 s with a
small overshoot-and-settle.

State cost: the rotation (2 bits), but carried features complicate state
encoding because positions become dynamic.


## Rules for the Swift engine (agreed with the user 2026-11-27)

1. Rotates 90° every environment phase (after Theseus moves, before the
   Minotaur), on the shared clockwork phase (see [[moving-platform]]).
2. **Carries actors only.** Other features are never placed on turnstile
   tiles.
3. Moving walls (another clockwork idea) are not planned for now.

## Implementation (2026-11-27)

- **Model:** `Mechanisms.rotors` (`Rotor(pivot, clockwise)`); the block's
  walls at the start are the level's walls on its 12 edges.
- **Rules:** turns every turn on the shared clockwork phase (environment
  step 2), carrying actors (`.carried`); the block must sit off the board edge.
- **Generator:** designer-placed only.
- **Editor:** Auto-turnstile tool (click a corner: clockwise, anticlockwise,
  off); a dashed disc with a direction arrow.

Related: [[manual-turnstile]] · [[moving-platform]]
