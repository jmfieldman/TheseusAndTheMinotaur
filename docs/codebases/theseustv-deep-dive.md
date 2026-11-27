---
title: theseustv deep dive
tags: [codebase, reference]
repo: ~/Development/theseustv
surveyed: 2026-11-27 at HEAD 2c37860
---

> Detailed survey notes. Summary page: [[theseustv]].

# Theseus Infinity (theseustv) — Technical Research Notes

Source repo: `~/Development/theseustv` (read-only survey). All paths below are relative to that root.
`T` = Theseus, `M` = Minotaur, `E` = exit. Line numbers refer to the files as they are at HEAD (`2c37860`).

---

## 0. Repository at a glance

| Path | What it is |
|---|---|
| `Theseus Infinity.xcodeproj` + `Theseus Infinity/` | **tvOS** app (the primary target). `SDKROOT = appletvos`, `TARGETED_DEVICE_FAMILY = 3`, tvOS 9.0, bundle id `org.fieldman.Theseus-Infinity`, `CFBundleVersion 8`, Swift 2 era (`LastUpgradeCheck = 0710`, Xcode 7.1). |
| `iOS/Theseus Infinity/` | **iOS** app project. Re-uses almost all source from the tvOS folder via relative group paths (`../../../Theseus Infinity/Models`, `Nodes`, `Views`, `Helpers`, `Shaders`, `Audio`, `Fonts`, `Images`, `External`) and forks only 5 files. See §7. |
| `LevelGen/TheseusLevelGen/` | **macOS** level editor / generator / solver written in April 2020 (Swift 5, CocoaPods: Mortar, ReactiveSwift, ReactiveCocoa). Separate, newer data model with experimental mechanics (gorgons, trip tiles, sokoban boxes). See §6. |
| `Theseus Infinity/External/` | Vendored 3rd party: **SnapKit** (Auto Layout DSL), **Finch** (OpenAL SFX engine, Obj-C), **SKBounceAnimation** (Obj-C damped-spring CAKeyframeAnimation), **Flurry 7.2.0** static lib (analytics, present but disabled). |

Source sizes (Swift, excluding External): GameViewController 1160 lines, LevelDataRaw 1182 (data), LevelNode 765, LevelManagerView 565, LevelModel 502, ActorNode 328, SHA1 829, LevelGen Level.swift 701, ForwardLevelSolver 449.

### Git history highlights (236 commits)
- **2015-09 (101 commits) / 2015-10 (91 commits)** — the shipped game, built in ~6 weeks:
  - 09-11 project created; `edcd9ed "fuck cocoa pods"` (vendored deps instead), `6e0b9df "fuck storyboard"` (all-code UI).
  - 09-12 model, tiles, "working!", particles, rotation animation. 09-13 camera ("camera is dope"), undo.
  - 09-14 `d19d764 "level solver is amazing, like me"`, `3e411e8 "level generator"`; 09-18 `aa90900 "added idea of transit to solver"`.
  - 09-23 `5b2a746 "added flurry"` → 10-08 `63a83c4 "removed flurry until tvos support is in"` (never re-enabled).
  - 09-27/28 sounds, stars ("adding stars and shit", "stars are animating!").
  - 10-03 `4859afe "level thumbnail gen"`, 10-04 tutorial, level images.
  - 10-11..10-15 level packs filled ("more levels", "rounded out to 100", `94242bc "fixed level import"` — strips outer-border walls on load).
  - 10-23/24 main menu; `5d8e174 "initial checkin of iOS version"`, `e8a7a3c "guard for tvos code"`.
  - 10-25/26 screenshots, launch image, `dd4c7a2 "removed exit button"`, `f90d37e "v8"` (build 8 = shipped).
- **2020-04-18..28 (44 commits)** — LevelGen macOS tool only: `fe922e5 "lots"` (Pods), `d91e5f1 "level solver"`, `2ba1052 "split"` / `15884be "reverse"` (Forward/Reverse solvers), `d6bdac5 "gorgons"`, `0990f24 "adding trip tiles"`, `c6df86a "stepper"`, `dfa50fd "saving"`, `cfd48a3/b8c7adc "gen"`, `af35a66/050186f "sokoban"`. The shipped game code was not touched in 2020.

---

## 1. Game rules as implemented (shipped app)

Core logic: `Theseus Infinity/Models/LevelModel.swift`; turn sequencing: `Theseus Infinity/Views/LevelManagerView.swift`; win/lose reactions: `Theseus Infinity/GameViewController.swift`.

### 1.1 Coordinates & directions
- `TileCoord { row, col }`, **origin bottom-left**; `row` increases North (`LevelModel.swift:38-41`, `tileInDirection` at `:224-232`).
- `Direction` raw values double as wall bits: `North=1, West=2, South=4, East=8, Wait=-1` (`LevelModel.swift:18-24`).
- `Command` enum (`:26-36`) exists (North/South/West/East/Wait/Undo/Reset/Menu/Select) but is effectively unused; input flows as `Direction` + `UIPressType`.
- Max board 16×16 (`kMaxLevelSize = 16`, `:11`); solver index packs 4 bits per coordinate.

### 1.2 Walls & movement legality
```swift
// LevelModel.swift:174-184
func canActorMove(fromTile tile: TileCoord, inDirection direction: Direction) -> Bool {
    switch direction {
    case .North: if (tile.row == (dimension.row - 1)) { return false }
    case .South: if (tile.row == 0) { return false }
    ...
    case .Wait:  return true
    }
    return !wallExistsAtTile(tile, direction: direction)
}
```
- `wallExistsAtTile` (`:187-204`) checks the tile's own bit **and** the neighbour's opposite bit, so a wall may be stored on either side (data is not required to be symmetric).
- Board edges are always impassable (explicit bounds checks); outer-border wall bits in data are stripped on load (`:290-294`).
- There is **no actor-collision rule** for T: Theseus may legally step onto the Minotaur's tile (it is just suicide — see death detection). The Exit tile does not block the Minotaur.

