---
title: Crumbling floor (weak floor / trip tile)
tags: [feature]
implemented: [levelgen-2020, adventure2025, sdl]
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

Related: [[spike-trap]] · [[moving-platform]] · [[rule-variants]]
