---
title: Locking gate
tags: [feature]
implemented: [sdl]
status: rules agreed and implemented 2026-11-27
---

# Locking gate

A doorway on an edge that **locks permanently after it's used**. The SDL also
uses the same visual for the entrance and exit doors. Part of the
[[feature-catalog]].

| | SDL design | SDL code |
|---|---|---|
| Lock trigger | any actor passes through | any actor **leaves the gate's cell through `side`** (entering through it doesn't lock) |
| After locking | a wall | a real wall, mirrored to the neighbor |
| One-way? | `passable_from` | both directions pass before locking |

Ideas PDF: "Locked gates: key is on the level somewhere?" Keys aren't
implemented. They would add one inventory bit per key; see [[enemy-ideas]].

Luring the Minotaur through a gate to seal a route is a nice trick, since
the Minotaur can lock gates in SDL.


## Rules for the Swift engine (agreed with the user 2026-11-27)

1. **Any actor passing through locks it**, the Minotaur included (luring
   him through to seal it is the point).
2. **It locks immediately**, the moment an actor passes, so the
   Minotaur's second step can't come back through it.

## Implementation (2026-11-27)

- **Model:** `Mechanisms.gates` (open interior edges).
- **Rules:** 1 bit each; locks the moment any actor crosses it (a step, a
  slide, a belt, a Minotaur step, or Theseus stepping in behind a pushed box).
- **Generator:** designer-placed only.
- **Editor:** Gate tool; bronze posts, a solid bronze bar once locked.

Related: [[pressure-plate]] · [[core-rules#Entrance and exit]]
