---
title: Core rules
tags: [game, rules, canonical]
---

# Core rules

The base game, as it holds across every implementation. Where versions
disagree, see [[rule-variants]]. Turn ordering for features is in
[[turn-resolution]].

## Board

- A rectangular grid of **W × H tiles**, each side typically 4–16. Most
  levels are around 8×8, and **16 is the hard maximum** (coordinates fit in
  4 bits; see [[state-encoding]]).
- **Walls lie on edges between tiles**, not on tiles. The outer boundary is
  walled.
- One **exit**. Theseus wins by escaping through it.
- Optional **impassable tiles** (water, lava, columns), which behave like a
  tile walled on all sides ([[sdl-prototype]] only).

## Actors

| | Theseus | Minotaur |
|---|---|---|
| Controlled by | player | deterministic AI ([[minotaur-ai]]) |
| Steps per turn | 1 (or wait) | **up to 2** |
| Can die | yes | **never**; also immune to every hazard |
| Look | small blue cube | larger red cube with white horns |

Exactly one of each per level. Other enemies are only ideas so far
([[enemy-ideas]]).

## A turn

1. **Theseus** moves one tile N/S/E/W, or **waits**.
   - Moving into a wall is a no-op and **does not use up the turn**.
   - Moving onto the Minotaur's tile is legal, and Theseus dies.
2. **Environment** features update (expanded game only; see [[turn-resolution]]).
3. **Minotaur** takes two steps. Each step uses the greedy
   **horizontal-first** rule ([[minotaur-ai]]). If he lands on Theseus,
   Theseus dies, and step 2 doesn't happen.

## Winning & losing

- **Win (decided 2026-11-27):** Theseus **steps out through the exit door**
  on the board's edge. To do that he must first stand on the interior
  **exit tile** next to the door and survive the Minotaur's reply, then walk
  out on a later turn. Once he's outside, the turn ends immediately: the
  Minotaur can't follow and gets no reply. See [[#Entrance and exit]].
  - This is the same as the older "deferred win" (theseustv checked the win
    after the Minotaur's reply; SDL used a pending flag plus a forced hop),
    but it now reads naturally: you win by *leaving*, not by standing on a
    special tile.
- **Lose:** the Minotaur and Theseus share a tile, or (expanded game) a
  hazard kills Theseus.
- **Undo** reverts a whole turn (Theseus, environment and both Minotaur
  steps) and works even after death. **Reset** returns to turn 0.

## Scoring

- **Move count**: waits count, blocked moves don't.
- **Stars**: 1 for completing, 2 for completing in the **optimal** move
  count, which the [[level-generation-and-solving|solver]] computes.

## Core strategy (why the game is interesting)

- The Minotaur is twice as fast, so Theseus can't outrun him in the open.
- He is **greedy and dumb**: he never moves away from Theseus and never
  routes around walls. Theseus wins by **trapping him behind walls**. While
  he's stuck he can't move until Theseus moves somewhere that gives him a
  closing move.
- **Horizontal priority** is exploitable: moving vertically can drag the
  Minotaur sideways into a pocket.
- **Wait** is a tool: it lets the Minotaur take two steps so he goes deeper
  into a trap.
- A good level makes the Minotaur **move on most turns** of the optimal
  solution. Levels where you just walk around a stuck Minotaur are boring;
  the theseustv generator rejects them (see
  [[level-generation-and-solving#Difficulty metrics]]).

## Entrance and exit

Decided 2026-11-27, extending the [[sdl-prototype]] door design.

- **Both are doors in the boundary wall.** Theseus's **start tile is always
  an edge tile** (inside the entrance door), and the **exit tile is always
  an edge tile** (inside the exit door). **The exit is never in the middle
  of the board.**
- **Level start:** the Minotaur drops in, Theseus walks in from outside
  through the entrance, and the door locks behind him. This is cosmetic;
  turn 0 begins with Theseus on the start tile.
- **Exit:** the exit door leads to a tile outside the grid. Only Theseus
  can cross that edge; for the Minotaur it's a wall. Stepping through ends
  the level immediately, and the door closes behind him.
- Walking in and out through the edges is what lets the game **pan from
  one level to the next** across the biome map ([[zoom-overworld#Tier 3: level]]).

Decided details (2026-11-27):

- **Stepping out counts as a move.** It's a real player action, so every
  optimal count includes it.
- **Doors may be on any edge, including the bottom** (revised; the earlier
  "no bottom doors" decision was reversed the same day).
- **The level designer chooses the entrance and exit.** They may be on the
  same side. The generator never moves them.
- **No legacy level import.** New mechanics mean new levels, so theseustv
  levels won't be converted.

### Generator impact

- Theseus's start is **fixed at the entrance tile**, and both doors are
  chosen by the designer. The generator searches over soft walls and
  (unless pinned) the Minotaur's start.
- Solver win states: "Theseus on the exit tile after surviving the
  Minotaur's reply". The optimal move count = turns to reach that + 1 (the step out).

Related: [[minotaur-ai]] · [[turn-resolution]] · [[rule-variants]] · [[glossary]]
