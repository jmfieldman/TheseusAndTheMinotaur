---
title: Spike trap
tags: [feature]
implemented: [adventure2025, sdl, swift-engine]
status: implemented 2026-11-27 (engine, solver, generator, editor)
---

# Spike trap

A floor tile with retractable spikes. **Reactive**: Theseus arms it by
stepping on it, and it fires after he leaves. Part of the [[feature-catalog]].
Ideas PDF: "activates one turn after you step on it, spikes stay up X turns".

## Decided rules (2026-11-27)

These are the rules the Swift engine implements, close to Adventure2025's.

1. **Trigger:** when Theseus **leaves** a spike tile, or **waits** on it, the
   spikes rise in that turn's environment phase, before the Minotaur moves.
   The Minotaur never triggers spikes.
2. **Duration:** up for exactly one turn; they drop in the next turn's
   environment phase. So at most one spike is ever up: the tile Theseus
   just left.
3. **Raised spikes block the Minotaur** like a wall. In practice that's the
   Minotaur reply right after Theseus steps off.
4. **Walking onto raised spikes kills Theseus** (revised 2026-11-27, a
   humorous death in the game). It was a free no-op before. In effect,
   stepping straight back onto the spike he just left is fatal. *Not yet
   implemented in the engine.*
5. **Waiting on a spike tile kills Theseus**: the spikes rise under him. The board warns while he stands on one.
6. **Solver state:** "which neighbor of Theseus has raised spikes, if any",
   so at most 5× the walls-only states.
7. **Interest:** a weight for Minotaur steps blocked or diverted by spikes
   (default 4).
8. **Generator:** the designer places spikes; the generator evolves walls
   around them. (Later, when the generator places features itself, it
   never stacks two features on one tile; see [[feature-catalog]].)
9. **Editor:** a spike tool; raised spikes and the armed warning are drawn
   on the play board.
10. **Placement:** spikes can't be on the entrance or exit tile.

## Behavior by implementation

| | Adventure2025 | SDL code | SDL design |
|---|---|---|---|
| Trigger | Theseus **started the turn** on it (left or waited) | Theseus **enters**, arming it (`arm_turn`) | Theseus leaves or waits |
| Fires | same turn's env update | **next** turn's env phase | same turn's env phase |
| Duration up | exactly one turn cycle | `up_turns` (default 1) env phases | one full turn |
| Wait on it | dies | dies (fires next env phase) | dies |
| Theseus enters raised spikes | **illegal move** | allowed, **dies** | dies |
| Blocks Minotaur when up | yes, in effect only during the Minotaur phase right after Theseus steps off | yes | yes |
| Minotaur arms it | no | no | no |
| Config | start bit in the state | `initial_active`, `up_turns` | `initial_active` |

## Why it's interesting

Its tactical use is as a **temporary wall against the Minotaur**: step off,
and the spikes rise in his path for exactly his two steps. Adventure2025's
solver gives "Minotaur blocked by spikes" the largest interest bonus (+6).

## Visuals (SDL)

A recessed panel with 5 holes in a quincunx pattern. Spikes extend over 0.25 s
with a color change. Idle vibration before firing. Spike-impale death:
voxels thrown upward, some left stuck on the spikes, reversible on undo
(in progress when the SDL prototype stopped).

Related: [[crumbling-floor]] · [[rule-variants]]
