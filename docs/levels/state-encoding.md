---
title: State encoding
tags: [levels, solver, architecture]
---

# State encoding

The core architectural idea that keeps coming back: split a level into
**static** data (geometry, feature layout) and a **small dynamic state**
that the solver can hash, compare and enumerate.

## The "few fixed bits" principle

The [[ideas-pdf]] tagged each feature idea ✅ if it "works in the world of
few fixed bits for level gen", and sketched a **64-bit dynamic state**:

```
8 bits  Theseus  (4-bit X, 4-bit Y)
8 bits  Minotaur (4-bit X, 4-bit Y)
48 bits feature state
```

## Implementations

| | Dynamic state | Notes |
|---|---|---|
| theseustv | `(T, M)` packed `tcol<<12 \| trow<<8 \| mcol<<4 \| mrow` | 65,536 states; walls only |
| LevelGen 2020 | struct: `theseus: UInt8`, `minotaur: UInt8`, `tripTileRemaining: UInt64` (8 × 8-bit counters), `sokobanBoxPositions: UInt64` (8 × position bytes) | Hashable, dictionary-memoized |
| Adventure2025 | **one `int64_t`**: `[features │ MinoY │ MinoX │ ThesY │ ThesX]`, 2–4 bits per coordinate depending on `max(w,h)` | The state is its own perfect hash and indexes the solver array directly. Feature fields are placed in feature-creation (tile) order. |
| SDL | mutable `Grid` + per-feature structs, snapshotted for undo | Not solver-friendly as written: features mutate walls and impassable flags directly |

## Adventure2025 details & pitfalls

- Coordinate bits `B = ⌈log₂ max(w,h)⌉`, so 8×8 uses 12 bits for both
  actors. Invalid encodings (coordinate ≥ size, groove offset ≥ length)
  count as Dead.
- **Feature bit offsets depend on tile order**, so adding a feature shifts
  every later feature's bits. Editors must rebuild the state when the layout
  changes.
- Use 64-bit shifts (`1LL << n`).

## Recommendation for the Swift port

- `struct GameState: Hashable` with `theseus`, `minotaur` (`UInt8` packed
  x|y<<4) plus a compact feature-state field (`UInt64`, or a small inline
  array).
- The rules engine is a **pure function** `(Level, GameState, Action) ->
  (GameState, TurnRecord)`. Use the same function for gameplay, undo
  (a stack of states), the solver and tests.
- Keep **walls static** where possible. Model wall toggles (plates, gates,
  turnstiles) as feature state that the movement check reads, not as edits
  to the grid. That keeps the state small and hashable.

Related: [[level-generation-and-solving]] · [[turn-resolution]] · [[feature-catalog]]
