---
title: Level generator & editor plan
tags: [tech, plan, levels]
status: approved 2026-11-27
---

# Level generator & editor plan

The first implementation work in the new hub: a **renderer-agnostic Swift
core** (rules, solver, generator) and a **level editor** built on it. The
game's renderer (RealityKit vs SceneKit) doesn't block this work; the core
never imports UI or 3D frameworks ([[apple-native-port]]).

## Readiness

| Needed | Status |
|---|---|
| Core rules: grid, walls, Minotaur AI, undo | ✅ settled ([[core-rules]], [[minotaur-ai]]) |
| Doors and win (edge doors, not on the bottom; step-out counts as a move) | ✅ decided 2026-11-27 |
| No-op actions (e.g. a wait that changes nothing) | ✅ decided: **an action whose resulting state equals the current state is ignored and not counted** |
| Solver design | ✅ benchmarked ([[solver-scaling]]): reachable-state forward exploration + retrograde BFS |
| Difficulty metrics | ✅ candidates: optimal length, Minotaur-moves ratio, interest score ([[level-generation-and-solving#Difficulty metrics]]) |
| Level file format | ⚠️ draft only ([[level-formats#Proposed canonical format (draft)]]); finalize v1 in Phase 1 |
| Per-mechanic rules | ⏳ decided one mechanic at a time as each is added ([[rule-variants]], [[mechanic-ratings]]) |
| Editor platform and project setup | ✅ decided: **macOS editor app** (Xcode project) on a local **SwiftPM `TheseusCore`** package |

**Verdict:** ready. Milestone 1 = **walls and doors only** (decided). Mechanics get added
one at a time, each with its rule decision first.

## Phases

1. **Core model & rules** (`TheseusCore`, a Swift package)
   - `Level` (Codable JSON v1: size, walls, entrance and exit doors,
     Minotaur start, features list, metadata), `GameState` (Hashable,
     compact), and a pure `step(level, state, action) -> (state, TurnRecord)`.
   - Unit tests: Minotaur priority, forfeited steps, capture after step 1,
     blocked moves, no-op waits, exit step-out and win, door constraints.
2. **Solver**
   - Forward exploration from the start into a hash map of states, then
     retrograde BFS. Outputs: solvable?, optimal moves, best action per
     state (hints), Minotaur-moved ratio, interest.
   - An "all Minotaur starts" mode for picking the hardest start.
   - Regression tests on small hand-made levels.
3. **Editor v1** (2D top-down, SwiftUI `Canvas`)
   - Paint and erase walls; place entrance and exit doors on legal edges;
     place the Minotaur; resize (4–16).
   - **Play mode** with keyboard and undo; **solver panel** (optimal count,
     show or step the best move, jump to the hardest Minotaur start).
   - Save and load JSON; a level library folder in the repo.
4. **Generator v1** (walls and doors)
   - Mutation operators: toggle walls, move doors, move the Minotaur.
   - Search: simulated annealing or restarts, using the two-pass
     evaluation from [[solver-scaling#Recommendations]].
   - Filters: solvable, length ≥ N, Minotaur moves on ≥ 50% of turns.
   - Runs in the background with progress; candidates list; "open in
     editor".
5. **Mechanics, one at a time.** For each: decide its rule, implement it in
   the core with tests, add an editor tool, then a generator mutation. Order
   by value and cost ([[mechanic-ratings]]): spikes → weight plate →
   groove box → toggle plate → conveyor → Medusa → crumbling floor → ice →
   teleporter → manual turnstile → clockwork → locking gate.

## Proposed repo layout

```
TheseusCore/            Swift package: Level, GameState, Rules, Solver, Generator (+ Tests)
LevelEditor/            Editor app (SwiftUI), depends on TheseusCore
Levels/                 Level JSON library
docs/  SDL/  research/  (existing)
```

Related: [[apple-native-port]] · [[level-generation-and-solving]] · [[solver-scaling]] · [[open-questions]]
