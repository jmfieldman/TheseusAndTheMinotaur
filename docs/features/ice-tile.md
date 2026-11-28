---
title: Ice tile
tags: [feature]
implemented: [sdl]
status: rules agreed and implemented 2026-11-27
---

# Ice tile

Slippery floor. PDF: "you keep slipping each turn until you hit a wall".
Part of the [[feature-catalog]].

## SDL behavior

- `on_pre_move` returns SLIDE when Theseus moves **onto** ice. He keeps
  stepping in the same direction while on ice and the move is allowed,
  stopping **on the first non-ice tile** or against a blocker.
- The whole slide is **one Theseus move**. Collision and hazards are checked
  at every tile slid over, so sliding into active spikes kills.
- A feature at the landing tile fires normally. Medusa is not re-checked
  mid-slide.
- The Minotaur, conveyors and platforms don't slide.

Note: the PDF wording "each turn" suggests sliding one tile per turn, which
would be a stateful variant (momentum in the state). SDL chose the
instantaneous slide. Stateless, so no solver cost.

Animation: hop onto the first ice tile, slide linearly at 0.06 s per tile,
bump-bounce if stopped by a wall.


## Rules for the Swift engine (agreed with the user 2026-11-27)

1. Works like the SDL version: moving onto ice slides Theseus until the
   first non-ice tile or a blocker, as one move. The Minotaur walks
   normally.
2. **Sliding into the Minotaur kills Theseus.**
3. **Sliding onto raised spikes kills Theseus**, as in SDL and in line with
   the revised [[spike-trap]] rule.

## Implementation (2026-11-27)

- **Model:** `TileFeatures.ice`.
- **Rules:** stepping onto ice slides Theseus on (moves of kind `.slide`)
  until plain floor, a wall, a chasm or a box; sliding into the Minotaur or
  onto raised spikes kills; gates crossed lock. Medusa is checked once,
  before the move. Belts and carriers don't start slides.
- **Generator:** within `featureLimits.ice`.
- **Editor:** Ice tool; a pale blue tile with glints.

Related: [[conveyor]]