### 1.3 Theseus's turn (`LevelManagerView.processInputDirection`, `LevelManagerView.swift:153-215`)
1. If an animation is in progress, the input is **queued** (single slot, last input wins: `queuedDirection = direction`) and replayed after the Minotaur finishes (`:156-159`, `:236-241`).
2. If T has escaped or is dead, input is ignored (`:162-166`).
3. **Wait** (`.Wait`): ignored as a no-op if the Minotaur would not move either (`directionMinotaurWillMove() == .Wait`, `:169-171`). Otherwise it is a real move.
4. A blocked direction is silently ignored (`:172-175`) — no move consumed.
5. `levelModel.updateModelForActor(.T, movingInDirection:)` — pushes a new dynamic state, **increments `moveCount` (waits count as moves)**, sets facing (`LevelModel.swift:363-371`).
6. After `kMetricTheseusMovementDuration` (0.16 s), `processMinotaurMove(2)`.

### 1.4 Minotaur algorithm (exact)
```swift
// LevelModel.swift:165-171
func directionMinotaurWillMove(theseusTile t: TileCoord, minotaurTile m: TileCoord) -> Direction {
    if (t.col < m.col && canActorMove(fromTile: m, inDirection: .West )) { return .West  }
    if (t.col > m.col && canActorMove(fromTile: m, inDirection: .East )) { return .East  }
    if (t.row < m.row && canActorMove(fromTile: m, inDirection: .South)) { return .South }
    if (t.row > m.row && canActorMove(fromTile: m, inDirection: .North)) { return .North }
    return .Wait
}
```
- Per step: **horizontal first** (toward T's column) if not walled; else **vertical** (toward T's row) if not walled; else **stand still**. Only ever moves closer on one axis. It does not path-find ("He doesn't take walls into account when making the decision" — tutorial pane 7).
- If T is in the same column, only vertical is considered; same row → only horizontal; same tile → Wait.
- Blocked horizontally but T is in a different row → tries vertical; blocked both ways → Wait (this is the "trap him behind a wall" mechanic).
- **Two steps per T move**, each re-evaluated from the new M position (`processMinotaurMove(movesRemaining)`, `LevelManagerView.swift:218-297`). If step 1 yields Wait, step 2 is skipped. If step 1 lands on T, step 2 is Wait (t == m).
- Each M step is a separate entry in the undo history (moveCount unchanged for M steps).

### 1.5 Death / win detection
```swift
// LevelModel.swift:335-342
func isTheseusDead() -> Bool { return dynamicState.tile_T == dynamicState.tile_M }
func hasTheseusEscaped() -> Bool { return dynamicState.tile_T == staticState.tile_E && !isTheseusDead() }
```
- Checked only **after the Minotaur's full turn** (`levelManagerViewSignalsMoveCompletion`, `GameViewController.swift:801-860`). Consequence: reaching the exit is a win only if M doesn't catch T during its 2 follow-up steps ("The Minotaur always gets one last chance to catch you" — tutorial pane 5).
- The defeat SFX plays as soon as an M step lands on T (`LevelManagerView.swift:289-295`).
- On death: Minotaur face → happy, death tutorial pane "You've been squished! … tap … to undo. Hold … to reset." Shown immediately the first time, then delayed (2 s × count) and at most ~3 times per session (`GameViewController.swift:762-786`). All movement input is blocked until undo/reset.
- On win: stars/best-moves recorded, podium-rise animation, auto-advance to next level (see §5.3).

### 1.6 Undo / reset
- History is a **linked list of `LevelModelDynamic` snapshots** (`previousDynamicState`, `LevelModel.swift:47-103`). One snapshot per T move and one per M step.
- **Undo** (`processUndo(speed:)`, `LevelManagerView.swift:305-446`): pops back to the previous T-move boundary — i.e. reverses 0, 1 or 2 M steps (animated in reverse) then the T step. Not allowed if there is no history or **after escaping** (plays `cantundo`, bounces the move counter). Undo during animation is queued (`queuedUndo`). Undo plays at `speed: 2.0` (half duration) — except the 2nd minotaur-step branch accidentally uses unscaled durations (`:371-373`).
- **Reset** (`processReset`, `:449-466`): walks the list to the root state and *discards* history (not undoable). Animated as "abduction" (actors fly up, fade) + drop back in.
- Faces update via `updateActorFacesForCurrentState` — T "scared" when M is in any of the 8 neighbouring tiles (`theseusNextToMinotaur`, `LevelModel.swift:358-360`); M "angry" normally, "happy" when T dead, "sleep/sad" when T escaped (`ActorNode.swift:272-288`).

### 1.7 Initial facing
- T starts facing South; M faces via `directionMinotaurWouldFaceAtStart` — South if T below, else West/East toward T, else North (`LevelModel.swift:350-355`).

---

## 2. Level data model & format

### 2.1 Raw format (`Theseus Infinity/Models/LevelDataRaw.swift`)
Each level is a flat `[Int]`:
```
[ width(cols), height(rows), author, bestMoves, cell_0, cell_1, ... cell_(w*h-1) ]
```
- Cells are listed **top row first** (row `height-1`), left→right; the loader flips rows so the model's origin is bottom-left (`LevelModel.swift:288`).
- Cell byte bits:
  - `0x01` wall North, `0x02` wall West, `0x04` wall South, `0x08` wall East
  - `0x10` Theseus start, `0x20` Minotaur start, `0x40` Exit
