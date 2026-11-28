---
title: Manual turnstile
tags: [feature]
implemented: [sdl]
status: rules agreed 2026-11-27
---

# Manual turnstile

Walls attached to a post at a junction. Theseus **pushes a wall** and it
rotates 90° around the post. PDF: "walls around a post — you can walk into
the wall and it rotates around the post". Part of the [[feature-catalog]].

## SDL behavior

- `on_push`: Theseus is on one of the 4 junction tiles, there's a wall on his
  push side, and the push direction is one of that tile's two junction-facing
  directions:
  NW: E→CW, S→CCW · NE: S→CW, W→CCW · SE: W→CW, N→CCW · SW: N→CW, E→CCW.
- The walls rotate like the [[auto-turnstile]]'s. **The code then moves
  Theseus to the rotated tile**; the design and README say he stays put.
  The code is authoritative for what was played, but this needs a decision
  ([[rule-variants]]).
- The Minotaur isn't carried and can't trigger it. The push uses the turn.


## Rules for the Swift engine (agreed with the user 2026-11-27)

1. Theseus pushes a turnstile wall (SDL push table above); the walls rotate
   90° around the post and the push uses his turn.
2. **Only the walls move.** The floor stays put and **no actor is ever
   moved**: Theseus stays on his tile (overriding the SDL code, which
   carried him). Floor that moves is the [[auto-turnstile]].
3. **A push is blocked if a sweeping wall would have to push the
   Minotaur.** Each wall sweeps the quarter tile it rotates through. If the
   Minotaur stands in one, the push is a blocked, free move.
4. **The Minotaur can't push it.**

*Proposed, not yet agreed:* Theseus's own tile counts the same way: a push
is blocked if another turnstile wall would sweep through the tile he stands
on.

Related: [[auto-turnstile]]
