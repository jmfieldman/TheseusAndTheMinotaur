---
title: Moving platform
tags: [feature]
implemented: [sdl]
status: rules agreed and implemented 2026-11-27
---

# Moving platform

A floating tile that moves along a path over pits (chasm or lava), one step
per environment phase. PDF: "tiles move in a pattern each step you take —
once you're on one you can wait and the tile moves with you". Part of the
[[feature-catalog]].

## SDL behavior

- `path` (≤ 32 tiles, all of them also listed as `impassable`), `mode`
  `pingpong` / `loop`, `initial_index`.
- Env phase: the current tile becomes impassable again, the index advances,
  the new tile becomes passable, and riders are carried (no hooks fire).
- The Minotaur is blocked from gaps. **Theseus is also just blocked** from
  gaps (the design says death).
- **Bug:** the start tile stays impassable until the first env phase.

State cost: path index plus direction bit.


## Rules for the Swift engine (agreed with the user 2026-11-27)

Called **moving floor tiles** by the user.

1. A floor tile travels a set path over [[pit|pits]], **one tile per
   environment phase**. The path is a **loop** (e.g. around a 2×2 hole) or
   **reversible** (back and forth, e.g. along a 1×4 chasm).
2. **It acts like normal floor** that carries whoever stands on it. Either
   actor can step on, wait to ride, or step off at any time.
3. **Stepping off** works like any move: allowed unless a wall stands
   between the two tiles. **No actor can move into an empty chasm tile**
   (blocked, like any [[pit]]).
4. **Several moving floors per level** are allowed as long as no two are
   ever on the same tile at the same time; they may share a path, e.g. two
   tiles circling a 2×2 hole opposite each other. Validation checks the
   whole cycle, and also rejects two floors swapping tiles in one step.
5. **Clockwork timing (recommended, agreed):** all clockwork elements
   (platforms, [[auto-turnstile|auto-turnstiles]]) run in the environment
   phase, after Theseus moves and before the Minotaur. They share one global
   phase counter (turn count mod the lcm of their periods), so the solver
   adds one phase value, not state per element.

## Implementation (2026-11-27)

- **Model:** `Mechanisms.movingFloors` (`MovingFloor(path, loops, start)`);
  path tiles are pits.
- **Rules:** one shared clockwork phase (lcm of every period, at most 240);
  environment step 3 carries riders (`.carried`); stepping onto a path tile
  without a floor is blocked. Validation rejects floors that would meet or
  swap.
- **Generator:** designer-placed only.
- **Editor:** Moving floor tool (lay the path tile by tile; click the first
  tile to close a loop; click a path tile to add a second floor there); a
  wooden platform over a dotted path.

Related: [[auto-turnstile]] · [[crumbling-floor]]
