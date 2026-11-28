---
title: Crumbling floor (weak floor / trip tile)
tags: [feature]
implemented: [levelgen-2020, adventure2025, sdl]
status: rules agreed and implemented 2026-11-27
aliases: [weak floor, trip tile, weak support]
---

# Crumbling floor

A tile you can cross **once**: it collapses into a pit after Theseus leaves.
Ideas PDF ("weak support"): "crumbles when you leave it (or the Minotaur
leaves it) — could make enemy walk on it to purposefully crumble". Part of
the [[feature-catalog]].

## Behavior by implementation

| | LevelGen 2020 "trip tile" | Adventure2025 "weak floor" | SDL code | SDL design |
|---|---|---|---|---|
| Collapses when | Theseus leaves | Theseus leaves **or waits** | Theseus leaves (**immediately**, not in the env phase) | any actor leaves |
| Wait on it | — | **dies** | **safe** (not implemented) | dies |
| Duration | N turns, then restored; ≥ 0x6F = permanent | permanent | permanent | permanent |
| Collapsed tile | impassable for both | unenterable for both | `impassable`, so Theseus is **blocked**, not killed | deadly pit |
| Minotaur collapses it | no | no | no | yes (design) |

The PDF's "lure the Minotaur onto it" idea is only in the design, never in
code.

**Timed variant** (LevelGen trip tile): the tile reopens after N turns. That
adds an interesting timing dimension at the cost of a counter in the state.


## Rules for the Swift engine (agreed with the user 2026-11-27)

1. **Only Theseus crumbles it.** It becomes a [[pit]] **the moment he
   leaves it**, so the Minotaur can't follow across it that turn.
2. **Waiting on it kills Theseus**: he falls into the chasm (a funny fall
   animation). Like waiting on spikes.
3. **The Minotaur walks on it freely** while it is still floor; he never
   breaks it.
4. Budget: at most 6 per level ([[mechanic-ratings]]).

## Implementation (2026-11-27)

- **Model:** `TileFeatures.crumbling`; one bit of `GameState.mech` each.
- **Rules:** collapses the moment Theseus leaves (event `crumbled`), so the
  Minotaur can't follow; staying put (a wait, or pushing a turnstile) drops
  him in: `GameStatus.fell`. The Minotaur walks on it freely.
- **Generator:** within `featureLimits.crumbling` (default 0).
- **Editor:** Crumbling tool; a cracked sandy tile, a hole once collapsed.

Related: [[spike-trap]] · [[moving-platform]] · [[rule-variants]]
