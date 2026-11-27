---
title: Spike trap
tags: [feature]
implemented: [adventure2025, sdl]
---

# Spike trap

A floor tile with retractable spikes. **Reactive**: Theseus arms it by
stepping on it, and it fires after he leaves. Part of the [[feature-catalog]].
Ideas PDF: "activates one turn after you step on it, spikes stay up X turns".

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