- `author` (index 2) is **ignored by the loader**; values are 0/1/2 on hand-made tutorial/original levels and 120/171/202 on generated/imported ones (header comment line 110: `/* [ width, height, author, best-moves, array ] */`).
- `bestMoves` (index 3) = optimal T-move count (incl. waits), precomputed offline by `LevelSolver`; used for the 2-star threshold and the "BEST POSSIBLE" label.
- Two notations coexist: hand-authored hex grids (tutorial) and generator-dumped decimal one-liners (`convertToData()` output, `LevelModel.swift:142-162`).

Example — tutorial level 1 (`LevelDataRaw.swift:28-32`):
```swift
[ 5, 3, 0, 6,
    0x10, 0x08, 0x00, 0x00, 0x20,   // top row: T start at (2,0), wall east of (2,1), M start at (2,4)
    0x00, 0x00, 0x01, 0x01, 0x01,
    0x00, 0x00, 0x00, 0x00, 0x40  ] // bottom row: exit at (0,4)
```
`LevelModel(levelId:data:)` (`LevelModel.swift:269-317`) builds `walls[row][col] & 0x0F`, extracts start/exit positions, strips border bits.

### 2.2 Packs and counts
```swift
// LevelDataRaw.swift:20-24
let packs: [(packName: String, packData: [[Int]])] = [
    (packName: "TUTORIAL",            packData: tutorialLevelData),     // 11 levels (incl. "Level 7.5")
    (packName: "THE ORIGINAL LEVELS", packData: originalRawLevelData),  // 100 levels
    (packName: "EXTENDED LEVELS",     packData: newRawLevelData)        // 80 levels
]
```
- **191 levels total** (verified by parsing). Sizes: tutorial 3×3–7×4 (best 4–17); original 4×4–16×7 (best 6–186); extended 6×6–13×11 (best 20–111). Some extended entries carry trailing comments like `//Easy`, `//Meh`.
- Level indices are `NSIndexPath(item:, section: pack)`. UI shows `item + 1` per pack.
- The "original levels" are presumably adapted from Robert Abbott's classic puzzle set (the README/credits do not say so explicitly).

### 2.3 Level identity — SHA1
```swift
// LevelDataRaw.swift:11-18
func levelIdForIndex(levelIndex: NSIndexPath) -> String {
    let str = NSMutableString()
    for i in packs[levelIndex.section].packData[levelIndex.item] { str.appendString("\(i)") }
    return (str as String).sha1()
}
```
- ID = SHA1 hex of all ints concatenated in decimal **with no separator** (theoretically ambiguous, practically fine). Editing any byte of a level (even `author`/`bestMoves`) changes its ID → orphans saved stars and its thumbnail.
- IDs key: iCloud KVS dictionaries (`stars`, `bestMoves`), menu thumbnail image names (`Images/UI/Menu/<sha1>@2x.png`, 192 files), and tutorial pane cache keys (`text.sha1()`).
- `Helpers/SHA1.swift` is a hand-rolled, pure-Swift-2 SHA1 (custom `&<<` operators, `Bit` extensions; 829 lines). In a rewrite use `CryptoKit.Insecure.SHA1` — but replicate the exact input string if save-data/thumbnail continuity matters.

### 2.4 Runtime model classes (`LevelModel.swift`)
- `LevelModelStatic` — walls `[[Int]]`, `dimension`, `tile_E`, `tile_T_start`, `tile_M_start`, `bestMoveCount`, `levelId`; rule helpers (`canActorMove`, `wallExistsAtTile`, `directionMinotaurWillMove`, `wallCount`, `maxWallCount = r*c*2 - r - c`).
- `LevelModelDynamic` — `moveCount`, `tile_T`, `tile_M`, `facing_T`, `facing_M`, `previousDynamicState` (undo chain); `dictionaryValue()`/`init(dictionary:)` for persistence.
- `LevelModel` — holds both + `levelIndex`; navigation helpers (`levelAfter` wraps pack→next pack→back to pack 0), star/best-move persistence, save/restore of the in-progress level with full undo history.

### 2.5 Persistence (iCloud key-value store)
All in `NSUbiquitousKeyValueStore` (entitlement `com.apple.developer.ubiquity-kvstore-identifier`):
- `stars`: `[levelId: 0|1|2]`; `bestMoves`: `[levelId: Int]`; `currentModel`: `{current_item, current_section, previous_states: [dict]}` (whole undo chain, newest first) — `LevelModel.swift:392-501`.
- `settings`: `{sfxEnabled, musicEnabled}` (`AudioManager.swift:33-75`).
- Saved on resign-active / background / terminate (`AppDelegate.swift:72-96`). `iCloudStoreDidChange` handler is an empty stub (`GameViewController.swift:1158`).

### 2.6 RandomNumbers
`Helpers/RandomNumbers.swift` is just `doubleBetween(min:max:)` on `arc4random_uniform(100_000_000)` — used only for animation jitter. **Levels are not seeded/procedural at runtime**; there are no seeds anywhere. All shipped levels are static data.

---

## 3. Level generation & solving

### 3.1 In-game `LevelSolver` (`Theseus Infinity/Models/LevelSolver.swift`) — retrograde BFS
- State = (T, M) packed `tcol<<12 | trow<<8 | mcol<<4 | mrow` (`:199-201`); fixed `nodeMap` of 16⁴ = 65 536 `LevelSolverNode`s (`:38`).
- `createNodeMap()` (`:60-111`): for every (T, M), compute successor for each T action — wait, and each legal N/S/E/W — as `(T', M after two minotaur steps toward T')`, and record the current state in the successor's `sourceNodes` (reverse edges).
- `runSolver()` (`:114-183`): tier 0 = all states with T on exit and M ≠ exit (`movesToWin = 0`); BFS backwards over `sourceNodes`; first visit sets `movesToWin`, `bestNextStep`, and `transitSteps` (count of steps on the best path in which **M did not move**).
- Outputs: `highestMoveCount` (depth of last non-empty tier = the hardest solvable start), `highestMoveState` (first state of that tier), `transitCount`, and `bestMoveFor(tTile:mTile:)` (used for an auto-play debug mode: PlayPause → `executeBestMove`, `GameViewController.swift:1146-1153`).
- Quirks: dead (T==M) states are not excluded as sources, and `highestMoveState` is just `currentTier.first` (arbitrary among ties).

