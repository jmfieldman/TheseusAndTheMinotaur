---
title: Solver scaling & how to generate more complex levels
tags: [levels, solver, generator, benchmark]
status: measured 2026-11-27
sources: [research/solver-reachability/main.m, ~/Development/TheseusAdventure2025/Level/Sources/Level/private/LevelSolver.m]
---

# Solver scaling

**Question:** Is the Adventure2025 packed-integer solver near the best
possible for generation time, or can it support much more complex levels?

**Answer:** it's far from the best case. The solver spends almost all its
time and memory on **states that can never occur**. Exploring only
**reachable** states gives the same answers 10–100× faster with about 1/100
of the memory, and solves levels the current design can't handle at all.
Real combinatorial growth still exists for some features (weak floors), and
that is the true limit.

## Why the current design is wasteful

`LevelSolver.m` allocates and fully processes **one node for every integer
in `[0, 2^stateBits)`**: 168 B per node plus about 160 B of temporary data
(theseus-adventure-2025 measurements).

The encoding gives every feature its own free bits. Most combinations of
those bits can't happen in play:

- **Spikes** are up only if Theseus *started the previous turn* on that tile.
  So at most one spike is ever up, and it's the tile next to Theseus. With
  8 spikes the encoding has 2⁸ = 256 spike combinations per (T, M) position,
  but only about 1–2 are reachable.
- Feature bits are also enumerated for start states that **no real level
  could begin with**: spikes already up, floors already collapsed.
- Out-of-range encodings (coordinates ≥ size, groove offsets ≥ length) are
  allocated and then marked Dead.

## Benchmark

Harness: `research/solver-reachability/`. It runs a forward exploration from
every (T, M) start with features in their initial state, stores the states in
a hash table, then runs a retrograde BFS on that subgraph using compact
`uint32` reverse edges. The transition functions are the same Adventure2025
ones, so it computes the same hardest-start optimal length, and the results
matched the existing solver in every case where both ran. Measured on Apple
Silicon at -O2, 16×16 boards with random walls.

| Features | State bits | Encoded states | **Reachable** | Existing solver | Reachable-only (all starts) | Single start |
|---|---|---|---|---|---|---|
| 4 spikes | 20 | 1.0 M | 66 K (6.3%) | 0.92 s, ~350 MB | **0.10 s**, ~6 MB | — |
| 6 spikes | 22 | 4.2 M | 68 K (1.6%) | 3.8 s, ~1.4 GB | **0.11 s** | — |
| 8 spikes | 24 | 16.8 M | 68 K (0.41%) | 17.7 s, ~5.5 GB | **0.12 s**, ~6 MB | 1.5 K states, 2 ms |
| 16 spikes | 32 | 4.3 G | 71 K (0.002%) | impossible (~1.4 TB) | **0.20 s** | — |
| 4 spikes + 6 weak | 26 | 67 M | 482 K (0.7%) | ~22 GB | **0.78 s**, ~41 MB | 7 K states, 9 ms |
| 4 spikes + 4 weak + 3 grooves | 30 | 1.1 G | 492 K (0.05%) | impossible | **0.92 s** | — |
| 12 weak floors | 28 | 268 M | **18.7 M (7%)** | ~88 GB | 34 s, ~1.6 GB | 183 K states, 0.26 s |
| 6 spikes + 8 weak + 3 grooves | 36 | 69 G | **47.8 M** | impossible (~22 TB) | 115 s, ~4 GB | 10 K states, 19 ms |

## What it shows

1. **Spikes are free** once only reachable states are counted: 16 spikes
   cost about the same as 4.
2. **Weak floors are the real exponential.** The set of collapsed tiles is
   monotonic and depends on the path taken, so many subsets really are
   reachable (12 floors gives 18.7 M states). No solver avoids that; this is
   the true complexity of the level.
3. **Solving one start is tiny.** Even the 36-bit level touches only about
   10 K states from its actual start. Search from all 65 K starts is what
   costs time, and that's only needed to *choose* the start.
4. Exploration cost is now about **2.4 µs per state**, dominated by
   Objective-C message dispatch and per-call loops over all features (for
   example, the dead check scans every feature). A flat C/Swift
   implementation with precomputed per-tile tables should be several times
   faster. That's an estimate; it hasn't been measured.

## Recommendations

In priority order:

1. **Solve the reachable graph, not the encoding space.** Forward-explore
   from the real start states into an open-addressing hash table
   (`UInt64` state → `UInt32` index), store forward edges as `UInt32`, build
   a reverse CSR, and run a retrograde BFS. This keeps every feature of the
   current solver (all-starts optimal counts, best move, interest scoring)
   and lets the state encoding stay simple (one bit field per feature).
2. **Two-tier evaluation in the generator.**
   - *Inner loop:* forward BFS from **one candidate start**. It takes
     milliseconds, so thousands of mutants per second are possible.
   - *Occasionally:* run the all-starts solve to pick the hardest or most
     interesting start for a promising layout.
3. **Make transitions cheap.** Pure value-type Swift (or C) with no message
   sends. Precompute per tile: wall mask, feature index, and the bit offset
   for "unenterable" checks. Track only the features that can be dead or
   unenterable instead of scanning all of them. Memoize the Minotaur's
   2-step result for walls-only regions.
4. **Bound the truly exponential features per level.** Weak floors (and any
   feature with monotonic or accumulating state) should have a budget, say
   ≤ 8 per level, or be confined to regions. Feature "stateful-ness" is a
   level-design cost: spikes, ice, teleporters and Medusa are cheap;
   weak floors, boxes and timers are expensive.
5. **Improve the search over levels, not just the solver.** The current
   generator is greedy hill-climbing on walls only, with 20 children per
   generation. With fast evaluation it can use **simulated annealing** or a
   population with restarts. It can also **mutate features** (add, move or
   remove spikes, floors and grooves), not only walls. Reject cheaply
   first: unsolvable, too short, Minotaur idle too often (theseustv's
   transit ratio).
6. Minor fixes found while doing this: Wait legality is undefined behavior
   (`isTileInDirection` has no return for Wait); use 64-bit shifts.

## What's not the bottleneck

- BFS itself: under 1.5% of the time in every run.
- Memory layout of the dense array: the waste is in what gets enumerated,
  not how it's stored.

Related: [[level-generation-and-solving]] · [[state-encoding]] · [[theseus-adventure-2025]] · [[feature-catalog]]
