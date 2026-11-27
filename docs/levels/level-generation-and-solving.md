---
title: Level generation & solving
tags: [levels, solver, generator]
---

# Level generation & solving

Every Theseus level needs a solver: to verify it's solvable, to find the
**optimal move count** (for 2-star scoring), and to drive **generation**.
The genre has always relied on generators: Toby Nelson's program produced
most of the classic mazes ([[origins]]).

## Solvers

| | theseustv `LevelSolver` (2015) | LevelGen Forward (2020) | LevelGen Reverse (2020) | Adventure2025 `LevelSolver` |
|---|---|---|---|---|
| Algorithm | **retrograde BFS** from all (T on exit, M ≠ exit) states | memoized DFS with cycle markers | backward BFS from one root | **retrograde BFS over the entire state space** (CSR reverse graph) |
| State space | 16⁴ = 65,536 fixed | hashed, grows as needed | queue with a limit | 2^bits, every integer allocated (~330 B/state peak) |
| Optimal? | yes | not guaranteed | yes | yes |
| Outputs | `movesToWin` and best next step for every start; hardest start; "transit" count | per node: total steps and steps where M moves | — | per state: Win/Dead/Undetermined, `bestMove`, `turnCount`, `interest` |
| Features | walls | gorgon, trip, sokoban | walls | spikes, weak floor, groove |

**Retrograde (backward) BFS over the whole space** is the right default.
Solving every start position at once gives "hardest start" selection,
hints, auto-play and optimal counts in one pass.

Known gaps: no dead-state propagation in Adventure2025 (losing states stay
"Undetermined"); theseustv doesn't exclude T == M states as sources.

## Difficulty metrics

| Metric | Source | Meaning |
|---|---|---|
| Optimal length of the hardest start | theseustv | longer is harder |
| **Transit ratio** < 0.48 | theseustv generator | on the optimal path the Minotaur must **move on more than ~half the steps**. Rejects "walk around a stuck Minotaur" levels |
| Non-congruent steps (M moves) ↑, then total steps ↓ | LevelGen 2020 | the same idea as the primary metric |
| Wall/tile ratio | LevelGen 2020 | keeps mutation in a sane density band (0.4–1.5) |
| **Interest score** | Adventure2025 | per move: wait 2, box push 4, weak-floor step 3, groove step 1; per turn: Minotaur moved +1, Minotaur blocked by spikes +6. Ties keep the **minimum**, a pessimistic estimate of the player's route |

## Generators

All three use **hill climbing on walls with full re-solves**:

- **theseustv**: random 6–10 dims, fixed exit, walls at 20–45% of max. 40
  generations × 64 parallel mutants (remove a random number of walls, then
  add up to a target). Accept if the hardest-start length increases and
  transit < 0.48. The start positions come from the solver. This generated
  the 80 "Extended" levels.
- **LevelGen 2020**: 30 children per generation, add/remove up to i/3 walls,
  wall-ratio bounds, maximize non-congruent steps.
- **Adventure2025 "Mutate Level"**: 20 children, remove 0–8 then add 0–8
  interior walls, maximize interest. Features are never mutated.

## Scaling

> **Benchmarked 2026-11-27:** a reachable-states-only solver gives the same
> answers 10–100× faster with about 1/100 of the memory. See [[solver-scaling]].

Measured Adventure2025 full-space costs: 16×16 + 4 spikes = 1 M states,
0.86 s; + 8 spikes = 16.7 M states, 18.7 s, ~5.5 GB. **Each 1-bit feature
doubles cost.** Options for feature-rich levels:

1. **Forward BFS from the actual start** (reachable states only). Usually far
   smaller than the full space, but you lose "hardest start" selection.
2. Hash-set visited states instead of dense arrays.
3. Bound feature counts per level (the PDF's "few fixed bits").
4. Run the solver offline (a macOS tool or `swift run` CLI) and store the
   results in level files. Only small solves at runtime (hints).

## Constraints from game design (2026-11-27)

- Theseus starts on an **edge tile** inside the entrance door; the **exit tile is an edge tile** inside the exit door ([[core-rules#Entrance and exit]]). The designer picks both doors; generators search over soft walls and (unless pinned) the Minotaur's start.
- Mechanics per level come from the biome unlock pool, weighted by affinity ([[biomes#Mechanic unlocks & affinity]]).
- Biome maps hold about 12–15 levels, ordered by difficulty for the unlock window ([[zoom-overworld#Unlocks & fog of war]]).

## Tooling wish list (from all three editors)

- Paint walls and features, place actors and exit, resize.
- **Play mode** with undo; **step best move**; **jump to hardest / most
  interesting start**.
- Mutate/generate with a live progress view; compare two boards side by side.
- Save/load in the canonical format ([[level-formats]]); import legacy levels.
- Unit tests for the rules engine (no codebase has any).

Related: [[decision-interest]] · [[state-encoding]] · [[level-formats]] · [[minotaur-ai]]
