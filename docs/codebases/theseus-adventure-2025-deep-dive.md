---
title: TheseusAdventure2025 deep dive
tags: [codebase, reference]
repo: ~/Development/TheseusAdventure2025
surveyed: 2026-11-27 at HEAD 06ff417
---

> Detailed survey notes. Summary page: [[theseus-adventure-2025]].

# TheseusAdventure2025 — Technical Research Note

Repo: `~/Development/TheseusAdventure2025` (read only; HEAD `06ff417`, 25 commits).
All paths below are relative to the repo root. Line numbers refer to HEAD.

Contents
1. Design docs: summary and how the code differs
2. Level data model
3. Environmental features (as implemented)
4. Minotaur AI
5. Solver
6. Level editor
7. Tests
8. Status, TODOs, git history
Appendix: measured solver performance and bugs/risks

---

## 0. Orientation

| Area | Files | LOC |
|---|---|---|
| Core library (SPM target `Level`, Obj‑C, public headers in `public/`) | `Level/Sources/Level/{public,private}/*` | ~1.3k |
| Tests | `Level/Tests/LevelTests/LevelTests.swift` | 12 (empty) |
| Editor (UIKit, Swift) | `LevelEditor/LevelEditor/{ViewController,LevelView,Utils}.swift` | ~790 |
| Design | `design/00..06-*.md` | 1,426 |

- `Level/Package.swift`: swift-tools 5.9, one library target `Level` with `publicHeadersPath: "public"` and `headerSearchPath("private")`, plus test target `LevelTests`. It sets no platforms.
- `TheseusAdventure2025.xcworkspace` contains `LevelEditor/LevelEditor.xcodeproj` and the `Level` package folder.
- Editor project: `SDKROOT = iphoneos`, `IPHONEOS_DEPLOYMENT_TARGET = 17.2`, `TARGETED_DEVICE_FAMILY = "1,2"` (iPhone and iPad). There is no Mac Catalyst or macOS target. The layout hard-codes iPad-landscape frames (two 500x500 boards at x=40 and x=800).
- The `Level.h` umbrella header does **not** include `LevelFeature.h` directly. It reaches it through `LevelStatic.h`.

---

## 1. Design documents

The design docs were added in `d20af95` / `2a60e84` / `fcd974f` on 2026‑03‑26, about 14 months after the original code from January 2025. On the same day, three later commits added **painting modes, groove boxes, interest scoring and level mutation** (`6d74a9a`, `dd897ff`, `62f19a6`, `06ff417`). Several docs were therefore already out of date when those commits landed.

### 00-overview.md
- Two components: the `Level` library (Obj‑C business logic behind C headers, packaged with SPM) and the `LevelEditor` iPad app. The real game lives in a separate repo and consumes `Level`.
- Contains a file tree, the tech stack (Obj‑C + Foundation; Swift + UIKit with programmatic layout) and the doc index.
- **Differences from code:** the tree matches. It calls the editor "iPad-only", but the device family is iPhone + iPad. `LevelSolver.h` is described as a "BFS puzzle solver", which is accurate.

### 01-core-mechanics.md
Key decisions:
- Grid of N x M, each side 4..16, with walls on edges. The outer boundary is implicitly walled except for an entrance door and an exit door. "Impassable" environment tiles are planned.
- Coordinates: x runs West→East, y runs South→North, and South is the camera-facing bottom edge.
- Two actors. The Minotaur is immortal and can never be stopped or have its steps forfeited by a feature (features may only act as walls for it).
- Turn: Theseus phase, then Environment phase, then Minotaur phase (2 steps). Loss checks run after Theseus, after Environment, after Minotaur step 1 and after step 2.
- Actions are N/S/E/W/Wait, plus Undo/Reset/Menu, which are client-side. Moving into a wall is a no-op and does not consume the turn.
- Doors sit on the left, right or top wall, never the bottom. The entrance locks after Theseus enters. The exit leads to a **virtual tile outside the grid**, and the Minotaur cannot pass the exit edge.
- **Deferred win:** stepping onto the exit sets a pending flag. Environment and Minotaur phases still resolve, and capture during them is a loss. The win fires at the start of the next turn.

**Differences from code:**
- Grid size is not validated. Any size works as long as `BitCountForStateCount(max(w,h))` succeeds, i.e. a dimension of 64 or less, but the arrays are fixed at 16x16.
- **No doors and no entrance.** The exit is an ordinary in-grid tile marked with `LevelTileFlagExit` (`MakeEmptyFeatureArray` puts it at (0,0), `LevelFoundation.m:95-103`). The Minotaur **can** walk onto the exit tile, because `canMinotaurMove` never checks the exit (`LevelStatic.m:348-369`).
- "Impassable" tiles are not implemented. `LevelTileFlagHole` exists but has no behaviour.
- The deferred win is implemented *implicitly* by the solver. A state counts as a Win only when it is reached after the full turn (T, Env, M, M). A post-Theseus "on exit" state is still fed through the Minotaur's two steps, and a capture there produces a Dead state (see §5). Nothing models an explicit pending flag.
- The doc's implementation notes describe `isTheseusDeadForState:` accurately, except that it also returns YES when the **Minotaur** is out of bounds and when **any feature has an out-of-range state** (`LevelStatic.m:446-491`).
- Undo, Reset and Menu belong to a client. The library is stateless apart from `int64_t` states.

