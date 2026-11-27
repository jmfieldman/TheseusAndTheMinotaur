---
title: TheseusAdventure2025
tags: [codebase]
repo: ~/Development/TheseusAdventure2025
era: Jan 2025 (code), Mar 2026 (docs, groove boxes, interest scoring)
status: library + editor prototype; no game client
---

# TheseusAdventure2025

An **Objective-C level library** (SPM package `Level/`) plus an **iPad UIKit
level editor** (`LevelEditor/`) and design docs (`design/00–06`). It tried
packing the full game state into **one `int64_t`** so a solver can
enumerate every state, the "few fixed bits" idea from [[ideas-pdf]]. Full
survey: [[theseus-adventure-2025-deep-dive]].

## What's there

| Area | Status |
|---|---|
| `int64_t` state: `[features │ MinoY │ MinoX │ ThesY │ ThesX]`, 2–4 bits per coordinate depending on grid size | ✅ (see [[state-encoding]]) |
| Static geometry: 256-entry tile-flag array (walls N/S/W/E, Exit, Hole, GrooveH/V, Spikes, WeakFloor) | ✅ |
| Features: [[spike-trap]], [[crumbling-floor]] ("weak floor"), [[groove-box]] | ✅ |
| Other 8 designed features | ❌ docs only |
| Doors, impassable tiles | ❌ (exit is an in-grid tile the Minotaur can stand on) |
| Full-state-space **backward BFS solver** with min turns, best move and "interest" score | ✅ (no dead-state propagation) |
| Editor: 2 boards, paint walls and features, Take Best Step, Reset to Most Interesting, Mutate Level (20-child hill climb) | ✅ partial |
| Editor: place actors or exit, resize, manual play, save/load, undo | ❌ |
| Serialization (the design's JSON) | ❌ none |
| Tests | ❌ empty template |

## Key ideas worth keeping

- **Environment folded into the Theseus move.** `stateAfterMovingTheseus`
  moves Theseus, then lets every feature update its own disjoint bit field,
  so feature order can't matter. The Minotaur **never triggers** features.
  See [[turn-resolution]].
- **Spikes block the Minotaur** only during the Minotaur phase of the turn
  Theseus stepped off them. That is the tactical payoff, and the solver
  scores it +6 "interest".
- **Interest scoring** as a difficulty and novelty heuristic: wait 2, box
  push 4, step on weak floor 3, Minotaur moved +1, Minotaur blocked by spikes
  +6. On ties the minimum interest is kept, a pessimistic estimate of the
  route a player would actually take. See [[level-generation-and-solving]].
- **Mutate Level**: hill-climbing on walls only, maximizing interest.

## Measured solver cost

Measured on Apple Silicon at -O2, about 330 B per state at peak:

| Board | Features | States | Time |
|---|---|---|---|
| 8×8 | 4 spikes | 65 K | ~50 ms |
| 16×16 | 4 spikes | 1 M | 0.86 s |
| 16×16 | 8 spikes | 16.7 M | 18.7 s, ~5.5 GB |

Every 1-bit feature **doubles** time and memory. Full-space enumeration
does not scale to feature-rich 16×16 levels; see
[[level-generation-and-solving#Scaling]].

## Bugs and risks

- `isTileInDirection` has **no return for Wait**, so whether Wait is legal is
  undefined behavior (it changed with optimization level).
- 32-bit `1 << n` shifts break at 31 or more bits.
- `isEqual:` is overridden without `-hash`.
- The editor reuses a stale state across feature edits. Feature bit offsets
  depend on tile order, so this scrambles feature state.
- One-way walls are possible because walls are stored per side.
- The design docs (written 2026-03-26) are **already stale**: bit order,
  groove status, solver phases, editor modes.

Related: [[codebases-overview]] · [[feature-catalog]] · [[theseus-adventure-2025-deep-dive]]