### 3.2 In-game `LevelGenerator` (`Theseus Infinity/Models/LevelGenerator.swift`) — hill-climbing GA
- Enabled only when `LEVEL_GENERATION_ENABLED = true` (`GameViewController.swift:18`; generation call at `:118-136` picks random 6–10 dims, random exit, wall range 20%–45% of `maxWalls`, then prints `convertToData()` to the console — that is how the EXTENDED pack was authored).
- Algorithm (`:21-99`): start from empty board + `wallRange.min` random walls; for `maxGenerations = 40`, spawn `trialsPerGeneration = 64` mutants in parallel (`dispatch_apply`): remove a random number of walls (0..<currentWallCount) then add walls up to a random target in `wallRange`; solve each with `LevelSolver`.
- **Fitness**: accept child iff `highestMoveCount > best` **and** `transitRatio = transitCount / highestMoveCount < 0.48` (i.e. on the optimal path, M must be moving more than ~half the time — prevents "walk around a stuck Minotaur" levels).
- The start positions are taken from the solver's `highestMoveState` (hardest start for that wall layout); exit stays fixed. `moveRange` parameter is unused.

### 3.3 LevelGen `ForwardLevelSolver` (`LevelGen/.../LevelModel/ForwardLevelSolver.swift`)
- Memoised **DFS** over `DynamicLevelState` (T, M, trip-tile counters, sokoban boxes) with a hash `[DynamicLevelState: Int]` into a pre-allocated node array (1 000 000 capacity, grows in tranches) (`:80-145`).
- Per-node `SolutionState`: `.win, .dead, .searching(i), .path(i), .bestSolution` (`:312-316`); cycles are handled by "searching" markers keyed by a solve index; after each top-level solve the found path is promoted to `.bestSolution` (`:147-164`). Note: DFS-with-cycle-cutting does not strictly guarantee shortest paths the way BFS does.
- Move order tested: W, E, N, S, Wait (`:78`). Moves that leave the state unchanged are disallowed (`:219-222`).
- Rules differ slightly from the shipped game (`stateAfter`, `:332-404`):
  - T **cannot** walk into M (illegal move instead of suicide).
  - Gorgons: T cannot move North while in a gorgon's line of sight.
  - Trip tiles: when T *leaves* a trip tile it becomes impassable for N turns (both for T and M); duration ≥ 0x6F (e.g. 255) never decrements = permanently collapsed.
  - Sokoban boxes: T pushes one box; box can't go through walls, into another box, or into M; M can't enter box tiles.
  - Minotaur rule identical: W, E, N, S priority (note LevelGen's y-axis points **down**, so "north" = y−1) (`:406-448`).
- Terminal check after M's turn: `T == M → dead`, else `T == exit → win` (`:319-323`).
- Metrics per node: `totalStepsRemaining` and `nonCongruentStepsRemaining` = number of steps on the path where **M moves** (opposite of the 2015 "transit" count).

### 3.4 LevelGen `ReverseLevelSolver` (`ReverseLevelSolver.swift`)
- BFS backwards from a single root state (T on exit with a given M), enumerating predecessor states: for each T move (incl. wait), all M source positions that would reach the current M in 1 step (only if M is now stuck) or 2 steps, replaying `calculateOneMinotaurMove` to validate (`:161-267`).
- Uses a power-of-two `CircularBuffer` queue with a `searchLimit` (`Helpers/CircularBuffer.swift`). Single POI: `.mostNonCongruentSteps`.
- Only supports walls (no gorgons/trip/sokoban); its invocation is commented out in the UI (`WorkspaceViewController.swift:330-340`).

### 3.5 Difficulty metrics summary
| Metric | Where | Meaning |
|---|---|---|
| `highestMoveCount` | 2015 LevelSolver | optimal solution length of the hardest start position |
| `transitCount / highestMoveCount < 0.48` | 2015 LevelGenerator | constraint: M must move on most steps |
| `nonCongruentStepsRemaining` (maximise), then `totalStepsRemaining` (≤ tie-break) | 2020 LevelGen | primary difficulty = number of steps where M moves |
| `wallToTileRatio` | 2020 `Level.swift:194-212` | walls per open tile; mutation adds walls if < 1.5, removes if > 0.4 |

---

## 4. Rendering & SceneKit architecture

Scene graph built in code (no .scn files except an unused particle file).

```
SCNScene.rootNode
├─ RotatingCameraNode (SCNCamera)
├─ spot light (castsShadow, shadowMapSize 2000², shadowColor 35% black)
├─ ambient light (darkGray)
└─ LevelNode
   └─ swivelNode → offsetNode (centres board: -cols/2, -rows/2) → boardNode
        ├─ TileNode × r*c  (each tile parents its WallNodes and, on the exit tile, the ExitNode)
        ├─ ActorNode(T)
        └─ ActorNode(M)  (+ horn holders / cones)
```

### 4.1 `LevelMetrics.swift` (`Theseus Infinity/Nodes/LevelMetrics.swift`) — all tunables
- Tile face 1.0 unit, chamfer 0.05, depth 0.25. Theseus cube 0.5, Minotaur cube 0.75, chamfers proportional. Horn metrics (`:35-40`).
- Walls: height 0.3, half-thickness 0.075 (`kMetricWallEdgeWidth`), chamfer = tile chamfer.
- Exit pedestal 0.6 × 0.6 × 0.05.
- Camera distance and focus lookup tables indexed by **row count** 0–16 (`:70-101`).
- Timing: T move 0.16 s; M step 0.272 s (×1.7); camera move 0.64 s (×4); tile intro delay range 1.5 s; SCNAction keyframes at 30/s.

### 4.2 Node classes
- **`TileNode`** (`Nodes/TileNode.swift`): chamfered `SCNBox`; checkerboard material (pale yellow `#FEFFB5` / white) assigned by `LevelNode`; `castsShadow = false`; **inverted-hull outline** child (see 4.3); `positionForTile` = (col+0.5, row+0.5, −depth/2).
- **`WallNode`** (`Nodes/WallNode.swift`): one chamfered box per wall segment, length `1 + 2·0.075` so corners overlap; only North and East walls are instanced per tile (South/West come from the neighbour), deduplicating shared walls (`LevelNode.swift:151-181`). Dark gray, cel-shaded.
- **`ExitNode`** (`Nodes/ExitNode.swift`): thin pedestal box; top face uses `finish@2x.png` texture, sides light gray; cel lighting + outline. Particle system code commented out (`:63-64`); `Shaders/ExitNodeParticles.scnp` + `bokeh.png` unused.
- **`ActorNode`** (`Nodes/ActorNode.swift`): chamfered cube (M red `#EF2222`, T blue `#50A8FB`), cel lighting, outline. Minotaur gets two white cones (horns) in rotated holder nodes; horns retract (`prepareForMoving(stationary:false)`) while moving. **Face**: a 1.01-scaled box where only face index 1 has the texture (`face_t_normal`, `face_t_scared`, `face_m_evil`, `face_m_happy`, `face_m_sleep`), constant lighting, other faces transparent with `writesToDepthBuffer = false`; the face fades out while moving.
  - **Movement = tumbling roll**: `animateMovementFromTile` (`:177-248`) builds an `SCNAction.sequence` of N = duration×30 small groups: linear lateral move + ballistic hop (`z = 0.8t − 0.8t²`) + 90°/N rotation about the axis perpendicular to travel; the final frame snaps to the exact facing orientation (`orientationVectorForDirection`, quaternion maths using GLKit, `:291-327`).
- **`LevelNode`** (`Nodes/LevelNode.swift`): builds board, materials, walls, actors; owns all choreography:
  - Intro: tiles fall from z+20 with random tumble and a **damped-oscillation landing** (`createOscillatingTravelSequenceForStartingPosition`, `SCNHelpers.swift:158-193`), random delay up to 1.5 s; walls rise (scale z 0.1→1, opacity) after tiles; actors drop from +20 with stomp.
  - `animateStompDustAtTile` (`:240-294`): programmatic `SCNParticleSystem` — cylinder emitter, 0.05 s burst, `dust@2x.png`, colour-fade property controller, auto-removed.
  - `rippleTilesFromCenter` (`:298-334`): every M landing makes tiles within radius 2 bob (centre dips, neighbours rise ∝ 1/√dist), staggered by distance; actors standing on rippling tiles bob too.
  - **Level transition** (`animateBoardToNewLevelModel`, `:338-395`): walls sink → extra tiles fall away with random spin (if board shrinks) / new tiles drop in (if grows), offset node re-centres over 1.7 s, exit pedestal either rides up with T on a **"podium rise"** (victory, `:739-758`) and drops onto the new exit, or slides+spins to the new exit (menu select, `:623-651`); actors are "abducted" upward and re-dropped. Input disabled for the duration via `GameViewController.disableDpad`.
  - `animateActorResetTo` for reset.
- **`RotatingCameraNode`** (`Nodes/RotatingCameraNode.swift`): camera stored in polar form (angleXY, radiusXY, heightZ) around a focus target; `animateTo` generates an SCNAction sequence (30 steps/s) applying a tween function (`TweenFunctionLinear/QuadIn/QuadOut/QuadInOut`, `:12-29`) to the polar coords and re-aiming each step via `cameraAngles` → `rotateToX(π/2 − elevation, z: π/2 + rotation)`.
  - **Camera follow** (`LevelManagerView.optimalCameraStateForModel`, `LevelManagerView.swift:531-565`): camera sits "south" of the board (y = −rows), x drifts with T's column (damped as T goes north), z grows with `rows*2 + T.row^1.5`; vector normalised then scaled by `kMetricCameraDistance[rows]`. Re-animated after every move/undo with QuadInOut over 0.64 s.
- **Lighting** (`LevelManagerView.adjustLightingForModel`, `:496-526`): spot light at (d, d, 3d) where d = max(rows, cols)/2 + 2, aimed at the origin, zNear/zFar fitted to the board for shadow precision, attenuation 0.36h–4.5h. Ambient dark gray. `antialiasingMode = .Multisampling4X`; shadows & AA disabled on simulator.
- Renderer: `SCNView` subclass `LevelManagerView` forced to **OpenGL ES 2** (`SCNPreferredRenderingAPIKey : OpenGLES2`, `:42`; Metal line commented out) — required because shader modifiers are GLSL.

### 4.3 Toon look (shader modifiers)
- **Outlines = inverted hull**: duplicate geometry with `cullMode = .Front`, geometry modifier `_geometry.position.xyz += _geometry.normal * K;` and fragment modifier `_output.color = vec4(0,0,0,1);` (K = 0.03 tiles/actors, 0.02 exit, 0.08 tiles in thumbnail mode). Horn outlines are just slightly larger black cones.
- **Cel lighting** — `Shaders/cel_entry_lighting.sh` (lighting-model entry point), applied to actors, horns, walls, exit (tiles use default Blinn/Phong — their cel shader is commented out, `LevelNode.swift:88-93`):
```glsl
float dotProduct = max(0.0, dot(_surface.normal,_light.direction));
if (dotProduct < 0.001) dotProduct = 0.0;
else if (dotProduct < 0.3) { /* unchanged: soft band */ }
else if (dotProduct < 0.7) dotProduct = 0.3;
else if (dotProduct < 0.9) dotProduct = 0.7;
if (dotProduct < 0.9) _lightingContribution.diffuse += (dotProduct * _light.intensity.rgb);
else                  _lightingContribution.specular += vec3(0.7);
```
  Uses `_light.intensity` (SceneKit's old GLSL name). For a modern Metal rewrite, port to a Metal-syntax shader modifier or `SCNProgram`; inverted-hull outlines port directly.
- `SCNHelpers.swift` also provides SCNVector3 operators, quaternion-rotate (`~`), `dispatch_main_after`, and the damped-oscillation action builders (`createOscillationSequenceForStartingPosition`, stiffness constants `kStiffnessLight/Normal/Heavy`).

### 4.4 Reusable ideas for a new SceneKit version
- The metrics table + node decomposition (Tile parents its walls; N/E-only wall instancing; exit parented to tile).
- Tumbling-cube movement with hop, horns retracting, face fading — the game's signature feel.
- Stomp dust + tile ripple on every Minotaur landing; tile rain intro; podium rise on victory; morphing board between levels instead of scene swaps.
- Inverted-hull outlines + banded lighting for the toon style.
- Replace hand-built keyframe arrays (30–60 `SCNAction`s per animation) with `SCNAction.customAction`, `SCNTransaction` with timing functions, or `CAKeyframeAnimation`/`SCNAnimation`; replace `dispatch_main_after` chains with a state machine / async sequencing.

---

## 5. UI, menus, progression, input, audio, analytics

### 5.1 Flow (tvOS)
- `AppDelegate` (`Theseus Infinity/AppDelegate.swift`): all-code window; root = `MainMenuViewController`; `transitionTo(.Game/.MainMenu)` swaps root VC with a 0.3 s fade and switches music; `exitGame` calls `exit(0)` (`:98-111`).
- `MainMenuViewController` (`MainMenuViewController.swift`): `GCEventViewController`; static top-shelf artwork, "THESEUS / AND THE MINOTAUR" title in Museo Sans Rounded, credits (programming/design Jason Fieldman; music Jack Blake / "Avaren"), focusable table with a single "PLAY" row (EXIT row removed, commit `dd4c7a2`). Menu button on the main menu quits the app (`:141-147`).
- `GameViewController` (`GameViewController.swift`, 1160 lines — the god object): hosts `LevelManagerView` (full-screen SCNView), invisible `FakeDpad`, HUD (4 info labels: LEVEL / CURRENT MOVE / YOUR RECORD / BEST POSSIBLE — best only revealed after you've completed the level once, `:357-391`), star counter bottom-left, tutorial panes, and the pause menu.
- **Pause menu** (Menu button): options table (MUSIC on/off, GAME SFX on/off, MAIN MENU) + level-select `UICollectionView` (sections = packs with header cells, items = 192×108 thumbnails). Opening it zooms the game view down into the bottom-left with an `SKBounceAnimation` (`:893-950`) and lowers music volume. All levels are always selectable — **no locking**.
- **Level thumbnails** are pre-rendered PNGs. `THUMBNAIL_GENERATION_ENABLED` (`:17`) puts the app in a mode that loads each level into a 768×432 `LevelManagerView`, waits 3 rendered frames (`SCNSceneRendererDelegate`), snapshots to `Documents/<sha1>@2x.png` (`:511-563`). At runtime, menu cell images are composited in the background: backing (`menu_backing`, `_silver`, `_gold` by stars) + thumbnail with shadow + level number + 0–2 star icons, cached by level id (`:406-508`).
- `SpecialCells.swift`: `LevelSectionHeaderCollectionViewCell` (non-focusable), `LevelSelectCollectionViewCell` (`adjustsImageWhenAncestorFocused` on tvOS for parallax focus), `OptionsTableViewCell`; both forward the Menu press via `ItemMenuHandler` so Menu closes the overlay.

### 5.2 Tutorial
- `tutorialPanes` table (`GameViewController.swift:20-58`): `(tutorial level index, tile, screen anchor, hideOthers, text)`. When T stands on `tile` in tutorial level N, the pane appears; dedup by `text.sha1()`. Texts teach: reach finish; 2 stars for shortest path; M moves only closer; M moves twice; **M always prefers horizontal**; "He comes left first, even when you move up"; M gets one last chance; trap him in corners; use Wait (play/pause) to make M move; "He doesn't take walls into account when making the decision."

### 5.3 Progression & scoring
- On escape (`GameViewController.swift:812-859`): `earnedStars = (bestMoveCount == moveCount) ? 2 : 1`; only increases are applied (stars fly from T's screen position to the counter on a quadratic path with spin/scale, then a burst of mini stars + "ching"). Best moves updated if lower. Next level = `LevelModel.levelAfter` (next item; after the last item of a pack → first level of the next pack; after the last pack wraps to TUTORIAL). Victory SFX `victory3` for 2 stars, `victory2` for 1.
- Max stars = 382 (191 × 2). Global total = sum over the `stars` dict.

### 5.4 Input
**tvOS** (`Views/FakeDpad.swift`): an invisible focus-trapping `UIView` holding a hidden `UIButton` (focus can't leave: `shouldUpdateFocusInContext` → false).
| Input | Action |
|---|---|
| Siri Remote swipe (U/D/L/R) | move N/S/W/E (`UISwipeGestureRecognizer`s) |
| Gamepad / remote arrow presses (`pressesBegan`) | move |
| Select (click) — button `PrimaryActionTriggered` | Undo |
| Select hold ≥ 0.8 s | Reset |
| Play/Pause | Wait (stand still, M moves) |
| Menu | toggle pause/level menu |
`GCSupportedGameControllers`: MicroGamepad, Gamepad; `GCSupportsControllerUserInteraction = true`. While animations run, a static `dpadDisabled` flag blocks input (except Menu), set via `GameViewController.disableDpad(duration:)` from `LevelNode`.

**iOS** (`iOS/.../FakeDpad.swift`): full-screen view; swipes anywhere = move; **tap anywhere = Wait**; `BigButton`s (hit area +30 pt) top-right "menu" and bottom-right "undo" (tap = undo, long-press 0.8 s = reset); bottom-left speaker/note toggles for SFX/music. A full-screen invisible button closes the level menu when tapping outside it.

### 5.5 Audio (`Helpers/AudioManager.swift`, class `SFX`)
- **SFX via Finch** (OpenAL): 3 preloaded `FISound` instances per effect, round-robin for overlap; `.Stomp1` randomises among stomp1–4; defeat gain 0.2; `play` dispatches to a background queue. Files: `stomp1-4, step3, undo3, ching, cantundo, victory2, victory3, defeat1` (`step1/2, undo1/2, victory1, defeat2` shipped but unused).
- **Music via AVAudioPlayer**: 6 gameplay tracks `Audio/Music/0.mp3`–`5.mp3` shuffled (never the same twice in a row) on finish; `menu.mp3` on main menu; volume 0.08 (0.04 when the pause menu is open). Credits: Avaren (Jack Blake) and Spiff Tune, CC-BY (`Audio/Music/Credits.txt`).
- Session category `Ambient`; interruption handler suspends Finch engine.

### 5.6 Analytics
- Flurry 7.2.0 static lib + headers vendored in `External/Flurry`; framework search path still in the pbxproj; but `Flurry.startSession(...)` and the bridging-header import are **commented out** since `63a83c4` (2015-10-08, "removed flurry until tvos support is in"). The shipped build has **no analytics**. (A Flurry API key string is visible in a comment in `AppDelegate.swift:29` and in `External/Flurry/ProjectApiKey.txt` — drop it in a rewrite.)

### 5.7 Dependencies
| Lib | Use | Rewrite replacement |
|---|---|---|
| SnapKit (vendored source) | constraints in GameViewController (22 uses) | native anchors / SwiftUI |
| Finch (Obj-C, OpenAL) | low-latency SFX | AVAudioEngine / AVAudioPlayerNode pool (OpenAL deprecated) |
| SKBounceAnimation (Obj-C) | bouncy HUD/menu zoom | `CASpringAnimation`, SwiftUI springs |
| Flurry | disabled | none |
| GLKit | quaternion maths | simd (`simd_quatf`) |
| Fonts | Museo Sans Rounded 300/500/700 (`Fonts/`, `UIAppFonts`) | check licence |
| LevelGen pods: Mortar, ReactiveSwift, ReactiveCocoa | macOS tool layout/bindings | AppKit/SwiftUI |

---

## 6. LevelGen macOS app (`LevelGen/TheseusLevelGen/`)

- Code-only AppKit app (`main.swift` → `AppDelegate` → `WorkspaceWindow` 1300×950 → `WorkspaceViewController`). Built 2020 with Swift 5 / Xcode 11.3, macOS 10.13 Pods.
- **Data model** (`LevelModel/Level.swift`) — independent of the game's:
  - Flat 16×16 arrays indexed by `Position.bits = x | y<<4`; **y grows downward** (north = y−1); direction bits differ from the game: `north=1, south=2, west=4, east=8`. Border walls are stored explicitly (`updateWallBorders`).
  - `StaticLevelState` (Codable class): `walls`, `exit: UInt8`, `width/height`, `gorgons [Bool]` + derived `gorgonVis` (gorgon forces a north wall on its tile and "sees" southwards until a wall), `tripTileDuration` (≤ 8 per map, `tripTileByPos` index), `sokobanByPos` (≤ 8 boxes), `wallToTileRatio`.
  - `DynamicLevelState` (Hashable struct, compact): `theseus: UInt8`, `minotaur: UInt8`, `tripTileRemaining: UInt64` (8 × 8-bit counters), `sokobanBoxPositions: UInt64` (8 × position bytes).
  - `LevelState` = static + dynamic, with immutable "editing" methods.
- **UI** (`Workspace/WorkspaceViewController.swift`, `Views/LevelView.swift`): two 600×600 `LevelView`s (2D Cocoa drawing: checkerboard, walls, T/M circles, exit tint, gorgon tint/marker, sokoban squares, trip-tile `remaining/total` text, hover highlight).
  - Left = **editor**; keyboard edits at the hovered tile: `t` place T, `m` place M, `e` exit, `g` toggle gorgon, `w/a/s/d` toggle N/W/S/E wall, `z/x/c/v` trip tile duration 0/1/2/255(permanent), `b/n` add/remove sokoban box.
  - Buttons: **Find Hardest** (forward-solve every start pair, pick max non-congruent steps then min total), **Solve This** (solve current position; debug prints), **Run Generation** (one GA generation: 30 children via `concurrentPerform`; child 0 = parent unchanged; others add/remove up to i/3 random walls subject to wall-ratio bounds; each fully forward-solved; best child by the same metric replaces the editor level), **Save** (JSON-encode `LevelState` via `NSSavePanel`), **Load** (empty stub).
  - Right = **walker**: PREV/NEXT steps through the best solution path (`leadsToIndex` chain); info panel shows `cur/total steps`, `cur/total non-cong`, `wall:tile`.
- Workflow: sketch or seed a board → Run Generation repeatedly (hill-climb) → Find Hardest → walk the solution → Save JSON. There is **no exporter to the shipped game's `[Int]` format** and no loader; the new mechanics never shipped.

---

## 7. `iOS/` subfolder vs root project

- Root `Theseus Infinity.xcodeproj` = **Apple TV** app. `iOS/Theseus Infinity/Theseus Infinity.xcodeproj` = **iPhone** app (target device family 1; project-level 1,2; iOS 9.0/9.1), same bundle id `org.fieldman.Theseus-Infinity` (universal-purchase style pairing with tvOS).
- The iOS project references the tvOS folder's Models, Nodes, Views (except FakeDpad/SpecialCells), Helpers, Shaders, Audio, Fonts, Images, External via `../../../Theseus Infinity/...` paths — game logic, rendering and data are shared, not copied.
- Forked files in `iOS/Theseus Infinity/Theseus Infinity/`:
  - `AppDelegate.swift`: no main menu; root VC is `GameViewController` directly; no `exitGame`.
  - `GameViewController.swift` (1055 lines): `UIViewController` instead of `GCEventViewController`; no options table (sound toggles moved to on-screen buttons); layout sizes proportional to screen; landscape only; tutorial/death texts reworded for touch ("Swipe the screen to move", "tap the screen to … stand still", "click the undo button in the lower right"); gamepad tutorial panes removed; music starts in `viewDidLoad`; thumbnail scale = screen scale.
  - `FakeDpad.swift`: touch controls (see §5.4); introduces `DpadPress` enum instead of `UIPressType`.
  - `SpecialCells.swift`: screen-proportional cell sizes; tvOS-only bits under `#if os(tvOS)`.
  - `iOS_imgs/`: `menu`, `undo`, `icon_speaker(_no)`, `note(_no)`, `icon_xout` button art; own `Assets.xcassets` and `LaunchScreen.storyboard`.
- This copy-and-tweak split (rather than one multiplatform target with `#if os()`) is the main source of duplication.

---

## 8. Quirks, tech debt, preserve/avoid

### Bugs / oddities found
- **Undo timing**: second-minotaur-step undo uses unscaled durations (`LevelManagerView.swift:371-373`) while the rest use `/speed`.
- **Camera angle wrap**: `if abs(delta) > π { delta = 2π − delta }` (`RotatingCameraNode.swift:135`) has the wrong sign for negative deltas (should be `delta ∓ 2π`). Masked because the camera barely rotates.
- **Missing asset**: star burst loads `star_mini_\(0..2)` but files are `star_mini_1..3` (`GameViewController.swift:645-646`) → one in three mini stars is blank.
- Tile ripple code swaps names (`dx` is row delta, `dy` col delta) — harmless.
- Solver: dead states not excluded as sources; `highestMoveState` arbitrary among ties; generator could in principle output T on M's tile. `moveRange` param unused.
- Level IDs (SHA1 of digits without separators) change if *any* number in the array changes, including the unused `author` byte — fragile save keys.
- Wait when M can't move is silently dropped (not counted); a blocked move is also silently dropped (no bump feedback).
- Win only after M's turn: correct by puzzle rules; keep it.
- `iCloudStoreDidChange` is a no-op; star/best dictionaries are overwritten whole (last-writer-wins across devices). Entire undo history is written to KVS on every background.
- `GameViewController` is a 1100-line god object mixing HUD, menus, tutorial, star FX, thumbnail tooling, generation hooks and input.
- Timing is coordinated with dozens of `dispatch_main_after` calls + a global `dpadDisabled` flag; easy to desync (e.g., input during transitions).
- Hard-coded 1920×1080 frames on tvOS; debug toggles are compile-time `let`s in GameViewController.
- Swift 2 syntax throughout the game (won't compile on modern Xcode), OpenGL ES 2 renderer + GLSL shader modifiers (deprecated), OpenAL (deprecated), GLKit.
- Two incompatible coordinate/bit conventions (game vs LevelGen), no converter.

### Worth preserving
- The exact Minotaur rule (W, E, then S/N toward T; per-step re-evaluation; 2 steps; stop when blocked) and win-after-M-turn semantics.
- Waits count as moves; 2 stars = optimal length; best shown only after first clear.
- The 191 levels + their `bestMoves`, the tutorial script tied to tiles, and the pack structure. (Re-verify `bestMoves` with a fresh BFS solver.)
- Retrograde BFS solver (cheap: ≤ 65 536 states) for optimal lengths, hint/auto-play, and hardest-start selection; the "M must move on most steps" difficulty constraint.
- Visual identity: cel-banded lighting, black inverted-hull outlines, pastel checkerboard, tumbling cubes with faces, horn retraction, stomp dust + tile ripple, tile-rain intro, board morphing between levels, podium rise on victory, star flight to the counter.
- Undo as a pure state stack (each actor step recorded so it can be animated in reverse).

### Avoid / modernise
- Use one multiplatform target (iOS/iPadOS/tvOS/macOS) with platform input adapters instead of forked files.
- Replace hand-rolled SHA1/SnapKit/Finch/SKBounceAnimation/GLKit with CryptoKit, native layout/SwiftUI, AVAudioEngine, Core Animation springs, simd.
- Metal-compatible shader modifiers; SceneKit `SCNAction` sequences or async/await choreography instead of timer chains.
- Store levels in a versioned resource (JSON/plist) with stable explicit IDs; keep a converter from the legacy `[Int]` format (bits: N=1, W=2, S=4, E=8, T=0x10, M=0x20, E=0x40; rows top-first).
- Persist progress with SwiftData/CloudKit or KVS with merge (max stars, min best moves).
- If adopting LevelGen's extra mechanics (gorgons, trip tiles, sokoban), unify its rules with the game (notably: can T step onto M?) and use BFS rather than cyclic DFS for guaranteed-optimal counts.