### 02-level-data-model.md
Key decisions: three layers (`LevelStatic` holds immutable geometry, `LevelDynamic` pairs a static level with an `int64_t` state, `LevelFeature` holds per-feature state machines). The **whole game state is one `int64_t`**, so equality and hashing are trivial and the solver can enumerate the state space. The doc also lists the tile-flag table, the enums and the constants.

**Differences from code:**
- **Bit order is wrong in the doc.** The doc gives `[features | MinoX | MinoY | ThesX | ThesY]` with Theseus Y in the LSBs. The code (`LevelStatic.m:206-242`) puts **Theseus X** in the LSBs: `[features | MinoY | MinoX | ThesY | ThesX]`.
- Enums are `NSInteger` in code, not `int32_t`. `totalStateCount` and `totalStateBitCount` are `NSInteger`. `charPosBitCount` is a private ivar, not a public property.
- `LevelDynamic.state` and `levelStatic` are `readonly` (`LevelDynamic.h:14-15`). The doc shows them as mutable `strong`/`assign` properties.
- The doc says features currently use 1 bit each. Groove boxes use `ceil(log2(len))` bits (see §2.4).
- `GrooveH`/`GrooveV` are documented as "reserved" but are now implemented.

### 03-environmental-features.md
This doc was rewritten heavily in `fcd974f`. It contains design principles (deterministic, predictable, visually distinct, introduced gradually per biome, simultaneous, asymmetric), the `LevelFeature` architecture, and an 11-entry catalog with per-biome introduction, JSON config schemas and an actor-interaction table.

| # | Feature | Biome | Doc status | Code status |
|---|---|---|---|---|
| 3.1 | Spike trap | Dark Forest | Implemented | Implemented, close to design |
| 3.2 | Pressure plate (toggles walls/tiles, colour-tinted links) | Mechanical Halls | Not implemented | Not implemented |
| 3.3 | Locking gate (one-way, locks after any actor passes) | Palace of Knossos | Not implemented | Not implemented |
| 3.4 | Auto-turnstile (rotates the 2x2 around a junction every turn, carrying walls, actors and features) | Mechanical Halls | Not implemented | Not implemented |
| 3.5 | Manual turnstile (Theseus pushes a wall at a junction, which rotates the walls only) | Mechanical Halls | Not implemented | Not implemented |
| 3.6 | Teleporter pair (instant, non-chaining, both actors) | Celestial Observatory | Not implemented | Not implemented |
| 3.7 | Crumbling floor (= code "Weak Floor") | Sunken Ruins | Implemented | Implemented, **with differences** |
| 3.8 | Moving platform over pits (ping-pong/loop path) | Infernal Dungeon | Not implemented | Not implemented |
| 3.9 | Medusa wall (moving *toward* it while in line of sight kills Theseus) | Overgrown Temple | Not implemented | Not implemented |
| 3.10 | Ice tile (Theseus slides; Minotaur unaffected) | Crystal Caverns | Not implemented | Not implemented |
| 3.11 | Groove box (pushable along a track, blocks the Minotaur) | Stone Labyrinth | "Not yet implemented" | **Implemented** in `dd897ff` |

**Differences from code:**
- The doc specifies **level JSON config** (`initial_active`, `groove`, `initial_pos`, …). **No JSON or serialization exists.** Initial feature states live in the feature bits of the `int64_t` start state, and grooves are inferred from contiguous flagged tiles.
- Crumbling floor: the doc says it collapses when "an actor" leaves. The code collapses it **only when Theseus leaves it or waits on it**, because the Minotaur's moves never touch feature bits.
- Groove box: the doc says the push is blocked by "another box". The code does not check that case (see §3.3). The doc's §5 table says the groove box "blocks Minotaur: Yes", which matches.
- §6 "Kill semantics" matches the code, except that it omits the out-of-range-feature-state rule.

### 04-minotaur-ai.md
Key decisions: greedy chase with horizontal priority, no pathfinding, forfeited steps, immunity to hazards, intermediate capture after step 1, and no exit through the exit door. The doc includes the exact decision code and design implications (corridor traps, priority exploitation, the 2:1 speed asymmetry, Wait as a tool).

**Differences from code:**
- §3.4 says "Spikes do not harm **or block** the Minotaur". That contradicts doc 03 and the code: raised spikes **are** unenterable for the Minotaur (`isUnenterableFeatureAtCoord`, `LevelStatic.m:393-396`), and so are collapsed weak floor and groove boxes.
- §6 says the exit door is a wall for the Minotaur. No door exists and the Minotaur can stand on the exit tile.
- The §4 pseudocode ("if dead after step 1, return") matches the solver, which gets the same effect differently: a dead state's `minotaurMoveResult` is itself.

### 05-solver.md
Key decisions: **backward BFS** over the complete enumerated state space. Each node stores per-move Theseus results, the Minotaur single-step result, the full-turn results, a Win/Dead/Undetermined result, `bestMove` and `turnCount`. The doc describes four phases: setup, complete-step results, reverse graph, backward BFS with **Dead propagation** ("Dead only if every move leads to Dead"). It also covers the editor features "Reset to Longest Chain" and "Take Best Step", and a performance table.

**Differences from code:**
- **Dead propagation is not implemented.** Only Win propagates. Dead is assigned only to terminal or invalid states and to states with no state-changing move. Everything else that cannot reach a win stays `Undetermined`, which covers most of the space (see the appendix). The doc says Undetermined means "unreachable configurations". In fact it also covers reachable losing positions.
- **Interest scoring** (`moveInterest[]`, `interest`), added in `62f19a6`, is undocumented.
- `longestAllowedChain` is an init parameter but is never used.
- "Reset to Longest Chain" was replaced by **"Reset to Most Interesting"**, and **"Mutate Level"** was added (`06ff417`). Neither is documented.
- The perf table says 6x6 with 0 features has 4,096 states. That is correct (3 bits x 4 = 12 bits).

