---
title: Moving platform
tags: [feature]
implemented: [sdl]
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

Related: [[auto-turnstile]] · [[crumbling-floor]]
