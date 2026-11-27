---
title: Manual turnstile
tags: [feature]
implemented: [sdl]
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

Related: [[auto-turnstile]]