### 06-level-editor.md
Key decisions: an iPad UIKit editor with two boards (A/B) for side-by-side comparison, copy buttons, immutable builder edits (`Utils.swift`), Core Graphics rendering, a cached solver per view, and per-board undo stacks.

**Differences from code:**
- The default board is **8x8** with spikes at (3,3), weak floor at (4,3) and the exit at (2,1) (`ViewController.swift:48-54`). The doc says 6x6.
- No "Paint Entities" mode exists. The modes are **Walls, Spikes, Weak Floor, Groove H, Groove V, Erase Features** (`ViewController.swift:15-22`). **There is no UI to place Theseus, the Minotaur or the exit, or to change grid size.** Actor positions come only from solver-chosen states.
- The solver is rebuilt only when the `LevelStatic` changes, and it resolves lazily on the first `solverNodes()` call (`LevelView.swift:23-30`). The doc says it is rebuilt on every set.
- Undo stacks: `push` is used only by the Copy buttons, `pop` is never called, and board A's stack is never seeded. Undo is effectively not wired up.
- The solver buttons ("Reset to Most Interesting", "Take Best Step", "Mutate Level") exist **only under board A**.
- Rendering draws y=0 at the **top** of the view because of UIKit coordinates, so the board appears vertically flipped compared with the "South is the bottom" convention. Wall taps use the same flipped frame, so editing stays internally consistent.
- Groove boxes and tracks are drawn as a brown rectangle and grey outlines. The `groove_box_*` image assets are unused.
- The doc's asset table is accurate.

---

## 2. Level data model

### 2.1 Constants and primitive types (`LevelFoundation.h`)
```c
#define LEVEL_DIM_MAX 16
#define LEVEL_DIM_SQUARED (LEVEL_DIM_MAX * LEVEL_DIM_MAX)   // 256
#define LEVEL_DIM_SHIFT 4
#define LEVEL_DIM_MASK 0x0F
typedef NS_ENUM(NSInteger, LevelDirection) { N=0, S=1, W=2, E=3 };
typedef NS_ENUM(NSInteger, LevelMovement)  { N=0, S=1, W=2, E=3, Wait=4 };
```
- `LevelMovementFromDirection` is a plain cast. `LevelDirectionOpposite` swaps N↔S and W↔E.
- `THCoordinate {int32 x,y}` and `THSize {int32 width,height}`.
- `IndexFromTHCoordinate = x + (y<<4)` and `THCoordinateFromIndex` is its inverse.
- `THCoordinateFromCoord(c, movement)` applies a delta (N: y+1, S: y−1, E: x+1, W: x−1). Wait leaves the coordinate unchanged.
- `BitCountForStateCount(n)` returns 1..6 for n ≤ 64 and calls `exit(1)` above that. `BitMaskForBitCount(b)` returns `(1<<b)-1` for b in 1..7 and calls `exit(1)` otherwise (`LevelFoundation.m:69-93`).

### 2.2 Static geometry: tile flags (`LevelFoundation.h:34-46`)
The level is a **fixed 256-entry `NSArray<NSNumber*>`** called `initialFeatureArray`, indexed by `x + 16y`, regardless of the actual size, plus a `THSize`. Each entry is a bitmask:

