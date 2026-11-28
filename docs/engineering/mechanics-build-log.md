---
title: Mechanics build log (night of 2026-11-27)
tags: [engineering, mechanics, report]
status: done 2026-11-27 (uncommitted, for review)
---

# Mechanics build log

The user asked (2026-11-27, before bed) for every remaining mechanic to
be built in one unattended run, with calls the user should review listed
for the morning. This page is the plan, the progress log and the final
report. Rules are on each feature page; see [[open-questions#Decided]].

## Precautions

- Tests always run time-bounded: `make test` (perl alarm watchdog plus
  per-test allowances), `timeout` around ad-hoc runs, and every new Swift
  Testing suite carries `.timeLimit(.minutes(1))`.
- Every engine loop is bounded (slides ≤ tile count, the forward solver
  has a state cap).

## Architecture plan

- **One rules implementation.** `CompiledLevel.step` stays the single
  source of truth. Levels with any new mechanic go through a general
  resolver (`Mechanics.swift` in GameRules); spikes, plates and Medusa still
  run through it, but the old fast path stays for levels without new
  mechanics, so existing behaviour and speed are unchanged.
- **Dynamic state** lives in `GameState.mech: UInt64`, a bit field whose
  layout the compiled level defines: collapsed crumbling floors (1 bit
  each), toggle groups (2 bits: none / A / B pressed last), locking gates
  (1 bit), groove box offsets, manual turnstile arm masks (4 bits), and one
  clockwork phase counter (auto-turnstiles and moving floors).
- **Solver.** Levels without new mechanics use the dense solver as before.
  Levels with them use a **forward solver**: enumerate the states reachable
  from every Minotaur start (open-addressing hash map over the packed
  state), then the same reverse BFS, choices and interest DP. A state cap
  protects memory; above it the level counts as unsolvable.
- **Level model.** New tile kinds in `TileFeatures` (pit, crumbling, ice,
  conveyor, teleporter, toggle plate), per-tile parameters in the feature
  records (conveyor direction, teleporter partner, toggle group and role),
  and the non-tile structures (gates, grooves, turnstiles, moving floors,
  toggle links) in `FeatureGrid.mechanisms`, stored under the level file's
  `mechanisms` key.
- **Generator.** New mechanics are designer-placed and kept fixed; the
  generator evolves walls around them and never touches the edges they
  reserve.

## Progress

1. **Spike rule** (done): walking onto raised spikes kills (`Rules.swift`
   step, dense solver orders the Medusa check first). Tests updated.
2. **Engine core** (done): `LevelModel/Mechanisms.swift` (+ validation in
   `MechanismValidation.swift`), `FeatureGrid` kinds and per-tile data,
   `GameRules/MechanicsTable.swift` + `MechanicsRules.swift` (`resolve`),
   `LevelSolver/ForwardSolver.swift` + `SparseIndex`. Every mechanic's rules
   are in the resolver; `MechanicsRulesTests` (28) and the forward solver's
   reference cross-check (`MechanicsSolverTests`) pass.
3. **Generator compatibility** (done): mechanisms stay fixed; their edges
   and tiles are off-limits to generated walls, spikes, plates and faces;
   candidates compile with the base level's `MechanicsTable`
   (`MechanicsGeneratorTests`).
4. **Editor** (done): 11 new tools (`MechanismEditing.swift`), corner clicks
   for turnstiles, a `MechanismDisplay` layer drawn by
   `BoardCanvas+Mechanisms.swift`, live play state read from the rules
   (`showLiveMechanisms`), full motion paths from `TurnRecord.theseusTiles` /
   `minotaurTiles`, a solver-overflow message (`MechanismEditingTests`).
5. **Unused mechanisms** (done): `ElementUsage` counts mechanisms the route
   touches; `InterestWeights.unusedMechanism` (default 6) docks the rest; a
   Generator-panel dial and the design stats show it.
6. **Generator placement** (done): up to 8 `TileGene`s add crumbling
   floors, ice, conveyors and teleporter pairs on free tiles within new
   `featureLimits` (default 0, dials in the Generator panel). Pits stay
   designer-only (rule 2 on [[pit]]); the structural mechanisms are
   designer-only for now.
7. **Wiki** (done): an implementation section on every feature page,
   `ARCHITECTURE.md`, [[turn-resolution]], [[feature-catalog]],
   [[open-questions#Decided]].

**Verification:** `make test` passes (every suite, including the new
`MechanicsRulesTests`, `MechanicsSolverTests`, `MechanicsGeneratorTests`,
`MechanismEditingTests`); SwiftFormat and SwiftLint are clean on every
changed file; the LevelEditor (Catalyst) and Theseus (iOS) apps build. A
render of every mechanism on the design and play boards was checked by eye.

**Speed:** the forward solver, Debug build, 8×8 random levels: about 8 ms
(1 mechanism, ~500 reachable states), 24 ms (3, ~1,350) and 54 ms (5,
~3,500) per solve. Levels without the newer mechanics take the old dense
path, unchanged.

## Decisions for the user to review

Calls made during the night where the rules left room. Each is easy to
change; say which to flip.

1. **Toggle pairs: B is A's mirror.** Each linked edge stores its state
   after plate A; plate B always sets the opposite. A group can't give B an
   unrelated pattern. The editor cycles an edge: A flips it → A keeps it and
   B flips it → unlinked.
2. **Turnstile sweeps.** A push is blocked if any sweeping arm would pass
   through the Minotaur *or a box* (you only ruled on the Minotaur).
3. *Revised 2026-11-28 by the user:* pushing a turnstile moves Theseus
   through behind the arm (see [[manual-turnstile]]), so it is an ordinary
   step, not staying put. An arm sweeping in behind him is allowed.
4. **Auto-turnstile blocks stay off the board edge** (the pivot is at least
   two tiles in), so the outer wall and the doors never rotate.
5. **Clockwork:** everything turns or moves every turn, on one shared phase;
   the full cycle is capped at 240 turns.
6. **Moving floors:** path tiles must be pits with no walls between them;
   floors may share a path but never a tile, and may not swap tiles in one
   turn. A back-and-forth floor's `start` is its position in the cycle. In
   the editor, a second floor on a path starts where you click.
7. **Locking gates lock on any crossing**: a step, a slide, a belt push, a
   Minotaur step, or Theseus stepping in behind a pushed box. A box itself
   passing through doesn't lock it.
8. **Medusa** sees across pits and ice; boxes, locked gates, turnstile arms
   and auto-turnstile walls block her gaze like other walls.
9. **Belts and carriers never start ice slides** (as in SDL). A belt pushing
   Theseus onto raised spikes kills him; the Minotaur isn't pushed onto them.
10. **Teleporters fire on arrival by any means** (step, slide end, belt),
    for either actor; landing on the other actor kills Theseus.
11. **Generator scope:** it keeps every designer-placed mechanism exactly
    and never touches the edges or tiles they own. It also *adds* crumbling
    floors, ice, conveyors and teleporter pairs within new limits (default
    none). Unlike spikes, a level's own tile mechanics are never removed.
    Gates, toggle plates, grooves, turnstiles, auto-turnstiles and moving
    floors are designer-only for now.
12. **One "unused mechanism" penalty** (6 points each, its own dial) covers
    all the newer mechanisms; the moving floors count as one element.
13. **The forward solver gives up above 1.5 M states** (about 150 MB per
    workspace); the editor says so and the generator treats it as
    unsolvable.
14. **Grooves hold one box** and only weight plates may share their tiles.
15. **The Minotaur may start** on ice, a belt, a teleporter or a crumbling
    floor; not in a pit, on a box or on a moving floor's path.

## For the game session

- `GameStatus.fell` is new (waiting on a crumbling floor). `Choreography`
  treats it like `.impaled` for now (a placeholder; marked in the code).
- Walking onto raised spikes now kills (`.impaled` from a move, not only a
  wait), so the spike death can come from a hop.
- `TurnRecord` gained `theseusMoves`, `minotaurMoves` (every tile with how
  it was reached: step, slide, teleport, conveyor, carried, push) and
  `events` (crumbled, gate locked, toggle pressed, box moved, turnstile
  turned, clock ticked). `theseusTiles` / `minotaurTiles` give whole paths.
  The game doesn't draw the newer mechanics yet.
- `GameState.mech` holds their state; `CompiledLevel.liveMask`, `isChasm`,
  `hasBox` and `MechanicsTable`'s readouts (`lastPressed`, `isGateLocked`,
  `box(ofGroove:)`, `turnstileArms`, `phase`) describe the board for drawing.

## Not done

- Nothing is committed (commits wait for the user's word).
- The game app has no art or animation for the newer mechanics.
