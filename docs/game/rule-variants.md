---
title: Rule variants across implementations
tags: [game, rules, decisions]
---

# Rule variants across implementations

The versions disagree on the edge cases below. Each needs a decision before
the [[apple-native-port]]. The **Suggested** column is a starting proposal,
not a decision; record decisions in [[open-questions#Decided]].

## Core rules

| Question | theseustv (shipped) | Adventure2025 | SDL code | SDL design docs | Suggested |
|---|---|---|---|---|---|
| Can Theseus walk onto the Minotaur? | yes, dies | yes, dies | yes, dies | yes, dies | yes, dies (LevelGen 2020 made it illegal) |
| Blocked move uses the turn? | no | no (no-op turns are dropped) | no | no | no |
| Wait when the Minotaur can't move | **ignored** (not counted) | dropped by the solver as a no-op turn | counts as a turn | counts | **Decided:** any action that leaves the state unchanged is ignored and not counted |
| Win timing | after the Minotaur's 2 steps | after the Minotaur's 2 steps (solver) | deferred flag, forced exit hop next input | same | **Decided:** reach the edge exit tile, survive, then step out through the door ([[core-rules#Entrance and exit]]) |
| Exit as tile vs door | in-grid tile | in-grid tile | door + virtual tile | door | **Decided:** door on the edge; start and exit tiles are always edge tiles |
| Minotaur can stand on the exit tile | yes | yes | yes, but can't leave through it | can't cross the exit edge | yes |
| Undo after win | no | n/a | yes | yes | yes |
| Undo depth | unlimited | n/a | 512 (doc says unlimited) | unlimited | unlimited |
| One-way walls | no (wall bits OR'd from both sides) | **accidentally possible** (only the mover's tile is checked) | no (mirrored) | no | no, unless made a deliberate feature |
| Coordinate origin | bottom-left, row up | bottom-left, y up (editor draws flipped) | bottom-left, row up | same | bottom-left, row up (South = camera side) |

## Feature behaviors

Detailed on each feature page; the conflicts are listed here.

| Feature | Conflict |
|---|---|
| **All rows below** | **Decided 2026-11-27**: see each page's "Rules for the Swift engine" section and [[open-questions#Decided]] |
| [[spike-trap]] | **Decided:** entering raised spikes kills (SDL), waiting kills, Adventure-style timing. Adventure: raise when Theseus *leaves or waits*, down next turn, **Theseus can't enter raised spikes**. SDL: arm on enter, fire the **next** env phase, up for `up_turns`, **Theseus may enter raised spikes and dies**. |
| [[crumbling-floor]] | Design: collapses when any actor leaves; waiting kills. Adventure: Theseus leaving or waiting; waiting kills. SDL code: Theseus leaving, immediately; **waiting is safe**; a pit **blocks** instead of killing. |
| [[manual-turnstile]] | Design: walls rotate, Theseus stays. SDL code: **Theseus is carried** to the rotated tile. Swift (decided 2026-11-28): Theseus walks through behind the pushed wall, one tile in the push direction. |
| [[locking-gate]] | Design: locks after any actor passes. SDL code: locks only when an actor **leaves the gate's cell outward**. |
| [[moving-platform]] | Design: stepping into a gap kills. SDL code: a gap blocks. Start tile bug. |
| [[groove-box]] | Adventure and SDL: no check for pushing onto the Minotaur (SDL) / onto another box (Adventure). |
| [[medusa-wall]] | Design: line of sight blocked by walls. SDL: walls only (impassable tiles and actors don't block). LevelGen "gorgon": Theseus can't move *north* in its line of sight, i.e. a block, not a kill. |

## Principle for resolving

The game's appeal is that it's **fully predictable**. Prefer rules where:

1. Hazards **kill only when the player can clearly see it coming**.
   Otherwise, block.
2. The Minotaur is **never** harmed (agreed everywhere).
3. Features are **deterministic and visible**, with no hidden counters
   unless they're shown on screen.
4. The rule fits a compact hashable state the solver can search
   ([[state-encoding]]).

Related: [[core-rules]] · [[feature-catalog]] · [[open-questions]]