| Bit | Flag | Meaning in code |
|---|---|---|
| 0 | `WallN` | wall on this tile's north edge |
| 1 | `WallS` | south edge |
| 2 | `WallW` | west edge |
| 3 | `WallE` | east edge |
| 4 | `Exit` | the exit tile; the first one found by index wins (`LevelStatic.m:47-58`) |
| 5 | `Hole` | reserved, no behaviour (the editor's Erase clears it) |
| 6 | `GrooveH` | tile is part of a horizontal groove track |
| 7 | `GrooveV` | tile is part of a vertical groove track |
| 16 | `Spikes` | spike trap |
| 17 | `WeakFloor` | crumbling floor |

- Walls are tested as `tileValue & (1 << direction)` (`LevelStatic.m:244-250`). This works because the direction enum values equal the wall bit indexes.
- Walls are stored **redundantly on both sides** of an edge. Only the editor's `settingWall` keeps the two sides in sync (`Utils.swift:30-62`). The engine reads only the mover's own tile, so a one-sided wall becomes a **one-way wall**: it blocks movement from the tile that has the bit but not from the neighbour. This is an undocumented capability and a possible source of errors.
- The grid boundary is enforced by `isTileInDirection` (`LevelStatic.m:252-267`), not by wall bits.
- `_tileBitsArray[256]` is a C copy of the flags used for fast lookup. `tileFlagsAtCoordinate:` reads the NSArray through `intValue`.

### 2.3 LevelStatic init: building the feature table (`LevelStatic.m:22-167`)
1. `_charPosBitCount = BitCountForStateCount(max(w,h))`. That gives 2 bits for dimensions up to 4, 3 bits up to 8 and 4 bits up to 16. `_charPosMask` is set to match, and `_charPosTotalBitCount = 4 * _charPosBitCount`.
2. **Single-tile features**, scanned in tile-index order (row-major from (0,0)): a tile with `Spikes` creates a Spikes feature. Otherwise, a tile with `WeakFloor` creates a WeakFloor feature, so **Spikes take priority if both flags are set**. Each feature gets `stateBitShift = running total` and adds its `stateBitCount`, which is 1 bit for these two types.
3. **Horizontal grooves:** for each row, bottom to top, find each **maximal contiguous run** of `GrooveH` tiles, scanning left to right. A run shorter than 2 is ignored with a warning, and those tiles get no feature. Each valid run becomes one `GrooveH` feature with `coordinate` set to the run's west end, `stateCount = run length` and `stateBitCount = ceil(log2(len))`. **Every tile in the run** maps to that feature in `_featureByTileIndex`.
4. **Vertical grooves:** the same procedure per column, scanning upward.
5. `_totalStateCount = 1 << _totalStateBitCount`. **This shift uses `int`**, so it overflows once the total reaches 31 bits.

**Order dependency:** feature bit positions depend on tile order. Adding or removing a feature at a lower tile index shifts every later feature's bits. See §6 for the editor consequence.

**Lookup override:** if a tile has both `Spikes`/`WeakFloor` and a groove flag, `_featureByTileIndex` ends up pointing at the **groove** feature, which is written later. The spike or weak-floor feature still exists in `_features[]` and still toggles its bit, but it is invisible to enterability and death checks. This combination is unsupported.

### 2.4 Dynamic state: the `int64_t` encoding
With `B = charPosBitCount`, from the LSB upward:
```
bits [0,B)      Theseus X
bits [B,2B)     Theseus Y
bits [2B,3B)    Minotaur X
bits [3B,4B)    Minotaur Y
bits [4B, ...)  feature bit fields, in feature-creation order
                (single-tile features in tile order, then H-grooves, then V-grooves)
```
Code (`LevelStatic.m:206-242`):
```objc
- (THCoordinate)theseusCoordinateForState:(int64_t)state {
  return THCoordinateMake((int32_t)(state & _charPosMask),
                          (int32_t)((state >> _charPosBitCount) & _charPosMask)); }
- (int64_t)mutateState:(int64_t)state theseusCoord:(THCoordinate)t minotaurCoord:(THCoordinate)m {
  int64_t acc = state >> (_charPosBitCount << 2);   // keep feature bits
  acc <<= B; acc += m.y;  acc <<= B; acc += m.x;
  acc <<= B; acc += t.y;  acc <<= B; acc += t.x;  return acc; }
```
Feature fields:
- Spikes: 1 bit (0 = down, 1 = up).
- WeakFloor: 1 bit (0 = intact, 1 = collapsed).
- Groove: the box's **offset** from the run's west or south end.

`featureStateForLevelState:` returns `(state >> shift) & mask` (`LevelFeature.m:58-62`).

**Invalid encodings:** coordinates ≥ size (because B is chosen for the larger dimension) and groove offsets ≥ `stateCount` (for example, a 5-tile groove has 3 bits, so values 0..7, of which 0..4 are valid) are classed as **Dead** by `isTheseusDeadForState:` (`LevelStatic.m:441-491`), and the solver skips them.

### 2.5 Serialization and persistence
**None exists.** No JSON, plist, file I/O or `NSCoding` is implemented. A level is fully described by `(THSize, 256 x int64 flags)` plus a start `int64_t` state, which carries both the actor positions and the initial feature states. The design's JSON schemas (doc 03) are aspirational.

### 2.6 Equality and hashing
- The state is its own perfect hash: the solver indexes `_solverNodes[state]` directly.
- `LevelStatic -isEqual:` compares only `initialFeatureArray` (`LevelStatic.m:171-178`). It **ignores `size`** and **does not override `-hash`**, which breaks the isEqual/hash contract for `NSSet`, `NSDictionary` and Swift `Hashable` bridging. Swift `==`/`!=` route through `isEqual:`, which `LevelView` relies on.
- `LevelDynamic -isEqual:` compares the static level and the state, also without `-hash` (`LevelDynamic.m:25-34`).
- `-copy` re-inits from the same size and array (`LevelStatic.m:189-192`). It does not conform to `NSCopying`.

---

## 3. Environmental features (as implemented)

### 3.0 Turn-phase plumbing
The code has **no separate environment step**. An earlier `stateAfterEnvironmentTurnForState:` and `environmentMoveResult` were removed in `2af3dd4` (Jan 2025). The environment is folded into `stateAfterMovingTheseus:forState:` (`LevelStatic.m:504-531`):
```objc
if (movement != LevelMovementWait) acc = [self mutateState:acc theseusCoord:THCoordinateFromCoord(t, movement) minotaurCoord:m];
for each feature f (creation order):
  acc = [f levelStateAfterTheseusMovesFromCoordinate:t toCoordinate:newT movement:movement startLevelState:acc];
```
So one call performs the **Theseus move followed by all feature updates** ("Theseus + Environment"). The features write disjoint bit fields, so their order does not matter, which satisfies the "simultaneous" design rule. Each feature looks only at Theseus's `from`, `to` and `movement`. **The Minotaur never triggers any feature**: `stateAfterMovingMinotaur` only rewrites the Minotaur coordinates.

Legality of a Theseus move, `canTheseusMove:forState:` (`LevelStatic.m:269-295`):
1. The destination must be inside the grid.
2. No wall bit may be set on Theseus's tile in that direction.
3. If the destination holds a pushable groove box, the move is legal (a push).
4. Otherwise the move is illegal if the destination is "unenterable": raised spikes, collapsed floor, or a groove box.

Moving onto the **Minotaur's tile is legal** and produces a Dead state (capture).

Death check after a move, `isTheseusDeadForState:` (`LevelStatic.m:436-495`): either actor out of bounds, T == M, Theseus on Spikes/WeakFloor whose bit is 1, or any feature field out of range.

### 3.1 Spike trap (`LevelTileFlagSpikes`, `LevelFeature.m:109-115`)
```objc
case LevelTileFlagSpikes:
  if (THCoordinateEqual(fromCoord, _coordinate)) return state | (1 << _stateBitShift);  // raise
  else return state & (BIT_ONES - (1 << _stateBitShift));                               // lower
```
Rules:
- **Raise:** whenever Theseus *started the turn* on the spike tile, whether he moved off or waited, the spikes are up after this turn's environment update.
- **Lower:** in every other turn the bit is cleared, so the spikes are up for exactly one turn cycle and retract in the next environment update. A spike that starts the level raised (start state with the bit set) also retracts after the first turn unless Theseus started on it, which is impossible because that state is Dead.
- **Wait on spikes kills Theseus:** `from == coord` raises the spikes while he is still on the tile, and `isTheseusDeadForState` sees spike = 1.
- **Raised spikes are unenterable for Theseus**, checked at the start of his move against the pre-environment state. Theseus therefore cannot step onto spikes that are up even though they would retract in the same turn's environment update.
- **Raised spikes block the Minotaur** (`isUnenterableFeatureAtCoord`). Because spikes retract in the next environment update, which runs *before* the next Minotaur phase, they block the Minotaur **only during the Minotaur phase of the same turn Theseus stepped off**. That is the tactical payoff, and the solver rewards it with +6 interest (§5.4).
- The Minotaur walking over lowered spikes does nothing, and the Minotaur can never be harmed.
- Edge cases:
  - `BIT_ONES` is `0x0FFFFFFFFFFFFFFF` (15 F's, 60 bits), so lowering spikes also clears bits 60..63. Harmless while the total bits stay under 60.
  - `1 << _stateBitShift` is an **`int`** shift, which goes wrong once a feature's shift reaches 31 (sign extension at 31, undefined behaviour from 32). In practice the solver's memory limit is lower (see the appendix).

### 3.2 Weak floor / crumbling floor (`LevelTileFlagWeakFloor`, `LevelFeature.m:116-121`)
```objc
case LevelTileFlagWeakFloor:
  if (THCoordinateEqual(fromCoord, _coordinate)) return state | (1 << _stateBitShift);
```
Rules:
- The floor collapses (bit set) whenever Theseus started the turn on it, by leaving or by waiting. It **never resets**.
- Waiting on it kills Theseus: it collapses under him.
- A collapsed floor is unenterable for both actors.
- The **Minotaur crossing it does not collapse it**, which differs from the doc's "any actor". The Minotaur can never be on it when it collapses, because collapse requires Theseus on the same tile.
- Initial state is intact unless the start state sets the bit.

### 3.3 Groove box (`GrooveH`/`GrooveV`; `LevelStatic.m:85-161, 297-346, 389-414`; `LevelFeature.m:48-56, 76-108`)
Model:
- Each maximal run of ≥2 contiguous same-axis groove tiles forms one track with **exactly one box**.
- The box position is an offset 0..len−1 from the west or south end, so offset 0 is the west-most or south-most tile.
- The track is implied by the flags. There is no separate box placement: the start state's offset field places the box, and offset 0 is the default.
- `grooveBoxCoordinateForLevelState:` is origin + offset along the axis.

Push legality, `canTheseusPushGrooveBoxAtCoord:direction:forState:`:
1. The destination tile belongs to a groove feature **and** the box is currently on that tile.
2. The push direction is along the axis: E/W for H, N/S for V. Off-axis attempts fall through to the "unenterable" check, so Theseus is blocked.
3. The new offset must stay in `[0, len)`. The box cannot leave its run, so a box at the end of a track cannot be pushed further.
4. The box's destination is **not the Minotaur's tile**.
5. There is **no wall** on the box's tile in the push direction. Walls inside a run therefore split the box's travel.

On a legal push:
- Theseus moves into the box's old tile.
- The feature update (`LevelFeature.m:76-108`) sees `toCoord == boxCoord` in the *pre-move* state and adds or subtracts 1 from the offset according to `movement`.
- The push is atomic with the move.

Blocking:
- The box tile is unenterable for the Minotaur (`isUnenterableFeatureAtCoord` returns YES when the box is on that tile), and for Theseus except when pushing.
- Groove tiles without the box are normal floor.
- The Minotaur cannot push boxes.

Edge cases and gaps:
- **No box-vs-box check.** Crossing H and V runs on one tile are not supported: `_featureByTileIndex` keeps only the V feature, while the H feature still believes it owns the tile. Two boxes could overlap.
- No check that the box's destination is free of raised spikes or collapsed floor. Combining groove and spike flags on one tile is already undefined (§2.3).
- A push onto the exit tile is allowed. The box then sits on the exit and blocks Theseus from entering it, except by pushing the box onward.
- `isGrooveBoxAtCoord:` loops over all features as a fallback for tiles with no feature. As its own comment admits, it is redundant, because boxes never leave their tracks.
- `LevelFeature.m:69-76`: the `Wall*`/`Exit`/`Hole` cases fall through into the `GrooveH` block. Harmless, because those types are never instantiated as features. Creating any non-Spikes/WeakFloor type through the 3-arg initializer calls `exit(2)`.
- Interest: a push scores +4 and walking on a groove tile without pushing scores +1 (§5.4).

### 3.4 Not implemented
Pressure plates, locking gates, auto and manual turnstiles, teleporters, moving platforms and pits, Medusa walls, ice, impassable tiles, `Hole`, and the entrance and exit doors.

---

## 4. Minotaur AI (`LevelStatic.m:416-434`)
```objc
if (m.x > t.x && [self canMinotaurMove:W forState:s]) return W;
if (m.x < t.x && [self canMinotaurMove:E forState:s]) return E;
if (m.y > t.y && [self canMinotaurMove:S forState:s]) return S;
if (m.y < t.y && [self canMinotaurMove:N forState:s]) return N;
return Wait;
```
- **Tie-breaking:** a horizontal move toward Theseus is always tried first. A vertical move is tried only if the x values are equal **or** the horizontal move is blocked. At most one horizontal direction is ever a candidate, so there is no W/E ambiguity, and the same holds for S/N.
- It never moves away or sideways, and a fully blocked step is forfeited (Wait).
- Each step is decided independently on the *current* state. Two steps are made by calling the decision twice, with the intermediate state re-read, in the solver (`LevelSolver.m:124-125`) and in `wasMinotaurBlockedBySpikesForState`.
- `canMinotaurMove` (`LevelStatic.m:348-369`) checks the grid boundary, the wall bit on the Minotaur's own tile, and the unenterable check on the destination (raised spikes, collapsed floor, groove box).
- **The Minotaur may step onto Theseus's tile.** The function has no occupancy check, which is how capture happens.
- It may also step onto the exit tile.
- Feature state is never changed by Minotaur moves.
- Intermediate capture: in the solver, a Dead state's `minotaurMoveResult` is the state itself, so step 2 of a capturing step 1 is a no-op.

---

## 5. Solver (`LevelSolver.h`, `LevelSolver.m`)

### 5.1 Node layout (168 bytes each)
```c
typedef struct LevelSolverNode {
  int64_t state;
  int64_t theseusMoveResult[5];   // T move + environment
  int64_t minotaurMoveResult;     // ONE Minotaur step
  int64_t completeStepResult[5];  // T + Env + M + M, or -1
  LevelSolverNodeResult result;   // Undetermined=0, Win=1, Dead=2
  LevelMovement bestMove;
  int64_t turnCount;              // min turns to win
  int64_t moveInterest[5];
  int64_t interest;               // accumulated along chosen path
} LevelSolverNode;
```
The solver **allocates a node for every integer in `[0, 2^totalStateBitCount)`**, using `malloc` in init (`LevelSolver.m:20`). `resolveNodes` is lazy and idempotent, guarded by `_finishedResolution`. `-solverNodes` calls `resolveNodes` and then returns the raw pointer, which Swift indexes as `nodes.advanced(by:)`.

### 5.2 Algorithm (`resolveNodes`, `LevelSolver.m:32-259`)

**Pass 1, setup** (one loop over every state, descending):
- `minotaurMoveResult = stateAfterMovingMinotaur(minotaurDecision(s))`.
- If `isTheseusDeadForState`, then Dead. Set `minotaurMoveResult = s` (absorbing) and mark visited.
- Else if `isTheseusOnExitForState`, then Win with `turnCount = 0`. Enqueue it as a BFS seed. Its `minotaurMoveResult` is **kept**, so a post-Theseus "on exit" state still lets the Minotaur move. This is what implements the deferred win.
- Else, for each of the 5 moves: if `canTheseusMove:movement`, set `theseusMoveResult = stateAfterMovingTheseus` and compute `moveInterest`. Otherwise store −1.

**Pass 2, complete steps:**
- `r = theseusMoveResult[m]`, then `r = nodes[r].minotaurMoveResult` applied **twice**.
- If `r == s` (the turn changes nothing), store −1. That drops self-loops such as waiting while the Minotaur is stuck.
- Otherwise store `completeStepResult[m] = r` and add interest bonuses: +1 if the Minotaur moved, +6 if `wasMinotaurBlockedBySpikesForState(postTheseusState)`.
- A state with no surviving move becomes Dead.

**Pass 3, reverse graph (CSR):**
- `ingressCount[dest]` counts edges whose target is **not Dead**.
- Prefix sums give `ingressStartIndex`, and the edges are filled into `stepInFromState[]` / `stepInMovement[]`.
- These arrays are over-allocated at `8 * S` each. At most `5 * S` is ever needed.

**Pass 4, backward BFS from all Win seeds:**
- On the first visit to a predecessor: Win, `bestMove = move`, `turnCount = dest + 1`, `interest = moveInterest + dest.interest`, then enqueue.
- On a later visit with the **same turnCount**: if the candidate interest is **lower**, replace `bestMove` and `interest`. The comments describe this as a worst-case assumption: the player may take the least interesting route, so the score should be pessimistic.
- This later update does **not** propagate to predecessors that were already enqueued, so `interest` is approximate.
- No Dead propagation happens, so everything unreached stays **Undetermined**.

Outputs per state: `result`, `bestMove` (shortest-to-win; for terminal nodes it is Wait, otherwise −1), `turnCount`, `interest`, `completeStepResult[]`. No path or solution-list API exists; callers walk `bestMove`/`completeStepResult`. `NSLog("Solve time")` runs at the end.

### 5.3 Pruning
- Invalid encodings (out-of-range coordinates, out-of-range groove offsets) are Dead up front.
- Edges into Dead states are excluded from the reverse graph.
- No-op turns are dropped.

There is **no reachability pruning** from a start state: the whole space is solved. That suits the "find the best start state" workflow.

### 5.4 Interest scoring (`LevelStatic.m:533-643`, `LevelSolver.m:133-143`)

| Event | Score |
|---|---|
| Wait | 2 |
| Push a groove box | 4 |
| Step onto weak floor | 3 |
| Step onto a groove track without pushing | 1 |
| Step onto spikes | 0 (spike value comes only from blocking) |
| Minotaur moved during the turn | +1 |
| Minotaur blocked by raised spikes in either of its steps | +6 (hard-coded `6` in the solver, duplicating `INTEREST_SPIKE_BLOCK`) |

`wasMinotaurBlockedBySpikesForState:` re-simulates the Minotaur's two steps. A step counts as "blocked by spikes" when the preferred direction is in bounds, has no wall, and is refused only because the target is a raised spike tile.

### 5.5 Performance (measured, Apple Silicon, `-O2`, scratch harness)

| Board | Features | State bits | States | Solve time |
|---|---|---|---|---|
| 6x6 | 0 | 12 | 4,096 | ~1 ms |
| 8x8 | 4 spikes | 16 | 65,536 | ~50 ms |
| 16x16 | 0 | 16 | 65,536 | ~34 ms |
| 16x16 | 4 spikes | 20 | 1,048,576 | ~0.86 s |
| 16x16 | 6 spikes | 22 | 4,194,304 | ~4.1 s |
| 16x16 | 8 spikes | 24 | 16,777,216 | ~18.7 s |

Memory is about 168 B per node plus about 160 B of temporaries per state (BFS queue 8 B, visited 1 B, three ingress arrays at 24 B, two 8xS step-in arrays at 128 B). That comes to **about 330 B per state at peak**, so 24 bits needs about 5.5 GB. Each extra spike doubles both time and memory. The source comment "Times on 2017 iMac … 0.161ms" (`LevelSolver.m:30-31`) actually means seconds. The editor also runs **20 full solves in parallel** for "Mutate Level", so memory multiplies by 20.

---

## 6. Level editor (`LevelEditor/LevelEditor/`)

### UI (`ViewController.swift:56-165`)
- Two `LevelView` boards, A at (40,80) and B at (800,80), each 500x500 with hard-coded frames.
- The centre column holds "Copy =>" / "<= Copy" buttons, a "Paint: <mode>" label, and a vertical stack of six paint-mode buttons. The selected button is highlighted grey.
- Under board A only: **Reset to Most Interesting**, **Take Best Step** and **Mutate Level**.
- `EZButton` triggers through a `UITapGestureRecognizer`. `EZLabel` is a centred black label.

### Tools and palette (`handleTap`, `ViewController.swift:169-214`)
- **Walls:** the tap's fraction within the tile picks the closest edge (`abs(y-.5) > abs(x-.5)` picks N or S, otherwise W or E; y < .5 is S because the view is flipped). The wall toggles with **two-sided sync** through `settingWall` (`Utils.swift:30-62`).
- **Spikes / Weak Floor / Groove H / Groove V:** toggle that flag on the tapped tile through `setting(tileFlag:coord:on:)`.
- **Erase Features:** clears Spikes, WeakFloor, Hole, GrooveH and GrooveV. Walls and exit are kept.
- Every edit builds a new `LevelStatic` (immutable builder) and wraps it in `LevelDynamic(level:newLevel, state: oldState)`. **It reuses the old `int64_t` state.** Because feature bit offsets depend on feature order (§2.3), adding or removing a feature can silently reinterpret other features' states, or produce an invalid groove offset, which renders as a box off the track and counts as Dead. Actor positions are preserved because they sit in the low bits, as long as `charPosBitCount` is unchanged.
- **Missing tools:** placing Theseus, the Minotaur or the exit (`movingExit(to:)` exists in `Utils.swift:14-28` but only the hard-coded initial level uses it), resizing the grid, and setting initial feature states by hand. The `Hole` flag cannot be painted.

### Rendering (`LevelView.swift:34-225`)
Draw order:
1. White background and a white/beige checkerboard.
2. 2 pt perimeter.
3. Walls as thick black strokes, 7% of the tile size.
4. Features: spikes images by state, weak floor `cracked_floor`/`open_floor`, and groove tracks as grey outlined squares with the box as a brown square.
5. Theseus as a blue circle in the upper-left quadrant and the Minotaur as a red circle in the lower-right quadrant (UIKit coordinates).
6. The `exit_tile` image, drawn last.

The tile size is `width / max(w,h)`. Touches map to a tile and an intra-tile fraction through `touchCallback`.

### Saving and loading
**None.** No persistence, export, clipboard or sharing exists. Levels live only in memory. The design's undo stacks are effectively not wired (§1, doc 06).

### Testing and playing in the editor
- There is **no manual play**: no D-pad, swipe or keyboard input to move Theseus.
- "Playing" means **Take Best Step** (`ViewController.swift:350-377`). It reads the current node's `bestMove`, jumps to `completeStepResult[bestMove]`, and logs "no victory possible" if the node is not a Win.
- **Reset to Most Interesting** (`:216-227, 279-293`) scans all Win nodes and jumps to the one with the **highest `interest`**. Turn count is not considered there, although it served as the BFS tie-break. This was the old "Reset to Longest Chain", replaced in `06ff417`.
- **Mutate Level** (`:229-348`) is a hill-climbing step:
  - Solve the parent level and take its best interest.
  - Generate **20 children**, each removing 0..8 random interior walls and then adding 0..8 random interior walls (edges collected once as N/E pairs to avoid double counting).
  - Solve each child on a global concurrent queue, guarded by an `NSLock`.
  - Adopt the child with the highest interest (and its most interesting state) if it beats the parent.
  - Features are never mutated. Only walls change.

### Solver integration (`LevelView.swift:23-32`)
`levelDynamic.didSet` builds a new `LevelSolver(level:longestAllowedChain:128)` when `levelStatic != levelSolver.levelStatic`. Resolution is lazy: it happens on the first use of `solverNodes()`, **on the main thread**, so a large level blocks the UI. Mutate Level solves the parent synchronously on the main thread before dispatching the 20 children.

---

## 7. Tests (`Level/Tests/LevelTests/LevelTests.swift`)
- Only the Xcode template exists: `final class LevelTests: XCTestCase { func testExample() throws {} }` with `@testable import Level`.
- **There are no tests at all.** Nothing covers the encoding, movement, features, Minotaur behaviour or the solver.
- `.claude/settings.local.json` allows only `xcodebuild … build` commands for the LevelEditor and Level schemes on an iPad Pro 13" simulator. No test commands are allowed.
- For this note, a throwaway clang harness (outside the repo) compiled the library and probed it. The numbers in §5.5 come from it.

---

## 8. Status

### Done
- `int64_t` state model.
- Static geometry with two-sided walls.
- Spikes, weak floor and groove boxes.
- Greedy Minotaur with horizontal priority.
- Full-space backward-BFS solver with min-turn `bestMove`/`turnCount`.
- Interest scoring.
- Dual-board editor with wall and feature painting, best-step playback, most-interesting start selection and wall-mutation hill climbing.
- Design docs for the core and for 11 planned features.

### Half-done
- Undo stacks exist in code but are not wired up.
- The `Hole` flag exists with no behaviour.
- Groove art assets exist but are unused.
- `longestAllowedChain` is accepted and ignored.
- Board B has no solver controls.
- The deferred win and exit are approximated by an in-grid exit tile.
- The docs are partly stale on bit order, groove status, editor modes and solver phases.

### TODO / not started
- 8 of 11 designed features (pressure plates, gates, two turnstiles, teleporters, moving platforms, Medusa, ice).
- Impassable tiles.
- Entrance and exit doors, including the Minotaur exit restriction.
- Level serialization (JSON per doc 03) and save/load in the editor.
- Placing actors and the exit, and resizing, in the editor.
- Manual play mode.
- Dead propagation in the solver.
- Unit tests.
- `-hash` on the model classes.
- Validation of grid size.

### Bugs and risks found
1. **`isTileInDirection` has no return for `Wait` (direction 4)** (`LevelStatic.m:252-267`; it falls off the end of a non-void function). The solver calls `canTheseusMove:(LevelDirection)LevelMovementWait` (`LevelSolver.m:96-97`), so **whether Wait is legal is undefined behaviour**. In the harness, a direct call returned NO at `-O0` and YES at `-O2`. `isWallAtCoord` with direction 4 then tests bit 4 (`Exit`). This should be special-cased.
2. `1 << _totalStateBitCount` (`LevelStatic.m:164`) and `1 << _stateBitShift` (`LevelFeature.m:112-119`) are 32-bit `int` shifts. They break at 31 or more total bits, although memory limits bite first, at about 24-26 bits.
3. The `isEqual:` overrides have no `-hash`, and `LevelStatic isEqual` ignores `size`.
4. The editor reuses a stale state across feature edits, which can scramble feature bits (§6).
5. One-sided walls are possible if the flags are edited outside `settingWall`.
6. A tile with both groove and spikes/weak-floor flags, and crossing H/V grooves, have undefined behaviour.
7. The editor solves on the main thread, and Mutate runs 20 solves concurrently with high peak memory.

### Git history highlights (`git log --reverse`)
- **2025-01-25** `6cbbe68`…`7fd3351`: initial commit, gitignore, "level stuff" (SPM skeleton and a SwiftUI editor stub), then the first `LevelFeature`/`LevelFoundation`/`LevelStatic` encoding.
- **2025-01-26** `7dbfc03`: `LevelDynamic`, a switch from SwiftUI to a UIKit editor (`LevelView`, `ViewController`, Scene/AppDelegate), and all tile image assets, including groove art.
- **2025-01-26** `74af4b0`…`03a67e3`: movement, walls, `Utils.swift` builders and Minotaur moves.
- **2025-01-26..28** `d277a20`, `31b0867`, `aace61f`, `2af3dd4` ("st"), `5a236d4`: the solver was introduced and iterated. `2af3dd4` removed the separate environment step, folding it into the Theseus move, and added the "2017 iMac" timing comment. `5a236d4` replaced the old `resolveNodes2` with the current CSR backward BFS (−211 lines).
- **2025-01-28/29** `9cb479c`, `24ca0ea`, `0fd084c` ("features"): longest-chain reset, spikes and weak floor, feature drawing.
- **2025-01-30** `f45bc04` ("rename"): renames and cleanup. Development then paused for about 14 months.
- **2026-03-26** (one session, 07:18-10:06): `d20af95` design docs, `2a60e84` solver doc fix, `fcd974f` expanded features doc (catalog of 11), `6d74a9a` painting modes, `dd897ff` **groove boxes**, `62f19a6` **interest scoring**, `06ff417` **Reset to Most Interesting + Mutate Level**.
- Commit messages are mostly "m"/"more", so the diffs are the real history.
