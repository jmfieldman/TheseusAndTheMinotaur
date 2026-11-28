---
title: Manual turnstile
tags: [feature]
implemented: [sdl]
status: rules agreed and implemented 2026-11-27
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
2. **Theseus walks through behind the wall he pushes** (revised
   2026-11-28). He moves himself one tile in the direction he pushed, into
   the quarter the wall swept; the turnstile doesn't carry him. Example: in
   the SE quarter, pushing north on the east wall turns it anticlockwise
   and he steps up into NE. The floor never moves (that is the
   [[auto-turnstile]]), and no other actor moves. (Briefly decided
   2026-11-27 as "walls only, Theseus stays".)
3. **A push is blocked if a sweeping wall would have to push the
   Minotaur.** Each wall sweeps the quarter tile it rotates through. If the
   Minotaur stands in one, the push is a blocked, free move.
4. **The Minotaur can't push it.**

A wall sweeping into the tile he is leaving doesn't block the push: he
walks out ahead of it, like the wing behind you in a revolving door.

## Implementation (2026-11-27)

- **Model:** `Mechanisms.turnstiles` (`Turnstile(pivot: Junction, arms)`).
- **Rules:** the arm mask is in `mech`; a push into an arm turns all arms
  90° (SDL's push table) and Theseus steps into the tile ahead (a `.step`
  move plus a `turnstileTurned` event), then lands as from any step (ice,
  teleporter, plates, raised spikes); the tile he left crumbles if it is
  crumbling floor. Blocked if a sweeping arm would push the Minotaur or a
  box, or the tile ahead is a chasm. Medusa checks his sight line through
  the opened doorway (`MechanicsRules.swift`, `turnstilePush`).
- **Generator:** designer-placed only.
- **Editor:** Turnstile tool (click a grid corner, then the edges around it
  for arms); brass arms on a pivot post.

Related: [[auto-turnstile]]
