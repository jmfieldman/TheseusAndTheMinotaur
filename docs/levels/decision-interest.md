---
title: Decision interest
tags: [levels, solver, generator, interest, proposal]
status: implemented 2026-11-27; defaults to be tuned by feel
---

# Decision interest

## The problem

Today's interest score ([[level-generation-and-solving]],
`Modules/Engine/LevelSolver/LevelSolver/InterestWeights.swift`) adds points
for what the **Minotaur** does along the optimal route: he moved, he was
blocked, Theseus waited, spikes stopped him. It never asks whether the
**player chose** anything.

A dense maze of winding one-tile corridors scores well, because the
Minotaur moves every turn, but it plays badly: the walls make every move
for you. The user's observation (2026-11-27): sparser boards feel more
interesting even when they are just as hard. Interest should track **how
many real decisions** the solution needs, and how easy it is to go wrong.

Wall count is only a proxy for this. A sparse board can still be a
corridor, and a dense one can have real junctions. So measure decisions
directly.

## What the solver already knows

After the BFS, every state has `dist` (turns to win, or unreachable). So
for any state on the route, every action Theseus could take can be
classified, at almost no cost:

| Class | Meaning | How to tell |
|---|---|---|
| **blocked** | wall, raised spike, or no-op | not a choice; ignored |
| **fatal** | walks into him, waits on a spike, captured in the reply | the player sees it coming; counts as "not an option" |
| **optimal** | still wins in the fewest turns | `dist(next) == dist(s) − 1` |
| **slower** | still winnable, but costs extra turns | `dist(next) ≥ dist(s)` and finite |
| **doomed** | survives this turn but can never win (he gets cornered later, or the exit is cut off) | `dist(next)` unreachable |

Today `next[]` stores *none* for both blocked and fatal actions. A
per-state 5-bit "fatal" mask (one more byte table, filled in step 3) keeps
them apart.

## Proposed measures

1. **Options at a state:** the actions that are neither blocked nor fatal.
   A corridor has about 2 (forward, back, maybe Wait); a junction has 3 or
   4.
2. **Decision turn:** a turn on the route taken from a state where the
   player has **at least one optimal and at least one non-optimal
   option**, and **at least 3 options**. "At least 3" stops plain
   backtracking from counting: in a corridor, going back is always a
   mistake, but it's not a decision anyone agonizes over.
3. **Trap option:** a *doomed* option (not an immediately fatal one). These
   are the moves that look fine but lose a few turns later. They are where
   a player gets lost, so they are worth more than merely slow options.
4. **Lostness (whole level):** a forward BFS from the start over `next[]`
   counts the reachable states and how many of them are doomed or far
   slower. A high doomed share means wandering is dangerous; a corridor
   level has few reachable states at all.

## How it would score

New `InterestWeights` terms, added per turn in the same pessimistic DP
(they depend only on the state, so the DP stays exact):

- `decision`: added for every decision turn (e.g. 3)
- `trapOption`: added per trap option at that state, capped at 2 (e.g. 1)

A new generator filter next to `minMinotaurActiveRatio`:

- `minDecisionRatio`: decision turns ÷ total turns (e.g. ≥ 25%). It rejects
  forced-corridor levels outright, however busy the Minotaur is.

Plus new stats in the Design panel: decision turns, trap options on the
route, reachable states, doomed share.

## As built (2026-11-27)

The user chose to build it all at once, with every term exposed as a dial
in the Generator panel, and to tune the defaults by feel.

| Dial | Field | Default |
|---|---|---|
| Decisions ≥ | `GeneratorConfiguration.minDecisionRatio` | 20% |
| decision | `InterestWeights.decision` | 3 |
| trap option | `InterestWeights.trapOption` | 2 |
| lost /10% | `InterestWeights.lostness` | 2 |
| junction ≥ | `InterestWeights.junctionOptions` | 3 |

- **Code:** classification and points in
  `Modules/Engine/LevelSolver/LevelSolver/LevelSolver.swift` (steps 5–6);
  the reachability scan in `SolverWorkspace.reachability(from:)` and
  `SolveTable.reachability(from:)`; the filter in `LevelGenerator.fitness`.
- **Stats:** the Design panel shows decisions, % of turns decided, trap
  options, % of reachable states doomed, and reachable states. Candidate
  cards show ◆ decisions. `SolverSummary` stores them in level files.
- **Wait counts as an option** when it's legal and not a no-op. A corridor
  turn is still a decision when waiting is the only right move.
- **Trap options are counted only at decision turns**, so forced corridors
  score nothing.
- **Lostness is computed only for the winning Minotaur start** in the
  generator: the reachability scan is the costly part. Generator
  throughput dropped about 15% (6,220 → 5,256 candidates/s under xctest);
  solves are 2–8% slower.
- **Tests:** the reference solver in `LevelSolverTests` recomputes
  decisions, traps and reachability from `step()` alone and must agree on
  every state of 60 random levels with randomized weights;
  `DecisionInterestTests` covers forced corridors (no decisions), open
  boards, the junction dial, and old files decoding with defaults.

### First observation

On an 8×8 open board the defaults produced a visibly sparser maze: 73
moves, 48 decisions (67% of turns), 21 trap options, 36% of reachable
states doomed. At these defaults the choice terms dominate long routes
(48 × 3 + 21 × 2 is about half the score), so `decision` is the first dial
to try lowering if levels feel too open.

## Unused elements (added 2026-11-27)

Elements the best route never uses are clutter, so interest is docked for
each one (the user's proposal, 2026-11-27). Code:
`Modules/Engine/LevelSolver/LevelSolver/ElementUsage.swift`, which replays
the route through the rules.

| Element | Used when | Dial (default) |
|---|---|---|
| Spike | raised, it blocks or diverts a Minotaur step | `unusedSpike` (6) |
| Weight plate | someone passes one of its doors while the plate holds it open, or its doors/gates change a Minotaur step (blocked, diverted, let through) | `unusedPlate` (10) |

- Locked elements count too: a layout that makes use of the designer's
  spike scores better than one that ignores it.
- Merely stepping on a plate or a spike doesn't count; the element has to
  change what someone can do.
- Like lostness, the penalty is computed only for the generator's winning
  Minotaur start. The Design panel shows "unused elements"; `SolverSummary`
  stores `unusedSpikes` and `unusedPlates`.
- Interest can now go below zero for a level full of useless elements.

## Unused mechanisms (added 2026-11-27)

The newer mechanisms count too: a crumbling floor, ice tile or conveyor the
route never crumbles, slides over or rides; a teleporter pair it never
uses; a toggle group never pressed; a gate never locked; a box never pushed;
a turnstile never turned; an auto-turnstile that never carries anyone; and
the moving floors (one element) if nobody rides them. Each unused one docks
`unusedMechanism` points (default 6, its own Generator dial); the summary
stores `unusedMechanisms`.

## Open points

- "At least 3 options" is a guess; an alternative is to count only
  non-optimal options that cost at least 2 extra turns, or doomed ones.
- A wall-count tie-breaker, if decisions alone don't give the feel.

Related: [[level-generation-and-solving]] · [[solver-scaling]] · [[mechanic-ratings]]
