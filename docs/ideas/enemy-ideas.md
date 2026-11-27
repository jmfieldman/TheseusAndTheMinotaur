---
title: Enemy & tool ideas (unimplemented)
tags: [ideas, enemies]
status: brainstorm
---

# Enemy & tool ideas (unimplemented)

Source: [[ideas-pdf]]. No codebase implements any of these yet.

> **Tension with current rules.** The [[sdl-prototype]] design docs require
> exactly **one Minotaur per level and no other enemies**. The Minotaur is
> also **immortal and never incapacitated**. Adding enemies means revisiting
> that rule. Track it in [[open-questions]].

## Enemy candidates

| Enemy | Sketch | Design questions |
|-------|--------|------------------|
| Spitting snake (in a vase) | Spits venom at Theseus if he stays in its line of sight for more than one turn | Stationary hazard, similar to [[medusa-wall]] but on a timer. Does it need its own turn phase? |
| Cyclops | Asleep until Theseus enters its line of sight, then moves (Minotaur-style?) | Adds a second chaser with a dormant state. What movement rule? |
| Harpies | Fly over walls | Ignores walls, so it needs a very different movement rule to stay fair |
| Centaur, Basilisk, Manticore, Spiders | Names only | Basilisk could be a moving Medusa |

### Solver cost

Each extra mobile enemy adds 8 bits (x, y) to the dynamic state (see
[[state-encoding]]), multiplying the state space by up to 256. A 64-bit state
still fits several enemies, but the generator's search time grows quickly.

## Tool / item ideas

| Tool | Effect |
|------|--------|
| Whip | Swing over a chasm using a log above it. The log may crumble after use. |
| Icarus boots | Theseus doesn't trigger [[spike-trap|spike traps]] |
| Keys | Open a [[locking-gate]] (the "locked gates, key somewhere" idea) |

Collected items become extra dynamic-state bits. They also raise
**multiple-exit** and **optional pickup** questions; see
[[progression-and-overworld]].

Related: [[feature-catalog]] · [[open-questions]]
