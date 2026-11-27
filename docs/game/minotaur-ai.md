---
title: Minotaur AI
tags: [game, rules, canonical]
---

# Minotaur AI

The single most important rule in the game. **All three codebases implement
it identically**, so treat it as fixed.

## Algorithm (per step, run twice per turn)

```swift
func minotaurStep(m: Tile, t: Tile) -> Direction? {
    // 1. Horizontal first, toward Theseus's column
    if t.col < m.col, canMinotaurMove(m, .west)  { return .west }
    if t.col > m.col, canMinotaurMove(m, .east)  { return .east }
    // 2. Then vertical, toward Theseus's row
    if t.row < m.row, canMinotaurMove(m, .south) { return .south }
    if t.row > m.row, canMinotaurMove(m, .north) { return .north }
    // 3. Otherwise the step is forfeited
    return nil
}
```

- **Re-evaluated every step** from the Minotaur's new position. Theseus
  doesn't move during the Minotaur phase.
- **Only ever moves closer**, on one axis. No pathfinding, no lookahead, no
  randomness. In the theseustv tutorial's words: "He doesn't take walls into
  account when making the decision."
- If horizontally aligned (same column), only vertical is tried, and vice
  versa.
- A forfeited step is lost. Steps don't accumulate.
- **Intermediate capture:** if step 1 lands on Theseus, the game is over and
  step 2 doesn't happen.

## What blocks him

`canMinotaurMove` returns false for:

| Blocker | theseustv | Adventure2025 | SDL |
|---|---|---|---|
| Walls, grid boundary | ✅ | ✅ | ✅ |
| Impassable tile | — | — | ✅ |
| Raised spikes | — | ✅ | ✅ |
| Collapsed weak floor / pit without platform | — | ✅ | ✅ |
| Groove box | — | ✅ | ✅ |
| Locked gate | — | — | ✅ |
| Exit edge (can't leave through the exit) | n/a (no doors) | n/a | ✅ |
| Exit tile itself | no, he can stand on it | no | no |

He **never triggers** reactive features (spikes, plates, crumbling floor) in
Adventure2025. In SDL he does fire `on_enter`/`on_leave` hooks, so he
**does** use [[teleporter|teleporters]], **can lock** [[locking-gate|locking
gates]], and is carried by [[conveyor|conveyors]],
[[moving-platform|platforms]] and [[auto-turnstile|auto-turnstiles]]. See
[[feature-catalog#Actor interaction matrix]].

## Design implications

- **Corridor traps:** put a wall between the Minotaur and Theseus along the
  horizontal axis and he's stuck until Theseus changes rows.
- **Horizontal priority exploit:** moving vertically while offset
  horizontally pulls him sideways first.
- **Wait** gives him two free steps to walk deeper into a pocket.
- **Asymmetry:** the 2:1 speed means you can't outrun him in the open. Every
  solution depends on walls.

## Initial facing (theseustv, cosmetic)

Faces South if Theseus is below him, otherwise West/East toward Theseus,
otherwise North.

Related: [[core-rules]] · [[turn-resolution]] · [[level-generation-and-solving]]
